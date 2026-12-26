import XCTest
@testable import XTraining

final class FourTabsTests: XCTestCase {
    // MARK: 状态分
    func testReadinessGoodSleepAndRestedIsReady() {
        let r = Readiness.compute(sleepMin: 480, sleepGoalMin: 480, restingHR: 58, baselineHR: 60, trainedDays: [2])
        XCTAssertEqual(r.level, .ready)
        // 100×0.45 + 95×0.30 + 95×0.25 = 97.25
        XCTAssertEqual(r.score, 97)
    }

    func testReadinessBadSleepHighHeartRateAndStreakIsEasy() {
        let r = Readiness.compute(sleepMin: 270, sleepGoalMin: 480, restingHR: 68, baselineHR: 60, trainedDays: [1, 2, 3])
        XCTAssertEqual(r.level, .easy)
        XCTAssertLessThan(r.score ?? 100, 60)
    }

    func testReadinessWithoutHealthDataGivesNoNumber() {
        let r = Readiness.compute(sleepMin: nil, sleepGoalMin: 480, restingHR: nil, baselineHR: nil, trainedDays: [])
        XCTAssertNil(r.score)
        XCTAssertEqual(r.level, .unknown)
    }

    func testManualSleepOnlyCountsToday() {
        XCTAssertEqual(Readiness.manualSleep("2026-12-26|420", today: "2026-12-26"), 420)
        XCTAssertNil(Readiness.manualSleep("2026-12-25|420", today: "2026-12-26"))
        XCTAssertNil(Readiness.manualSleep("", today: "2026-12-26"))
    }

    func testReadinessOnlySleepStillScoresAndStaysInRange() {
        for m in stride(from: 1.0, through: 900.0, by: 60) {
            let r = Readiness.compute(sleepMin: m, sleepGoalMin: 480, restingHR: nil, baselineHR: nil, trainedDays: Set(1...7))
            XCTAssertNotNil(r.score)
            XCTAssertTrue((0...100).contains(r.score ?? -1))
        }
    }

    func testReadinessAfterTrainingTodaySaysRest() {
        let r = Readiness.compute(sleepMin: 480, sleepGoalMin: 480, restingHR: 58, baselineHR: 60, trainedDays: [0])
        XCTAssertEqual(r.level, .trained)
        XCTAssertEqual(r.headline(isChinese: true), "今天练过了，好好休息")
    }

    // MARK: 纪录
    private func workout(_ date: String, _ name: String, _ kg: String) -> Workout {
        var w = Workout()
        w.date = date
        w.exercises = [Exercise(name: name, sets: [SetRow(w: kg, r: "5")])]
        return w
    }

    func testWorkoutRecordsSkipFirstTimeAndCountOnlyHeavier() {
        let a = workout("2026-12-01", "深蹲", "100")
        let b = workout("2026-12-05", "深蹲", "100")
        let c = workout("2026-12-08", "深蹲", "102.5")
        let out = WorkoutRecords.compute([c, a, b])
        XCTAssertNil(out[a.id], "第一次练不算破纪录")
        XCTAssertNil(out[b.id], "平纪录不算")
        XCTAssertEqual(out[c.id], 1)
    }

    // MARK: 进步页一句话
    private func summary(_ m: [(String, PetalStatus)]) -> MonthlyPetalSummary {
        MonthlyPetalSummary(
            parts: m.map { PetalPartMetric(part: $0.0, colorHex: 0, status: $0.1, hasRecentPR: false) },
            totalImproved: 1, totalSessions: 2, streakWeeks: 1, averageGainPercent: 0, readyToAddWeightCount: 0
        )
    }

    func testProgressHeadlineNamesFastestAndUntrained() {
        let l = ProgressHeadline.lines(
            for: summary([("胸", .measured(improved: 1, total: 2)), ("腿", .measured(improved: 3, total: 4)), ("背", .untrained), ("腹肌", .untrained)]),
            isChinese: true
        )
        XCTAssertEqual(l.0, "这个月腿进步最快，")
        XCTAssertEqual(l.1, "背可以多练一点。")
    }

    func testProgressHeadlineDoesNotClaimProgressWithoutComparison() {
        let l = ProgressHeadline.lines(for: summary([("胸", .pendingCompare), ("腿", .untrained)]), isChinese: true)
        XCTAssertFalse(l.0.contains("最快"))
        XCTAssertNil(l.1)
        XCTAssertEqual(ProgressHeadline.lines(for: summary([("胸", .untrained)]), isChinese: true).0, "这个月还没练，先练一次。")
    }

    // MARK: 每个首页模块都有去处
    func testEveryModuleHasAPage() {
        XCTAssertEqual(HomeModule.allCases.filter { $0.page == .train }, [.week, .today, .coach, .race])
        XCTAssertEqual(Set(HomeModule.allCases.filter { $0.page == .body }), [.todo, .body, .habits])
        XCTAssertEqual(Set(HomeModule.allCases.filter { $0.page == .elsewhere }), [.musicGlobe, .friends, .log])
    }
}
