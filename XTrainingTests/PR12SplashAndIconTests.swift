import SwiftUI
import UIKit
import XCTest
@testable import XTraining

final class PR12SplashAndIconTests: XCTestCase {

    func testSplashHostNeverAppliesScaleTransitionToRootView() {
        XCTAssertFalse(
            SplashHost.rootUsesScaleTransition,
            "RootView 与液态玻璃底栏绝不能参与缩放动画"
        )
        XCTAssertFalse(SplashHost.shouldSkipSplashOnLaunch(demoActive: false, demoScreen: nil))
        XCTAssertTrue(SplashHost.shouldSkipSplashOnLaunch(demoActive: true, demoScreen: "home"))
        XCTAssertFalse(SplashHost.shouldSkipSplashOnLaunch(demoActive: true, demoScreen: "splash-t0"))
    }

    func testSplashTimelineStaysWithinLimitAndReachesOver90PctBeforeFade() {
        XCTAssertEqual(SplashTimeline.holdSeconds, 0.30, accuracy: 0.001)
        XCTAssertEqual(SplashTimeline.xFadeDuration, 0.10, accuracy: 0.001)
        XCTAssertEqual(SplashTimeline.reduceMotionFadeDuration, 0.25, accuracy: 0.001)
        XCTAssertLessThanOrEqual(SplashTimeline.totalDuration, 1.20, "整个开屏动画不能超过 1.2 秒")

        let pAtMaskFade = SplashXGeometry.springProgress(elapsed: SplashTimeline.expandWaitUntilOver90Pct)
        XCTAssertGreaterThan(pAtMaskFade, 0.90, "遮罩淡出前弹簧进度 p 应已超过 0.9")
    }

    func testSplashXGeometryExponentialScaleAndFullScreenCornerCoverage() {
        // 指数缩放映射：p=0 → 0.88x，p=1 → 70x
        XCTAssertEqual(SplashXGeometry.expandScale(forProgress: 0), 0.88, accuracy: 0.0001)
        XCTAssertEqual(SplashXGeometry.expandScale(forProgress: 1), 70.0, accuracy: 0.0001)
        XCTAssertEqual(SplashXGeometry.effectiveScale(baseScale: 1.0, expandProgress: 0), 1.0, accuracy: 0.0001)

        // 中点几何平均：sqrt(0.88 * 70)
        let midExpected = sqrt(0.88 * 70.0)
        XCTAssertEqual(Double(SplashXGeometry.expandScale(forProgress: 0.5)), midExpected, accuracy: 0.01)

        // 验证 12 顶点单闭合外轮廓在中心交汇处也在洞内（无 eoFill 中心实心菱形）
        let phoneRect = CGRect(x: 0, y: 0, width: 440, height: 956)
        XCTAssertEqual(SplashXGeometry.normalizedVertices.count, 12)
        XCTAssertTrue(
            SplashXGeometry.containsPoint(CGPoint(x: phoneRect.midX, y: phoneRect.midY), in: phoneRect, scale: 1.0),
            "X 中心交汇点必须落在 X 轮廓内部，确保 eoFill 挖空完全通透"
        )

        // p > 0.9 时（scale ≈ 45x）以及 70x 时，iPhone 与 iPad 四个角都应完全被 X 洞覆盖
        let scaleAt90 = SplashXGeometry.expandScale(forProgress: 0.9)
        for screen in [phoneRect, CGRect(x: 0, y: 0, width: 1032, height: 1376)] {
            let corners = [
                CGPoint(x: screen.minX, y: screen.minY),
                CGPoint(x: screen.maxX, y: screen.minY),
                CGPoint(x: screen.maxX, y: screen.maxY),
                CGPoint(x: screen.minX, y: screen.maxY),
            ]
            for corner in corners {
                XCTAssertTrue(
                    SplashXGeometry.containsPoint(corner, in: screen, scale: scaleAt90),
                    "p=0.9 时 X 洞应已覆盖屏幕四角 \(corner)"
                )
                XCTAssertTrue(
                    SplashXGeometry.containsPoint(corner, in: screen, scale: SplashXGeometry.maxExpandScale),
                    "scale=70 时 X 洞应已覆盖屏幕四角 \(corner)"
                )
            }
        }
    }

    func testSplashCutoutShapeAnimatableDataAndFrozenKeyframes() {
        var shape = SplashMaskCutoutShape(baseScale: 1.0, expandProgress: 0.0)
        shape.animatableData = AnimatablePair(0.88, 0.5)
        XCTAssertEqual(shape.baseScale, 0.88, accuracy: 0.0001)
        XCTAssertEqual(shape.expandProgress, 0.5, accuracy: 0.0001)
        XCTAssertFalse(shape.path(in: CGRect(x: 0, y: 0, width: 393, height: 852)).isEmpty)

        let k0 = SplashView.frozenKeyframe(for: "splash-t0")
        let k56 = SplashView.frozenKeyframe(for: "splash-t56")
        let k72 = SplashView.frozenKeyframe(for: "splash-t72")
        XCTAssertEqual(k0?.baseScale, 1.0)
        XCTAssertEqual(k0?.xFillOpacity, 1.0)
        XCTAssertNotNil(k56)
        XCTAssertGreaterThan(k56!.expandProgress, 0)
        XCTAssertLessThan(k56!.xFillOpacity, 1.0)
        XCTAssertNotNil(k72)
        XCTAssertGreaterThan(k72!.expandProgress, k56!.expandProgress)
        XCTAssertEqual(k72?.xFillOpacity, 0.0)
    }

    func testLaunchAssetsExistAndHaveExpectedColorsAndSize() {
        let launchX = UIImage(named: "LaunchX")
        XCTAssertNotNil(launchX, "LaunchX.imageset 必须成功编入主 App Bundle")
        if let launchX {
            XCTAssertEqual(launchX.size.width, 150, accuracy: 1)
            XCTAssertEqual(launchX.size.height, 147, accuracy: 1)
        }

        let launchBG = UIColor(named: "LaunchBG")
        XCTAssertNotNil(launchBG, "LaunchBG.colorset 必须成功编入主 App Bundle")
        if let launchBG {
            let light = launchBG.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let dark = launchBG.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
            var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0
            light.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
            dark.getRed(&dr, green: &dg, blue: &db, alpha: &da)
            // 白天 #F43F6E (244, 63, 110)
            XCTAssertEqual(lr, 244.0 / 255.0, accuracy: 0.01)
            XCTAssertEqual(lg, 63.0 / 255.0, accuracy: 0.01)
            XCTAssertEqual(lb, 110.0 / 255.0, accuracy: 0.01)
            // 夜间 #141416 (20, 20, 22)
            XCTAssertEqual(dr, 20.0 / 255.0, accuracy: 0.01)
            XCTAssertEqual(dg, 20.0 / 255.0, accuracy: 0.01)
            XCTAssertEqual(db, 22.0 / 255.0, accuracy: 0.01)
        }
    }
}
