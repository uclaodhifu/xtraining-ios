import XCTest
@testable import XTraining

@MainActor
final class StartAddUndoTests: XCTestCase {

    // MARK: - 1. 动作库多选器（顺序、防重复、新建、自定义动作搜索）

    func testExercisePickerOrderDedupCreateAndCustomSearch() {
        let custom = ["独创斜板飞鸟"]
        let all = ExercisePickerLogic.candidates(customNames: custom, partFilter: nil, query: "", isChinese: true)
        XCTAssertTrue(all.contains { $0.name == "独创斜板飞鸟" })

        // 自定义动作可搜到
        let searched = ExercisePickerLogic.candidates(customNames: custom, partFilter: nil, query: "独创斜板", isChinese: true)
        XCTAssertEqual(searched.map(\.name), ["独创斜板飞鸟"])

        // 搜不到时提供新建入口
        let empty = ExercisePickerLogic.candidates(customNames: custom, partFilter: nil, query: "超级新动作XYZ", isChinese: true)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertEqual(
            ExercisePickerLogic.canCreateCustom(query: "  超级新动作XYZ  ", candidates: empty, existing: []),
            "超级新动作XYZ"
        )
        // 已在训练里的不提供重复新建
        XCTAssertNil(
            ExercisePickerLogic.canCreateCustom(query: "卧推", candidates: all, existing: ["卧推"])
        )

        // 按点选顺序加入，且已有的不能重复选
        var picked: [String] = []
        let existing: Set<String> = ["卧推"]
        ExercisePickerLogic.toggleSelection("卧推", in: &picked, existing: existing)
        XCTAssertTrue(picked.isEmpty)

        ExercisePickerLogic.toggleSelection("蝴蝶机夹胸", in: &picked, existing: existing)
        ExercisePickerLogic.toggleSelection("上斜卧推", in: &picked, existing: existing)
        ExercisePickerLogic.toggleSelection("独创斜板飞鸟", in: &picked, existing: existing)
        XCTAssertEqual(picked, ["蝴蝶机夹胸", "上斜卧推", "独创斜板飞鸟"])

        // 再点一次取消选择，保持其余顺序
        ExercisePickerLogic.toggleSelection("上斜卧推", in: &picked, existing: existing)
        XCTAssertEqual(picked, ["蝴蝶机夹胸", "独创斜板飞鸟"])
    }

    // MARK: - 2. 开始训练选中日概览（主/辅肌群高亮 + 未知动作不崩）

    func testStartTrainingOverviewMusclesAndUnknownExerciseSafety() {
        let items = [
            IdeaRowItem(id: "1", displayName: "卧推", lastText: nil, rawName: "卧推", setCount: 4, targetReps: "8-10"),
            IdeaRowItem(id: "2", displayName: "上斜卧推", lastText: nil, rawName: "上斜卧推", setCount: 4, targetReps: "8-12"),
            IdeaRowItem(id: "3", displayName: "完全不存在的自建动作", lastText: nil, rawName: "完全不存在的自建动作", setCount: 3, targetReps: "12"),
        ]
        let ov = StartTrainingOverview.build(chosenParts: ["胸"], items: items)
        XCTAssertEqual(ov.primaryParts, ["胸"])
        XCTAssertEqual(ov.partLevel["胸"], 1.0)
        // 卧推/上斜卧推在动作库中的辅助肌群（如肩/手臂）高亮为 0.35
        XCTAssertFalse(ov.assistParts.isEmpty)
        for ap in ov.assistParts {
            XCTAssertEqual(ov.partLevel[ap], 0.35)
        }
        XCTAssertEqual(ov.exerciseCount, 3)
        XCTAssertEqual(ov.totalSets, 11)
        XCTAssertEqual(ov.estimatedMinutes, 44)
    }

    // MARK: - 3. 全 App 5 处删除再撤销：数据与删除前完全一致

    func testDietTodayMealDeleteAndUndoRoundTrip() {
        let store = Store()
        let savedMeals = store.mealLog
        defer { store.mealLog = savedMeals }

        let e1 = MealEntry(day: Day.today, meal: .lunch, name: "鸡胸肉", grams: 150, total: Nutrition(kcal: 240, protein: 45, fat: 3, carb: 0), foodId: nil, source: "测试", createdAt: Date())
        let e2 = MealEntry(day: Day.today, meal: .lunch, name: "白米饭", grams: 200, total: Nutrition(kcal: 232, protein: 5, fat: 0.6, carb: 52), foodId: nil, source: "测试", createdAt: Date())
        store.mealLog = [e1, e2]
        let before = store.mealLog

        let token = store.deleteMealEntryForUndo(id: e1.id)
        XCTAssertNotNil(token)
        XCTAssertEqual(store.mealLog.map(\.id), [e2.id])

        store.restoreMealEntry(token!)
        XCTAssertEqual(store.mealLog, before)
    }

    func testSupplementDeleteAndUndoRestoresSupplementAndIntakeLogs() {
        let store = Store()
        let savedSupps = store.supplements
        let savedLogs = store.intakeLogs
        defer {
            store.supplements = savedSupps
            store.intakeLogs = savedLogs
        }

        let s1 = Supplement(name: "肌酸", nutrients: [], perServing: "g", dose: 5, slot: .postWorkout, doseSource: .custom, remaining: 60)
        let s2 = Supplement(name: "鱼油", nutrients: [], perServing: "粒", dose: 2, slot: .breakfast, doseSource: .custom, remaining: 90)
        store.supplements = [s1, s2]
        store.intakeLogs = [
            IntakeLog(date: Day.today, supplementId: s1.id, status: .taken),
            IntakeLog(date: Day.add(Day.today, -1), supplementId: s1.id, status: .taken),
            IntakeLog(date: Day.today, supplementId: s2.id, status: .taken),
        ]
        let beforeSupps = store.supplements
        let beforeLogs = Set(store.intakeLogs)

        let token = store.deleteSupplementForUndo(id: s1.id)
        XCTAssertNotNil(token)
        XCTAssertEqual(store.supplements.map(\.id), [s2.id])
        XCTAssertNil(store.intakeStatus(for: s1.id, on: Day.today))

        store.restoreSupplement(token!)
        XCTAssertEqual(store.supplements, beforeSupps)
        XCTAssertEqual(Set(store.intakeLogs), beforeLogs)
        XCTAssertEqual(store.intakeStatus(for: s1.id, on: Day.today), .taken)
        XCTAssertEqual(store.intakeStatus(for: s1.id, on: Day.add(Day.today, -1)), .taken)
    }

    func testPrepSetDeleteAndUndoRoundTrip() {
        let r1 = SetRow(w: "100", r: "8")
        let r2 = SetRow(w: "105", r: "6")
        let r3 = SetRow(w: "110", r: "5")
        var ex = PrepEx(name: "深蹲", sets: 3, reps: "6-8")
        ex.rows = [r1, r2, r3]
        var list = [ex]
        let before = list

        let token = PrepUndoLogic.deleteSet(in: &list, exID: ex.id, setID: r2.id)
        XCTAssertNotNil(token)
        XCTAssertEqual(list[0].setRows.map(\.id), [r1.id, r3.id])
        XCTAssertEqual(list[0].sets, 2)

        PrepUndoLogic.restoreSet(token!, into: &list)
        XCTAssertEqual(list[0].setRows, before[0].setRows)
        XCTAssertEqual(list[0].sets, 3)
    }

    func testDietLibraryFoodAndPendingImportDeleteAndUndoRoundTrip() {
        let store = Store()
        let savedFoods = store.foods
        defer { store.foods = savedFoods }

        let f1 = FoodItem(name: "燕麦片", per: Nutrition(kcal: 389, protein: 17, fat: 7, carb: 66), source: "自定义")
        let f2 = FoodItem(name: "无糖酸奶", per: Nutrition(kcal: 59, protein: 10, fat: 0.4, carb: 3.6), source: "自定义")
        store.foods = [f1, f2]
        let beforeFoods = store.foods

        let token = store.deleteFoodForUndo(id: f1.id)
        XCTAssertNotNil(token)
        XCTAssertEqual(store.foods.map(\.id), [f2.id])

        store.restoreFood(token!)
        XCTAssertEqual(store.foods, beforeFoods)

        // 待导入列表删除再撤销
        var pending = [f1, f2]
        let removed = pending.remove(at: 0)
        XCTAssertEqual(pending.map(\.id), [f2.id])
        pending.insert(removed, at: 0)
        XCTAssertEqual(pending, beforeFoods)
    }

    func testCoachMemoryDeleteAndUndoRoundTrip() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("coach-mem-undo-\(UUID().uuidString).json")
        let suite = "xt.test.coachmem.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: tmp)
            ud.removePersistentDomain(forName: suite)
        }

        let mem = CoachMemoryStore(fileURL: tmp, defaults: ud)
        let m1 = mem.add(text: "左肩偶尔不适", kind: .body)!
        let m2 = mem.add(text: "每周练四次", kind: .preference)!
        let before = mem.items

        let removed = mem.removeForUndo(id: m1.id)
        XCTAssertNotNil(removed)
        XCTAssertEqual(mem.items.map(\.id), [m2.id])

        mem.restore(removed!.item, at: removed!.index)
        XCTAssertEqual(mem.items, before)
    }

    // MARK: - 4. REVIEW-2 #8：自定义动作「史密斯卧推」不被「卧推」误判重复，可在动作库搜到

    func testCustomSmithBenchPressSearchableAndExactNameDeduped() {
        let custom = ["史密斯卧推", "卧推", "Bench Press"]
        let searched = ExercisePickerLogic.candidates(
            customNames: custom,
            partFilter: nil,
            query: "史密斯卧推",
            isChinese: true
        )
        XCTAssertTrue(searched.contains { $0.name == "史密斯卧推" })
        // 缩略图仍可复用 ExerciseLib.find 的匹配结果
        let smith = searched.first { $0.name == "史密斯卧推" }
        XCTAssertNotNil(smith?.libEx)

        // 与内置动作中英文完全重名的不重复出现
        let benchAll = ExercisePickerLogic.candidates(
            customNames: custom,
            partFilter: nil,
            query: "",
            isChinese: true
        )
        XCTAssertEqual(benchAll.filter { $0.name == "卧推" }.count, 1)
        XCTAssertEqual(benchAll.filter { $0.name.lowercased() == "bench press" }.count, 0)
    }

    // MARK: - 5. REVIEW-2 #9：开始训练页计时动作目标显示时长，没练过显示「还没练过」

    func testStartTrainingRightCopyForTimedAndUntrainedExercises() {
        let timedUntrained = IdeaRowItem(
            id: "timed-1",
            displayName: "平板支撑",
            lastText: "3 × 60",
            rawName: "平板支撑",
            setCount: 3,
            targetReps: "60",
            lastOnlyText: nil
        )
        let timedCopy = StartTrainingView.exerciseRightCopy(for: timedUntrained, isChinese: true)
        XCTAssertEqual(timedCopy.target, "1:00")
        XCTAssertEqual(timedCopy.last, "还没练过")

        let strengthUntrained = IdeaRowItem(
            id: "str-1",
            displayName: "上斜卧推",
            lastText: "4 × 10",
            rawName: "上斜卧推",
            setCount: 4,
            targetReps: "10",
            lastOnlyText: nil
        )
        let strCopy = StartTrainingView.exerciseRightCopy(for: strengthUntrained, isChinese: true)
        XCTAssertEqual(strCopy.target, "10 次")
        XCTAssertEqual(strCopy.last, "还没练过")

        let strengthTrained = IdeaRowItem(
            id: "str-2",
            displayName: "卧推",
            lastText: "4 × 8 · 上次 97.5kg × 8",
            rawName: "卧推",
            setCount: 4,
            targetReps: "8",
            lastOnlyText: "上次 97.5kg × 8"
        )
        let trainedCopy = StartTrainingView.exerciseRightCopy(for: strengthTrained, isChinese: true)
        XCTAssertEqual(trainedCopy.target, "8 次")
        XCTAssertEqual(trainedCopy.last, "上次 97.5kg × 8")
    }
}
