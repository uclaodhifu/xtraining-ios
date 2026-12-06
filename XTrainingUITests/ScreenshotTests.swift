import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCaptureAppStoreScreenshots() throws {
        let env = ProcessInfo.processInfo.environment
        let outDir = env["SCREENSHOT_OUT_DIR"]
        let lang = env["DEMO_LANG"]
        let locale = env["DEMO_LOCALE"]
        let theme = env["DEMO_THEME"]
        let doubleLength = env["DEMO_DOUBLE_LENGTH"] == "YES"
        let rawScreens = env["DEMO_SCREENS"] ?? "home,log,progress,races,globe,resistance"
        let screens = rawScreens
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let outDir, !outDir.isEmpty {
            try? FileManager.default.createDirectory(
                at: URL(fileURLWithPath: outDir, isDirectory: true),
                withIntermediateDirectories: true
            )
        }

        let nameMap: [String: String] = [
            "home": "01-home",
            "log": "02-log",
            "progress": "03-progress",
            "races": "04-races",
            "globe": "05-globe",
            "resistance": "06-resistance",
            "me": "07-me",
            "privacy": "08-privacy",
        ]

        for (index, screen) in screens.enumerated() {
            let app = XCUIApplication()
            var args = ["-demoData", "YES", "-demoScreen", screen]
            if let theme, !theme.isEmpty {
                args += ["-demoTheme", theme]
            }
            if let lang, !lang.isEmpty {
                args += ["-AppleLanguages", "(\(lang))"]
            }
            if let locale, !locale.isEmpty {
                args += ["-AppleLocale", locale]
            }
            if doubleLength {
                args += ["-NSDoubleLocalizedStrings", "YES"]
            }
            app.launchArguments = args
            app.launch()

            // 等待页面与图表、地球动画渲染稳定
            let waitSeconds: TimeInterval = (screen == "globe" || screen == "progress" || screen == "resistance") ? 2.8 : 2.0
            Thread.sleep(forTimeInterval: waitSeconds)

            let fileBase = nameMap[screen] ?? String(format: "%02d-%@", index + 1, screen)
            let shot = XCUIScreen.main.screenshot()

            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = fileBase
            attachment.lifetime = .keepAlways
            add(attachment)

            if let outDir, !outDir.isEmpty {
                let dst = URL(fileURLWithPath: outDir, isDirectory: true)
                    .appendingPathComponent("\(fileBase).png")
                try? shot.pngRepresentation.write(to: dst, options: .atomic)
            }

            app.terminate()
        }
    }
}
