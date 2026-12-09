import XCTest
@testable import XTraining

@MainActor
final class DietTests: XCTestCase {
    private let ud = UserDefaults.standard

    override func setUp() {
        super.setUp()
        for k in ["xt.foods", "xt.mealLog", "xt.dietGoal", "xt.homeTiles", "xt.homeTilesAutoDietDone", "xt.weights", WU.key] {
            ud.removeObject(forKey: k)
        }
    }

    override func tearDown() {
        for k in ["xt.foods", "xt.mealLog", "xt.dietGoal", "xt.homeTiles", "xt.homeTilesAutoDietDone", "xt.weights", WU.key] {
            ud.removeObject(forKey: k)
        }
        super.tearDown()
    }

    // MARK: 1. 三段典型 OCR 营养成分表解析（每100克千焦、每份30克千焦、直接千卡）

    func testParseLabelPer100gKJ() {
        let ocr = """
        全麦苏打饼干
        营养成分表
        项目 每100克 NRV%
        能量 1680千焦 20%
        蛋白质 8.0克 13%
        脂肪 18.0克 30%
        碳水化合物 52.0克 17%
        钠 540毫克 27%
        """
        let res = DietScan.parseLabel(ocrText: ocr)
        XCTAssertFalse(res.needsAI)
        XCTAssertFalse(res.estimated)
        XCTAssertEqual(res.item.name, "全麦苏打饼干")
        XCTAssertEqual(res.rawEnergyKJ, 1680)
        XCTAssertEqual(res.item.per.kcal, 402, "1680 kJ ÷ 4.184 应四舍五入为 402 kcal")
        XCTAssertEqual(res.item.per.protein, 8.0, accuracy: 0.05)
        XCTAssertEqual(res.item.per.fat, 18.0, accuracy: 0.05)
        XCTAssertEqual(res.item.per.carb, 52.0, accuracy: 0.05)
        XCTAssertEqual(res.item.per.sodiumMg, 540)
        XCTAssertFalse(res.hasMacroMismatch)
    }

    func testParseLabelPerServing30gNormalizesToPer100g() {
        let ocr = """
        坚果能量棒
        营养成分表
        项目 每份(30克) NRV%
        能量 504 kJ 6%
        蛋白质 2.4 g 4%
        脂肪 5.4 g 9%
        碳水化合物 15.6 g 5%
        """
        let res = DietScan.parseLabel(ocrText: ocr)
        XCTAssertFalse(res.needsAI)
        XCTAssertEqual(res.item.unitName, "份")
        XCTAssertEqual(res.item.unitGrams, 30)
        // 504 kJ / 4.184 = 120.46 -> 120 kcal per 30g -> * 100/30 = 400 kcal per 100g
        XCTAssertEqual(res.item.per.kcal, 400, accuracy: 3)
        XCTAssertEqual(res.item.per.protein, 8.0, accuracy: 0.1)
        XCTAssertEqual(res.item.per.fat, 18.0, accuracy: 0.1)
        XCTAssertEqual(res.item.per.carb, 52.0, accuracy: 0.1)
    }

    func testParseLabelDirectKcal() {
        let ocr = """
        无糖酸奶
        每100克
        能量 250千卡
        蛋白质 20.0g
        脂肪 5.0g
        碳水化合物 30.0g
        """
        let res = DietScan.parseLabel(ocrText: ocr)
        XCTAssertFalse(res.needsAI)
        XCTAssertNil(res.rawEnergyKJ)
        XCTAssertEqual(res.item.per.kcal, 250)
        XCTAssertEqual(res.item.per.protein, 20.0, accuracy: 0.05)
        XCTAssertEqual(res.item.per.fat, 5.0, accuracy: 0.05)
        XCTAssertEqual(res.item.per.carb, 30.0, accuracy: 0.05)
    }

    func testParseIngredientsOnlyTriggersAI() {
        let ocr = """
        全麦吐司
        配料：全麦粉、水、酵母、食用盐
        """
        let res = DietScan.parseLabel(ocrText: ocr)
        XCTAssertTrue(res.needsAI)
        XCTAssertTrue(res.hasIngredientsOnly)
    }

    // MARK: 2. 克数换算、每份换算到每 100g、edited 字段追踪与宏量校验

    func testScalingAndNormalizationAndEditedTracking() {
        let per100 = Nutrition(kcal: 402, protein: 8.0, fat: 16.5, carb: 52.0)
        let scaled45 = per100.scaled(grams: 45)
        XCTAssertEqual(scaled45.kcal, 181, "402 × 45 / 100 = 180.9 应四舍五入为 181 kcal")
        XCTAssertEqual(scaled45.protein, 3.6, accuracy: 0.05)
        XCTAssertEqual(scaled45.fat, 7.4, accuracy: 0.05)
        XCTAssertEqual(scaled45.carb, 23.4, accuracy: 0.05)

        let serving25 = Nutrition(kcal: 100, protein: 5.0, fat: 2.5, carb: 15.0)
        let norm = serving25.normalizedPer100(fromGrams: 25)
        XCTAssertEqual(norm.kcal, 400)
        XCTAssertEqual(norm.protein, 20.0, accuracy: 0.05)
        XCTAssertEqual(norm.fat, 10.0, accuracy: 0.05)
        XCTAssertEqual(norm.carb, 60.0, accuracy: 0.05)

        var food = FoodItem(name: "全麦苏打饼干", per: per100, source: "拍照")
        food.edited.insert("fat")
        food.edited.insert("name")
        XCTAssertTrue(food.edited.contains("fat"))
        XCTAssertTrue(food.edited.contains("name"))
        XCTAssertFalse(food.edited.contains("protein"))

        // 宏量校验：蛋白 10×4 + 碳水 10×4 + 脂肪 2×9 = 98 kcal，但标称 300 kcal → 差超过 25%
        let mismatch = Nutrition(kcal: 300, protein: 10, fat: 2, carb: 10)
        XCTAssertTrue(mismatch.hasMacroMismatch)
        XCTAssertFalse(per100.hasMacroMismatch)
    }

    // MARK: 3. AI JSON 解析（多条、缺字段、markdown ```json 代码块）

    func testParseAIJSONMultiItemMissingFieldsAndCodeFence() throws {
        let raw = """
        好的，识别结果如下：
        ```json
        {
          "title": "食堂热量表",
          "items": [
            {
              "name": "鸡胸肉饭",
              "per100": { "kcal": 205, "protein": 14.7, "fat": 3.3, "carb": 25.8 },
              "unitName": "份",
              "unitGrams": 380,
              "estimated": false
            },
            {
              "name": "番茄炒蛋",
              "per100": { "kcal": 93 },
              "unitName": "份",
              "unitGrams": 200,
              "estimated": true
            }
          ]
        }
        ```
        """
        let parsed = try DietScan.parseAIJSON(raw, defaultSource: "热量表")
        XCTAssertEqual(parsed.title, "食堂热量表")
        XCTAssertTrue(parsed.estimated)
        XCTAssertEqual(parsed.items.count, 2)

        XCTAssertEqual(parsed.items[0].name, "鸡胸肉饭")
        XCTAssertEqual(parsed.items[0].source, "热量表·食堂热量表")
        XCTAssertEqual(parsed.items[0].unitGrams, 380)
        XCTAssertEqual(parsed.items[0].displayRefKcal, 779)

        // 缺失的 protein/fat/carb 应安全默认 0，不崩溃
        XCTAssertEqual(parsed.items[1].name, "番茄炒蛋")
        XCTAssertEqual(parsed.items[1].per.kcal, 93)
        XCTAssertEqual(parsed.items[1].per.protein, 0)
        XCTAssertEqual(parsed.items[1].per.fat, 0)
        XCTAssertEqual(parsed.items[1].per.carb, 0)
        XCTAssertEqual(parsed.items[1].displayRefKcal, 186)
    }

    // MARK: 4. 今日汇总只算今天 & 蛋白质目标 = 体重(kg) × 1.6（不受 lb 影响）

    func testTodayAggregationOnlyCountsToday() {
        let store = Store()
        let today = Day.today
        let yesterday = Day.add(today, -1)

        store.addMealEntry(MealEntry(
            day: today, meal: .breakfast, name: "燕麦牛奶", grams: 250,
            total: Nutrition(kcal: 280, protein: 11, fat: 9.5, carb: 37), source: "拍照"
        ))
        store.addMealEntry(MealEntry(
            day: today, meal: .lunch, name: "全麦苏打饼干", grams: 45,
            total: Nutrition(kcal: 181, protein: 3.6, fat: 7.4, carb: 23.4), source: "拍照"
        ))
        store.addMealEntry(MealEntry(
            day: yesterday, meal: .dinner, name: "昨日牛肉面", grams: 400,
            total: Nutrition(kcal: 650, protein: 35, fat: 18, carb: 82), source: "手动"
        ))

        let tot = store.dietToday
        XCTAssertEqual(tot.kcal, 461, accuracy: 0.1)
        XCTAssertEqual(tot.protein, 14.6, accuracy: 0.1)
        XCTAssertEqual(store.dietTotal(on: yesterday).kcal, 650, accuracy: 0.1)
    }

    func testEffectiveProteinGoalUsesWeightKgTimes1Point6() {
        let store = Store()
        store.dietGoal = DietGoal(kcal: 2200, protein: nil, carb: 250, fat: 70)

        // 没体重默认 120g
        store.weights = []
        XCTAssertEqual(store.effectiveProteinGoal, 120)

        // 有体重 75 kg -> 75 × 1.6 = 120; 80 kg -> 80 × 1.6 = 128
        store.logWeight(80.0, on: Day.today)
        XCTAssertEqual(store.effectiveProteinGoal, 128)

        // 切换全局训练单位到 lb 时，蛋白质目标仍按体重 kg 计算
        store.setUnit(toLb: true)
        XCTAssertEqual(store.effectiveProteinGoal, 128)

        // 手动设置蛋白质目标时优先用手动值
        store.dietGoal.protein = 150
        XCTAssertEqual(store.effectiveProteinGoal, 150)
    }

    // MARK: 5. 默认餐次与卡片状态辅助

    func testDefaultMealByHour() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        func dateAt(_ hour: Int) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour, minute: 15))!
        }
        XCTAssertEqual(DietMeal.defaultMeal(for: dateAt(7), calendar: cal), .breakfast)
        XCTAssertEqual(DietMeal.defaultMeal(for: dateAt(12), calendar: cal), .lunch)
        XCTAssertEqual(DietMeal.defaultMeal(for: dateAt(19), calendar: cal), .dinner)
        XCTAssertEqual(DietMeal.defaultMeal(for: dateAt(16), calendar: cal), .snack)
        XCTAssertEqual(DietMeal.defaultMeal(for: dateAt(22), calendar: cal), .snack)
    }

    func testDietHomeTileProgressAndSubtitle() {
        XCTAssertEqual(DietHomeTile.progressSegments(todayKcal: 0, goalKcal: 2200, hasEntries: false), 0)
        XCTAssertEqual(DietHomeTile.progressSegments(todayKcal: 1420, goalKcal: 2200, hasEntries: true), 4)
        XCTAssertEqual(DietHomeTile.progressSegments(todayKcal: 2600, goalKcal: 2200, hasEntries: true), 6)

        XCTAssertEqual(
            DietHomeTile.subtitleText(todayKcal: 0, protein: 0, goalKcal: 2200, hasEntries: false, isChinese: true),
            "拍一下配料表开始记"
        )
        XCTAssertEqual(
            DietHomeTile.subtitleText(todayKcal: 1420, protein: 86, goalKcal: 2200, hasEntries: true, isChinese: true),
            "还能吃 780 · 蛋白 86g"
        )
        XCTAssertEqual(
            DietHomeTile.subtitleText(todayKcal: 2320, protein: 142, goalKcal: 2200, hasEntries: true, isChinese: true),
            "超出 120 · 蛋白 142g"
        )
    }

    // MARK: 手动填写（不拍照也能直接填）

    func testManualEditFillsBlankFoodWithoutScan() {
        var item = FoodItem(name: "未命名食物", per: .zero, source: "手动")
        XCTAssertTrue(item.applyManualEdit(.name, text: "  鸡胸肉 "))
        XCTAssertTrue(item.applyManualEdit(.kcal, text: "133.4"))
        XCTAssertTrue(item.applyManualEdit(.protein, text: "24,56"))
        XCTAssertTrue(item.applyManualEdit(.fat, text: "1.94"))
        XCTAssertFalse(item.applyManualEdit(.carb, text: "0"))  // 本来就是 0，不算改动
        XCTAssertEqual(item.name, "鸡胸肉")
        XCTAssertEqual(item.per.kcal, 133)
        XCTAssertEqual(item.per.protein, 24.6, accuracy: 0.001)
        XCTAssertEqual(item.per.fat, 1.9, accuracy: 0.001)
        XCTAssertEqual(item.per.carb, 0)
        XCTAssertEqual(item.edited, ["name", "kcal", "protein", "fat"])
        XCTAssertEqual(item.per.scaled(grams: 150).kcal, 200)
    }

    func testManualEditIgnoresEmptyNegativeAndInvalid() {
        var item = FoodItem(name: "米饭", per: Nutrition(kcal: 116, protein: 2.6, fat: 0.3, carb: 25.9), source: "手动")
        XCTAssertFalse(item.applyManualEdit(.name, text: "   "))
        XCTAssertFalse(item.applyManualEdit(.kcal, text: ""))
        XCTAssertFalse(item.applyManualEdit(.kcal, text: "-5"))
        XCTAssertFalse(item.applyManualEdit(.protein, text: "abc"))
        XCTAssertFalse(item.applyManualEdit(.fat, text: "0.3"))
        XCTAssertEqual(item.per.kcal, 116)
        XCTAssertTrue(item.edited.isEmpty)
    }

    func testNumberParseAcceptsCommaAndFullWidth() {
        XCTAssertEqual(DietNumberParse.parse("12,5"), 12.5)
        XCTAssertEqual(DietNumberParse.parse("12，5"), 12.5)
        XCTAssertEqual(DietNumberParse.parse(" 8 "), 8)
        XCTAssertNil(DietNumberParse.parse(""))
        XCTAssertNil(DietNumberParse.parse("x"))
    }

    func testManualFoodLibraryFormBuildsItem() {
        let item = FoodItem.manual(
            name: " 燕麦 ", kcal: "389,4", protein: "16.9", fat: "6.9", carb: "66.3",
            unitName: "碗", unitGrams: "40", source: "手动"
        )
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.name, "燕麦")
        XCTAssertEqual(item?.per.kcal, 389)
        XCTAssertEqual(item?.unitName, "碗")
        XCTAssertEqual(item?.unitGrams, 40)
        XCTAssertEqual(item?.displayRefKcal, 156)
        XCTAssertNil(FoodItem.manual(name: "  ", kcal: "100", protein: "", fat: "", carb: "", source: "手动"))
        let noServing = FoodItem.manual(name: "苹果", kcal: "", protein: "", fat: "", carb: "", unitName: " ", unitGrams: "0", source: "手动")
        XCTAssertEqual(noServing?.per, .zero)
        XCTAssertNil(noServing?.unitName)
        XCTAssertNil(noServing?.unitGrams)
    }

    func testManualStoreRoundTrip() {
        let store = Store()
        guard let item = FoodItem.manual(name: "鸡蛋", kcal: "144", protein: "13.3", fat: "8.8", carb: "2.8", unitName: "个", unitGrams: "50", source: "手动") else {
            return XCTFail("manual item should build")
        }
        store.upsertFood(item)
        XCTAssertTrue(store.foods.contains { $0.name == "鸡蛋" && $0.per.kcal == 144 })
    }

    // MARK: 三大营养素目标跟随总热量自动计算

    func testAutoMacrosFollowKcal() {
        var goal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: nil)
        XCTAssertEqual(goal.effectiveProteinGoal(latestWeightKg: 75), 120)
        XCTAssertEqual(goal.effectiveFatGoal(), 61)
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: 75), 293)

        goal.kcal = 1800
        XCTAssertEqual(goal.effectiveProteinGoal(latestWeightKg: 75), 120)
        XCTAssertEqual(goal.effectiveFatGoal(), 50)
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: 75), 218)
    }

    func testAutoMacrosNoWeight() {
        let goal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: nil)
        XCTAssertEqual(goal.effectiveProteinGoal(latestWeightKg: nil), 120)
        XCTAssertEqual(goal.effectiveFatGoal(), 61)
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: nil), 293)
    }

    func testManualMacroKeptWhenKcalChanges() {
        var goal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: 80)
        XCTAssertEqual(goal.effectiveFatGoal(), 80)
        goal.kcal = 2600
        XCTAssertEqual(goal.effectiveFatGoal(), 80)
        // ((2600 - 120*4 - 80*9) / 4).rounded() = (1400 / 4) = 350
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: 75), 350)
    }

    func testManualCarbKept() {
        var goal = DietGoal(kcal: 2200, protein: nil, carb: 200, fat: nil)
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: 75), 200)
        goal.kcal = 2800
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: 75), 200)
    }

    func testCarbNeverNegative() {
        let goal = DietGoal(kcal: 800, protein: 200, carb: nil, fat: nil)
        XCTAssertEqual(goal.effectiveCarbGoal(latestWeightKg: 75), 0)
    }

    func testFatWeightUnitIndependent() {
        let store = Store()
        store.weights = [WeightRow(date: "2026-12-09", kg: 75)]
        store.dietGoal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: nil)

        ud.set("kg", forKey: WU.key)
        let pKg = store.effectiveProteinGoal
        let cKg = store.effectiveCarbGoal
        let fKg = store.effectiveFatGoal

        ud.set("lb", forKey: WU.key)
        XCTAssertEqual(store.effectiveProteinGoal, pKg)
        XCTAssertEqual(store.effectiveCarbGoal, cKg)
        XCTAssertEqual(store.effectiveFatGoal, fKg)
    }

    func testDecodeOldGoalMigratesDefaults() throws {
        // 老默认值 250 / 70 迁移为 nil（自动）
        let oldDefault = try JSONDecoder().decode(
            DietGoal.self,
            from: Data(#"{"kcal":2200,"carb":250,"fat":70}"#.utf8)
        )
        XCTAssertEqual(oldDefault.kcal, 2200)
        XCTAssertNil(oldDefault.protein)
        XCTAssertNil(oldDefault.carb)
        XCTAssertNil(oldDefault.fat)

        // 用户改过的旧值保留为手动值
        let oldCustom = try JSONDecoder().decode(
            DietGoal.self,
            from: Data(#"{"kcal":2000,"carb":180,"fat":60}"#.utf8)
        )
        XCTAssertEqual(oldCustom.kcal, 2000)
        XCTAssertEqual(oldCustom.carb, 180)
        XCTAssertEqual(oldCustom.fat, 60)

        // 空 JSON 解码成默认值
        let empty = try JSONDecoder().decode(DietGoal.self, from: Data("{}".utf8))
        XCTAssertEqual(empty.kcal, 2200)
        XCTAssertNil(empty.protein)
        XCTAssertNil(empty.carb)
        XCTAssertNil(empty.fat)
    }
}
