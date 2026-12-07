import XCTest
@testable import XTraining

final class TodayTrainingTests: XCTestCase {
    private func sets(_ xs: [(String, String)]) -> [SetRow] { xs.map { SetRow(w: $0.0, r: $0.1) } }

    func testCompareUp() {
        let c = TodayTraining.compare(today: sets([("30", "10"), ("32.5", "8")]), previous: sets([("30", "10"), ("30", "8")]))
        XCTAssertEqual(c, .up(2.5))
    }
    func testCompareMoreSets() {
        let c = TodayTraining.compare(today: sets([("10", "15"), ("10", "15"), ("10", "12")]), previous: sets([("10", "15"), ("10", "15")]))
        XCTAssertEqual(c, .moreSets(1))
    }
    func testCompareSame() {
        let c = TodayTraining.compare(today: sets([("60", "10"), ("60", "8")]), previous: sets([("60", "9"), ("60", "8")]))
        XCTAssertEqual(c, .same)
    }
    func testCompareLower() {
        let c = TodayTraining.compare(today: sets([("50", "10")]), previous: sets([("60", "8")]))
        XCTAssertEqual(c, .down(10))
    }
    func testCompareFirst() {
        XCTAssertEqual(TodayTraining.compare(today: sets([("20", "10")]), previous: nil), .first)
        XCTAssertEqual(TodayTraining.compare(today: sets([("20", "10")]), previous: []), .first)
    }
    func testPreviousSetsSkipsToday() {
        var today = Workout(); today.date = "2026-12-04"
        today.exercises = [Exercise(name: "哑铃卧推", sets: sets([("35", "8")]))]
        var old = Workout(); old.date = "2026-12-02"
        old.exercises = [Exercise(name: "哑铃卧推", sets: sets([("30", "10")]))]
        var older = Workout(); older.date = "2026-11-28"
        older.exercises = [Exercise(name: "哑铃卧推", sets: sets([("25", "10")]))]
        let r = Store.previousSets("哑铃卧推", in: [today, older, old], before: "2026-12-04")
        XCTAssertEqual(r?.first?.w, "30")
        XCTAssertNil(Store.previousSets("深蹲", in: [today, old], before: "2026-12-04"))
    }
    func testDurationHiddenWithoutEditedAt() {
        let start = Date(timeIntervalSince1970: 1_800_000_000).timeIntervalSince1970
        XCTAssertNil(TodayTraining.minutes(startMs: start * 1000, endSec: 0))
        XCTAssertEqual(TodayTraining.minutes(startMs: start * 1000, endSec: start + 52 * 60), 52)
        XCTAssertNil(TodayTraining.minutes(startMs: start * 1000, endSec: start + 400 * 60))
        let sub = TodayTraining.subtitle(parts: ["胸", "肩"], startMs: start * 1000)
        XCTAssertTrue(sub.hasPrefix("\(Parts.display("胸")) + \(Parts.display("肩")) · "), sub)
        XCTAssertFalse(sub.isEmpty)
    }
    func testSetTrends() {
        let t = TodayTraining.trends(today: sets([("30", "10"), ("32.5", "8"), ("35", "6")]), previous: sets([("30", "10"), ("30", "8"), ("32.5", "6")]))
        XCTAssertEqual(t, [.flat, .up, .pr])
        let d = TodayTraining.trends(today: sets([("60", "10"), ("55", "9")]), previous: sets([("60", "10"), ("60", "9")]))
        XCTAssertEqual(d, [.flat, .down])
        XCTAssertEqual(TodayTraining.trends(today: sets([("20", "10")]), previous: nil), [.flat])
    }
    func testChipText() {
        XCTAssertEqual(TodayTraining.chip(SetRow(w: "", r: "12"), cardio: false), "0×12")
        XCTAssertEqual(TodayTraining.chip(SetRow(min: "20"), cardio: true), String(localized: "20 min"))
    }
}
