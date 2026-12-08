import XCTest
@testable import XTraining

@MainActor
final class SleepStepsTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        return c
    }()

    private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = h
        comps.minute = min
        comps.second = 0
        return cal.date(from: comps)!
    }

    func testPlannedBedAndWakeDurationAcrossMidnight() {
        // 23:30 → 07:30 = 8 小时（480 分钟）
        XCTAssertEqual(Health.sleepDurationMinutes(bedMin: 23 * 60 + 30, wakeMin: 7 * 60 + 30), 480)
        // 22:45 → 06:15 = 7 小时 30 分（450 分钟）
        XCTAssertEqual(Health.sleepDurationMinutes(bedMin: 22 * 60 + 45, wakeMin: 6 * 60 + 15), 450)
        // 00:30 → 07:30 = 7 小时（420 分钟）
        XCTAssertEqual(Health.sleepDurationMinutes(bedMin: 30, wakeMin: 7 * 60 + 30), 420)
    }

    func testOverlappingSleepIntervalsMergeInsteadOfDoubling() {
        // 手机 23:00–07:00 + 手表 23:30–06:50 = 合并后 8 小时，不是 15 小时 20 分
        let phone = (makeDate(2026, 12, 7, 23, 0), makeDate(2026, 12, 8, 7, 0))
        let watch = (makeDate(2026, 12, 7, 23, 30), makeDate(2026, 12, 8, 6, 50))
        let merged = Health.mergeSleepIntervals([watch, phone])

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].0, phone.0)
        XCTAssertEqual(merged[0].1, phone.1)
        let hours = merged.reduce(0.0) { $0 + $1.1.timeIntervalSince($1.0) } / 3600.0
        XCTAssertEqual(hours, 8.0, accuracy: 0.001)

        // 通过 aggregateSleepNights 端到端聚合
        let nights = Health.aggregateSleepNights(from: [phone, watch], days: ["2026-12-08"], calendar: cal)
        XCTAssertEqual(nights.count, 1)
        XCTAssertEqual(nights[0].asleep, 8 * 3600, accuracy: 1.0)
        XCTAssertEqual(nights[0].start, phone.0)
        XCTAssertEqual(nights[0].end, phone.1)
    }

    func testSleepNightDayAttributionRule() {
        // 凌晨 2:00 的睡眠算当天（2026-12-08）
        let earlyMorning = makeDate(2026, 12, 8, 2, 0)
        XCTAssertEqual(Health.sleepNightDay(for: earlyMorning, calendar: cal), "2026-12-08")

        // 前一天 20:00 入睡算醒来那天（2026-12-08）
        let prevEvening = makeDate(2026, 12, 7, 20, 0)
        XCTAssertEqual(Health.sleepNightDay(for: prevEvening, calendar: cal), "2026-12-08")

        // 17:30 仍归属当天（未到 18:00 下一晚界限）
        let afternoon = makeDate(2026, 12, 7, 17, 30)
        XCTAssertEqual(Health.sleepNightDay(for: afternoon, calendar: cal), "2026-12-07")

        // aggregateSleepNights 把 12-07 20:00 → 12-08 02:30 完整算到 2026-12-08
        let span = (makeDate(2026, 12, 7, 20, 0), makeDate(2026, 12, 8, 2, 30))
        let nights = Health.aggregateSleepNights(from: [span], days: ["2026-12-07", "2026-12-08"], calendar: cal)
        XCTAssertEqual(nights[0].asleep, 0, accuracy: 0.1)
        XCTAssertEqual(nights[1].asleep, 6.5 * 3600, accuracy: 1.0)
    }

    func testDataWallMaxCount8Sanitize() {
        XCTAssertEqual(DataWallConfig.maxCount, 8)
        let seven = ["weight", "volume", "pr", "streak", "sleep", "steps", "supplements"]
        let cleaned = DataWallConfig.sanitize(seven, healthLab: true)
        XCTAssertEqual(cleaned, seven)
        XCTAssertEqual(cleaned.count, 7)

        // 开启 7 张后仍可继续允许达到上限 8
        XCTAssertTrue(DataWallConfig.canEnable(id: "extra", in: cleaned))
        let eight = seven + ["slot8"]
        XCTAssertFalse(DataWallConfig.canEnable(id: "slot9", in: eight))
    }

    func testStepPercentAndGoalFormatting() {
        XCTAssertEqual(Health.stepPercent(steps: 8432, goal: 10000), 84)
        XCTAssertEqual(Health.stepPercent(steps: 10000, goal: 10000), 100)
        XCTAssertEqual(Health.stepPercent(steps: 0, goal: 10000), 0)

        XCTAssertEqual(Health.formatStepGoal(10000, isChinese: true), "1 万步")
        XCTAssertEqual(Health.formatStepGoal(12000, isChinese: true), "1.2 万步")
        XCTAssertEqual(Health.formatStepGoal(8000, isChinese: true), "8,000 步")
        XCTAssertEqual(Health.formatStepGoal(10000, isChinese: false), "10,000")
    }

    func testLateBedtimeDetection() {
        let planned = 23 * 60 + 30 // 23:30
        XCTAssertFalse(Health.isLateBedtime(actualStart: makeDate(2026, 12, 7, 23, 55), plannedBedMin: planned, calendar: cal))
        XCTAssertFalse(Health.isLateBedtime(actualStart: makeDate(2026, 12, 8, 0, 0), plannedBedMin: planned, calendar: cal))
        XCTAssertTrue(Health.isLateBedtime(actualStart: makeDate(2026, 12, 8, 0, 5), plannedBedMin: planned, calendar: cal))
        XCTAssertTrue(Health.isLateBedtime(actualStart: makeDate(2026, 12, 8, 1, 10), plannedBedMin: planned, calendar: cal))
    }
}
