import HealthKit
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

    private func band(_ day: String, hours: Range<Int>, bpm: (Int) -> Double) -> [(date: Date, bpm: Double)] {
        let start = Day.date(day)
        var out: [(date: Date, bpm: Double)] = []
        for h in hours {
            for i in 0..<6 {
                out.append((date: start.addingTimeInterval(Double(h * 3600 + i * 600)), bpm: bpm(h)))
            }
        }
        return out
    }

    func testRestingEstimateUsesLowestReadingsOfTheDay() throws {
        // 夜里 5 小时 56，白天 90
        let rows = RestingEstimate.daily(band("2026-12-26", hours: 0..<20) { $0 < 5 ? 56 : 90 })
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].day, "2026-12-26")
        XCTAssertEqual(rows[0].bpm, 56, accuracy: 0.01)
    }

    func testRestingEstimateSkipsDaysWithOnlyAWorkout() {
        XCTAssertTrue(RestingEstimate.daily(band("2026-12-26", hours: 18..<20) { _ in 130 }).isEmpty)
    }

    func testRestingEstimateNeedsRecentDay() {
        let days = [(day: "2026-12-20", bpm: 60.0), (day: "2026-12-25", bpm: 56.0)]
        XCTAssertEqual(
            RestingEstimate.make(days, today: "2026-12-26", estimated: true),
            RestingEstimate(latest: 56, baseline: 58, estimated: true)
        )
        XCTAssertNil(RestingEstimate.make(days, today: "2026-12-28", estimated: true))
        XCTAssertNil(RestingEstimate.make([], today: "2026-12-26", estimated: true))
    }

    func testInBedOnlyCountsWhenNightHasNoSleep() {
        let inBed = HKCategoryValueSleepAnalysis.inBed.rawValue
        let core = HKCategoryValueSleepAnalysis.asleepCore.rawValue
        let d1 = Day.date("2026-12-25"), d2 = Day.date("2026-12-26")
        let raw = [
            (start: d1, end: d1.addingTimeInterval(8 * 3600), value: inBed),
            (start: d1, end: d1.addingTimeInterval(6 * 3600), value: core),
            (start: d2, end: d2.addingTimeInterval(7 * 3600), value: inBed),
        ]
        let nights = Health.processSleepSamples(raw, days: ["2026-12-25", "2026-12-26"])
        XCTAssertEqual(nights.map { $0.asleep / 3600 }, [6, 7])
    }

    func testAllInkAdoptedOnceAndKeyboardKept() throws {
        let name = "InputModeTests"
        let ud = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { ud.removePersistentDomain(forName: name) }
        func run(_ start: Int?) -> Int {
            ud.removePersistentDomain(forName: name)
            if let start { ud.set(start, forKey: InputMode.key) }
            InputMode.adoptAllInk(ud)
            return ud.integer(forKey: InputMode.key)
        }
        XCTAssertEqual(run(nil), 1)
        XCTAssertEqual(run(0), 1)
        XCTAssertEqual(run(2), 2)
        // 换过一次以后，自己改回「数字手写」不再动
        _ = run(0)
        ud.set(0, forKey: InputMode.key)
        InputMode.adoptAllInk(ud)
        XCTAssertEqual(ud.integer(forKey: InputMode.key), 0)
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
