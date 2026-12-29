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

    func testSplashTimelineIsShort() {
        XCTAssertEqual(SplashTimeline.holdSeconds, 0.10, accuracy: 0.001)
        XCTAssertEqual(SplashTimeline.totalDuration, 0.60, accuracy: 0.001, "整个开屏 0.6 秒")
        XCTAssertEqual(SplashTimeline.reduceMotionFadeDuration, 0.25, accuracy: 0.001)
        // 黑底淡完时已经收到大卡的位置，不会看到跳一下
        let end = SplashTimeline.contentFadeStart + SplashTimeline.contentFadeDuration - SplashTimeline.holdSeconds
        XCTAssertEqual(SplashTimeline.shrinkProgress(elapsed: 0), 0, accuracy: 0.0001)
        XCTAssertEqual(SplashTimeline.shrinkProgress(elapsed: end), 1, accuracy: 0.02)
    }

    func testSplashMorphStartsFullScreenAndEndsOnHeroCard() {
        let screen = CGSize(width: 440, height: 956)
        let hero = CGRect(x: 16, y: 150, width: 408, height: 281)
        XCTAssertEqual(SplashXGeometry.normalizedVertices.count, 12)
        XCTAssertEqual(SplashMorph.rect(progress: 0, screen: screen, hero: hero), CGRect(origin: .zero, size: screen))
        let end = SplashMorph.rect(progress: 1, screen: screen, hero: hero)
        XCTAssertEqual(end.minX, hero.minX, accuracy: 0.01)
        XCTAssertEqual(end.minY, hero.minY, accuracy: 0.01)
        XCTAssertEqual(end.width, hero.width, accuracy: 0.01)
        XCTAssertEqual(end.height, hero.height, accuracy: 0.01)
        XCTAssertEqual(SplashMorph.corner(progress: 1), SplashMorph.cardCorner, accuracy: 0.01)

        // 第 0 帧的 X 和系统启动图同样大小、正居中
        let x0 = SplashMorph.xPath(progress: 0, screen: screen, hero: hero).boundingRect
        XCTAssertEqual(x0.midX, 220, accuracy: 0.5)
        XCTAssertEqual(x0.midY, 478, accuracy: 0.5)
        XCTAssertEqual(x0.width, SplashXGeometry.baseSize.width, accuracy: 0.5)

        // 首页还没量到大卡时也有合理的位置
        let fallback = SplashMorph.fallbackHeroRect(screen: screen, safeTop: 62)
        XCTAssertTrue(CGRect(origin: .zero, size: screen).contains(fallback))
    }

    func testSplashFrozenKeyframes() {
        let k0 = SplashView.frozenKeyframe(for: "splash-t0")
        let k20 = SplashView.frozenKeyframe(for: "splash-t20")
        let k40 = SplashView.frozenKeyframe(for: "splash-t40")
        XCTAssertEqual(k0, .init(progress: 0, opacity: 1))
        XCTAssertEqual(k20?.opacity, 1)
        XCTAssertGreaterThan(k20?.progress ?? 0, 0)
        XCTAssertGreaterThan(k40?.progress ?? 0, k20?.progress ?? 1)
        XCTAssertLessThan(k40?.opacity ?? 1, 1)
        XCTAssertNil(SplashView.frozenKeyframe(for: "home"))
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
            // 白天、夜间都是首页大卡那块近黑 #121216
            for (r, g, b) in [(lr, lg, lb), (dr, dg, db)] {
                XCTAssertEqual(r, 18.0 / 255.0, accuracy: 0.01)
                XCTAssertEqual(g, 18.0 / 255.0, accuracy: 0.01)
                XCTAssertEqual(b, 22.0 / 255.0, accuracy: 0.01)
            }
        }
    }
}
