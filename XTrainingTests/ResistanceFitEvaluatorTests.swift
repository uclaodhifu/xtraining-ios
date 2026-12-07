import XCTest
@testable import XTraining

final class ResistanceFitEvaluatorTests: XCTestCase {

    private func makeResult(
        modality: EquipmentModality = .plateLoadedLever,
        pattern: CurvePattern = .descending,
        lengthenedMatch: Double? = 90,
        peakWarning: String? = nil,
        startPct: Double = 100,
        endPct: Double = 60,
        rotationDeg: Double? = 48,
        trackingQualityNote: String? = nil
    ) -> ResistanceAnalysisResult {
        let pts = (0..<21).map { i -> ResistancePoint in
            let t = Double(i) / 20
            return ResistancePoint(romPercent: t * 100, resistancePct: startPct + (endPct - startPct) * t, muscleForcePct: nil)
        }
        var r = ResistanceAnalysisResult(
            modality: modality,
            curvePattern: pattern,
            peakRomPercent: startPct >= endPct ? 0 : 100,
            dropoffPercent: abs(startPct - endPct),
            points: pts,
            matchedMachineId: nil,
            camWarning: nil,
            coachingSummary: "测试",
            lengthenedMatch: lengthenedMatch,
            peakWarning: peakWarning,
            trackingStability: 0.95,
            reps: 3
        )
        r.startResistancePct = startPct
        r.endResistancePct = endPct
        r.rotationDeg = rotationDeg
        r.trackingQualityNote = trackingQualityNote
        return r
    }

    func testGoodFitAllPass() throws {
        let r = makeResult(lengthenedMatch: 90, peakWarning: nil, rotationDeg: 48)
        let fit = try XCTUnwrap(ResistanceFitEvaluator.evaluate(r, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fit.level, .good)
        XCTAssertGreaterThanOrEqual(fit.score, 75)
        XCTAssertEqual(fit.score, 95)
        XCTAssertEqual(fit.headline, String(localized: "Good fit"))
        XCTAssertEqual(fit.subline, String(localized: "Great match"))
        XCTAssertEqual(fit.reasons.count, 3)
        XCTAssertTrue(fit.reasons.allSatisfy { $0.mark == .pass })
        XCTAssertEqual(fit.tip, String(localized: "Keep your current seat and stance"))
    }

    func testOkFit() throws {
        // 60*0.5 + 60*0.2 + 70*0.3 = 30 + 12 + 21 = 63 → ok（三项都是 !，共 ≥2 处可调）
        let r1 = makeResult(lengthenedMatch: 60, peakWarning: "顶峰位发虚：顶端阻力较低", endPct: 35, rotationDeg: 30)
        let fit1 = try XCTUnwrap(ResistanceFitEvaluator.evaluate(r1, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fit1.score, 63)
        XCTAssertEqual(fit1.level, .ok)
        XCTAssertEqual(fit1.headline, String(localized: "Fair fit"))
        XCTAssertEqual(fit1.subline, String(localized: "Workable, 2 areas to tweak"))
        XCTAssertEqual(fit1.tip, String(localized: "Pause 1s at the top"))
    }

    func testSublineFailPlusWarnAndSingleIssue() throws {
        // 1 处 ✕（发力 50）+ 1 处 !（顶端发虚）+ 1 处 ✓（幅度 48°）→ ✕+! 共 2 处 → "能练，但有两处可以调"
        let rTwo = makeResult(lengthenedMatch: 50, peakWarning: "顶峰位发虚：顶端阻力较低", endPct: 35, rotationDeg: 48)
        let fitTwo = try XCTUnwrap(ResistanceFitEvaluator.evaluate(rTwo, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fitTwo.subline, String(localized: "Workable, 2 areas to tweak"))

        // 只有 1 处 !（顶端发虚），其余 ✓
        let rOne = makeResult(lengthenedMatch: 85, peakWarning: "顶峰位发虚：顶端阻力较低", endPct: 35, rotationDeg: 48)
        let fitOne = try XCTUnwrap(ResistanceFitEvaluator.evaluate(rOne, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fitOne.subline, String(localized: "Workable, 1 area to tweak"))
    }

    func testGoodThreshold75Boundary() throws {
        // 70*0.5 + 60*0.2 + 100*0.3 = 35 + 12 + 30 = 77 → good（验证 75 分界）
        let r2 = makeResult(lengthenedMatch: 70, peakWarning: "顶峰位发虚：顶端阻力较低", endPct: 35, rotationDeg: 48)
        let fit2 = try XCTUnwrap(ResistanceFitEvaluator.evaluate(r2, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fit2.score, 77)
        XCTAssertEqual(fit2.level, .good)
        XCTAssertEqual(fit2.headline, String(localized: "Good fit"))
    }

    func testPoorFitMultipleFailures() throws {
        // 40*0.5 + 40*0.2 + 40*0.3 = 40 → poor，三项均 fail (≥2)
        let r = makeResult(pattern: .ascending, lengthenedMatch: 40, peakWarning: "顶峰位过载：快做完时太重", startPct: 45, endPct: 100, rotationDeg: 22)
        let fit = try XCTUnwrap(ResistanceFitEvaluator.evaluate(r, muscleTitle: "胸大肌（推）"))
        XCTAssertEqual(fit.score, 40)
        XCTAssertEqual(fit.level, .poor)
        XCTAssertEqual(fit.headline, String(localized: "Poor fit"))
        XCTAssertEqual(fit.subline, String(localized: "2 mismatches"))
        XCTAssertTrue(fit.reasons.allSatisfy { $0.mark == .fail })
        XCTAssertTrue(fit.tip.hasPrefix("座椅调低一档") || fit.tip.hasPrefix("Lower the seat one notch"), fit.tip)
        XCTAssertTrue(fit.tip.contains("胸口") || fit.tip.lowercased().contains("chest"), fit.tip)
    }

    func testSelectorizedCamUses7030WeightsAndSkipsRom() throws {
        // 80*0.7 + 60*0.3 = 56 + 18 = 74 → ok
        let r = makeResult(modality: .selectorizedCam, lengthenedMatch: 80, peakWarning: "顶峰位发虚", rotationDeg: nil)
        let fit = try XCTUnwrap(ResistanceFitEvaluator.evaluate(r, muscleTitle: "股四头肌"))
        XCTAssertEqual(fit.score, 74)
        XCTAssertEqual(fit.level, .ok)
        XCTAssertEqual(fit.reasons[2].mark, .pass)
        XCTAssertEqual(fit.reasons[2].title, String(localized: "Typical model curve"))
    }

    func testReturnsNilWhenUnreadable() {
        let unreadable = makeResult(lengthenedMatch: 90, trackingQualityNote: "只看到杠杆转了 8°")
        XCTAssertNil(ResistanceFitEvaluator.evaluate(unreadable, muscleTitle: "背阔肌 / 中背"))
    }

    func testReturnsNilWhenMissingMuscle() {
        let noMuscle = makeResult(lengthenedMatch: nil, trackingQualityNote: nil)
        XCTAssertNil(ResistanceFitEvaluator.evaluate(noMuscle, muscleTitle: nil))
    }
}
