import XCTest
@testable import XTraining

final class LabParserTests: XCTestCase {
    func testParsesTypicalFiveLineLabReportAndConvertsUnits() {
        let sample = """
        谷丙转氨酶(ALT) 68 U/L 9-50 ↑
        25-羟基维生素D 35.4 nmol/L
        空腹血糖 99 mg/dL
        血尿酸(UA) 456 μmol/L 150-420 ↑
        白蛋白(ALB) 47.0 g/L 40-55
        """
        let items = LabReportParser.parse(text: sample, sex: "male")
        XCTAssertEqual(items.count, 5)

        let byId = Dictionary(uniqueKeysWithValues: items.map { ($0.indicatorId, $0) })

        // 1. ALT 68 U/L (9-50) -> high
        let alt = byId["alt"]
        XCTAssertNotNil(alt)
        XCTAssertEqual(alt?.value, 68.0)
        XCTAssertEqual(alt?.unit, "U/L")
        XCTAssertEqual(alt?.status, .high)

        // 2. 25-羟基维生素D 35.4 nmol/L -> 14.2 ng/mL (< 20 -> low)
        let vd = byId["vit_d"]
        XCTAssertNotNil(vd)
        XCTAssertEqual(vd?.rawValue, 35.4)
        XCTAssertEqual(vd?.unit, "ng/mL")
        XCTAssertEqual(vd?.value ?? 0, 14.2, accuracy: 0.05)
        XCTAssertEqual(vd?.status, .low)

        // 3. 空腹血糖 99 mg/dL -> ÷18 = 5.5 mmol/L (normal)
        let glu = byId["fasting_glucose"]
        XCTAssertNotNil(glu)
        XCTAssertEqual(glu?.unit, "mmol/L")
        XCTAssertEqual(glu?.value ?? 0, 5.5, accuracy: 0.05)
        XCTAssertEqual(glu?.status, .normal)

        // 4. 尿酸 456 μmol/L -> high
        let ua = byId["uric_acid"]
        XCTAssertEqual(ua?.value, 456.0)
        XCTAssertEqual(ua?.status, .high)

        // 5. 白蛋白 47.0 g/L -> normal
        let alb = byId["albumin"]
        XCTAssertEqual(alb?.value, 47.0)
        XCTAssertEqual(alb?.status, .normal)
    }
}

final class PhenoAgeTests: XCTestCase {
    func testPhenoAgeLevine2018ReferenceVectors() {
        // 向量 1：(47, 82, 5.0, 0.06 mg/dL, 35, 88, 12.4, 70, 6.0, 29) ≈ 18.6 (±0.2)
        let young = PhenoAgeCalculator.computeFormula(
            albuminGL: 47,
            creatinineUmolL: 82,
            glucoseMmolL: 5.0,
            crpMgdL: 0.06,
            lymphocytePct: 35,
            mcvFL: 88,
            rdwPct: 12.4,
            alpUL: 70,
            wbc10e9L: 6.0,
            age: 29
        )
        XCTAssertEqual(young, 18.6, accuracy: 0.2)

        // 向量 2：(40, 100, 6.5, 0.5 mg/dL, 25, 95, 14.5, 110, 9, 50) ≈ 61.1 (±0.2)
        let older = PhenoAgeCalculator.computeFormula(
            albuminGL: 40,
            creatinineUmolL: 100,
            glucoseMmolL: 6.5,
            crpMgdL: 0.5,
            lymphocytePct: 25,
            mcvFL: 95,
            rdwPct: 14.5,
            alpUL: 110,
            wbc10e9L: 9.0,
            age: 50
        )
        XCTAssertEqual(older, 61.1, accuracy: 0.2)
    }

    func testPhenoAgeRefusesWhenAnyMarkerMissingAndConvertsCrpMgLToMgdL() {
        let partial = LabReport(
            date: "2026-11-20",
            institution: "体检中心",
            age: 29,
            items: [
                LabIndicatorResult(indicatorId: "albumin", name: "白蛋白", system: .liver, rawValue: 47, rawUnit: "g/L", value: 47, unit: "g/L", status: .normal)
            ]
        )
        let resMissing = PhenoAgeCalculator.evaluate(report: partial)
        XCTAssertNil(resMissing.phenoAge)
        XCTAssertTrue(resMissing.missingIds.contains("hs_crp"))

        // 完整 9 项（hs-CRP 以报告常见的 0.6 mg/L 传入，应自动 ÷10 转为 0.06 mg/dL 算出 ≈ 18.6）
        let full = LabReport(
            date: "2026-11-20",
            institution: "体检中心",
            age: 29,
            items: [
                LabIndicatorResult(indicatorId: "albumin", name: "白蛋白", system: .liver, rawValue: 47, rawUnit: "g/L", value: 47, unit: "g/L", status: .normal),
                LabIndicatorResult(indicatorId: "creatinine", name: "肌酐", system: .kidney, rawValue: 82, rawUnit: "μmol/L", value: 82, unit: "μmol/L", status: .normal),
                LabIndicatorResult(indicatorId: "fasting_glucose", name: "空腹血糖", system: .glucose, rawValue: 5.0, rawUnit: "mmol/L", value: 5.0, unit: "mmol/L", status: .normal),
                LabIndicatorResult(indicatorId: "hs_crp", name: "超敏 CRP", system: .blood, rawValue: 0.6, rawUnit: "mg/L", value: 0.6, unit: "mg/L", status: .normal),
                LabIndicatorResult(indicatorId: "lymphocyte_pct", name: "淋巴细胞%", system: .blood, rawValue: 35, rawUnit: "%", value: 35, unit: "%", status: .normal),
                LabIndicatorResult(indicatorId: "mcv", name: "MCV", system: .blood, rawValue: 88, rawUnit: "fL", value: 88, unit: "fL", status: .normal),
                LabIndicatorResult(indicatorId: "rdw", name: "RDW", system: .blood, rawValue: 12.4, rawUnit: "%", value: 12.4, unit: "%", status: .normal),
                LabIndicatorResult(indicatorId: "alp", name: "ALP", system: .liver, rawValue: 70, rawUnit: "U/L", value: 70, unit: "U/L", status: .normal),
                LabIndicatorResult(indicatorId: "wbc", name: "WBC", system: .blood, rawValue: 6.0, rawUnit: "10^9/L", value: 6.0, unit: "10^9/L", status: .normal),
            ]
        )
        let resFull = PhenoAgeCalculator.evaluate(report: full)
        XCTAssertNotNil(resFull.phenoAge)
        XCTAssertEqual(resFull.phenoAge ?? 0, 18.6, accuracy: 0.2)
    }
}

final class HealthAdviceTests: XCTestCase {
    func testHeavyLegSession36HoursBeforeBloodDrawFlagsExerciseInducedALT() {
        let report = LabReport(
            date: "2026-11-20",
            drawHour: 8,
            institution: "协和体检",
            sex: "male",
            age: 29,
            items: [
                LabIndicatorResult(
                    indicatorId: "alt",
                    name: "谷丙转氨酶",
                    system: .liver,
                    rawValue: 68,
                    rawUnit: "U/L",
                    value: 68,
                    unit: "U/L",
                    printedLow: 9,
                    printedHigh: 50,
                    printedFlag: "↑",
                    status: .high
                )
            ]
        )

        // 抽血时间 2026-11-20 08:00；往前 36 小时是 2026-11-18 20:00 练腿
        let drawDate = report.drawDate
        let legSessionDate = drawDate.addingTimeInterval(-36 * 3600)
        var legWorkout = Workout()
        legWorkout.date = Day.str(legSessionDate)
        legWorkout.parts = ["腿"]
        legWorkout.createdAt = legSessionDate.timeIntervalSince1970 * 1000
        legWorkout.exercises = [
            Exercise(name: "深蹲", sets: [SetRow(w: "120", r: "6"), SetRow(w: "120", r: "6"), SetRow(w: "120", r: "6"), SetRow(w: "120", r: "6")])
        ]

        let advice = HealthTrainingAdvisor.generate(
            report: report,
            workouts: [legWorkout],
            supplements: [],
            weights: []
        )
        let hit = advice.first { $0.id == "exercise_enzyme" }
        XCTAssertNotNil(hit, "抽血前 36 小时练腿 + ALT 偏高应提示可能是练出来的")
        XCTAssertTrue((hit?.detail ?? "").contains("36") || (hit?.title ?? "").contains("练出来") || (hit?.detail ?? "").lowercased().contains("training"))
    }
}
