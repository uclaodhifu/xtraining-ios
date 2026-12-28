import XCTest
@testable import XTraining

@MainActor
final class DietPickTests: XCTestCase {
    private let ud = UserDefaults.standard
    private let keys = ["xt.foods", "xt.mealLog", "xt.dietGoal", "xt.weights", "xt.workouts", "xt.homeTiles", "xt.homeTilesAutoDietDone"]
    private let today = "2026-12-28"

    override func setUp() {
        super.setUp()
        for k in keys { ud.removeObject(forKey: k) }
    }

    override func tearDown() {
        for k in keys { ud.removeObject(forKey: k) }
        super.tearDown()
    }

    private func make() -> (store: Store, builder: DietPickBuilder) {
        let store = Store()
        store.todayProvider = { "2026-12-28" }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let db = FoodDatabase(cacheDir: dir)
        db.loadInMemoryForDemo(DietFoodDBDemo.sampleBuiltinFoods())
        return (store, DietPickBuilder(store: store, db: db))
    }

    private func pick(_ id: String, _ builder: DietPickBuilder) throws -> DietPickItem {
        builder.pick(builtin: try XCTUnwrap(builder.db.byId[id]))
    }

    // MARK: 个数

    func testCountSteps() {
        XCTAssertEqual(DietCount.step(unitGrams: 50), 1)
        XCTAssertEqual(DietCount.step(unitGrams: 150), 0.5)
        XCTAssertEqual(DietCount.count(grams: 150, unitGrams: 50), 3)
        XCTAssertEqual(DietCount.count(grams: 225, unitGrams: 150), 1.5)
        XCTAssertNil(DietCount.count(grams: 180, unitGrams: 50))
        XCTAssertNil(DietCount.count(grams: 180, unitGrams: nil))
        XCTAssertEqual(DietCount.next(grams: 50, unitGrams: 50, up: true), 100)
        XCTAssertEqual(DietCount.next(grams: 50, unitGrams: 50, up: false), 0)
        XCTAssertEqual(DietCount.next(grams: 150, unitGrams: 150, up: true), 225)
        XCTAssertEqual(DietCount.next(grams: 180, unitGrams: 50, up: true), 230)
        XCTAssertEqual(DietCount.next(grams: 30, unitGrams: nil, up: false), 0)
        XCTAssertEqual(DietCount.next(grams: 1000, unitGrams: 200, up: true), 1000)
    }

    func testCountLabels() {
        XCTAssertEqual(DietCount.label(3, unit: "个"), "3 \(DietUnit.display("个"))")
        XCTAssertEqual(DietCount.label(1.5, unit: "块"), "1.5 \(DietUnit.display("块"))")
        XCTAssertEqual(DietCount.parse("3 个")?.n, 3)
        XCTAssertEqual(DietCount.parse("1.5 块")?.unit, "块")
        XCTAssertNil(DietCount.parse("150 g"))
        XCTAssertNil(DietCount.parse("1 勺 30 g"))
        XCTAssertNil(DietCount.parse(nil))
        XCTAssertNil(DietCount.resolveUnit(label: nil, grams: 250, unit: "ml", unitGrams: 250).unit)
        XCTAssertEqual(DietUnit.display("个", isChinese: true), "个")
        XCTAssertEqual(DietUnit.display("个", isChinese: false), "pc")
        XCTAssertEqual(DietUnit.display("贯", isChinese: false), "serving")
        XCTAssertEqual(DietUnit.display("bar", isChinese: false), "bar")
    }

    // MARK: 食物图

    func testFoodArtPicksSpecificFood() {
        XCTAssertEqual(FoodArt.assetName(for: "虾仁（煮熟）"), "foodart_shrimp")
        XCTAssertEqual(FoodArt.assetName(for: "牛油果"), "foodart_avocado")
        XCTAssertEqual(FoodArt.assetName(for: "黄瓜", alias: "青瓜 水果黄瓜"), "foodart_cucumber")
        XCTAssertEqual(FoodArt.assetName(for: "馒头"), "foodart_mantou")
        XCTAssertEqual(FoodArt.assetName(for: "希腊酸奶（无糖低脂）"), "foodart_yogurt")
        XCTAssertEqual(FoodArt.assetName(for: "纯牛奶（全脂）"), "foodart_milk")
        XCTAssertEqual(FoodArt.assetName(for: "红薯（蒸/烤）"), "foodart_sweetpotato")
        XCTAssertEqual(FoodArt.assetName(for: "未知外星食物XYZ"), "foodart_plate")
        XCTAssertEqual(FoodArt.category(for: "牛角包（可颂）"), .bread)
        XCTAssertEqual(FoodArt.category(for: "黑椒杏鲍菇"), .veggie)
    }

    func testFoodArtAssetsAreBundled() {
        let names = [
            "almond", "apple", "avocado", "banana", "broccoli", "capsule", "cheese", "chicken", "coffee", "corn",
            "cucumber", "egg", "egg1", "leafy", "mantou", "milk", "noodle", "oats", "plate", "pork", "protein", "rice",
            "salmon", "shrimp", "snack", "steak", "sweetpotato", "toast", "tofu", "tomato", "yogurt",
        ]
        for name in names { XCTAssertNotNil(UIImage(named: "foodart_\(name)"), name) }
    }

    // MARK: 常吃和分类

    func testUsualFallsBackToCommonFoodsAndDedupes() throws {
        let (store, builder) = make()
        let empty = builder.usual(for: .dinner)
        let expected = DietCommonFoods.all.map(\.id).filter { builder.db.byId[$0] != nil }
        XCTAssertEqual(empty.compactMap(\.builtinId), Array(expected.prefix(30)))

        // 记过煎蛋：排第一，鸡蛋不再重复出现
        let fried = try pick("cn-0136", builder)
        store.quickLog(fried, day: today, meal: .dinner)
        let usual = builder.usual(for: .dinner)
        XCTAssertEqual(usual.first?.builtinId, "cn-0136")
        XCTAssertFalse(usual.contains { $0.builtinId == "cn-0135" })
        XCTAssertEqual(Set(usual.map(\.id)).count, usual.count)
    }

    func testGroupsPutCommonFoodsFirst() {
        let groups = DietFoodGroup.build(from: DietFoodDBDemo.sampleBuiltinFoods())
        XCTAssertEqual(groups[.meatEgg]?.first?.id, "cn-0135")
        XCTAssertEqual(groups[.staple]?.first?.id, "cn-0001")
        XCTAssertTrue(groups[.fruit]?.contains { $0.id == "cn-0293" } ?? false)
        // 其他做法收在份量页里，不单独占一格
        XCTAssertFalse(groups[.meatEgg]?.contains { $0.id == "cn-0136" } ?? true)
    }

    // MARK: 点一下就记

    func testQuickLogAddsToSameEntryWithoutDrift() throws {
        let (store, builder) = make()
        store.addMealEntry(MealEntry(day: "2026-12-27", meal: .dinner, name: "x", grams: 100, total: Nutrition(kcal: 100, protein: 1, fat: 1, carb: 1), source: "手动"))
        let egg = try pick("cn-0135", builder)
        store.quickLog(egg, day: today, meal: .dinner)
        store.quickLog(egg, day: today, meal: .dinner)
        let third = store.quickLog(egg, day: today, meal: .dinner)

        var logged = store.mealEntries(on: today)
        XCTAssertEqual(logged.count, 1)
        XCTAssertEqual(logged[0].grams, 150)
        XCTAssertEqual(logged[0].total.kcal, 215)
        XCTAssertEqual(logged[0].unitLabel, DietCount.label(3, unit: "个"))

        store.undoQuickLog(third)
        logged = store.mealEntries(on: today)
        XCTAssertEqual(logged[0].grams, 100)
        XCTAssertEqual(logged[0].unitLabel, DietCount.label(2, unit: "个"))
        XCTAssertEqual(store.mealEntries(on: "2026-12-27").count, 1)

        // 午餐是另一条，撤销新记的会删掉
        let lunch = store.quickLog(egg, day: today, meal: .lunch)
        XCTAssertEqual(store.mealEntries(on: today).count, 2)
        store.undoQuickLog(lunch)
        XCTAssertEqual(store.mealEntries(on: today).count, 1)
    }

    // MARK: 餐盘

    func testTrayStepsVariantsAndCommit() throws {
        let (store, builder) = make()
        let tray = DietTrayModel(meal: .lunch)
        let egg = try pick("cn-0135", builder)
        tray.bump(egg, up: true)
        tray.bump(egg, up: true)
        XCTAssertEqual(tray.items.count, 1)
        XCTAssertEqual(tray.items[0].amountText, "2")
        tray.bump(egg, up: false)
        tray.bump(egg, up: false)
        XCTAssertTrue(tray.items.isEmpty)

        // 餐盘里是煎蛋，鸡蛋那格也算它
        tray.bump(try pick("cn-0136", builder), up: true)
        XCTAssertNotNil(tray.item(for: egg))
        var eggOnly = egg
        eggOnly.exactOnly = true
        XCTAssertNil(tray.item(for: eggOnly))

        XCTAssertEqual(tray.commit(to: store, day: today), .lunch)
        XCTAssertTrue(tray.items.isEmpty)
        XCTAssertEqual(store.mealEntries(on: today).map(\.meal), [.lunch])
    }

    // MARK: 编辑旧记录

    func testEditKeepsCountUnitAndIdentity() throws {
        let (store, builder) = make()
        let egg = try XCTUnwrap(builder.db.byId["cn-0135"])
        let entry = MealEntry(
            day: today, meal: .breakfast, name: egg.displayName, grams: 150,
            total: egg.nutrition.scaled(grams: 150), source: "常见食物", unitLabel: DietCount.label(3, unit: "个")
        )
        store.addMealEntry(entry)

        let subject = builder.subject(entry: entry)
        XCTAssertEqual(subject.unitName, "个")
        XCTAssertEqual(DietCount.count(grams: subject.initialGrams, unitGrams: subject.unitGrams), 3)
        XCTAssertEqual(subject.variants.count, 3)

        // 小号鸡蛋（40 g）记的 3 个，打开仍是 3 个
        var small = entry
        small.grams = 120
        small.total = egg.nutrition.scaled(grams: 120)
        XCTAssertEqual(try XCTUnwrap(builder.subject(entry: small).unitGrams), 40, accuracy: 0.01)

        // 换成煎蛋：名称和营养更新，id 和日期不变
        let fried = try XCTUnwrap(builder.db.byId["cn-0136"])
        let edited = entry.applying(DietTrayItem(
            foodKey: DietFoodKey.make(foodId: nil, name: fried.displayName),
            name: fried.displayName, per100: fried.nutrition, grams: 165,
            unitName: "个", unitGrams: 55, unitLabel: DietCount.label(3, unit: "个"),
            source: "常见食物", meal: .lunch
        ))
        store.replaceMealEntry(edited)
        let saved = try XCTUnwrap(store.mealEntries(on: today).first)
        XCTAssertEqual(saved.id, entry.id)
        XCTAssertEqual(saved.day, today)
        XCTAssertEqual(saved.name, fried.displayName)
        XCTAssertEqual(saved.meal, .lunch)
        XCTAssertEqual(saved.total, fried.nutrition.scaled(grams: 165))
    }

    func testEditWithoutChangesKeepsTotals() {
        let entry = MealEntry(day: today, meal: .snack, name: "乳清蛋白粉", grams: 30, total: Nutrition(kcal: 121, protein: 24, fat: 1.5, carb: 3), source: "supplement", unitLabel: "1 勺 30 g")
        let (_, builder) = make()
        let subject = builder.subject(entry: entry)
        let same = entry.applying(DietTrayItem(
            foodKey: subject.foodKey, name: subject.name, per100: subject.per100, grams: subject.initialGrams,
            source: subject.rawSource, meal: .snack, loggedAt: entry.createdAt
        ))
        XCTAssertEqual(same, entry)
    }
}
