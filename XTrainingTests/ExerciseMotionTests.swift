import XCTest
import UIKit
@testable import XTraining

/// 动作库 3D 小人：每个动作都有姿势数据，并且能画出来
final class ExerciseMotionTests: XCTestCase {
    func testEveryLibraryExerciseHasMotion() {
        XCTAssertEqual(ExerciseMotionLib.all.count, ExerciseLib.builtIn.count, "ExerciseMotion.json 和动作库数量要一致")
        for ex in ExerciseLib.builtIn {
            XCTAssertNotNil(ExerciseMotionLib.motion(for: ex), "缺少 3D 动作：\(ex.name)")
        }
    }

    func testRigDrawsWholeCycleWithFiniteCamera() {
        for m in ExerciseMotionLib.all {
            let rig = ExerciseRig(motion: m, dark: false, accent: .systemPink)
            for t in stride(from: 0.0, through: 1.0, by: 0.25) { rig.draw(t: t) }
            let p = rig.camera.simdPosition
            XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.z.isFinite, "\(m.name) 镜头位置异常")
            XCTAssertGreaterThan(rig.radius, 0.2, "\(m.name) 取景范围异常")
            XCTAssertLessThan(rig.radius, 3, "\(m.name) 取景范围过大")
        }
    }

    func testMotionClockLoopsBetweenZeroAndOne() {
        XCTAssertEqual(MotionClock.phase(0), 0, accuracy: 1e-9)
        XCTAssertEqual(MotionClock.phase(1.3), 1, accuracy: 1e-9)
        for i in 0..<100 {
            let v = MotionClock.phase(Double(i) * 0.07)
            XCTAssertTrue((0...1).contains(v))
        }
    }
}
