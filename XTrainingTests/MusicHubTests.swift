import XCTest
@testable import XTraining

/// 任务 C：训练音乐页、歌单详情越界保护、训练歌单排序与进度格式化单测
@MainActor
final class MusicHubTests: XCTestCase {

    func testTracksOfPlaylistSafeInUnitTestAndOutOfBoundsPlayDoesNotCrash() {
        let player = TrainingMusicPlayer.shared
        let pl = TrainingPlaylist(id: 999_999, name: "Test Playlist", trackCount: 5, durationSeconds: 900)

        // 单测环境不调用系统播放器，tracks(of:) 安全返回空数组
        XCTAssertTrue(player.tracks(of: pl).isEmpty)

        // 越界保护：负数、等于 count、空队列、超大下标都不崩
        XCTAssertFalse(TrainingMusicPlayer.isValidTrackIndex(-1, count: 5))
        XCTAssertFalse(TrainingMusicPlayer.isValidTrackIndex(5, count: 5))
        XCTAssertFalse(TrainingMusicPlayer.isValidTrackIndex(0, count: 0))
        XCTAssertTrue(TrainingMusicPlayer.isValidTrackIndex(0, count: 5))
        XCTAssertTrue(TrainingMusicPlayer.isValidTrackIndex(4, count: 5))

        player.play(pl, startAt: -1)
        player.play(pl, startAt: 0)
        player.play(pl, startAt: 999)
        player.playShuffled(pl)

        // 训练记录曲目播放同样具备越界保护
        let now = Date()
        let sampleTracks = [
            WorkoutTrackPlay(trackID: "1440", title: "A", artist: "B", startedAt: now, endedAt: now.addingTimeInterval(180))
        ]
        player.playWorkoutTracks([], playlistTitle: "Empty", startAt: 0)
        player.playWorkoutTracks(sampleTracks, playlistTitle: "Chest", startAt: -1)
        player.playWorkoutTracks(sampleTracks, playlistTitle: "Chest", startAt: 1)
        player.playWorkoutTracks(sampleTracks, playlistTitle: "Chest", startAt: 0, shuffled: true)
    }

    func testFormatTrackClockHandlesValidAndEdgeValues() {
        XCTAssertEqual(TrainingMusicPlayer.formatTrackClock(0), "0:00")
        XCTAssertEqual(TrainingMusicPlayer.formatTrackClock(-5), "0:00")
        XCTAssertEqual(TrainingMusicPlayer.formatTrackClock(.nan), "0:00")
        XCTAssertEqual(TrainingMusicPlayer.formatTrackClock(78), "1:18")
        XCTAssertEqual(TrainingMusicPlayer.formatTrackClock(214), "3:34")
    }

    func testWorkoutMusicStoreSortSessionsOrdersNewestFirstAndSkipsEmpty() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let track = WorkoutTrackPlay(trackID: "1", title: "Song", artist: "Artist", startedAt: t0, endedAt: t0.addingTimeInterval(240))
        let sOld = WorkoutMusicSession(workoutID: "w1", workoutTitle: "背", date: "2026-12-15", tracks: [track])
        let sNew = WorkoutMusicSession(workoutID: "w2", workoutTitle: "胸 + 肩", date: "2026-12-18", tracks: [track])
        let sEmpty = WorkoutMusicSession(workoutID: "w3", workoutTitle: "空", date: "2026-12-20", tracks: [])

        let sorted = WorkoutMusicStore.sortSessions(["w1": sOld, "w2": sNew, "w3": sEmpty])
        XCTAssertEqual(sorted.map(\.workoutID), ["w2", "w1"])
        XCTAssertEqual(sNew.totalPlayMinutes, 4)
    }
}
