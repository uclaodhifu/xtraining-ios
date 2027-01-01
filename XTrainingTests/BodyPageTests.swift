import XCTest
@testable import XTraining

// 2027-01-01 身体页：卡片单独排列和隐藏、饮食提到最上面、状态弧线的依据、二级页面的结论
@MainActor
final class BodyPageTests: XCTestCase {

    // MARK: 卡片顺序

    func testInheritsOldModuleSettings() {
        // 没自己排过：旧的「身体数据」关掉，那一块里的卡片都跟着不显示
        let old = BodyLayout.hidden(from: BodyLayout.inherit, oldHiddenRaw: "body,week")
        XCTAssertEqual(old, [.diet, .water, .supp, .sleep, .weight, .steps, .lab, .more])
        XCTAssertEqual(BodyLayout.hidden(from: BodyLayout.inherit, oldHiddenRaw: ""), [])
        // 旧顺序里习惯在前面，新顺序也在前面
        let order = BodyLayout.order(from: BodyLayout.inherit, oldOrderRaw: "habits,todo,body")
        XCTAssertEqual(order.first, .habits)
        XCTAssertEqual(order.count, BodyCard.allCases.count)
    }

    func testSavedOrderKeepsNewCardsAndDropsJunk() {
        let order = BodyLayout.order(from: "sleep,diet,sleep,nope")
        XCTAssertEqual(Array(order.prefix(2)), [.sleep, .diet])
        XCTAssertEqual(Set(order), Set(BodyCard.allCases))
        XCTAssertEqual(order.count, BodyCard.allCases.count)
        // 存了空的隐藏列表就是都显示，不再看旧设置
        XCTAssertEqual(BodyLayout.hidden(from: "", oldHiddenRaw: "body"), [])
    }

    func testDietLiftDoesNotChangeSavedOrder() {
        let order = BodyLayout.order(from: "todo,water,diet")
        let up = BodyLayout.visible(order: order, hidden: [.water], lifted: true)
        XCTAssertEqual(up.first, FeatureFlags.diet ? .diet : .todo)
        XCTAssertFalse(up.contains(.water))
        XCTAssertNotEqual(BodyLayout.visible(order: order, hidden: [], lifted: false).first, .diet)
        // 饮食藏起来时不会被提出来
        XCTAssertFalse(BodyLayout.visible(order: order, hidden: [.diet], lifted: true).contains(.diet))
    }

    func testMoveCard() {
        let order: [BodyCard] = [.todo, .diet, .water, .supp, .sleep]
        XCTAssertEqual(BodyLayout.move(.todo, onto: .water, in: order, lifted: false), [.diet, .water, .todo, .supp, .sleep])
        XCTAssertEqual(BodyLayout.move(.sleep, onto: .water, in: order, lifted: false), [.todo, .diet, .sleep, .water, .supp])
        // 饮食钉在最上面时，拖到它那里就是排到最前
        XCTAssertEqual(BodyLayout.move(.sleep, onto: .diet, in: order, lifted: true), [.sleep, .todo, .diet, .water, .supp])
        XCTAssertEqual(BodyLayout.move(.sleep, onto: .sleep, in: order, lifted: false), order)
    }

    func testRowsFillHoles() {
        // 整行、半、整行、半、半：第二张半宽补到第一张旁边，不留空
        XCTAssertEqual(BodyLayout.rows(half: [false, true, false, true, true]), [[0], [1, 3], [2], [4]])
        XCTAssertEqual(BodyLayout.rows(half: []), [])
    }

    // MARK: 弧线

    func testArcZoneContainsScore() {
        // 圆头多出来的部分：半个线宽换算成弧长比例
        let cap = Double(BodyArcShape.lineWidth / 2 / BodyArcShape.radius) * 180 / .pi / BodyArcShape.sweep
        for score in 0...100 {
            let z = BodyArcShape.zone(score: score)
            let f = Double(score) / 100
            XCTAssertGreaterThanOrEqual(f, z.lowerBound - cap, "\(score)")
            XCTAssertLessThanOrEqual(f, z.upperBound + cap, "\(score)")
        }
    }

    func testReadinessFactors() {
        let good = ReadinessFactor.list(sleepMin: 444, sleepGoalMin: 480, restingHR: 58, baselineHR: 59, trainedDays: [2], isChinese: true)
        XCTAssertEqual(good.map(\.text), ["7小时24分", "58", "休息够了"])
        XCTAssertTrue(good.allSatisfy(\.ok))
        let tired = ReadinessFactor.list(sleepMin: 300, sleepGoalMin: 480, restingHR: 66, baselineHR: 59, trainedDays: [1, 2, 3], isChinese: true)
        XCTAssertEqual(tired.last?.text, "连练 3 天")
        XCTAssertTrue(tired.allSatisfy { !$0.ok })
        XCTAssertTrue(ReadinessFactor.list(sleepMin: nil, sleepGoalMin: 480, restingHR: nil, baselineHR: nil, trainedDays: [1], isChinese: true).isEmpty)
    }

    // MARK: 饮食卡

    func testDietMealsNewestFirstAndMerged() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func e(_ meal: DietMeal, _ name: String, _ kcal: Double, _ at: TimeInterval, unit: String? = nil) -> MealEntry {
            MealEntry(day: "2027-01-01", meal: meal, name: name, grams: 100, total: Nutrition(kcal: kcal, protein: 0, fat: 0, carb: 0), source: "t", createdAt: t.addingTimeInterval(at), unitLabel: unit)
        }
        let meals = BodyDietMeal.group([
            e(.breakfast, "鸡蛋", 72, 0), e(.breakfast, "牛奶", 190, 1), e(.breakfast, "鸡蛋", 144, 2, unit: "2 个"), e(.lunch, "米饭", 230, 100),
        ]) { $0 }
        XCTAssertEqual(meals.map(\.meal), [.lunch, .breakfast])
        XCTAssertEqual(meals[1].foods.map(\.label), ["鸡蛋 ×3", "牛奶"])
        XCTAssertEqual(meals[1].kcal, 406)
    }

    // MARK: 二级页面的结论

    func testHeroCopy() {
        XCTAssertEqual(HeroCopy.steps(today: 2645, goal: 8000, isChinese: true), .init(title: "再走 5,355 步达标", detail: "大约走 54 分钟。"))
        XCTAssertEqual(HeroCopy.steps(today: 9000, goal: 8000, isChinese: true).title, "今天走够了")
        XCTAssertEqual(HeroCopy.sleep(lastMin: 444, previousMin: 492, goalMin: 480, isChinese: true), .init(title: "比前一晚少睡 48分", detail: "离 8小时 的目标还差 36分。"))
        XCTAssertEqual(HeroCopy.sleep(lastMin: nil, previousMin: 400, goalMin: 480, isChinese: true).title, "昨晚没有睡眠数据")
        let w = HeroCopy.weight(last: 98, base: 103, days: 30, isChinese: true)
        XCTAssertEqual(w.title, "30 天轻了 5 kg")
        XCTAssertTrue(w.detail?.contains("有点快") == true)
        XCTAssertEqual(HeroCopy.supplements(taken: 4, total: 6, left: [("午饭后", "肌酸"), ("睡前", "镁")], isChinese: true), .init(title: "还差 2 样", detail: "午饭后吃肌酸，睡前吃镁。"))
        XCTAssertEqual(HeroCopy.supplements(taken: 6, total: 6, left: [], isChinese: true).title, "今天都吃完了")
        XCTAssertEqual(HeroCopy.supplements(taken: 5, total: 6, left: [], isChinese: true).detail, "跳过了 1 样。")
        XCTAssertEqual(WeightView.deltaText(98, previous: 98.3), "−0.3")
        XCTAssertNil(WeightView.deltaText(98, previous: nil))
    }
}
