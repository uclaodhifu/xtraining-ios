import XCTest
@testable import XTraining

final class PR10CardioEntryAndHeadphoneDBTests: XCTestCase {

    // MARK: - 1. 有氧入口路由测试

    func testHomeHeroOpensCardioListWhenPartsIncludeCardioAndStrength() {
        var existingStrength = Workout()
        existingStrength.date = Day.today
        existingStrength.parts = ["胸"]
        existingStrength.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8")])]

        // 选了 ["有氧", "腿"] 且今天已有力量但还没有有氧 → 必须打开新有氧列表页
        let action = CardioEntryRouter.homeHeroAction(
            cardioWatchEnabled: true,
            isCardioActive: false,
            chosenParts: ["有氧", "腿"],
            todaysWorkouts: [existingStrength]
        )
        XCTAssertEqual(action, .openCardioList)

        // 如果今天已经有已完成的有氧记录 → 走常规记录页
        var existingWithCardio = existingStrength
        existingWithCardio.exercises.append(Exercise(name: "跑步", sets: [SetRow(min: "25")]))
        let actionAfterDone = CardioEntryRouter.homeHeroAction(
            cardioWatchEnabled: true,
            isCardioActive: false,
            chosenParts: ["有氧", "腿"],
            todaysWorkouts: [existingWithCardio]
        )
        XCTAssertEqual(actionAfterDone, .openEntryView)
    }

    func testQuickButtonAndEntryCardioRoutingAndActiveReentry() {
        // 首页固定「有氧」胶囊按钮：未计时 → 打开列表
        XCTAssertEqual(
            CardioEntryRouter.cardioQuickButtonAction(cardioWatchEnabled: true, isCardioActive: false),
            .openCardioList
        )

        // 记录页加有氧动作或选「有氧」部位 → 弹列表；力量动作 → 常规
        XCTAssertEqual(
            CardioEntryRouter.entryCardioAction(cardioWatchEnabled: true, isCardioActive: false, exerciseName: "跑步"),
            .openCardioList
        )
        XCTAssertEqual(
            CardioEntryRouter.entryCardioAction(cardioWatchEnabled: true, isCardioActive: false, addedPart: "有氧"),
            .openCardioList
        )
        XCTAssertEqual(
            CardioEntryRouter.entryCardioAction(cardioWatchEnabled: true, isCardioActive: false, exerciseName: "卧推"),
            .openEntryView
        )

        // 计时中任何入口再点 → 一律直接回 CardioLiveView，不开第二个
        XCTAssertEqual(
            CardioEntryRouter.homeHeroAction(cardioWatchEnabled: true, isCardioActive: true, chosenParts: ["胸"], todaysWorkouts: []),
            .openLive
        )
        XCTAssertEqual(
            CardioEntryRouter.cardioQuickButtonAction(cardioWatchEnabled: true, isCardioActive: true),
            .openLive
        )
        XCTAssertEqual(
            CardioEntryRouter.entryCardioAction(cardioWatchEnabled: true, isCardioActive: true, exerciseName: "单车"),
            .openLive
        )
    }

    // MARK: - 2. 有氧计时结束追加进今天已有训练（无则新建）

    func testMergeCardioAppendsToExistingStrengthWorkoutOrCreatesNew() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(1500)
        let cardioEx = Exercise(name: "跑步", sets: [SetRow(min: "25")])

        var todayStrength = Workout()
        todayStrength.id = "w-today-chest"
        todayStrength.date = "2026-12-14"
        todayStrength.parts = ["胸"]
        todayStrength.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8")])]
        todayStrength.note = "状态不错"

        let appended = CardioController.mergeCardioIntoTodayWorkouts(
            todays: [todayStrength],
            exercise: cardioEx,
            sportTitle: "户外跑步",
            summaryNote: "Apple Watch · 3.50 km",
            start: start,
            end: end,
            today: "2026-12-14"
        )
        XCTAssertEqual(appended.id, "w-today-chest", "今天已有训练时应追加到原记录")
        XCTAssertEqual(appended.parts, ["胸", "有氧"])
        XCTAssertEqual(appended.exercises.count, 2)
        XCTAssertEqual(appended.cardioMin, 25)
        XCTAssertTrue(appended.note.contains("状态不错"))
        XCTAssertTrue(appended.note.contains("户外跑步"))

        let created = CardioController.mergeCardioIntoTodayWorkouts(
            todays: [],
            exercise: cardioEx,
            sportTitle: "户外跑步",
            summaryNote: "只用手机 · 25 分钟",
            start: start,
            end: end,
            today: "2026-12-14"
        )
        XCTAssertEqual(created.parts, ["有氧"])
        XCTAssertEqual(created.exercises.count, 1)
        XCTAssertEqual(created.cardioMin, 25)
    }

    // MARK: - 3. 耳机分贝计算（平均 / 最高 / ≥80 dB 累计分钟 / 无样本 nil / 旧 JSON 解码）

    func testHeadphoneExposureComputationAndEmptyReturnsNil() {
        XCTAssertNil(Health.computeHeadphoneExposure(samples: [], hasHighVolumeEvent: false))
        XCTAssertNil(Health.computeHeadphoneExposure(samples: [], hasHighVolumeEvent: true))

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        // 20 分钟 @ 74 dB + 10 分钟 @ 86 dB + 2 分钟 @ 92 dB
        // 加权平均 = (20*74 + 10*86 + 2*92) / 32 = (1480 + 860 + 184) / 32 = 2524 / 32 = 78.875 dB
        // 最高 = 92 dB，超 80 dB = 12 分钟
        let samples: [Health.HeadphoneSampleInput] = [
            .init(startDate: t0, endDate: t0.addingTimeInterval(20 * 60), decibels: 74),
            .init(startDate: t0.addingTimeInterval(20 * 60), endDate: t0.addingTimeInterval(30 * 60), decibels: 86),
            .init(startDate: t0.addingTimeInterval(30 * 60), endDate: t0.addingTimeInterval(32 * 60), decibels: 92),
        ]
        let summary = Health.computeHeadphoneExposure(samples: samples, hasHighVolumeEvent: true)
        XCTAssertNotNil(summary)
        XCTAssertEqual(summary!.averageDB, 78.875, accuracy: 0.01)
        XCTAssertEqual(summary!.averageInt, 79)
        XCTAssertEqual(summary!.maxDB, 92.0, accuracy: 0.01)
        XCTAssertEqual(summary!.maxInt, 92)
        XCTAssertEqual(summary!.over80Minutes, 12.0, accuracy: 0.01)
        XCTAssertEqual(summary!.over80MinutesInt, 12)
        XCTAssertTrue(summary!.hasHighVolumeEvent)
    }

    func testLegacyWorkoutMusicSessionJSONDecodesWithoutHeadphoneExposure() throws {
        let legacyJSON = Data(#"""
        {
          "workoutID": "w-legacy-1",
          "workoutTitle": "胸 + 三头",
          "date": "2026-12-12",
          "tracks": []
        }
        """#.utf8)
        let decoded = try JSONDecoder().decode(WorkoutMusicSession.self, from: legacyJSON)
        XCTAssertEqual(decoded.workoutID, "w-legacy-1")
        XCTAssertNil(decoded.headphoneExposure, "旧版本 JSON 不含 headphoneExposure 字段时必须能正常解码为 nil")

        // 含 headphoneExposure 的新版 JSON 往返编解码一致
        var withExposure = decoded
        withExposure.headphoneExposure = HeadphoneExposureSummary(
            averageDB: 82.4,
            maxDB: 93.0,
            over80Minutes: 14.5,
            hasHighVolumeEvent: true
        )
        let encoded = try JSONEncoder().encode(withExposure)
        let roundTripped = try JSONDecoder().decode(WorkoutMusicSession.self, from: encoded)
        XCTAssertEqual(roundTripped.headphoneExposure, withExposure.headphoneExposure)
    }

    @MainActor
    func testCardioMusicMergesIntoExistingTodayWorkoutIDWithHeadphoneExposure() {
        let store = WorkoutMusicStore.shared
        let recorder = WorkoutMusicRecorder.shared
        let workoutID = "w-merge-test-\(UUID().uuidString)"
        let t0 = Date(timeIntervalSince1970: 1_765_700_000)

        let existing = WorkoutMusicSession(
            workoutID: workoutID,
            workoutTitle: "胸 + 三头",
            date: "2026-12-14",
            tracks: [
                WorkoutTrackPlay(
                    trackID: "t-strength-1",
                    title: "Bench Anthem",
                    artist: "Artist A",
                    startedAt: t0,
                    endedAt: t0.addingTimeInterval(240),
                    playCount: 2
                )
            ],
            headphoneExposure: nil
        )
        store.save(existing)

        recorder.start(workoutID: "cardio-temp-\(UUID().uuidString)", title: "户外跑步", date: "2026-12-14")
        recorder.ingest(
            snapshot: AppleMusicNowPlayingSnapshot(trackID: "t-cardio-2", title: "Run Beat", artist: "Artist B", artworkData: nil),
            activeSetLabel: nil,
            isPR: false,
            at: t0.addingTimeInterval(1800)
        )
        let exposure = HeadphoneExposureSummary(averageDB: 79, maxDB: 88, over80Minutes: 8, hasHighVolumeEvent: false)
        recorder.finishAndSave(
            workoutTitle: "胸 + 三头 + 有氧",
            startDate: t0.addingTimeInterval(1800),
            endDate: t0.addingTimeInterval(3000),
            headphoneExposure: exposure,
            overrideWorkoutID: workoutID
        )

        let merged = store.session(for: workoutID)
        XCTAssertNotNil(merged)
        XCTAssertEqual(merged?.tracks.count, 2, "有氧音乐应合并到同一天训练 ID 下，不丢失力量阶段听过的歌")
        XCTAssertEqual(merged?.headphoneExposure, exposure)
    }
}
