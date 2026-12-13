import XCTest
@testable import XTraining

final class PR5ProgressRedesignTests: XCTestCase {
    private func makeWorkout(date: String, part: String, exercise: String, sets: [(Double, Double)]) -> Workout {
        var w = Workout()
        w.date = date
        w.parts = [part]
        var ex = Exercise(name: exercise)
        ex.sets = sets.map { SetRow(w: fmtNum($0.0), r: fmtNum($0.1)) }
        w.exercises = [ex]
        return w
    }

    func testPetalProgressImprovedUntrainedAndPendingCompare() {
        let workouts = [
            // 胸：本月练了 3 次，第 2 次比第 1 次强（加次数），第 3 次退步 → 1/2 有进步 (50%)
            makeWorkout(date: "2026-12-01", part: "胸", exercise: "卧推", sets: [(80, 8)]),
            makeWorkout(date: "2026-12-05", part: "胸", exercise: "卧推", sets: [(80, 10)]),
            makeWorkout(date: "2026-12-09", part: "胸", exercise: "卧推", sets: [(75, 8)]),
            // 背：上月练过一次，本月练 1 次重量更大但次数略少、估算 1RM 更高（100×6 e1=120 > 90×8 e1=114）→ 1/1 有进步 (100%)
            makeWorkout(date: "2026-11-28", part: "背", exercise: "高位下拉", sets: [(90, 8)]),
            makeWorkout(date: "2026-12-04", part: "背", exercise: "高位下拉", sets: [(100, 6)]),
            // 肩：本月只练 1 次且无历史 → 待比较
            makeWorkout(date: "2026-12-06", part: "肩", exercise: "哑铃侧平举", sets: [(12, 12)]),
            // 腹肌：本月没练 → 没练
        ]

        let summary = PetalProgressCalculator.compute(workouts: workouts, monthPrefix: "2026-12")
        let chest = summary.parts.first { $0.part == "胸" }
        let back = summary.parts.first { $0.part == "背" }
        let shoulder = summary.parts.first { $0.part == "肩" }
        let abs = summary.parts.first { $0.part == "腹肌" }

        XCTAssertEqual(chest?.status, .measured(improved: 1, total: 2))
        XCTAssertEqual(back?.status, .measured(improved: 1, total: 1))
        XCTAssertEqual(shoulder?.status, .pendingCompare)
        XCTAssertEqual(abs?.status, .untrained)
    }

    func testBodyAgeComputationAndTopImprovement() {
        let report = BodyAgeEngine.compute(
            input: BodyAgeInput(
                chronologicalAge: 34,
                vo2Max: 44,
                restingHR: 56,
                hrvMS: 58,
                sleepMinutes: 460,
                weeklySets: 42,
                dailySteps: 9000,
                bodyFatPercent: 22,
                abnormalLabCount: 1,
                abnormalLabHint: "血脂偏高",
                proteinGapGrams: 30
            ),
            updatedDay: "2026-12-13",
            isChinese: true
        )
        XCTAssertLessThan(report.bodyAge, 34, "Healthy cardio/HRV/sleep metrics should lower body age below chronological age")
        XCTAssertEqual(report.factors.count, 7)
        XCTAssertEqual(report.history12Weeks.count, 12)
        XCTAssertNotNil(report.topImprovementTitle)
        XCTAssertNotNil(report.topImprovementDetail)
    }

    func testWorkoutIntensityTierBreakpoints() {
        XCTAssertEqual(WorkoutIntensityTier.evaluate(score: 0.25).tier, .easy)
        XCTAssertEqual(WorkoutIntensityTier.evaluate(score: 0.50).tier, .moderate)
        XCTAssertEqual(WorkoutIntensityTier.evaluate(score: 0.72).tier, .high)
        XCTAssertEqual(WorkoutIntensityTier.evaluate(score: 0.90).tier, .extreme)
    }
}
