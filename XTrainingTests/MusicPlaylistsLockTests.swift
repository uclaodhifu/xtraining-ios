import XCTest
@testable import XTraining

// 我的歌单页（music-playlists.png）+ 锁屏训练音乐卡（music-lock.png）
@MainActor
final class MusicPlaylistsLockTests: XCTestCase {

    // MARK: - 歌单列表

    private func pl(_ id: UInt64, _ name: String, count: Int = 10, dur: TimeInterval = 1800) -> TrainingPlaylist {
        TrainingPlaylist(id: id, name: name, trackCount: count, durationSeconds: dur)
    }

    func testXTrainingPlaylistsGoAfterUserPlaylistsAndEmptyOnesAreHidden() {
        let list = [
            pl(1, "X Training · 腿 (12/20)"),
            pl(2, "练腿专用"),
            pl(3, "空歌单", count: 0),
            pl(4, "冲 PR"),
            pl(5, "x training · Push"),
        ]
        let ordered = TrainingPlaylistCatalog.ordered(list)
        XCTAssertEqual(ordered.map(\.id), [2, 4, 1, 5])
        XCTAssertTrue(ordered[2].isXTraining)
        XCTAssertFalse(ordered[0].isXTraining)
    }

    func testSearchAndShowAll() {
        let list = (1...9).map { pl(UInt64($0), $0 % 2 == 0 ? "有氧 \($0)" : "Leg Day \($0)") }
        XCTAssertEqual(TrainingPlaylistCatalog.visible(list, showAll: false).count, TrainingPlaylistCatalog.previewLimit)
        XCTAssertEqual(TrainingPlaylistCatalog.visible(list, showAll: true).count, 9)
        XCTAssertEqual(TrainingPlaylistCatalog.filtered(list, query: "leg day").count, 5)
        XCTAssertEqual(TrainingPlaylistCatalog.filtered(list, query: " 有氧 ").count, 4)
        XCTAssertEqual(TrainingPlaylistCatalog.filtered(list, query: "  ").count, 9)
    }

    func testDurationParts() {
        // 1 小时 48 分 / 58 分钟 / 2 小时 6 分（效果图里的几个数）
        XCTAssertTrue(TrainingPlaylistCatalog.durationParts(108 * 60) == (1, 48))
        XCTAssertTrue(TrainingPlaylistCatalog.durationParts(58 * 60 + 10) == (0, 58))
        XCTAssertTrue(TrainingPlaylistCatalog.durationParts(126 * 60) == (2, 6))
        XCTAssertTrue(TrainingPlaylistCatalog.durationParts(20) == (0, 1))
        XCTAssertTrue(TrainingPlaylistCatalog.durationParts(0) == (0, 0))
    }

    func testSubtitleContainsCountAndTime() {
        let text = TrainingPlaylistCatalog.subtitle(trackCount: 32, duration: 108 * 60)
        XCTAssertTrue(text.contains("32"), text)
        XCTAssertTrue(text.contains("48"), text)
        XCTAssertTrue(text.contains(" · "), text)
        XCTAssertFalse(TrainingPlaylistCatalog.subtitle(trackCount: 3, duration: 0).contains("·"))
    }

    func testFallbackTintIsStable() {
        XCTAssertEqual(TrainingPlaylistCatalog.fallbackTint(for: "练腿专用"), TrainingPlaylistCatalog.fallbackTint(for: "练腿专用"))
    }

    // MARK: - 「上次听它破了 PR」

    func testHadPRMatchesByTrackIDOrTitleArtist() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let pr = WorkoutTrackPlay(trackID: "1440", title: "Midnight Engine", artist: "Neon Rail",
                                  startedAt: t0, endedAt: t0.addingTimeInterval(200), accompaniedPR: true)
        let noPR = WorkoutTrackPlay(trackID: "99", title: "Calm", artist: "Someone",
                                    startedAt: t0, endedAt: t0.addingTimeInterval(200), accompaniedPR: false)
        let sessions = [WorkoutMusicSession(workoutID: "w1", workoutTitle: "腿", date: "2026-12-01", tracks: [pr, noPR])]

        XCTAssertTrue(TrainingMusicPR.hadPR(trackID: "1440", title: "x", artist: "y", in: sessions))
        XCTAssertTrue(TrainingMusicPR.hadPR(trackID: "other", title: " midnight engine ", artist: "NEON RAIL", in: sessions))
        XCTAssertFalse(TrainingMusicPR.hadPR(trackID: "99", title: "Calm", artist: "Someone", in: sessions))
        XCTAssertFalse(TrainingMusicPR.hadPR(trackID: "1440", title: "", artist: "", in: []))
    }

    // MARK: - 今天 7 / 22 组

    func testDayProgressCountsCheckedOrFilledStrengthSets() {
        var squat = Exercise(name: "深蹲")
        squat.sets = [SetRow(w: "100", r: "8"), SetRow(w: "100", r: ""), SetRow(w: "", r: "")]
        squat.sets[2].done = true
        var run = Exercise(name: "跑步")
        run.sets = [SetRow(w: "", r: "10")]
        let p = AutoRest.dayProgress([squat, run])
        XCTAssertEqual(p.done, run.isCardio ? 2 : 3)
        XCTAssertEqual(p.total, run.isCardio ? 3 : 4)
    }

    // MARK: - 锁屏卡状态

    private func state(music: RestMusicState? = nil) -> RestAttributes.ContentState {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        return RestAttributes.ContentState(
            start: t0, end: t0.addingTimeInterval(120), exercise: "深蹲",
            setIndex: 2, setTotal: 4, nextWeight: "102.5 kg", nextReps: 8, isChinese: true,
            daySetsDone: 7, daySetsTotal: 22, music: music
        )
    }

    func testLockCardTexts() {
        let s = state()
        XCTAssertEqual(s.lockTitle, "深蹲 · 下一组第 3 组")
        XCTAssertEqual(s.compactSetText, "3/4")
        XCTAssertEqual(s.restTotalText, "休息中 · 共 2:00")
        XCTAssertEqual(s.dayProgressText, "今天 7 / 22 组")
        XCTAssertEqual(s.nextSetText, "102.5 kg × 8")

        var last = s
        last.setIndex = 4
        XCTAssertEqual(last.nextSetIndex, 4)
        last.daySetsTotal = 0
        XCTAssertNil(last.dayProgressText)

        var en = s
        en.isChinese = false
        XCTAssertEqual(en.lockTitle, "深蹲 · Next: Set 3")
        XCTAssertEqual(en.dayProgressText, "Today 7 / 22 sets")
    }

    func testMusicStateRoundTripAndLegacyDecode() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let m = RestMusicState(title: "Midnight Engine", artist: "Neon Rail", isPlaying: true,
                               tintHex: 0xE5337A, hadPR: true, elapsed: 60, duration: 180, sampledAt: t0)
        let s = state(music: m)
        let data = try JSONEncoder().encode(s)
        XCTAssertLessThan(data.count, 4096, "实时活动整包不能超过 4KB")
        let decoded = try JSONDecoder().decode(RestAttributes.ContentState.self, from: data)
        XCTAssertEqual(decoded, s)

        // 旧版本（没有 music / daySets 字段）推上来的状态也要能解
        let legacy: [String: Any] = [
            "start": t0.timeIntervalSinceReferenceDate,
            "end": t0.addingTimeInterval(90).timeIntervalSinceReferenceDate,
            "exercise": "卧推",
        ]
        let old = try JSONDecoder().decode(RestAttributes.ContentState.self,
                                           from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(old.music)
        XCTAssertNil(old.dayProgressText)
    }

    func testMusicProgress() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var m = RestMusicState(title: "A", artist: "B", isPlaying: true, elapsed: 60, duration: 180, sampledAt: t0)
        let range = try? XCTUnwrap(m.playbackInterval)
        XCTAssertEqual(range?.lowerBound, t0.addingTimeInterval(-60))
        XCTAssertEqual(range?.upperBound, t0.addingTimeInterval(120))
        XCTAssertEqual(m.staticProgress, 1.0 / 3.0, accuracy: 0.0001)

        m.isPlaying = false
        XCTAssertNil(m.playbackInterval)
        m.duration = 0
        XCTAssertEqual(m.staticProgress, 0)
    }

    func testRestTimerCarriesDayProgressIntoLiveState() {
        let timer = RestTimer.shared
        timer.begin(90, exercise: "深蹲", setIndex: 2, setTotal: 4, daySetsDone: 7, daySetsTotal: 22)
        defer { timer.stop() }
        let st = timer.makeLiveState(start: Date(), end: Date().addingTimeInterval(90))
        XCTAssertEqual(st.daySetsDone, 7)
        XCTAssertEqual(st.daySetsTotal, 22)
        XCTAssertNil(st.music, "单测里不读系统播放器")
    }
}
