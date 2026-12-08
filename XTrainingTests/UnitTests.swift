import XCTest
@testable import XTraining

@MainActor
final class UnitTests: XCTestCase {
    private let ud = UserDefaults.standard

    override func setUp() {
        super.setUp()
        resetUnitDefaults()
    }

    override func tearDown() {
        resetUnitDefaults()
        super.tearDown()
    }

    private func resetUnitDefaults() {
        ud.removeObject(forKey: WU.key)
        ud.removeObject(forKey: WU.perExerciseKey)
        ud.removeObject(forKey: WU.exerciseUnitsKey)
    }

    func testToggleOffAlwaysUsesGlobalUnitEvenWhenDictionaryHasEntries() {
        WU.setUnit("kg")
        WU.setUnit("lb", for: "上斜卧推")
        WU.perExerciseEnabled = false

        XCTAssertFalse(WU.lb(for: "上斜卧推"))
        XCTAssertFalse(WU.lb(for: "卧推"))
        XCTAssertEqual(WU.symbol(for: "上斜卧推"), "kg")
        XCTAssertFalse(WU.isCustomUnit(for: "上斜卧推"))

        WU.setUnit("lb")
        WU.setUnit("kg", for: "卧推")
        XCTAssertTrue(WU.lb(for: "卧推"))
        XCTAssertTrue(WU.lb(for: "上斜卧推"))
        XCTAssertEqual(WU.symbol(for: "卧推"), "lb")
    }

    func testToggleOnUsesPerExerciseOverrideAndFallsBackToGlobal() {
        WU.setUnit("kg")
        WU.perExerciseEnabled = true
        WU.setUnit("lb", for: "上斜史密斯")

        XCTAssertTrue(WU.lb(for: "上斜史密斯"))
        XCTAssertEqual(WU.symbol(for: "上斜史密斯"), "lb")
        XCTAssertTrue(WU.isCustomUnit(for: "上斜史密斯"))

        XCTAssertFalse(WU.lb(for: "杠铃卧推"))
        XCTAssertEqual(WU.symbol(for: "杠铃卧推"), "kg")
        XCTAssertFalse(WU.isCustomUnit(for: "杠铃卧推"))

        // 关掉开关不删设置，再打开时恢复
        WU.perExerciseEnabled = false
        XCTAssertFalse(WU.lb(for: "上斜史密斯"))
        XCTAssertEqual(WU.customizedExercises, ["上斜史密斯"])

        WU.perExerciseEnabled = true
        XCTAssertTrue(WU.lb(for: "上斜史密斯"))
    }

    func testKgToLbDisplayAndLbInputToKgStoragePrecision() {
        WU.setUnit("kg")
        WU.perExerciseEnabled = true
        WU.setUnit("lb", for: "上斜史密斯")

        // 82.5 kg 在 lb 动作里显示 182
        let disp = WU.displayString(fromStoredKg: "82.5", inLb: WU.lb(for: "上斜史密斯"))
        XCTAssertEqual(disp, "182")

        // 输入 135 lb 存成 61.23 kg
        let stored = WU.storedKgString(fromInput: "135", fromLb: WU.lb(for: "上斜史密斯"))
        XCTAssertEqual(stored, "61.23")
    }

    func testSwitchingExerciseUnitDoesNotMutateStoredKgValues() {
        let store = Store()
        WU.setUnit("kg")
        WU.perExerciseEnabled = true

        var w = Workout()
        w.date = "2026-12-08"
        w.parts = ["胸"]
        w.exercises = [
            Exercise(name: "上斜史密斯", sets: [SetRow(w: "82.5", r: "8")]),
            Exercise(name: "杠铃卧推", sets: [SetRow(w: "100", r: "6")]),
        ]
        store.upsert(w)

        store.setExerciseUnit("lb", for: "上斜史密斯")
        let saved = store.workouts.first { $0.id == w.id }
        XCTAssertEqual(saved?.exercises.first?.sets.first?.w, "82.5")
        XCTAssertEqual(saved?.exercises.last?.sets.first?.w, "100")

        store.setExerciseUnit("kg", for: "上斜史密斯")
        let savedAfter = store.workouts.first { $0.id == w.id }
        XCTAssertEqual(savedAfter?.exercises.first?.sets.first?.w, "82.5")
    }

    func testBodyWeightAlwaysStaysKgRegardlessOfGlobalOrPerExerciseUnit() {
        WU.setUnit("lb")
        WU.perExerciseEnabled = true
        WU.setUnit("lb", for: "体重")

        XCTAssertEqual(WeightTile.unitText, "kg")
        XCTAssertEqual(WeightTile.formattedKg(72.4), "72.4")
        XCTAssertEqual(WeightTile.deltaLabel(lastKg: 72.4, firstKg: 73.0, isChinese: true), "30 天 −0.6")
        XCTAssertEqual(WeightTile.deltaLabel(lastKg: 72.4, firstKg: 73.0, isChinese: false), "30d −0.6")
    }

    func testClearAndRenameExerciseUnitAndCleanLbSetDelta() {
        WU.setUnit("kg")
        WU.perExerciseEnabled = true
        WU.setUnit("lb", for: "上斜史密斯")

        // 145 lb (65.77 kg) vs 135 lb (61.23 kg) 涨跌差应为整数 +10 lb，无尾数
        let cur = SetRow(w: WU.storedKgString(fromInput: "145", fromLb: true), r: "10")
        let prev = SetRow(w: WU.storedKgString(fromInput: "135", fromLb: true), r: "10")
        let delta = setDelta(cur, prev, inLb: WU.lb(for: "上斜史密斯"))
        XCTAssertEqual(delta?.0, "+10 lb")
        XCTAssertEqual(delta?.1, .up)

        // 改名迁移
        WU.renameExercise(from: "上斜史密斯", to: "上斜史密斯卧推")
        XCTAssertFalse(WU.customizedExercises.contains("上斜史密斯"))
        XCTAssertTrue(WU.lb(for: "上斜史密斯卧推"))

        // 恢复默认
        WU.clearUnit(for: "上斜史密斯卧推")
        XCTAssertFalse(WU.lb(for: "上斜史密斯卧推"))
        XCTAssertTrue(WU.customizedExercises.isEmpty)
    }
}
