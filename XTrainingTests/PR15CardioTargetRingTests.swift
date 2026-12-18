import XCTest
@testable import XTraining

final class PR15CardioTargetRingTests: XCTestCase {

    // MARK: - 1. 目标模式圆环进度、百分比、剩余时间、5 分钟刻度与满格锁定

    func testGoalRingProgressPercentRemainingAndTicks() {
        // 30 分钟目标练到 12:34.7 → 41%，剩余 17:25，6 道 5 分钟刻度
        let m = CardioRingMetrics.compute(
            elapsedSeconds: 12 * 60 + 34.7,
            goalMinutes: 30,
            intervalConfig: nil
        )
        XCTAssertEqual(m.outerProgress, (12 * 60 + 34.7) / 1800.0, accuracy: 0.0001)
        XCTAssertNil(m.innerProgress)
        XCTAssertEqual(m.percentInt, 41)
        XCTAssertEqual(m.tickCount, 6)
        XCTAssertFalse(m.goalReached)
        XCTAssertEqual(CardioMetricsFormatter.elapsedTenths(12 * 60 + 34.7), "12:34.7")
        XCTAssertEqual(CardioMetricsFormatter.remainingMMSS(m.remainingSeconds ?? 0), "17:25")

        // 超过 100%：进度锁定满格 1.0，百分比 100%，goalReached = true，计时继续显示实际时长
        let over = CardioRingMetrics.compute(
            elapsedSeconds: 32 * 60 + 15.2,
            goalMinutes: 30,
            intervalConfig: nil
        )
        XCTAssertEqual(over.outerProgress, 1.0, accuracy: 0.0001)
        XCTAssertEqual(over.percentInt, 100)
        XCTAssertEqual(over.remainingSeconds ?? -1, 0, accuracy: 0.001)
        XCTAssertTrue(over.goalReached)
        XCTAssertEqual(CardioMetricsFormatter.elapsedTenths(32 * 60 + 15.2), "32:15.2")
    }

    // MARK: - 2. 自由模式：每 5 分钟走一圈，不显示百分比和剩余时间

    func testOpenModeLoopsEveryFiveMinutesWithoutPercentOrRemaining() {
        let m1 = CardioRingMetrics.compute(elapsedSeconds: 150, goalMinutes: nil, intervalConfig: nil)
        XCTAssertEqual(m1.outerProgress, 0.5, accuracy: 0.0001)
        XCTAssertNil(m1.innerProgress)
        XCTAssertNil(m1.percentInt)
        XCTAssertNil(m1.remainingSeconds)
        XCTAssertFalse(m1.goalReached)
        XCTAssertEqual(m1.tickCount, 5)

        // 第 6 分 15 秒（375s）= 第二圈走过 75s / 300s = 0.25
        let m2 = CardioRingMetrics.compute(elapsedSeconds: 375, goalMinutes: nil, intervalConfig: nil)
        XCTAssertEqual(m2.outerProgress, 0.25, accuracy: 0.0001)
    }

    // MARK: - 3. 间歇模式：外环总进度 + 内环当前段进度

    func testIntervalModeDualRingProgress() {
        let cfg = CardioIntervalConfig(fastMinutes: 1, slowMinutes: 2, rounds: 6) // 总 18 分钟 = 1080s
        // 6 分 30 秒 (390s) = 第 3 轮快跑过半 (30/60 = 0.5)，总进度 390/1080 = 0.3611 -> 36%
        let m = CardioRingMetrics.compute(elapsedSeconds: 390, goalMinutes: 18, intervalConfig: cfg)
        XCTAssertEqual(m.outerProgress, 390.0 / 1080.0, accuracy: 0.0001)
        XCTAssertEqual(m.innerProgress ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(m.percentInt, 36)
        XCTAssertFalse(m.goalReached)
    }

    // MARK: - 4. 控制器扣除暂停时间 + 到达 100% 仅发一次达标通知并继续计时

    @MainActor
    func testControllerGoalReachedFiresOnceDeductingPauseAndKeepsRunning() async {
        let suite = "xt.test.cardio.ring.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let ctrl = CardioController(defaults: defaults, activateWatchSession: false)
        var notifiedGoals: [(Int, CardioSportKind)] = []
        ctrl.onGoalReachedForTesting = { mins, sp in
            notifiedGoals.append((mins, sp))
        }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        await ctrl.startSession(sport: .outdoorRun, deviceMode: .phoneOnly, goalMinutes: 15, mode: .goal, at: t0)

        // 跑 10 分钟后暂停 5 分钟：扣除暂停后已运动仍为 10 分钟，不能提前触发 15 分钟达标
        ctrl.advanceTick(now: t0.addingTimeInterval(600))
        ctrl.togglePause(at: t0.addingTimeInterval(600))
        ctrl.advanceTick(now: t0.addingTimeInterval(900))
        XCTAssertEqual(ctrl.elapsedSeconds, 600, accuracy: 0.01)
        XCTAssertFalse(ctrl.goalReachedFired)
        XCTAssertTrue(notifiedGoals.isEmpty)

        // 恢复后再跑 5 分钟（实际时钟 t0 + 1200s）：已运动 900s = 15 分钟，达标通知触发一次
        ctrl.togglePause(at: t0.addingTimeInterval(900))
        ctrl.advanceTick(now: t0.addingTimeInterval(1200))
        XCTAssertTrue(ctrl.goalReachedFired)
        XCTAssertEqual(notifiedGoals.count, 1)
        XCTAssertEqual(notifiedGoals.first?.0, 15)
        XCTAssertEqual(notifiedGoals.first?.1, .outdoorRun)
        XCTAssertEqual(ctrl.ringMetrics.outerProgress, 1.0, accuracy: 0.001)

        // 继续计时到 16 分钟：通知不重复发，elapsedSeconds 继续增长且弧线保持满格
        ctrl.advanceTick(now: t0.addingTimeInterval(1260))
        XCTAssertEqual(notifiedGoals.count, 1)
        XCTAssertEqual(ctrl.elapsedSeconds, 960, accuracy: 0.01)
        XCTAssertEqual(ctrl.ringMetrics.outerProgress, 1.0, accuracy: 0.001)

        ctrl.discardSession(reason: "unit-test")
    }
}
