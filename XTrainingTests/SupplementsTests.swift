import XCTest
@testable import XTraining

final class SupplementsTests: XCTestCase {
    private let rules = SupplementRules.shared

    func testSameNutrientTotalAndUpperLimitDetection() {
        let d3Primary = Supplement(
            name: "维生素 D3",
            nutrients: [Nutrient(key: "vitD", amount: 2000, unit: "IU")],
            perServing: "粒",
            dose: 1,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 90,
            active: true
        )
        let multi = Supplement(
            name: "复合维生素",
            nutrients: [
                Nutrient(key: "vitD", amount: 1000, unit: "IU"),
                Nutrient(key: "zinc", amount: 15, unit: "mg"),
            ],
            perServing: "片",
            dose: 1,
            slot: .lunch,
            doseSource: .custom,
            remaining: 60,
            active: true
        )

        // 2000 + 1000 = 3000 IU <= 4000 IU UL
        let under = rules.nutrientTotals(for: [d3Primary, multi])
        let vdUnder = under.first { $0.key == "vitD" }
        XCTAssertEqual(vdUnder?.totalAmount, 3000)
        XCTAssertEqual(vdUnder?.upperLimit, 4000)
        XCTAssertEqual(vdUnder?.isOverLimit, false)

        // 改成每天 2 粒 2000 IU + 1000 IU = 5000 IU > 4000 IU UL -> 超上限报警
        var d3High = d3Primary
        d3High.dose = 2
        let over = rules.nutrientTotals(for: [d3High, multi])
        let vdOver = over.first { $0.key == "vitD" }
        XCTAssertEqual(vdOver?.totalAmount, 5000)
        XCTAssertEqual(vdOver?.isOverLimit, true)
    }

    func testIronAndCalciumSameSlotReportsAbsorptionConflict() {
        let iron = Supplement(
            name: "富马酸亚铁",
            nutrients: [Nutrient(key: "iron", amount: 18, unit: "mg")],
            perServing: "粒",
            dose: 1,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 60,
            active: true
        )
        var calcium = Supplement(
            name: "柠檬酸钙",
            nutrients: [Nutrient(key: "calcium", amount: 300, unit: "mg")],
            perServing: "片",
            dose: 1,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 60,
            active: true
        )

        let conflicts = rules.detectConflicts(in: [iron, calcium])
        XCTAssertEqual(conflicts.count, 1, "铁和钙在同一时段应报吸收冲突")
        XCTAssertEqual(conflicts.first?.suggestedSlot, .bedtime)

        // 一键改到睡前后冲突消失
        calcium.slot = .bedtime
        XCTAssertTrue(rules.detectConflicts(in: [iron, calcium]).isEmpty)
    }

    func testDoseRecommendationFromLabReportVitD14Point2() {
        let d3 = Supplement(
            name: "Vitamin D3",
            nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
            perServing: "粒",
            dose: 1,
            slot: .breakfast,
            doseSource: .report,
            remaining: 100,
            active: true
        )
        let rec = rules.recommendDose(for: d3, latestIndicators: ["vit_d": 14.2])
        XCTAssertNotNil(rec)
        XCTAssertEqual(rec?.minAmount, 1000)
        XCTAssertEqual(rec?.maxAmount, 2000)
        XCTAssertEqual(rec?.recheckMonths, 3)
        XCTAssertEqual(rec?.recommendedServings, 2.0)
        XCTAssertTrue((rec?.basis ?? "").contains("NIH"))
    }

    func testRemainingDaysAndRunningLowCalculation() {
        var s = Supplement(
            name: "维生素 D3",
            nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
            perServing: "粒",
            dose: 2,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 96,
            active: true
        )
        XCTAssertEqual(s.remainingDays, 48)
        XCTAssertFalse(s.isRunningLow)

        s.remaining = 12
        XCTAssertEqual(s.remainingDays, 6)
        XCTAssertTrue(s.isRunningLow)
    }

    func testBottleTextParserExtractsNameAmountAndCount() {
        let draft = SupplementBottleParser.parse(text: "Vitamin D3\n2000 IU\n120 Softgels")
        XCTAssertEqual(draft.nutrients.first?.key, "vitD")
        XCTAssertEqual(draft.nutrients.first?.amount, 2000)
        XCTAssertEqual(draft.nutrients.first?.unit, "IU")
        XCTAssertEqual(draft.bottleCount, 120)
        XCTAssertEqual(draft.slot, .breakfast)
    }
}
