import XCTest
import SwiftUI
import UIKit
@testable import XTraining

// MARK: - 1. Store.todays 与 lastTrainedByPart 缓存单测（修改训练 + 跨天立即正确）
@MainActor
final class StoreHomeCacheTests: XCTestCase {
    private let ud = UserDefaults.standard
    private var savedWorkouts: Data?

    override func setUp() {
        super.setUp()
        savedWorkouts = ud.data(forKey: "xt.workouts")
        ud.removeObject(forKey: "xt.workouts")
    }

    override func tearDown() {
        if let savedWorkouts {
            ud.set(savedWorkouts, forKey: "xt.workouts")
        } else {
            ud.removeObject(forKey: "xt.workouts")
        }
        super.tearDown()
    }

    private func makeWorkout(id: String, date: String, parts: [String], exercise: String = "杠铃卧推") -> Workout {
        var w = Workout()
        w.id = id
        w.date = date
        w.parts = parts
        w.exercises = [Exercise(name: exercise, sets: [SetRow(w: "80", r: "8")])]
        return w
    }

    func testTodaysAndLastTrainedCacheUpdateOnMutationAndDayRollover() {
        let store = Store()
        var mockToday = "2026-12-11"
        store.todayProvider = { mockToday }

        // 1. 初始为空
        XCTAssertTrue(store.todays.isEmpty)
        XCTAssertTrue(store.lastTrainedByPart.isEmpty)
        XCTAssertNil(store.lastTrained("胸"))

        // 2. 插入昨天腿、今天胸 → 缓存立刻正确
        let legYesterday = makeWorkout(id: "w-leg", date: "2026-12-10", parts: ["腿"], exercise: "深蹲")
        let chestToday = makeWorkout(id: "w-chest", date: "2026-12-11", parts: ["胸"])
        store.upsert(legYesterday)
        store.upsert(chestToday)

        XCTAssertEqual(store.todays.map(\.id), ["w-chest"])
        XCTAssertEqual(store.lastTrained("胸"), "2026-12-11")
        XCTAssertEqual(store.lastTrained("腿"), "2026-12-10")
        XCTAssertNil(store.lastTrained("背"))

        // 3. 同一天新增背、且修改腿的日期到今天 → 缓存因 rev 变化立刻更新
        let backToday = makeWorkout(id: "w-back", date: "2026-12-11", parts: ["背"], exercise: "引体向上")
        store.upsert(backToday)
        XCTAssertEqual(Set(store.todays.map(\.id)), Set(["w-chest", "w-back"]))
        XCTAssertEqual(store.lastTrained("背"), "2026-12-11")

        // 4. 删除今天胸 → todays 与 lastTrained("胸") 立刻反映
        store.delete(chestToday)
        XCTAssertEqual(store.todays.map(\.id), ["w-back"])
        XCTAssertNil(store.lastTrained("胸"))

        // 5. 空动作训练不算 todays
        var emptyW = Workout()
        emptyW.id = "w-empty"
        emptyW.date = "2026-12-11"
        emptyW.parts = ["肩"]
        emptyW.exercises = []
        store.upsert(emptyW)
        XCTAssertEqual(store.todays.map(\.id), ["w-back"])

        // 6. 跨天：模拟系统日期变为次日 2026-12-12（rev 没变，但 day 变了，todays 必须立即失效）
        mockToday = "2026-12-12"
        XCTAssertTrue(store.todays.isEmpty, "跨天后昨天的训练不应继续出现在 todays 缓存里")
        XCTAssertEqual(store.lastTrained("背"), "2026-12-11")

        let shoulderTomorrow = makeWorkout(id: "w-shoulder", date: "2026-12-12", parts: ["肩"], exercise: "推举")
        store.upsert(shoulderTomorrow)
        XCTAssertEqual(store.todays.map(\.id), ["w-shoulder"])
        XCTAssertEqual(store.lastTrained("肩"), "2026-12-12")

        store.flushSaves()
    }

    func testCachedLookupsBenchmarkOverLargeHistory() {
        let store = Store()
        var list: [Workout] = []
        for i in 0..<240 {
            let d = Day.add(Day.today, -i)
            let p = Parts.strength[i % Parts.strength.count]
            list.append(makeWorkout(id: "hist-\(i)", date: d, parts: [p]))
        }
        store.workouts = list

        // 首次预热缓存，随后连续 1000 次读取 todays + 全部位 lastTrained
        _ = store.todays
        _ = store.lastTrainedByPart
        let t0 = CFAbsoluteTimeGetCurrent()
        var total = 0
        for _ in 0..<1000 {
            total += store.todays.count
            for p in Parts.all {
                if store.lastTrained(p) != nil { total += 1 }
            }
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        print(String(format: "[PerfBenchmark] 1000x cached todays + 7-part lastTrained over 240 workouts: %.2f ms (hits=%d)", elapsedMs, total))
        XCTAssertGreaterThan(total, 0)
        XCTAssertLessThan(elapsedMs, 100)
        store.flushSaves()
    }
}

// MARK: - 2. HomeScrollState 翻转不触发 HomeView.body 与 Equatable 子视图单测
@MainActor
final class HomeScrollIsolationTests: XCTestCase {
    func testFlippingHomeScrollStateDoesNotReevaluateHomeViewBody() {
        let store = Store()
        let scroll = HomeScrollState()
        var bodyEvalCount = 0

        let root = HomeView(scrollState: scroll, onBodyEval: {
            bodyEvalCount += 1
        })
        .environmentObject(store)

        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.makeKeyAndVisible()

        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))

        XCTAssertGreaterThan(bodyEvalCount, 0, "首帧应已求值一次 HomeView.body")
        let baseline = bodyEvalCount

        // 连续 20 次模拟滑到底又甩回顶部：同时翻转 isScrolled 与 isScrolling
        for i in 0..<20 {
            let flag = (i % 2 == 0)
            scroll.setScrolled(flag)
            scroll.setScrolling(flag)
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }

        XCTAssertEqual(
            bodyEvalCount,
            baseline,
            "HomeScrollState.isScrolled / isScrolling 翻转时不应触发 HomeView.body 重新求值"
        )
        window.isHidden = true
    }

    func testHomeEquatableSubviewsSkipDiffWhenValuesUnchanged() {
        let b1 = HeroTopBannerView(
            tag: "今天练什么",
            title: "今天练胸",
            subtitle: "胸 3 天前练过",
            buttonTitle: "开始 · 胸",
            restGlass: false,
            isDoneGlass: false,
            onStartTap: {}
        )
        let b2 = HeroTopBannerView(
            tag: "今天练什么",
            title: "今天练胸",
            subtitle: "胸 3 天前练过",
            buttonTitle: "开始 · 胸",
            restGlass: false,
            isDoneGlass: false,
            onStartTap: {}
        )
        let b3 = HeroTopBannerView(
            tag: "今天练什么",
            title: "休息日",
            subtitle: "肌肉在休息时生长",
            buttonTitle: "照常训练",
            restGlass: true,
            isDoneGlass: false,
            onStartTap: {}
        )
        XCTAssertEqual(b1, b2)
        XCTAssertNotEqual(b1, b3)

        let c1 = CycleRowView(steps: [["胸"], ["背"]], activeIndex: 0, isChinese: true, onSelect: { _ in })
        let c2 = CycleRowView(steps: [["胸"], ["背"]], activeIndex: 0, isChinese: true, onSelect: { _ in })
        let c3 = CycleRowView(steps: [["胸"], ["背"]], activeIndex: 1, isChinese: true, onSelect: { _ in })
        XCTAssertEqual(c1, c2)
        XCTAssertNotEqual(c1, c3)

        let i1 = IdeasView(items: [IdeaRowItem(id: "卧推", displayName: "卧推", lastText: "上次 80kg × 8")])
        let i2 = IdeasView(items: [IdeaRowItem(id: "卧推", displayName: "卧推", lastText: "上次 80kg × 8")])
        XCTAssertEqual(i1, i2)

        let p1 = PlanBottomBar(
            trained: false, setCount: 0, isRest: false, isDone: false, cycleOn: false,
            onToggleRest: {}, onFinishWorkout: {}, onKeepTraining: {}, onShowCycle: {}, onShowPrep: {}
        )
        let p2 = PlanBottomBar(
            trained: false, setCount: 0, isRest: false, isDone: false, cycleOn: false,
            onToggleRest: {}, onFinishWorkout: {}, onKeepTraining: {}, onShowCycle: {}, onShowPrep: {}
        )
        XCTAssertEqual(p1, p2)

        let f1 = FlowRow(items: [("胸", "3天"), ("背", "今天")])
        let f2 = FlowRow(items: [("胸", "3天"), ("背", "今天")])
        XCTAssertEqual(f1, f2)
    }

    #if !INTERNAL
    func testReleaseBuildDoesNotIncludeHitchMonitor() {
        XCTAssertNil(NSClassFromString("XTraining.HitchMonitor"), "送审版构建不应包含 HitchMonitor")
    }
    #endif
}
