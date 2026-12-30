import XCTest
@testable import XTraining

@MainActor
final class DietV4Tests: XCTestCase {
    private let ud = UserDefaults.standard
    private let keys = [
        "xt.foods", "xt.mealLog", "xt.dietGoal", "xt.weights",
        "xt.supplements", "xt.intakeLogs", "xt.workouts",
        "xt.homeTiles", "xt.homeTilesAutoDietDone", "xt.homeTilesAutoSuppDone",
    ]

    override func setUp() {
        super.setUp()
        for k in keys { ud.removeObject(forKey: k) }
    }

    override func tearDown() {
        for k in keys { ud.removeObject(forKey: k) }
        super.tearDown()
    }

    // MARK: 1. DietGoal.target(for:) 全分支与旧版 JSON 兼容

    func testDietGoalTargetSplitByTrainingTiersAndPriority() {
        var goal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: nil)
        goal.splitByTraining = true
        goal.populateSplitDefaultsIfNeeded()

        XCTAssertEqual(goal.legBackKcal, 2400)
        XCTAssertEqual(goal.upperKcal, 2250)
        XCTAssertEqual(goal.cardioKcal, 2150)
        XCTAssertEqual(goal.restKcal, 1950)

        // 腿 -> 腿背档
        let leg = goal.target(for: ["腿"], latestWeightKg: 75)
        XCTAssertEqual(leg.tier, .legBack)
        XCTAssertEqual(leg.kcal, 2400)
        XCTAssertEqual(leg.protein, 120)
        XCTAssertEqual(leg.fat, (2400 * 0.25 / 9.0).rounded())
        XCTAssertEqual(leg.deltaFromRest, 450)

        // 背 -> 腿背档
        let back = goal.target(for: ["背"], latestWeightKg: 75)
        XCTAssertEqual(back.tier, .legBack)
        XCTAssertEqual(back.kcal, 2400)

        // 胸 -> 上肢档
        let chest = goal.target(for: ["胸"], latestWeightKg: 75)
        XCTAssertEqual(chest.tier, .upper)
        XCTAssertEqual(chest.kcal, 2250)
        XCTAssertEqual(chest.deltaFromRest, 300)

        // 手臂 -> 上肢档
        let arms = goal.target(for: ["手臂"], latestWeightKg: 75)
        XCTAssertEqual(arms.tier, .upper)
        XCTAssertEqual(arms.kcal, 2250)

        // 只有有氧 -> 有氧档
        let cardio = goal.target(for: ["有氧"], latestWeightKg: 75)
        XCTAssertEqual(cardio.tier, .cardio)
        XCTAssertEqual(cardio.kcal, 2150)
        XCTAssertEqual(cardio.deltaFromRest, 200)

        // 没有训练 -> 休息日档
        let rest = goal.target(for: [], latestWeightKg: 75)
        XCTAssertEqual(rest.tier, .rest)
        XCTAssertEqual(rest.kcal, 1950)
        XCTAssertEqual(rest.deltaFromRest, 0)

        // 一天两次训练：有氧 + 胸 -> 上肢；胸 + 腿 -> 腿背（取最高档）
        let cardioAndChest = goal.target(for: ["有氧", "胸"], latestWeightKg: 75)
        XCTAssertEqual(cardioAndChest.tier, .upper)
        XCTAssertEqual(cardioAndChest.kcal, 2250)

        let chestAndLeg = goal.target(for: ["胸", "腿"], latestWeightKg: 75)
        XCTAssertEqual(chestAndLeg.tier, .legBack)
        XCTAssertEqual(chestAndLeg.kcal, 2400)
    }

    func testDietGoalTargetSplitDisabledAndManualMacrosPreserved() {
        // 关闭分开功能：不管练什么部位都用统一总热量
        let flat = DietGoal(kcal: 2200, protein: 150, carb: nil, fat: 65, splitByTraining: false)
        let legFlat = flat.target(for: ["腿"], latestWeightKg: 75)
        let restFlat = flat.target(for: [], latestWeightKg: 75)
        XCTAssertEqual(legFlat.kcal, 2200)
        XCTAssertEqual(restFlat.kcal, 2200)
        XCTAssertEqual(legFlat.deltaFromRest, 0)
        XCTAssertEqual(legFlat.protein, 150)
        XCTAssertEqual(legFlat.fat, 65)
        let kcalLeftForCarb: Double = 2200.0 - 150.0 * 4.0 - 65.0 * 9.0
        let expectedCarb: Double = (kcalLeftForCarb / 4.0).rounded()
        XCTAssertEqual(legFlat.carb, expectedCarb)

        // 打开分开但手动填了蛋白和脂肪：保留手动值，碳水随当天热量变化
        let splitManual = DietGoal(
            kcal: 2200,
            protein: 160,
            carb: nil,
            fat: 60,
            splitByTraining: true,
            legBackKcal: 2600,
            upperKcal: 2350,
            cardioKcal: 2200,
            restKcal: 2000
        )
        let legM = splitManual.target(for: ["腿"], latestWeightKg: 75)
        let restM = splitManual.target(for: [], latestWeightKg: 75)
        XCTAssertEqual(legM.protein, 160)
        XCTAssertEqual(legM.fat, 60)
        XCTAssertEqual(restM.protein, 160)
        XCTAssertEqual(restM.fat, 60)
        XCTAssertGreaterThan(legM.carb, restM.carb)
    }

    func testLegacyDietGoalJSONDecodesWithSplitDisabled() throws {
        let json = """
        {"kcal": 2350, "protein": 145, "carb": 260, "fat": 72}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(DietGoal.self, from: json)
        XCTAssertEqual(decoded.kcal, 2350)
        XCTAssertEqual(decoded.protein, 145)
        XCTAssertEqual(decoded.carb, 260)
        XCTAssertEqual(decoded.fat, 72)
        XCTAssertFalse(decoded.splitByTraining)
        XCTAssertNil(decoded.legBackKcal)
        XCTAssertNil(decoded.restKcal)
    }

    // MARK: 2. 补剂柜联动饮食全流程

    func testSupplementSyncToDietFullLifecycle() {
        let store = Store()
        let today = "2026-12-12"
        store.todayProvider = { today }

        // 预设关键词识别
        XCTAssertEqual(Supplement.defaultNutritionPreset(for: "乳清蛋白粉")?.protein, 24)
        XCTAssertEqual(Supplement.defaultNutritionPreset(for: "鱼油")?.fat, 2)
        XCTAssertEqual(Supplement.defaultNutritionPreset(for: "增肌粉")?.kcal, 380)
        XCTAssertNil(Supplement.defaultNutritionPreset(for: "维生素 D3"))

        let whey = Supplement(
            name: "乳清蛋白粉",
            nutrients: [],
            perServing: "勺",
            dose: 1,
            slot: .postWorkout,
            doseSource: .custom,
            remaining: 30,
            active: true,
            nutrition: Nutrition(kcal: 120, protein: 24, fat: 1.5, carb: 3)
        )
        store.upsertSupplement(whey)

        // 1. 打勾生成 1 条 MealEntry
        let created = store.setIntake(for: whey.id, status: .taken, on: today)
        XCTAssertNotNil(created)
        XCTAssertEqual(created?.meal, .snack)
        XCTAssertEqual(created?.supplementId, whey.id)
        XCTAssertEqual(created?.source, "supplement")
        XCTAssertEqual(store.mealEntries(on: today).count, 1)
        XCTAssertEqual(store.dietTotal(on: today).kcal, 120)

        // 2. 重复打勾不重复记
        let dup = store.setIntake(for: whey.id, status: .taken, on: today)
        XCTAssertNil(dup)
        XCTAssertEqual(store.mealEntries(on: today).count, 1)

        // 3. 撤销（仅删饮食记录）不动补剂打勾状态
        if let id = created?.id {
            store.deleteMealEntry(id: id)
        }
        XCTAssertEqual(store.mealEntries(on: today).count, 0)
        XCTAssertEqual(store.intakeStatus(for: whey.id, on: today), .taken)

        // 4. 取消打勾后再次打勾可重新生成，再取消打勾则同步删除饮食条目
        store.setIntake(for: whey.id, status: nil, on: today)
        let second = store.setIntake(for: whey.id, status: .taken, on: today)
        XCTAssertNotNil(second)
        XCTAssertEqual(store.mealEntries(on: today).count, 1)

        store.setIntake(for: whey.id, status: nil, on: today)
        XCTAssertEqual(store.mealEntries(on: today).count, 0)
        XCTAssertNil(store.intakeStatus(for: whey.id, on: today))

        // 5. 在饮食里删除条目不影响补剂打勾状态
        let third = store.setIntake(for: whey.id, status: .taken, on: today)
        XCTAssertNotNil(third)
        store.deleteMealEntry(id: third!.id)
        XCTAssertEqual(store.mealEntries(on: today).count, 0)
        XCTAssertEqual(store.intakeStatus(for: whey.id, on: today), .taken)
    }

    // MARK: 3. 常吃排序、上次份量、照昨天记一份与蛋白建议

    func testFrequentSortingLastPortionCopyYesterdayAndProteinSuggestion() {
        let store = Store()
        let today = "2026-12-12"
        let yest = Day.add(today, -1)
        let d2 = Day.add(today, -2)
        let d3 = Day.add(today, -3)
        store.todayProvider = { today }

        store.dietGoal = DietGoal(kcal: 2200, protein: 140, carb: nil, fat: nil)
        let baseTime = Day.date(today)

        // 鸡胸肉在晚餐吃过 3 次，最后一次 150g（每 100kcal 蛋白很高）
        store.addMealEntry(MealEntry(day: d3, meal: .dinner, name: "鸡胸肉", grams: 120, total: Nutrition(kcal: 198, protein: 37.2, fat: 4.3, carb: 0), source: "常见食物", createdAt: baseTime.addingTimeInterval(-259200)))
        store.addMealEntry(MealEntry(day: d2, meal: .dinner, name: "鸡胸肉", grams: 140, total: Nutrition(kcal: 231, protein: 43.4, fat: 5.0, carb: 0), source: "常见食物", createdAt: baseTime.addingTimeInterval(-172800)))
        store.addMealEntry(MealEntry(day: yest, meal: .dinner, name: "鸡胸肉", grams: 150, total: Nutrition(kcal: 248, protein: 46.5, fat: 5.4, carb: 0), source: "常见食物", createdAt: baseTime.addingTimeInterval(-86400), unitLabel: "150 g"))

        // 米饭在晚餐吃过 2 次（昨天 + 前天）
        store.addMealEntry(MealEntry(day: d2, meal: .dinner, name: "米饭", grams: 180, total: Nutrition(kcal: 209, protein: 4.7, fat: 0.5, carb: 46.6), source: "常见食物", createdAt: baseTime.addingTimeInterval(-172000), unitLabel: "1 碗"))
        store.addMealEntry(MealEntry(day: yest, meal: .dinner, name: "米饭", grams: 200, total: Nutrition(kcal: 232, protein: 5.2, fat: 0.6, carb: 51.8), source: "常见食物", createdAt: baseTime.addingTimeInterval(-86000), unitLabel: "1 碗"))

        // 常吃排序：鸡胸肉（3次）在前，米饭（2次）在后
        let dinnerFreq = store.frequentDietFoods(for: .dinner)
        XCTAssertEqual(dinnerFreq.map(\.name), ["鸡胸肉", "米饭"])

        // 上次份量：鸡胸肉 150g、米饭 200g（1 碗）
        XCTAssertEqual(store.lastPortion(foodId: nil, name: "鸡胸肉")?.grams, 150)
        XCTAssertEqual(store.lastPortion(foodId: nil, name: "米饭")?.grams, 200)
        XCTAssertEqual(store.lastPortion(foodId: nil, name: "米饭")?.unitLabel, "1 碗")

        // 蛋白建议卡：今天还差 140g 蛋白、还能吃 2200 kcal -> 推荐每 100kcal 蛋白最高的鸡胸肉
        let suggestion = store.proteinSuggestion(on: today, meal: .dinner)
        XCTAssertEqual(suggestion?.name, "鸡胸肉")
        XCTAssertEqual(suggestion?.grams, 150)

        // 照昨天晚餐记一份：新 id、今天日期、数量和热量一致
        let prevDinner = store.mealEntries(on: yest).filter { $0.meal == .dinner }
        let prevIDs = Set(prevDinner.map(\.id))
        let prevKcal = prevDinner.reduce(0.0) { $0 + $1.total.kcal }

        let copied = store.copyYesterdayMeal(.dinner, to: today)
        XCTAssertEqual(copied.count, prevDinner.count)
        XCTAssertTrue(copied.allSatisfy { $0.day == today && !prevIDs.contains($0.id) })
        let copiedKcal = copied.reduce(0.0) { $0 + $1.total.kcal }
        XCTAssertEqual(copiedKcal, prevKcal, accuracy: 0.01)
    }

    // MARK: 4. Store 按天缓存：增删改与跨天立刻正确

    func testStoreDailyCacheCrudAndDayRollover() {
        let store = Store()
        var currentDay = "2026-12-12"
        store.todayProvider = { currentDay }

        let entry = MealEntry(
            day: currentDay,
            meal: .lunch,
            name: "鸡胸肉",
            grams: 100,
            total: Nutrition(kcal: 165, protein: 31, fat: 3.6, carb: 0),
            source: "常见食物"
        )
        store.addMealEntry(entry)
        XCTAssertEqual(store.dietToday.kcal, 165)

        // 修改克数与餐次
        store.updateMealEntry(id: entry.id, grams: 200, meal: .dinner, createdAt: Date())
        XCTAssertEqual(store.dietToday.kcal, 330)
        XCTAssertEqual(store.mealEntries(on: currentDay).first?.meal, .dinner)

        // 跨天后 dietToday 立即清零，昨天保留
        currentDay = "2026-12-13"
        XCTAssertEqual(store.dietToday.kcal, 0)
        XCTAssertEqual(store.dietTotal(on: "2026-12-12").kcal, 330)

        // 删除后立即归零
        store.deleteMealEntry(id: entry.id)
        XCTAssertEqual(store.dietTotal(on: "2026-12-12").kcal, 0)
    }

    // MARK: 圆环：数字和弧长一致

    func testDietRingNumberMatchesArc() {
        let left = DietRingState.make(eaten: 550, goal: 2200, showsEaten: false)
        XCTAssertEqual(left.number, 1650)
        XCTAssertEqual(left.progress, 0.75, accuracy: 0.001)

        let eaten = DietRingState.make(eaten: 550, goal: 2200, showsEaten: true)
        XCTAssertEqual(eaten.number, 550)
        XCTAssertEqual(eaten.progress, 0.25, accuracy: 0.001)

        // 还没吃：剩余是满圈，已吃是空圈
        XCTAssertEqual(DietRingState.make(eaten: 0, goal: 2200, showsEaten: false).progress, 1)
        XCTAssertEqual(DietRingState.make(eaten: 0, goal: 2200, showsEaten: true).progress, 0)

        // 吃超：两种显示都标红、满圈
        let over = DietRingState.make(eaten: 2500, goal: 2200, showsEaten: false)
        XCTAssertTrue(over.isOver)
        XCTAssertEqual(over.number, 300)
        XCTAssertEqual(over.progress, 1)
        let overEaten = DietRingState.make(eaten: 2500, goal: 2200, showsEaten: true)
        XCTAssertTrue(overEaten.isOver)
        XCTAssertEqual(overEaten.number, 2500)
        XCTAssertEqual(overEaten.progress, 1)
    }

    func testDietMacroRankedByAmount() {
        func entry(_ name: String, protein: Double) -> MealEntry {
            MealEntry(day: "2026-12-12", meal: .lunch, name: name, grams: 100,
                      total: Nutrition(kcal: 100, protein: protein, fat: 0, carb: 0), source: "常见食物")
        }
        let list = [entry("米饭", protein: 4), entry("油", protein: 0), entry("鸡胸肉", protein: 31)]
        XCTAssertEqual(DietMacro.protein.ranked(list).map(\.name), ["鸡胸肉", "米饭"])
    }

    // MARK: 5. FoodArt.category 分类映射

    func testFoodArtCategoryMapping() {
        XCTAssertEqual(FoodArt.category(for: "米饭"), .rice)
        XCTAssertEqual(FoodArt.category(for: "鸡胸肉"), .chicken)
        XCTAssertEqual(FoodArt.category(for: "希腊酸奶"), .dairy)
        XCTAssertEqual(FoodArt.category(for: "西兰花"), .cruciferous)
        XCTAssertEqual(FoodArt.category(for: "乳清蛋白粉"), .protein)
        XCTAssertEqual(FoodArt.category(for: "鱼油"), .capsule)
        XCTAssertEqual(FoodArt.category(for: "水煮鸡蛋"), .egg)
        XCTAssertEqual(FoodArt.category(for: "未知外星食物XYZ"), .plate)
    }
}
