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
            ("Train Anyway", "照常训练"),
            ("Switch between kg and lb for training weights. Body weight always uses kg.", "训练重量在 kg 和 lb 之间切换，体重始终用 kg"),
        ]

        for (enKey, zhVal) in requiredPairs {
            XCTAssertEqual(enBundle.localizedString(forKey: enKey, value: nil, table: nil), enKey)
            XCTAssertEqual(zhBundle.localizedString(forKey: enKey, value: nil, table: nil), zhVal)
        }
    }

    @MainActor
    func testBodyWeightAlwaysUsesKgWhenUnitIsLb() throws {
        let ud = UserDefaults.standard
        let savedUnit = ud.string(forKey: WU.key)
        let store = Store()
        let savedWeights = store.weights
        defer {
            store.weights = savedWeights
            if let savedUnit {
                ud.set(savedUnit, forKey: WU.key)
            } else {
                ud.removeObject(forKey: WU.key)
            }
        }

        // 将「我」页训练重量单位切换为 lb
        store.setUnit(toLb: true)
        XCTAssertTrue(WU.lb)
        XCTAssertEqual(WU.s, "lb")
        // 训练重量照旧按 lb 换算（100 kg -> 220.5 lb）
        XCTAssertEqual(WU.displayText(100), "220.5")

        // 1. 首页「体重」卡片：单位固定 kg，数值与 30 天变化量均不换算为 lb
        XCTAssertEqual(WeightTile.unitText, "kg")
        XCTAssertEqual(WeightTile.formattedKg(75.4), "75.4")
        XCTAssertEqual(WeightTile.deltaLabel(lastKg: 75.4, firstKg: 78.0, isChinese: true), "30 天 −2.6")
        XCTAssertEqual(WeightTile.deltaLabel(lastKg: 75.4, firstKg: 78.0, isChinese: false), "30d −2.6")

        // 2. WeightView 输入解析与记录：在 lb 模式下输入 75.4 仍按 75.4 kg 原值入库
        let parsedKg = try XCTUnwrap(WeightView.parseInputKg("75.4"))
        XCTAssertEqual(parsedKg, 75.4, accuracy: 0.001)
        store.weights = []
        store.logWeight(78.0, on: Day.add(Day.today, -30))
        store.logWeight(parsedKg, on: Day.today)
        XCTAssertEqual(store.weights.last?.kg ?? 0, 75.4, accuracy: 0.001)

        // 3. 教练上下文：训练单位仍为 lb，但体重项固定输出 kg
        let ctx = CoachContext.build(store: store, current: nil)
        let bwKey = String(localized: "Body Weight")
        let bwEntry = try XCTUnwrap(ctx.items.first(where: { $0.0 == bwKey })?.1)
        XCTAssertTrue(bwEntry.contains("75.4kg"), "Expected kg in CoachContext body weight, got: \(bwEntry)")
        XCTAssertTrue(bwEntry.contains("-2.6kg"), "Expected kg delta in CoachContext body weight, got: \(bwEntry)")
        XCTAssertFalse(bwEntry.contains("lb"), "Body weight in CoachContext must not use lb: \(bwEntry)")
        let unitKey = String(localized: "Weight Unit")
        XCTAssertEqual(ctx.items.first(where: { $0.0 == unitKey })?.1, "lb")

        // 4. 导出备份：weights 依然按 kg 原值导出
        let exported = store.exportBackup()
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: exported) as? [String: Any])
        let exportedWeights = try XCTUnwrap(obj["weights"] as? [[String: Any]])
        let lastExportedKg = try XCTUnwrap(exportedWeights.last?["kg"] as? Double)
        XCTAssertEqual(lastExportedKg, 75.4, accuracy: 0.001)
    }
}
