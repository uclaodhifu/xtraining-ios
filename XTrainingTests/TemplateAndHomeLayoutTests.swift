import XCTest
@testable import XTraining

@MainActor
final class TemplateAndHomeLayoutTests: XCTestCase {

    // MARK: - 训练计划（按星期 + 动作模板）

    func testWeekdayIndexMondayIsZero() {
        XCTAssertEqual(Cycle.weekdayIndex("2026-12-14"), 0) // 周一
        XCTAssertEqual(Cycle.weekdayIndex("2026-12-16"), 2) // 周三
        XCTAssertEqual(Cycle.weekdayIndex("2026-12-20"), 6) // 周日
    }

    func testWeeklyCycleIndexFollowsWeekday() {
        var c = Cycle(on: true, steps: Array(repeating: ["胸"], count: 7), start: "2026-01-01")
        c.weekly = true
        XCTAssertEqual(c.index(on: "2026-12-18"), 4) // 周五
        c.weekly = nil
        // 按循环：从 start 数
        XCTAssertEqual(c.index(on: "2026-01-03"), 2)
    }

    func testOldCycleJSONStillDecodes() throws {
        let json = #"{"on":true,"steps":[["胸"],["背"],[]],"start":"2026-12-01"}"#
        let c = try JSONDecoder().decode(Cycle.self, from: Data(json.utf8))
        XCTAssertFalse(c.isWeekly)
        XCTAssertNil(c.plans)
        XCTAssertEqual(c.plan(at: 0), [])
    }

    func testCycleWithPlansRoundTrips() throws {
        var c = Cycle(on: true, steps: [["胸"], []], start: "2026-12-14")
        c.weekly = true
        c.plans = [[PrepEx(name: "上斜卧推", sets: 4, reps: "8-12")], []]
        let d = try JSONEncoder().encode(c)
        let back = try JSONDecoder().decode(Cycle.self, from: d)
        XCTAssertTrue(back.isWeekly)
        XCTAssertEqual(back.plan(at: 0).map(\.name), ["上斜卧推"])
    }

    func testNormalizePlansPadsAndDropsEmpty() {
        var c = Cycle(on: true, steps: [["胸"], ["背"], []], start: "")
        c.plans = [[PrepEx(name: "卧推")]]
        c.normalizePlans()
        XCTAssertEqual(c.plans?.count, 3)
        c.plans = [[], [], [], []]
        c.normalizePlans()
        XCTAssertNil(c.plans)
    }

    func testWorkoutFromTemplateCarriesExercisesAndSets() {
        var bench = PrepEx(name: "上斜卧推", sets: 3, reps: "8-12")
        bench.rows = [SetRow(w: "60", r: ""), SetRow(), SetRow()]
        let empty = PrepEx(name: "  ")
        let w = Cycle.workout(from: [bench, empty], parts: ["胸", "手臂"])
        XCTAssertEqual(w.exercises.count, 1)
        XCTAssertEqual(w.exercises[0].name, "上斜卧推")
        XCTAssertEqual(w.exercises[0].sets.count, 3)
        XCTAssertEqual(w.exercises[0].sets[0].w, "60")
        XCTAssertTrue(w.parts.contains("胸"))
        XCTAssertTrue(w.parts.contains("手臂"))
    }

    func testPlanDetailText() {
        var x = PrepEx(name: "三头下压", sets: 4, reps: "12")
        x.rows = (0..<4).map { _ in SetRow() }
        XCTAssertEqual(Cycle.planDetail(x, isChinese: true), "4 × 12")
    }

    func testEditorBuildWeeklyHasSevenDays() {
        let days = [CycleDay(parts: ["胸"], plan: [PrepEx(name: "卧推")]), CycleDay(parts: ["背"])]
        let c = CycleEditor.build(base: Cycle(on: true), weekly: true, days: days, todayIndex: 0)
        XCTAssertEqual(c.steps.count, 7)
        XCTAssertTrue(c.isWeekly)
        XCTAssertEqual(c.plan(at: 0).map(\.name), ["卧推"])
        XCTAssertEqual(c.steps[6], [])
    }

    func testPickedDayOverridesOnlyInWeeklyMode() {
        var c = Cycle(on: true, steps: Array(repeating: [], count: 7), start: "2026-12-14")
        c.weekly = true
        XCTAssertEqual(HomeView.activeCycleIndex(cycle: c, pickedDay: 3, on: "2026-12-14"), 3)
        XCTAssertEqual(HomeView.activeCycleIndex(cycle: c, pickedDay: nil, on: "2026-12-14"), 0)
        c.weekly = nil
        XCTAssertEqual(HomeView.activeCycleIndex(cycle: c, pickedDay: 3, on: "2026-12-14"), 0)
    }

    // MARK: - 首页模块

    func testDefaultLayoutShowsAllAvailable() {
        let v = HomeLayout.visible(orderRaw: "", hiddenRaw: "")
        XCTAssertEqual(v, HomeModule.defaultOrder.filter(\.available))
    }

    func testHiddenFriendsIsRemoved() {
        let v = HomeLayout.visible(orderRaw: "", hiddenRaw: "friends")
        XCTAssertFalse(v.contains(.friends))
    }

    func testCustomOrderKeptAndUnknownDropped() {
        let o = HomeLayout.order(from: "log,friends,bogus,log,body")
        XCTAssertEqual(Array(o.prefix(3)), [.log, .friends, .body])
        XCTAssertEqual(Set(o), Set(HomeModule.allCases))
        XCTAssertEqual(o.count, HomeModule.allCases.count)
    }

    func testEncodeRoundTrip() {
        let o: [HomeModule] = [.friends, .body, .log]
        XCTAssertEqual(Array(HomeLayout.order(from: HomeLayout.encode(o)).prefix(3)), o)
        XCTAssertEqual(HomeLayout.hidden(from: HomeLayout.encode(Set([HomeModule.race, .friends]))), [.race, .friends])
    }

    func testFriendsCountFallsBackToTwo() {
        XCTAssertEqual(HomeLayout.friendsCount(5), 5)
        XCTAssertEqual(HomeLayout.friendsCount(7), 2)
    }

    func testFriendsFeedRespectsLimit() {
        let people = (0..<6).map { i in GymPerson(uid: "u\(i)", nick: "N\(i)", parts: ["胸"], t: Double(1000 + i)) }
        let gym = GymInfo(id: "g", name: "G", city: "北京", lat: 0, lon: 0, by: "", uid: "", total: 0, checkins: 0, week: 0, month: 0, top: [], cover: nil, photos: [], pending: [], recent: people)
        let world = GymWorld(t: 2000, weekPeople: 0, weekGyms: 0, monthPeople: 0, monthGyms: 0, allPeople: 0, gyms: [gym])
        XCTAssertEqual(FriendsTodayCard.buildRecentPeople(world: world, now: 2000, limit: 5) { _ in false }.count, 5)
        XCTAssertEqual(FriendsTodayCard.buildRecentPeople(world: world, now: 2000) { _ in false }.count, 2)
    }

    func testHomeTopGlobeBallVisibleWhenWeatherMoodEnabled() {
        XCTAssertTrue(FeatureFlags.homeTopWeatherMood)
        XCTAssertTrue(HomeView.showsTopGlobeBall(homeTopWeatherMood: FeatureFlags.homeTopWeatherMood))
        XCTAssertFalse(HomeView.showsTopGlobeBall(homeTopWeatherMood: false))
    }
}
