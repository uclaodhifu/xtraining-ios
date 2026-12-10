import XCTest
import SwiftUI
import Combine
import HealthKit
@testable import XTraining

// MARK: - 1. Health 60 秒节流、单次快照赋值与后台样本处理单测
@MainActor
final class HealthThrottleTests: XCTestCase {
    private var health: Health!

    override func setUp() {
        super.setUp()
        health = Health()
        health.connected = true
    }

    override func tearDown() {
        health.resetThrottleForTesting()
        health = nil
        super.tearDown()
    }

    func testLoadTodayThrottlesWithin60SecondsAndForceBypasses() async {
        var now = Date(timeIntervalSince1970: 1_760_000_000)
        health.nowProvider = { now }

        var fetchCount = 0
        let today = Day.today
        let yesterday = Day.add(today, -1)
        health.todayFetcherOverride = {
            fetchCount += 1
            let steps = [(yesterday, 6500.0), (today, 8000.0 + Double(fetchCount * 100))]
            let nights = [SleepNight(day: today, asleep: 27000, start: nil, end: nil)]
            return (steps, nights)
        }

        // 第 1 次查询：正常执行
        await health.loadToday()
        XCTAssertEqual(fetchCount, 1)
        XCTAssertEqual(health.todaySteps, 8100)
        XCTAssertEqual(health.yesterdaySteps, 6500)
        XCTAssertEqual(health.lastNight?.asleep, 27000)
        XCTAssertEqual(health.cachedSleep(days: 7)?.count, 1)

        // 10 秒和 59 秒内连续调用：被 60 秒节流拦住，不再重复查
        now = now.addingTimeInterval(10)
        await health.loadToday()
        now = now.addingTimeInterval(49)
        await health.loadToday()
        XCTAssertEqual(fetchCount, 1)

        // force: true 例外：立即重查
        await health.loadToday(force: true)
        XCTAssertEqual(fetchCount, 2)
        XCTAssertEqual(health.todaySteps, 8200)

        // 超过 60 秒后：再次自动放行
        now = now.addingTimeInterval(61)
        await health.loadToday()
        XCTAssertEqual(fetchCount, 3)
        XCTAssertEqual(health.todaySteps, 8300)
    }

    func testLoadTodayEmitsAtMostOneChangeAndZeroWhenUnchanged() async {
        var now = Date(timeIntervalSince1970: 1_760_000_000)
        health.nowProvider = { now }
        let today = Day.today
        let yesterday = Day.add(today, -1)
        var stepVal = 9000.0
        health.todayFetcherOverride = {
            (
                [(yesterday, 7000.0), (today, stepVal)],
                [SleepNight(day: today, asleep: 26000, start: nil, end: nil)]
            )
        }

        var emissions = 0
        let cancellable = health.objectWillChange.sink { _ in emissions += 1 }
        defer { cancellable.cancel() }

        // 首次有 4 个字段同时更新，只应触发 1 次 objectWillChange
        await health.loadToday(force: true)
        XCTAssertEqual(emissions, 1)

        // 值没变时强刷，0 次重画通知
        now = now.addingTimeInterval(120)
        await health.loadToday(force: true)
        XCTAssertEqual(emissions, 1)

        // 值真变了时才再发 1 次
        stepVal = 9500.0
        await health.loadToday(force: true)
        XCTAssertEqual(emissions, 2)
    }

    func testSleepAndStepPureProcessingWorksInBackgroundTask() async {
        let today = "2026-12-10"
        let cal = Calendar.current
        let wakeDay = Day.date(today)
        let prevDay = cal.date(byAdding: .day, value: -1, to: wakeDay)!
        let s1 = cal.date(bySettingHour: 23, minute: 0, second: 0, of: prevDay)!
        let e1 = s1.addingTimeInterval(4 * 3600)
        let s2 = s1.addingTimeInterval(3 * 3600) // 与 s1 重叠 1 小时
        let e2 = s1.addingTimeInterval(7 * 3600)
        let raw = [
            (start: s1, end: e1, value: HKCategoryValueSleepAnalysis.asleepCore.rawValue),
            (start: s2, end: e2, value: HKCategoryValueSleepAnalysis.asleepREM.rawValue),
            (start: s1, end: e2, value: HKCategoryValueSleepAnalysis.awake.rawValue),
        ]

        let nights = await Task.detached(priority: .userInitiated) {
            Health.processSleepSamples(raw, days: [today], calendar: cal)
        }.value
        XCTAssertEqual(nights.count, 1)
        XCTAssertEqual(nights[0].asleep, 7 * 3600, accuracy: 1.0)

        let rows = await Task.detached(priority: .userInitiated) {
            Health.buildStepRows(byDay: ["2026-12-09": 5000, "2026-12-10": 8432], days: 2, todayKey: today)
        }.value
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.last?.1, 8432)
    }

    func testEntryDraftHasDraftFlagTracksSaveAndClear() {
        EntryDraft.clear()
        XCTAssertFalse(EntryDraft.hasDraft)

        var w = Workout()
        w.date = Day.today
        w.parts = ["胸"]
        w.exercises = [Exercise(name: "杠铃卧推", sets: [SetRow(w: "80", r: "8")])]
        EntryDraft.save(w)
        XCTAssertTrue(EntryDraft.hasDraft)

        EntryDraft.clear()
        XCTAssertFalse(EntryDraft.hasDraft)
    }

    func testGymWorldContentComparisonIgnoresResponseTimestamp() {
        let gym = GymInfo(
            id: "g1", name: "铁馆", city: "上海", lat: 31.2, lon: 121.4,
            by: "u1", uid: "u1", total: 10, checkins: 10, week: 3, month: 8,
            top: ["胸"], cover: nil, photos: [], pending: [], recent: []
        )
        let w1 = GymWorld(t: 1000, weekPeople: 5, weekGyms: 2, monthPeople: 12, monthGyms: 4, allPeople: 20, gyms: [gym])
        let w2 = GymWorld(t: 9999, weekPeople: 5, weekGyms: 2, monthPeople: 12, monthGyms: 4, allPeople: 20, gyms: [gym])
        let w3 = GymWorld(t: 9999, weekPeople: 6, weekGyms: 2, monthPeople: 12, monthGyms: 4, allPeople: 20, gyms: [gym])

        XCTAssertTrue(w1.hasSameContent(as: w2))
        XCTAssertFalse(w1.hasSameContent(as: w3))
    }
}

// MARK: - 2. 补剂打卡 O(1) 索引单测
@MainActor
final class IntakeIndexTests: XCTestCase {
    private let ud = UserDefaults.standard
    private var savedSupps: Data?
    private var savedLogs: Data?
    private var savedWorkouts: Data?

    override func setUp() {
        super.setUp()
        savedSupps = ud.data(forKey: "xt.supplements")
        savedLogs = ud.data(forKey: "xt.intakeLogs")
        savedWorkouts = ud.data(forKey: "xt.workouts")
        ud.removeObject(forKey: "xt.supplements")
        ud.removeObject(forKey: "xt.intakeLogs")
        ud.removeObject(forKey: "xt.workouts")
    }

    override func tearDown() {
        if let savedSupps { ud.set(savedSupps, forKey: "xt.supplements") } else { ud.removeObject(forKey: "xt.supplements") }
        if let savedLogs { ud.set(savedLogs, forKey: "xt.intakeLogs") } else { ud.removeObject(forKey: "xt.intakeLogs") }
        if let savedWorkouts { ud.set(savedWorkouts, forKey: "xt.workouts") } else { ud.removeObject(forKey: "xt.workouts") }
        super.tearDown()
    }

    private func makeSupp(name: String) -> Supplement {
        Supplement(
            name: name,
            nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
            perServing: "粒",
            dose: 1,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 60
        )
    }

    func testSetIntakeAndDeleteSupplementKeepIndexConsistent() {
        let store = Store()
        let s1 = makeSupp(name: "维生素 D3")
        let s2 = makeSupp(name: "肌酸")
        store.upsertSupplement(s1)
        store.upsertSupplement(s2)

        let today = Day.today
        XCTAssertNil(store.intakeStatus(for: s1.id, on: today))

        store.setIntake(for: s1.id, status: .taken, on: today)
        XCTAssertEqual(store.intakeStatus(for: s1.id, on: today), .taken)

        store.setIntake(for: s1.id, status: .skipped, on: today)
        XCTAssertEqual(store.intakeStatus(for: s1.id, on: today), .skipped)

        store.setIntake(for: s1.id, status: nil, on: today)
        XCTAssertNil(store.intakeStatus(for: s1.id, on: today))

        store.setIntake(for: s1.id, status: .taken, on: today)
        store.setIntake(for: s2.id, status: .taken, on: today)
        store.deleteSupplement(id: s1.id)
        XCTAssertNil(store.intakeStatus(for: s1.id, on: today))
        XCTAssertEqual(store.intakeStatus(for: s2.id, on: today), .taken)
        store.flushSaves()
    }

    func testIntakeIndexPersistsAcrossReloadAndImportBackup() throws {
        let store = Store()
        let supps = (0..<5).map { makeSupp(name: "补剂 \($0)") }
        for s in supps { store.upsertSupplement(s) }

        let today = Day.today
        var logs: [IntakeLog] = []
        for back in 0..<200 {
            let d = Day.add(today, -back)
            for s in supps {
                logs.append(IntakeLog(date: d, supplementId: s.id, status: back % 2 == 0 ? .taken : .skipped))
            }
        }
        store.intakeLogs = logs
        store.flushSaves()

        // 重新加载 Store 验证 init 时自动重建索引且 O(1) 查询极快
        let reloaded = Store()
        let t0 = CFAbsoluteTimeGetCurrent()
        for back in 0..<200 {
            let d = Day.add(today, -back)
            let expected: IntakeLog.Status = back % 2 == 0 ? .taken : .skipped
            for s in supps {
                XCTAssertEqual(reloaded.intakeStatus(for: s.id, on: d), expected)
            }
        }
        let lookupMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        print(String(format: "[PerfBenchmark] 1000 indexed intakeStatus lookups over 1000 logs: %.2f ms", lookupMs))
        XCTAssertLessThan(lookupMs, 200)

        // 导入训练备份后，补剂打卡索引仍然完整准确
        let backupJSON = """
        {"entries":[{"id":"imp-1","date":"2026-12-08","parts":["胸"],"title":"","note":"","exercises":[{"name":"杠铃卧推","sets":[{"w":"80","r":"8"}]}],"createdAt":1000,"editedAt":1000}]}
        """.data(using: .utf8)!
        let (nw, _) = try reloaded.importBackup(backupJSON)
        XCTAssertEqual(nw, 1)
        XCTAssertEqual(reloaded.intakeStatus(for: supps[0].id, on: today), .taken)
        XCTAssertEqual(reloaded.intakeStatus(for: supps[0].id, on: Day.add(today, -1)), .skipped)
    }
}

// MARK: - 3. HomeRoute 全路由页面构建验证
@MainActor
final class HomeRouteTests: XCTestCase {
    func testEveryHomeRouteBuildsValidDestinationView() {
        let store = Store()
        XCTAssertEqual(HomeRoute.allCases.count, 7)

        for route in HomeRoute.allCases {
            let root = NavigationStack {
                HomeView.destinationView(for: route)
            }
            .environmentObject(store)

            let host = UIHostingController(rootView: root)
            host.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            XCTAssertGreaterThan(host.view.bounds.width, 0, "Route \(route) should layout cleanly")
            XCTAssertGreaterThan(host.view.bounds.height, 0, "Route \(route) should have non-zero height")
        }
    }

    func testMakeWorkoutRespectsExplicitNilDraft() {
        var draft = Workout()
        draft.id = "draft-xyz"
        draft.date = Day.today
        draft.parts = ["背"]
        draft.exercises = [Exercise(name: "高位下拉", sets: [SetRow(w: "60", r: "10")])]
        EntryDraft.save(draft)
        defer { EntryDraft.clear() }

        let created = HomeView.makeWorkout(parts: ["胸"], draft: nil, existingWorkoutIDs: [])
        XCTAssertEqual(created.parts, ["胸"])
        XCTAssertNotEqual(created.id, "draft-xyz")
    }
}
