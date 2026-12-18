import XCTest
@testable import XTraining

@MainActor
final class CardioLiveActivityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - 状态生成

    func testRunningStateTimerStartIsNowMinusElapsed() {
        let s = CardioLiveActivityLogic.makeState(elapsed: 1458, isPaused: false, bpm: 142, hrDisconnected: false,
                                                  distanceMeters: 3860, kcal: 267.6, goalMinutes: 30, now: now)
        XCTAssertEqual(s.timerStart, now.addingTimeInterval(-1458))
        XCTAssertNil(s.pausedElapsed)
        XCTAssertFalse(s.isPaused)
        XCTAssertEqual(s.bpm, 142)
        XCTAssertEqual(s.kcal, 268)
        XCTAssertEqual(s.goalEnd, now.addingTimeInterval(-1458 + 1800))
    }

    func testPausedStateFreezesElapsed() {
        let s = CardioLiveActivityLogic.makeState(elapsed: 600, isPaused: true, bpm: 120, hrDisconnected: false,
                                                  distanceMeters: 0, kcal: 0, goalMinutes: nil, now: now)
        XCTAssertTrue(s.isPaused)
        XCTAssertEqual(s.pausedElapsed, 600)
        XCTAssertNil(s.goalEnd)
    }

    func testHeartRateHiddenWhenDisconnectedOrMissing() {
        let off = CardioLiveActivityLogic.makeState(elapsed: 60, isPaused: false, bpm: 130, hrDisconnected: true,
                                                    distanceMeters: 0, kcal: 0, goalMinutes: nil, now: now)
        XCTAssertNil(off.bpm)
        let none = CardioLiveActivityLogic.makeState(elapsed: 60, isPaused: false, bpm: nil, hrDisconnected: false,
                                                     distanceMeters: 0, kcal: 0, goalMinutes: 0, now: now)
        XCTAssertNil(none.bpm)
        XCTAssertNil(none.goalMinutes, "目标 0 分钟当作没设目标")
    }

    // MARK: - 推送节流

    private func state(elapsed: Double, paused: Bool = false, bpm: Int? = 140, dist: Double = 0, kcal: Double = 0, at t: Date) -> CardioActivityAttributes.ContentState {
        CardioLiveActivityLogic.makeState(elapsed: elapsed, isPaused: paused, bpm: bpm, hrDisconnected: false,
                                          distanceMeters: dist, kcal: kcal, goalMinutes: nil, now: t)
    }

    func testFirstPushAlwaysHappens() {
        XCTAssertTrue(CardioLiveActivityLogic.shouldPush(old: nil, new: state(elapsed: 0, at: now), lastPush: nil, now: now))
    }

    func testSteadyTickingDoesNotPushEverySecond() {
        let old = state(elapsed: 100, at: now)
        let t = now.addingTimeInterval(1)
        XCTAssertFalse(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 101, at: t), lastPush: now, now: t))
    }

    func testPauseAndResumePushImmediately() {
        let old = state(elapsed: 100, at: now)
        let t = now.addingTimeInterval(0.5)
        XCTAssertTrue(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 100, paused: true, at: t), lastPush: now, now: t))
    }

    func testHeartRateChangeThrottledToFourSeconds() {
        let old = state(elapsed: 100, bpm: 140, at: now)
        let t2 = now.addingTimeInterval(2)
        XCTAssertFalse(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 102, bpm: 145, at: t2), lastPush: now, now: t2))
        let t5 = now.addingTimeInterval(5)
        XCTAssertTrue(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 105, bpm: 145, at: t5), lastPush: now, now: t5))
    }

    func testHeartRateAppearingPushesImmediately() {
        let old = state(elapsed: 100, bpm: nil, at: now)
        let t = now.addingTimeInterval(1)
        XCTAssertTrue(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 101, bpm: 120, at: t), lastPush: now, now: t))
    }

    func testTimerDriftOrWatchJumpPushes() {
        let old = state(elapsed: 100, at: now)
        let t = now.addingTimeInterval(1)
        // 手表同步过来的时长跳了 10 秒
        XCTAssertTrue(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 111, at: t), lastPush: now, now: t))
    }

    func testDistanceAndEnergyThrottledToFifteenSeconds() {
        let old = state(elapsed: 100, dist: 1000, kcal: 50, at: now)
        let t10 = now.addingTimeInterval(10)
        XCTAssertFalse(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 110, dist: 1040, kcal: 52, at: t10), lastPush: now, now: t10))
        let t16 = now.addingTimeInterval(16)
        XCTAssertTrue(CardioLiveActivityLogic.shouldPush(old: old, new: state(elapsed: 116, dist: 1060, kcal: 53, at: t16), lastPush: now, now: t16))
    }

    func testGoalRingEndTimeEqualsTimerStartPlusGoal() {
        for mins in [15, 30, 45, 90] {
            let s = CardioLiveActivityLogic.makeState(
                elapsed: 759,
                isPaused: false,
                bpm: 144,
                hrDisconnected: false,
                distanceMeters: 2260,
                kcal: 148,
                goalMinutes: mins,
                now: now
            )
            XCTAssertEqual(
                s.goalEnd,
                s.timerStart.addingTimeInterval(Double(mins) * 60),
                "进度环结束时间必须等于 timerStart + goalMinutes * 60"
            )
            XCTAssertEqual(s.paceText, "5'36\"")
        }

        let noGoal = CardioLiveActivityLogic.makeState(
            elapsed: 300,
            isPaused: false,
            bpm: 130,
            hrDisconnected: false,
            distanceMeters: 0,
            kcal: 30,
            goalMinutes: nil,
            now: now
        )
        XCTAssertNil(noGoal.goalEnd, "没设目标时不应计算 goalEnd，收起态不显示进度环")
        XCTAssertNil(noGoal.paceText)
    }

    func testClockFormat() {
        XCTAssertEqual(CardioLiveActivityLogic.clock(1458), "24:18")
        XCTAssertEqual(CardioLiveActivityLogic.clock(3725), "1:02:05")
        XCTAssertEqual(CardioLiveActivityLogic.km(3860), "3.86")
    }

    // MARK: - 控制器：结束 / 放弃后实时活动一定关掉（单测环境里只验证状态，不会真开系统活动）

    func testControllerLiveStateFollowsSession() async {
        let c = CardioController(defaults: UserDefaults(suiteName: "cardio-live-activity-tests")!, activateWatchSession: false)
        await c.startSession(sport: .indoorCycle, deviceMode: .phoneOnly, goalMinutes: 20, at: now)
        c.advanceTick(now: now.addingTimeInterval(65))
        let s = c.liveActivityState
        XCTAssertFalse(s.isPaused)
        XCTAssertEqual(s.goalMinutes, 20)
        c.togglePause(at: now.addingTimeInterval(66))
        XCTAssertTrue(c.liveActivityState.isPaused)
        c.discardSession(reason: "test")
        XCTAssertFalse(c.isActive)
    }

    // MARK: - 打开记录：纯有氧用新版详情页

    func testPureCardioWorkoutOpensCardioDetail() {
        var w = Workout()
        w.parts = ["有氧"]
        w.title = "动感单车"
        w.exercises = [Exercise(name: "单车", sets: [SetRow(min: "25")])]
        w.note = "AirPods · 均心率 100 bpm · 5 kcal"
        XCTAssertEqual(WorkoutEditorRoute.route(for: w), .cardioDetail)
        XCTAssertEqual(WorkoutEditorRoute.sport(for: w), .indoorCycle)
        XCTAssertEqual(WorkoutEditorRoute.metricChips(from: w.note), ["AirPods", "均心率 100 bpm", "5 kcal"])
    }

    func testMixedOrEmptyWorkoutKeepsEntryView() {
        var mixed = Workout()
        mixed.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "60", r: "8")]), Exercise(name: "跑步", sets: [SetRow(min: "10")])]
        XCTAssertEqual(WorkoutEditorRoute.route(for: mixed), .entry)
        XCTAssertEqual(WorkoutEditorRoute.route(for: Workout()), .entry, "新开的空训练还是用记录页")
    }

    func testSportFallsBackToExerciseNameAndMergedNote() {
        var w = Workout()
        w.exercises = [Exercise(name: "跑步", sets: [SetRow(min: "30")])]
        XCTAssertEqual(WorkoutEditorRoute.sport(for: w), .outdoorRun)
        XCTAssertEqual(WorkoutEditorRoute.metricChips(from: "户外跑步: Apple Watch · 3.86 km · 268 kcal"), ["Apple Watch", "3.86 km", "268 kcal"])
        XCTAssertEqual(WorkoutEditorRoute.metricChips(from: "今天状态不错"), [])
    }
}
