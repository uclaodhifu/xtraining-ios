import XCTest
@testable import XTraining

/// 休息倒计时「自己提前停止」：心率恢复线只在心率真的降下来时才提前结束休息
final class RestHeartRateEarlyEndTests: XCTestCase {
    func testDoesNotEndBefore20Seconds() {
        XCTAssertFalse(RestTimer.heartRateRecovered(restElapsed: 15, peak: 150, line: 115, belowFor: 10))
    }

    func testDoesNotEndWhenHeartRateNeverRoseAboveLine() {
        // 练小肌群/热身组：心率一直在 100 左右，原来 20 秒就会被掐掉
        XCTAssertFalse(RestTimer.heartRateRecovered(restElapsed: 25, peak: 104, line: 115, belowFor: 25))
        XCTAssertFalse(RestTimer.heartRateRecovered(restElapsed: 25, peak: 118, line: 115, belowFor: 25))
    }

    func testDoesNotEndOnSingleLowReading() {
        XCTAssertFalse(RestTimer.heartRateRecovered(restElapsed: 40, peak: 150, line: 115, belowFor: 0))
        XCTAssertFalse(RestTimer.heartRateRecovered(restElapsed: 40, peak: 150, line: 115, belowFor: nil))
    }

    func testEndsWhenHeartRateReallyRecovered() {
        XCTAssertTrue(RestTimer.heartRateRecovered(restElapsed: 40, peak: 150, line: 115, belowFor: 6))
    }
}
