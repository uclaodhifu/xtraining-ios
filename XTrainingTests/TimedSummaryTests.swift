import XCTest
@testable import XTraining

@MainActor
final class TimedSummaryTests: XCTestCase {

    // MARK: - 1. TimedExercise.isTimed & 自定义优先

    func testIsTimedDefaultsAndCustomOverride() {
        let testNames = ["平板支撑", "侧平板", "Plank", "靠墙静蹲", "dead hang", "悬垂举腿", "Plank Row", "卧推", "跑步", "自定义静力动作"]
        defer {
            for n in testNames { TimedExercise.clearCustom(for: n) }
        }

        XCTAssertTrue(TimedExercise.isTimed("平板支撑"))
        XCTAssertTrue(TimedExercise.isTimed("侧平板"))
        XCTAssertTrue(TimedExercise.isTimed("Plank"))
        XCTAssertTrue(TimedExercise.isTimed("靠墙静蹲"))
        XCTAssertTrue(TimedExercise.isTimed("Dead Hang"))

        XCTAssertFalse(TimedExercise.isTimed("悬垂举腿"))
        XCTAssertFalse(TimedExercise.isTimed("Plank Row"))
        XCTAssertFalse(TimedExercise.isTimed("卧推"))
        XCTAssertFalse(TimedExercise.isTimed("跑步"))
        XCTAssertFalse(TimedExercise.isTimed("自定义静力动作"))

        // 用户自定义优先
        TimedExercise.setCustom("卧推", true)
        XCTAssertTrue(TimedExercise.isTimed("卧推"))
        TimedExercise.setCustom("平板支撑", false)
        XCTAssertFalse(TimedExercise.isTimed("平板支撑"))
        TimedExercise.setCustom("自定义静力动作", true)
        XCTAssertTrue(TimedExercise.isTimed("自定义静力动作"))
    }

    // MARK: - 2. 时长格式化

    func testTimedTextFormatting() {
        XCTAssertEqual(TimedExercise.text(65), "1:05")
        XCTAssertEqual(TimedExercise.text(0), "0:00")
        XCTAssertEqual(TimedExercise.text(60), "1:00")
        XCTAssertEqual(TimedExercise.text(-5), "0:00")
        XCTAssertEqual(TimedExercise.text(125.4), "2:05")
    }

    // MARK: - 3. 带负重的计时动作不进 volume & 列表文案显示时长

    func testWeightedTimedExcludedFromVolumeAndFormattedAsDuration() {
        var w = Workout()
        w.date = Day.today
        w.parts = ["胸", "腹"]
        let bench = Exercise(name: "卧推", sets: [
            SetRow(w: "100", r: "8", done: true), // 800 kg
        ])
        let weightedPlank = Exercise(name: "平板支撑", sets: [
            SetRow(w: "20", r: "60", done: true), // 若计入 volume 会误算 1200 kg
        ])
        let plainPlank = Exercise(name: "侧平板", sets: [
            SetRow(w: "", r: "60", done: true),
            SetRow(w: "", r: "55", done: true),
        ])
        w.exercises = [bench, weightedPlank, plainPlank]

        XCTAssertEqual(w.volume, 800, accuracy: 0.001)

        // TodayTraining.setsLine 显示时长而非 0kg × 60
        let linePlain = TodayTraining.setsLine(plainPlank)
        XCTAssertEqual(linePlain, "1:00 · 0:55")

        let lineWeighted = TodayTraining.setsLine(weightedPlank)
        XCTAssertTrue(lineWeighted.contains("1:00"))
        XCTAssertFalse(lineWeighted.contains("× 60"))

        // Components.setsText 与 TrainingLog.setLabel
        XCTAssertEqual(setsText(plainPlank), "1:00 · 0:55")
        XCTAssertEqual(setLabel(SetRow(w: "", r: "65"), inLb: false, timed: true), "1:05")
    }

    // MARK: - 4. WorkoutSummary.build 各项统计与边界

    func testWorkoutSummaryExcludesUnfinishedAndComputesPrevPRAndTimed() {
        let today = "2026-04-20"
        let prevDate = "2026-04-16"

        var prevWorkout = Workout()
        prevWorkout.id = "prev-chest"
        prevWorkout.date = prevDate
        prevWorkout.parts = ["胸", "腹"]
        prevWorkout.createdAt = 1_700_000_000_000
        prevWorkout.editedAt = 1_700_000_000 + 50 * 60
        prevWorkout.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "90", r: "8", done: true),
                SetRow(w: "90", r: "8", done: true),
            ]),
            Exercise(name: "平板支撑", sets: [
                SetRow(w: "", r: "60", done: true),
            ]),
        ]

        let now = Date(timeIntervalSince1970: 1_710_000_000)
        var current = Workout()
        current.id = "today-chest"
        current.date = today
        current.parts = ["胸", "腹"]
        current.createdAt = (now.timeIntervalSince1970 - 55 * 60) * 1000
        current.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "95", r: "8", done: true),  // PR + 760 kg
                SetRow(w: "95", r: "8", done: true),  // 760 kg
                SetRow(w: "95", r: "", done: false),  // 未完成，不算进 doneSets 和 volume
            ]),
            Exercise(name: "平板支撑", sets: [
                SetRow(w: "10", r: "65", done: true), // 计时 PR（比 60 秒长），不计入 volume
            ]),
        ]

        let summary = WorkoutSummary.build(workout: current, history: [prevWorkout], now: now, isChinese: true)
        XCTAssertEqual(summary.doneSets, 3)
        XCTAssertEqual(summary.totalSets, 4)
        XCTAssertEqual(summary.volumeKg, 1520, accuracy: 0.001)
        XCTAssertEqual(summary.minutes, 55)
        XCTAssertNotNil(summary.prev)
        XCTAssertEqual(summary.prev?.date, prevDate)
        XCTAssertEqual(summary.prev?.sets, 3)
        XCTAssertEqual(summary.prCount, 2)
        XCTAssertFalse(summary.showBackFigure)
        XCTAssertEqual(summary.partLevel["胸"], 1.0)

        let plankRow = summary.rows.first { $0.exerciseName == "平板支撑" }
        XCTAssertNotNil(plankRow)
        XCTAssertTrue(plankRow?.isPR == true)
        XCTAssertTrue(plankRow?.bestText.contains("1:05") == true)

        // 没有上次时不显示对比
        let noPrev = WorkoutSummary.build(workout: current, history: [], now: now, isChinese: true)
        XCTAssertNil(noPrev.prev)
        XCTAssertEqual(noPrev.rows.first?.deltaText, "第一次练")

        // 时长超过 300 分钟不显示 minutes
        var overlyLong = current
        overlyLong.createdAt = (now.timeIntervalSince1970 - 360 * 60) * 1000
        let longSummary = WorkoutSummary.build(workout: overlyLong, history: [], now: now, isChinese: true)
        XCTAssertNil(longSummary.minutes)

        // 计时动作未破历史纪录时比上次秒数（+5 秒）
        var olderRecord = Workout()
        olderRecord.id = "older-plank"
        olderRecord.date = "2026-04-10"
        olderRecord.parts = ["腹"]
        olderRecord.exercises = [Exercise(name: "平板支撑", sets: [SetRow(w: "", r: "90", done: true)])]
        let deltaSummary = WorkoutSummary.build(workout: current, history: [prevWorkout, olderRecord], now: now, isChinese: true)
        let timedRow = deltaSummary.rows.first { $0.exerciseName == "平板支撑" }
        XCTAssertEqual(timedRow?.isPR, false)
        XCTAssertEqual(timedRow?.deltaText, "+5 秒")
        XCTAssertEqual(timedRow?.trend, .up)
    }

    // MARK: - 5. WorkoutSummary.shouldPresent 触发条件

    func testWorkoutSummaryShouldPresentConditions() {
        let today = "2026-04-20"
        let yesterday = "2026-04-19"

        var normal = Workout()
        normal.date = today
        normal.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8", done: true)])]

        // 今天、未标记完成、有完成组 → true
        XCTAssertTrue(WorkoutSummary.shouldPresent(workout: normal, doneDays: [], today: today))
        // 今天已标记完成 → false
        XCTAssertFalse(WorkoutSummary.shouldPresent(workout: normal, doneDays: [today], today: today))

        // 以前的日期 → false
        var past = normal
        past.date = yesterday
        XCTAssertFalse(WorkoutSummary.shouldPresent(workout: past, doneDays: [], today: today))

        // 只有有氧 → false
        var cardioOnly = Workout()
        cardioOnly.date = today
        cardioOnly.exercises = [Exercise(name: "跑步", sets: [SetRow(min: "30")])]
        XCTAssertFalse(WorkoutSummary.shouldPresent(workout: cardioOnly, doneDays: [], today: today))

        // 一组都没做 → false
        var emptySets = Workout()
        emptySets.date = today
        emptySets.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "", done: false)])]
        XCTAssertFalse(WorkoutSummary.shouldPresent(workout: emptySets, doneDays: [], today: today))

        // 计时动作打勾 → true
        var timedOnly = Workout()
        timedOnly.date = today
        timedOnly.exercises = [Exercise(name: "平板支撑", sets: [SetRow(w: "", r: "60", done: true)])]
        XCTAssertTrue(WorkoutSummary.shouldPresent(workout: timedOnly, doneDays: [], today: today))
    }

    // MARK: - 6. 计时动作的下一组与锁屏完成（PLAN §2.2b）

    func testTimedNextRestInfoAndLiveActivityCompletion() {
        let s1 = SetRow(w: "", r: "60", done: true)
        let s2 = SetRow(w: "", r: "", done: false)
        let plank = Exercise(name: "平板支撑", sets: [s1, s2])

        let prevPlank = Exercise(name: "平板支撑", sets: [
            SetRow(w: "", r: "60"),
            SetRow(w: "", r: "60"),
        ])

        let info = EntryFlowLogic.nextRestInfo(
            in: [plank],
            justDoneExID: plank.id,
            historyPrevExercise: { $0 == "平板支撑" ? prevPlank : nil }
        )
        XCTAssertNil(info.nextReps)
        XCTAssertEqual(info.nextSetLabel, "2")
        XCTAssertTrue(info.nextWeight == "60 秒" || info.nextWeight == "60 s", "Expected timed duration string, got \(String(describing: info.nextWeight))")

        // 负重平板支撑
        let weightedPlank = Exercise(name: "平板支撑", sets: [
            SetRow(w: "20", r: "60", done: true),
            SetRow(w: "20", r: "60", done: false),
        ])
        let prevUnit = UserDefaults.standard.string(forKey: WU.key)
        UserDefaults.standard.set("kg", forKey: WU.key)
        defer {
            if let prevUnit { UserDefaults.standard.set(prevUnit, forKey: WU.key) }
            else { UserDefaults.standard.removeObject(forKey: WU.key) }
        }
        let weightedInfo = EntryFlowLogic.nextRestInfo(
            in: [weightedPlank],
            justDoneExID: weightedPlank.id,
            historyPrevExercise: { _ in nil }
        )
        XCTAssertNil(weightedInfo.nextReps)
        XCTAssertTrue(
            weightedInfo.nextWeight == "20 kg · 60 秒" || weightedInfo.nextWeight == "20 kg · 60 s",
            "Expected weighted timed display, got \(String(describing: weightedInfo.nextWeight))"
        )

        // 锁屏点「完成这组」：绝不能把 fallbackWeight ("60 秒") 写进 w
        var exercises = [plank]
        let completed = EntryFlowLogic.completeSetFromLiveActivity(
            in: &exercises,
            anchorID: plank.id,
            fallbackWeight: "60 秒",
            fallbackReps: 12,
            historyPrevExercise: { $0 == "平板支撑" ? prevPlank : nil }
        )
        XCTAssertEqual(completed?.setID, s2.id)
        XCTAssertTrue(exercises[0].sets[1].isDone)
        XCTAssertEqual(exercises[0].sets[1].w, "")
        XCTAssertEqual(exercises[0].sets[1].r, "60")

        // 无历史、无上一组时也不应把 fallbackReps 塞进计时动作
        var blankExercises = [Exercise(name: "平板支撑", sets: [SetRow(w: "", r: "", done: false)])]
        _ = EntryFlowLogic.completeSetFromLiveActivity(
            in: &blankExercises,
            anchorID: blankExercises[0].id,
            fallbackWeight: "60 秒",
            fallbackReps: 10,
            historyPrevExercise: { _ in nil }
        )
        XCTAssertTrue(blankExercises[0].sets[0].isDone)
        XCTAssertEqual(blankExercises[0].sets[0].w, "")
        XCTAssertEqual(blankExercises[0].sets[0].r, "")
    }

    // MARK: - 7. 小结「返回修改」不提交，「完成」后进 doneDays 并清草稿

    func testSummaryBackLeavesStoreUntouchedAndConfirmMarksDoneAndClearsDraft() {
        let store = Store()
        let initialWorkouts = store.workouts
        let initialDoneDays = store.doneDays
        let initialDraft = EntryDraft.load()
        defer {
            store.workouts = initialWorkouts
            store.doneDays = initialDoneDays
            if let d = initialDraft { EntryDraft.save(d) } else { EntryDraft.clear() }
        }

        store.workouts = []
        store.doneDays = []
        EntryDraft.clear()

        var w = Workout()
        w.id = "summary-flow-\(UUID().uuidString)"
        w.date = Day.today
        w.parts = ["胸"]
        w.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8", done: true)])]

        // 步骤 1：点保存弹出小结 → 仅保存草稿，尚未提交到 store
        XCTAssertTrue(WorkoutSummary.shouldPresent(workout: w, doneDays: store.doneDays))
        EntryDraft.save(w)
        XCTAssertTrue(store.workouts.isEmpty)
        XCTAssertFalse(store.doneDays.contains(Day.today))
        XCTAssertEqual(EntryDraft.load()?.id, w.id)

        // 步骤 2：「返回修改」后 store.workouts 仍无变化
        XCTAssertTrue(store.workouts.isEmpty)

        // 步骤 3：点「完成」→ 提交保存、标记今天练完、清空草稿
        store.upsert(w)
        EntryDraft.clear()
        store.setDone(true)

        XCTAssertTrue(store.workouts.contains(where: { $0.id == w.id }))
        XCTAssertTrue(store.doneDays.contains(Day.today))
        XCTAssertNil(EntryDraft.load())
    }

    // MARK: - 8. REVIEW-2 #1：计时动作加一组只抄重量不抄秒数、目标顺序与播放/打勾按钮判定

    func testTimedAddSetCopiesWeightOnlyAndTargetOrderAndButtonState() {
        let weightedPlank = Exercise(name: "平板支撑", sets: [
            SetRow(w: "15", r: "75", done: true),
        ])
        let addedTimed = EntryFlowLogic.makeAddedSet(for: weightedPlank)
        XCTAssertEqual(addedTimed.w, "15")
        XCTAssertEqual(addedTimed.r, "")
        XCTAssertFalse(addedTimed.isDone)

        // 普通力量动作照旧抄上一组的重量与次数
        let bench = Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8", done: true)])
        let addedStrength = EntryFlowLogic.makeAddedSet(for: bench)
        XCTAssertEqual(addedStrength.w, "80")
        XCTAssertEqual(addedStrength.r, "8")

        // 目标顺序：本组已填 → 上次同一组 → 这次的上一组 → 60 秒
        let setsOwn = [SetRow(w: "", r: "90"), SetRow(w: "", r: "45")]
        XCTAssertEqual(
            TimedExercise.resolvedTargetSeconds(at: 1, in: setsOwn, prevSet: SetRow(w: "", r: "70")),
            45
        )

        let setsPrevHist = [SetRow(w: "", r: "90"), SetRow(w: "", r: "")]
        XCTAssertEqual(
            TimedExercise.resolvedTargetSeconds(at: 1, in: setsPrevHist, prevSet: SetRow(w: "", r: "70")),
            70
        )

        let setsPrevCurrent = [SetRow(w: "", r: "85"), SetRow(w: "", r: "")]
        XCTAssertEqual(
            TimedExercise.resolvedTargetSeconds(at: 1, in: setsPrevCurrent, prevSet: nil),
            85
        )

        let setsFallback = [SetRow(w: "", r: "")]
        XCTAssertEqual(
            TimedExercise.resolvedTargetSeconds(at: 0, in: setsFallback, prevSet: nil),
            60
        )

        // 预填秒数未亲手输入 → 显示播放而非打勾；亲手输入后才显示打勾
        let prefilled = SetRow(w: "", r: "60", done: false)
        XCTAssertFalse(TimedExercise.showsCheckInsteadOfPlay(set: prefilled, isRunning: false, typedTimedSets: []))
        XCTAssertTrue(TimedExercise.showsCheckInsteadOfPlay(set: prefilled, isRunning: false, typedTimedSets: [prefilled.id]))
        XCTAssertFalse(TimedExercise.showsCheckInsteadOfPlay(set: prefilled, isRunning: true, typedTimedSets: [prefilled.id]))
    }

    // MARK: - 9. REVIEW-2 #2：预填次数只打勾 4 组时小结只算这 4 组；一组没打勾按填了次数算

    func testSummaryCountsOnlyCheckedSetsWhenAnyCheckedAndFallsBackToFilledWhenNoneChecked() {
        let prevUnit = UserDefaults.standard.string(forKey: WU.key)
        let prevPerEx = WU.perExerciseEnabled
        UserDefaults.standard.set("kg", forKey: WU.key)
        WU.perExerciseEnabled = false
        defer {
            if let prevUnit { UserDefaults.standard.set(prevUnit, forKey: WU.key) }
            else { UserDefaults.standard.removeObject(forKey: WU.key) }
            WU.perExerciseEnabled = prevPerEx
        }

        let today = "2026-04-20"
        let prevDate = "2026-04-16"
        let now = Date(timeIntervalSince1970: 1_710_000_000)

        // 上次训练也有预填未打勾的组，只应算打勾的那 2 组（80×8 × 2 = 1280）
        var prev = Workout()
        prev.id = "prev-checked"
        prev.date = prevDate
        prev.parts = ["胸"]
        prev.createdAt = 1_700_000_000_000
        prev.editedAt = 1_700_000_000 + 40 * 60
        prev.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "80", r: "8", done: true),
                SetRow(w: "80", r: "8", done: true),
                SetRow(w: "140", r: "5", done: false), // 预填但未打勾，不能算入历史最佳或总重量
            ])
        ]

        // 今天预填 6 组，只打勾 4 组（4 × 90 × 10 = 3600 kg），后面 2 组未打勾即使写了 200×10 也不应算入或误判为 PR
        var todayW = Workout()
        todayW.id = "today-partial"
        todayW.date = today
        todayW.parts = ["胸"]
        todayW.createdAt = (now.timeIntervalSince1970 - 45 * 60) * 1000
        todayW.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "90", r: "10", done: true),
                SetRow(w: "90", r: "10", done: true),
                SetRow(w: "90", r: "10", done: true),
                SetRow(w: "90", r: "10", done: true),
                SetRow(w: "200", r: "10", done: false),
                SetRow(w: "200", r: "10", done: false),
            ])
        ]

        let summary = WorkoutSummary.build(workout: todayW, history: [prev], now: now, isChinese: true)
        XCTAssertEqual(summary.doneSets, 4)
        XCTAssertEqual(summary.totalSets, 6)
        XCTAssertEqual(summary.volumeKg, 3600, accuracy: 0.001)
        XCTAssertEqual(summary.prev?.sets, 2)
        XCTAssertEqual(summary.prev?.volumeKg ?? 0, 1280, accuracy: 0.001)
        // 最好一组应是 90 kg × 10，不是未打勾的 200 kg × 10
        XCTAssertEqual(summary.rows.first?.bestText, "90 kg × 10")
        XCTAssertEqual(summary.rows.first?.isPR, true)

        // 一组都没打勾时按填了次数算
        var legacyW = Workout()
        legacyW.id = "today-legacy"
        legacyW.date = today
        legacyW.parts = ["胸"]
        legacyW.createdAt = (now.timeIntervalSince1970 - 30 * 60) * 1000
        legacyW.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "80", r: "10", done: nil),
                SetRow(w: "80", r: "10", done: nil),
                SetRow(w: "80", r: "", done: nil),
            ])
        ]
        let legacySummary = WorkoutSummary.build(workout: legacyW, history: [], now: now, isChinese: true)
        XCTAssertEqual(legacySummary.doneSets, 2)
        XCTAssertEqual(legacySummary.totalSets, 3)
        XCTAssertEqual(legacySummary.volumeKg, 1600, accuracy: 0.001)
    }
}
