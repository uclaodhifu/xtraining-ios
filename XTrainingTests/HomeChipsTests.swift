import XCTest
import UIKit
import SwiftUI
@testable import XTraining

// 2026.12.21 首页卡片统一成训练周期小卡样式（home-chips-v3.png）
@MainActor
final class HomeChipsTests: XCTestCase {
    private let ud = UserDefaults.standard

    override func setUp() {
        super.setUp()
        ud.removeObject(forKey: "xt.homeTiles")
        ud.removeObject(forKey: Store.autoSleepTileKey)
    }

    override func tearDown() {
        ud.removeObject(forKey: "xt.homeTiles")
        ud.removeObject(forKey: Store.autoSleepTileKey)
        super.tearDown()
    }

    private func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> String {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    func testAppleHealthCategoryColors() {
        let cases: [(Color, String, String)] = [
            (HomeChipColor.body, "#C030D8", "#DD5CF0"),
            (HomeChipColor.activity, "#FF5B24", "#FF7A45"),
            (HomeChipColor.record, "#FF2D55", "#FF375F"),
            (HomeChipColor.medication, "#0A84FF", "#3D9BFF"),
            (HomeChipColor.nutrition, "#58B023", "#8BDC45"),
            (HomeChipColor.sleep, "#6155F5", "#8B82FF"),
            (HomeChipColor.status, "#2F8FFB", "#4EA1FF"),
            (HomeChipColor.water, "#06AEDB", "#3CD0F5"),
            (HomeChipColor.lab, "#00B5A2", "#2BD9C5"),
            (HomeChipColor.surface, "#F2F2F7", "#2C2C2E"),
        ]
        for (c, light, dark) in cases {
            XCTAssertEqual(hex(c, .light), light)
            XCTAssertEqual(hex(c, .dark), dark)
        }
    }

    func testDayCaption() {
        XCTAssertEqual(HomeChipText.dayCaption("2026-12-21", today: "2026-12-21"), String(localized: "Today"))
        XCTAssertEqual(HomeChipText.dayCaption("2026-12-20", today: "2026-12-21"), String(localized: "Yesterday"))
        XCTAssertEqual(HomeChipText.dayCaption("2026-12-10", today: "2026-12-21"), Day.label("2026-12-10"))
    }

    func testWeightBaselineUsesFirstRowWithin30Days() {
        let rows = [
            WeightRow(date: "2026-10-01", kg: 80),
            WeightRow(date: "2026-11-25", kg: 77),
            WeightRow(date: "2026-12-20", kg: 75),
        ]
        XCTAssertEqual(WeightTile.baseline30d(rows, today: "2026-12-21")?.kg, 77)
        // 30 天内没有更早的记录时退回最早一条
        XCTAssertEqual(WeightTile.baseline30d([WeightRow(date: "2026-01-01", kg: 70)], today: "2026-12-21")?.kg, 70)
        XCTAssertEqual(WeightTile.deltaLabel(lastKg: 75, firstKg: 77, isChinese: true), "30 天 −2")
    }

    func testSleepTileAddedOnceAfterHealthConnects() {
        let store = Store()
        XCTAssertFalse(store.autoAddSleepTileIfNeeded(healthConnected: false))
        XCTAssertFalse(store.visibleHomeTiles.contains("sleep"))

        XCTAssertTrue(store.autoAddSleepTileIfNeeded(healthConnected: true))
        XCTAssertEqual(store.visibleHomeTiles.last, "sleep")

        // 用户关掉后不会再自动加回来
        store.toggleHomeTile("sleep")
        XCTAssertFalse(store.visibleHomeTiles.contains("sleep"))
        XCTAssertFalse(store.autoAddSleepTileIfNeeded(healthConnected: true))
        XCTAssertFalse(store.visibleHomeTiles.contains("sleep"))
    }

    func testCyclePlanSummary() {
        var weekly = Cycle()
        weekly.on = true
        weekly.weekly = true
        weekly.steps = [["胸", "手臂"], ["背"], [], ["腿"], ["肩"], [], []]
        XCTAssertEqual(HomeCyclePlanChip.splitCount(weekly), 4)
        XCTAssertEqual(HomeCyclePlanChip.perWeek(weekly), 4)
        XCTAssertEqual(HomeCyclePlanChip.summary(weekly, isChinese: true), "4 分化 · 每周 4 练")

        // 默认 6 天循环：4 天要练，折算每周 ≈ 5 练
        let rolling = Cycle()
        XCTAssertEqual(HomeCyclePlanChip.splitCount(rolling), 4)
        XCTAssertEqual(HomeCyclePlanChip.perWeek(rolling), 5)
    }

    func testCyclePlanWeekStates() {
        var weekly = Cycle()
        weekly.on = true
        weekly.weekly = true
        weekly.steps = [["胸", "手臂"], ["背"], [], ["腿"], ["肩"], [], []]
        // 2026-12-24 是周四
        let days = HomeCyclePlanChip.weekDays(today: "2026-12-24")
        XCTAssertEqual(days.first, "2026-12-21")
        XCTAssertEqual(days.last, "2026-12-27")
        let states = HomeCyclePlanChip.dayStates(
            cycle: weekly,
            trainedDays: ["2026-12-21", "2026-12-22"],
            today: "2026-12-24"
        )
        XCTAssertEqual(states, [.training, .training, .rest, .today, .training, .rest, .rest])
    }
}
