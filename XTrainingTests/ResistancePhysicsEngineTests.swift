import XCTest
import CoreGraphics
@testable import XTraining

final class ResistancePhysicsEngineTests: XCTestCase {
    typealias E = ResistancePhysicsEngine

    // MARK: - 造数据：一根绕支点转动的杠杆

    /// 杠杆角度（度，水平 = 0，朝上为正）按 3 次来回变化，返回每帧挂片位置
    private func leverFrames(pivot: CGPoint, radius: Double, from a: Double, to b: Double,
                             reps: Int = 3, fps: Double = 20, noise: Double = 0) -> [TrackedFrame] {
        let perRep = 40
        var frames: [TrackedFrame] = []
        for i in 0..<(perRep * reps) {
            let phase = Double(i % perRep) / Double(perRep)        // 0→1→0 一次来回
            let t = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let deg = a + (b - a) * t
            let rad = deg * .pi / 180
            let jitter = noise * sin(Double(i) * 12.9898)          // 固定的“噪声”，结果可复现
            let w = CGPoint(x: pivot.x + CGFloat(radius * cos(rad) + jitter),
                            y: pivot.y + CGFloat(radius * sin(rad) - jitter))
            frames.append(TrackedFrame(time: Double(i) / fps, weight: w))
        }
        return frames
    }

    private func analyzeLever(from a: Double, to b: Double, noise: Double = 0, reversed: Bool = false) throws -> ResistanceAnalysisResult {
        let p = CGPoint(x: 0.4, y: 0.5)
        var frames = leverFrames(pivot: p, radius: 0.3, from: a, to: b, noise: noise)
        if reversed { frames.reverse() }
        return try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p))
    }

    // MARK: - 四种典型曲线

    func testDescendingCurve() throws {
        // 杠杆从水平往上抬到 60°：片子越来越高，力臂越来越短 → 拉长位最重
        let r = try analyzeLever(from: 0, to: 60)
        XCTAssertEqual(r.curvePattern, .descending)
        XCTAssertLessThanOrEqual(r.peakRomPercent, 10)
        XCTAssertEqual(r.points.count, 21)
        XCTAssertEqual(r.points.map(\.resistancePct).max() ?? 0, 100, accuracy: 0.001)
    }

    func testAscendingCurve() throws {
        // 杠杆从水平下方 70° 抬到水平：力臂越来越长 → 缩短位最重
        let r = try analyzeLever(from: -70, to: 0)
        XCTAssertEqual(r.curvePattern, .ascending)
        XCTAssertGreaterThanOrEqual(r.peakRomPercent, 90)
        XCTAssertGreaterThan(r.dropoffPercent, 50)
    }

    func testBellShapedCurve() throws {
        // 从下方 60° 抬到上方 60°：中间水平时最重
        let r = try analyzeLever(from: -60, to: 60)
        XCTAssertEqual(r.curvePattern, .bellShaped)
        XCTAssertTrue((40...60).contains(r.peakRomPercent), "peak \(r.peakRomPercent)")
    }

    func testFlatCurve() throws {
        // 只在水平附近 ±10° 动（总转角 20° ≥ 15° 保护阈值，力臂变化仅 ~1.5%）
        let r = try analyzeLever(from: -10, to: 10)
        XCTAssertEqual(r.curvePattern, .flat)
        XCTAssertLessThan(r.dropoffPercent, 8)
    }

    func testStartAngleDefinesDirection() throws {
        // 新规定：以第一帧画的灰线为开始；从 0°→50° 为下降阻力，从 50°→0°（顶端开录）为上升阻力
        let fromBottom = try analyzeLever(from: 0, to: 50)
        let fromTop = try analyzeLever(from: 50, to: 0)
        XCTAssertEqual(fromBottom.curvePattern, .descending)
        XCTAssertEqual(fromTop.curvePattern, .ascending)
        XCTAssertEqual(fromBottom.startAngleDeg ?? 99, 0, accuracy: 2)
        XCTAssertEqual(fromTop.startAngleDeg ?? 99, 50, accuracy: 2)
    }

    func testNoisyTrackingStillClassifies() throws {
        let r = try analyzeLever(from: -70, to: 0, noise: 0.004)
        XCTAssertEqual(r.curvePattern, .ascending)
    }

    func testRepCount() throws {
        let r = try analyzeLever(from: 0, to: 60)
        XCTAssertEqual(r.reps, 3)
    }

    // MARK: - 分类阈值

    func testClassifyThresholds() {
        XCTAssertEqual(E.classify((0..<21).map { 100 - Double($0) * 0.3 }).pattern, .flat)          // 掉 6%
        XCTAssertEqual(E.classify((0..<21).map { 100 - Double($0) * 2 }).pattern, .descending)
        XCTAssertEqual(E.classify((0..<21).map { 60 + Double($0) * 2 }).pattern, .ascending)
        XCTAssertEqual(E.classify((0..<21).map { 70 + 30 * exp(-pow((Double($0) - 10) / 4, 2)) }).pattern, .bellShaped)
        // 两头高中间低：不属于任何一种
        XCTAssertEqual(E.classify((0..<21).map { 70 + 30 * pow((Double($0) - 10) / 10, 2) }).pattern, .complex)
    }

    // MARK: - 四种模式的公式

    func testLeverFormula() {
        let p = CGPoint(x: 0, y: 0)
        XCTAssertEqual(E.leverFactor(pivot: p, weight: CGPoint(x: 1, y: 0))!, 1, accuracy: 1e-9)       // 水平
        XCTAssertEqual(E.leverFactor(pivot: p, weight: CGPoint(x: 0, y: 1))!, 0, accuracy: 1e-9)       // 竖直
        XCTAssertEqual(E.leverFactor(pivot: p, weight: CGPoint(x: 1, y: 1))!, sqrt(0.5), accuracy: 1e-9)
        XCTAssertNil(E.leverFactor(pivot: p, weight: p))
    }

    func testMultiPlateTorque() {
        // 同一根杠杆上两个挂片：一个在支点右边 0.3（20kg），一个在左边 0.1（10kg）
        let p = CGPoint(x: 0.5, y: 0.5)
        let w1 = CGPoint(x: 0.8, y: 0.5), w2 = CGPoint(x: 0.4, y: 0.5)
        let t = E.leverTorque(pivot: p, weights: [w1, w2], loads: [20, 10], radii: [0.3, 0.1])!
        XCTAssertEqual(t, 20 * 0.3 - 10 * 0.1, accuracy: 1e-6)
    }

    func testMultiPlateLeverAnalysis() throws {
        // 两个挂片随杠杆一起转（第二个挂片在杠杆中段）
        let p = CGPoint(x: 0.4, y: 0.5)
        let outer = leverFrames(pivot: p, radius: 0.3, from: -70, to: 0)
        let frames = outer.map { f -> TrackedFrame in
            let w = f.weights[0]!
            let mid = CGPoint(x: p.x + (w.x - p.x) * 0.5, y: p.y + (w.y - p.y) * 0.5)
            return TrackedFrame(time: f.time, weights: [w, mid])
        }
        let r = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, weightLoads: [20, 20]))
        XCTAssertEqual(r.curvePattern, .ascending)
    }

    func testCableFormula() {
        let j = CGPoint(x: 0, y: 0), h = CGPoint(x: 1, y: 0)
        XCTAssertEqual(E.cableFactor(joint: j, hand: h, pulley: CGPoint(x: 1, y: 1))!, 1, accuracy: 1e-9)   // 垂直
        XCTAssertEqual(E.cableFactor(joint: j, hand: h, pulley: CGPoint(x: 2, y: 0))!, 0, accuracy: 1e-9)   // 同一条线
    }

    func testCableAnalysis() throws {
        // 绳索侧平举：肩在 (0.5,0.6)，滑轮在脚边另一侧低处，手臂从垂下抬到水平
        let j = CGPoint(x: 0.5, y: 0.6), c = CGPoint(x: 0.3, y: 0.05)
        var frames: [TrackedFrame] = []
        for i in 0..<120 {
            let phase = Double(i % 40) / 40, t = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let rad = (-90 + 90 * t) * .pi / 180
            let h = CGPoint(x: j.x + CGFloat(0.25 * cos(rad)), y: j.y + CGFloat(0.25 * sin(rad)))
            frames.append(TrackedFrame(time: Double(i) / 20, hand: h, joint: j))
        }
        let r = try E.analyze(PhysicsInput(modality: .cablePulley, frames: frames, pulley: c, muscleProfile: .shoulderRaise))
        XCTAssertEqual(r.points.count, 21)
        XCTAssertNotNil(r.lengthenedMatch)
        // 绳子从对侧低处过来，手臂垂下时也有阻力（不像哑铃那样几乎为 0）
        XCTAssertGreaterThan(r.points[0].resistancePct, 30)
    }

    func testFreeWeightCurlIsBellShaped() throws {
        // 哑铃弯举：肘在 (0.5,0.5)，前臂从垂下 -90° 弯到 +60°，水平时最重
        let j = CGPoint(x: 0.5, y: 0.5)
        var frames: [TrackedFrame] = []
        for i in 0..<120 {
            let phase = Double(i % 40) / 40, t = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let rad = (-90 + 150 * t) * .pi / 180
            let h = CGPoint(x: j.x + CGFloat(0.2 * cos(rad)), y: j.y + CGFloat(0.2 * sin(rad)))
            frames.append(TrackedFrame(time: Double(i) / 20, hand: h, joint: j))
        }
        let r = try E.analyze(PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .bicepsCurl))
        XCTAssertEqual(r.curvePattern, .bellShaped)
        XCTAssertNotNil(r.points[10].muscleForcePct)
    }

    func testLateralRaiseIsAscending() throws {
        let j = CGPoint(x: 0.5, y: 0.6)
        let frames = leverFrames(pivot: j, radius: 0.25, from: -90, to: 0).map {
            TrackedFrame(time: $0.time, hand: $0.weights[0], joint: j)
        }
        let r = try E.analyze(PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .shoulderRaise))
        XCTAssertEqual(r.curvePattern, .ascending)
        XCTAssertTrue(
            r.peakWarning?.hasPrefix("顶峰位过载") == true || r.peakWarning?.hasPrefix("Peak overload") == true,
            r.peakWarning ?? ""
        )
    }

    func testSelectorizedCamUsesLibrary() throws {
        let lib = MachineProfileLibrary.load()   // 测试跑在 App 里，JSON 在 App 包里
        XCTAssertGreaterThanOrEqual(lib.profiles.count, 10)
        for p in lib.profiles {
            XCTAssertEqual(p.defaultCurve.count, 21, p.id)
            XCTAssertEqual(p.muscleCurve.count, 21, p.id)
        }
        let leg = try XCTUnwrap(lib.match("腿屈伸"))
        XCTAssertEqual(leg.id, "leg_extension")
        let r = E.analyze(profile: leg, confidence: 0.5)
        XCTAssertEqual(r.modality, .selectorizedCam)
        XCTAssertEqual(r.curvePattern, .ascending)
        XCTAssertEqual(r.matchedMachineId, "leg_extension")
        XCTAssertTrue(
            r.camWarning?.contains("认得不太准") == true || r.camWarning?.lowercased().contains("low confidence") == true,
            r.camWarning ?? ""
        )
        XCTAssertNotNil(lib.profile(id: "tbar_row_plate"))
        XCTAssertNotNil(lib.match("T杠划船"))
    }

    // MARK: - 肌群对比

    func testMuscleComparison() {
        let back = E.muscleCurve(.backRow)
        XCTAssertEqual(back.first ?? 0, 100, accuracy: 0.001)
        // 背部划船配“拉长位最重”的器械：拉长位很匹配
        let desc = (0..<21).map { 100 - Double($0) * 2 }
        XCTAssertGreaterThan(E.compare(resistance: desc, muscle: back).lengthenedMatch, 90)
        // 配“越往后越重”的器械：拉长位不匹配，顶峰过载
        let asc = (0..<21).map { 40 + Double($0) * 3 }
        let c = E.compare(resistance: asc, muscle: back)
        XCTAssertLessThan(c.lengthenedMatch, 60)
        XCTAssertTrue(
            c.peakWarning?.hasPrefix("顶峰位过载") == true || c.peakWarning?.hasPrefix("Peak overload") == true,
            c.peakWarning ?? ""
        )
    }

    func testErrors() {
        XCTAssertThrowsError(try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: []))) {
            XCTAssertEqual($0 as? ResistanceAnalysisError, .missingAnchor(.pivot))
        }
        let still = (0..<30).map { TrackedFrame(time: Double($0), weight: CGPoint(x: 0.7, y: 0.5)) }
        XCTAssertThrowsError(try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: still, pivot: CGPoint(x: 0.4, y: 0.5)))) {
            XCTAssertEqual($0 as? ResistanceAnalysisError, .tooLittleMotion)
        }
    }

    // MARK: - 为什么是这个阻力

    func testKeyFramesExplainAscendingLever() throws {
        let r = try analyzeLever(from: -70, to: 0)
        let keys = try XCTUnwrap(r.keyFrames)
        XCTAssertEqual(keys.map(\.label), [String(localized: "Start"), String(localized: "Mid"), String(localized: "End")])
        XCTAssertLessThan(keys[0].armPercent, keys[2].armPercent)
        XCTAssertEqual(keys[0].armPercent, cos(70 * .pi / 180) * 100, accuracy: 6)
        XCTAssertEqual(keys[0].angleDeg ?? 0, -70, accuracy: 6)
        XCTAssertFalse(keys[2].weights.isEmpty)
        let text = try XCTUnwrap(r.explanation)
        XCTAssertEqual(text.count, 3)
        XCTAssertTrue(text[2].contains("越往后越重") || text[2].lowercased().contains("increases as you go"), text[2])
        XCTAssertTrue(text[1].contains("往下斜") || text[1].lowercased().contains("angled down"), text[1])
        XCTAssertNotNil(r.pivotPoint)
    }

    func testExplanationForBellAndCam() throws {
        let bell = try analyzeLever(from: -60, to: 60)
        XCTAssertTrue(
            bell.explanation?[2].contains("中段最重") == true
                || bell.explanation?[2].lowercased().contains("heaviest in the middle") == true,
            bell.explanation?[2] ?? ""
        )
        let lib = MachineProfileLibrary.load()
        let leg = try XCTUnwrap(lib.match("腿屈伸"))
        let cam = E.analyze(profile: leg)
        XCTAssertEqual(cam.keyFrames?.count, 3)
        XCTAssertTrue(
            cam.explanation?[0].contains("凸轮") == true
                || cam.explanation?[0].lowercased().contains("cam") == true,
            cam.explanation?[0] ?? ""
        )
    }

    func testMultiPlateArmIsRatio() throws {
        let p = CGPoint(x: 0.4, y: 0.5)
        let frames = leverFrames(pivot: p, radius: 0.3, from: -70, to: 0).map { f -> TrackedFrame in
            let w = f.weights[0]!
            return TrackedFrame(time: f.time, weights: [w, CGPoint(x: p.x + (w.x - p.x) * 0.5, y: p.y + (w.y - p.y) * 0.5)])
        }
        let r = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, weightLoads: [20, 10]))
        let keys = try XCTUnwrap(r.keyFrames)
        XCTAssertLessThanOrEqual(keys[2].armPercent, 100.0001)
        XCTAssertGreaterThan(keys[2].armPercent, 90)
        XCTAssertTrue(
            r.explanation?[0].contains("几个挂片") == true
                || r.explanation?[0].lowercased().contains("all plates") == true,
            r.explanation?[0] ?? ""
        )
    }

    // MARK: - 开始 / 结束阻力新规与追丢保护

    func testLostPlateRecoversWithWrist() throws {
        // 1. 追丢挂片仍能找到终点：0° → 50° 来回 3 次，30% 之后挂片全为 nil，手腕一直随杠杆转
        let p = CGPoint(x: 0.4, y: 0.5)
        let plateR = 0.30
        let wristR = 0.22
        let wristOffsetDeg = -15.0
        let perRep = 40, reps = 3, total = perRep * reps
        var frames: [TrackedFrame] = []
        for i in 0..<total {
            let phase = Double(i % perRep) / Double(perRep)
            let t = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let deg = 50 * t
            let rad = deg * .pi / 180
            let wRad = (deg + wristOffsetDeg) * .pi / 180
            let plate: CGPoint? = i < Int(Double(total) * 0.3)
                ? CGPoint(x: p.x + CGFloat(plateR * cos(rad)), y: p.y + CGFloat(plateR * sin(rad)))
                : nil
            let hand = CGPoint(x: p.x + CGFloat(wristR * cos(wRad)), y: p.y + CGFloat(wristR * sin(wRad)))
            frames.append(TrackedFrame(time: Double(i) / 20, weight: plate, hand: hand))
        }
        let initWeight = CGPoint(x: p.x + CGFloat(plateR), y: p.y)
        let r = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, initialWeights: [initWeight]))
        XCTAssertEqual(r.rotationDeg ?? 0, 50, accuracy: 5)
        XCTAssertEqual(r.endAngleDeg ?? 0, 50, accuracy: 5)
        XCTAssertEqual(r.curvePattern, .descending)
        XCTAssertEqual(r.endResistancePct ?? 0, cos(50 * .pi / 180) * 100, accuracy: 6)
        XCTAssertNil(r.trackingQualityNote)
    }

    func testStartUsesClickedLineNotTrackedFirstFrame() throws {
        // 2. 开始就是画的灰线：点击灰线在 0°，即使追踪到的第一帧偏到 6°，开始角度也必须是 0°
        let p = CGPoint(x: 0.4, y: 0.5)
        let radius = 0.3
        let init0 = CGPoint(x: p.x + CGFloat(radius), y: p.y)
        var frames = leverFrames(pivot: p, radius: radius, from: 0, to: 50, reps: 3)
        let rad6 = 6.0 * .pi / 180
        frames[0] = TrackedFrame(time: 0, weight: CGPoint(x: p.x + CGFloat(radius * cos(rad6)), y: p.y + CGFloat(radius * sin(rad6))))

        let r0 = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, initialWeights: [init0]))
        XCTAssertEqual(r0.startAngleDeg ?? 99, 0, accuracy: 0.5)
        XCTAssertEqual(r0.startResistancePct ?? 0, 100, accuracy: 0.5)
        XCTAssertEqual(r0.curvePattern, .descending)

        // 灰线画在 50°（从顶端开始录）：开始 = 50°，结束 = 0°，结论反过来为 .ascending
        let rad50 = 50.0 * .pi / 180
        let init50 = CGPoint(x: p.x + CGFloat(radius * cos(rad50)), y: p.y + CGFloat(radius * sin(rad50)))
        let framesTop = leverFrames(pivot: p, radius: radius, from: 50, to: 0, reps: 3)
        let r50 = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: framesTop, pivot: p, initialWeights: [init50]))
        XCTAssertEqual(r50.startAngleDeg ?? 0, 50, accuracy: 0.5)
        XCTAssertEqual(r50.endAngleDeg ?? 99, 0, accuracy: 3)
        XCTAssertEqual(r50.curvePattern, .ascending)
    }

    func testSingleOvershootRepDoesNotShiftEndpoint() throws {
        // 3. 3 次里有 1 次多转到 70°，其余两次 50° → 结束角度仍约 50°
        let p = CGPoint(x: 0.4, y: 0.5)
        let radius = 0.3
        let rep1 = leverFrames(pivot: p, radius: radius, from: 0, to: 50, reps: 1)
        let rep2 = leverFrames(pivot: p, radius: radius, from: 0, to: 70, reps: 1)
        let rep3 = leverFrames(pivot: p, radius: radius, from: 0, to: 50, reps: 1)
        let combined = (rep1 + rep2 + rep3).enumerated().map { i, f in
            TrackedFrame(time: Double(i) / 20, weights: f.weights)
        }
        let init0 = CGPoint(x: p.x + CGFloat(radius), y: p.y)
        let r = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: combined, pivot: p, initialWeights: [init0]))
        XCTAssertEqual(r.endAngleDeg ?? 0, 50, accuracy: 3)
        XCTAssertEqual(r.rotationDeg ?? 0, 50, accuracy: 3)
        XCTAssertEqual(r.reps, 3)
    }

    func testSmallRotationShowsQualityNote() throws {
        // 4. 只转 9° → trackingQualityNote 不为 nil，不给「平稳阻力」
        let r = try analyzeLever(from: 0, to: 9)
        XCTAssertNotNil(r.trackingQualityNote)
        XCTAssertNotEqual(r.curvePattern, .flat)
        XCTAssertEqual(r.curvePattern, .complex)
    }

    func testStuckPlateFallsBackToWrist() throws {
        // 5. 挂片追踪卡住不动（全程有值，一直在 0°~3° 附近抖动），手腕正常随杠杆 0° → 50° 来回 3 次
        let p = CGPoint(x: 0.4, y: 0.5)
        let plateR = 0.30
        let wristR = 0.22
        let wristOffsetDeg = -15.0
        let perRep = 40, reps = 3, total = perRep * reps
        var frames: [TrackedFrame] = []
        for i in 0..<total {
            let phase = Double(i % perRep) / Double(perRep)
            let t = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let deg = 50 * t
            let stuckDeg = 1.5 + 1.5 * sin(Double(i) * 0.7) // 0° ~ 3° 之间抖动
            let stuckRad = stuckDeg * .pi / 180
            let wRad = (deg + wristOffsetDeg) * .pi / 180
            let plate = CGPoint(x: p.x + CGFloat(plateR * cos(stuckRad)), y: p.y + CGFloat(plateR * sin(stuckRad)))
            let hand = CGPoint(x: p.x + CGFloat(wristR * cos(wRad)), y: p.y + CGFloat(wristR * sin(wRad)))
            frames.append(TrackedFrame(time: Double(i) / 20, weight: plate, hand: hand))
        }
        let initWeight = CGPoint(x: p.x + CGFloat(plateR), y: p.y)
        let r = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, initialWeights: [initWeight]))
        XCTAssertEqual(r.rotationDeg ?? 0, 50, accuracy: 5)
        XCTAssertEqual(r.endAngleDeg ?? 0, 50, accuracy: 5)
        XCTAssertEqual(r.curvePattern, .descending)
        XCTAssertNil(r.trackingQualityNote)
    }

    // MARK: - 手动改结束位置

    func testManualEndFixesUnderTrackedLeverPeak() throws {
        // 1. 杠杆 0°→50° 来回 3 次，但追踪数据在顶点只到 25°；manualEnd 挂片点在 50°
        let p = CGPoint(x: 0.4, y: 0.5)
        let radius = 0.30
        let init0 = CGPoint(x: p.x + CGFloat(radius), y: p.y)
        let frames = leverFrames(pivot: p, radius: radius, from: 0, to: 25, reps: 3)
        let input = PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, initialWeights: [init0])

        let rad50 = 50.0 * .pi / 180
        let manualPt = CGPoint(x: p.x + CGFloat(radius * cos(rad50)), y: p.y + CGFloat(radius * sin(rad50)))
        let r = try E.reanalyze(input, manualEnd: ManualEnd(time: frames[20].time, weights: [manualPt]))
        XCTAssertEqual(r.rotationDeg ?? 0, 50, accuracy: 2)
        XCTAssertEqual(r.endAngleDeg ?? 0, 50, accuracy: 2)
        XCTAssertEqual(r.endResistancePct ?? 0, 64, accuracy: 4)
        XCTAssertEqual(r.endIsManual, true)
        XCTAssertEqual(r.curvePattern, .descending)
        XCTAssertNil(r.trackingQualityNote)
    }

    func testManualEndTooSmallStillShowsQualityNote() throws {
        // 2. manualEnd 给在 10° → trackingQualityNote != nil
        let p = CGPoint(x: 0.4, y: 0.5)
        let radius = 0.30
        let init0 = CGPoint(x: p.x + CGFloat(radius), y: p.y)
        let frames = leverFrames(pivot: p, radius: radius, from: 0, to: 40, reps: 2)
        let input = PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, initialWeights: [init0])

        let rad10 = 10.0 * .pi / 180
        let manualPt = CGPoint(x: p.x + CGFloat(radius * cos(rad10)), y: p.y + CGFloat(radius * sin(rad10)))
        let r = try E.reanalyze(input, manualEnd: ManualEnd(time: frames[20].time, weights: [manualPt]))
        XCTAssertNotNil(r.trackingQualityNote)
        XCTAssertEqual(r.endIsManual, true)
    }

    func testAutoEndPopulatesEndTimeAndThreeAutoPeakTimes() throws {
        // 3. 不给 manualEnd 时 endTime 和 autoPeakTimes（3 个，时间对得上顶点 ±1 帧）有值
        let p = CGPoint(x: 0.4, y: 0.5)
        let frames = leverFrames(pivot: p, radius: 0.3, from: 0, to: 50, reps: 3)
        let init0 = CGPoint(x: p.x + 0.3, y: p.y)
        let r = try E.analyze(PhysicsInput(modality: .plateLoadedLever, frames: frames, pivot: p, initialWeights: [init0]))
        XCTAssertNotNil(r.endTime)
        XCTAssertEqual(r.endIsManual, false)
        let peaks = try XCTUnwrap(r.autoPeakTimes)
        XCTAssertEqual(peaks.count, 3)
        let frameStep = frames[1].time - frames[0].time
        // leverFrames 每 rep 40 帧，顶点在 20, 60, 100
        let expectedTimes = [frames[20].time, frames[60].time, frames[100].time]
        for (actual, expected) in zip(peaks, expectedTimes) {
            XCTAssertEqual(actual, expected, accuracy: frameStep + 1e-6)
        }
    }

    func testManualEndFreeWeightUsesTrackedHandAtTime() throws {
        // 4. 自由重量：manualEnd 只给 time → 用该帧手腕算结束
        let j = CGPoint(x: 0.5, y: 0.6)
        let frames = leverFrames(pivot: j, radius: 0.25, from: -90, to: 0, reps: 2).map {
            TrackedFrame(time: $0.time, hand: $0.weights[0], joint: j)
        }
        let input = PhysicsInput(modality: .freeWeight, frames: frames, muscleProfile: .shoulderRaise)
        // 第 10 帧对应 t = 0.5 → 角度 -45°，转动 45°
        let targetTime = frames[10].time
        let r = try E.reanalyze(input, manualEnd: ManualEnd(time: targetTime))
        XCTAssertEqual(r.endIsManual, true)
        XCTAssertEqual(r.endTime ?? -1, targetTime, accuracy: 1e-6)
        XCTAssertEqual(r.endAngleDeg ?? 0, -45, accuracy: 3)
        // 自由重量起点 theta0 取前 3 帧中位数（-85.5°），到第 10 帧 -45° 转过约 40.5°
        XCTAssertEqual(r.rotationDeg ?? 0, 40.5, accuracy: 2)
    }

    func testLegacyResultJSONWithoutEndFieldsStillDecodes() throws {
        // 5. 旧 JSON（没有 endTime / endIsManual / autoPeakTimes）能正常解码
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "modality": "plateLoadedLever",
          "curvePattern": "descending",
          "peakRomPercent": 0,
          "dropoffPercent": 35.0,
          "points": [
            {"romPercent": 0, "resistancePct": 100},
            {"romPercent": 100, "resistancePct": 65}
          ],
          "coachingSummary": "开始最重",
          "createdAt": 0
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ResistanceAnalysisResult.self, from: legacyJSON)
        XCTAssertEqual(decoded.curvePattern, .descending)
        XCTAssertNil(decoded.endTime)
        XCTAssertNil(decoded.endIsManual)
        XCTAssertNil(decoded.autoPeakTimes)
    }
}
