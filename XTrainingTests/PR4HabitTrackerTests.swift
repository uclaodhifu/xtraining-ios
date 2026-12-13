import XCTest
@testable import XTraining

final class PR4HabitTrackerTests: XCTestCase {
    @MainActor
    func testWaterLoggingAccumulatesRemembersLastAndWritesBack() async {
        let suite = UserDefaults(suiteName: "xt.test.habit.\(UUID().uuidString)")!
        let store = HabitStore(defaults: suite)
        let exp = expectation(description: "HealthKit water writeback")
        var writtenAmount: Double = 0
        store.onWriteWaterToHealth = { ml in
            writtenAmount = ml
            exp.fulfill()
        }

        XCTAssertEqual(store.todayWaterML(day: "2026-12-13"), 0)
        XCTAssertEqual(store.lastWaterML, 500)

        let hit1 = store.addWater(ml: 1500, day: "2026-12-13")
        XCTAssertFalse(hit1)
        XCTAssertEqual(store.todayWaterML(day: "2026-12-13"), 1500)
        XCTAssertEqual(store.lastWaterML, 1500)
        await fulfillment(of: [exp], timeout: 2.0)
        XCTAssertEqual(writtenAmount, 1500)

        store.onWriteWaterToHealth = { _ in }
        let hit2 = store.addWater(ml: 500, day: "2026-12-13")
        XCTAssertTrue(hit2, "Reaching 2000ml should report justCompleted = true")
        XCTAssertEqual(store.todayWaterML(day: "2026-12-13"), 2000)
        XCTAssertEqual(store.lastWaterML, 500)
    }

    @MainActor
    func testHabitOrderHiddenPersistenceAndWatchAutoHide() {
        let suite = UserDefaults(suiteName: "xt.test.habit.order.\(UUID().uuidString)")!
        let store = HabitStore(defaults: suite)
        let health = Health()

        // 无手表数据时，restingHR / vo2Max / bedtime 自动隐藏
        let visibleNoWatch = store.visibleKinds(health: health)
        XCTAssertFalse(visibleNoWatch.contains(.restingHR))
        XCTAssertFalse(visibleNoWatch.contains(.vo2Max))
        XCTAssertFalse(visibleNoWatch.contains(.bedtime))
        XCTAssertTrue(visibleNoWatch.contains(.steps))
        XCTAssertTrue(visibleNoWatch.contains(.water))

        // 手动隐藏 steps 并调整顺序后重新读取仍生效
        store.setVisible(.steps, visible: false)
        store.move(from: IndexSet(integer: 2), to: 0)
        let reloaded = HabitStore(defaults: suite)
        XCTAssertTrue(reloaded.hidden.contains(.steps))
        XCTAssertEqual(reloaded.order.first, .water)
    }
}
