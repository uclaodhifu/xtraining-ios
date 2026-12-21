import XCTest
@testable import XTraining

// 大队长变聪明：45 句口语意图识别与自动预查离线评测集（覆盖方言/口语、错别字、中英混写、简称、跨年日期、上次、多轮延续）
final class CoachIntentTests: XCTestCase {

    private let today = "2026-12-21" // 周一

    private var samplePlan: PrepPlan {
        PrepPlan(days: [
            PrepDay(name: "胸日", exercises: [
                PrepEx(name: "卧推", sets: 4, reps: "6-8"),
                PrepEx(name: "上斜卧推", sets: 3, reps: "8-10"),
                PrepEx(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
            ]),
            PrepDay(name: "腿日", exercises: [
                PrepEx(name: "深蹲", sets: 4, reps: "6-8"),
                PrepEx(name: "罗马尼亚硬拉", sets: 3, reps: "8-10"),
                PrepEx(name: "腿举", sets: 3, reps: "10-12"),
            ]),
            PrepDay(name: "背日", exercises: [
                PrepEx(name: "引体向上", sets: 4, reps: "8"),
                PrepEx(name: "高位下拉", sets: 3, reps: "10-12"),
                PrepEx(name: "坐姿划船", sets: 3, reps: "10-12"),
            ]),
        ], next: 0)
    }

    private func detect(
        _ text: String,
        today: String? = nil,
        previous: CoachIntent? = nil,
        enabledGroups: Set<CoachShareGroup> = Set(CoachShareGroup.allCases),
        allowDiet: Bool = true
    ) -> CoachIntent {
        CoachIntent.detectPure(
            text,
            today: today ?? self.today,
            userExercises: ["卧推", "深蹲", "硬拉", "哈克深蹲"],
            userFoodNames: ["妈妈炒牛肉", "鸡胸肉"],
            builtinFoods: [
                BuiltinFood(id: "f1", name: "牛肉面", alias: ["红烧牛肉面"], en: "Beef Noodles", kcal: 560, protein: 28, fat: 15, carb: 75),
                BuiltinFood(id: "f2", name: "水煮蛋", alias: ["鸡蛋", "煮鸡蛋"], en: "Boiled Egg", kcal: 78, protein: 6.5, fat: 5.3, carb: 0.6),
                BuiltinFood(id: "f3", name: "鸡胸肉", alias: ["鸡胸"], en: "Chicken Breast", kcal: 133, protein: 24.6, fat: 2.5, carb: 0),
                BuiltinFood(id: "f4", name: "乳清蛋白粉", alias: ["蛋白粉"], en: "Whey Protein", kcal: 120, protein: 24, fat: 1.5, carb: 3),
            ],
            prepPlan: samplePlan,
            previous: previous,
            enabledGroups: enabledGroups,
            allowDiet: allowDiet
        )
    }

    // MARK: - 1. 口语 / 方言 / 近期训练回顾（第 1–10 句）

    func testColloquialWorkoutRecallAndProgress() {
        // 1. 上周练了几次腿
        let i1 = detect("上周练了几次腿")
        XCTAssertEqual(i1.dateRange?.from, "2026-12-14")
        XCTAssertEqual(i1.dateRange?.to, "2026-12-20")
        XCTAssertEqual(i1.bodyParts, ["腿"])
        XCTAssertTrue(i1.kinds.contains(.recall))
        XCTAssertTrue(i1.isComplex)
        XCTAssertTrue(i1.queries.contains(.workoutLog(from: "2026-12-14", to: "2026-12-20", exercise: nil)))

        // 2. 卧推咋还不涨
        let i2 = detect("卧推咋还不涨")
        XCTAssertEqual(i2.exercises, ["卧推"])
        XCTAssertTrue(i2.kinds.contains(.progress))
        XCTAssertTrue(i2.isComplex)
        XCTAssertTrue(i2.queries.contains(.exerciseHistory(exercise: "卧推", from: nil, to: nil)))

        // 3. 最近俩月深蹲涨了多少
        let i3 = detect("最近俩月深蹲涨了多少")
        XCTAssertEqual(i3.exercises, ["深蹲"])
        XCTAssertEqual(i3.dateRange?.from, "2026-10-23")
        XCTAssertEqual(i3.dateRange?.to, "2026-12-21")
        XCTAssertTrue(i3.kinds.contains(.progress))
        XCTAssertTrue(i3.queries.contains(.exerciseHistory(exercise: "深蹲", from: "2026-10-23", to: "2026-12-21")))

        // 4. 昨天练了啥
        let i4 = detect("昨天练了啥")
        XCTAssertEqual(i4.dateRange?.from, "2026-12-20")
        XCTAssertEqual(i4.dateRange?.to, "2026-12-20")
        XCTAssertTrue(i4.kinds.contains(.recall))
        XCTAssertTrue(i4.queries.contains(.workoutLog(from: "2026-12-20", to: "2026-12-20", exercise: nil)))

        // 5. 前天练背了吗
        let i5 = detect("前天练背了吗")
        XCTAssertEqual(i5.dateRange?.from, "2026-12-19")
        XCTAssertEqual(i5.bodyParts, ["背"])
        XCTAssertTrue(i5.queries.contains(.workoutLog(from: "2026-12-19", to: "2026-12-19", exercise: nil)))

        // 6. 这周练了几次胸
        let i6 = detect("这周练了几次胸")
        XCTAssertEqual(i6.dateRange?.from, "2026-12-21")
        XCTAssertEqual(i6.dateRange?.to, "2026-12-27")
        XCTAssertEqual(i6.bodyParts, ["胸"])
        XCTAssertTrue(i6.queries.contains(.workoutLog(from: "2026-12-21", to: "2026-12-27", exercise: nil)))

        // 7. 上个月一共练了多少次
        let i7 = detect("上个月一共练了多少次")
        XCTAssertEqual(i7.dateRange?.from, "2026-11-01")
        XCTAssertEqual(i7.dateRange?.to, "2026-11-30")
        XCTAssertTrue(i7.kinds.contains(.recall))
        XCTAssertTrue(i7.queries.contains(.workoutLog(from: "2026-11-01", to: "2026-11-30", exercise: nil)))

        // 8. 过去三周胸有进步吗（部位 + 进步 → 查模板该部位动作 exercise_history）
        let i8 = detect("过去三周胸有进步吗")
        XCTAssertEqual(i8.bodyParts, ["胸"])
        XCTAssertTrue(i8.kinds.contains(.progress))
        XCTAssertEqual(i8.dateRange?.from, "2026-12-01")
        XCTAssertTrue(i8.queries.contains(.exerciseHistory(exercise: "卧推", from: "2026-12-01", to: "2026-12-21")))
        XCTAssertTrue(i8.queries.contains(.exerciseHistory(exercise: "上斜卧推", from: "2026-12-01", to: "2026-12-21")))

        // 9. 最近半年硬拉走势咋样
        let i9 = detect("最近半年硬拉走势咋样")
        XCTAssertEqual(i9.exercises, ["硬拉"])
        XCTAssertEqual(i9.dateRange?.from, "2026-06-25")
        XCTAssertTrue(i9.kinds.contains(.progress))

        // 10. 腿最近有没有退步
        let i10 = detect("腿最近有没有退步")
        XCTAssertEqual(i10.bodyParts, ["腿"])
        XCTAssertTrue(i10.kinds.contains(.progress))
        XCTAssertTrue(i10.queries.contains { if case .exerciseHistory(let ex, _, _) = $0 { return ex == "深蹲" }; return false })
    }

    // MARK: - 2. 错别字、中英混写、简称与口语别名（第 11–20 句）

    func testTyposMixedEnglishAndAbbreviations() {
        // 11. 错别字「握推」
        let i11 = detect("我握推卡在80kg一个月了咋办")
        XCTAssertEqual(i11.exercises, ["卧推"])
        XCTAssertTrue(i11.kinds.contains(.progress))
        XCTAssertTrue(i11.queries.contains { if case .exerciseHistory(let ex, _, _) = $0 { return ex == "卧推" }; return false })

        // 12. 错别字「深屯」
        let i12 = detect("深屯最近多重了")
        XCTAssertEqual(i12.exercises, ["深蹲"])
        XCTAssertTrue(i12.kinds.contains(.progress))

        // 13. 英文混写 bench
        let i13 = detect("最近bench表现怎么样")
        XCTAssertEqual(i13.exercises, ["卧推"])
        XCTAssertTrue(i13.kinds.contains(.progress))

        // 14. 简称 RDL
        let i14 = detect("RDL 上个月做到多重了")
        XCTAssertEqual(i14.exercises, ["罗马尼亚硬拉"])
        XCTAssertEqual(i14.dateRange?.from, "2026-11-01")
        XCTAssertEqual(i14.dateRange?.to, "2026-11-30")

        // 15. 口语别名「倒蹬」→ 腿举
        let i15 = detect("倒蹬最近涨没涨")
        XCTAssertEqual(i15.exercises, ["腿举"])
        XCTAssertTrue(i15.kinds.contains(.progress))

        // 16. 简称「引体」→ 引体向上
        let i16 = detect("引体最近有没有进步")
        XCTAssertEqual(i16.exercises, ["引体向上"])
        XCTAssertTrue(i16.kinds.contains(.progress))

        // 17. 简称 OHP → 推举
        let i17 = detect("OHP 卡在平台期好久了")
        XCTAssertEqual(i17.exercises, ["推举"])
        XCTAssertTrue(i17.kinds.contains(.progress))

        // 18. 简称「分腿蹲」→ 保加利亚分腿蹲
        let i18 = detect("分腿蹲上周做了吗")
        XCTAssertEqual(i18.exercises, ["保加利亚分腿蹲"])
        XCTAssertEqual(i18.dateRange?.from, "2026-12-14")

        // 19. 英文 squat + deadlift 多动作 → 复杂
        let i19 = detect("对比一下 squat 和 deadlift 进步")
        XCTAssertTrue(i19.exercises.contains("深蹲"))
        XCTAssertTrue(i19.exercises.contains("硬拉"))
        XCTAssertTrue(i19.isComplex)
        XCTAssertGreaterThanOrEqual(i19.queries.count, 2)

        // 20. 口语「平板杠铃卧推」不误拆成两个动作
        let i20 = detect("平板杠铃卧推这俩月有涨吗")
        XCTAssertEqual(i20.exercises, ["卧推"])
        XCTAssertTrue(i20.kinds.contains(.progress))
    }

    // MARK: - 3. 饮食查询、食物库与防误判（第 21–28 句）

    func testDietQueriesAndFoodMatching() {
        // 21. 今天吃得咋样（≤7 天 → diet_log）
        let i21 = detect("今天吃得咋样")
        XCTAssertEqual(i21.dateRange?.from, "2026-12-21")
        XCTAssertEqual(i21.dateRange?.to, "2026-12-21")
        XCTAssertTrue(i21.kinds.contains(.diet))
        XCTAssertTrue(i21.queries.contains(.dietLog(from: "2026-12-21", to: "2026-12-21")))

        // 22. 昨天吃了多少蛋白（≤7 天 → diet_log）
        let i22 = detect("昨天吃了多少蛋白")
        XCTAssertEqual(i22.dateRange?.from, "2026-12-20")
        XCTAssertTrue(i22.kinds.contains(.diet))
        XCTAssertTrue(i22.kinds.contains(.recall))
        XCTAssertTrue(i22.queries.contains(.dietLog(from: "2026-12-20", to: "2026-12-20")))

        // 23. 这个月蛋白平均吃够了吗（>7 天 → diet_stats）
        let i23 = detect("这个月蛋白平均吃够了吗")
        XCTAssertEqual(i23.dateRange?.from, "2026-12-01")
        XCTAssertEqual(i23.dateRange?.to, "2026-12-21")
        XCTAssertTrue(i23.kinds.contains(.diet))
        XCTAssertTrue(i23.queries.contains(.dietStats(from: "2026-12-01", to: "2026-12-21")))

        // 24. 上周热量平均超标没（刚好 7 天 → diet_log）
        let i24 = detect("上周热量平均超标没")
        XCTAssertEqual(i24.dateRange?.from, "2026-12-14")
        XCTAssertEqual(i24.dateRange?.to, "2026-12-20")
        XCTAssertTrue(i24.queries.contains(.dietLog(from: "2026-12-14", to: "2026-12-20")))

        // 25. 中午吃了一碗牛肉面两个鸡蛋 → log + food_search
        let i25 = detect("中午吃了一碗牛肉面两个鸡蛋")
        XCTAssertTrue(i25.kinds.contains(.log))
        XCTAssertTrue(i25.kinds.contains(.diet))
        XCTAssertTrue(i25.foods.contains("牛肉面"))
        XCTAssertTrue(i25.queries.contains(.foodSearch(query: "牛肉面", limit: 8)))

        // 26. 鸡胸肉不应误识别为「胸」部位
        let i26 = detect("刚吃了200g鸡胸肉")
        XCTAssertTrue(i26.foods.contains("鸡胸肉"))
        XCTAssertTrue(i26.bodyParts.isEmpty, "鸡胸肉不应误识别成练胸")
        XCTAssertTrue(i26.kinds.contains(.log))
        XCTAssertFalse(i26.isComplex)

        // 27. 鸡腿不应误识别为「腿」部位
        let i27 = detect("晚上吃了两个烤鸡腿")
        XCTAssertTrue(i27.bodyParts.isEmpty, "鸡腿不应误识别成练腿")
        XCTAssertTrue(i27.kinds.contains(.log))

        // 28. 半个月饮食平均蛋白够不够（15 天 > 7 → diet_stats）
        let i28 = detect("半个月饮食平均蛋白够不够")
        XCTAssertEqual(i28.dateRange?.from, "2026-12-07")
        XCTAssertTrue(i28.queries.contains(.dietStats(from: "2026-12-07", to: "2026-12-21")))
    }

    // MARK: - 4. 跨年日期、明确日期、星期与「上次」（第 29–36 句）

    func testCrossYearDatesWeekdaysAndLastSession() {
        // 29. 跨年：今天 2027-01-03 问「12 月 28 号吃了啥」→ 2026-12-28
        let i29 = detect("12 月 28 号吃了啥", today: "2027-01-03")
        XCTAssertEqual(i29.dateRange?.from, "2026-12-28")
        XCTAssertEqual(i29.dateRange?.to, "2026-12-28")
        XCTAssertTrue(i29.queries.contains(.dietLog(from: "2026-12-28", to: "2026-12-28")))

        // 30. 跨年：今天 2027-01-03 问「上个月练了多少次」→ 2026-12-01..2026-12-31
        let i30 = detect("上个月练了多少次", today: "2027-01-03")
        XCTAssertEqual(i30.dateRange?.from, "2026-12-01")
        XCTAssertEqual(i30.dateRange?.to, "2026-12-31")

        // 31. 跨年日期区间：「12月25号到1月2号练了什么」
        let i31 = detect("12月25号到1月2号练了什么", today: "2027-01-03")
        XCTAssertEqual(i31.dateRange?.from, "2026-12-25")
        XCTAssertEqual(i31.dateRange?.to, "2027-01-02")

        // 32. 明确几号（带空格）：「12 月 3 号练了啥」
        let i32 = detect("12 月 3 号练了啥")
        XCTAssertEqual(i32.dateRange?.from, "2026-12-03")
        XCTAssertEqual(i32.dateRange?.to, "2026-12-03")

        // 33. 单独「3 号」（在 2026-12-21 → 2026-12-03）
        let i33 = detect("3 号我卧推推了多重")
        XCTAssertEqual(i33.dateRange?.from, "2026-12-03")
        XCTAssertEqual(i33.exercises, ["卧推"])

        // 34. 单独「周三」（2026-12-21 为周一，周三还没到 → 往前回查上周三 2026-12-16）
        let i34 = detect("周三练了什么")
        XCTAssertEqual(i34.dateRange?.from, "2026-12-16")
        XCTAssertEqual(i34.dateRange?.to, "2026-12-16")

        // 35. 「上周五」→ 2026-12-18
        let i35 = detect("上周五具体吃了啥")
        XCTAssertEqual(i35.dateRange?.from, "2026-12-18")
        XCTAssertEqual(i35.dateRange?.to, "2026-12-18")

        // 36. 「上次」硬拉多重
        let i36 = detect("上次硬拉做到多重")
        XCTAssertEqual(i36.dateRange?.isLastSession, true)
        XCTAssertEqual(i36.exercises, ["硬拉"])
        XCTAssertTrue(i36.queries.contains(.exerciseHistory(exercise: "硬拉", from: nil, to: nil)))
    }

    // MARK: - 5. 计划、动作问诊、闲聊与多轮延续（第 37–45 句）

    func testPlanAdviceChatAndMultiTurnCarryover() {
        // 37. 明天练啥 → plan + template + diet_plan(tomorrow)
        let i37 = detect("明天练啥")
        XCTAssertTrue(i37.kinds.contains(.plan))
        XCTAssertTrue(i37.isTomorrowOrNextWeek)
        XCTAssertTrue(i37.queries.contains(.template))
        XCTAssertTrue(i37.queries.contains(.dietPlan(day: "2026-12-22")))

        // 38. 帮我排一下下周计划
        let i38 = detect("帮我排一下下周四天计划")
        XCTAssertTrue(i38.kinds.contains(.plan))
        XCTAssertTrue(i38.isTomorrowOrNextWeek)
        XCTAssertTrue(i38.isComplex)
        XCTAssertTrue(i38.queries.contains(.template))

        // 39. 膝盖有点疼还能蹲吗 → advice
        let i39 = detect("膝盖有点疼还能蹲吗")
        XCTAssertTrue(i39.kinds.contains(.advice))

        // 40. 右肩卧推时前侧疼怎么办 → advice + 卧推
        let i40 = detect("右肩卧推时前侧疼怎么办")
        XCTAssertTrue(i40.kinds.contains(.advice))
        XCTAssertEqual(i40.exercises, ["卧推"])

        // 41. 纯闲聊 → chat + 非复杂（关闭思考、temperature 0.7）
        let i41 = detect("早安大队长，今天状态不错")
        XCTAssertEqual(i41.kinds, [.chat])
        XCTAssertFalse(i41.isComplex)
        XCTAssertEqual(i41.recommendedTemperature(), 0.7, accuracy: 0.001)
        XCTAssertTrue(i41.queries.isEmpty)

        // 42. 记录训练组 → log + 非复杂 + temperature 0.3
        let i42 = detect("刚练了卧推 80kg 4组8次")
        XCTAssertTrue(i42.kinds.contains(.log))
        XCTAssertEqual(i42.exercises, ["卧推"])
        XCTAssertEqual(i42.recommendedTemperature(), 0.3, accuracy: 0.001)

        // 43. 多轮延续：「卧推最近怎么样」→「那深蹲呢」
        let turn1 = detect("卧推最近怎么样")
        XCTAssertEqual(turn1.exercises, ["卧推"])
        XCTAssertEqual(turn1.dateRange?.label, "最近")
        let turn2 = detect("那深蹲呢", previous: turn1)
        XCTAssertTrue(turn2.carriedOverFromPrevious)
        XCTAssertEqual(turn2.exercises, ["深蹲"], "动作应切换为深蹲")
        XCTAssertEqual(turn2.dateRange, turn1.dateRange, "时间范围应沿用上一轮")
        XCTAssertTrue(turn2.kinds.contains(.progress), "意图应沿用上一轮的 progress")
        XCTAssertTrue(turn2.queries.contains(.exerciseHistory(exercise: "深蹲", from: turn1.dateRange?.from, to: turn1.dateRange?.to)))

        // 44. 多轮延续：换时间沿用动作（「那上个月呢」）
        let turn3 = detect("那上个月呢", previous: turn2)
        XCTAssertTrue(turn3.carriedOverFromPrevious)
        XCTAssertEqual(turn3.exercises, ["深蹲"], "动作应沿用上一轮的深蹲")
        XCTAssertEqual(turn3.dateRange?.from, "2026-11-01")
        XCTAssertEqual(turn3.dateRange?.to, "2026-11-30")

        // 45. 多轮延续：「刚才那个再看看」沿用动作与时间
        let turn4 = detect("刚才那个再看看", previous: turn2)
        XCTAssertTrue(turn4.carriedOverFromPrevious)
        XCTAssertEqual(turn4.exercises, ["深蹲"])
        XCTAssertEqual(turn4.dateRange, turn2.dateRange)
    }
}
