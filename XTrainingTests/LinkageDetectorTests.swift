import XCTest
import CoreGraphics
@testable import XTraining

final class LinkageDetectorTests: XCTestCase {

    /// 生成绕 center 以角速度 omega 旋转的刚体点云与速度场（可加高斯/均匀噪声）
    private func makeRigidBody(
        count: Int,
        center: CGPoint,
        omega: Double,
        radiusRange: ClosedRange<Double> = 30...120,
        angleRange: ClosedRange<Double> = 0...(Double.pi / 2),
        noiseAmp: Double = 0,
        seed: inout UInt64
    ) -> ([CGPoint], [CGVector]) {
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        var pts: [CGPoint] = []
        var vels: [CGVector] = []
        for _ in 0..<count {
            let r = radiusRange.lowerBound + (radiusRange.upperBound - radiusRange.lowerBound) * rand01()
            let a = angleRange.lowerBound + (angleRange.upperBound - angleRange.lowerBound) * rand01()
            let p = CGPoint(x: center.x + CGFloat(r * cos(a)), y: center.y + CGFloat(r * sin(a)))
            let vx = -omega * Double(p.y - center.y) + (rand01() * 2 - 1) * noiseAmp
            let vy = omega * Double(p.x - center.x) + (rand01() * 2 - 1) * noiseAmp
            pts.append(p)
            vels.append(CGVector(dx: vx, dy: vy))
        }
        return (pts, vels)
    }

    // 1. 一根杆绕 (100,200) 以 ω = 0.05 转，200 个点加 0.2 像素噪声 → 找到 1 根，c 误差 < 3 像素
    func testSingleRigidBodyPivotAccuracy() throws {
        var seed: UInt64 = 101
        let trueC = CGPoint(x: 100, y: 200)
        let (pts, vels) = makeRigidBody(count: 200, center: trueC, omega: 0.05, noiseAmp: 0.2, seed: &seed)
        let bodies = LinkageDetector.segmentRigidMotions(points: pts, velocities: vels, maxBodies: 4, seed: 42)
        XCTAssertEqual(bodies.count, 1)
        let err = hypot(Double(bodies[0].center.x - trueC.x), Double(bodies[0].center.y - trueC.y))
        XCTAssertLessThan(err, 3.0)
    }

    // 2. 两根杆分别绕 (100,200)、(300,150) 转 → 找到 2 根，各自 c 误差 < 3 像素，归属正确率 > 95%
    func testTwoRigidBodiesSegmentationAndAssignment() throws {
        var seed: UInt64 = 202
        let c1 = CGPoint(x: 100, y: 200)
        let c2 = CGPoint(x: 300, y: 150)
        let (p1, v1) = makeRigidBody(count: 150, center: c1, omega: 0.05, noiseAmp: 0.15, seed: &seed)
        let (p2, v2) = makeRigidBody(count: 150, center: c2, omega: -0.06, noiseAmp: 0.15, seed: &seed)
        let pts = p1 + p2
        let vels = v1 + v2

        let bodies = LinkageDetector.segmentRigidMotions(points: pts, velocities: vels, maxBodies: 4, seed: 42)
        XCTAssertEqual(bodies.count, 2)

        // 匹配每个识别结果到最近的真实中心
        var correct = 0
        for trueC in [c1, c2] {
            let match = try XCTUnwrap(bodies.min {
                hypot(Double($0.center.x - trueC.x), Double($0.center.y - trueC.y)) <
                hypot(Double($1.center.x - trueC.x), Double($1.center.y - trueC.y))
            })
            let err = hypot(Double(match.center.x - trueC.x), Double(match.center.y - trueC.y))
            XCTAssertLessThan(err, 3.0)
            let expectedRange = (trueC == c1) ? (0..<150) : (150..<300)
            correct += match.inlierIndices.filter { expectedRange.contains($0) }.count
        }
        XCTAssertGreaterThan(Double(correct) / 300.0, 0.95)
    }

    // 3. 四连杆：2 根固定转轴 + 1 根连杆（瞬心大幅移动，杆本身留在两转轴之间）多帧运动 → 类型 = fourBar，连杆判为非固定，两转轴误差 < 5 像素
    func testFourBarMultiFrameClassification() throws {
        let o1 = CGPoint(x: 100, y: 200)
        let o2 = CGPoint(x: 340, y: 200)
        var seed: UInt64 = 303
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        var frameBodies: [[RigidMotion]] = []

        for f in 0..<8 {
            // 连杆瞬心在每帧大幅移动（模拟非固定转轴），连杆物理点保持在两转轴中间区域
            let couplerIC = CGPoint(x: 220 + CGFloat(f) * 28, y: 390 - CGFloat(f) * 22)
            let (p1, v1) = makeRigidBody(count: 100, center: o1, omega: 0.05, radiusRange: 30...80, angleRange: 0.2...0.8, noiseAmp: 0.1, seed: &seed)
            let (p2, v2) = makeRigidBody(count: 100, center: o2, omega: -0.045, radiusRange: 30...80, angleRange: 2.0...2.6, noiseAmp: 0.1, seed: &seed)
            var pc: [CGPoint] = [], vc: [CGVector] = []
            for _ in 0..<90 {
                let p = CGPoint(x: 195 + 50 * rand01(), y: 270 + 40 * rand01())
                let vx = -0.03 * Double(p.y - couplerIC.y) + (rand01() * 2 - 1) * 0.1
                let vy = 0.03 * Double(p.x - couplerIC.x) + (rand01() * 2 - 1) * 0.1
                pc.append(p); vc.append(CGVector(dx: vx, dy: vy))
            }
            let bodies = LinkageDetector.segmentRigidMotions(points: p1 + p2 + pc, velocities: v1 + v2 + vc, maxBodies: 4, seed: 42 &+ UInt64(f))
            frameBodies.append(bodies)
        }

        let summary = LinkageDetector.classifyMultiFrame(frameBodies, shortSide: 480, wristPoint: CGPoint(x: 130, y: 240))
        XCTAssertEqual(summary.kind, .fourBar)
        let couplers = summary.bodies.filter { !$0.isFixedPivot }
        XCTAssertGreaterThanOrEqual(couplers.count, 1)
        XCTAssertGreaterThan(couplers[0].pivotSpreadRatio, 0.03)

        let fixed = summary.bodies.filter(\.isFixedPivot)
        XCTAssertEqual(fixed.count, 2)
        for truePivot in [o1, o2] {
            let nearest = try XCTUnwrap(fixed.min {
                hypot(Double($0.pivotCenter.x - truePivot.x), Double($0.pivotCenter.y - truePivot.y)) <
                hypot(Double($1.pivotCenter.x - truePivot.x), Double($1.pivotCenter.y - truePivot.y))
            })
            let err = hypot(Double(nearest.pivotCenter.x - truePivot.x), Double(nearest.pivotCenter.y - truePivot.y))
            XCTAssertLessThan(err, 5.0)
        }
    }

    // 4. 混入 20% 随机乱动点 → 仍准确找出 2 根杆，各自 c 误差 < 3 像素
    func testTwoRigidBodiesRobustTo20PercentOutliers() throws {
        var seed: UInt64 = 404
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        let c1 = CGPoint(x: 100, y: 200)
        let c2 = CGPoint(x: 300, y: 150)
        let (p1, v1) = makeRigidBody(count: 140, center: c1, omega: 0.05, noiseAmp: 0.15, seed: &seed)
        let (p2, v2) = makeRigidBody(count: 140, center: c2, omega: -0.06, noiseAmp: 0.15, seed: &seed)

        // 70 个随机乱动点（占总数 350 的 20%）
        var po: [CGPoint] = [], vo: [CGVector] = []
        for _ in 0..<70 {
            po.append(CGPoint(x: 40 + 360 * rand01(), y: 40 + 320 * rand01()))
            vo.append(CGVector(dx: (rand01() * 2 - 1) * 18, dy: (rand01() * 2 - 1) * 18))
        }

        let bodies = LinkageDetector.segmentRigidMotions(points: p1 + p2 + po, velocities: v1 + v2 + vo, maxBodies: 4, seed: 42)
        XCTAssertGreaterThanOrEqual(bodies.count, 2)
        for trueC in [c1, c2] {
            let match = try XCTUnwrap(bodies.min {
                hypot(Double($0.center.x - trueC.x), Double($0.center.y - trueC.y)) <
                hypot(Double($1.center.x - trueC.x), Double($1.center.y - trueC.y))
            })
            let err = hypot(Double(match.center.x - trueC.x), Double(match.center.y - trueC.y))
            XCTAssertLessThan(err, 3.0)
        }
    }

    // 5. 背景整体平移（模拟手晃）对齐扣掉后 → 不多出「杆」
    func testBackgroundTranslationCompensatedProducesNoPhantomLink() {
        let bgPoints = (0..<120).map { i in CGPoint(x: Double(i % 12) * 30, y: Double(i / 12) * 30) }
        let shake = CGVector(dx: 4.5, dy: -2.2)
        let rawVels = Array(repeating: shake, count: bgPoints.count)
        let compensated = LinkageDetector.subtractTranslation(rawVels, shift: shake)
        let bodies = LinkageDetector.segmentRigidMotions(points: bgPoints, velocities: compensated, maxBodies: 4, seed: 42)
        XCTAssertTrue(bodies.isEmpty)
    }

    // 6. 把握 < 50% → 走「挂片升多少 ÷ 手走多远」(.dyDs)
    func testLowConfidenceFourBarFallsBackToDyDs() {
        // 制造 3 根杆但内点占比极低（各 5%，总运动点 200），使把握 < 50%
        let b1 = RigidMotion(omega: 0.05, center: CGPoint(x: 100, y: 200), inlierIndices: Array(0..<10), centroid: CGPoint(x: 130, y: 220), meanResidual: 0.2)
        let b2 = RigidMotion(omega: -0.05, center: CGPoint(x: 320, y: 200), inlierIndices: Array(10..<20), centroid: CGPoint(x: 350, y: 220), meanResidual: 0.2)
        let b3a = RigidMotion(omega: 0.03, center: CGPoint(x: 200, y: 360), inlierIndices: Array(20..<30), centroid: CGPoint(x: 220, y: 240), meanResidual: 0.2)
        let b3b = RigidMotion(omega: 0.03, center: CGPoint(x: 290, y: 300), inlierIndices: Array(20..<30), centroid: CGPoint(x: 220, y: 240), meanResidual: 0.2)

        let summary = LinkageDetector.classifyMultiFrame([[b1, b2, b3a], [b1, b2, b3b]], shortSide: 480, totalMovingPerFrame: [200, 200])
        XCTAssertEqual(summary.kind, .fourBar)
        XCTAssertTrue(summary.bodies.allSatisfy { $0.confidence < 50 })
        XCTAssertEqual(summary.chosenAlgorithm, .dyDs)
    }

    // MARK: - 有限转动 RANSAC 与准确度改进测试（9 项）

    private func makeFiniteBody(
        count: Int,
        center: CGPoint,
        thetaDeg: Double,
        radiusRange: ClosedRange<Double> = 50...150,
        angleRange: ClosedRange<Double> = 0...(Double.pi * 0.45),
        noiseAmp: Double = 0,
        seed: inout UInt64
    ) -> ([CGPoint], [CGPoint]) {
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        let theta = thetaDeg * .pi / 180.0
        var s: [CGPoint] = []
        var e: [CGPoint] = []
        for _ in 0..<count {
            let r = radiusRange.lowerBound + (radiusRange.upperBound - radiusRange.lowerBound) * rand01()
            let a = angleRange.lowerBound + (angleRange.upperBound - angleRange.lowerBound) * rand01()
            let p0 = CGPoint(x: center.x + CGFloat(r * cos(a)), y: center.y + CGFloat(r * sin(a)))
            let p1Exact = LinkageDetector.rotatePoint(p0, around: center, by: theta)
            let p1 = CGPoint(
                x: p1Exact.x + CGFloat((rand01() * 2 - 1) * noiseAmp),
                y: p1Exact.y + CGFloat((rand01() * 2 - 1) * noiseAmp)
            )
            s.append(p0)
            e.append(p1)
        }
        return (s, e)
    }

    // 7（§3.1）. 有限转动 RANSAC：一组点绕 (100,200) 转 25°，加 1% 噪声 → c 误差 < 3 像素
    func testFiniteRotationSingleBodyPivotAccuracy() throws {
        var seed: UInt64 = 1001
        let trueC = CGPoint(x: 100, y: 200)
        // 短边 480，1% 噪声 ≈ 0.8~1.2 像素量级（相对位移 ~50 像素约 1% 误差）
        let (s, e) = makeFiniteBody(count: 160, center: trueC, thetaDeg: 25, radiusRange: 60...150, noiseAmp: 0.6, seed: &seed)
        let bodies = LinkageDetector.segmentFiniteRotations(startPoints: s, endPoints: e, shortSide: 480, seed: 42)
        XCTAssertEqual(bodies.count, 1)
        let err = hypot(Double(bodies[0].center.x - trueC.x), Double(bodies[0].center.y - trueC.y))
        XCTAssertLessThan(err, 3.0)
    }

    // 8（§3.2）. 两根杆分别绕不同中心转 25° 和 -15°，混 30% 背景小噪声点（位移 < 1%）→ 只找到 2 根，归属正确率 > 95%
    func testFiniteRotationTwoBodiesWithBackgroundNoise() throws {
        var seed: UInt64 = 1002
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        let c1 = CGPoint(x: 100, y: 200)
        let c2 = CGPoint(x: 340, y: 180)
        let (s1, e1) = makeFiniteBody(count: 120, center: c1, thetaDeg: 25, radiusRange: 50...120, angleRange: 0.1...0.9, noiseAmp: 0.5, seed: &seed)
        let (s2, e2) = makeFiniteBody(count: 120, center: c2, thetaDeg: -15, radiusRange: 50...120, angleRange: 2.0...2.9, noiseAmp: 0.5, seed: &seed)

        // 105 个背景小噪声点（约占总点数 30%，位移 < 1% 短边 = 4.8px）
        var sb: [CGPoint] = [], eb: [CGPoint] = []
        for _ in 0..<105 {
            let p0 = CGPoint(x: 20 + 440 * rand01(), y: 20 + 440 * rand01())
            let p1 = CGPoint(x: p0.x + CGFloat((rand01() * 2 - 1) * 2.5), y: p0.y + CGFloat((rand01() * 2 - 1) * 2.5))
            sb.append(p0); eb.append(p1)
        }

        let bodies = LinkageDetector.segmentFiniteRotations(
            startPoints: s1 + s2 + sb,
            endPoints: e1 + e2 + eb,
            shortSide: 480,
            seed: 42
        )
        XCTAssertEqual(bodies.count, 2)

        var correct = 0
        for trueC in [c1, c2] {
            let match = try XCTUnwrap(bodies.min {
                hypot(Double($0.center.x - trueC.x), Double($0.center.y - trueC.y)) <
                hypot(Double($1.center.x - trueC.x), Double($1.center.y - trueC.y))
            })
            let expectedRange = (trueC == c1) ? (0..<120) : (120..<240)
            correct += match.inlierIndices.filter { expectedRange.contains($0) }.count
        }
        XCTAssertGreaterThan(Double(correct) / 240.0, 0.95)
    }

    // 9（§3.3）. 整幅画面加一个旋转 3° + 缩放 1.02 的「手晃」后对齐 → 不多出杆
    func testCameraShakeRotationAndScaleCompensated() {
        let size = CGSize(width: 480, height: 640)
        var s: [CGPoint] = []
        var e: [CGPoint] = []
        let cx = 240.0, cy = 320.0
        let alpha = 3.0 * .pi / 180.0
        let scale = 1.02
        let ca = cos(alpha), sa = sin(alpha)

        for gy in stride(from: 24.0, to: 616.0, by: 36.0) {
            for gx in stride(from: 24.0, to: 456.0, by: 36.0) {
                let p0 = CGPoint(x: gx, y: gy)
                let dx = gx - cx, dy = gy - cy
                let x1 = cx + scale * (ca * dx - sa * dy) + 6.0
                let y1 = cy + scale * (sa * dx + ca * dy) - 4.0
                s.append(p0)
                e.append(CGPoint(x: x1, y: y1))
            }
        }

        let (aligned, medianBg, _) = LinkageDetector.compensateCameraMotion(startPoints: s, endPoints: e, imageSize: size)
        XCTAssertLessThan(medianBg, 1.0)
        let bodies = LinkageDetector.segmentFiniteRotations(startPoints: s, endPoints: aligned, shortSide: 480, seed: 42)
        XCTAssertTrue(bodies.isEmpty)
    }

    // 10（§3.4）. 给挂片种子点 → 挂片杆一定是包含该点的那根
    func testPlateSeedSelectsContainingBodyAsPlateArm() throws {
        var seed: UInt64 = 1004
        let c1 = CGPoint(x: 110, y: 200)
        let c2 = CGPoint(x: 340, y: 200)
        let (s1, e1) = makeFiniteBody(count: 110, center: c1, thetaDeg: 24, radiusRange: 50...110, angleRange: 0.1...0.8, noiseAmp: 0.4, seed: &seed)
        let (s2, e2) = makeFiniteBody(count: 110, center: c2, thetaDeg: -20, radiusRange: 50...110, angleRange: 2.1...2.9, noiseAmp: 0.4, seed: &seed)

        // 把种子放在第一根杆的点云内部
        let plateSeed = s1[55]
        let res = LinkageDetector.analyzeFiniteMotions(
            startPoints: s1 + s2,
            endPoints: e1 + e2,
            imageSize: CGSize(width: 480, height: 480),
            plateSeedPixel: plateSeed,
            wristStartPixel: s2[55],
            seed: 42
        )
        let plateLinkIdx = try XCTUnwrap(res.links.firstIndex(where: { $0.role == .plateArm }))
        // 挂片杆的内点必须主要来自第一根杆（0..<110）
        let inliers = res.linkInlierIndices[plateLinkIdx]
        let fromBody1 = inliers.filter { $0 < 110 }.count
        XCTAssertGreaterThan(Double(fromBody1) / Double(max(1, inliers.count)), 0.90)
    }

    // 11（§3.5）. 输出一致性：links[i] 的采样点全部属于第 i 根杆（防下标错位）
    func testOutputSamplePointsMatchLinkIdentity() throws {
        var seed: UInt64 = 1005
        let c1 = CGPoint(x: 90, y: 180)
        let c2 = CGPoint(x: 360, y: 220)
        let (s1, e1) = makeFiniteBody(count: 100, center: c1, thetaDeg: 22, radiusRange: 50...100, angleRange: 0.0...0.7, noiseAmp: 0.3, seed: &seed)
        let (s2, e2) = makeFiniteBody(count: 100, center: c2, thetaDeg: -22, radiusRange: 50...100, angleRange: 2.3...3.0, noiseAmp: 0.3, seed: &seed)

        let imgSize = CGSize(width: 480, height: 480)
        let res = LinkageDetector.analyzeFiniteMotions(
            startPoints: s1 + s2,
            endPoints: e1 + e2,
            imageSize: imgSize,
            plateSeedPixel: s2[50],
            wristStartPixel: s1[50],
            seed: 42
        )
        XCTAssertEqual(res.links.count, 2)
        for (i, link) in res.links.enumerated() {
            let memberSet = Set(res.linkInlierIndices[i])
            XCTAssertFalse(link.samplePointsVision.isEmpty)
            for sp in link.samplePointsVision {
                let px = Double(sp.x) * 480.0
                let py = Double(sp.y) * 480.0
                // 每个展示采样点都必须精确匹配该杆 linkInlierIndices[i] 里的某个点
                let matched = memberSet.contains { idx in
                    let p = (s1 + s2)[idx]
                    return hypot(Double(p.x) - px, Double(p.y) - py) < 1e-2
                }
                XCTAssertTrue(matched, "links[\(i)] 采样点出现下标错位")
            }
        }
    }

    // 12（§3.6）. 全是噪声 → 返回「没认出来」，不返回低把握的杆
    func testPureNoiseReturnsUnrecognizedAndNoLowConfidenceLinks() {
        var seed: UInt64 = 1006
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        var s: [CGPoint] = [], e: [CGPoint] = []
        for _ in 0..<180 {
            let p0 = CGPoint(x: 30 + 420 * rand01(), y: 30 + 420 * rand01())
            let p1 = CGPoint(x: p0.x + CGFloat((rand01() * 2 - 1) * 80), y: p0.y + CGFloat((rand01() * 2 - 1) * 80))
            s.append(p0); e.append(p1)
        }
        let res = LinkageDetector.analyzeFiniteMotions(startPoints: s, endPoints: e, imageSize: CGSize(width: 480, height: 480), seed: 42)
        XCTAssertEqual(res.kind, .unrecognized)
        XCTAssertTrue(res.links.isEmpty)
        XCTAssertNotNil(res.unrecognizedMessage)
    }

    // 13（§2.5 补充 8）. 一个大圆盘整体绕外部一点转 → 只认出 1 根杆（不被拆成多根）
    func testLargeDiscRotatingAroundExternalPivotIsSingleLink() throws {
        var seed: UInt64 = 1008
        func rand01() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        let externalPivot = CGPoint(x: 120, y: 240)
        let discCenter = CGPoint(x: 280, y: 240)
        let theta = 28.0 * .pi / 180.0
        var s: [CGPoint] = [], e: [CGPoint] = []
        for _ in 0..<220 {
            let r = 65.0 * sqrt(rand01())
            let a = 2.0 * .pi * rand01()
            let p0 = CGPoint(x: discCenter.x + CGFloat(r * cos(a)), y: discCenter.y + CGFloat(r * sin(a)))
            let p1Exact = LinkageDetector.rotatePoint(p0, around: externalPivot, by: theta)
            let p1 = CGPoint(x: p1Exact.x + CGFloat((rand01() * 2 - 1) * 1.2), y: p1Exact.y + CGFloat((rand01() * 2 - 1) * 1.2))
            s.append(p0); e.append(p1)
        }
        let bodies = LinkageDetector.segmentFiniteRotations(startPoints: s, endPoints: e, shortSide: 480, seed: 42)
        XCTAssertEqual(bodies.count, 1)
        let err = hypot(Double(bodies[0].center.x - externalPivot.x), Double(bodies[0].center.y - externalPivot.y))
        XCTAssertLessThan(err, 4.0)
    }

    // 14（§2.5 补充 9）. 转轴落在内点凸包内部 → 判无效、把握不超过 40%
    func testPivotInsideConvexHullMarkedInvalidAndLowConfidence() throws {
        var seed: UInt64 = 1009
        let center = CGPoint(x: 240, y: 240)
        // 点云 360° 均匀包住转轴中心，且包含紧贴转轴附近的点（模拟转轴错误落在挂片中间）
        let (s, e) = makeFiniteBody(count: 160, center: center, thetaDeg: 30, radiusRange: 8...90, angleRange: 0...(2 * .pi), noiseAmp: 0.4, seed: &seed)
        let bodies = LinkageDetector.segmentFiniteRotations(startPoints: s, endPoints: e, shortSide: 480, seed: 42)
        XCTAssertEqual(bodies.count, 1)
        XCTAssertFalse(bodies[0].isPivotValid)
        XCTAssertFalse(bodies[0].isFixedPivot)
        XCTAssertLessThanOrEqual(bodies[0].confidence, 40)
    }

    // 15（§2.5 补充 10）. 画面上下加 25% 静止黑边 + 一块静止文字 → 裁剪后结果与无黑边相同
    func testScreenRecordingStaticBordersAndTextCroppedAndMasked() {
        let w = 64, h = 80
        let topBar = 20     // 上 25% 静止黑边
        let bottomBar = 60  // 下 25% 静止黑边（有效区 y ∈ 20..<60）
        var frames: [[UInt8]] = []
        for f in 0..<4 {
            var img = [UInt8](repeating: 0, count: w * h)
            for y in topBar..<bottomBar {
                for x in 0..<w {
                    // 有效视频区有随时间变化的运动内容
                    img[y * w + x] = UInt8((40 + x * 2 + f * 25) % 200)
                }
            }
            // 在有效视频区右上角画一块始终静止、高对比度的文字块（白色 245 压在黑底 10 上）
            for y in 24..<32 {
                for x in 42..<58 {
                    img[y * w + x] = ((x + y) % 2 == 0) ? 245 : 10
                }
            }
            frames.append(img)
        }

        let (rect, isScreenRec) = LinkageDetector.detectActiveContentRect(framesLuma: frames, width: w, height: h)
        XCTAssertTrue(isScreenRec)
        XCTAssertEqual(Int(rect.minY), topBar)
        XCTAssertEqual(Int(rect.height), bottomBar - topBar)

        let mask = LinkageDetector.detectStaticOverlayMask(framesLuma: frames, width: w, height: h)
        // 静止文字块内部像素应被遮罩
        XCTAssertTrue(mask[28 * w + 50])
        // 普通运动区像素不被遮罩
        XCTAssertFalse(mask[48 * w + 16])

        // 裁剪后坐标映射应与无黑边视频得出完全一致的刚体旋转结果
        var seed: UInt64 = 1010
        let (sCrop, eCrop) = makeFiniteBody(count: 100, center: CGPoint(x: 80, y: 120), thetaDeg: 25, radiusRange: 40...100, noiseAmp: 0.3, seed: &seed)
        let sWithBar = sCrop.map { CGPoint(x: $0.x, y: $0.y + CGFloat(topBar)) }
        let eWithBar = eCrop.map { CGPoint(x: $0.x, y: $0.y + CGFloat(topBar)) }
        let sUncroppedBack = sWithBar.map { CGPoint(x: $0.x, y: $0.y - rect.minY) }
        let eUncroppedBack = eWithBar.map { CGPoint(x: $0.x, y: $0.y - rect.minY) }

        let bRef = LinkageDetector.segmentFiniteRotations(startPoints: sCrop, endPoints: eCrop, shortSide: 400, seed: 42)
        let bCropped = LinkageDetector.segmentFiniteRotations(startPoints: sUncroppedBack, endPoints: eUncroppedBack, shortSide: 400, seed: 42)
        XCTAssertEqual(bRef.count, 1)
        XCTAssertEqual(bCropped.count, 1)
        let diff = hypot(Double(bRef[0].center.x - bCropped[0].center.x), Double(bRef[0].center.y - bCropped[0].center.y))
        XCTAssertLessThan(diff, 1e-6)
    }
}
