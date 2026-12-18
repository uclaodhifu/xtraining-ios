import XCTest
@testable import XTraining

final class PR14CardioStartFlowTests: XCTestCase {

    // MARK: - 1. 顶部分段仅包含 自由 / 目标 / 间歇（不包含计划）

    func testCardioModeHasExactlyThreeCasesWithoutPlan() {
        XCTAssertEqual(CardioMode.allCases, [.open, .goal, .intervals])
        XCTAssertEqual(CardioMode.open.title(isChinese: true), "自由")
        XCTAssertEqual(CardioMode.goal.title(isChinese: true), "目标")
        XCTAssertEqual(CardioMode.intervals.title(isChinese: true), "间歇")
    }

    // MARK: - 2. 间歇配置默认值与阶段切分纯逻辑

    func testIntervalConfigDefaultAndPhaseTransitions() {
        let cfg = CardioIntervalConfig()
        XCTAssertEqual(cfg.fastMinutes, 1)
        XCTAssertEqual(cfg.slowMinutes, 2)
        XCTAssertEqual(cfg.rounds, 6)
        XCTAssertEqual(cfg.totalMinutes, 18)

        // 0s: 第 1/6 轮 快跑
        let p0 = cfg.phase(at: 0)
        XCTAssertEqual(p0.round, 1)
        XCTAssertTrue(p0.isFast)
        XCTAssertEqual(p0.segmentIndex, 0)
        XCTAssertFalse(p0.isCompleted)
        XCTAssertEqual(p0.segmentProgress, 0, accuracy: 0.001)

        // 30s: 第 1/6 轮 快跑过半
        let p30 = cfg.phase(at: 30)
        XCTAssertEqual(p30.round, 1)
        XCTAssertTrue(p30.isFast)
        XCTAssertEqual(p30.segmentProgress, 0.5, accuracy: 0.001)

        // 60s: 切到第 1/6 轮 慢跑
        let p60 = cfg.phase(at: 60)
        XCTAssertEqual(p60.round, 1)
        XCTAssertFalse(p60.isFast)
        XCTAssertEqual(p60.segmentIndex, 1)
        XCTAssertEqual(p60.segmentProgress, 0, accuracy: 0.001)

        // 360s (6 分钟): 第 3/6 轮 快跑开始
        let p360 = cfg.phase(at: 360)
        XCTAssertEqual(p360.round, 3)
        XCTAssertTrue(p360.isFast)
        XCTAssertEqual(p360.segmentIndex, 4)
        XCTAssertEqual(p360.label(isChinese: true), "第 3/6 轮 · 快跑")

        // 1080s (18 分钟): 间歇全部完成
        let done = cfg.phase(at: 1080)
        XCTAssertTrue(done.isCompleted)
        XCTAssertEqual(done.segmentProgress, 1.0, accuracy: 0.001)
        XCTAssertEqual(done.segmentIndex, 12)
    }

    // MARK: - 3. 模式持久化 + 自由/目标/间歇启动目标解析 + 换段递增 intervalSegmentIndex

    @MainActor
    func testCardioControllerModesPersistenceAndIntervalSegmentTrigger() async {
        let suite = "xt.test.cardio.startflow.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let ctrl = CardioController(defaults: defaults, activateWatchSession: false)
        ctrl.setGoal(45, for: .outdoorRun)
        ctrl.setCardioMode(.intervals)
        ctrl.setIntervalConfig(CardioIntervalConfig(fastMinutes: 2, slowMinutes: 3, rounds: 4))

        // 重新实例化验证持久化
        let reloaded = CardioController(defaults: defaults, activateWatchSession: false)
        XCTAssertEqual(reloaded.cardioMode, .intervals)
        XCTAssertEqual(reloaded.intervalConfig, CardioIntervalConfig(fastMinutes: 2, slowMinutes: 3, rounds: 4))
        XCTAssertEqual(reloaded.resolvedGoal(for: .outdoorRun, in: .open), nil)
        XCTAssertEqual(reloaded.resolvedGoal(for: .outdoorRun, in: .goal), 45)
        XCTAssertEqual(reloaded.resolvedGoal(for: .rowing, in: .goal), 30, "未单独设置过目标时，目标模式默认 30 分钟")
        XCTAssertEqual(reloaded.resolvedGoal(for: .outdoorRun, in: .intervals), 20)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        // 自由模式启动：即使项目有默认目标，也必须为 nil
        await reloaded.startSession(sport: .outdoorRun, deviceMode: .phoneOnly, goalMinutes: nil, mode: .open, at: t0)
        XCTAssertEqual(reloaded.activeMode, .open)
        XCTAssertNil(reloaded.goalMinutes)
        XCTAssertNil(reloaded.activeIntervalConfig)

        // 间歇模式启动：推进时间跨过快跑 -> 慢跑边界时 intervalSegmentIndex 递增
        let cfg = CardioIntervalConfig(fastMinutes: 1, slowMinutes: 2, rounds: 3)
        await reloaded.startSession(sport: .outdoorRun, deviceMode: .phoneOnly, goalMinutes: nil, mode: .intervals, intervalConfig: cfg, at: t0)
        XCTAssertEqual(reloaded.activeMode, .intervals)
        XCTAssertEqual(reloaded.goalMinutes, 9)
        XCTAssertEqual(reloaded.intervalSegmentIndex, 0)

        reloaded.advanceTick(now: t0.addingTimeInterval(65))
        XCTAssertEqual(reloaded.intervalSegmentIndex, 1, "跨过快跑进入慢跑时应触发换段计数递增")
        XCTAssertEqual(reloaded.currentIntervalPhase?.isFast, false)

        reloaded.advanceTick(now: t0.addingTimeInterval(185))
        XCTAssertEqual(reloaded.intervalSegmentIndex, 2, "进入第 2 轮快跑时应再次触发换段")
        XCTAssertEqual(reloaded.currentIntervalPhase?.round, 2)
        XCTAssertEqual(reloaded.currentIntervalPhase?.isFast, true)

        reloaded.discardSession(reason: "unit-test")
    }

    // MARK: - 4. 历史有氧记录摘要提取

    func testCardioHistoryHelperExtractsHeroAndGridSummaries() {
        var run = Workout()
        run.date = "2026-12-16"
        run.parts = ["有氧"]
        run.title = "户外跑步"
        run.exercises = [Exercise(name: "跑步", sets: [SetRow(min: "28.67")])]
        run.note = "Apple Watch · 5.10 km · 配速 5'37\" · 均心率 143 bpm · 310 kcal"

        var walk = Workout()
        walk.date = "2026-12-15"
        walk.parts = ["有氧"]
        walk.title = "户外步行"
        walk.exercises = [Exercise(name: "快走", sets: [SetRow(min: "45")])]

        let hero = CardioHistoryHelper.lastSummary(for: .outdoorRun, workouts: [walk, run], isChinese: true, isHero: true)
        XCTAssertEqual(hero, "上次 5.1 km · 28:40 · 配速 5'37\"")

        let gridWalk = CardioHistoryHelper.lastSummary(for: .outdoorWalk, workouts: [walk, run], isChinese: true, isHero: false)
        XCTAssertEqual(gridWalk, "上次 45 分钟")

        let none = CardioHistoryHelper.lastSummary(for: .swimming, workouts: [walk, run], isChinese: true, isHero: false)
        XCTAssertNil(none)
    }
}
