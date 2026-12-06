import XCTest
import CoreGraphics
@testable import XTraining

final class ResistanceLinkageTests: XCTestCase {

    private typealias E = ResistancePhysicsEngine

    /// 生成合成多连杆数据：手沿水平直线 s ∈ [0, L] 往返 reps 次（30fps），挂片高度 y = yOfS(s)
    private func makeLinkageFrames(
        L: Double = 0.40,
        reps: Int = 3,
        framesPerRep: Int = 90,
        fps: Double = 30,
        yOfS: (Double) -> Double,
        noiseAmp: Double = 0,
        dropPlateEvery: Int = 0
    ) -> ([TrackedFrame], CGPoint) {
        let h0 = CGPoint(x: 0.20, y: 0.50)
        let p0 = CGPoint(x: 0.70, y: 0.25)
        var frames: [TrackedFrame] = []
        var seed: UInt64 = 42
        func nextRand() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let u = Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
            return (u * 2 - 1) // -1...1
        }

        let total = reps * framesPerRep
        for i in 0..<total {
            let phase = Double(i % framesPerRep) / Double(framesPerRep)
            let t = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let s = L * t
            let y = yOfS(s) + (noiseAmp > 0 ? noiseAmp * L * nextRand() : 0)
            let hand = CGPoint(x: h0.x + CGFloat(s), y: h0.y)
            let plate: CGPoint? = (dropPlateEvery > 0 && i > 0 && i % dropPlateEvery == 0)
                ? nil
                : CGPoint(x: p0.x, y: p0.y + CGFloat(y))
            frames.append(TrackedFrame(time: Double(i) / fps, weight: plate, hand: hand))
        }
        return (frames, p0)
    }

    // 1. y = s − 0.4·s²/L（开始斜率 1、结束 0.2）→ .descending，endResistancePct ≈ 20（±6）
    func testLinkageDescendingCurve() throws {
        let L = 0.40
        let (frames, p0) = makeLinkageFrames(L: L) { s in s - 0.4 * s * s / L }
        var input = PhysicsInput(modality: .plateLinkage, frames: frames, initialWeights: [p0])
        input.shoulderToWristRef = 0.45
        let r = try E.analyze(input)
        XCTAssertEqual(r.curvePattern, .descending)
        XCTAssertEqual(r.endResistancePct ?? 0, 20, accuracy: 6)
        XCTAssertNil(r.trackingQualityNote)
    }

    // 2. y = 0.2·s + 0.4·s²/L → .ascending，startResistancePct ≈ 20（±6）
    func testLinkageAscendingCurve() throws {
        let L = 0.40
        let (frames, p0) = makeLinkageFrames(L: L) { s in 0.2 * s + 0.4 * s * s / L }
        var input = PhysicsInput(modality: .plateLinkage, frames: frames, initialWeights: [p0])
        input.shoulderToWristRef = 0.45
        let r = try E.analyze(input)
        XCTAssertEqual(r.curvePattern, .ascending)
        XCTAssertEqual(r.startResistancePct ?? 0, 20, accuracy: 6)
        XCTAssertNil(r.trackingQualityNote)
    }

    // 3. y = 0.6·s → 平稳（最轻比最重差 < 10%）
    func testLinkageFlatCurve() throws {
        let L = 0.40
        let (frames, p0) = makeLinkageFrames(L: L) { s in 0.6 * s }
        var input = PhysicsInput(modality: .plateLinkage, frames: frames, initialWeights: [p0])
        input.shoulderToWristRef = 0.45
        let r = try E.analyze(input)
        XCTAssertEqual(r.curvePattern, .flat)
        XCTAssertLessThan(r.dropoffPercent, 10)
    }

    // 4. 第 1 组加 ±1% 随机噪声（固定种子）→ 仍是 .descending
    func testLinkageDescendingWithNoise() throws {
        let L = 0.40
        let (frames, p0) = makeLinkageFrames(L: L, yOfS: { s in s - 0.4 * s * s / L }, noiseAmp: 0.01)
        var input = PhysicsInput(modality: .plateLinkage, frames: frames, initialWeights: [p0])
        input.shoulderToWristRef = 0.45
        let r = try E.analyze(input)
        XCTAssertEqual(r.curvePattern, .descending)
    }

    // 5. 20% 帧挂片为 nil → 仍能算出，结果和无缺帧相差 < 8
    func testLinkageWith20PercentMissingPlates() throws {
        let L = 0.40
        let (cleanFrames, p0) = makeLinkageFrames(L: L) { s in s - 0.4 * s * s / L }
        let (noisyFrames, _) = makeLinkageFrames(L: L, yOfS: { s in s - 0.4 * s * s / L }, dropPlateEvery: 5)
        var cleanIn = PhysicsInput(modality: .plateLinkage, frames: cleanFrames, initialWeights: [p0])
        cleanIn.shoulderToWristRef = 0.45
        var missIn = PhysicsInput(modality: .plateLinkage, frames: noisyFrames, initialWeights: [p0])
        missIn.shoulderToWristRef = 0.45

        let rClean = try E.analyze(cleanIn)
        let rMiss = try E.analyze(missIn)
        XCTAssertNil(rMiss.trackingQualityNote)
        XCTAssertEqual(rMiss.endResistancePct ?? 0, rClean.endResistancePct ?? 0, accuracy: 8)
    }

    // 6. 手只走 0.2 倍肩腕距离 → trackingQualityNote != nil
    func testLinkageSmallHandTravelShowsQualityNote() throws {
        let L = 0.10
        let (frames, p0) = makeLinkageFrames(L: L) { s in 0.6 * s }
        var input = PhysicsInput(modality: .plateLinkage, frames: frames, initialWeights: [p0])
        input.shoulderToWristRef = 0.50 // 0.10 / 0.50 = 0.20 < 0.25
        let r = try E.analyze(input)
        XCTAssertNotNil(r.trackingQualityNote)
    }

    // 7. ResistanceFitEvaluator：多连杆 rotationDeg == nil、handTravelRatio = 0.9 → 幅度 ✓「幅度用满了」
    func testFitEvaluatorLinkageUsesHandTravelRatioNotCam() throws {
        let pts = (0..<21).map { ResistancePoint(romPercent: Double($0) * 5, resistancePct: 100 - Double($0) * 2, muscleForcePct: nil) }
        var r = ResistanceAnalysisResult(
            modality: .plateLinkage,
            curvePattern: .descending,
            peakRomPercent: 0,
            dropoffPercent: 40,
            points: pts,
            matchedMachineId: nil,
            camWarning: nil,
            coachingSummary: "开始最重",
            lengthenedMatch: 88,
            peakWarning: nil,
            trackingStability: 0.95,
            reps: 3
        )
        r.rotationDeg = nil
        r.handTravelRatio = 0.9
        let fit = try XCTUnwrap(ResistanceFitEvaluator.evaluate(r, muscleTitle: "背阔肌 / 中背"))
        XCTAssertEqual(fit.reasons.count, 3)
        XCTAssertEqual(fit.reasons[2].mark, .pass)
        XCTAssertEqual(fit.reasons[2].title, String(localized: "Full range of motion"))
        XCTAssertNotEqual(fit.reasons[2].title, String(localized: "Typical model curve"))
    }

    // 8. 旧 JSON（无多连杆新字段）解码正常
    func testLegacyJSONDecodesWithoutLinkageFields() throws {
        let json = """
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "modality": "plateLoadedLever",
          "curvePattern": "descending",
          "peakRomPercent": 0,
          "dropoffPercent": 30,
          "points": [{"romPercent": 0, "resistancePct": 100}, {"romPercent": 100, "resistancePct": 70}],
          "coachingSummary": "开始最重",
          "createdAt": 0
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ResistanceAnalysisResult.self, from: json)
        XCTAssertNil(decoded.handTravelRatio)
        XCTAssertNil(decoded.speedWarning)
        XCTAssertNil(decoded.kinematics)
        XCTAssertNil(decoded.scaleReadings)
    }

    // 9. 空杆自重合并：空杆当量 10、挂片 20 → 总阻力 = 挂片 + 空杆 × 0.5（逐点验证）
    func testEmptyBarMergeFormulaPointByPoint() {
        let plate = (0..<21).map { 1.0 - Double($0) * 0.02 }
        let empty = (0..<21).map { 0.4 + Double($0) * 0.01 }
        let merged = ResistanceCalibration.mergeEmptyBar(plateCurve: plate, emptyCurve: empty, emptyBarKg: 10, plateLoadKg: 20)
        XCTAssertEqual(merged.count, 21)
        for i in 0..<21 {
            XCTAssertEqual(merged[i], plate[i] + empty[i] * 0.5, accuracy: 1e-9)
        }
    }

    // 10. 发力段 0.5 秒 → 有「动作有点快」提示；1.5 秒 → 没有
    func testSpeedWarningTriggersWhenFastAndClearsWhenSlow() throws {
        let L = 0.40
        // 发力段 = 半个周期：framesPerRep = 30 @ 30fps → 发力 0.5 秒
        let (fastFrames, p0) = makeLinkageFrames(L: L, reps: 3, framesPerRep: 30, fps: 30) { s in 0.6 * s }
        var fastIn = PhysicsInput(modality: .plateLinkage, frames: fastFrames, initialWeights: [p0])
        fastIn.shoulderToWristRef = 0.45
        let rFast = try E.analyze(fastIn)
        XCTAssertNotNil(rFast.speedWarning)
        XCTAssertTrue(
            rFast.speedWarning?.contains("动作有点快") == true
                || rFast.speedWarning?.lowercased().contains("fast") == true,
            rFast.speedWarning ?? ""
        )

        // framesPerRep = 90 @ 30fps → 发力 1.5 秒
        let (slowFrames, _) = makeLinkageFrames(L: L, reps: 3, framesPerRep: 90, fps: 30) { s in 0.6 * s }
        var slowIn = PhysicsInput(modality: .plateLinkage, frames: slowFrames, initialWeights: [p0])
        slowIn.shoulderToWristRef = 0.45
        let rSlow = try E.analyze(slowIn)
        XCTAssertNil(rSlow.speedWarning)
    }

    // 11. 圆拟合：半径 1 的 60° 圆弧加 1% 噪声 → 圆心误差 < 0.03
    func testPivotFinderCircleFitWithNoise() throws {
        let trueCenter = CGPoint(x: 0.3, y: 0.4)
        let r = 1.0
        var seed: UInt64 = 12345
        func nextNoise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let u = Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
            return (u * 2 - 1) * 0.005 // ±0.5% (~1% peak-to-peak)
        }
        let pts: [CGPoint] = (0..<60).map { i in
            let rad = Double(i) * .pi / 180.0
            let rr = r + nextNoise()
            return CGPoint(x: trueCenter.x + CGFloat(rr * cos(rad)),
                           y: trueCenter.y + CGFloat(rr * sin(rad)))
        }
        let guess = try XCTUnwrap(PivotFinder.fitCircle(pts))
        let err = hypot(guess.center.x - Double(trueCenter.x), guess.center.y - Double(trueCenter.y))
        XCTAssertLessThan(err, 0.03)
        XCTAssertTrue(guess.isArc)
    }

    // 12. 运动学分类：单转轴 / 多连杆 / 带滑轨
    func testPivotFinderKinematicsClassification() {
        func arcPoints(center: CGPoint, radius: Double) -> [CGPoint] {
            (0..<40).map { i in
                let rad = Double(i) * 1.2 * .pi / 180
                return CGPoint(x: center.x + CGFloat(radius * cos(rad)), y: center.y + CGFloat(radius * sin(rad)))
            }
        }
        let c1 = CGPoint(x: 0.2, y: 0.5)
        let c2 = CGPoint(x: 0.7, y: 0.5) // 相距 0.5
        let plate1 = PivotFinder.fitCircle(arcPoints(center: c1, radius: 0.4))
        let handSame = PivotFinder.fitCircle(arcPoints(center: c1, radius: 0.3))
        let handOther = PivotFinder.fitCircle(arcPoints(center: c2, radius: 0.3))
        let handLine = PivotFinder.fitCircle((0..<40).map { CGPoint(x: 0.2 + CGFloat($0) * 0.01, y: 0.5) })

        XCTAssertEqual(PivotFinder.classify(plate: plate1, hand: handSame), .singlePivot)
        XCTAssertEqual(PivotFinder.classify(plate: plate1, hand: handOther), .multiLink)
        XCTAssertEqual(PivotFinder.classify(plate: plate1, hand: handLine), .slideOrComplex)
    }

    // 13a. 四连杆静力学解析解验证（平行四边形四连杆：L1=L2=0.3, Lc=0.4, O1=(0,0), O2=(0.4,0), 手腕=A0, 挂片=B0 → 阻力恒等于 |cos θ|，误差 < 2%）
    func testFourBarSolverMatchesAnalyticalSolution() throws {
        let o1 = CGPoint(x: 0.0, y: 0.0)
        let o2 = CGPoint(x: 0.4, y: 0.0)
        let a0 = CGPoint(x: 0.0, y: 0.3)   // 垂直向上 90°
        let b0 = CGPoint(x: 0.4, y: 0.3)   // 平行四边形，同步转动
        let geom = FourBarGeometry(
            handlePivot: PlanePoint(o1),
            platePivot: PlanePoint(o2),
            handleJoint: PlanePoint(a0),
            plateJoint: PlanePoint(b0),
            plateCenter: PlanePoint(b0)
        )
        // 旋转 -60°（从 90° 转到 30°），此时挂片水平力臂 = 0.3 * cos(30°)，平行四边形 d1 == d2，rHand == 0.3 → F_hand == cos(30°)
        let delta = -60.0 * .pi / 180.0
        let handPt = CGPoint(x: CGFloat(0.3 * cos(30.0 * .pi / 180.0)), y: CGFloat(0.3 * sin(30.0 * .pi / 180.0)))
        let f = try XCTUnwrap(FourBarSolver.handForce(geometry: geom, handleDeltaRad: delta, handPoint: handPt))
        let expected = cos(30.0 * .pi / 180.0)
        XCTAssertEqual(f, expected, accuracy: expected * 0.02)
    }

    // 13b. 四连杆点成无法闭合的几何 → 退回并给出提示
    func testFourBarSolverFallsBackWhenUnsolvable() {
        // 初始共线：O1=(0,0), A0=(0.3,0), B0=(0.5,0), O2=(0.6,0) → L1=0.3, Lc=0.2, L2=0.1, |O2-O1|=0.6
        // 一旦手柄杆转离 0°，|A - O2| > Lc + L2 = 0.3，闭合方程无解
        let geom = FourBarGeometry(
            handlePivot: PlanePoint(x: 0, y: 0),
            platePivot: PlanePoint(x: 0.6, y: 0),
            handleJoint: PlanePoint(x: 0.3, y: 0),
            plateJoint: PlanePoint(x: 0.5, y: 0),
            plateCenter: PlanePoint(x: 0.5, y: 0.1)
        )
        let frames: [TrackedFrame] = (0..<20).map { i in
            let rad = Double(i) * 4.0 * .pi / 180
            return TrackedFrame(time: Double(i) / 30, weight: CGPoint(x: 0.5, y: 0.1),
                                hand: CGPoint(x: CGFloat(0.3 * cos(rad)), y: CGFloat(0.3 * sin(rad))))
        }
        let rom = (0..<20).map { Double($0) / 19 * 100 }
        let sol = FourBarSolver.solve(geometry: geom, frames: frames, concentricIndices: Array(0..<20), romPerFrame: rom)
        XCTAssertNotNil(sol.fallbackNote)
        XCTAssertTrue(
            sol.fallbackNote?.contains("不像四连杆") == true
                || sol.fallbackNote?.lowercased().contains("four-bar") == true,
            sol.fallbackNote ?? ""
        )
    }

    // 14. 行李秤校准：视频曲线恒为 1，读数 0%→10kg、100%→5kg → 校准后节点 0 ≈ 10、节点 20 ≈ 5，标签「已用行李秤校准」
    func testLuggageScaleCalibrationAndLabel() throws {
        let video = Array(repeating: 1.0, count: 21)
        let readings = [ScaleReading(romPercent: 0, loadKg: 10), ScaleReading(romPercent: 100, loadKg: 5)]
        let calibrated = ResistanceCalibration.applyScaleCalibration(videoCurve: video, readings: readings)
        XCTAssertEqual(calibrated[0], 10, accuracy: 1e-6)
        XCTAssertEqual(calibrated[10], 7.5, accuracy: 1e-6)
        XCTAssertEqual(calibrated[20], 5, accuracy: 1e-6)

        // 端到端通过 analyze 验证标签为「已用行李秤校准」
        let L = 0.40
        let (frames, p0) = makeLinkageFrames(L: L) { s in 0.6 * s }
        var input = PhysicsInput(modality: .plateLinkage, frames: frames, initialWeights: [p0])
        input.shoulderToWristRef = 0.45
        input.scaleReadings = readings
        let r = try E.analyze(input)
        XCTAssertEqual(r.algorithmLabel, String(localized: "Calibrated with luggage scale"))
        XCTAssertEqual(r.startResistancePct ?? 0, 100, accuracy: 1)
        XCTAssertEqual(r.endResistancePct ?? 0, 50, accuracy: 2)
    }
}
