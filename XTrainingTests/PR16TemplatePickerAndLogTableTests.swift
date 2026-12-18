import XCTest
@testable import XTraining

@MainActor
final class PR16TemplatePickerAndLogTableTests: XCTestCase {

    private func makeWeeklyCycle() -> Cycle {
        var c = Cycle(
            on: true,
            steps: [["胸", "手臂"], ["背"], [], ["腿"], ["肩"], [], []],
            start: "2026-12-08"
        )
        c.weekly = true
        c.plans = [
            [
                PrepEx(name: "上斜卧推", sets: 4, reps: "8-12"),
                PrepEx(name: "三头下压", sets: 4, reps: "12"),
            ],
            [
                PrepEx(name: "引体向上", sets: 4, reps: "8-10"),
                PrepEx(name: "杠铃划船", sets: 4, reps: "8-10"),
            ],
            [],
            [
                PrepEx(name: "深蹲", sets: 4, reps: "6-8"),
                PrepEx(name: "罗马尼亚硬拉", sets: 3, reps: "8-10"),
            ],
            [
                PrepEx(name: "推举", sets: 4, reps: "8-10"),
            ],
            [],
            [],
        ]
        return c
    }

    func testOrderedSelectableDayIndicesPutsTodayFirstAndSkipsRestDays() {
        let c = makeWeeklyCycle()
        // 周二(1)是今天 → 应排在最前面，跳过周三(2)/周六(5)/周日(6)休息日
        XCTAssertEqual(c.orderedSelectableDayIndices(scheduledToday: 1), [1, 0, 3, 4])
        // 如果今天恰好是休息日周三(2) → 今天仍排第一，其余训练日紧随
        XCTAssertEqual(c.orderedSelectableDayIndices(scheduledToday: 2), [2, 0, 1, 3, 4])

        let allRest = Cycle(on: true, steps: [[], [], []], start: "2026-12-08")
        XCTAssertEqual(allRest.orderedSelectableDayIndices(scheduledToday: 1), [1, 0, 2])
    }

    func testMatchingPlanDayIndexFindsExactAndSubsetMatchesOrNil() {
        let c = makeWeeklyCycle()
        // 手动选「腿」→ 精确命中周四(3)腿日模板
        XCTAssertEqual(c.matchingPlanDayIndex(for: ["腿"]), 3)
        // 手动选「胸」→ 命中包含胸的周一(0)模板
        XCTAssertEqual(c.matchingPlanDayIndex(for: ["胸"]), 0)
        // 手动选「胸 + 手臂」→ 精确命中周一(0)
        XCTAssertEqual(c.matchingPlanDayIndex(for: ["胸", "手臂"]), 0)
        // 手动选计划里没有模板的「腹肌」→ 返回 nil 回落原逻辑
        XCTAssertNil(c.matchingPlanDayIndex(for: ["腹肌"]))
        // 手动选「背 + 腿」没有同一天包含两者的模板 → 返回 nil
        XCTAssertNil(c.matchingPlanDayIndex(for: ["背", "腿"]))
        XCTAssertNil(c.matchingPlanDayIndex(for: []))
    }

    func testSelectedCycleIndexSupportsBothWeeklyAndRotationWithoutMutatingStart() {
        var c = makeWeeklyCycle()
        XCTAssertEqual(HomeView.selectedCycleIndex(cycle: c, pickedDay: 3, on: "2026-12-08"), 3)
        XCTAssertEqual(HomeView.selectedCycleIndex(cycle: c, pickedDay: nil, on: "2026-12-08"), 1)

        // 按循环模式同样支持临时切天且不修改 start
        c.weekly = nil
        c.start = "2026-12-08"
        XCTAssertEqual(HomeView.selectedCycleIndex(cycle: c, pickedDay: 3, on: "2026-12-08"), 3)
        XCTAssertEqual(HomeView.selectedCycleIndex(cycle: c, pickedDay: nil, on: "2026-12-08"), 0)
        XCTAssertEqual(c.start, "2026-12-08")
    }

    func testResolvedTemplateDayMatchesManualPartsAndFallsBackWhenMissing() {
        let c = makeWeeklyCycle()
        // 未手动改部位，选周四(3) → 返回腿日模板
        let pickedThursday = HomeView.resolvedTemplateDay(cycle: c, cycleOn: true, selectedDayIndex: 3, pickedParts: nil)
        XCTAssertEqual(pickedThursday?.dayIndex, 3)
        XCTAssertEqual(pickedThursday?.plan.map(\.name), ["深蹲", "罗马尼亚硬拉"])

        // 今天是周二(1)背，用户手动改选「腿」→ 自动找到周四(3)腿日模板
        let manualLegs = HomeView.resolvedTemplateDay(cycle: c, cycleOn: true, selectedDayIndex: 1, pickedParts: ["腿"])
        XCTAssertEqual(manualLegs?.dayIndex, 3)
        XCTAssertEqual(manualLegs?.plan.map(\.name), ["深蹲", "罗马尼亚硬拉"])

        // 手动选「腹肌」（计划里无模板）→ 返回 nil，走非模板逻辑
        let manualAbs = HomeView.resolvedTemplateDay(cycle: c, cycleOn: true, selectedDayIndex: 1, pickedParts: ["腹肌"])
        XCTAssertNil(manualAbs)

        // 计划关闭时返回 nil
        XCTAssertNil(HomeView.resolvedTemplateDay(cycle: c, cycleOn: false, selectedDayIndex: 3, pickedParts: nil))
    }

    func testSetRowDoneAndTagRoundTripAndLegacyJSONCompat() throws {
        // 旧 JSON 没有 done / tag 字段也能正常解码
        let legacyJSON = #"{"w":"100","r":"8"}"#
        let legacy = try JSONDecoder().decode(SetRow.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(legacy.w, "100")
        XCTAssertEqual(legacy.r, "8")
        XCTAssertNil(legacy.done)
        XCTAssertNil(legacy.tag)
        XCTAssertFalse(legacy.isDone)

        // 新字段编解码往返一致
        let modern = SetRow(w: "102.5", r: "8", done: true, tag: "W")
        let encoded = try JSONEncoder().encode(modern)
        let decoded = try JSONDecoder().decode(SetRow.self, from: encoded)
        XCTAssertEqual(decoded.w, "102.5")
        XCTAssertEqual(decoded.r, "8")
        XCTAssertEqual(decoded.done, true)
        XCTAssertTrue(decoded.isDone)
        XCTAssertEqual(decoded.tag, "W")
        XCTAssertEqual(decoded.normalizedTag, "W")
    }

    func testSetRowCycleTagAndDisplayLabel() {
        var row = SetRow(w: "60", r: "10")
        XCTAssertNil(row.normalizedTag)
        row.cycleTag()
        XCTAssertEqual(row.normalizedTag, "W")
        row.cycleTag()
        XCTAssertEqual(row.normalizedTag, "D")
        row.cycleTag()
        XCTAssertNil(row.normalizedTag)

        // 第 1 组为 W 热身，后面正式组从 1 开始顺次编号，D 递减组显示 D
        let sets = [
            SetRow(w: "60", r: "10", tag: "W"),
            SetRow(w: "100", r: "8"),
            SetRow(w: "100", r: "8"),
            SetRow(w: "80", r: "10", tag: "D"),
        ]
        XCTAssertEqual(SetRow.displayLabel(at: 0, in: sets), "W")
        XCTAssertEqual(SetRow.displayLabel(at: 1, in: sets), "1")
        XCTAssertEqual(SetRow.displayLabel(at: 2, in: sets), "2")
        XCTAssertEqual(SetRow.displayLabel(at: 3, in: sets), "D")
    }

    func testSetLineViewEquatableDetectsDoneTagAndCurrentChanges() {
        let exID = UUID()
        let baseSet = SetRow(w: "100", r: "8")
        let prevSet = SetRow(w: "100", r: "8")

        func makeRow(set: SetRow, label: String = "1", isCurrent: Bool = false) -> SetLineView {
            SetLineView(
                index: 0,
                set: set,
                prevSet: prevSet,
                prevWeightHint: "100",
                prevRepsHint: "8",
                exID: exID,
                exName: "深蹲",
                exDisplayName: "深蹲",
                exLb: false,
                exUnit: "kg",
                perExerciseUnitEnabled: false,
                allBest: 120,
                plateCfg: nil,
                inputMode: 2,
                activeWeight: false,
                activeReps: false,
                inkW: nil,
                inkR: nil,
                inkTick: 0,
                onWeightChange: { _ in },
                onRepsChange: { _ in },
                onTapWeightCell: {},
                onTapRepsCell: {},
                onDoneCell: {},
                onBumpPlate: { _, _ in },
                onDeleteSet: {},
                setLabel: label,
                isCurrent: isCurrent
            )
        }

        let a = makeRow(set: baseSet, label: "1", isCurrent: false)
        let b = makeRow(set: baseSet, label: "1", isCurrent: false)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, makeRow(set: baseSet, label: "W", isCurrent: false))
        XCTAssertNotEqual(a, makeRow(set: baseSet, label: "1", isCurrent: true))

        var doneSet = baseSet
        doneSet.done = true
        XCTAssertNotEqual(a, makeRow(set: doneSet, label: "1", isCurrent: false))
    }
}
