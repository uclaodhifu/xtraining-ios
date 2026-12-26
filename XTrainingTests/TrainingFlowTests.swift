import XCTest
@testable import XTraining

final class TrainingFlowTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "TrainingFlowTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func ex(_ name: String, _ sets: [SetRow]) -> Exercise { Exercise(name: name, sets: sets) }

    // MARK: 目标重量自动填

    func testNextRepsAddsOneUpToTheTopOfTheRange() {
        XCTAssertEqual(SetTargetPlanner.nextReps(after: "6", high: 8), "7")
        XCTAssertEqual(SetTargetPlanner.nextReps(after: "8", high: 8), "8")
        XCTAssertEqual(SetTargetPlanner.nextReps(after: "12", high: 8), "12", "上次已经超过上限就照上次")
        XCTAssertEqual(SetTargetPlanner.nextReps(after: "10+5", high: 8), "10+5")
        XCTAssertEqual(SetTargetPlanner.nextReps(after: "", high: 8), "")
    }

    func testReferenceKeepsWarmUpAndRaisesTopSetsWhenRangeIsFull() {
        let range = ProgressJudge.repRange(for: "卧推", template: nil)
        let full = "\(range.high)"
        let last = ex("卧推", [
            SetRow(w: "40", r: "8", done: true, tag: "W"),
            SetRow(w: "80", r: full, done: true),
            SetRow(w: "80", r: full, done: true),
        ])
        let recent = [last.sets, last.sets]
        let target = ProgressJudge.nextTarget(history: recent, range: range, name: "卧推", inLb: false)
        let out = SetTargetPlanner.reference(previous: last, recent: recent, range: range, inLb: false)
        XCTAssertEqual(out?.sets[0].w, "40")
        XCTAssertEqual(out?.sets[0].r, "8")
        if case .addWeight = target.kind {
            XCTAssertEqual(out?.sets[1].weight ?? 0, target.weight ?? -1, accuracy: 0.01)
            XCTAssertEqual(out?.sets[1].r, "\(range.low)")
        } else {
            XCTAssertEqual(out?.sets[1].w, "80")
        }
        XCTAssertNil(SetTargetPlanner.reference(previous: nil, recent: [], range: range, inLb: false))
    }

    // MARK: 每个动作自己的休息

    func testRestDefaultsAndRemembering() {
        XCTAssertEqual(RestPrefs.seconds(for: "深蹲", defaults: defaults), 180)
        XCTAssertEqual(RestPrefs.seconds(for: "卧推", defaults: defaults), 180)
        XCTAssertEqual(RestPrefs.seconds(for: "罗马尼亚硬拉", defaults: defaults), 120)
        XCTAssertEqual(RestPrefs.seconds(for: "侧平举", defaults: defaults), 90)

        RestPrefs.remember(150, for: "侧平举", defaults: defaults)
        XCTAssertEqual(RestPrefs.seconds(for: "侧平举", defaults: defaults), 150)
        XCTAssertEqual(RestPrefs.seconds(for: "深蹲", defaults: defaults), 180, "改一个动作不影响别的")

        defaults.set(120, forKey: RestPrefs.modeKey)
        XCTAssertEqual(RestPrefs.seconds(for: "深蹲", defaults: defaults), 120)
        XCTAssertEqual(RestPrefs.seconds(for: "侧平举", defaults: defaults), 150, "单独改过的优先")

        RestPrefs.remember(5, for: "侧平举", defaults: defaults)
        XCTAssertEqual(RestPrefs.seconds(for: "侧平举", defaults: defaults), RestPrefs.minSeconds)
    }

    // MARK: 热身

    func testWarmUpSetsAscendAndStayBelowTarget() {
        let sets = WarmUp.sets(targetKg: 100, name: "深蹲", inLb: false)
        XCTAssertEqual(sets.count, 3)
        XCTAssertTrue(sets.allSatisfy { $0.normalizedTag == "W" && !$0.isDone })
        let w = sets.map(\.weight)
        XCTAssertEqual(w, w.sorted())
        XCTAssertLessThan(w.last ?? 999, 100)
        XCTAssertTrue(WarmUp.sets(targetKg: 0, name: "深蹲", inLb: false).isEmpty)
        XCTAssertLessThan(WarmUp.sets(targetKg: 2.5, name: "深蹲", inLb: false).count, 3, "很轻时不出重复的热身组")
        XCTAssertFalse(WarmUp.canAdd(to: ex("深蹲", [SetRow(w: "100", r: "5", done: true), SetRow()])))
        XCTAssertTrue(WarmUp.canAdd(to: ex("深蹲", [SetRow(), SetRow()])))
    }

    // MARK: 换动作

    func testSwapKeepsDoneSetsOnTheOriginalExercise() {
        let a = ex("深蹲", [SetRow(w: "100", r: "5", done: true), SetRow(), SetRow()])
        var list = [a, ex("罗马尼亚硬拉", [SetRow()])]
        let id = SwapExercise.replace(in: &list, id: a.id, with: "腿举")
        XCTAssertEqual(list.map(\.name), ["深蹲", "腿举", "罗马尼亚硬拉"])
        XCTAssertEqual(list[0].sets.count, 1)
        XCTAssertEqual(list[1].sets.count, 2)
        XCTAssertEqual(list[1].id, id)

        var fresh = [ex("深蹲", [SetRow(), SetRow()])]
        _ = SwapExercise.replace(in: &fresh, id: fresh[0].id, with: "腿举")
        XCTAssertEqual(fresh.map(\.name), ["腿举"])
        XCTAssertNil(SwapExercise.replace(in: &fresh, id: UUID(), with: "深蹲"))
    }

    func testDoNextFirstMovesTheNextUnfinishedExerciseUp() {
        let a = ex("深蹲", [SetRow()])
        var list = [a, ex("腿举", [SetRow(w: "1", r: "1", done: true)]), ex("腿弯举", [SetRow()])]
        let first = SwapExercise.doNextFirst(in: &list, id: a.id)
        XCTAssertEqual(list.map(\.name), ["腿弯举", "深蹲", "腿举"])
        XCTAssertEqual(first, list[0].id)
        XCTAssertNil(SwapExercise.doNextFirst(in: &list, id: list[2].id))
    }

    // MARK: 记录页

    func testChangingWeightCarriesToLaterEqualSets() {
        var e = ex("深蹲", [SetRow(w: "100", r: "5", done: true), SetRow(w: "100", r: "5"), SetRow(w: "100", r: "5"), SetRow(w: "80", r: "8")])
        FocusLogic.setWeight("105", in: &e, at: 1, reference: nil)
        XCTAssertEqual(e.sets.map(\.w), ["100", "105", "105", "80"], "做完的不动，本来就轻的那组也不动")
    }

    func testDropUntouchedOnlyInCheckedMode() {
        let done = ex("深蹲", [SetRow(w: "100", r: "5", done: true), SetRow()])
        let untouched = ex("腿举", [SetRow(), SetRow()])
        let out = FocusLogic.dropUntouched([done, untouched])
        XCTAssertEqual(out.map(\.name), ["深蹲"])
        XCTAssertEqual(out.first?.sets.count, 1)
        XCTAssertEqual(FocusLogic.dropUntouched([untouched]).count, 1, "一组都没打勾的旧式记录原样保留")
    }

    func testRecordLineOnlyWhenHeavierThanEver() {
        XCTAssertNil(FocusLogic.recordLine(weightKg: 100, allBest: 100, lastBest: 95, unit: "kg", inLb: false, isChinese: true))
        XCTAssertNil(FocusLogic.recordLine(weightKg: 100, allBest: nil, lastBest: nil, unit: "kg", inLb: false, isChinese: true))
        XCTAssertNotNil(FocusLogic.recordLine(weightKg: 105, allBest: 100, lastBest: 100, unit: "kg", inLb: false, isChinese: true))
    }

    func testRestCountdownNeverJumps() {
        let end = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(RecCurve.secondsLeft(end: end, now: end.addingTimeInterval(-90)), 90)
        XCTAssertEqual(RecCurve.secondsLeft(end: end, now: end.addingTimeInterval(5)), 0)
        var last = 11
        for i in 0..<100 {
            let s = RecCurve.secondsLeft(end: end, now: end.addingTimeInterval(-10 + Double(i) / 10))
            XCTAssertTrue(s == last || s == last - 1, "一次只跳一秒")
            last = s
        }
        XCTAssertEqual(RecCurve.clock(65), "1:05")
        XCTAssertEqual(RecCurve.spring(0), 0)
        XCTAssertEqual(RecCurve.spring(5), 1, accuracy: 0.001)
    }

    func testOneTapStartOnlyWhenTodayHasAPlan() {
        XCTAssertTrue(HomeView.homeHeroOpensStartPage(hasDraft: false, trained: false, isRestOnly: false, hasPlan: false))
        XCTAssertFalse(HomeView.homeHeroOpensStartPage(hasDraft: false, trained: false, isRestOnly: false, hasPlan: true))
    }

    @MainActor
    func testFocusPageOpensOnlyWithStrengthExercises() {
        XCTAssertTrue(EntryView.opensInList(Workout(), demoScreen: nil))
        var w = Workout()
        w.exercises = [ex("深蹲", [SetRow()])]
        XCTAssertFalse(EntryView.opensInList(w, demoScreen: nil))
        XCTAssertTrue(EntryView.opensInList(w, demoScreen: "log"))
    }

    @MainActor
    func testSavedWorkoutResumesOnlyTodayAndUnfinished() {
        var w = Workout()
        w.date = "2026-12-26"
        w.exercises = [ex("高位下拉", [SetRow(w: "60", r: "10", done: true), SetRow(w: "54", r: "11")])]
        XCTAssertTrue(EntryView.resumesToday(w, today: "2026-12-26"))
        XCTAssertFalse(EntryView.resumesToday(w, today: "2026-12-27"))
        w.exercises[0].sets[1].done = true
        XCTAssertFalse(EntryView.resumesToday(w, today: "2026-12-26"))
        XCTAssertFalse(EntryView.resumesToday(Workout(), today: Day.today))
    }
}
