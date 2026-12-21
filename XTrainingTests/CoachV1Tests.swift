import AVFoundation
import XCTest
@testable import XTraining

// 大队长第一期（coach-v1）离线单元测试：数据快照、预算裁剪、隐私开关、健康同意、结构化动作、食物库校验、本地处方规则、恢复判定、送审隔离
final class CoachV1Tests: XCTestCase {

    // MARK: - 1. render 数据齐全 + 超预算按优先级砍并出现「已省略」

    func testRenderFullDataAndBudgetTruncation() {
        let snap = makeRichSnapshot()

        let full = CoachSnapshot.render(
            snap,
            budget: 8000,
            enabledGroups: Set(CoachShareGroup.allCases),
            healthConsented: true,
            isChinese: true
        )
        let joined = full.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        XCTAssertTrue(joined.contains("分化第 2/4 天") || joined.contains("腿"), "应包含今天段")
        XCTAssertTrue(joined.contains("恢复") && joined.contains("HRV"), "应包含恢复段")
        XCTAssertTrue(joined.contains("今日已吃") && joined.contains("今日目标"), "应包含饮食段")
        XCTAssertTrue(joined.contains("主项走势") && joined.contains("e1RM"), "应包含主项走势段")
        XCTAssertTrue(joined.contains("12周每周组数"), "应包含 12 周组数段")
        XCTAssertTrue(joined.contains("75.4kg"), "应包含体重段（固定 kg）")
        XCTAssertTrue(joined.contains("肌酸"), "应包含补剂体检段")
        XCTAssertFalse(joined.contains("已省略"), "预算充足时不应省略")

        // 紧预算：高优先级（今天 / 恢复 / 伤病）优先保留，低优先级砍掉并标注「已省略」
        let tight = CoachSnapshot.render(
            snap,
            budget: 260,
            enabledGroups: Set(CoachShareGroup.allCases),
            healthConsented: true,
            isChinese: true
        )
        let tightJoined = tight.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        XCTAssertTrue(tightJoined.contains("已省略"), "超出预算时应出现「已省略」提示，实际：\n\(tightJoined)")
        XCTAssertTrue(tightJoined.contains("分化") || tightJoined.contains("深蹲"), "最高优先级的今天段应保留")
        XCTAssertFalse(tightJoined.contains("近 7 天心情"), "低优先级的心情习惯应被优先裁掉")
    }

    // MARK: - 2. 关掉某个分享开关后对应段落不出现在 render 中

    func testDisabledShareGroupsAreExcluded() {
        let snap = makeRichSnapshot()
        var groups = Set(CoachShareGroup.allCases)
        groups.remove(.diet)
        groups.remove(.body)
        groups.remove(.health)
        groups.remove(.moodHabits)

        let items = CoachSnapshot.render(
            snap,
            budget: 8000,
            enabledGroups: groups,
            healthConsented: true,
            isChinese: true
        )
        let joined = items.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        XCTAssertFalse(joined.contains("今日饮食"), "关掉 diet 开关后不应出现饮食段")
        XCTAssertFalse(joined.contains("75.4kg"), "关掉 body 开关后不应出现体重段")
        XCTAssertFalse(joined.contains("补剂与体检"), "关掉 health 开关后不应出现补剂体检段")
        XCTAssertFalse(joined.contains("心情与习惯"), "关掉 moodHabits 开关后不应出现心情习惯段")
        XCTAssertTrue(joined.contains("恢复状态"), "仍开启的 recovery 段应保留")
        XCTAssertTrue(joined.contains("主项走势"), "仍开启的 lifts 段应保留")

        // 验证 UserDefaults 读写逻辑
        let suiteName = "CoachV1Tests.privacy.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }
        XCTAssertTrue(CoachPrivacy.isEnabled(.diet, defaults: ud), "默认应全开")
        CoachPrivacy.setEnabled(.diet, false, defaults: ud)
        XCTAssertFalse(CoachPrivacy.isEnabled(.diet, defaults: ud))
        XCTAssertFalse(CoachPrivacy.enabledGroups(defaults: ud).contains(.diet))
    }

    // MARK: - 3. 主项走势：12 周卧推数据检查每周最好一组与 Epley 1RM

    func testTwelveWeekBenchLiftTrendAndEpley1RM() {
        let today = "2026-12-21" // 周一
        var workouts: [Workout] = []
        for weekOffset in 0..<12 {
            // 每周周三练一次卧推，重量从 70kg 每周 +2.5kg
            let date = Day.add(today, -(11 - weekOffset) * 7)
            let wKg = 70.0 + Double(weekOffset) * 2.5
            var w = Workout()
            w.date = date
            w.parts = ["胸"]
            w.exercises = [
                Exercise(name: "卧推", sets: [
                    SetRow(w: WU.storeKgString(wKg - 10), r: "10", tag: "W"), // 热身组不应压过正式组
                    SetRow(w: WU.storeKgString(wKg), r: "6"),
                    SetRow(w: WU.storeKgString(wKg), r: "8"),                 // 当周最好一组
                ])
            ]
            workouts.append(w)
        }

        let trends = CoachSnapshot.buildLiftTrends(workouts: workouts, today: today, weeks: 12)
        guard let bench = trends.first(where: { $0.name == "卧推" }) else {
            XCTFail("应统计出卧推主项走势")
            return
        }
        XCTAssertEqual(bench.weeklyBest.count, 12, "应覆盖全部 12 周")
        XCTAssertEqual(bench.weeklyBest.first?.weightKg ?? 0, 70.0, accuracy: 0.01)
        XCTAssertEqual(bench.weeklyBest.first?.reps ?? 0, 8.0, accuracy: 0.01)
        // Epley: 70 * (1 + 8/30) = 88.6667
        XCTAssertEqual(bench.weeklyBest.first?.estimated1RM ?? 0, 70.0 * (1.0 + 8.0 / 30.0), accuracy: 0.05)

        let lastWeekKg = 70.0 + 11.0 * 2.5 // 97.5
        XCTAssertEqual(bench.weeklyBest.last?.weightKg ?? 0, lastWeekKg, accuracy: 0.01)
        XCTAssertEqual(bench.weeklyBest.last?.estimated1RM ?? 0, lastWeekKg * (1.0 + 8.0 / 30.0), accuracy: 0.05)
        XCTAssertEqual(bench.prKg, lastWeekKg, accuracy: 0.01)
    }

    // MARK: - 4. CoachAction.parse：正常 JSON、坏 JSON、一条消息两个块、流式半截块

    func testCoachActionParseAllFourScenarios() {
        // (1) 正常 JSON
        let normal = """
        帮你记成午餐，对吗？
        ```xt-action
        {"type":"log_meal","meal":"lunch","items":[{"name":"牛肉面","qty":"1 碗","grams":500,"kcal":560,"protein":28,"carb":75,"fat":15}]}
        ```
        """
        let r1 = CoachAction.parse(normal)
        XCTAssertEqual(r1.clean, "帮你记成午餐，对吗？")
        XCTAssertEqual(r1.actions.count, 1)
        if case let .logMeal(meal, items) = r1.actions.first {
            XCTAssertEqual(meal, .lunch)
            XCTAssertEqual(items.count, 1)
            XCTAssertEqual(items[0].name, "牛肉面")
            XCTAssertEqual(items[0].kcal, 560, accuracy: 0.01)
            XCTAssertEqual(items[0].protein, 28, accuracy: 0.01)
        } else {
            XCTFail("应解析出 logMeal")
        }

        // (2) 坏 JSON：不崩、不露出代码块、正文正常
        let badJSON = """
        已经看到了，这就帮你记录。
        ```xt-action
        {"type":"log_meal", broken_json!!!
        ```
        另外记得多喝水。
        """
        let r2 = CoachAction.parse(badJSON)
        XCTAssertTrue(r2.actions.isEmpty, "坏 JSON 应忽略动作")
        XCTAssertFalse(r2.clean.contains("xt-action"), "坏 JSON 代码块不能露给用户")
        XCTAssertFalse(r2.clean.contains("broken_json"))
        XCTAssertTrue(r2.clean.contains("已经看到了"))
        XCTAssertTrue(r2.clean.contains("多喝水"))

        // (3) 一条消息两个块 + xt-quick
        let twoBlocks = """
        好，体重和卧推都帮你记下来。
        ```xt-action
        {"type":"log_weight","kg":72.4}
        ```
        ```xt-action
        {"type":"log_sets","exercise":"卧推","sets":[{"w":80,"r":8},{"w":80,"r":8},{"w":80,"r":8}],"unit":"kg"}
        ```
        ```xt-quick
        ["改模板","先不用"]
        ```
        """
        let r3 = CoachAction.parseAll(twoBlocks)
        XCTAssertEqual(r3.clean, "好，体重和卧推都帮你记下来。")
        XCTAssertEqual(r3.actions.count, 2)
        XCTAssertEqual(r3.actions[0], .logWeight(kg: 72.4))
        if case let .logSets(ex, sets, unit) = r3.actions[1] {
            XCTAssertEqual(ex, "卧推")
            XCTAssertEqual(sets.count, 3)
            XCTAssertEqual(unit, .kg)
            XCTAssertEqual(sets[0].w, "80")
            XCTAssertEqual(sets[0].r, "8")
        } else {
            XCTFail("第二个块应为 logSets")
        }
        XCTAssertEqual(r3.quickReplies, ["改模板", "先不用"])

        // (4) 流式未闭合半截块：不能露出任何 JSON 片段
        let streaming = """
        我先帮你核对一下午餐：
        ```xt-action
        {"type":"log_meal","meal":"lunch","items":[{"name":"牛肉面"
        """
        let r4 = CoachAction.parse(streaming)
        XCTAssertEqual(r4.clean, "我先帮你核对一下午餐：")
        XCTAssertTrue(r4.actions.isEmpty)
        XCTAssertFalse(r4.clean.contains("xt-action"))
        XCTAssertFalse(r4.clean.contains("log_meal"))
    }

    // MARK: - 5. apply(.logMeal / .logSets / .logWeight)

    @MainActor
    func testCoachActionApplyMutations() {
        let store = Store()
        let testDay = "2026-12-21"
        let origMeals = store.mealLog
        let origWorkouts = store.workouts
        let origWeights = store.weights
        defer {
            store.mealLog = origMeals
            store.workouts = origWorkouts
            store.weights = origWeights
        }

        store.mealLog = []
        store.workouts = []
        store.weights = []

        // 5a. logMeal → mealLog 多条目且 source == "coach"
        let mealAction = CoachAction.logMeal(meal: .lunch, items: [
            CoachMealItem(name: "牛肉面", qty: "1 碗", grams: 500, kcal: 560, protein: 28, carb: 75, fat: 15, isEstimated: true),
            CoachMealItem(name: "水煮蛋", qty: "2 个", grams: 100, kcal: 140, protein: 12, carb: 1, fat: 10, isEstimated: false),
        ])
        CoachAction.apply(mealAction, store: store, day: testDay, allowDiet: true)
        XCTAssertEqual(store.mealLog.count, 2)
        XCTAssertTrue(store.mealLog.allSatisfy { $0.source == "coach" && $0.day == testDay && $0.meal == .lunch })
        XCTAssertEqual(store.mealLog[0].unitLabel, "1 碗")
        XCTAssertEqual(store.mealLog[1].total.protein, 12, accuracy: 0.01)

        // 5b. logSets（今天还没有训练 → 自动新建一次当天训练）
        let setsAction1 = CoachAction.logSets(
            exercise: "卧推",
            sets: [SetRow(w: "80", r: "8"), SetRow(w: "80", r: "8"), SetRow(w: "80", r: "8")],
            unit: .kg
        )
        CoachAction.apply(setsAction1, store: store, day: testDay)
        let todayWorkouts1 = store.workouts.filter { $0.date == testDay }
        XCTAssertEqual(todayWorkouts1.count, 1)
        XCTAssertEqual(todayWorkouts1[0].exercises.first?.name, "卧推")
        XCTAssertEqual(todayWorkouts1[0].exercises.first?.sets.count, 3)
        XCTAssertEqual(todayWorkouts1[0].exercises.first?.sets.first?.weight ?? 0, 80, accuracy: 0.01)
        XCTAssertTrue(todayWorkouts1[0].parts.contains("胸"))

        // 5c. logSets（今天已有训练 → 追加到今天训练，且支持 lb → kg 换算）
        let setsAction2 = CoachAction.logSets(
            exercise: "上斜卧推",
            sets: [SetRow(w: "110", r: "10")],
            unit: .lb
        )
        CoachAction.apply(setsAction2, store: store, day: testDay)
        let todayWorkouts2 = store.workouts.filter { $0.date == testDay }
        XCTAssertEqual(todayWorkouts2.count, 1, "应追加到当天已有训练而不是重复建新训练")
        XCTAssertEqual(todayWorkouts2[0].exercises.count, 2)
        let incline = todayWorkouts2[0].exercises.first(where: { $0.name == "上斜卧推" })
        XCTAssertEqual(incline?.sets.first?.weight ?? 0, WU.toKg(110, fromLb: true), accuracy: 0.05)

        // 5d. logWeight → 写入 weights
        CoachAction.apply(.logWeight(kg: 72.4), store: store, day: testDay)
        XCTAssertEqual(store.weights.last?.date, testDay)
        XCTAssertEqual(store.weights.last?.kg ?? 0, 72.4, accuracy: 0.01)
    }

    // MARK: - 6. 恢复标签规则（睡眠 < 80% 或 HRV < 85% 为「一般」，两者都低为「差」）

    func testRecoveryLevelRules() {
        let good = CoachSnapshot.Recovery(lastSleepMin: 450, avg30SleepMin: 450, latestHRV: 55, avg30HRV: 55)
        XCTAssertEqual(CoachRecoveryLevel.evaluate(good), .good)

        let lowSleepOnly = CoachSnapshot.Recovery(lastSleepMin: 340, avg30SleepMin: 450, latestHRV: 54, avg30HRV: 55)
        XCTAssertEqual(CoachRecoveryLevel.evaluate(lowSleepOnly), .fair, "仅睡眠 < 80% 应为一般")

        let lowHRVOnly = CoachSnapshot.Recovery(lastSleepMin: 420, avg30SleepMin: 450, latestHRV: 44, avg30HRV: 55)
        XCTAssertEqual(CoachRecoveryLevel.evaluate(lowHRVOnly), .fair, "仅 HRV < 85% 应为一般")

        let bothLow = CoachSnapshot.Recovery(lastSleepMin: 320, avg30SleepMin: 450, latestHRV: 42, avg30HRV: 55)
        XCTAssertEqual(CoachRecoveryLevel.evaluate(bothLow), .poor, "睡眠与 HRV 都低于阈值应为差")

        XCTAssertEqual(CoachRecoveryLevel.evaluate(nil), .unknown)
    }

    // MARK: - 6a. CoachRx.prescribe 本地规则（恢复好做满加一档 / 一般持平 / 差减 5% 取整 / 没历史不给重量）

    func testCoachRxPrescribeLocalRules() {
        func makeSnap(recovery: CoachSnapshot.Recovery, squatSets: [SetRow], includeBenchHistory: Bool) -> CoachSnapshot {
            let prepDay = PrepDay(name: "腿日", exercises: [
                PrepEx(name: "深蹲", sets: 3, reps: "6"),
                PrepEx(name: "腿举", sets: 3, reps: "10"),
            ])
            var lifts: [CoachSnapshot.LiftTrend] = [
                CoachSnapshot.LiftTrend(
                    name: "深蹲",
                    displayName: "深蹲",
                    prKg: 100,
                    lastSets: squatSets,
                    lastDate: "2026-12-18",
                    recentSessions: [],
                    weeklyBest: [],
                    plateCfg: nil,
                    isLb: false,
                    unitSymbol: "kg"
                )
            ]
            if includeBenchHistory {
                lifts.append(CoachSnapshot.LiftTrend(
                    name: "腿举",
                    displayName: "腿举",
                    prKg: 160,
                    lastSets: [SetRow(w: "160", r: "10"), SetRow(w: "160", r: "10")],
                    lastDate: "2026-12-18",
                    recentSessions: [],
                    weeklyBest: [],
                    plateCfg: PlateCfg(pegs: 2, kg: 10, base: 20),
                    isLb: false,
                    unitSymbol: "kg"
                ))
            }
            return CoachSnapshot(
                today: CoachSnapshot.Today(date: "2026-12-21", plannedParts: ["腿"]),
                recovery: recovery,
                lifts: lifts,
                plan: CoachSnapshot.Plan(prepPlan: PrepPlan(days: [prepDay], next: 0))
            )
        }

        let fullSets = [SetRow(w: "100", r: "6"), SetRow(w: "100", r: "6"), SetRow(w: "100", r: "6")]
        let partialSets = [SetRow(w: "100", r: "6"), SetRow(w: "100", r: "5"), SetRow(w: "100", r: "5")]

        // 恢复好 + 上次每组都做满 → 加一档（深蹲默认 2.5kg → 102.5；腿举按 plateCfg.kg 10kg → 170）
        let goodSnap = makeSnap(
            recovery: CoachSnapshot.Recovery(lastSleepMin: 460, avg30SleepMin: 450, latestHRV: 58, avg30HRV: 55),
            squatSets: fullSets,
            includeBenchHistory: true
        )
        let goodRx = CoachRx.prescribe(snapshot: goodSnap)
        XCTAssertEqual(goodRx.count, 2)
        XCTAssertEqual(goodRx[0].targetWeightKg ?? 0, 102.5, accuracy: 0.01)
        XCTAssertEqual(goodRx[0].deltaKg ?? 0, 2.5, accuracy: 0.01)
        XCTAssertEqual(goodRx[1].targetWeightKg ?? 0, 170.0, accuracy: 0.01)
        XCTAssertEqual(goodRx[1].deltaKg ?? 0, 10.0, accuracy: 0.01)

        // 恢复好但上次没做满 → 持平
        let goodPartialRx = CoachRx.prescribe(snapshot: makeSnap(
            recovery: CoachSnapshot.Recovery(lastSleepMin: 460, avg30SleepMin: 450, latestHRV: 58, avg30HRV: 55),
            squatSets: partialSets,
            includeBenchHistory: false
        ))
        XCTAssertEqual(goodPartialRx[0].targetWeightKg ?? 0, 100.0, accuracy: 0.01)
        XCTAssertEqual(goodPartialRx[0].deltaKg ?? 0, 0.0, accuracy: 0.01)
        // 没历史的动作只给组×次，不给重量
        XCTAssertNil(goodPartialRx[1].targetWeightKg)
        XCTAssertNil(goodPartialRx[1].deltaKg)

        // 恢复一般 → 持平
        let fairRx = CoachRx.prescribe(snapshot: makeSnap(
            recovery: CoachSnapshot.Recovery(lastSleepMin: 330, avg30SleepMin: 450, latestHRV: 55, avg30HRV: 55),
            squatSets: fullSets,
            includeBenchHistory: false
        ))
        XCTAssertEqual(fairRx[0].targetWeightKg ?? 0, 100.0, accuracy: 0.01)
        XCTAssertEqual(fairRx[0].deltaKg ?? 0, 0.0, accuracy: 0.01)

        // 恢复差 → 减约 5% 并取整到最小档（100 * 0.95 = 95.0）
        let poorRx = CoachRx.prescribe(snapshot: makeSnap(
            recovery: CoachSnapshot.Recovery(lastSleepMin: 310, avg30SleepMin: 450, latestHRV: 40, avg30HRV: 55),
            squatSets: fullSets,
            includeBenchHistory: false
        ))
        XCTAssertEqual(poorRx[0].targetWeightKg ?? 0, 95.0, accuracy: 0.01)
        XCTAssertEqual(poorRx[0].deltaKg ?? 0, -5.0, accuracy: 0.01)

        // JSON 解析辅助验证
        XCTAssertEqual(CoachRx.parseTextJSON("```json\n{\"text\":\"今天减载 5kg。\"}\n```"), "今天减载 5kg。")
    }

    // MARK: - 6b. 食物库优先校验（库里有的用库值无「估算」，没有的用模型值标「估算」）

    func testFoodDatabaseLookupOverridesModelEstimates() {
        let builtin = [
            BuiltinFood(id: "egg", name: "水煮蛋", alias: ["煮鸡蛋"], en: "Boiled Egg", kcal: 144, protein: 12.6, fat: 9.5, carb: 1.1, unit: "个", unitGrams: 50)
        ]
        let userFoods = [
            FoodItem(name: "自制鸡胸饭", per: Nutrition(kcal: 150, protein: 20, fat: 3, carb: 10), unitName: "份", unitGrams: 300, source: "手动")
        ]

        let rawItems = [
            CoachMealItem(name: "水煮蛋", qty: "2 个", grams: 100, kcal: 200, protein: 10, carb: 5, fat: 15, isEstimated: true),
            CoachMealItem(name: "自制鸡胸饭", qty: "1 份", grams: 200, kcal: 500, protein: 15, carb: 50, fat: 20, isEstimated: true),
            CoachMealItem(name: "神秘老街牛肉面", qty: "1 碗", grams: 500, kcal: 560, protein: 28, carb: 75, fat: 15, isEstimated: true),
        ]

        let resolved = CoachAction.resolveMealItems(rawItems, userFoods: userFoods, builtinFoods: builtin)
        XCTAssertEqual(resolved.count, 3)

        // 内置库命中：按 100g 用库值重算，无「估算」
        XCTAssertFalse(resolved[0].isEstimated)
        XCTAssertEqual(resolved[0].kcal, 144, accuracy: 0.01)
        XCTAssertEqual(resolved[0].protein, 12.6, accuracy: 0.01)

        // 用户库命中：按 200g 用用户库重算，无「估算」
        XCTAssertFalse(resolved[1].isEstimated)
        XCTAssertEqual(resolved[1].kcal, 300, accuracy: 0.01)
        XCTAssertEqual(resolved[1].protein, 40, accuracy: 0.01)
        XCTAssertEqual(resolved[1].matchedFoodId, userFoods[0].id)

        // 库里没有：保留模型值并标「估算」
        XCTAssertTrue(resolved[2].isEstimated)
        XCTAssertEqual(resolved[2].kcal, 560, accuracy: 0.01)
        XCTAssertEqual(resolved[2].protein, 28, accuracy: 0.01)
    }

    // MARK: - 6c. 健康数据同意：未同意时 render 不含恢复段

    func testHealthConsentGatesRecoverySection() {
        let snap = makeRichSnapshot()

        let withoutConsent = CoachSnapshot.render(
            snap,
            budget: 8000,
            enabledGroups: Set(CoachShareGroup.allCases),
            healthConsented: false,
            isChinese: true
        )
        let joinedNo = withoutConsent.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        XCTAssertFalse(joinedNo.contains("恢复状态"), "未同意健康数据时 render 不应包含恢复段")
        XCTAssertFalse(joinedNo.contains("HRV"))

        let withConsent = CoachSnapshot.render(
            snap,
            budget: 8000,
            enabledGroups: Set(CoachShareGroup.allCases),
            healthConsented: true,
            isChinese: true
        )
        let joinedYes = withConsent.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        XCTAssertTrue(joinedYes.contains("恢复状态") && joinedYes.contains("HRV"), "同意后应包含恢复段")

        // 拒绝同意时同步把 recovery 开关置关
        let suiteName = "CoachV1Tests.consent.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }
        XCTAssertTrue(CoachPrivacy.needsHealthConsentPrompt(hasRecoveryData: true, defaults: ud))
        CoachPrivacy.setHealthConsent(.denied, defaults: ud)
        XCTAssertFalse(CoachPrivacy.isHealthConsented(defaults: ud))
        XCTAssertFalse(CoachPrivacy.isEnabled(.recovery, defaults: ud))
        XCTAssertFalse(CoachPrivacy.needsHealthConsentPrompt(hasRecoveryData: true, defaults: ud))
    }

    // MARK: - 6d. xt-card / xt-jump 解析（合法、坏 JSON、表外目标、动作名对不上；数字来自快照）

    func testCardAndJumpParsingAndLocalResolution() {
        let validMsg = """
        你的卧推停在 92.5kg 很久了。
        ```xt-card
        {"type":"lift_trend","exercise":"卧推"}
        ```
        ```xt-card
        {"type":"volume_week"}
        ```
        ```xt-card
        {"type":"diet_today"}
        ```
        ```xt-jump
        ["prep","diet","diet_goal","evil_route","unknown"]
        ```
        """
        let parsed = CoachAction.parseAll(validMsg)
        XCTAssertEqual(parsed.clean, "你的卧推停在 92.5kg 很久了。")
        XCTAssertEqual(parsed.cards, [.liftTrend(exercise: "卧推"), .volumeWeek, .dietToday])
        XCTAssertEqual(parsed.jumps, [.prep, .diet, .dietGoal], "表外跳转目标应被白名单过滤")

        // 坏 JSON 不崩不露代码
        let badMsg = """
        看一下进度：
        ```xt-card
        {not json}
        ```
        ```xt-jump
        not an array
        ```
        """
        let parsedBad = CoachAction.parseAll(badMsg)
        XCTAssertTrue(parsedBad.cards.isEmpty)
        XCTAssertTrue(parsedBad.jumps.isEmpty)
        XCTAssertFalse(parsedBad.clean.contains("xt-card"))
        XCTAssertFalse(parsedBad.clean.contains("xt-jump"))

        // 卡片数字来自快照；动作名对不上返回 nil
        let snap = makeRichSnapshot()
        if case let .liftTrend(ex, _, latest1RMKg, _, points, _, _) = CoachAction.resolveCard(.liftTrend(exercise: "卧推"), snapshot: snap, isChinese: true) {
            XCTAssertEqual(ex, "卧推")
            XCTAssertEqual(latest1RMKg, 85 * (1 + 8.0 / 30.0), accuracy: 0.05)
            XCTAssertEqual(points.count, 2)
        } else {
            XCTFail("应从快照解析出卧推走势卡")
        }
        XCTAssertNil(CoachAction.resolveCard(.liftTrend(exercise: "火星不存在动作"), snapshot: snap), "动作名对不上应不显示卡片")
        XCTAssertNotNil(CoachAction.resolveCard(.volumeWeek, snapshot: snap))
        XCTAssertNotNil(CoachAction.resolveCard(.dietToday, snapshot: snap))
    }

    // MARK: - 6e. 顶部「他正在看」数据胶囊：关掉分享开关的组不出现胶囊

    func testWatchingPillsRespectShareSwitchesAndHealthConsent() {
        let snap = makeRichSnapshot()

        let allPills = CoachAction.watchingPills(
            from: snap,
            enabledGroups: Set(CoachShareGroup.allCases),
            healthConsented: true,
            includeDiet: true,
            isChinese: true
        )
        XCTAssertEqual(allPills.map(\.id), ["today", "diet", "sleep", "volume"])

        var restricted = Set(CoachShareGroup.allCases)
        restricted.remove(.diet)
        restricted.remove(.volume)
        let filtered = CoachAction.watchingPills(
            from: snap,
            enabledGroups: restricted,
            healthConsented: false,
            includeDiet: true,
            isChinese: true
        )
        XCTAssertEqual(filtered.map(\.id), ["today"], "关闭 diet/volume 且未同意健康数据时只剩 today 胶囊")
    }

    // MARK: - 6f. 朗读文本清洗与「念出回答」三档端口判断

    func testSpeechCleaningAndOutputPortRules() {
        let raw = """
        **卧推停滞**是因为容量不够[参考 1]。
        ```xt-card
        {"type":"lift_trend","exercise":"卧推"}
        ```
        ```xt-jump
        ["prep"]
        ```
        详见 [论文链接](https://example.com/study) https://foo.bar/test
        """
        let cleaned = CoachVoice.cleanForSpeech(raw)
        XCTAssertTrue(cleaned.contains("卧推停滞是因为容量不够"))
        XCTAssertFalse(cleaned.contains("xt-card"))
        XCTAssertFalse(cleaned.contains("lift_trend"))
        XCTAssertFalse(cleaned.contains("xt-jump"))
        XCTAssertFalse(cleaned.contains("https://"))
        XCTAssertFalse(cleaned.contains("**"))
        XCTAssertFalse(cleaned.contains("[参考 1]"))

        // 三档朗读策略（假的输出端口）
        XCTAssertFalse(CoachVoice.shouldSpeak(mode: .off, outputPortTypes: [.bluetoothA2DP]))
        XCTAssertFalse(CoachVoice.shouldSpeak(mode: .off, outputPortTypes: [.builtInSpeaker]))
        XCTAssertTrue(CoachVoice.shouldSpeak(mode: .always, outputPortTypes: [.builtInSpeaker]))
        XCTAssertFalse(CoachVoice.shouldSpeak(mode: .headphonesOnly, outputPortTypes: [.builtInSpeaker]))
        XCTAssertTrue(CoachVoice.shouldSpeak(mode: .headphonesOnly, outputPortTypes: [.bluetoothA2DP]))
        XCTAssertTrue(CoachVoice.shouldSpeak(mode: .headphonesOnly, outputPortTypes: [.headphones]))

        // 训练中语音确认指令识别
        XCTAssertTrue(CoachVoice.isVoiceConfirm("记下"))
        XCTAssertTrue(CoachVoice.isVoiceConfirm("好！"))
        XCTAssertFalse(CoachVoice.isVoiceConfirm("不对，改成 85 公斤"))
    }

    // MARK: - 7. 送审版隔离：FeatureFlags.coachChat == false 时首页不出现大队长卡

    func testAppStoreBuildHidesCoachHomeModule() {
        #if !INTERNAL
        XCTAssertFalse(FeatureFlags.coachChat)
        XCTAssertFalse(HomeModule.coach.available, "送审版首页模块不应包含大队长卡")
        let visible = HomeLayout.visible(orderRaw: "", hiddenRaw: "")
        XCTAssertFalse(visible.contains(.coach), "送审版首页可见列表不应包含 .coach")
        #else
        XCTAssertTrue(FeatureFlags.coachChat)
        XCTAssertTrue(HomeModule.coach.available)
        #endif
    }

    // MARK: - 辅助夹具

    private func makeRichSnapshot() -> CoachSnapshot {
        CoachSnapshot(
            today: CoachSnapshot.Today(
                date: "2026-12-21",
                cycleOn: true,
                cycleWeekly: false,
                cycleDayIndex: 1,
                cycleTotalDays: 4,
                cycleStepParts: ["腿"],
                cycleDayLabel: "第2天",
                plannedParts: ["腿"],
                isRestDay: false,
                isCurrentWorkout: false,
                workouts: [
                    CoachSnapshot.LoggedWorkout(
                        parts: ["腿"],
                        exercises: [
                            CoachSnapshot.LoggedExercise(
                                name: "深蹲",
                                displayName: "深蹲",
                                isCardio: false,
                                sets: [SetRow(w: "100", r: "6"), SetRow(w: "100", r: "6")],
                                setup: nil,
                                cardioMinutes: 0,
                                isLb: false,
                                unitSymbol: "kg"
                            )
                        ],
                        moodText: "不错",
                        note: "膝盖无痛"
                    )
                ]
            ),
            recovery: CoachSnapshot.Recovery(
                lastSleepMin: 312,
                avg30SleepMin: 420,
                latestHRV: 45,
                avg30HRV: 55,
                latestRHR: 58,
                avg30RHR: 56,
                todaySteps: 7400
            ),
            volume7d: CoachSnapshot.Volume7d(
                byPart: ["胸": 10, "背": 12, "腿": 6],
                totalSets: 28,
                cardioMinutes: 30,
                trainDays28d: 16,
                streak: 4
            ),
            volumeWeekly: [
                CoachSnapshot.WeeklyVolume(weekStart: "2026-12-07", byPart: ["胸": 8, "腿": 10], totalSets: 18),
                CoachSnapshot.WeeklyVolume(weekStart: "2026-12-14", byPart: ["胸": 8, "腿": 12], totalSets: 20),
            ],
            lifts: [
                CoachSnapshot.LiftTrend(
                    name: "卧推",
                    displayName: "卧推",
                    prKg: 95,
                    lastSets: [SetRow(w: "85", r: "8")],
                    lastDate: "2026-12-18",
                    recentSessions: [CoachSnapshot.RecentSession(date: "2026-12-18", setCount: 4, topSet: SetRow(w: "85", r: "8"))],
                    weeklyBest: [
                        CoachSnapshot.WeeklyBest(weekStart: "2026-12-07", weightKg: 85, reps: 8, estimated1RM: 85 * (1 + 8.0 / 30.0)),
                        CoachSnapshot.WeeklyBest(weekStart: "2026-12-14", weightKg: 85, reps: 8, estimated1RM: 85 * (1 + 8.0 / 30.0)),
                    ],
                    plateCfg: nil,
                    isLb: false,
                    unitSymbol: "kg"
                )
            ],
            body: CoachSnapshot.Body(
                latestKg: 75.4,
                latestDate: "2026-12-21",
                monthDeltaKg: -1.2,
                points30d: [
                    WeightRow(date: "2026-11-25", kg: 76.6),
                    WeightRow(date: "2026-12-08", kg: 75.8),
                    WeightRow(date: "2026-12-21", kg: 75.4),
                ]
            ),
            diet: CoachSnapshot.Diet(
                today: Nutrition(kcal: 1200, protein: 82, fat: 35, carb: 140),
                target: DietDayTarget(tier: .legBack, kcal: 2600, protein: 150, carb: 320, fat: 72, deltaFromRest: 200, isSplitEnabled: true),
                targetBadge: "练腿日 +200",
                avg14d: Nutrition(kcal: 2250, protein: 118, fat: 65, carb: 280),
                avg14dDays: 12,
                proteinPerKg: 1.56
            ),
            plan: CoachSnapshot.Plan(
                cycleOn: true,
                cycleWeekly: false,
                cycleSteps: [["胸"], ["腿"], ["背"], []],
                cycleTemplates: [:],
                prepPlan: PrepPlan()
            ),
            health: CoachSnapshot.HealthInfo(
                activeSupplements: ["肌酸 5g (练后)", "维生素D3 1粒 (早饭后)"],
                takenTodayCount: 1,
                totalActiveCount: 2,
                abnormalLabs: ["维生素D 18ng/mL (↓)"],
                labReportDate: "2026-11-10",
                improvementGoals: ["维生素D → >30 ng/mL"]
            ),
            mood: [CoachSnapshot.MoodItem(day: "2026-12-21", levelLabel: "一般", tags: ["累"])],
            habits: CoachSnapshot.HabitSummary(waterTodayML: 1500, waterGoalML: 2000, waterAvg7dML: 1800, stepsToday: 7400, stepGoal: 10000, sleepGoalMin: 480),
            injury: "右肩前侧推举偶尔不适",
            weightUnit: "kg"
        )
    }
}
