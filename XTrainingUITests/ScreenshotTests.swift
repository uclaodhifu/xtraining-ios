import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private struct Batch {
        let subdir: String
        let lang: String?
        let locale: String?
        let theme: String?
        let screens: [String]
        let doubleLength: Bool
    }

    func testCaptureAppStoreScreenshots() throws {
        let env = ProcessInfo.processInfo.environment
        let outRoot = env["SCREENSHOT_OUT_DIR"]

        let batches: [Batch]
        if let rawBatches = env["DEMO_BATCHES"], !rawBatches.isEmpty {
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
                    doubleLength: cols[5].uppercased() == "YES"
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
                    doubleLength: env["DEMO_DOUBLE_LENGTH"] == "YES"
                )
            ]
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

        for batch in batches {
            let targetDir: URL? = outRoot.flatMap { root in
                guard !root.isEmpty else { return nil }
                let base = URL(fileURLWithPath: root, isDirectory: true)
                return batch.subdir.isEmpty ? base : base.appendingPathComponent(batch.subdir, isDirectory: true)
            }
            if let targetDir {
                try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            }

            for (index, screen) in batch.screens.enumerated() {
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
                app.launchArguments = args
                app.launch()

                let waitSeconds: TimeInterval = (screen == "globe" || screen == "progress" || screen == "resistance") ? 2.6 : 1.8
                Thread.sleep(forTimeInterval: waitSeconds)

                let fileBase = nameMap[screen] ?? String(format: "%02d-%@", index + 1, screen)
                let shot = XCUIScreen.main.screenshot()

                let attachName = batch.subdir.isEmpty ? fileBase : "\(batch.subdir.replacingOccurrences(of: "/", with: "__"))__\(fileBase)"
                let attachment = XCTAttachment(screenshot: shot)
                attachment.name = attachName
                attachment.lifetime = .keepAlways
                add(attachment)

                if let targetDir {
                    let dst = targetDir.appendingPathComponent("\(fileBase).png")
                    try? shot.pngRepresentation.write(to: dst, options: .atomic)
                }

                app.terminate()
            }
        }
    }
}
