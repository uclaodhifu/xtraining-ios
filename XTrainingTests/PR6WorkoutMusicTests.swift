import XCTest
@testable import XTraining

final class PR6WorkoutMusicTests: XCTestCase {
    @MainActor
    func testRecorderDeduplicatesLoopsMatchesSetsAndMarksPR() {
        let recorder = WorkoutMusicRecorder()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        recorder.start(workoutID: "w-music-test", title: "胸 + 肩", date: "2026-12-13")
        recorder.stopPollingOnly()

        let songA = AppleMusicNowPlayingSnapshot(trackID: "a", title: "Track A", artist: "Artist A", artworkData: nil)
        let songB = AppleMusicNowPlayingSnapshot(trackID: "b", title: "Track B", artist: "Artist B", artworkData: nil)

        // 连续两次采样同一首歌：去重，不重复增加 playCount，延长结束时间
        recorder.ingest(snapshot: songA, activeSetLabel: "卧推 第 1 组", isPR: false, at: t0)
        recorder.ingest(snapshot: songA, activeSetLabel: "卧推 第 2 组", isPR: true, at: t0.addingTimeInterval(30))
        XCTAssertEqual(recorder.activeSession?.tracks.count, 1)
        XCTAssertEqual(recorder.activeSession?.tracks.first?.playCount, 1)
        XCTAssertEqual(recorder.activeSession?.tracks.first?.accompaniedPR, true)
        XCTAssertEqual(recorder.activeSession?.tracks.first?.matchedSets, ["卧推 第 1 组", "卧推 第 2 组"])

        // 切换到 songB 再切回 songA：songA 的 playCount 应累加到 2，并成为本次最爱听
        recorder.ingest(snapshot: songB, activeSetLabel: "夹胸 第 1 组", isPR: false, at: t0.addingTimeInterval(120))
        recorder.ingest(snapshot: songA, activeSetLabel: "卧推 第 3 组", isPR: false, at: t0.addingTimeInterval(240))

        XCTAssertEqual(recorder.activeSession?.tracks.count, 2)
        XCTAssertEqual(recorder.activeSession?.favoriteTrack?.trackID, "a")
        XCTAssertEqual(recorder.activeSession?.favoriteTrack?.playCount, 2)
        XCTAssertEqual(recorder.activeSession?.totalPRCount, 1)
    }
}
