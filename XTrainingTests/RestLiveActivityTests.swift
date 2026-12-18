import XCTest
@testable import XTraining

@MainActor
final class RestLiveActivityTests: XCTestCase {

    // MARK: - 1. 旧 JSON（不含 setIndex / setTotal / nextWeight / nextReps / isChinese）必须正常解码

    func testLegacyRestAttributesJSONDecodesCleanlyWithoutNewFields() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let t1 = t0.addingTimeInterval(90)
        let legacyDict: [String: Any] = [
            "start": t0.timeIntervalSinceReferenceDate,
            "end": t1.timeIntervalSinceReferenceDate,
            "exercise": "卧推",
            "bpm": 128,
            "line": 115,
        ]
        let data = try JSONSerialization.data(withJSONObject: legacyDict)
        let decoded = try JSONDecoder().decode(RestAttributes.ContentState.self, from: data)

        XCTAssertEqual(decoded.start.timeIntervalSince1970, t0.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(decoded.end.timeIntervalSince1970, t1.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(decoded.exercise, "卧推")
        XCTAssertEqual(decoded.bpm, 128)
        XCTAssertEqual(decoded.line, 115)
        XCTAssertNil(decoded.setIndex)
        XCTAssertNil(decoded.setTotal)
        XCTAssertNil(decoded.nextWeight)
        XCTAssertNil(decoded.nextReps)
        XCTAssertNil(decoded.nextSetText)
    }

    // MARK: - 2. 含新字段的完整 JSON 编解码往返与「下一组」文案格式

    func testRestAttributesWithSetMetadataRoundTrip() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let state = RestAttributes.ContentState(
            start: t0,
            end: t0.addingTimeInterval(120),
            exercise: "杠铃卧推",
            bpm: 132,
            line: 115,
            setIndex: 3,
            setTotal: 5,
            nextWeight: "80 kg",
            nextReps: 8,
            isChinese: true
        )

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(RestAttributes.ContentState.self, from: encoded)
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.nextSetText, "80 kg × 8")
    }

    // MARK: - 3. RestTimer 传递组数/下一组信息并响应 +30 秒与跳过

    func testRestTimerStoresMetadataAndHandlesAddAndStop() {
        let timer = RestTimer.shared
        timer.stop()
        defer { timer.stop() }

        timer.begin(90, exercise: "杠铃卧推", setIndex: 3, setTotal: 5, nextWeight: "80 kg", nextReps: 8)
        XCTAssertTrue(timer.running)
        XCTAssertEqual(timer.setIndex, 3)
        XCTAssertEqual(timer.setTotal, 5)
        XCTAssertEqual(timer.nextWeight, "80 kg")
        XCTAssertEqual(timer.nextReps, 8)

        let beforeEnd = timer.end!
        timer.add(30)
        XCTAssertEqual(timer.end!.timeIntervalSince(beforeEnd), 30, accuracy: 0.2)

        let live = timer.makeLiveState(start: timer.start!, end: timer.end!)
        XCTAssertEqual(live.setIndex, 3)
        XCTAssertEqual(live.setTotal, 5)
        XCTAssertEqual(live.nextSetText, "80 kg × 8")

        timer.stop()
        XCTAssertFalse(timer.running)
    }
}
