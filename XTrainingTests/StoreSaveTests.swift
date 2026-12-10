import XCTest
import UIKit
@testable import XTraining

@MainActor
final class StoreSaveTests: XCTestCase {
    private let ud = UserDefaults.standard
    private var savedWorkoutsData: Data?

    override func setUp() {
        super.setUp()
        savedWorkoutsData = ud.data(forKey: "xt.workouts")
        ud.removeObject(forKey: "xt.workouts")
    }

    override func tearDown() {
        if let savedWorkoutsData {
            ud.set(savedWorkoutsData, forKey: "xt.workouts")
        } else {
            ud.removeObject(forKey: "xt.workouts")
        }
        super.tearDown()
    }

    func testRapidFiftyWorkoutMutationsPersistAfterFlush() {
        let store = Store()
        store.workouts = []

        for i in 1...50 {
            let day = String(format: "2026-10-%02d", ((i - 1) % 28) + 1)
            var w = Workout()
            w.id = "rapid-\(i)"
            w.date = day
            w.parts = ["胸"]
            w.createdAt = Double(i) * 1000
            w.exercises = [
                Exercise(
                    name: "杠铃卧推",
                    sets: [SetRow(w: "\(60 + i)", r: "\(8 + (i % 5))")]
                )
            ]
            store.upsert(w)
        }

        // 连续 50 次改动后立即 flushSaves，重新初始化 Store 必须完整读出且数据结构兼容
        store.flushSaves()

        let rawData = ud.data(forKey: "xt.workouts")
        XCTAssertNotNil(rawData, "xt.workouts key 应保持原有 UserDefaults 存储位置")

        let reloaded = Store()
        XCTAssertEqual(reloaded.workouts.count, 50)
        XCTAssertEqual(reloaded.workouts.map(\.id), store.workouts.map(\.id))
        XCTAssertEqual(reloaded.workouts.last?.exercises.first?.sets.first?.w, "110")
        XCTAssertEqual(reloaded.workouts.first?.exercises.first?.sets.first?.w, "61")
    }

    func testSortedAndExerciseNameCachesReflectChangesImmediately() {
        let store = Store()
        store.workouts = []

        var older = Workout()
        older.id = "w-old"
        older.date = "2026-12-01"
        older.parts = ["胸"]
        older.createdAt = 1000
        older.exercises = [Exercise(name: "杠铃卧推", sets: [SetRow(w: "80", r: "8")])]
        store.upsert(older)

        XCTAssertEqual(store.sorted.map(\.id), ["w-old"])
        XCTAssertEqual(store.allExerciseNames, ["杠铃卧推"])

        var newer = Workout()
        newer.id = "w-new"
        newer.date = "2026-12-09"
        newer.parts = ["背"]
        newer.createdAt = 2000
        newer.exercises = [Exercise(name: "高位下拉", sets: [SetRow(w: "60", r: "10")])]
        store.upsert(newer)

        // 修改后缓存必须立刻失效并反映最新排序与动作列表
        XCTAssertEqual(store.sorted.map(\.id), ["w-new", "w-old"])
        XCTAssertEqual(store.allExerciseNames, ["高位下拉", "杠铃卧推"])
        XCTAssertEqual(store.previousSets("杠铃卧推", before: "2026-12-09")?.first?.w, "80")

        var middle = Workout()
        middle.id = "w-mid"
        middle.date = "2026-12-05"
        middle.parts = ["腿"]
        middle.createdAt = 1500
        middle.exercises = [Exercise(name: "深蹲", sets: [SetRow(w: "100", r: "5")])]
        store.upsert(middle)

        XCTAssertEqual(store.sorted.map(\.id), ["w-new", "w-mid", "w-old"])
        XCTAssertEqual(store.allExerciseNames, ["高位下拉", "深蹲", "杠铃卧推"])

        store.delete(newer)
        XCTAssertEqual(store.sorted.map(\.id), ["w-mid", "w-old"])
        XCTAssertEqual(store.allExerciseNames, ["深蹲", "杠铃卧推"])
        store.flushSaves()
    }

    func testDebouncedBackgroundSavePersistsAutomatically() async throws {
        let store = Store()
        store.workouts = []

        var w = Workout()
        w.id = "debounce-auto-1"
        w.date = "2026-12-10"
        w.parts = ["肩"]
        w.exercises = [Exercise(name: "哑铃侧平举", sets: [SetRow(w: "12.5", r: "15")])]
        store.upsert(w)

        // 保持 store 存活并等待超过 0.4s 防抖窗口 + 后台编码落盘（兼容 CI 模拟器调度抖动）
        var reloaded = Store()
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(150))
            reloaded = Store()
            if reloaded.workouts.contains(where: { $0.id == "debounce-auto-1" }) {
                break
            }
        }

        XCTAssertEqual(store.workouts.count, 1)
        XCTAssertEqual(reloaded.workouts.count, 1)
        XCTAssertEqual(reloaded.workouts.first?.id, "debounce-auto-1")
        XCTAssertEqual(reloaded.workouts.first?.exercises.first?.sets.first?.w, "12.5")
    }

    func testImageCacheDownsamplesAndReusesCachedImage() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800))
        let big = renderer.image { ctx in
            UIColor.systemPink.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        }
        guard let data = big.jpegData(compressionQuality: 0.8) else {
            return XCTFail("Expected valid JPEG data")
        }

        let key = "test-img-\(UUID().uuidString)-\(data.count)"
        let first = ImageCache.shared.image(for: data, key: key, maxPixel: 240)
        XCTAssertNotNil(first)
        if let first {
            XCTAssertLessThanOrEqual(max(first.size.width, first.size.height), 240.5)
        }

        let second = ImageCache.shared.image(for: data, key: key, maxPixel: 240)
        XCTAssertTrue(first === second, "二次读取同 key 应直接命中内存缓存")
    }

    func testSetLineViewEquatableDetectsOnlyRowChanges() {
        let exID = UUID()
        let set = SetRow(w: "80", r: "10")
        let prev = SetRow(w: "80", r: "9")

        func makeRow(set: SetRow, activeWeight: Bool = false) -> SetLineView {
            SetLineView(
                index: 0,
                set: set,
                prevSet: prev,
                prevWeightHint: "80",
                prevRepsHint: "9",
                exID: exID,
                exName: "杠铃卧推",
                exDisplayName: "杠铃卧推",
                exLb: false,
                exUnit: "kg",
                perExerciseUnitEnabled: false,
                allBest: 90,
                plateCfg: nil,
                inputMode: 2,
                activeWeight: activeWeight,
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
                onDeleteSet: {}
            )
        }

        let rowA = makeRow(set: set)
        let rowB = makeRow(set: set)
        XCTAssertEqual(rowA, rowB)

        var modifiedSet = set
        modifiedSet.r = "11"
        let rowC = makeRow(set: modifiedSet)
        XCTAssertNotEqual(rowA, rowC)
        XCTAssertNotEqual(rowA, makeRow(set: set, activeWeight: true))
    }

    func testRapidInputAndSortedReadsStaySubFrameBudget() {
        let store = Store()
        store.workouts = (0..<120).map { i in
            var w = Workout()
            w.id = "bench-\(i)"
            w.date = String(format: "2026-%02d-%02d", (i / 28) + 1, (i % 28) + 1)
            w.parts = ["胸"]
            w.createdAt = Double(i) * 1000
            w.exercises = [
                Exercise(name: "杠铃卧推", sets: [SetRow(w: "80", r: "8"), SetRow(w: "85", r: "6")]),
                Exercise(name: "上斜哑铃卧推", sets: [SetRow(w: "30", r: "10")]),
            ]
            return w
        }
        store.flushSaves()

        let start = CFAbsoluteTimeGetCurrent()
        // 模拟记录页连续快速输入 20 次数字 + 每次渲染多次读取 sorted / allExerciseNames
        var w = store.workouts[0]
        for step in 1...20 {
            w.exercises[0].sets[0].w = "\(80 + step)"
            store.upsert(w)
            _ = store.sorted
            _ = store.sorted
            _ = store.allExerciseNames
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        print(String(format: "[PerfBenchmark] 20 rapid edits + 60 cached reads on 120 workouts: %.2f ms", elapsedMs))
        XCTAssertLessThan(elapsedMs, 500, "20 次连续更新在防抖+缓存后应远低于卡顿阈值")
        store.flushSaves()
    }
}
