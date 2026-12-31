import XCTest
import SwiftUI
import UIKit
@testable import XTraining

@MainActor
final class HomeBeforeTests: XCTestCase {
    private var savedWorkouts: Data?

    override func setUp() {
        super.setUp()
        savedWorkouts = UserDefaults.standard.data(forKey: "xt.workouts")
    }

    override func tearDown() {
        if let savedWorkouts {
            UserDefaults.standard.set(savedWorkouts, forKey: "xt.workouts")
        } else {
            UserDefaults.standard.removeObject(forKey: "xt.workouts")
        }
        super.tearDown()
    }

    private func ex(_ name: String, _ rows: [SetRow]? = nil, reps: String = "8-12") -> PrepEx {
        var x = PrepEx(name: name, sets: 4, reps: reps)
        x.rows = rows
        return x
    }

    // MARK: 动作卡上的重量

    func testPlannedWeightShowsGainOverLastTime() {
        let t = HomePlanTarget.make(
            ex("卧推", [SetRow(w: "80", r: "10"), SetRow(w: "95", r: "8")]),
            previous: [SetRow(w: "92.5", r: "8"), SetRow(w: "85", r: "10")],
            inLb: false, unit: "kg", isChinese: true
        )
        XCTAssertEqual(t, HomePlanTarget(text: "95 kg × 8", delta: "+2.5 kg"))
    }

    func testPlannedWeightNotHeavierHasNoGain() {
        let t = HomePlanTarget.make(
            ex("卧推", [SetRow(w: "90", r: "8")]),
            previous: [SetRow(w: "92.5", r: "8")],
            inLb: false, unit: "kg", isChinese: true
        )
        XCTAssertEqual(t, HomePlanTarget(text: "90 kg × 8", delta: nil))
    }

    func testNoPlannedWeightFallsBackToLastTimeThenToPlan() {
        let last = HomePlanTarget.make(
            ex("卧推"), previous: [SetRow(w: "60", r: "12"), SetRow(w: "92.5", r: "8")],
            inLb: false, unit: "kg", isChinese: true
        )
        XCTAssertEqual(last, HomePlanTarget(text: "上次 92.5 kg × 8", delta: nil))
        let none = HomePlanTarget.make(ex("卧推"), previous: nil, inLb: false, unit: "kg", isChinese: true)
        XCTAssertEqual(none, HomePlanTarget(text: "4 × 8-12", delta: nil))
    }

    func testCardioShowsMinutes() {
        let t = HomePlanTarget.make(ex("快走", [SetRow(min: "20")]), previous: nil, inLb: false, unit: "kg", isChinese: true)
        XCTAssertEqual(t, HomePlanTarget(text: "20 分钟", delta: nil))
    }

    // MARK: 肌肉恢复

    private let today = "2026-12-08"

    func testRecoveryRowsAndLevels() {
        let r = MuscleRecovery(
            lastTrained: ["胸": "2026-12-01", "背": "2026-12-03", "腿": "2026-12-05", "肩": "2026-12-04", "手臂": "2026-12-07"],
            today: today
        )
        XCTAssertEqual(r.rows.map(\.days), [7, 5, 3, 1], "肩臂那一行取最近练的那个")
        XCTAssertEqual(r.levels["手臂"], 1)
        XCTAssertEqual(r.levels["肩"], 0.35)
        XCTAssertEqual(r.levels["腹肌"], 0, "没练过的保持灰色")
        XCTAssertTrue(r.hasData)
        XCTAssertFalse(MuscleRecovery(lastTrained: [:], today: today).hasData)
        // 越久没练越淡，不会倒过来
        let levels = (0...10).map { MuscleRecovery.level(days: $0) }
        XCTAssertEqual(levels, levels.sorted(by: >))
    }

    func testRecoveryNoteOnlySaysWhatIsTrue() {
        let r = MuscleRecovery(lastTrained: ["胸": "2026-12-01", "背": "2026-12-06", "手臂": "2026-12-07"], today: today)
        XCTAssertEqual(r.note(for: ["胸"], isChinese: true), "越红练得越近。胸歇够了，正好今天练。")
        XCTAssertEqual(r.note(for: ["胸", "手臂"], isChinese: true), "越红练得越近。肩臂刚练过，今天轻一点。")
        XCTAssertEqual(r.note(for: ["背"], isChinese: true), "越红练得越近。")
        XCTAssertEqual(r.note(for: ["腿"], isChinese: true), "越红练得越近。", "没练过的不说歇够了")
        XCTAssertEqual(r.note(for: ["胸"], isChinese: false), "Redder means trained more recently. Chest rested and ready.")
    }

    // MARK: 这个月

    func testMonthStatsCountsDaysAndWeeks() {
        // 12-08 是周二；这周、上周、上上周都练过，再往前一周断了
        let m = HomeMonthStats.make(
            workoutDates: ["2026-12-07", "2026-12-01", "2026-11-29", "2026-11-10", "2026-12-20"],
            today: today
        )
        XCTAssertEqual(m.dayCount, 31)
        XCTAssertEqual(m.trained, [1, 7], "今天之后的不算")
        XCTAssertEqual(m.weeks, 3)
    }

    func testWeekStreakSurvivesUntilThisWeekIsOver() {
        let m = HomeMonthStats.make(workoutDates: ["2026-12-02", "2026-11-25"], today: today)
        XCTAssertEqual(m.weeks, 2, "这周还没练，不算断")
        XCTAssertEqual(HomeMonthStats.make(workoutDates: [], today: today).weeks, 0)
    }

    // MARK: 状态分短句、底色

    func testReadinessShortAdvice() {
        XCTAssertEqual(Readiness(score: 93, level: .ready).shortAdvice(isChinese: true), "可以加重")
        XCTAssertNil(Readiness(score: nil, level: .unknown).shortAdvice(isChinese: true))
        XCTAssertNil(Readiness(score: 80, level: .trained).shortAdvice(isChinese: true))
    }

    func testBlendedEndpoints() {
        func rgb(_ c: Color) -> [Int] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b].map { Int(($0 * 255).rounded()) }
        }
        XCTAssertEqual(rgb(Color(hex: 0x102030).blended(with: .white, 0)), [16, 32, 48])
        XCTAssertEqual(rgb(Color(hex: 0x102030).blended(with: Color(hex: 0xFF0000), 1)), [255, 0, 0])
    }

    func testBeforeCardsRender() {
        let store = Store()
        var w = Workout()
        w.date = Day.add(Day.today, -1)
        w.parts = ["胸"]
        w.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8")])]
        store.workouts = [w]
        let view = VStack {
            MuscleRecoveryCard(todayParts: ["胸"]) {}
            HomeRecordMonthRow(onRecord: {}, onMonth: {})
            HomePlanStrip(items: [.init(id: 0, name: "卧推", target: .init(text: "80 kg × 8", delta: "+2.5 kg"))]) {}
        }
        .environmentObject(store)
        .frame(width: 370)
        let size = UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 370, height: 2000))
        XCTAssertGreaterThan(size.height, 172 + 166 + 160)
        XCTAssertLessThan(size.height, 760)
    }
}
