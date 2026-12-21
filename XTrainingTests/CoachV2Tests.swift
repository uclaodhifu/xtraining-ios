import XCTest
@testable import XTraining

// 大队长第二版（coach-v2）离线单元测试（不依赖网络 / HealthKit）
final class CoachV2Tests: XCTestCase {

    // MARK: - 1. CoachBrief.make：恢复分加权/缺项归一/三色边界、待办开关、要注意的事优先级≤3、6周不涨出确认卡

    func testBriefRecoveryScoreWeightingNormalizationAndColorBoundaries() {
        // 三项全齐且等于均值 → 85 分（绿 ≥75）
        let baseline = CoachSnapshot.Recovery(
            lastSleepMin: 420, avg30SleepMin: 420,
            latestHRV: 55, avg30HRV: 55,
            latestRHR: 56, avg30RHR: 56
        )
        let baseScore = CoachBrief.computeRecoveryScore(baseline)
        XCTAssertEqual(baseScore, 85)
        XCTAssertEqual(CoachBrief.recoveryColorName(for: baseScore), "green")

        // 缺 HRV 与 RHR，仅睡眠（自动按剩余权重重新归一）
        let sleepOnly = CoachSnapshot.Recovery(lastSleepMin: 420, avg30SleepMin: 420)
        XCTAssertEqual(CoachBrief.computeRecoveryScore(sleepOnly), 85)

        // 缺睡眠，仅 HRV + RHR（40/20 归一为 2:1）
        let hrvAndRhr = CoachSnapshot.Recovery(
            latestHRV: 44, avg30HRV: 55,   // ratio=0.80 -> 85 - 0.2*130 = 59
            latestRHR: 56, avg30RHR: 56    // diff=0 -> 85
        )
        let normScore = CoachBrief.computeRecoveryScore(hrvAndRhr)
        // (59 * 40 + 85 * 20) / 60 = 67.67 -> 68（橙 50-74）
        XCTAssertEqual(normScore, 68)
        XCTAssertEqual(CoachBrief.recoveryColorName(for: normScore), "orange")

        // 极差恢复 → <50 红
        let poor = CoachSnapshot.Recovery(
            lastSleepMin: 240, avg30SleepMin: 420,
            latestHRV: 30, avg30HRV: 55,
            latestRHR: 68, avg30RHR: 55
        )
        let poorScore = CoachBrief.computeRecoveryScore(poor)
        XCTAssertNotNil(poorScore)
        XCTAssertLessThan(poorScore ?? 100, 50)
        XCTAssertEqual(CoachBrief.recoveryColorName(for: poorScore), "red")

        // 三色边界精确值检查
        XCTAssertEqual(CoachBrief.recoveryColorName(for: 75), "green")
        XCTAssertEqual(CoachBrief.recoveryColorName(for: 74), "orange")
        XCTAssertEqual(CoachBrief.recoveryColorName(for: 50), "orange")
        XCTAssertEqual(CoachBrief.recoveryColorName(for: 49), "red")
        XCTAssertEqual(CoachBrief.recoveryColorName(for: nil), "none")

        // 三项均缺 → recoveryScore == nil，写「没有睡眠数据」
        let noRecoverySnap = CoachSnapshot(today: CoachSnapshot.Today(date: "2026-12-21"))
        let noRecoveryBrief = CoachBrief.make(snapshot: noRecoverySnap, includeDiet: false, includeHealthLab: false, isChinese: true)
        XCTAssertNil(noRecoveryBrief.recoveryScore)
        XCTAssertEqual(noRecoveryBrief.recoverySubtitle, "没有睡眠数据")
    }

    func testBriefTodosRespectFeatureTogglesAndAlertsPriorityMaxThreeWithPlateauApproval() {
        // 构造周五（已过周四），同时触发全部 5 类提醒：伤病(红)、蛋白未达标(粉)、6周不涨(绿)、低容量(橙)、2天没练(灰)
        let friday = "2026-12-25" // 2026-12-21 为周一，12-25 为周五
        var weeklyBest: [CoachSnapshot.WeeklyBest] = []
        for i in 0..<7 {
            let wk = Day.add("2026-11-09", i * 7)
            weeklyBest.append(CoachSnapshot.WeeklyBest(weekStart: wk, weightKg: 85, reps: 8, estimated1RM: 107.6))
        }
        let benchLift = CoachSnapshot.LiftTrend(
            name: "卧推",
            displayName: "卧推",
            prKg: 85,
            lastSets: [SetRow(w: "85", r: "8")],
            lastDate: "2026-12-20",
            recentSessions: [],
            weeklyBest: weeklyBest,
            plateCfg: nil,
            isLb: false,
            unitSymbol: "kg"
        )

        let snap = CoachSnapshot(
            today: CoachSnapshot.Today(date: friday, plannedParts: ["腿"], isRestDay: false),
            recovery: CoachSnapshot.Recovery(lastSleepMin: 312, avg30SleepMin: 420, latestHRV: 45, avg30HRV: 55),
            volume7d: CoachSnapshot.Volume7d(byPart: ["胸": 6, "背": 12, "腿": 10], totalSets: 28, daysSinceLastWorkout: 3),
            volumeWeekly: [CoachSnapshot.WeeklyVolume(weekStart: "2026-12-21", byPart: ["胸": 6, "背": 12, "腿": 10], totalSets: 28)],
            lifts: [benchLift],
            diet: CoachSnapshot.Diet(
                today: Nutrition(kcal: 900, protein: 42, fat: 25, carb: 100),
                target: DietDayTarget(tier: .legBack, kcal: 2400, protein: 150, carb: 280, fat: 65, deltaFromRest: 0, isSplitEnabled: false),
                targetBadge: nil,
                avg14d: nil,
                avg14dDays: 0,
                proteinPerKg: nil,
                proteinMissedDays7d: 4,
                avgProteinDeficit7d: 35
            ),
            plan: CoachSnapshot.Plan(prepPlan: PrepPlan(days: [
                PrepDay(name: "周四 · 有氧", exercises: [PrepEx(name: "跑步", sets: 1, reps: "30 min")])
            ], next: 0)),
            health: CoachSnapshot.HealthInfo(activeSupplements: ["肌酸 5g"], takenTodayCount: 2, totalActiveCount: 4),
            injury: "右肩推举不适"
        )

        // 1) diet + healthLab 全开 → 3 个待办，且 alerts 按优先级仅取前 3（红、粉、绿）并附带确认卡
        let briefAll = CoachBrief.make(snapshot: snap, includeDiet: true, includeHealthLab: true, isChinese: true)
        XCTAssertEqual(briefAll.todos.map(\.id), ["workout", "protein", "supplements"])
        XCTAssertEqual(briefAll.alerts.count, 3, "要注意的事最多 3 条")
        XCTAssertEqual(briefAll.alerts.map(\.dot), [.red, .pink, .green], "应严格按优先级 1红 > 2粉 > 3绿")
        XCTAssertNotNil(briefAll.generatedApproval, "连续 >=6 周不涨应同时生成确认卡")
        XCTAssertEqual(briefAll.alerts[2].linkedApprovalID, briefAll.generatedApproval?.id)
        XCTAssertTrue(briefAll.alerts[2].text.contains("我想调一下你的计划 ↓"))

        // 2) 关掉 diet 和 healthLab → 只剩训练待办；alerts 中蛋白跳过，顺延取红、绿、橙
        let briefMinimal = CoachBrief.make(snapshot: snap, includeDiet: false, includeHealthLab: false, isChinese: true)
        XCTAssertEqual(briefMinimal.todos.map(\.id), ["workout"])
        XCTAssertEqual(briefMinimal.alerts.count, 3)
        XCTAssertEqual(briefMinimal.alerts.map(\.dot), [.red, .green, .orange])

        // 3) 去掉伤病和饮食，仍能顺延看到绿、橙、灰
        var snapNoInjury = snap
        snapNoInjury.injury = ""
        let briefTail = CoachBrief.make(snapshot: snapNoInjury, includeDiet: false, includeHealthLab: false, isChinese: true)
        XCTAssertEqual(briefTail.alerts.map(\.dot), [.green, .orange, .gray])
    }

    // MARK: - 2. CoachThreadStore：存取往返、超过 600 条删最旧、按天插分隔、发给模型只取最近 20 条且卡片转摘要

    @MainActor
    func testThreadStorePersistenceTrimmingDayDividersAndModelHistoryLimit() {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coach-v2-thread-\(UUID().uuidString)")
        let fileURL = tmpDir.appendingPathComponent("coach-thread.json")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let memURL = tmpDir.appendingPathComponent("coach-memory.json")
        let memStore = CoachMemoryStore(fileURL: memURL)
        let store = CoachThreadStore(fileURL: fileURL, memoryStore: memStore)

        let cal = Calendar(identifier: .gregorian)
        let day1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 8, minute: 0))!
        let day2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9, minute: 0))!

        // 跨两天追加消息 + 晨报 + 确认卡 + 任务卡
        let brief = CoachBrief.make(snapshot: CoachSnapshot(today: CoachSnapshot.Today(date: "2026-12-19")), includeDiet: false, includeHealthLab: false, isChinese: true)
        store.append(.brief(id: UUID(), brief: brief, createdAt: day1), calendar: cal)
        store.append(.user(id: UUID(), text: "第一天消息", createdAt: day1.addingTimeInterval(60)), calendar: cal)
        store.append(.user(id: UUID(), text: "第二天消息", createdAt: day2), calendar: cal)
        let ap = CoachApproval(kind: .setDietGoal, summary: "调蛋白", beforeText: "120g", afterText: "150g", payload: CoachApprovalPayload(protein: 150))
        store.append(.approval(id: UUID(), approval: ap, createdAt: day2.addingTimeInterval(60)), calendar: cal)
        let task = CoachTask(title: "下周 4 天训练计划已排好", subtitle: "周一腿", status: .completed, spec: CoachPlanWeekSpec(days: 4))
        store.append(.task(id: UUID(), task: task, createdAt: day2.addingTimeInterval(120)), calendar: cal)

        let dividerCount = store.items.filter(\.isDayDivider).count
        XCTAssertEqual(dividerCount, 2, "跨两天应自动插入 2 个 dayDivider")

        // 重新从磁盘读取（存取往返）
        let reloaded = CoachThreadStore(fileURL: fileURL, memoryStore: memStore)
        XCTAssertEqual(reloaded.items.count, store.items.count)
        XCTAssertEqual(reloaded.items.filter(\.isDayDivider).count, 2)

        // 发给模型的历史包含晨报、确认卡、任务卡摘要
        let historySummary = reloaded.modelMessages(limit: 20)
        XCTAssertTrue(historySummary.contains { $0.content.contains("[晨报]") })
        XCTAssertTrue(historySummary.contains { $0.content.contains("[确认卡") })
        XCTAssertTrue(historySummary.contains { $0.content.contains("[后台任务]") })

        // 超过 600 条时删最旧的，且 modelMessages 只取最近 20 条
        for i in 0..<620 {
            let ts = day2.addingTimeInterval(Double(i + 300))
            reloaded.append(.user(id: UUID(), text: "msg-\(i)", createdAt: ts), calendar: cal)
        }
        XCTAssertLessThanOrEqual(reloaded.items.count, 600, "超出 600 条应删最旧的")
        let last20 = reloaded.modelMessages(limit: 20)
        XCTAssertEqual(last20.count, 20)
        XCTAssertEqual(last20.first?.content, "msg-600")
        XCTAssertEqual(last20.last?.content, "msg-619")
    }

    // MARK: - 3. edit_template / set_diet_goal：同意前不变、同意后改对、24h 内撤销恢复原样、超 24h 不可撤销

    func testApprovalsEditTemplateAndSetDietGoalAndUndoWindow() {
        var prepPlan = PrepPlan(days: [
            PrepDay(name: "周四 · 有氧", exercises: [PrepEx(name: "跑步", sets: 1, reps: "30 min")])
        ], next: 0)
        let originalPlan = prepPlan
        var dietGoal = DietGoal(kcal: 2200, protein: 120)
        let originalDiet = dietGoal

        // 3a. edit_template
        let tplDraft = CoachApprovalDraft.editTemplate(
            summary: "周四加一节胸",
            days: [CoachTemplateDayEdit(day: "thu", exercises: [
                CoachTemplateExerciseSpec(name: "上斜卧推", sets: 4, reps: "8-10"),
                CoachTemplateExerciseSpec(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
            ])]
        )
        var tplApproval = CoachApprovalEngine.buildApproval(
            from: tplDraft,
            currentPlan: prepPlan,
            currentDietGoal: dietGoal,
            isChinese: true
        )
        XCTAssertTrue(tplApproval.beforeText.contains("跑步"), "改前文字应来自当前模板")
        XCTAssertTrue(tplApproval.afterText.contains("上斜卧推"))

        // 同意前数据完全不变
        XCTAssertEqual(prepPlan, originalPlan)

        // 同意后改对
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(CoachApprovalEngine.approve(&tplApproval, prepPlan: &prepPlan, dietGoal: &dietGoal, allowDiet: true, now: t0))
        XCTAssertEqual(tplApproval.status, .approved)
        XCTAssertEqual(prepPlan.days[0].exercises.map(\.name), ["上斜卧推", "蝴蝶机夹胸"])
        XCTAssertEqual(prepPlan.days[0].exercises[0].sets, 4)

        // 23 小时内撤销 → 恢复原样
        let tWithin24h = t0.addingTimeInterval(23 * 3600)
        XCTAssertTrue(tplApproval.canUndo(now: tWithin24h))
        XCTAssertTrue(CoachApprovalEngine.undo(&tplApproval, prepPlan: &prepPlan, dietGoal: &dietGoal, now: tWithin24h))
        XCTAssertEqual(tplApproval.status, .reverted)
        XCTAssertEqual(prepPlan, originalPlan)

        // 3b. set_diet_goal + 超 24 小时不可撤销
        let dietDraft = CoachApprovalDraft.setDietGoal(summary: "提高蛋白和热量", protein: 150, kcal: 2500)
        var dietApproval = CoachApprovalEngine.buildApproval(
            from: dietDraft,
            currentPlan: prepPlan,
            currentDietGoal: dietGoal,
            isChinese: true
        )
        XCTAssertTrue(dietApproval.beforeText.contains("120g"))
        XCTAssertTrue(dietApproval.afterText.contains("150g"))
        XCTAssertEqual(dietGoal, originalDiet, "同意前饮食目标不应变")

        XCTAssertTrue(CoachApprovalEngine.approve(&dietApproval, prepPlan: &prepPlan, dietGoal: &dietGoal, allowDiet: true, now: t0))
        XCTAssertEqual(dietGoal.protein, 150)
        XCTAssertEqual(dietGoal.kcal, 2500)

        // 超过 24 小时不可撤销
        let tAfter24h = t0.addingTimeInterval(25 * 3600)
        XCTAssertFalse(dietApproval.canUndo(now: tAfter24h))
        XCTAssertFalse(CoachApprovalEngine.undo(&dietApproval, prepPlan: &prepPlan, dietGoal: &dietGoal, now: tAfter24h))
        XCTAssertEqual(dietGoal.protein, 150, "超时撤销失败不应改回数据")
    }

    // MARK: - 4. plan_week：对不上动作库的名字会被去掉；生成确认卡改前改后文字正确

    func testPlanWeekValidatorStripsUnknownExercisesAndBuildsTemplateApproval() {
        let rawJSON = """
        ```json
        {
          "days": [
            {
              "day": "mon",
              "label": "周一腿",
              "exercises": [
                {"name": "深蹲", "sets": 4, "reps": "6-8"},
                {"name": "外星人量子腿举", "sets": 3, "reps": "10"}
              ]
            },
            {
              "day": "tue",
              "label": "周二胸",
              "exercises": [
                {"name": "Bench Press", "sets": 4, "reps": "6-8"},
                {"name": "不存在的神仙夹胸", "sets": 3, "reps": "12"}
              ]
            }
          ]
        }
        ```
        """
        guard let parsed = CoachPlanValidator.parsePlanJSON(rawJSON) else {
            XCTFail("应能解析 plan_week JSON")
            return
        }
        let check = CoachPlanValidator.validateAndFilter(days: parsed)
        XCTAssertEqual(check.invalidNames, ["外星人量子腿举", "不存在的神仙夹胸"])
        XCTAssertEqual(check.validDays.count, 2)
        XCTAssertEqual(check.validDays[0].exercises.map(\.name), ["深蹲"])
        XCTAssertEqual(check.validDays[1].exercises.map(\.name), ["卧推"], "英文 Bench Press 应规范映射到动作库「卧推」")

        // 生成确认卡，改前改后文字正确
        let currentPlan = PrepPlan(days: [
            PrepDay(name: "旧计划 A", exercises: [PrepEx(name: "推举", sets: 3, reps: "8")])
        ])
        let approval = CoachApprovalEngine.makePlanWeekApproval(days: check.validDays, currentPlan: currentPlan, isChinese: true)
        XCTAssertEqual(approval.kind, .editTemplate)
        XCTAssertTrue(approval.beforeText.contains("旧计划 A"))
        XCTAssertTrue(approval.beforeText.contains("推举"))
        XCTAssertTrue(approval.afterText.contains("周一腿"))
        XCTAssertTrue(approval.afterText.contains("深蹲"))
        XCTAssertTrue(approval.afterText.contains("卧推"))
    }

    // MARK: - 5. 记忆：add/update/remove/撤销、xt-used 更新 lastUsedAt、超过 30 条裁剪、开关控制 render、伤病迁移仅一次

    @MainActor
    func testMemoryCRUDUndoTop30SwitchAndInjuryOneTimeMigration() {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("coach-v2-mem-\(UUID().uuidString)")
        let memURL = tmpDir.appendingPathComponent("coach-memory.json")
        let suiteName = "CoachV2Tests.mem.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: tmpDir)
            ud.removePersistentDomain(forName: suiteName)
        }

        // 伤病备注迁移只发生一次，且原键保留不删
        ud.set("右肩前侧推举不适", forKey: CoachContext.injuryKey)
        let store = CoachMemoryStore(fileURL: memURL, defaults: ud)
        XCTAssertTrue(store.migrateInjuryIfNeeded())
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].kind, .body)
        XCTAssertEqual(ud.string(forKey: CoachContext.injuryKey), "右肩前侧推举不适", "原键必须保留不删")

        // 删除后再次调用迁移，不会重复迁移
        _ = store.remove(id: store.items[0].id)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.migrateInjuryIfNeeded(), "伤病备注迁移只应发生一次")
        XCTAssertTrue(store.items.isEmpty)

        // add / update / remove + 撤销
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let addChanges = store.apply(ops: [CoachMemoryOp(op: "add", kind: .diet, text: "喝牛奶胀气，用无乳糖蛋白粉")], now: t0)
        XCTAssertEqual(addChanges.count, 1)
        XCTAssertEqual(store.items.count, 1)
        let addedID = addChanges[0].itemID

        let updChanges = store.apply(ops: [CoachMemoryOp(op: "update", id: addedID.uuidString, kind: .diet, text: "喝牛奶胀气，改喝分离乳清")], now: t0.addingTimeInterval(10))
        XCTAssertEqual(store.items.first?.text, "喝牛奶胀气，改喝分离乳清")
        XCTAssertTrue(store.undo(updChanges[0]))
        XCTAssertEqual(store.items.first?.text, "喝牛奶胀气，用无乳糖蛋白粉")

        let remChanges = store.apply(ops: [CoachMemoryOp(op: "remove", id: addedID.uuidString)], now: t0.addingTimeInterval(20))
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.undo(remChanges[0]))
        XCTAssertEqual(store.items.count, 1)

        // 撤销 add → 删掉
        XCTAssertTrue(store.undo(addChanges[0]))
        XCTAssertTrue(store.items.isEmpty)

        // 写入 35 条记忆，验证 xt-used 更新 lastUsedAt 并仅发送最近用过的 30 条
        for i in 0..<35 {
            _ = store.add(text: "记忆项-\(i)", kind: .preference, now: t0.addingTimeInterval(Double(i)))
        }
        // 把最老的「记忆项-0」通过 xt-used 标为刚刚用过
        let tUsed = t0.addingTimeInterval(1000)
        let used = store.markUsed(names: ["记忆项-0"], now: tUsed)
        XCTAssertEqual(used.count, 1)
        XCTAssertEqual(used[0].lastUsedAt, tUsed)

        let top30 = store.topForPrompt(limit: 30)
        XCTAssertEqual(top30.count, 30)
        XCTAssertEqual(top30.first?.text, "记忆项-0", "刚被 xt-used 用到的记忆应排最前")
        XCTAssertFalse(top30.contains { $0.text == "记忆项-1" }, "超过 30 条时最久未用的应被裁掉")

        // 关掉「记忆」开关后 render 里没有记忆段；打开时有记忆段且排在「今天」之后
        let snap = CoachSnapshot(
            today: CoachSnapshot.Today(date: "2026-12-21", plannedParts: ["腿"]),
            memories: top30.map(\.text)
        )
        var groupsNoMem = Set(CoachShareGroup.allCases)
        groupsNoMem.remove(.memory)
        let renderedOff = CoachSnapshot.render(snap, budget: 8000, enabledGroups: groupsNoMem, healthConsented: true, isChinese: true)
        XCTAssertFalse(renderedOff.contains { $0.0 == "大队长记得" || $0.1.contains("记忆项-0") }, "关掉记忆开关后不应包含记忆段")

        let renderedOn = CoachSnapshot.render(snap, budget: 8000, enabledGroups: Set(CoachShareGroup.allCases), healthConsented: true, isChinese: true)
        XCTAssertTrue(renderedOn.contains { $0.0 == "大队长记得" && $0.1.contains("记忆项-0") })
    }

    // MARK: - 6. 通知规则：饭后提醒两时间点阈值、两天没练跳过休息日、每天最多 2 条裁剪（晨报不算）

    func testNotificationRulesMealThresholdsInactivityRestSkipAndDailyCap() {
        // 饭后提醒：14:00 阈值 35%，20:00 阈值 70%
        XCTAssertTrue(CoachNotifyRules.shouldTriggerMealReminder(hour: 14, todayProtein: 50, targetProtein: 150, includeDiet: true))  // 33.3% < 35%
        XCTAssertFalse(CoachNotifyRules.shouldTriggerMealReminder(hour: 14, todayProtein: 55, targetProtein: 150, includeDiet: true)) // 36.7% >= 35%
        XCTAssertTrue(CoachNotifyRules.shouldTriggerMealReminder(hour: 20, todayProtein: 100, targetProtein: 150, includeDiet: true)) // 66.7% < 70%
        XCTAssertFalse(CoachNotifyRules.shouldTriggerMealReminder(hour: 20, todayProtein: 110, targetProtein: 150, includeDiet: true)) // 73.3% >= 70%
        XCTAssertFalse(CoachNotifyRules.shouldTriggerMealReminder(hour: 14, todayProtein: 0, targetProtein: 150, includeDiet: false))

        // 两天没练跳过休息日
        let today = "2026-12-21"
        let yest = "2026-12-20"
        let twoDaysAgo = "2026-12-19"
        // 前两天都没练且都不是休息日 → 触发
        XCTAssertTrue(CoachNotifyRules.shouldTriggerInactivity(
            today: today,
            workoutDates: ["2026-12-18"],
            restDays: []
        ))
        // 昨天是休息日 → 跳过不触发
        XCTAssertFalse(CoachNotifyRules.shouldTriggerInactivity(
            today: today,
            workoutDates: ["2026-12-18"],
            restDays: [yest]
        ))
        // 前天是休息日 → 跳过不触发
        XCTAssertFalse(CoachNotifyRules.shouldTriggerInactivity(
            today: today,
            workoutDates: ["2026-12-18"],
            restDays: [twoDaysAgo]
        ))
        // 今天本身是休息日 → 跳过不触发
        XCTAssertFalse(CoachNotifyRules.shouldTriggerInactivity(
            today: today,
            workoutDates: ["2026-12-18"],
            restDays: [today]
        ))

        // 每天最多 2 条非晨报通知，晨报不算，多的按优先级裁掉低的
        let candidates = [
            CoachPendingNotification(id: "brief", category: .morningBrief, day: today, title: "晨报", body: "a"),
            CoachPendingNotification(id: "inact", category: .inactivity, day: today, title: "没练", body: "b"),
            CoachPendingNotification(id: "meal", category: .mealReminder, day: today, title: "蛋白", body: "c"),
            CoachPendingNotification(id: "review", category: .weeklyReview, day: today, title: "复盘", body: "d"),
            CoachPendingNotification(id: "ap", category: .approval, day: today, title: "确认", body: "e"),
        ]
        let selected = CoachNotifyRules.selectDailyNotifications(candidates, maxNonBriefPerDay: 2)
        let ids = Set(selected.map(\.id))
        XCTAssertEqual(selected.count, 3, "1 条晨报 + 2 条最高优先级非晨报")
        XCTAssertTrue(ids.contains("brief"), "晨报不占 2 条额度")
        XCTAssertTrue(ids.contains("ap"), "approval 优先级最高应保留")
        XCTAssertTrue(ids.contains("review"), "weeklyReview 次高应保留")
        XCTAssertFalse(ids.contains("meal"), "低优先级 mealReminder 应被裁剪")
        XCTAssertFalse(ids.contains("inact"), "最低优先级 inactivity 应被裁剪")
    }

    // MARK: - 7. 解析：xt-task、xt-memory、xt-used 的正常、坏 JSON、半截流式三种情况

    func testParseTaskMemoryUsedNormalMalformedAndStreamingPartial() {
        // (1) 正常 JSON
        let normal = """
        记下了，这就帮你排下周 4 天计划。
        ```xt-task
        {"type":"plan_week","days":4,"avoid":["wed"]}
        ```
        ```xt-memory
        {"op":"add","kind":"diet","text":"喝牛奶胀气，用无乳糖蛋白粉"}
        ```
        ```xt-used
        ["喝牛奶胀气"]
        ```
        ```xt-action
        {"type":"set_diet_goal","protein":150}
        ```
        """
        let r1 = CoachAction.parseAll(normal, allowDiet: true)
        XCTAssertEqual(r1.clean, "记下了，这就帮你排下周 4 天计划。")
        XCTAssertEqual(r1.tasks.count, 1)
        XCTAssertEqual(r1.tasks[0].days, 4)
        XCTAssertEqual(r1.tasks[0].avoid, ["wed"])
        XCTAssertEqual(r1.memoryOps.count, 1)
        XCTAssertEqual(r1.memoryOps[0].op, "add")
        XCTAssertEqual(r1.memoryOps[0].kind, .diet)
        XCTAssertEqual(r1.memoryOps[0].text, "喝牛奶胀气，用无乳糖蛋白粉")
        XCTAssertEqual(r1.usedMemories, ["喝牛奶胀气"])
        XCTAssertEqual(r1.approvalDrafts.count, 1)

        // (2) 坏 JSON：不崩、不露出代码块
        let malformed = """
        好的收到。
        ```xt-task
        {not valid json
        ```
        ```xt-memory
        {"op":"add", broken
        ```
        ```xt-used
        not an array
        ```
        马上处理。
        """
        let r2 = CoachAction.parseAll(malformed)
        XCTAssertTrue(r2.tasks.isEmpty)
        XCTAssertTrue(r2.memoryOps.isEmpty)
        XCTAssertTrue(r2.usedMemories.isEmpty)
        XCTAssertFalse(r2.clean.contains("xt-task"))
        XCTAssertFalse(r2.clean.contains("xt-memory"))
        XCTAssertFalse(r2.clean.contains("xt-used"))
        XCTAssertFalse(r2.clean.contains("broken"))
        XCTAssertTrue(r2.clean.contains("好的收到"))
        XCTAssertTrue(r2.clean.contains("马上处理"))

        // (3) 流式半截块：不能露出代码块或标签
        let partialBody = """
        正在思考：
        ```xt-memory
        {"op":"add","kind":"diet","text":"喝牛奶
        """
        let r3 = CoachAction.parseAll(partialBody)
        XCTAssertEqual(r3.clean, "正在思考：")
        XCTAssertTrue(r3.memoryOps.isEmpty)

        let partialTag = """
        正在思考：
        ```xt-us
        """
        let r4 = CoachAction.parseAll(partialTag)
        XCTAssertEqual(r4.clean, "正在思考：")
        XCTAssertTrue(r4.usedMemories.isEmpty)
    }
}
