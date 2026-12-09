import XCTest
import UIKit
@testable import XTraining

final class FoodDatabaseTests: XCTestCase {

    // 1. 老版本 FoodItem JSON（没有新字段）能解码，新字段为 nil
    func testLegacyFoodItemDecoding() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "鸡胸肉",
          "per": { "kcal": 165, "protein": 31.0, "fat": 3.6, "carb": 0.0 },
          "unitName": "块",
          "unitGrams": 150,
          "source": "手动",
          "edited": []
        }
        """
        let item = try JSONDecoder().decode(FoodItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.name, "鸡胸肉")
        XCTAssertEqual(item.per.kcal, 165, accuracy: 0.01)
        XCTAssertEqual(item.per.protein, 31.0, accuracy: 0.01)
        XCTAssertEqual(item.unitName, "块")
        XCTAssertEqual(item.unitGrams, 150)
        XCTAssertNil(item.photoFile)
        XCTAssertNil(item.barcode)
        XCTAssertNil(item.builtinId)
        XCTAssertNil(item.remoteImageURL)
    }

    // 2. BuiltinFood 解码 + toFoodItem() 营养数值不变
    func testBuiltinFoodDecodeAndConvert() throws {
        let json = """
        {
          "id": "cn-0001",
          "name": "米饭（蒸）",
          "alias": ["白米饭", "大米饭", "rice"],
          "en": "Rice, cooked",
          "kcal": 116,
          "protein": 2.6,
          "fat": 0.3,
          "carb": 25.9,
          "sodium": 2.5,
          "unit": "碗",
          "unitGrams": 150,
          "src": "cn"
        }
        """
        let bf = try JSONDecoder().decode(BuiltinFood.self, from: Data(json.utf8))
        let item = bf.toFoodItem()
        XCTAssertEqual(item.builtinId, "cn-0001")
        XCTAssertEqual(item.per.kcal, 116, accuracy: 0.01)
        XCTAssertEqual(item.per.protein, 2.6, accuracy: 0.01)
        XCTAssertEqual(item.per.fat, 0.3, accuracy: 0.01)
        XCTAssertEqual(item.per.carb, 25.9, accuracy: 0.01)
        XCTAssertEqual(item.per.sodiumMg ?? -1, 2.5, accuracy: 0.01)
        XCTAssertEqual(item.unitName, "碗")
        XCTAssertEqual(item.unitGrams, 150)
    }

    // 3. 搜索排序：搜「鸡」时「鸡蛋」「鸡胸肉」排在「宫保鸡丁」前；搜别名「白米饭」出「米饭（蒸）」；英文 "rice" 能出
    func testSearchRankingAndAliases() {
        let sample: [BuiltinFood] = [
            BuiltinFood(id: "1", name: "宫保鸡丁", alias: ["kung pao"], en: "Kung Pao chicken", kcal: 172, protein: 14.5, fat: 9.2, carb: 8.2),
            BuiltinFood(id: "2", name: "鸡胸肉", alias: ["鸡脯肉"], en: "Chicken breast", kcal: 165, protein: 31.0, fat: 3.6, carb: 0),
            BuiltinFood(id: "3", name: "鸡蛋", alias: ["水煮蛋"], en: "Boiled egg", kcal: 143, protein: 12.8, fat: 9.5, carb: 1.1),
            BuiltinFood(id: "4", name: "米饭（蒸）", alias: ["白米饭", "大米饭", "rice"], en: "Rice, cooked", kcal: 116, protein: 2.6, fat: 0.3, carb: 25.9),
        ]

        let chickenHits = FoodDatabase.search("鸡", in: sample)
        XCTAssertEqual(chickenHits.map(\.name), ["鸡蛋", "鸡胸肉", "宫保鸡丁"])

        let aliasHits = FoodDatabase.search("白米饭", in: sample)
        XCTAssertEqual(aliasHits.first?.name, "米饭（蒸）")

        let enHits = FoodDatabase.search("rice", in: sample)
        XCTAssertEqual(enHits.first?.name, "米饭（蒸）")
    }

    // 4. OFF 解析：有 kcal 样例、只有 kJ 样例（÷4.184 取整）、status: 0 返回 nil、sodium g→mg
    func testOpenFoodFactsParsing() {
        // 4a. 有 kcal + sodium_100g (g -> mg)
        let withKcal = """
        {
          "code": "6920123456789",
          "status": 1,
          "product": {
            "code": "6920123456789",
            "product_name": "Chocolate Protein Bar",
            "product_name_zh": "巧克力味蛋白棒",
            "brands": "MyProtein",
            "serving_size": "1 bar (60 g)",
            "serving_quantity": 60,
            "image_front_url": "https://example.com/bar.jpg",
            "nutriments": {
              "energy-kcal_100g": 363.2,
              "proteins_100g": 34.0,
              "fat_100g": 11.0,
              "carbohydrates_100g": 35.0,
              "sodium_100g": 0.26
            }
          }
        }
        """
        let parsed1 = OpenFoodFacts.parse(data: Data(withKcal.utf8))
        XCTAssertNotNil(parsed1)
        XCTAssertEqual(parsed1?.per.kcal ?? 0, 363, accuracy: 0.01)
        XCTAssertEqual(parsed1?.per.protein ?? 0, 34.0, accuracy: 0.01)
        XCTAssertEqual(parsed1?.per.fat ?? 0, 11.0, accuracy: 0.01)
        XCTAssertEqual(parsed1?.per.carb ?? 0, 35.0, accuracy: 0.01)
        XCTAssertEqual(parsed1?.per.sodiumMg ?? 0, 260, accuracy: 0.5)
        XCTAssertEqual(parsed1?.unitGrams ?? 0, 60, accuracy: 0.01)
        XCTAssertEqual(parsed1?.brand, "MyProtein")

        // 4b. 只有 kJ（1680 kJ ÷ 4.184 = 401.53 -> 402）
        let onlyKJ = """
        {
          "code": "3017620422003",
          "status": 1,
          "product": {
            "product_name": "Oat Milk",
            "nutriments": {
              "energy_100g": 1680,
              "proteins_100g": 8.0,
              "fat_100g": 12.0,
              "carbohydrates_100g": 60.0
            }
          }
        }
        """
        let parsed2 = OpenFoodFacts.parse(data: Data(onlyKJ.utf8))
        XCTAssertNotNil(parsed2)
        XCTAssertEqual(parsed2?.per.kcal ?? 0, 402, accuracy: 0.01)

        // 4c. status: 0 返回 nil
        let notFound = """
        { "code": "0000000000000", "status": 0, "status_verbose": "product not found" }
        """
        XCTAssertNil(OpenFoodFacts.parse(data: Data(notFound.utf8)))
    }

    // 5. 版本判断：缓存 version 3、远端 3 不下载；远端 4 下载
    func testVersionComparison() {
        XCTAssertFalse(FoodDatabase.shouldDownload(cachedVersion: 3, remoteVersion: 3))
        XCTAssertFalse(FoodDatabase.shouldDownload(cachedVersion: 3, remoteVersion: 2))
        XCTAssertTrue(FoodDatabase.shouldDownload(cachedVersion: 3, remoteVersion: 4))
        XCTAssertTrue(FoodDatabase.shouldDownload(cachedVersion: nil, remoteVersion: 1))
    }

    // 6. 改名：updateFood 按 id 改名后 foods 数量不变、名字已更新；改成已存在名字返回失败；旧 MealEntry 名字不变
    @MainActor
    func testRenameFoodByIdAndDuplicateGuard() {
        let store = Store()
        let savedFoods = store.foods
        let savedLog = store.mealLog
        defer {
            store.foods = savedFoods
            store.mealLog = savedLog
        }

        let f1 = FoodItem(name: "香煎鸡胸", per: Nutrition(kcal: 165, protein: 31, fat: 3.6, carb: 0), source: "手动")
        let f2 = FoodItem(name: "全麦吐司", per: Nutrition(kcal: 246, protein: 9.6, fat: 3.4, carb: 44.2), source: "手动")
        store.foods = [f1, f2]

        let oldEntry = MealEntry(
            day: "2026-12-09",
            meal: .lunch,
            name: f1.name,
            grams: 150,
            total: f1.per.scaled(grams: 150),
            foodId: f1.id,
            source: f1.source
        )
        store.mealLog = [oldEntry]

        // 6a. 正常改名
        var renamed = f1
        renamed.name = "黑椒煎鸡胸"
        let ok = store.updateFood(renamed)
        XCTAssertTrue(ok)
        XCTAssertEqual(store.foods.count, 2)
        let stored = store.foods.first(where: { $0.id == f1.id })
        XCTAssertEqual(stored?.name, "黑椒煎鸡胸")
        XCTAssertTrue(stored?.edited.contains("name") == true)
        // 旧饮食记录保持原名不动
        XCTAssertEqual(store.mealLog.first?.name, "香煎鸡胸")

        // 6b. 改成和另一条已有食物重名 → 返回 false，不允许保存
        var dup = renamed
        dup.name = "全麦吐司"
        let dupOk = store.updateFood(dup)
        XCTAssertFalse(dupOk)
        XCTAssertEqual(store.foods.first(where: { $0.id == f1.id })?.name, "黑椒煎鸡胸")
    }

    // 7. FoodPhotoStore：存图后长边 ≤ 800；删除食物后文件消失；文件丢失时 load 返回 nil 不崩
    @MainActor
    func testFoodPhotoStoreResizeDeleteAndMissingSafe() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodPhotoStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let photoStore = FoodPhotoStore(directory: tmpDir)

        // 生成一张 1600×1200 的大图
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let bigImg = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1200), format: fmt).image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
        }

        let foodId = UUID()
        let savedFile = try XCTUnwrap(photoStore.save(bigImg, for: foodId))
        let fileURL = photoStore.fileURL(for: savedFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        let loaded = try XCTUnwrap(photoStore.load(savedFile))
        let longEdge = max(loaded.size.width * loaded.scale, loaded.size.height * loaded.scale)
        XCTAssertLessThanOrEqual(longEdge, 800.1)

        // 绑定到 Store 后删除食物，确认磁盘照片文件同步被删
        let store = Store()
        let prevFoods = store.foods
        defer { store.foods = prevFoods }

        let item = FoodItem(
            id: foodId,
            name: "测试带图食物",
            per: Nutrition(kcal: 180, protein: 20, fat: 5, carb: 10),
            source: "拍照",
            photoFile: savedFile
        )
        store.foods = [item]
        store.deleteFood(id: foodId, photoStore: photoStore)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // 文件丢失时 load 返回 nil 不崩
        XCTAssertNil(photoStore.load(savedFile))
        XCTAssertNil(photoStore.load("non-existent-file.jpg"))
    }
}
