import XCTest
import CoreGraphics
@testable import XTraining

final class BodyLeverageTests: XCTestCase {

    // 1. 关节力臂：关节 (0,0)，手腕 (1,0)，力方向竖直向下 → d = 1；力方向水平 → d = 0
    func testMomentArmPerpendicularAndParallel() {
        let j = CGPoint(x: 0, y: 0)
        let w = CGPoint(x: 1, y: 0)
        XCTAssertEqual(BodyLeverageAnalyzer.momentArm(joint: j, point: w, forceDir: CGVector(dx: 0, dy: -1)), 1.0, accuracy: 1e-6)
        XCTAssertEqual(BodyLeverageAnalyzer.momentArm(joint: j, point: w, forceDir: CGVector(dx: 1, dy: 0)), 0.0, accuracy: 1e-6)
    }

    // 2. 力方向沿轨迹切线：手沿半径 1 的圆绕 (0,0) 转 → d 恒 ≈ 1
    func testTangentForceOnUnitCircleHasConstantMomentArm() throws {
        let j = CGPoint(x: 0, y: 0)
        let n = 40
        var frames: [TrackedFrame] = []
        for i in 0..<n {
            let rad = Double(i) * (60.0 / Double(n - 1)) * .pi / 180.0
            let w = CGPoint(x: CGFloat(cos(rad)), y: CGFloat(sin(rad)))
            let pose = BodyPose(shoulder: j, elbow: CGPoint(x: w.x * 0.5, y: w.y * 0.5), wrist: w)
            frames.append(TrackedFrame(time: Double(i) / 30, weight: w, hand: w, body: pose))
        }
        let input = PhysicsInput(modality: .plateLinkage, frames: frames, muscleProfile: .backRow)
        let rom = (0..<n).map { Double($0) / Double(n - 1) * 100 }
        let machine = Array(repeating: 100.0, count: 21)
        let body = try XCTUnwrap(BodyLeverageAnalyzer.analyze(input: input, machineCurve: machine, romPerFrame: rom, endFrameIndex: n - 1))
        XCTAssertEqual(body.armEndPct, 100, accuracy: 5)
        for v in body.jointTorquePct {
            XCTAssertEqual(v, 100, accuracy: 5)
        }
    }

    // 3. 机器阻力恒定、d 从 1 线性降到 0.5 → armEndPct ≈ 50，jointTorquePct 末点 ≈ 50，结论取第 1 条
    func testConstantMachineWithHalvingMomentArm() throws {
        let j = CGPoint(x: 0, y: 0)
        let n = 41
        var frames: [TrackedFrame] = []
        for i in 0..<n {
            let t = Double(i) / Double(n - 1)
            let x = 1.0 - 0.5 * t // 自由重量力竖直向下，水平距离 d = x 从 1.0 降到 0.5
            let w = CGPoint(x: CGFloat(x), y: 0)
            let pose = BodyPose(shoulder: j, elbow: CGPoint(x: CGFloat(x * 0.5), y: 0), wrist: w)
            frames.append(TrackedFrame(time: Double(i) / 30, hand: w, joint: j, body: pose))
        }
        let input = PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .shoulderRaise)
        let rom = (0..<n).map { Double($0) / Double(n - 1) * 100 }
        let machine = Array(repeating: 100.0, count: 21)
        let body = try XCTUnwrap(BodyLeverageAnalyzer.analyze(input: input, machineCurve: machine, romPerFrame: rom, endFrameIndex: n - 1))
        XCTAssertEqual(body.armEndPct, 50, accuracy: 2)
        XCTAssertEqual(body.jointTorquePct.last ?? 0, 50, accuracy: 3)
        XCTAssertTrue(
            body.conclusion.contains("力臂只剩一半左右") || body.conclusion.lowercased().contains("down to about half"),
            body.conclusion
        )
    }

    // 4. 肢体比例：肩肘 0.30、肘腕 0.26 → limbRatio ≈ 0.87，label 与 2.4 规则一致
    func testLimbRatioCalculationAndLabel() throws {
        let sh = CGPoint(x: 0.2, y: 0.6)
        let el = CGPoint(x: 0.2, y: 0.3)      // |肩肘| = 0.30
        let wr = CGPoint(x: 0.46, y: 0.3)     // |肘腕| = 0.26 → 0.26 / 0.30 ≈ 0.867
        let n = 20
        let frames = (0..<n).map { i -> TrackedFrame in
            let pose = BodyPose(shoulder: sh, elbow: el, wrist: wr)
            return TrackedFrame(time: Double(i) / 30, hand: wr, joint: sh, body: pose)
        }
        let input = PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .bicepsCurl)
        let rom = (0..<n).map { Double($0) / Double(n - 1) * 100 }
        let body = try XCTUnwrap(BodyLeverageAnalyzer.analyze(input: input, machineCurve: Array(repeating: 100, count: 21), romPerFrame: rom, endFrameIndex: n - 1))
        XCTAssertEqual(body.limbRatio, 0.26 / 0.30, accuracy: 0.01)
        XCTAssertEqual(body.limbRatioLabel, BodyLeverageAnalyzer.limbRatioLabel(ratio: body.limbRatio, isLowerBody: false))
        XCTAssertFalse(body.limbRatioLabel.isEmpty)
        let lbl = body.limbRatioLabel.lowercased()
        XCTAssertTrue(lbl.contains("正常") || lbl.contains("偏") || lbl.contains("average") || lbl.contains("shorter") || lbl.contains("longer"), body.limbRatioLabel)
    }

    // 5. 关节点缺失 > 50% → bodyLeverage == nil，合适度标签「按一般人」
    func testMissingMoreThan50PercentBodyPosesFallsBackToGeneral() throws {
        let n = 20
        let j = CGPoint(x: 0.2, y: 0.6)
        let frames = (0..<n).map { i -> TrackedFrame in
            let pose: BodyPose? = i < 8 ? BodyPose(shoulder: j, elbow: CGPoint(x: 0.3, y: 0.5), wrist: CGPoint(x: 0.5, y: 0.5)) : nil
            return TrackedFrame(time: Double(i) / 30, hand: CGPoint(x: 0.5, y: 0.5), joint: j, body: pose)
        }
        let input = PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .backRow)
        let rom = (0..<n).map { Double($0) / Double(n - 1) * 100 }
        XCTAssertNil(BodyLeverageAnalyzer.analyze(input: input, machineCurve: Array(repeating: 100, count: 21), romPerFrame: rom, endFrameIndex: n - 1))

        let pts = (0..<21).map { ResistancePoint(romPercent: Double($0) * 5, resistancePct: 100 - Double($0) * 2, muscleForcePct: 100 - Double($0) * 2) }
        var res = ResistanceAnalysisResult(modality: .plateLoadedLever, curvePattern: .descending, peakRomPercent: 0, dropoffPercent: 40,
                                           points: pts, matchedMachineId: nil, camWarning: nil, coachingSummary: "开始最重",
                                           lengthenedMatch: 90, peakWarning: nil, trackingStability: 0.9, reps: 3)
        res.rotationDeg = 48
        let fit = try XCTUnwrap(ResistanceFitEvaluator.evaluate(res, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fit.basisLabel, String(localized: "General average"))
    }

    // 6. ResistanceFitEvaluator：有 bodyLeverage 且 armEndPct = 54 → 顶端 ✓，detail 含 "54%"，标签「按你的身材」
    func testFitEvaluatorUsesBodyLeveragePeakAndLabel() throws {
        let pts = (0..<21).map { ResistancePoint(romPercent: Double($0) * 5, resistancePct: 100 - Double($0) * 2, muscleForcePct: 100 - Double($0) * 2) }
        var res = ResistanceAnalysisResult(modality: .plateLoadedLever, curvePattern: .descending, peakRomPercent: 0, dropoffPercent: 40,
                                           points: pts, matchedMachineId: nil, camWarning: nil, coachingSummary: "开始最重",
                                           lengthenedMatch: 88, peakWarning: "顶峰位过载", trackingStability: 0.9, reps: 3)
        res.rotationDeg = 48
        let snap = BodyPoseSnapshot(joint: PlanePoint(x: 0, y: 0), distal: PlanePoint(x: 1, y: 0), forceDir: PlanePoint(x: 0, y: -1))
        res.bodyLeverage = BodyLeverage(
            joint: "肩",
            isLowerBody: false,
            jointTorquePct: (0..<21).map { 100 - Double($0) * 2.3 },
            personalStrengthPct: (0..<21).map { 100 - Double($0) * 2.0 },
            armStartPct: 100,
            armEndPct: 54,
            limbRatio: 0.82,
            limbRatioLabel: "小臂正常",
            keyStart: snap,
            keyEnd: snap,
            conclusion: "结束时肩的力臂只剩一半左右，机器在顶端其实不难，顶峰收缩可以停 1 秒"
        )
        let fit = try XCTUnwrap(ResistanceFitEvaluator.evaluate(res, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fit.basisLabel, String(localized: "Based on your body"))
        XCTAssertEqual(fit.reasons[1].mark, .pass)
        XCTAssertTrue(fit.reasons[1].detail.contains("54%"), fit.reasons[1].detail)
        XCTAssertTrue(
            fit.reasons[0].detail.hasPrefix("按你的臂长算，") || fit.reasons[0].detail.hasPrefix("Based on your arm length,"),
            fit.reasons[0].detail
        )
    }

    // 7. 旧 JSON（无 bodyLeverage）能正常解码
    func testLegacyJSONWithoutBodyLeverageStillDecodes() throws {
        let json = """
        {
          "id": "33333333-3333-3333-3333-333333333333",
          "modality": "freeWeight",
          "curvePattern": "bellShaped",
          "peakRomPercent": 50,
          "dropoffPercent": 40,
          "points": [{"romPercent": 0, "resistancePct": 60}, {"romPercent": 100, "resistancePct": 60}],
          "coachingSummary": "中段最重",
          "createdAt": 0
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ResistanceAnalysisResult.self, from: json)
        XCTAssertNil(decoded.bodyLeverage)
    }

    // 8. 关节角度查表生成个体发力曲线（21 点，归一化到最大 = 100）
    func testPersonalStrengthCurveGeneratedFromJointAngles() throws {
        let sh = CGPoint(x: 0.2, y: 0.8)
        let el = CGPoint(x: 0.2, y: 0.5)
        let n = 21
        let frames = (0..<n).map { i -> TrackedFrame in
            // 肘从伸直 170° 弯到 50°
            let angleRad = (170.0 - Double(i) * 6.0) * .pi / 180.0
            let wr = CGPoint(x: el.x + CGFloat(0.25 * sin(angleRad)), y: el.y + CGFloat(0.25 * cos(angleRad)))
            let pose = BodyPose(shoulder: sh, elbow: el, wrist: wr)
            return TrackedFrame(time: Double(i) / 30, hand: wr, joint: el, body: pose)
        }
        let input = PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .bicepsCurl)
        let rom = (0..<n).map { Double($0) * 5.0 }
        let body = try XCTUnwrap(BodyLeverageAnalyzer.analyze(input: input, machineCurve: Array(repeating: 100, count: 21), romPerFrame: rom, endFrameIndex: n - 1))
        let personal = try XCTUnwrap(body.personalStrengthPct)
        XCTAssertEqual(personal.count, 21)
        XCTAssertEqual(personal.max() ?? 0, 100, accuracy: 0.5)
    }
}
