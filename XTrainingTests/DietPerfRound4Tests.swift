import XCTest
import UIKit
@testable import XTraining

// MARK: - PR1 (perf/round4): Store 饮食按天/常吃/最近/上次份量缓存 + 后台 ImageIO 缩略图解码单测

@MainActor
final class DietPerfRound4Tests: XCTestCase {
    private let ud = UserDefaults.standard
    private var savedMealLog: Data?
    private var savedFoods: Data?

    override func setUp() {
        super.setUp()
        savedMealLog = ud.data(forKey: "xt.mealLog")
        savedFoods = ud.data(forKey: "xt.foods")
        ud.removeObject(forKey: "xt.mealLog")
        ud.removeObject(forKey: "xt.foods")
    }

    override func tearDown() {
        if let savedMealLog { ud.set(savedMealLog, forKey: "xt.mealLog") } else { ud.removeObject(forKey: "xt.mealLog") }
        if let savedFoods { ud.set(savedFoods, forKey: "xt.foods") } else { ud.removeObject(forKey: "xt.foods") }
        super.tearDown()
    }

    private func makeEntry(
        day: String,
        meal: DietMeal,
        name: String,
        grams: Double,
        kcal: Double,
        protein: Double,
        foodId: UUID? = nil,
        createdAt: Date
    ) -> MealEntry {
        MealEntry(
            day: day,
            meal: meal,
            name: name,
            grams: grams,
            total: Nutrition(kcal: kcal, protein: protein, fat: 3, carb: 10),
            foodId: foodId,
            source: "常见食物",
            createdAt: createdAt
        )
    }

    func testDietDayCacheUpdatesOnAddUpdateDeleteAndDayRollover() {
        let store = Store()
        var mockToday = "2026-12-12"
        store.todayProvider = { mockToday }

        let t0 = Date(timeIntervalSince1970: 1_765_500_000)
        XCTAssertEqual(store.dietToday, .zero)
        XCTAssertTrue(store.mealEntries(on: mockToday).isEmpty)

        // 1. 新增两条今日记录 + 一条昨日记录
        let e1 = makeEntry(day: "2026-12-12", meal: .breakfast, name: "燕麦", grams: 80, kcal: 300, protein: 10, createdAt: t0)
        let e2 = makeEntry(day: "2026-12-12", meal: .lunch, name: "鸡胸肉", grams: 150, kcal: 248, protein: 46.5, createdAt: t0.addingTimeInterval(3600))
        let ePrev = makeEntry(day: "2026-12-11", meal: .dinner, name: "米饭", grams: 200, kcal: 232, protein: 5.2, createdAt: t0.addingTimeInterval(-3600))
        store.addMealEntry(e1)
        store.addMealEntry(e2)
        store.addMealEntry(ePrev)

        XCTAssertEqual(store.dietToday.kcal, 548, accuracy: 0.1)
        XCTAssertEqual(store.dietToday.protein, 56.5, accuracy: 0.1)
        XCTAssertEqual(store.mealEntries(on: "2026-12-12").map(\.name), ["燕麦", "鸡胸肉"])
        XCTAssertEqual(store.dietTotal(on: "2026-12-11").kcal, 232, accuracy: 0.1)

        // 2. 修改克数 → 缓存立即更新
        store.updateMealEntryGrams(id: e2.id, grams: 200)
        XCTAssertEqual(store.mealEntries(on: "2026-12-12").last?.grams, 200)
        XCTAssertGreaterThan(store.dietToday.kcal, 600)

        // 3. 删除一条 → 缓存立即更新
        store.deleteMealEntry(id: e1.id)
        XCTAssertEqual(store.mealEntries(on: "2026-12-12").map(\.name), ["鸡胸肉"])

        // 4. 跨天：切换 mockToday 到 2026-12-13（未改 mealLog）→ dietToday 立即清零
        mockToday = "2026-12-13"
        XCTAssertEqual(store.dietToday, .zero)
        XCTAssertEqual(store.dietTotal(on: "2026-12-12").protein, 62.0, accuracy: 0.5)

        store.flushSaves()
    }

    func testFrequentByMealSortingAndLastPortionLookup() {
        let store = Store()
        store.todayProvider = { "2026-12-12" }

        let chickenId = UUID()
        let base = Date(timeIntervalSince1970: 1_765_500_000)

        // 晚餐：鸡胸肉 3 次（最新 180g），米饭 2 次（最新 220g），西兰花 2 次（比米饭更晚），超 60 天前的牛排不计入常吃
        store.addMealEntry(makeEntry(day: "2026-12-01", meal: .dinner, name: "鸡胸肉", grams: 120, kcal: 198, protein: 37, foodId: chickenId, createdAt: base))
        store.addMealEntry(makeEntry(day: "2026-12-05", meal: .dinner, name: "鸡胸肉", grams: 150, kcal: 248, protein: 46.5, foodId: chickenId, createdAt: base.addingTimeInterval(100)))
        store.addMealEntry(makeEntry(day: "2026-12-10", meal: .dinner, name: "鸡胸肉", grams: 180, kcal: 297, protein: 55.8, foodId: chickenId, createdAt: base.addingTimeInterval(300)))

        store.addMealEntry(makeEntry(day: "2026-12-02", meal: .dinner, name: "米饭", grams: 200, kcal: 232, protein: 5.2, createdAt: base.addingTimeInterval(50)))
        store.addMealEntry(makeEntry(day: "2026-12-08", meal: .dinner, name: "米饭", grams: 220, kcal: 255, protein: 5.7, createdAt: base.addingTimeInterval(200)))

        store.addMealEntry(makeEntry(day: "2026-12-03", meal: .dinner, name: "西兰花", grams: 100, kcal: 34, protein: 2.8, createdAt: base.addingTimeInterval(60)))
        store.addMealEntry(makeEntry(day: "2026-12-11", meal: .dinner, name: "西兰花", grams: 120, kcal: 41, protein: 3.4, createdAt: base.addingTimeInterval(400)))

        // 超过 60 天前的记录（2026-09-01）
        store.addMealEntry(makeEntry(day: "2026-09-01", meal: .dinner, name: "旧牛排", grams: 200, kcal: 420, protein: 50, createdAt: base.addingTimeInterval(-8_000_000)))

        let dinnerFreq = store.frequentDietFoods(for: .dinner)
        XCTAssertEqual(dinnerFreq.map(\.name), ["鸡胸肉", "西兰花", "米饭"], "次数多的在前；同为 2 次时最近吃过的西兰花排在米饭前面；超 60 天前的旧牛排不入榜")
        XCTAssertEqual(dinnerFreq.first?.count, 3)

        // 上次份量校验（按 foodId 与按名称）
        let lastChicken = store.lastPortion(foodId: chickenId, name: "鸡胸肉")
        XCTAssertEqual(lastChicken?.grams, 180)
        let lastRice = store.lastPortion(foodId: nil, name: "米饭")
        XCTAssertEqual(lastRice?.grams, 220)

        // 最近食物按时间倒序去重
        XCTAssertEqual(store.recentDietFoods.first?.name, "西兰花")
        XCTAssertEqual(store.recentDietFoods.count, 4)

        store.flushSaves()
    }

    func testDietCacheLookupBenchmark() {
        let store = Store()
        store.todayProvider = { "2026-12-12" }
        let base = Date(timeIntervalSince1970: 1_765_500_000)
        var list: [MealEntry] = []
        for i in 0..<300 {
            let day = Day.add("2026-12-12", -(i % 45))
            let meal = DietMeal.allCases[i % 4]
            list.append(makeEntry(day: day, meal: meal, name: "食物\(i % 25)", grams: 150, kcal: 240, protein: 25, createdAt: base.addingTimeInterval(Double(i) * 60)))
        }
        store.mealLog = list

        // 预热后 1000 次查缓存
        _ = store.dietToday
        let t0 = CFAbsoluteTimeGetCurrent()
        var acc = 0.0
        for _ in 0..<1000 {
            acc += store.dietToday.kcal
            acc += Double(store.mealEntries(on: "2026-12-12").count)
            acc += Double(store.frequentDietFoods(for: .dinner).count)
        }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        print(String(format: "[PerfBenchmark] 1000x cached dietToday + mealEntries + frequentDietFoods over 300 logs: %.2f ms (acc=%.0f)", ms, acc))
        XCTAssertGreaterThan(acc, 0)
        XCTAssertLessThan(ms, 100)
        store.flushSaves()
    }

    func testFoodPhotoStoreAsyncImageIOThumbnailDecodesAndCaches() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xt-photo-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let photoStore = FoodPhotoStore(directory: dir)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400))
        let sample = renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        }
        let id = UUID()
        guard let file = photoStore.save(sample, for: id) else {
            XCTFail("Failed to save test food photo")
            return
        }

        // 刚保存时缩略图缓存未预热，cachedThumbnail 应为 nil 且不触盘
        XCTAssertNil(photoStore.cachedThumbnail(file, pixelSize: 132))

        // 异步 ImageIO 解码
        let decoded = await photoStore.thumbnail(file, pixelSize: 132)
        XCTAssertNotNil(decoded)
        if let decoded {
            let maxSide = max(decoded.size.width * decoded.scale, decoded.size.height * decoded.scale)
            XCTAssertLessThanOrEqual(maxSide, 134, "缩略图长边应按 maxPixelSize 降采样")
        }

        // 解码完成后同步缓存立刻命中
        XCTAssertNotNil(photoStore.cachedThumbnail(file, pixelSize: 132))
    }

    func testDietEquatableRowSubviews() {
        let r1 = DietMealEntryRowView(name: "鸡胸肉", subtitle: "150 g · 常见食物", kcalText: "248")
        let r2 = DietMealEntryRowView(name: "鸡胸肉", subtitle: "150 g · 常见食物", kcalText: "248")
        let r3 = DietMealEntryRowView(name: "鸡胸肉", subtitle: "200 g · 常见食物", kcalText: "330")
        XCTAssertEqual(r1, r2)
        XCTAssertNotEqual(r1, r3)

        let f1 = DietFoodListRowContent(name: "米饭", photoFile: nil, subtitle: "每 100g · 常见食物", kcalText: "116")
        let f2 = DietFoodListRowContent(name: "米饭", photoFile: nil, subtitle: "每 100g · 常见食物", kcalText: "116")
        XCTAssertEqual(f1, f2)
    }
}
