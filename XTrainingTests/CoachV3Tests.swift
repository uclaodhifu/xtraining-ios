import XCTest
@testable import XTraining

// 大队长第三版 PR 1（coach-v3-data）离线单元测试：xt-query 协议、本地查询执行、权限开关、多轮查询循环、模板全量进步图
final class CoachV3Tests: XCTestCase {

    // MARK: - 1. CoachQuery.parse：全部类型、坏 JSON、超过 3 个只取前 3 个、与 xt-action 混用、流式半截块不露

    func testQueryParseTypesMalformedCapThreeMixedAndStreaming() {
        let allSix = """
        让我先查一下你的记录：
        ```xt-query
        {"type":"diet_log","from":"2026-12-01","to":"2026-12-07"}
        ```
        ```xt-query
        {"type":"diet_stats","from":"2026-12-01","to":"2026-12-20"}
        ```
        ```xt-query
        {"type":"food_search","q":"牛肉面","limit":10}
        ```
        ```xt-query
        {"type":"food_frequent","days":14}
        ```
        """
        let r1 = CoachAction.parseAll(allSix)
        XCTAssertEqual(r1.clean, "让我先查一下你的记录：")
        XCTAssertEqual(r1.queries.count, 3, "超过 3 个查询时只取前 3 个")
        XCTAssertEqual(r1.queries[0], .dietLog(from: "2026-12-01", to: "2026-12-07"))
        XCTAssertEqual(r1.queries[1], .dietStats(from: "2026-12-01", to: "2026-12-20"))
        XCTAssertEqual(r1.queries[2], .foodSearch(query: "牛肉面", limit: 10))

        // 其余类型 + 与 xt-action 混用
        let others = """
        先核对模板和历史：
        ```xt-query
        {"type":"food_frequent","days":30}
        ```
        ```xt-query
        {"type":"workout_log","from":"2026-12-01","to":"2026-12-20","exercise":"卧推"}
        ```
        ```xt-query
        {"type":"diet_plan","day":"2026-12-22"}
        ```
        ```xt-action
        {"type":"log_weight","kg":74.5}
        ```
        """
        let r2 = CoachAction.parseAll(others)
        XCTAssertEqual(r2.clean, "先核对模板和历史：")
        XCTAssertEqual(r2.queries.count, 3)
        XCTAssertEqual(r2.queries[0], .foodFrequent(days: 30))
        XCTAssertEqual(r2.queries[1], .workoutLog(from: "2026-12-01", to: "2026-12-20", exercise: "卧推"))
        XCTAssertEqual(r2.queries[2], .dietPlan(day: "2026-12-22"))
        XCTAssertEqual(r2.actions, [.logWeight(kg: 74.5)])

        // exercise_history 和 template 类型
        let histAndTpl = """
        ```xt-query
        {"type":"exercise_history","exercise":"深蹲"}
        ```
        ```xt-query
        {"type":"template"}
        ```
        """
        let r3 = CoachQuery.parse(histAndTpl)
        XCTAssertEqual(r3, [.exerciseHistory(exercise: "深蹲", from: nil, to: nil), .template])

        // 坏 JSON 不崩不露代码
        let malformed = """
        查询中：
        ```xt-query
        {not json!!!
        ```
        马上就好。
        """
        let r4 = CoachAction.parseAll(malformed)
        XCTAssertTrue(r4.queries.isEmpty)
        XCTAssertFalse(r4.clean.contains("xt-query"))
        XCTAssertFalse(r4.clean.contains("not json"))

        // 流式半截块不露出
        let streaming = """
        等一下：
        ```xt-query
        {"type":"diet_log","from":"2026-12-
        """
        let r5 = CoachAction.parseAll(streaming)
        XCTAssertEqual(r5.clean, "等一下：")
        XCTAssertTrue(r5.queries.isEmpty)

        let partialTag = "等一下：\n```xt-qu"
        let r6 = CoachAction.parseAll(partialTag)
        XCTAssertEqual(r6.clean, "等一下：")
    }

    // MARK: - 2. run(.dietLog)：7 天内带每餐明细、8-31 天每天一行、超过 31 天返回说明、超过 2500 字截断提示

    @MainActor
    func testRunDietLogShortLongLimitAndTruncation() {
        let store = Store()
        let origMeals = store.mealLog
        defer { store.mealLog = origMeals }

        var entries: [MealEntry] = []
        for i in 1...15 {
            let day = String(format: "2026-12-%02d", i)
            entries.append(MealEntry(
                id: UUID(),
                day: day,
                meal: .lunch,
                name: "牛肉面",
                grams: 500,
                total: Nutrition(kcal: 560, protein: 28, fat: 15, carb: 75),
                source: "coach",
                createdAt: Date(),
                unitLabel: "1 碗"
            ))
        }
        store.mealLog = entries
        let allGroups = Set(CoachShareGroup.allCases)

        // 7 天内 → 带每餐明细
        let shortRes = CoachQuery.run(
            .dietLog(from: "2026-12-01", to: "2026-12-05"),
            store: store,
            today: "2026-12-20",
            enabledGroups: allGroups,
            allowDiet: true,
            isChinese: true
        )
        XCTAssertTrue(shortRes.contains("牛肉面"), "7 天内应包含每餐具体食物明细")
        XCTAssertTrue(shortRes.contains("2026-12-01"))

        // 8–31 天 → 每天一行汇总，不展开每餐明细
        let midRes = CoachQuery.run(
            .dietLog(from: "2026-12-01", to: "2026-12-15"),
            store: store,
            today: "2026-12-20",
            enabledGroups: allGroups,
            allowDiet: true,
            isChinese: true
        )
        XCTAssertTrue(midRes.contains("2026-12-01"))
        XCTAssertTrue(midRes.contains("2026-12-15"))
        XCTAssertFalse(midRes.contains("牛肉面"), "超过 7 天应只返回每天一行汇总")

        // 超过 31 天 → 返回温和说明
        let overRes = CoachQuery.run(
            .dietLog(from: "2026-11-01", to: "2026-12-20"),
            store: store,
            today: "2026-12-20",
            enabledGroups: allGroups,
            allowDiet: true,
            isChinese: true
        )
        XCTAssertTrue(overRes.contains("31"))

        // 超 2500 字截断并提示
        var denseMeals: [MealEntry] = []
        for i in 1...7 {
            let day = String(format: "2026-12-%02d", i)
            for j in 0..<25 {
                denseMeals.append(MealEntry(
                    id: UUID(),
                    day: day,
                    meal: .dinner,
                    name: "超长名称的健身鸡胸肉配糙米饭加西兰花餐盒第\(j)份",
                    grams: 350,
                    total: Nutrition(kcal: 420, protein: 38, fat: 8, carb: 48),
                    source: "coach",
                    createdAt: Date(),
                    unitLabel: "1 盒"
                ))
            }
        }
        store.mealLog = denseMeals
        let truncRes = CoachQuery.run(
            .dietLog(from: "2026-12-01", to: "2026-12-07"),
            store: store,
            today: "2026-12-20",
            enabledGroups: allGroups,
            allowDiet: true,
            isChinese: true
        )
        XCTAssertLessThanOrEqual(truncRes.count, CoachQuery.maxResultChars)
        XCTAssertTrue(truncRes.contains("没列出") && truncRes.contains("缩小范围再查"))
    }

    // MARK: - 3. run(.dietStats)：日均、蛋白/kg、达标天数、最常吃排序

    @MainActor
    func testRunDietStatsAveragesProteinPerKgAndTopFoods() {
        let store = Store()
        let origMeals = store.mealLog
        let origWeights = store.weights
        let origGoal = store.dietGoal
        defer {
            store.mealLog = origMeals
            store.weights = origWeights
            store.dietGoal = origGoal
        }

        store.weights = [WeightRow(date: "2026-12-10", kg: 75.0)]
        store.dietGoal = DietGoal(kcal: 2200, protein: 150)
        store.mealLog = [
            // Day 1: 蛋白 150g（达标）
            MealEntry(id: UUID(), day: "2026-12-01", meal: .lunch, name: "鸡胸肉", grams: 300, total: Nutrition(kcal: 2200, protein: 150, fat: 60, carb: 260), source: "manual", createdAt: Date()),
            // Day 2: 蛋白 120g（< 135g 未达标）
            MealEntry(id: UUID(), day: "2026-12-02", meal: .lunch, name: "鸡胸肉", grams: 200, total: Nutrition(kcal: 1000, protein: 60, fat: 30, carb: 120), source: "manual", createdAt: Date()),
            MealEntry(id: UUID(), day: "2026-12-02", meal: .dinner, name: "水煮蛋", grams: 100, total: Nutrition(kcal: 800, protein: 60, fat: 20, carb: 90), source: "manual", createdAt: Date()),
        ]

        let res = CoachQuery.run(
            .dietStats(from: "2026-12-01", to: "2026-12-10"),
            store: store,
            today: "2026-12-20",
            enabledGroups: Set(CoachShareGroup.allCases),
            allowDiet: true,
            isChinese: true
        )
        XCTAssertTrue(res.contains("记录天数：2"))
        XCTAssertTrue(res.contains("2000 kcal"), "两天日均应为 (2200+1800)/2 = 2000 kcal")
        XCTAssertTrue(res.contains("蛋白 135g"), "两天日均蛋白应为 (150+120)/2 = 135g")
        XCTAssertTrue(res.contains("1.8 g/kg"), "135 / 75 = 1.8 g/kg")
        XCTAssertTrue(res.contains("蛋白达标(≥90%) 1 天"))
        XCTAssertTrue(res.contains("鸡胸肉×2"))
    }

    // MARK: - 4. run(.foodSearch)：用户食物库排在内置前面、limit 生效、没结果返回说明

    @MainActor
    func testRunFoodSearchPrioritizesUserFoodsRespectsLimitAndHandlesMiss() {
        let store = Store()
        let origFoods = store.foods
        defer { store.foods = origFoods }

        store.foods = [
            FoodItem(name: "我的自制鸡胸", per: Nutrition(kcal: 130, protein: 25, fat: 2, carb: 1), unitName: "盒", unitGrams: 200, source: "手动")
        ]
        let builtins = [
            BuiltinFood(id: "b1", name: "鸡胸肉", alias: [], en: "Chicken Breast", kcal: 133, protein: 24, fat: 3, carb: 0, unit: "块", unitGrams: 150),
            BuiltinFood(id: "b2", name: "烤鸡胸沙拉", alias: [], en: "Chicken Salad", kcal: 110, protein: 16, fat: 4, carb: 5, unit: "份", unitGrams: 250),
            BuiltinFood(id: "b3", name: "香煎鸡胸", alias: [], en: "Pan-Seared Chicken", kcal: 150, protein: 23, fat: 5, carb: 2, unit: "块", unitGrams: 150),
        ]

        let res = CoachQuery.run(
            .foodSearch(query: "鸡胸", limit: 2),
            store: store,
            enabledGroups: Set(CoachShareGroup.allCases),
            allowDiet: true,
            builtinFoods: builtins,
            isChinese: true
        )
        let lines = res.components(separatedBy: "\n").dropFirst()
        XCTAssertEqual(lines.count, 2, "limit=2 应只返回 2 条")
        XCTAssertTrue(lines.first?.contains("我的自制鸡胸") == true && lines.first?.contains("[我的]") == true, "用户食物库应排在内置前面")
        XCTAssertTrue(lines.last?.contains("[内置]") == true)

        let miss = CoachQuery.run(
            .foodSearch(query: "火星陨石炒饭", limit: 8),
            store: store,
            enabledGroups: Set(CoachShareGroup.allCases),
            allowDiet: true,
            builtinFoods: builtins,
            isChinese: true
        )
        XCTAssertTrue(miss.contains("没找到"))
    }

    // MARK: - 5. 分享开关关掉饮食后，diet_* / food_* 都返回「不能查」

    @MainActor
    func testDisabledDietShareGroupBlocksAllDietAndFoodQueries() {
        let store = Store()
        var groups = Set(CoachShareGroup.allCases)
        groups.remove(.diet)

        let queries: [CoachQuery] = [
            .dietLog(from: "2026-12-01", to: "2026-12-05"),
            .dietStats(from: "2026-12-01", to: "2026-12-10"),
            .foodSearch(query: "鸡蛋", limit: 5),
            .foodFrequent(days: 30),
            .dietPlan(day: "2026-12-22"),
        ]
        for q in queries {
            let res = CoachQuery.run(q, store: store, enabledGroups: groups, allowDiet: true, isChinese: true)
            XCTAssertTrue(res.contains("不能查"), "关掉饮食分享后 \(q) 应返回不能查，实际：\(res)")
        }
    }

    // MARK: - 6. 发送循环：一轮查 + 一轮答只留第二轮正文；连查 3 轮停止并加提示

    @MainActor
    func testSendQueryLoopReplacesDraftAndStopsAfterThreeRounds() async {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coach-v3-loop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = Store()
        let memStore = CoachMemoryStore(fileURL: tmpDir.appendingPathComponent("mem.json"))
        let thread = CoachThreadStore(fileURL: tmpDir.appendingPathComponent("thread.json"), memoryStore: memStore)

        // (a) 第一轮发查询，第二轮给出最终回答
        var round = 0
        var capturedSecondRoundMessages: [(role: String, content: String)] = []
        thread.streamExecutor = { _, _, msgs, onDelta in
            round += 1
            if round == 1 {
                let first = """
                我先翻一下记录。
                ```xt-query
                {"type":"diet_stats","from":"2026-12-01","to":"2026-12-20"}
                ```
                """
                await onDelta(first)
                return first
            } else {
                capturedSecondRoundMessages = msgs
                let second = "12 月 1 日到 12 月 20 日已经查完，这是最终回答。"
                await onDelta(second)
                return second
            }
        }

        await thread.sendAndAwait(
            "我这个月蛋白够不够",
            mode: .coach,
            store: store,
            current: nil,
            useData: false,
            allowDietOverride: true,
            enabledGroupsOverride: Set(CoachShareGroup.allCases)
        )

        XCTAssertEqual(round, 2, "应请求两轮：第 1 轮查询 + 第 2 轮回答")
        XCTAssertTrue(capturedSecondRoundMessages.contains { $0.role == "user" && $0.content.hasPrefix("【App 查询结果，用户看不到】") })
        let assistantItems = thread.items.compactMap { item -> (String, [CoachQuery])? in
            if case .assistant(_, let text, _, _, _, _, _, _, _, _, _, let queries, _, _) = item { return (text, queries) }
            return nil
        }
        XCTAssertEqual(assistantItems.count, 1, "只应保留一条大队长回答")
        XCTAssertEqual(assistantItems[0].0, "12 月 1 日到 12 月 20 日已经查完，这是最终回答。", "最终正文应只有第二轮内容")
        XCTAssertEqual(assistantItems[0].1, [.dietStats(from: "2026-12-01", to: "2026-12-20")], "queries 字段应保存查询本身")
        XCTAssertFalse(thread.items.contains {
            if case .user(_, let t, _) = $0 { return t.contains("App 查询结果") }
            return false
        }, "查询结果不应写入可见线程")

        // (b) 连续 3 轮都在发查询 → 停下并加提示
        var endlessRounds = 0
        thread.streamExecutor = { _, _, _, onDelta in
            endlessRounds += 1
            let reply = """
            继续查第 \(endlessRounds) 次。
            ```xt-query
            {"type":"template"}
            ```
            """
            await onDelta(reply)
            return reply
        }

        await thread.sendAndAwait(
            "帮我把所有东西都查一遍",
            mode: .coach,
            store: store,
            current: nil,
            useData: false,
            allowDietOverride: true,
            enabledGroupsOverride: Set(CoachShareGroup.allCases)
        )

        XCTAssertEqual(endlessRounds, 3, "最多连查 3 轮就必须停下")
        if case .assistant(_, let text, _, _, _, _, _, _, _, _, _, let queries, _, _) = thread.items.last {
            XCTAssertTrue(text.contains("查得有点多") || text.contains("narrowing your question"), "第 3 轮停止应附加提示，实际：\(text)")
            XCTAssertEqual(queries.count, 3)
        } else {
            XCTFail("最后一条应为大队长回答")
        }
    }

    // MARK: - 13. 模板进步图：1 年训练数据 + 4 周变化 + 没练过 + 有氧按分钟

    func testTemplateProgressFullYearCardioAndUntrained() {
        let today = "2026-12-21"
        let plan = PrepPlan(days: [
            PrepDay(name: "腿日", exercises: [
                PrepEx(name: "深蹲", sets: 4, reps: "6"),
                PrepEx(name: "腿弯举", sets: 3, reps: "12"),   // 没练过
                PrepEx(name: "快走", sets: 1, reps: "30 min"), // 有氧按分钟
            ])
        ], next: 0)

        var workouts: [Workout] = []
        // 52 周每周练一次深蹲（重量从 80kg 线性涨到 105.5kg）与快走（前 48 周 20 分钟，近 4 周 35 分钟）
        for wk in 0..<52 {
            let d = Day.add(today, -(51 - wk) * 7)
            var w = Workout()
            w.date = d
            w.parts = ["腿", "有氧"]
            let squatW = 80.0 + Double(wk) * 0.5
            let walkMin = wk >= 48 ? "35" : "20"
            w.exercises = [
                Exercise(name: "深蹲", sets: [SetRow(w: WU.storeKgString(squatW), r: "6")]),
                Exercise(name: "快走", sets: [SetRow(min: walkMin)]),
            ]
            workouts.append(w)
        }

        let card = CoachAction.resolveTemplateProgress(
            dayHint: "day1",
            prepPlan: plan,
            workouts: workouts,
            today: today,
            isChinese: true
        )
        guard case let .templateProgress(dayTitle, rows) = card else {
            XCTFail("应生成 templateProgress 卡片")
            return
        }
        XCTAssertEqual(dayTitle, "腿日")
        XCTAssertEqual(rows.count, 3)

        // 深蹲：52 周全量点，最新重量 105.5kg×6 -> e1RM = 105.5 * 1.2 = 126.6，4 周前 103.5 * 1.2 = 124.2，差 +2.4
        let squat = rows[0]
        XCTAssertEqual(squat.weeklyPoints.count, 52)
        XCTAssertEqual(squat.latestValue ?? 0, 105.5 * (1 + 6.0 / 30.0), accuracy: 0.05)
        XCTAssertEqual(squat.delta4Weeks ?? 0, 2.0 * (1 + 6.0 / 30.0), accuracy: 0.1)

        // 腿弯举：没练过
        let curl = rows[1]
        XCTAssertNil(curl.latestValue)
        XCTAssertTrue(curl.weeklyPoints.isEmpty)

        // 快走：有氧按分钟，最新 35 分钟，比 4 周前 +15 分钟
        let walk = rows[2]
        XCTAssertTrue(walk.isCardio)
        XCTAssertEqual(walk.latestValue ?? 0, 35, accuracy: 0.01)
        XCTAssertEqual(walk.delta4Weeks ?? 0, 15, accuracy: 0.01)
    }

    // MARK: - 14. exercise_history 超 52 周按月合并；template 查询与 PrepStore 一致

    @MainActor
    func testExerciseHistoryMonthlyRollupOver52WeeksAndTemplateQuery() {
        let store = Store()
        let origWorkouts = store.workouts
        defer { store.workouts = origWorkouts }

        // 跨度 60 周（> 52 周）的卧推记录
        let today = "2026-12-21"
        var ws: [Workout] = []
        for wk in 0..<60 {
            let d = Day.add(today, -(59 - wk) * 7)
            var w = Workout()
            w.date = d
            w.parts = ["胸"]
            let weight = 70.0 + Double(wk) * 0.5
            w.exercises = [Exercise(name: "卧推", sets: [SetRow(w: WU.storeKgString(weight), r: "8")])]
            ws.append(w)
        }
        store.workouts = ws

        let histRes = CoachQuery.run(
            .exerciseHistory(exercise: "卧推", from: nil, to: nil),
            store: store,
            today: today,
            enabledGroups: Set(CoachShareGroup.allCases),
            isChinese: true
        )
        XCTAssertTrue(histRes.contains("按月合并"), "超过 52 周应按月合并，实际：\n\(histRes)")
        XCTAssertTrue(histRes.contains("2025-11") || histRes.contains("2025-12"))
        XCTAssertTrue(histRes.contains("2026-12"))

        // template 查询内容与 PrepPlan 一致
        let plan = PrepPlan(days: [
            PrepDay(name: "胸日", exercises: [
                PrepEx(name: "卧推", sets: 4, reps: "6-8"),
                PrepEx(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
            ])
        ], next: 0)
        let tplRes = CoachQuery.run(
            .template,
            store: store,
            today: today,
            enabledGroups: Set(CoachShareGroup.allCases),
            prepPlan: plan,
            isChinese: true
        )
        XCTAssertTrue(tplRes.contains("day1 胸日"))
        XCTAssertTrue(tplRes.contains("卧推：4×6-8"))
        XCTAssertTrue(tplRes.contains("蝴蝶机夹胸：3×12-15"))
    }
}
