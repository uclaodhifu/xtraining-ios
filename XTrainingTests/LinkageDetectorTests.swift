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
}
