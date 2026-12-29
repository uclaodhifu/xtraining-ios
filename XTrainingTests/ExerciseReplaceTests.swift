import XCTest
@testable import XTraining

@MainActor
final class ExerciseReplaceTests: XCTestCase {
    private let ud = UserDefaults.standard
    private let keys = ["xt.workouts", "xt.cycle", "xt.liftCharts", "xt.plateCfg", "xt.machineInfo", "xt.prep", "xt.partMap",
                        TimedExercise.key, WU.exerciseUnitsKey, "xt.targets", "xt.logOrder", "xt.cmpEx", "prPinned",
                        "xt.curves", "xt.anchors", CustomExerciseStore.storageKey]
    private var saved: [String: Any?] = [:]
    private var savedPlan = PrepPlan()
    private var savedCustom: [CustomExercise] = []
    private let own = "我的宽把下拉"
    private let lib = "高位下拉"

    override func setUp() async throws {
        saved = Dictionary(uniqueKeysWithValues: keys.map { ($0, ud.object(forKey: $0)) })
        savedPlan = PrepStore.shared.plan
        savedCustom = CustomExerciseStore.all
        for k in ["xt.partMap", TimedExercise.key, WU.exerciseUnitsKey, "xt.targets", "xt.logOrder", "xt.cmpEx", "prPinned"] { ud.removeObject(forKey: k) }
        Parts.custom = [:]
        TimedExercise.custom = [:]
        EntryDraft.clear()
    }

    override func tearDown() async throws {
        for x in CustomExerciseStore.all where !savedCustom.contains(where: { $0.id == x.id }) { CustomExerciseStore.delete(x.id) }
        PrepStore.shared.plan = savedPlan
        for (k, v) in saved { if let v { ud.set(v, forKey: k) } else { ud.removeObject(forKey: k) } }
        Parts.custom = ud.dictionary(forKey: "xt.partMap") as? [String: String] ?? [:]
        TimedExercise.custom = ud.dictionary(forKey: TimedExercise.key) as? [String: Bool] ?? [:]
        EntryDraft.clear()
    }

    private func workout(_ id: String, _ day: String, _ parts: [String], _ xs: [Exercise]) -> Workout {
        var w = Workout()
        w.id = id; w.date = day; w.parts = parts; w.exercises = xs
        return w
    }

    // MARK: 认出自己写的

    func testMineMeansNotInLibrary() {
        XCTAssertTrue(ExerciseReplace.isMine(own))
        XCTAssertFalse(ExerciseReplace.isMine("卧推"))
        XCTAssertFalse(ExerciseReplace.isMine("宽握下拉"), "别名有动画，不算自己写的")
        XCTAssertFalse(ExerciseReplace.isMine("Lat Pulldown"))
        XCTAssertFalse(ExerciseReplace.isMine("跑步"))
        XCTAssertFalse(ExerciseReplace.isMine("  "))
        XCTAssertTrue(ExerciseReplace.lacksArt(own))
    }

    func testMineListCountsSessionsAndIncludesTemplates() {
        let store = Store()
        store.workouts = [
            workout("a", "2026-10-01", ["背"], [Exercise(name: own), Exercise(name: "卧推")]),
            workout("b", "2026-10-03", ["背"], [Exercise(name: own), Exercise(name: "随手推")]),
        ]
        store.cycle.plans = [[PrepEx(name: "只在模板里的怪动作")]]
        PrepStore.shared.plan = PrepPlan()
        let list = ExerciseReplace.mine(in: store).filter { x in !savedCustom.contains { $0.name == x.name } }
        XCTAssertEqual(list.map(\.name), [own, "随手推", "只在模板里的怪动作"])
        XCTAssertEqual(list.map(\.sessions), [2, 1, 0])
    }

    // MARK: 最像的

    func testSuggestionsFindTheObviousOne() {
        XCTAssertEqual(ExerciseReplace.suggestions(for: "夹胸器械", part: "胸").first?.name, "蝴蝶机夹胸")
        XCTAssertFalse(ExerciseReplace.suggestions(for: "夹胸器械", part: "胸").contains { $0.part == "腿" })
        XCTAssertEqual(ExerciseReplace.suggestions(for: "宽把下拉", part: "背").first?.name, "高位下拉")
        XCTAssertTrue(ExerciseReplace.suggestions(for: "Leg Ext Station", part: "腿").contains { $0.name == "腿屈伸" })
        XCTAssertTrue(ExerciseReplace.suggestions(for: "zzqq", part: nil).isEmpty)
    }

    // MARK: 改名

    func testRenameKeepsSetsAndInkAndFixesPart() throws {
        var x = Exercise(name: "随手推", sets: [SetRow(w: "60", r: "8", done: true)])
        x.sets[0].inkW = "ink-w"; x.inkName = "ink-name"; x.setup = "座椅 4"
        let w = workout("a", "2026-10-01", ["背"], [x])
        let r = try XCTUnwrap(ExerciseReplace.rename(w, from: " 随手推 ", to: "器械推胸", oldPart: "背", newPart: "胸"))
        XCTAssertEqual(r.exercises.map(\.name), ["器械推胸"])
        XCTAssertEqual(r.exercises[0].id, x.id)
        XCTAssertEqual(r.exercises[0].sets, x.sets)
        XCTAssertEqual(r.exercises[0].setup, "座椅 4")
        XCTAssertNil(r.exercises[0].inkName, "旧名字的笔迹要去掉，不然还显示旧名字")
        XCTAssertEqual(r.parts, ["胸"])
        XCTAssertNil(ExerciseReplace.rename(w, from: "别的", to: "卧推", oldPart: nil, newPart: "胸"))
    }

    func testRenameKeepsOldPartWhenOthersStillTrainIt() {
        let w = workout("a", "2026-10-01", ["背"], [Exercise(name: "随手推"), Exercise(name: "杠铃划船")])
        XCTAssertEqual(ExerciseReplace.rename(w, from: "随手推", to: "卧推", oldPart: "背", newPart: "胸")?.parts, ["胸", "背"])
    }

    func testRenameMergesWhenBothInSameWorkout() {
        let w = workout("a", "2026-10-01", ["背"], [
            Exercise(name: lib, sets: [SetRow(w: "50", r: "10")]),
            Exercise(name: "杠铃划船"),
            Exercise(name: own, sets: [SetRow(w: "60", r: "8"), SetRow(w: "60", r: "7")]),
        ])
        let r = ExerciseReplace.rename(w, from: own, to: lib, oldPart: "背", newPart: "背")
        XCTAssertEqual(r?.exercises.map(\.name), [lib, "杠铃划船"])
        XCTAssertEqual(r?.exercises[0].sets.map(\.w), ["50", "60", "60"])
    }

    func testRenameTemplateMergesAndListsDedupe() {
        var a = PrepEx(name: lib, sets: 3), b = PrepEx(name: own, sets: 2)
        a.rows = nil; b.rows = [SetRow(w: "60"), SetRow(w: "60")]
        let day = ExerciseReplace.rename([a, b], from: own, to: lib)
        XCTAssertEqual(day.map(\.name), [lib])
        XCTAssertEqual(day[0].sets, 5)
        XCTAssertEqual(day[0].rows?.count, 5)
        XCTAssertEqual(ExerciseReplace.rename([own, "卧推", lib], from: own, to: lib), [lib, "卧推"])
        XCTAssertEqual(ExerciseReplace.rename([own: 1, "卧推": 2], from: own, to: lib), [lib: 1, "卧推": 2])
        XCTAssertEqual(ExerciseReplace.rename([own: 1, lib: 2], from: own, to: lib), [lib: 2], "新名字自己有的留着")
    }

    // MARK: 整个换掉 + 撤销

    func testRunMovesEverythingAndUndoPutsItBack() throws {
        let store = Store()
        store.workouts = [
            workout("a", "2026-10-01", ["背"], [Exercise(name: own, sets: [SetRow(w: "60", r: "10", done: true)])]),
            workout("b", "2026-10-03", ["胸"], [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8", done: true)])]),
        ]
        store.cycle.plans = [[PrepEx(name: own, sets: 3)], []]
        var plan = PrepPlan(); plan.days = [PrepDay(name: "A", exercises: [PrepEx(name: own)])]
        PrepStore.shared.plan = plan
        store.liftCharts = ["背": [own]]
        store.machineInfo = [own: MachineInfo(name: "下拉机", date: Date())]
        Parts.setCustom(own, "背")
        WU.setUnit("lb", for: own)
        ud.set(try JSONEncoder().encode([own: 80.0]), forKey: "xt.targets")
        ud.set(try JSONEncoder().encode(["背": [own, "引体向上"]]), forKey: "xt.logOrder")
        ud.set("|\(own)|卧推", forKey: "xt.cmpEx")
        ud.set(own, forKey: "prPinned")
        try CustomExerciseStore.save(CustomExercise(name: own, part: "背"), video: nil, cover: UIImage(systemName: "circle"))
        let mine = try XCTUnwrap(CustomExerciseStore.find(own))
        var draft = workout("draft", Day.today, ["背"], [Exercise(name: own, sets: [SetRow(w: "65", r: "9", done: true)])])
        draft.createdAt = 1
        EntryDraft.save(draft)

        let r = ExerciseReplace.run(store: store, from: own, to: lib)

        XCTAssertEqual(store.workouts[0].exercises[0].name, lib)
        XCTAssertEqual(store.workouts[0].exercises[0].sets[0].w, "60")
        XCTAssertGreaterThan(store.workouts[0].editedAt, 0, "iCloud 合并要认改过的这份")
        XCTAssertEqual(store.workouts[1].editedAt, 0, "没练这个动作的那次不动")
        XCTAssertEqual(store.cycle.plans?[0].first?.name, lib)
        XCTAssertEqual(PrepStore.shared.plan.days[0].exercises[0].name, lib)
        XCTAssertEqual(store.liftCharts["背"], [lib])
        XCTAssertNotNil(store.machineInfo[lib])
        XCTAssertNil(store.machineInfo[own])
        XCTAssertNil(Parts.custom[own])
        XCTAssertEqual(WU.exerciseUnits[lib], "lb")
        XCTAssertNil(WU.exerciseUnits[own])
        XCTAssertEqual(try JSONDecoder().decode([String: Double].self, from: XCTUnwrap(ud.data(forKey: "xt.targets"))), [lib: 80])
        XCTAssertEqual(try JSONDecoder().decode([String: [String]].self, from: XCTUnwrap(ud.data(forKey: "xt.logOrder"))), ["背": [lib, "引体向上"]])
        XCTAssertEqual(ud.string(forKey: "xt.cmpEx"), "|\(lib)|卧推")
        XCTAssertEqual(ud.string(forKey: "prPinned"), lib)
        XCTAssertNil(CustomExerciseStore.find(own))
        XCTAssertEqual(EntryDraft.load()?.exercises.first?.name, lib)
        XCTAssertEqual(store.previousSets(lib, before: "2026-10-02")?.first?.r, "10")

        r.undo()

        XCTAssertEqual(store.workouts[0].exercises[0].name, own)
        XCTAssertEqual(store.cycle.plans?[0].first?.name, own)
        XCTAssertEqual(PrepStore.shared.plan.days[0].exercises[0].name, own)
        XCTAssertEqual(store.liftCharts["背"], [own])
        XCTAssertNotNil(store.machineInfo[own])
        XCTAssertEqual(Parts.custom[own], "背")
        XCTAssertEqual(WU.exerciseUnits, [own: "lb"])
        XCTAssertEqual(ud.string(forKey: "prPinned"), own)
        XCTAssertEqual(CustomExerciseStore.find(own)?.id, mine.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CustomExerciseStore.coverFile(mine.id).path), "撤销后封面还在")
        XCTAssertEqual(EntryDraft.load()?.exercises.first?.name, own)
    }

    func testTimedOwnExerciseStaysTimed() {
        let store = Store()
        store.workouts = [workout("a", "2026-10-01", ["腹肌"], [Exercise(name: "随手撑住", sets: [SetRow(w: "", r: "60", done: true)])])]
        TimedExercise.setCustom("随手撑住", true)
        _ = ExerciseReplace.run(store: store, from: "随手撑住", to: "死虫式")
        XCTAssertTrue(TimedExercise.isTimed("死虫式"), "记的是秒数，不能变成次数")
    }

    func testRestoreLiveKeepsSetsLoggedAfterwards() {
        let old = workout("a", Day.today, ["背"], [Exercise(name: own, sets: [SetRow(w: "60", r: "10", done: true), SetRow()])])
        var now = ExerciseReplace.rename(old, from: own, to: lib, oldPart: "背", newPart: "背")!
        now.exercises[0].sets[1] = SetRow(w: "60", r: "9", done: true)
        let back = ExerciseReplace.restore(now, to: old)
        XCTAssertEqual(back.exercises[0].name, own)
        XCTAssertEqual(back.exercises[0].sets.map(\.r), ["10", "9"])
    }
}
