import XCTest

/// 首页上滑回顶 & 全量二级页进出右滑返回 Hitches 自动化实测套件（供云端改前 vs 改后对比）
/// 使用 Apple 官方 XCTOSSignpostMetric（底层与 Instruments Animation Hitches 同一套 CoreAnimation signpost）
final class PerfHitchAuditTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func launchApp(screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-demoData", "YES",
            "-demoScreen", screen,
            "-demoTheme", "light",
        ]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 15)
        Thread.sleep(forTimeInterval: 0.9)
        return app
    }

    private func fullSwipeBack(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.50))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.50))
        start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.0)
    }

    private func edgeSwipeBack(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.50))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.50))
        start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.0)
    }

    private func scrollUntilVisible(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 6) -> Bool {
        if element.exists && element.isHittable { return true }
        for _ in 0..<maxSwipes {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
            start.press(forDuration: 0.01, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.22)
            if element.exists && element.isHittable { return true }
        }
        return element.exists
    }

    private func runPushPop10x(
        pageName: String,
        screen: String,
        useFullSwipe: Bool,
        elementProvider: (XCUIApplication) -> XCUIElement
    ) {
        let app = launchApp(screen: screen)
        let target = elementProvider(app)
        guard scrollUntilVisible(target, in: app) else {
            print("[PerfHitchAudit] \(pageName): SKIPPED (element not found)")
            XCTFail("\(pageName): target element not found")
            return
        }

        let opts = XCTMeasureOptions()
        opts.iterationCount = 1
        measure(metrics: [XCTOSSignpostMetric.navigationTransitionMetric], options: opts) {
            var completed = 0
            for _ in 0..<10 {
                let el = elementProvider(app)
                guard el.waitForExistence(timeout: 3) else { break }
                el.tap()
                Thread.sleep(forTimeInterval: 0.42)
                if useFullSwipe {
                    fullSwipeBack(app)
                } else {
                    edgeSwipeBack(app)
                }
                Thread.sleep(forTimeInterval: 0.42)
                completed += 1
            }
            print("[PerfHitchAudit] \(pageName): completed=\(completed)/10")
        }
        app.terminate()
    }

    // 1. 首页从中部快速甩回顶部 10 次
    func test01_HomeFlickToTop10x() {
        let app = launchApp(screen: "home")
        let opts = XCTMeasureOptions()
        opts.iterationCount = 1
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: opts) {
            for _ in 0..<10 {
                let midStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                let midEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
                midStart.press(forDuration: 0.01, thenDragTo: midEnd, withVelocity: .fast, thenHoldForDuration: 0.0)
                Thread.sleep(forTimeInterval: 0.22)

                let topStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
                let topEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
                topStart.press(forDuration: 0.01, thenDragTo: topEnd, withVelocity: .fast, thenHoldForDuration: 0.0)
                Thread.sleep(forTimeInterval: 0.30)
            }
            print("[PerfHitchAudit] 首页甩回顶部: completed=10/10")
        }
        app.terminate()
    }

    // 2–7. 首页身体数据卡片二级页（全屏右滑返回各 10 次）
    func test02_Home_Steps10x() {
        runPushPop10x(pageName: "首页-步数详情", screen: "home-sleep-steps", useFullSwipe: true) {
            $0.buttons["stepsHomeTile"].firstMatch
        }
    }

    func test03_Home_Sleep10x() {
        runPushPop10x(pageName: "首页-睡眠详情", screen: "home-sleep-steps", useFullSwipe: true) {
            $0.buttons["sleepHomeTile"].firstMatch
        }
    }

    func test04_Home_PRList10x() {
        runPushPop10x(pageName: "首页-个人纪录", screen: "home-sleep-steps", useFullSwipe: true) {
            $0.staticTexts["个人纪录"].firstMatch
        }
    }

    func test05_Home_Supplements10x() {
        runPushPop10x(pageName: "首页-补剂柜", screen: "home-sleep-steps", useFullSwipe: true) {
            $0.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '补剂'")).firstMatch
        }
    }

    func test06_Home_Diet10x() {
        runPushPop10x(pageName: "首页-饮食", screen: "diet-home", useFullSwipe: true) {
            $0.buttons["dietHomeTile"].firstMatch
        }
    }

    func test07_Home_Streak10x() {
        runPushPop10x(pageName: "首页-坚持详情", screen: "home-datawall-color", useFullSwipe: true) {
            $0.staticTexts["坚持"].firstMatch
        }
    }

    // 8–14. 「我」页二级页面（进出返回各 10 次）
    func test08_Me_HealthLab10x() {
        runPushPop10x(pageName: "我-体检", screen: "me", useFullSwipe: true) {
            $0.staticTexts["体检"].firstMatch
        }
    }

    func test09_Me_Heart10x() {
        runPushPop10x(pageName: "我-心率恢复", screen: "me", useFullSwipe: false) {
            $0.staticTexts["心率恢复"].firstMatch
        }
    }

    func test10_Me_ExerciseLib10x() {
        runPushPop10x(pageName: "我-动作库", screen: "me", useFullSwipe: false) {
            $0.staticTexts["动作库"].firstMatch
        }
    }

    func test11_Me_Anchor10x() {
        runPushPop10x(pageName: "我-阶段对比", screen: "me", useFullSwipe: false) {
            $0.staticTexts["阶段对比"].firstMatch
        }
    }

    func test12_Me_Creators10x() {
        runPushPop10x(pageName: "我-健身博主", screen: "me", useFullSwipe: false) {
            $0.staticTexts["健身博主"].firstMatch
        }
    }

    func test13_Me_DataSources10x() {
        runPushPop10x(pageName: "我-数据来源", screen: "me", useFullSwipe: false) {
            $0.staticTexts["数据来源"].firstMatch
        }
    }

    func test14_Me_BlockedUsers10x() {
        runPushPop10x(pageName: "我-已屏蔽的用户", screen: "me", useFullSwipe: false) {
            $0.staticTexts["已屏蔽的用户"].firstMatch
        }
    }
}
