import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private struct Batch {
        let subdir: String
        let lang: String?
        let locale: String?
        let theme: String?
        let screens: [String]
        let doubleLength: Bool
        let dynamicType: String?
    }

    private struct ShotConfigFile: Decodable {
        let outDir: String?
        let batches: String?
    }

    private func loadConfigFile() -> ShotConfigFile? {
        let candidates: [URL?] = [
            URL(fileURLWithPath: "/tmp/xtraining-shot-config.json"),
            Bundle(for: ScreenshotTests.self).url(forResource: "shot-config", withExtension: "json"),
        ]
        for url in candidates.compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url),
               let cfg = try? JSONDecoder().decode(ShotConfigFile.self, from: data) {
                return cfg
            }
        }
        return nil
    }

    func testCaptureAppStoreScreenshots() throws {
        let env = ProcessInfo.processInfo.environment
        let fileCfg = loadConfigFile()
        let outRoot = (env["SCREENSHOT_OUT_DIR"].flatMap { $0.isEmpty ? nil : $0 }) ?? fileCfg?.outDir
        let rawBatches = (env["DEMO_BATCHES"].flatMap { $0.isEmpty ? nil : $0 }) ?? fileCfg?.batches

        let batches: [Batch]
        if let rawBatches, !rawBatches.isEmpty {
            batches = rawBatches.split(separator: ";").compactMap { entry in
                let cols = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard cols.count >= 6 else { return nil }
                let screens = cols[4]
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                return Batch(
                    subdir: cols[0],
                    lang: cols[1].isEmpty ? nil : cols[1],
                    locale: cols[2].isEmpty ? nil : cols[2],
                    theme: cols[3].isEmpty ? nil : cols[3],
                    screens: screens,
                    doubleLength: cols[5].uppercased() == "YES",
                    dynamicType: cols.count >= 7 && !cols[6].isEmpty ? cols[6] : nil
                )
            }
        } else {
            let rawScreens = env["DEMO_SCREENS"] ?? "home,log,progress,races,globe,resistance"
            let screens = rawScreens
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            batches = [
                Batch(
                    subdir: "",
                    lang: env["DEMO_LANG"],
                    locale: env["DEMO_LOCALE"],
                    theme: env["DEMO_THEME"],
                    screens: screens,
                    doubleLength: env["DEMO_DOUBLE_LENGTH"] == "YES",
                    dynamicType: env["DEMO_DYNAMIC_TYPE"]
                )
            ]
        }

        let nameMap: [String: String] = [
            "splash-t0": "00a-splash-0s",
            "splash-t20": "00b-splash-020s",
            "splash-t40": "00c-splash-040s",
            "home": "01-home",
            "home-scroll": "01b-home-scroll",
            "home-chips": "01d-home-chips",
            "home-habits": "01h-home-habits",
            "home-untrained": "01c-home-untrained",
            "log": "02-log",
            "log-empty": "02b-log-empty",
            "log-pr1-switch": "02c-log-switch",
            "log-pr1-alldone": "02d-log-alldone",
            "log-pr1-swipe-undo": "02e-log-swipe-undo",
            "log-pr1-plate": "02f-log-plate",
            "progress": "03-progress",
            "body-age": "03b-body-age",
            "music-log": "03c-music-log",
            "music-hub": "02-music-hub",
            "music-playlist-detail": "03-music-playlist-detail",
            "cardio-setup": "02c-cardio-setup",
            "cardio-countdown": "02e-cardio-countdown",
            "cardio-live": "02d-cardio-live",
            "cardio-live-interval": "02f-cardio-live-interval",
            "cardio-island": "02g-cardio-island",
            "train-island": "02h-train-island",
            "lock-music-rest": "01-lock-music-rest",
            "lock-music-set": "02-lock-music-set",
            "races": "04-races",
            "globe": "05-globe",
            "resistance": "06-resistance",
            "focus": "02x-focus",
            "focus-ink": "02x2-focus-ink",
            "focus-mine": "02x3-focus-mine",
            "exlib-own": "05b-exlib-own",
            "exlib-mine": "05c-exlib-mine",
            "exlib-replace": "05d-exlib-replace",
            "focus-rest": "02y-focus-rest",
            "bar-result": "02z-bar-result",
            "me": "07-me",
            "body": "05-body",
            "body-band": "05b-body-band",
            "body-scroll": "05c-body-scroll",
            "body-edit": "05d-body-edit",
            "body-water": "05e-body-water",
            "body-weight": "05f-body-weight",
            "summary-ink": "02x3-summary-ink",
            "privacy": "08-privacy",
            "coach": "09-coach",
            "supplements": "10-supplements",
            "supplement-scan": "11-supplement-scan",
            "supplement-dose": "12-supplement-dose",
            "health-overview": "13-health-overview",
            "health-indicators": "14-health-indicators",
            "health-precheck": "15-health-precheck",
            "health-phenoage": "16-health-phenoage",
            "datawall-edit": "17-datawall-edit",
            "me-calendar": "04-me-calendar",
            "diet-scan": "04-diet-scan",
            "diet-search": "01-diet-search",
            "diet-barcode": "02-diet-barcode",
            "diet-photo": "03-diet-photo",
            "diet-photo-filled": "03b-diet-photo-filled",
            "diet-goal": "01-diet-goal",
            "diet-v4-today": "01-diet-v4-today",
            "diet-v4-add": "02-diet-v4-add",
            "diet-v4-portion": "03-diet-v4-portion",
            "diet-v4-supplement": "04-diet-v4-supplement",
            "diet-v4-goal": "05-diet-v4-goal",
            "diet-library": "06-diet-library",
            "tpl-home": "01-tpl-home",
            "tpl-plan": "02-tpl-plan",
            "home-start": "01-home-start",
            "home-start-trained": "01-home-start-trained",
            "home-rest-trained": "01d-home-rest-trained",
            "home-layout": "03-home-layout",
        ]

        print("ScreenshotTests: outRoot=\(outRoot ?? "nil") batches=\(batches.count)")

        for batch in batches {
            let targetDir: URL? = outRoot.flatMap { root in
                guard !root.isEmpty else { return nil }
                let base = URL(fileURLWithPath: root, isDirectory: true)
                return batch.subdir.isEmpty ? base : base.appendingPathComponent(batch.subdir, isDirectory: true)
            }
            if let targetDir {
                try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            }

            func saveShot(_ shot: XCUIScreenshot, fileBase: String) {
                let attachName = batch.subdir.isEmpty ? fileBase : "\(batch.subdir.replacingOccurrences(of: "/", with: "__"))__\(fileBase)"
                let attachment = XCTAttachment(screenshot: shot)
                attachment.name = attachName
                attachment.lifetime = .keepAlways
                add(attachment)

                if let targetDir {
                    let dst = targetDir.appendingPathComponent("\(fileBase).png")
                    try? shot.pngRepresentation.write(to: dst, options: .atomic)
                }
            }

            for (index, screen) in batch.screens.enumerated() {
                if screen == "diet-flow" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "diet-flow"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)

                    // 1. 首页平稳上滑至「身体数据」居中，保证白天/夜间 5 张小卡（含饮食与补剂）都完整露出
                    let dietTile = app.buttons["dietHomeTile"].firstMatch
                    let screenH = app.frame.height
                    for _ in 0..<4 {
                        if dietTile.exists && dietTile.frame.maxY > 0 && dietTile.frame.maxY < screenH * 0.68 {
                            break
                        }
                        let s = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                        let e = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34))
                        s.press(forDuration: 0.02, thenDragTo: e)
                        Thread.sleep(forTimeInterval: 0.65)
                    }
                    XCTAssertTrue(dietTile.waitForExistence(timeout: 5), "Missing dietHomeTile in INTERNAL build")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-diet-home")

                    // 2. 点饮食卡进饮食页（「今日」分栏）并截图
                    dietTile.tap()
                    Thread.sleep(forTimeInterval: 1.2)
                    let seg = app.descendants(matching: .any)["dietSegmentPicker"].firstMatch
                    XCTAssertTrue(seg.waitForExistence(timeout: 5), "Missing dietSegmentPicker in DietView")
                    XCTAssertTrue(seg.buttons.element(boundBy: 0).isSelected, "DietView should start on Today tab")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-diet-today")

                    // 3. 切到「我的食物库」分栏并截图
                    seg.buttons.element(boundBy: 1).tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    XCTAssertTrue(seg.buttons.element(boundBy: 1).isSelected, "Should switch to Food Library tab")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "03-diet-library")

                    // 4. 在「我的食物库」页右滑 → 应回到「今日」分栏（而非退出到首页）
                    let libStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.55))
                    let libEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.55))
                    libStart.press(forDuration: 0.02, thenDragTo: libEnd)
                    Thread.sleep(forTimeInterval: 1.0)
                    XCTAssertTrue(seg.waitForExistence(timeout: 4), "Swiping right on Food Library should stay in DietView")
                    XCTAssertTrue(seg.buttons.element(boundBy: 0).isSelected, "Swiping right on Food Library should return to Today tab")

                    // 5. 在「今日」页内容区往右轻滑 → 应跟手返回首页
                    let backStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.52))
                    let backEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.52))
                    backStart.press(forDuration: 0.02, thenDragTo: backEnd, withVelocity: .fast, thenHoldForDuration: 0)
                    Thread.sleep(forTimeInterval: 1.2)
                    XCTAssertTrue(dietTile.waitForExistence(timeout: 5), "Full-screen swipe back on Today tab should return to Home")
                    continue
                }

                if screen == "diet-ring-flow" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "diet-v4-today"]
                    if let theme = batch.theme, !theme.isEmpty { args += ["-demoTheme", theme] }
                    if let lang = batch.lang, !lang.isEmpty { args += ["-AppleLanguages", "(\(lang))"] }
                    if let locale = batch.locale, !locale.isEmpty { args += ["-AppleLocale", locale] }
                    app.launchArguments = args
                    app.launch()

                    let ring = app.buttons["dietRingButton"].firstMatch
                    XCTAssertTrue(ring.waitForExistence(timeout: 10), "Missing dietRingButton")
                    Thread.sleep(forTimeInterval: 1.5)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-ring-first")
                    let before = ring.label
                    ring.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    XCTAssertNotEqual(ring.label, before, "Tapping the ring should switch left / eaten")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-ring-tapped")
                    ring.tap()

                    app.buttons["dietMacro_protein"].firstMatch.tap()
                    Thread.sleep(forTimeInterval: 1.2)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "03-protein-foods")
                    app.swipeDown(velocity: .fast)
                    Thread.sleep(forTimeInterval: 1.0)

                    app.buttons["dietOverviewGoalButton"].firstMatch.tap()
                    XCTAssertTrue(app.buttons["dietGoalDoneButton"].waitForExistence(timeout: 5), "Goal row should open diet goals")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "04-goal")
                    continue
                }

                if screen == "diet-pick-flow" {
                    func launch(_ demoScreen: String) -> XCUIApplication {
                        let app = XCUIApplication()
                        var args = ["-demoData", "YES", "-demoScreen", demoScreen]
                        if let theme = batch.theme, !theme.isEmpty { args += ["-demoTheme", theme] }
                        if let lang = batch.lang, !lang.isEmpty { args += ["-AppleLanguages", "(\(lang))"] }
                        if let locale = batch.locale, !locale.isEmpty { args += ["-AppleLocale", locale] }
                        app.launchArguments = args
                        app.launch()
                        return app
                    }

                    // 1. 食物库：不搜索就看得到食物，点加号选个数
                    var app = launch("diet-library")
                    let addEgg = app.buttons["dietAdd_cn-0135"].firstMatch
                    XCTAssertTrue(addEgg.waitForExistence(timeout: 12), "Egg should be visible without searching")
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-library")
                    addEgg.tap()
                    app.buttons["dietAdd_cn-0096"].firstMatch.tap()
                    XCTAssertTrue(app.buttons["dietTrayCommitButton"].waitForExistence(timeout: 4), "Tray bar should appear")
                    let eggAmount = app.staticTexts["dietAmount_cn-0135"].firstMatch
                    let before = eggAmount.label
                    app.buttons["dietAdd_cn-0135"].firstMatch.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertNotEqual(eggAmount.label, before, "Plus should add one more egg")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-library-picked")

                    // 2. 点开鸡蛋和鸡胸肉的份量页
                    app.buttons["dietTile_cn-0135"].firstMatch.tap()
                    XCTAssertTrue(app.buttons["portionCount_3"].waitForExistence(timeout: 5), "Egg page should count by piece")
                    app.buttons["portionCount_3"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertEqual(app.staticTexts["portionKcal"].label, "215")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "03-egg")
                    app.buttons["portionConfirmButton"].tap()
                    Thread.sleep(forTimeInterval: 1.0)

                    app.buttons["dietTile_cn-0096"].firstMatch.tap()
                    XCTAssertTrue(app.buttons["portionCount_1.5"].waitForExistence(timeout: 5), "Chicken page should count by half pieces")
                    app.buttons["portionCount_1.5"].tap()
                    app.buttons["portionVariant_cn-0097"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "04-chicken")
                    app.buttons["portionModeButton"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "05-chicken-grams")
                    app.buttons["portionCloseButton"].tap()
                    Thread.sleep(forTimeInterval: 0.8)

                    // 3. 其他分类和搜索
                    app.buttons["dietChip_veggie"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "06-veggie")
                    app.buttons["dietChip_mine"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "07-mine")
                    app.textFields["dietFoodSearchField"].tap()
                    app.textFields["dietFoodSearchField"].typeText("egg")
                    XCTAssertTrue(app.buttons["dietRow_cn-0136"].waitForExistence(timeout: 5), "Search should find fried egg")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "08-search")

                    // 4. 记入后回到今日，那一餐展开
                    app.buttons["dietTrayCommitButton"].tap()
                    XCTAssertTrue(app.buttons["dietRingButton"].waitForExistence(timeout: 6), "Logging should return to Today")
                    Thread.sleep(forTimeInterval: 1.2)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "09-logged")

                    // 5. 今日页点一下就记，再点加一个，撤销退回一步
                    app = launch("diet-v4-today")
                    let quickEgg = app.buttons["dietQuick_cn-0135"].firstMatch
                    XCTAssertTrue(quickEgg.waitForExistence(timeout: 12), "Quick row should offer eggs")
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "10-today")
                    if !quickEgg.isHittable { app.scrollViews.firstMatch.swipeLeft() }
                    quickEgg.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    let first = quickEgg.label
                    quickEgg.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertNotEqual(quickEgg.label, first, "Second tap should add one more")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "11-quick-logged")
                    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'undoBar'")).firstMatch.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertEqual(quickEgg.label, first, "Undo should step back once")
                    app.buttons["dietMealPlus_dinner"].firstMatch.tap()
                    XCTAssertTrue(app.buttons["dietAddMealMenu"].waitForExistence(timeout: 5), "Plus should open the add sheet")
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "12-add-sheet")
                    continue
                }

                if screen == "sleep-steps-flow" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "sleep-steps-flow"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)

                    // 1. 身体页固定有睡眠和步数两张小卡
                    let sleepTile = app.buttons["sleepHomeTile"].firstMatch
                    let stepsTile = app.buttons["stepsHomeTile"].firstMatch
                    if !sleepTile.isHittable || !stepsTile.isHittable {
                        app.swipeUp()
                        Thread.sleep(forTimeInterval: 0.5)
                    }
                    XCTAssertTrue(sleepTile.waitForExistence(timeout: 5), "Missing sleepHomeTile on Body page")
                    XCTAssertTrue(stepsTile.waitForExistence(timeout: 5), "Missing stepsHomeTile on Body page")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-home-sleep-steps")

                    // 2. 点步数卡进详情 → 截图 → 屏幕中间往右滑返回首页
                    stepsTile.tap()
                    Thread.sleep(forTimeInterval: 1.2)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-steps-detail")

                    let startCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.52))
                    let endCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.52))
                    startCoord.press(forDuration: 0.02, thenDragTo: endCoord)
                    Thread.sleep(forTimeInterval: 1.2)

                    XCTAssertTrue(sleepTile.waitForExistence(timeout: 5), "Full-screen swipe back should return to Home from StepsDetailView")

                    // 3. 点睡眠卡进详情 → 截图
                    sleepTile.tap()
                    Thread.sleep(forTimeInterval: 1.2)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "03-sleep-detail")
                    continue
                }

                if screen == "ex-unit-flow" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "me-unit"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)

                    // 1. 头像页「外观和单位」默认开关关闭 → 打开开关
                    let toggle = app.switches["perExerciseUnitToggle"]
                    if !toggle.exists || !toggle.isHittable {
                        app.swipeUp()
                        Thread.sleep(forTimeInterval: 0.6)
                    }
                    XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Missing perExerciseUnitToggle")
                    XCTAssertEqual(toggle.value as? String, "0", "Per-exercise unit toggle should default to OFF")
                    toggle.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertTrue(app.buttons["customizedExercisesRow"].waitForExistence(timeout: 4), "Missing customizedExercisesRow after turning ON")

                    // 2. 关掉头像页进入记录页 → 出现 kg/lb 分段 → 把「上斜卧推」切 lb → 截图
                    func closeProfile() {
                        app.navigationBars.buttons.firstMatch.tap()
                        Thread.sleep(forTimeInterval: 0.8)
                        app.buttons["profileCloseButton"].tap()
                    }
                    closeProfile()
                    Thread.sleep(forTimeInterval: 1.0)
                    let heroBtn = app.buttons["homeHeroActionButton"]
                    XCTAssertTrue(heroBtn.waitForExistence(timeout: 5), "Missing homeHeroActionButton")
                    heroBtn.tap()
                    Thread.sleep(forTimeInterval: 1.2)

                    let picker = app.segmentedControls["exUnitPicker_上斜卧推"].firstMatch
                    if !picker.exists || !picker.isHittable {
                        app.swipeUp()
                        Thread.sleep(forTimeInterval: 0.6)
                    }
                    XCTAssertTrue(picker.waitForExistence(timeout: 5), "Missing exUnitPicker_上斜卧推 when toggle is ON")
                    picker.buttons["lb"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertTrue(picker.buttons["lb"].isSelected, "lb should be selected after tap")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-ex-unit-log")

                    // 3. 保存关闭再重进记录页 → 验证仍是 lb
                    app.buttons["entrySaveButton"].tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    heroBtn.tap()
                    Thread.sleep(forTimeInterval: 1.2)
                    let pickerAgain = app.segmentedControls["exUnitPicker_上斜卧推"].firstMatch
                    if !pickerAgain.exists || !pickerAgain.isHittable {
                        app.swipeUp()
                        Thread.sleep(forTimeInterval: 0.6)
                    }
                    XCTAssertTrue(pickerAgain.waitForExistence(timeout: 5), "Missing exUnitPicker_上斜卧推 after reopen")
                    XCTAssertTrue(pickerAgain.buttons["lb"].isSelected, "lb should persist after reopen")
                    app.buttons["entryCancelButton"].tap()
                    Thread.sleep(forTimeInterval: 0.8)

                    // 4. 回「我」页截单位区（显示 1 个）→ 关掉开关 → 再进记录页验证分段消失
                    app.buttons["avatarButton"].firstMatch.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    app.buttons["profileLookRow"].tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-ex-unit-me")

                    let toggleOff = app.switches["perExerciseUnitToggle"].firstMatch
                    XCTAssertTrue(toggleOff.waitForExistence(timeout: 5))
                    toggleOff.tap()
                    Thread.sleep(forTimeInterval: 0.8)

                    closeProfile()
                    Thread.sleep(forTimeInterval: 0.8)
                    heroBtn.tap()
                    Thread.sleep(forTimeInterval: 1.2)
                    XCTAssertFalse(app.segmentedControls["exUnitPicker_上斜卧推"].exists, "Per-exercise picker should disappear when toggle is OFF")
                    continue
                }

                if screen == "home-datawall-color" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "home-datawall-color"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)

                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-datawall-pending")

                    let suppBtn = app.buttons["supplementHomeActionButton"]
                    if suppBtn.waitForExistence(timeout: 5) {
                        suppBtn.tap()
                        Thread.sleep(forTimeInterval: 0.7)
                        suppBtn.tap()
                        Thread.sleep(forTimeInterval: 1.0)
                    }
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-datawall-done")
                    continue
                }

                if screen == "rest-machine-flow" {
                    func launch(_ demoScreen: String) -> XCUIApplication {
                        let app = XCUIApplication()
                        var args = ["-demoData", "YES", "-demoScreen", demoScreen]
                        if let theme = batch.theme, !theme.isEmpty {
                            args += ["-demoTheme", theme]
                        }
                        if let lang = batch.lang, !lang.isEmpty {
                            args += ["-AppleLanguages", "(\(lang))"]
                        }
                        if let locale = batch.locale, !locale.isEmpty {
                            args += ["-AppleLocale", locale]
                        }
                        app.launchArguments = args
                        app.launch()
                        return app
                    }

                    // ① 记录页：完成一组自动开始休息 + 下一组提示行
                    let app1 = launch("log-autorest")
                    Thread.sleep(forTimeInterval: 1.8)
                    XCTAssertTrue(app1.otherElements["restNextUpLine"].exists || app1.staticTexts["restNextUpLine"].exists || app1.staticTexts["下一组"].exists || app1.staticTexts["Next"].exists, "Rest next-up header should be visible")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-log-autorest")

                    // ② 「我」页：组间休息开关 + 默认时长
                    let app2 = launch("me-rest")
                    Thread.sleep(forTimeInterval: 2.0)
                    let autoToggle = app2.switches["autoRestToggle"].firstMatch
                    XCTAssertTrue(autoToggle.waitForExistence(timeout: 5), "Missing autoRestToggle in MeView")
                    XCTAssertEqual(autoToggle.value as? String, "1", "autoRestToggle should default to ON")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-me-rest")

                    // ③ 动作拍器械照片 → 识别确认页
                    let app3 = launch("log-machine-recognize")
                    Thread.sleep(forTimeInterval: 2.2)
                    XCTAssertTrue(app3.buttons["machineSaveButton"].waitForExistence(timeout: 5), "Missing machineSaveButton in MachineRecognizeSheet")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "03-machine-recognize")

                    // ④ 下次记录：动作卡片显示缩略图 + 器械名 · 品牌 + 点开看大图
                    let app4 = launch("log-machine-saved")
                    Thread.sleep(forTimeInterval: 2.0)
                    XCTAssertTrue(app4.buttons["machineInfoRow"].waitForExistence(timeout: 5), "Missing machineInfoRow in EntryView")
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "04-machine-saved")
                    continue
                }

                // 练完后点「今日训练」：点动作打开只读小结
                if screen == "home-today-summary" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "home-pr3-after"]
                    if let theme = batch.theme, !theme.isEmpty { args += ["-demoTheme", theme] }
                    if let lang = batch.lang, !lang.isEmpty { args += ["-AppleLanguages", "(\(lang))"] }
                    if let locale = batch.locale, !locale.isEmpty { args += ["-AppleLocale", locale] }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)
                    let row = app.buttons["homeTodayRow"].firstMatch
                    XCTAssertTrue(row.waitForExistence(timeout: 10), "Missing homeTodayRow")
                    row.tap()
                    // 小结页外层的标识会盖住里面按钮的标识，按文字找
                    let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["关闭", "Close"])).firstMatch
                    _ = close.waitForExistence(timeout: 5)
                    print("TODAY-SUMMARY-BUTTONS: " + app.buttons.allElementsBoundByIndex.prefix(30).map { "\($0.identifier)|\($0.label)" }.joined(separator: " ; "))
                    XCTAssertTrue(close.waitForExistence(timeout: 5), "Tapping a finished exercise should open the workout summary")
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-home-today-summary")
                    close.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    continue
                }

                if screen == "home-done-flow" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "home"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)

                    // ① 已练未完成（白色「▶ 继续训练」）
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-home-trained")

                    // ② 点「完成训练 · N 组」→ 大卡变成玻璃「✓ 查看今天训练」+「今天练完了」
                    let finishBtn = app.buttons["homeFinishWorkoutButton"].firstMatch
                    XCTAssertTrue(finishBtn.waitForExistence(timeout: 5), "Missing homeFinishWorkoutButton")
                    finishBtn.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-home-done")

                    // ③ 点「✓ 看小结」应打开只读练完小结（底部「关闭」）
                    let heroBtn = app.buttons["homeHeroActionButton"].firstMatch
                    XCTAssertTrue(heroBtn.waitForExistence(timeout: 5), "Missing homeHeroActionButton")
                    heroBtn.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    let closeSummaryBtn = app.buttons["summaryConfirmButton"].firstMatch
                    XCTAssertTrue(closeSummaryBtn.waitForExistence(timeout: 5), "Tapping done hero button should open workout summary")
                    closeSummaryBtn.tap()
                    Thread.sleep(forTimeInterval: 0.8)

                    // ④ 点「还要继续练」恢复为「▶ 继续训练」
                    let keepBtn = app.buttons["homeKeepTrainingButton"].firstMatch
                    XCTAssertTrue(keepBtn.waitForExistence(timeout: 5), "Missing homeKeepTrainingButton")
                    keepBtn.tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    XCTAssertTrue(app.buttons["homeFinishWorkoutButton"].waitForExistence(timeout: 5), "Finish button should reappear after Keep Training")
                    continue
                }

                if screen == "home-rest-flow" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "home-untrained"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    if batch.doubleLength {
                        args += ["-NSDoubleLocalizedStrings", "YES"]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 1.8)

                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01c-home-normal")

                    let restBtn = app.buttons["homeRestToggleButton"]
                    XCTAssertTrue(restBtn.waitForExistence(timeout: 5), "Missing homeRestToggleButton")
                    restBtn.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01d-home-rest")

                    let heroBtn = app.buttons["homeHeroActionButton"]
                    XCTAssertTrue(heroBtn.waitForExistence(timeout: 5), "Missing homeHeroActionButton")
                    heroBtn.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01e-home-resumed")
                    continue
                }

                if screen == "coach-v1-flow" {
                    func launchScreen(_ target: String) -> XCUIApplication {
                        let app = XCUIApplication()
                        var args = ["-demoData", "YES", "-demoScreen", target]
                        if let theme = batch.theme, !theme.isEmpty { args += ["-demoTheme", theme] }
                        if let lang = batch.lang, !lang.isEmpty { args += ["-AppleLanguages", "(\(lang))"] }
                        if let locale = batch.locale, !locale.isEmpty { args += ["-AppleLocale", locale] }
                        app.launchArguments = args
                        app.launch()
                        return app
                    }

                    // 1. 首页大队长卡：点头像进对话；点文字进今日处方，再点里面的头像也进对话
                    func launchHomeAtCoachCard() -> XCUIApplication {
                        let app = launchScreen("home")
                        let avatar = app.buttons["coachHomeAvatar"].firstMatch
                        XCTAssertTrue(avatar.waitForExistence(timeout: 10), "Missing coachHomeAvatar")
                        for _ in 0..<8 {
                            if avatar.frame.minY >= 60 && avatar.frame.maxY <= app.frame.height - 110 { break }
                            let s = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                            let e = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44))
                            s.press(forDuration: 0.02, thenDragTo: e)
                            Thread.sleep(forTimeInterval: 0.7)
                        }
                        return app
                    }

                    let homeApp = launchHomeAtCoachCard()
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01-coach-home-card")
                    homeApp.buttons["coachHomeAvatar"].firstMatch.tap()
                    XCTAssertTrue(
                        homeApp.descendants(matching: .any)["coachChatInput"].firstMatch.waitForExistence(timeout: 5),
                        "Home avatar did not open chat"
                    )
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01b-coach-avatar-chat")

                    let rxApp = launchHomeAtCoachCard()
                    rxApp.buttons["coachHomeRxOpen"].firstMatch.tap()
                    XCTAssertTrue(
                        rxApp.descendants(matching: .any)["coachHomeRxCard"].firstMatch.waitForExistence(timeout: 5),
                        "Missing coachHomeRxCard"
                    )
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01c-coach-rx")
                    rxApp.buttons["coachRxHeader"].firstMatch.tap()
                    XCTAssertTrue(
                        rxApp.descendants(matching: .any)["coachChatInput"].firstMatch.waitForExistence(timeout: 5),
                        "Rx header did not open chat"
                    )
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "01d-coach-rx-chat")

                    // 2. 大队长对话：记一餐确认卡（顶部区域）
                    let coachApp = launchScreen("coach")
                    Thread.sleep(forTimeInterval: 2.0)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "02-coach-meal")

                    // 3. 大队长对话：向下滚看「卧推为啥俩月没涨」回答与快捷建议按钮
                    let startCoord = coachApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
                    let endCoord = coachApp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
                    startCoord.press(forDuration: 0.02, thenDragTo: endCoord)
                    Thread.sleep(forTimeInterval: 0.8)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "03-coach-plateau")
                    continue
                }

                if screen == "home-pr3-after-scroll" || screen == "home-pr3-before-scroll" {
                    let before = screen == "home-pr3-before-scroll"
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", screen]
                    if let theme = batch.theme, !theme.isEmpty { args += ["-demoTheme", theme] }
                    if let lang = batch.lang, !lang.isEmpty { args += ["-AppleLanguages", "(\(lang))"] }
                    if let locale = batch.locale, !locale.isEmpty { args += ["-AppleLocale", locale] }
                    if let dt = batch.dynamicType, !dt.isEmpty {
                        args += ["-demoDynamicType", dt]
                        if dt.lowercased() == "ax5" || dt.lowercased() == "max" || dt.lowercased() == "xxxl" {
                            args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"]
                        }
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 2.0)

                    let target = app.descendants(matching: .any)[before ? "homeMonthCard" : "homeTomorrowCard"].firstMatch
                    let screenH = app.frame.height
                    for _ in 0..<8 {
                        if target.exists && target.frame.maxY > 0 && target.frame.maxY <= screenH - 70 {
                            break
                        }
                        let s = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
                        let e = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34))
                        s.press(forDuration: 0.02, thenDragTo: e)
                        Thread.sleep(forTimeInterval: 0.65)
                    }
                    saveShot(XCUIScreen.main.screenshot(), fileBase: before ? "01-home-before-bottom" : "01-home-after-todo-tomorrow")
                    continue
                }

                if screen == "me-unit" {
                    let app = XCUIApplication()
                    var args = ["-demoData", "YES", "-demoScreen", "me"]
                    if let theme = batch.theme, !theme.isEmpty {
                        args += ["-demoTheme", theme]
                    }
                    if let lang = batch.lang, !lang.isEmpty {
                        args += ["-AppleLanguages", "(\(lang))"]
                    }
                    if let locale = batch.locale, !locale.isEmpty {
                        args += ["-AppleLocale", locale]
                    }
                    app.launchArguments = args
                    app.launch()
                    Thread.sleep(forTimeInterval: 1.8)
                    app.swipeUp()
                    Thread.sleep(forTimeInterval: 0.9)
                    saveShot(XCUIScreen.main.screenshot(), fileBase: "07b-me-unit")
                    continue
                }

                let app = XCUIApplication()
                var args = ["-demoData", "YES", "-demoScreen", screen]
                if let theme = batch.theme, !theme.isEmpty {
                    args += ["-demoTheme", theme]
                }
                if let lang = batch.lang, !lang.isEmpty {
                    args += ["-AppleLanguages", "(\(lang))"]
                }
                if let locale = batch.locale, !locale.isEmpty {
                    args += ["-AppleLocale", locale]
                }
                if batch.doubleLength {
                    args += ["-NSDoubleLocalizedStrings", "YES"]
                }
                if let dt = batch.dynamicType, !dt.isEmpty {
                    args += ["-demoDynamicType", dt]
                    if dt.lowercased() == "ax5" || dt.lowercased() == "max" || dt.lowercased() == "xxxl" {
                        args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"]
                    }
                }
                app.launchArguments = args
                app.launch()

                let waitSeconds: TimeInterval = (screen == "globe" || screen == "progress" || screen == "resistance" || screen.hasPrefix("health-") || screen == "datawall-edit") ? 2.6 : 1.8
                Thread.sleep(forTimeInterval: waitSeconds)

                let fileBase = nameMap[screen] ?? String(format: "%02d-%@", index + 1, screen)
                saveShot(XCUIScreen.main.screenshot(), fileBase: fileBase)
            }
        }
    }
}
