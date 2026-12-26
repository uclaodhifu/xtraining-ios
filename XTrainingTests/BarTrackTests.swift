import XCTest
@testable import XTraining

/// 拍这一组：用造出来的轨迹检查次数、用时和掉速
final class BarTrackTests: XCTestCase {
    /// 从 y0 平滑走到 y1（两头速度为 0）
    private func move(_ out: inout [BarSample], to y1: Double, seconds: Double, noise: Double = 0) {
        let y0 = out.last?.y ?? 0, t0 = out.last?.t ?? 0
        let n = max(1, Int(seconds * 30))
        for i in 1...n {
            let p = Double(i) / Double(n)
            let wobble = noise * sin(Double(out.count) * 2.399)
            out.append(BarSample(t: t0 + seconds * p, x: wobble, y: y0 + (y1 - y0) * (1 - cos(.pi * p)) / 2 + (i == n ? 0 : wobble)))
        }
    }

    private func squat(ups: [Double], noise: Double = 0) -> [BarSample] {
        var s = [BarSample(t: 0, x: 0, y: 0)]
        move(&s, to: 0, seconds: 1)
        for up in ups {
            move(&s, to: -0.6, seconds: 2, noise: noise)
            move(&s, to: 0, seconds: up, noise: noise)
            move(&s, to: 0, seconds: 0.8, noise: noise)
        }
        return s
    }

    func testSquatCountsRepsAndSlowdown() throws {
        let bar = try BarTrackMath.analyze(squat(ups: [1, 1, 1.2, 1.5, 2]))
        XCTAssertEqual(bar.reps.count, 5)
        XCTAssertEqual(try XCTUnwrap(bar.lossPercent), 50, accuracy: 5)
        XCTAssertTrue(bar.isSlow(4))
        XCTAssertFalse(bar.isSlow(0))
        XCTAssertGreaterThan(try XCTUnwrap(bar.reps[0].down), bar.reps[0].up)
        XCTAssertGreaterThan(bar.reps[4].up, bar.reps[0].up * 1.7)
    }

    func testDeadliftStartsFromFloor() throws {
        var s = [BarSample(t: 0, x: 0, y: 0)]
        move(&s, to: 0, seconds: 1)
        for _ in 0..<4 {
            move(&s, to: 0.5, seconds: 1)
            move(&s, to: 0, seconds: 1.4)
            move(&s, to: 0, seconds: 0.6)
        }
        let bar = try BarTrackMath.analyze(s)
        XCTAssertEqual(bar.reps.count, 4)
        XCTAssertGreaterThan(try XCTUnwrap(bar.reps[0].down), bar.reps[0].up)
        XCTAssertLessThan(try XCTUnwrap(bar.lossPercent), 10)
    }

    func testTrackingJitterDoesNotAddReps() throws {
        XCTAssertEqual(try BarTrackMath.analyze(squat(ups: [1, 1.1, 1.2], noise: 0.01)).reps.count, 3)
    }

    func testSmallUnrackMoveIsNotARep() throws {
        var s = [BarSample(t: 0, x: 0, y: -0.2)]
        move(&s, to: -0.2, seconds: 0.5)
        move(&s, to: 0, seconds: 0.6)       // 出杠
        let t0 = s.last!.t
        s += squat(ups: [1, 1, 1]).dropFirst().map { BarSample(t: $0.t + t0, x: $0.x, y: $0.y) }
        XCTAssertEqual(try BarTrackMath.analyze(s).reps.count, 3)
    }

    func testNoMovementGivesNoConclusion() {
        var s = [BarSample(t: 0, x: 0, y: 0)]
        move(&s, to: 0, seconds: 5, noise: 0.005)
        XCTAssertThrowsError(try BarTrackMath.analyze(s)) { XCTAssertEqual($0 as? BarTrackError, .noReps) }
    }

    func testTwoRepsAreTooFewForSlowdown() throws {
        XCTAssertNil(try BarTrackMath.analyze(squat(ups: [1, 2])).lossPercent)
    }

    func testSetRowRoundTripAndOldData() throws {
        var row = SetRow(w: "100", r: "5", done: true)
        row.bar = try BarTrackMath.analyze(squat(ups: [1, 1, 1]))
        let back = try JSONDecoder().decode(SetRow.self, from: JSONEncoder().encode(row))
        XCTAssertEqual(back.bar, row.bar)
        XCTAssertNil(try JSONDecoder().decode(SetRow.self, from: Data(#"{"w":"100","r":"5"}"#.utf8)).bar)
    }

    func testOnlyBarbellLiftsCanBeFilmed() {
        XCTAssertTrue(BarTrackMath.supports("深蹲"))
        XCTAssertTrue(BarTrackMath.supports("卧推"))
        XCTAssertFalse(BarTrackMath.supports("哑铃推举"))
        XCTAssertFalse(BarTrackMath.supports("坐姿划船"))
    }
}
