import XCTest
@testable import XTraining

final class LocalizationAndUnitTests: XCTestCase {

    private func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    func testKgLbRoundTripErrorBelowPointZeroOneKg() {
        // 精确数学往返：kg → lb → kg 与 lb → kg → lb
        for kg in stride(from: 2.5, through: 300.0, by: 2.5) {
            let lb = WU.fromKg(kg, toLb: true)
            let back = WU.toKg(lb, fromLb: true)
            XCTAssertEqual(back, kg, accuracy: 0.0001, "Exact kg↔lb round-trip failed for \(kg)")
        }

        // 存储字符串往返（模拟 lb 模式下输入 0.5 lb 步长并存成 kg 字符串）
        for lb in stride(from: 5.0, through: 500.0, by: 2.5) {
            let input = lb == lb.rounded() ? String(Int(lb)) : String(format: "%.1f", lb)
            let storedKgStr = WU.storedKgString(fromInput: input, fromLb: true)
            let storedKg = Double(storedKgStr) ?? -1
            let expectedKg = lb * WU.kgPerLb
            XCTAssertLessThan(abs(storedKg - expectedKg), 0.01, "Stored kg error >= 0.01 kg for \(lb) lb")

            let shownLb = WU.display(storedKg, inLb: true)
            XCTAssertEqual(shownLb, lb, accuracy: 0.001, "Displayed lb mismatch for \(lb) lb")
        }
    }

    func test135LbStoresAs61Point23KgAndDisplaysConsistently() {
        let stored = WU.storedKgString(fromInput: "135", fromLb: true)
        XCTAssertEqual(stored, "61.23")
        XCTAssertEqual(WU.displayString(fromStoredKg: stored, inLb: true), "135")
        XCTAssertEqual(WU.displayString(fromStoredKg: stored, inLb: false), "61.23")

        // 校验 100 kg 与 60 kg 在 lb 下按 0.5 精度显示
        XCTAssertEqual(WU.display(60, inLb: true), 132.5, accuracy: 0.001)
        XCTAssertEqual(WU.display(100, inLb: true), 220.5, accuracy: 0.001)
    }

    func testDefaultUnitFollowsLanguageAndRegion() {
        // 中文始终默认 kg
        XCTAssertEqual(WU.defaultUnit(isChinese: true, regionCode: "CN"), "kg")
        XCTAssertEqual(WU.defaultUnit(isChinese: true, regionCode: "US"), "kg")
        // 英文且地区为 US / LR / MM 默认 lb
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "US"), "lb")
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "LR"), "lb")
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "MM"), "lb")
        // 其他英文地区默认 kg
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "GB"), "kg")
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "CA"), "kg")
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "AU"), "kg")
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: "DE"), "kg")
        XCTAssertEqual(WU.defaultUnit(isChinese: false, regionCode: nil), "kg")
    }

    func testAllPartsAndExerciseLibHaveNonEmptyEnglishNamesWithoutCJK() {
        for p in Parts.all + ["休息", "休息日"] {
            let en = Parts.englishName(p)
            XCTAssertFalse(en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty English part name for \(p)")
            XCTAssertFalse(containsCJK(en), "Part English name contains CJK: \(p) -> \(en)")
        }

        for (_, list) in Parts.library {
            for exName in list {
                let en = DataVocab.exerciseEnglish(exName)
                XCTAssertFalse(en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty English name for library exercise \(exName)")
                XCTAssertFalse(containsCJK(en), "Library exercise English name contains CJK: \(exName) -> \(en)")
            }
        }

        XCTAssertGreaterThanOrEqual(ExerciseLib.all.count, 35)
        for ex in ExerciseLib.all {
            XCTAssertFalse(ex.enName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty enName for \(ex.name)")
            XCTAssertFalse(containsCJK(ex.enName), "enName contains CJK: \(ex.name) -> \(ex.enName)")
            XCTAssertFalse(ex.enEquip.isEmpty, "Empty enEquip for \(ex.name)")
            XCTAssertFalse(containsCJK(ex.enEquip), "enEquip contains CJK: \(ex.name) -> \(ex.enEquip)")
            XCTAssertFalse(ex.enSteps.isEmpty, "Empty enSteps for \(ex.name)")
            for step in ex.enSteps {
                XCTAssertFalse(containsCJK(step), "enStep contains CJK in \(ex.name): \(step)")
            }
            for tip in ex.enTips {
                XCTAssertFalse(containsCJK(tip), "enTip contains CJK in \(ex.name): \(tip)")
            }
        }
    }

    func testCanonicalExerciseAndPartLookupWorksInBothLanguages() {
        XCTAssertEqual(DataVocab.exerciseEnglish("卧推"), "Bench Press")
        XCTAssertEqual(DataVocab.exerciseEnglish("高位下拉"), "Lat Pulldown")
        XCTAssertEqual(DataVocab.exerciseEnglish("罗马尼亚硬拉"), "Romanian Deadlift")

        XCTAssertEqual(Parts.of("Bench Press"), "胸")
        XCTAssertEqual(Parts.of("Lat Pulldown"), "背")
        XCTAssertEqual(Parts.of("Romanian Deadlift"), "腿")
        XCTAssertEqual(Parts.of("Overhead Press"), "肩")
        XCTAssertEqual(Parts.of("Bicep Curl"), "手臂")

        XCTAssertEqual(ExerciseLib.find("Bench Press")?.name, "卧推")
        XCTAssertEqual(ExerciseLib.find("Romanian Deadlift")?.name, "罗马尼亚硬拉")

        let yt = DataVocab.youtubeSearchURL(for: "卧推")?.absoluteString ?? ""
        XCTAssertTrue(yt.hasPrefix("https://www.youtube.com/results?search_query="))
        XCTAssertTrue(yt.contains("Bench+Press+form"), yt)
    }

    func testNotesParserSupportsEnglishAndChineseToInternalKg() throws {
        let enText = """
        Dec 8 Chest
        Bench 60kg x 8 x 3
        Incline Bench 135lb x 8 x 2
        """
        let enRes = try XCTUnwrap(NotesParser.parse(enText, known: ExerciseLib.all.map(\.name), year: 2026))
        XCTAssertEqual(enRes.workouts.count, 1)
        let w = enRes.workouts[0]
        XCTAssertEqual(w.date, "2026-12-08")
        XCTAssertTrue(w.parts.contains("胸"))
        XCTAssertEqual(w.exercises.count, 2)
        XCTAssertEqual(w.exercises[0].sets.count, 3)
        XCTAssertEqual(w.exercises[0].sets[0].w, "60")
        XCTAssertEqual(w.exercises[0].sets[0].r, "8")
        XCTAssertEqual(w.exercises[1].sets.count, 2)
        XCTAssertEqual(w.exercises[1].sets[0].w, "61.23")
        XCTAssertEqual(w.exercises[1].sets[0].r, "8")

        let zhText = """
        11月20日 胸+肩
        卧推 60kg 8 8 6
        """
        let zhRes = try XCTUnwrap(NotesParser.parse(zhText, known: ExerciseLib.all.map(\.name), year: 2026))
        XCTAssertEqual(zhRes.workouts.count, 1)
        XCTAssertEqual(zhRes.workouts[0].exercises.first?.name, "卧推")
        XCTAssertEqual(zhRes.workouts[0].exercises.first?.sets.count, 3)
    }

    func testCompiledBundleHasBothEnAndZhHansLocalizations() throws {
        let enPath = try XCTUnwrap(Bundle.main.path(forResource: "en", ofType: "lproj"), "Missing compiled en.lproj")
        let zhPath = try XCTUnwrap(Bundle.main.path(forResource: "zh-Hans", ofType: "lproj"), "Missing compiled zh-Hans.lproj")
        let enBundle = try XCTUnwrap(Bundle(path: enPath))
        let zhBundle = try XCTUnwrap(Bundle(path: zhPath))

        let requiredPairs: [(String, String)] = [
            ("Home", "首页"),
            ("Races", "赛事"),
            ("Progress", "进步"),
            ("Me", "我"),
            ("Gym Globe", "打卡地球"),
            ("Progressive Overload", "渐进超负荷"),
            ("Resistance Curve", "深究自身阻力曲线"),
            ("Rest Timer", "组间休息"),
            ("HR Recovery", "心率恢复"),
            ("Log Workout", "记录训练"),
            ("Creators", "健身博主"),
            ("Privacy & Data", "隐私与数据"),
            ("Record a Problem", "开始录制问题"),
            ("Community Guidelines", "社区规则"),
            ("Report", "举报"),
            ("Block User", "屏蔽此用户"),
            ("Delete My Gym Globe Data", "删除我在打卡地球上的数据"),
            ("Erase All Data on This Device", "清空本机所有数据"),
        ]

        for (enKey, zhVal) in requiredPairs {
            XCTAssertEqual(enBundle.localizedString(forKey: enKey, value: nil, table: nil), enKey)
            XCTAssertEqual(zhBundle.localizedString(forKey: enKey, value: nil, table: nil), zhVal)
        }
    }
}
