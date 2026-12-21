import XCTest
@testable import XTraining

/// 训练进步判定统一（方案「训练逻辑优化-加重减重颜色」）：全 App 一把尺子
final class ProgressJudgeTests: XCTestCase {
    private func sets(_ xs: [(String, String)], tags: [String?] = []) -> [SetRow] {
        xs.enumerated().map { i, x in SetRow(w: x.0, r: x.1, tag: i < tags.count ? tags[i] : nil) }
    }
    private func best(_ w: Double, _ r: Double) -> ProgressJudge.Best { .init(weight: w, reps: r) }
    private func workout(_ date: String, _ name: String, _ s: [SetRow], part: String = "腿") -> Workout {
        var w = Workout()
        w.date = date
        w.parts = [part]
        w.exercises = [Exercise(name: name, sets: s)]
        return w
    }

    // MARK: ② 什么算进步

    /// 100kg×5 → 95kg×12：力量分 116.7 → 133，算进步；首页、记录页、进步页花瓣、渐进超负荷页结论一致
    func testLighterButManyMoreRepsIsProgressEverywhere() {
        let prev = sets([("100", "5")]), cur = sets([("95", "12")])
        XCTAssertEqual(ProgressJudge.verdict(cur, prev), .up)

        // 训练日志 / 首页今日卡用的 trend()
        XCTAssertEqual(trend(Exercise(name: "深蹲", sets: cur), Exercise(name: "深蹲", sets: prev)), .up)

        // 渐进超负荷页
        let pts = Overload.points("深蹲", part: "腿", in: [workout("2026-12-01", "深蹲", prev), workout("2026-12-08", "深蹲", cur)])
        XCTAssertEqual(pts.count, 2)
        XCTAssertEqual(Overload.state(pts[1], pts[0]), .done)

        // 进步页花瓣
        let summary = PetalProgressCalculator.compute(
            workouts: [workout("2026-12-01", "深蹲", prev), workout("2026-12-08", "深蹲", cur)],
            monthPrefix: "2026-12"
        )
        XCTAssertEqual(summary.parts.first { $0.part == "腿" }?.status, .measured(improved: 1, total: 1))

        // 首页今日卡右侧文字：减重但进步 → 不写「−5 kg」，直接写结论 ↑
        let d = TodayTraining.deltaDisplay(today: cur, previous: prev, allTimeBestBeforeToday: 120, inLb: false)
        XCTAssertEqual(d?.text.hasPrefix("↑"), true, d?.text ?? "nil")
    }

    func testThresholdHalfPercent() {
        // 102.5×7 = 126.4 vs 100×8 = 126.7：差不到 0.5% → 持平
        XCTAssertEqual(ProgressJudge.verdict(best(102.5, 7), best(100, 8)), .same)
        // 105×8 比 100×8 高 5% → 进步
        XCTAssertEqual(ProgressJudge.verdict(best(105, 8), best(100, 8)), .up)
        // 110×3 = 121 vs 100×8 = 126.7 → 退步（更重但少做太多）
        XCTAssertEqual(ProgressJudge.verdict(best(110, 3), best(100, 8)), .down)
        XCTAssertEqual(ProgressJudge.verdict(nil, best(100, 8)), .none)
        XCTAssertEqual(ProgressJudge.verdict(best(100, 8), nil), .none)
    }

    func testSameWeightMoreRepsAlwaysProgress() {
        XCTAssertEqual(ProgressJudge.verdict(best(100, 9), best(100, 8)), .up)
        XCTAssertEqual(ProgressJudge.verdict(best(100, 7), best(100, 8)), .down)
        // 次数超过力量分上限（15）也照样算：侧平举 10kg×20 vs 10kg×16
        XCTAssertEqual(ProgressJudge.verdict(best(10, 20), best(10, 16)), .up)
        XCTAssertEqual(ProgressJudge.verdict(best(10, 16), best(10, 20)), .down)
        XCTAssertEqual(ProgressJudge.verdict(best(100, 8), best(100, 8)), .same)
    }

    // MARK: 热身 / 递减组不参与比较

    func testWarmupAndDropSetsDoNotAffectVerdict() {
        // 这次热身组很轻、递减组次数很少；上次没有热身。正式组一样 → 持平
        let cur = sets([("40", "10"), ("100", "8"), ("100", "8"), ("60", "6")], tags: ["W", nil, nil, "D"])
        let prev = sets([("100", "8"), ("100", "8")])
        XCTAssertEqual(ProgressJudge.verdict(cur, prev), .same)
        // 热身组比正式组还重（比如试重）也不算最好一组
        let heavyWarm = sets([("120", "5"), ("100", "8")], tags: ["W", nil])
        XCTAssertEqual(ProgressJudge.best(heavyWarm), best(100, 8))
        XCTAssertEqual(trend(Exercise(name: "深蹲", sets: cur), Exercise(name: "深蹲", sets: prev)), .same)
    }

    func testWorkingSetsAlignWithLastWorkingSets() {
        let cur = sets([("60", "10"), ("102.5", "8"), ("102.5", "7")], tags: ["W", nil, nil])
        let prev = sets([("40", "10"), ("60", "10"), ("100", "8"), ("100", "8")], tags: ["W", "W", nil, nil])
        // 第 1 个正式组对上次第 1 个正式组（不是上次的第 2 个热身组）
        XCTAssertEqual(ProgressJudge.alignedPrevious(at: 1, in: cur, previous: prev)?.w, "100")
        XCTAssertEqual(ProgressJudge.alignedPrevious(at: 2, in: cur, previous: prev)?.w, "100")
        // 热身组对热身组（只显示，不比较）
        XCTAssertEqual(ProgressJudge.alignedPrevious(at: 0, in: cur, previous: prev)?.w, "40")
        XCTAssertEqual(ProgressJudge.workingIndex(at: 2, in: cur), 1)
        XCTAssertNil(ProgressJudge.workingIndex(at: 0, in: cur))
    }

    // MARK: ① 每组颜色：重量、次数各自比，同时显示

    func testSetTrendsShowWeightAndRepsTogether() {
        let t = ProgressJudge.setTrends(SetRow(w: "102.5", r: "7"), SetRow(w: "100", r: "8"))
        XCTAssertEqual(t.weight, .up)
        XCTAssertEqual(t.reps, .down)   // 重量变了，次数的涨跌照样显示
        let same = ProgressJudge.setTrends(SetRow(w: "102.5", r: "8"), SetRow(w: "100", r: "8"))
        XCTAssertEqual(same.reps, .same)
        // 热身组不比较
        let w = ProgressJudge.setTrends(SetRow(w: "60", r: "10", tag: "W"), SetRow(w: "40", r: "10", tag: "W"))
        XCTAssertEqual(w.weight, .none)
        XCTAssertEqual(w.reps, .none)

        XCTAssertEqual(ProgressJudge.deltaLabel(cur: 102.5, prev: 100, isWeight: true, inLb: false), "+2.5")
        XCTAssertEqual(ProgressJudge.deltaLabel(cur: 75, prev: 80, isWeight: true, inLb: false), "−5")
        XCTAssertEqual(ProgressJudge.deltaLabel(cur: 7, prev: 8, isWeight: false, inLb: false), "−1")
        XCTAssertEqual(ProgressJudge.deltaLabel(cur: 8, prev: 8, isWeight: false, inLb: false), "=")
    }

    // MARK: ③ 下次练多少（双进阶）

    func testRepRangeFromTemplateOrDefault() {
        XCTAssertEqual(ProgressJudge.parseRange("6-8"), .init(low: 6, high: 8))
        XCTAssertEqual(ProgressJudge.parseRange("8–12"), .init(low: 8, high: 12))
        XCTAssertEqual(ProgressJudge.parseRange("10"), .init(low: 10, high: 10))
        XCTAssertNil(ProgressJudge.parseRange(""))
        XCTAssertEqual(ProgressJudge.defaultRange(for: "深蹲"), .init(low: 6, high: 10))
        XCTAssertEqual(ProgressJudge.defaultRange(for: "腿屈伸"), .init(low: 10, high: 15))
        XCTAssertEqual(ProgressJudge.defaultRange(for: "哑铃侧平举"), .init(low: 12, high: 20))

        var cy = Cycle()
        cy.plans = [[PrepEx(name: "深蹲", sets: 4, reps: "6-8")], []]
        XCTAssertEqual(ProgressJudge.templateReps(for: "深蹲", cycle: cy), "6-8")
        XCTAssertEqual(ProgressJudge.repRange(for: "深蹲", template: ProgressJudge.templateReps(for: "深蹲", cycle: cy)), .init(low: 6, high: 8))
        XCTAssertEqual(ProgressJudge.repRange(for: "腿屈伸", template: ProgressJudge.templateReps(for: "腿屈伸", cycle: cy)), .init(low: 10, high: 15))
    }

    /// 6–8 区间、上次 4 组都做满 8 次 → 加 2.5 kg，次数回到 6
    func testFullRangeAddsWeight() {
        let range = ProgressJudge.RepRange(low: 6, high: 8)
        let last = sets([("60", "10"), ("100", "8"), ("100", "8"), ("100", "8"), ("100", "8")], tags: ["W"])
        let t = ProgressJudge.nextTarget(history: [last], range: range, name: "深蹲", inLb: false)
        XCTAssertEqual(t.kind, .addWeight)
        XCTAssertEqual(t.weight ?? 0, 102.5, accuracy: 0.001)
        XCTAssertEqual(t.range.low, 6)
        // 哑铃按最小档 2 kg
        let db = ProgressJudge.nextTarget(history: [sets([("20", "12"), ("20", "12")])], range: .init(low: 8, high: 12), name: "哑铃卧推", inLb: false)
        XCTAssertEqual(db.weight ?? 0, 22, accuracy: 0.001)
    }

    func testNotFullRangeKeepsWeightAddsReps() {
        let t = ProgressJudge.nextTarget(history: [sets([("100", "8"), ("100", "7"), ("100", "6")])],
                                         range: .init(low: 6, high: 8), name: "深蹲", inLb: false)
        XCTAssertEqual(t.kind, .addReps)
        XCTAssertEqual(t.weight ?? 0, 100, accuracy: 0.001)
    }

    func testFirstTimeHasNoWeight() {
        let t = ProgressJudge.nextTarget(history: [], range: .init(low: 6, high: 8), name: "深蹲", inLb: false)
        XCTAssertEqual(t.kind, .first)
        XCTAssertNil(t.weight)
    }

    /// 连续 3 次退步 → 建议减 10%（蓝色减载），减下来那次不算退步
    func testThreeDownsSuggestDeload() {
        let hist = [("50", "12"), ("50", "11"), ("50", "10"), ("50", "9")].map { sets([$0]) }
        XCTAssertEqual(ProgressJudge.downStreak(hist.map { ProgressJudge.best($0) }), 3)
        XCTAssertTrue(ProgressJudge.deloadDue(hist.map { ProgressJudge.best($0) }))
        let t = ProgressJudge.nextTarget(history: hist, range: .init(low: 10, high: 15), name: "腿屈伸", inLb: false)
        XCTAssertEqual(t.kind, .deload)
        XCTAssertEqual(t.weight ?? 0, 45, accuracy: 0.001)

        let vs = ProgressJudge.verdicts([best(50, 12), best(50, 11), best(50, 10), best(50, 9), best(45, 12)])
        XCTAssertEqual(vs, [.none, .down, .down, .down, .deload])
        // 减载后重新计数，下一次再涨就是进步
        let after = ProgressJudge.verdicts([best(50, 12), best(50, 11), best(50, 10), best(50, 9), best(45, 12), best(50, 12)])
        XCTAssertEqual(after.last, .up)
        // 渐进超负荷页也认减载
        let pts = [best(50, 12), best(50, 11), best(50, 10), best(50, 9), best(45, 12)].enumerated().map {
            Overload.Pt(date: "2026-12-0\($0.offset + 1)", w: $0.element.weight, r: $0.element.reps)
        }
        XCTAssertEqual(Overload.states(pts).last, .deload)
        // 只退步 2 次还不到减载
        XCTAssertFalse(ProgressJudge.deloadDue([best(50, 12), best(50, 11), best(50, 10)]))
    }

    func testVerdictColorsAreUnified() {
        XCTAssertEqual(ProgressVerdict.up.trend, .up)
        XCTAssertEqual(ProgressVerdict.deload.trend, .none)   // 减载不算退步
        XCTAssertEqual(ProgressColor.verdict(.up), ProgressColor.up)
        XCTAssertEqual(ProgressColor.verdict(.down), ProgressColor.down)
        XCTAssertEqual(ProgressColor.verdict(.deload), ProgressColor.deload)
        XCTAssertEqual(Tone.up, ProgressColor.up)
        XCTAssertEqual(TrendColor.down, ProgressColor.down)
    }
}
