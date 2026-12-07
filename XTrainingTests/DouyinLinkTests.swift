import XCTest
@testable import XTraining

final class DouyinLinkTests: XCTestCase {
    func testNumericUIDBuildsUserProfileScheme() {
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://v.douyin.com/6nA_BAvla4A/", uid: "123", name: "狼窝")?.absoluteString,
            "snssdk1128://user/profile/123"
        )
        XCTAssertEqual(
            DouyinLink.target(finalURL: nil, uid: " 2742641269176064 ", name: nil)?.absoluteString,
            "snssdk1128://user/profile/2742641269176064"
        )
    }

    func testVideoURLBuildsAwemeDetailScheme() {
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://www.douyin.com/video/7300000000000000000")?.absoluteString,
            "snssdk1128://aweme/detail/7300000000000000000"
        )
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://www.douyin.com/user/MS4w?modal_id=7412345678901234567")?.absoluteString,
            "snssdk1128://aweme/detail/7412345678901234567"
        )
    }

    func testNumericShareUserURLBuildsUserProfileScheme() {
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://www.iesdouyin.com/share/user/88445566?utm_source=copy")?.absoluteString,
            "snssdk1128://user/profile/88445566"
        )
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://www.douyin.com/user/99887766")?.absoluteString,
            "snssdk1128://user/profile/99887766"
        )
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://www.iesdouyin.com/share/user/MS4w?uid=77665544")?.absoluteString,
            "snssdk1128://user/profile/77665544"
        )
    }

    func testSecUidOnlyFallsBackToInAppSearchByKeyword() {
        XCTAssertEqual(
            DouyinLink.target(
                finalURL: "https://www.iesdouyin.com/share/user/MS4wLjABAAAAIIN_C1oBl6DohXRwXMq1DQ",
                uid: nil,
                name: "狼窝"
            )?.absoluteString,
            "snssdk1128://search?keyword=%E7%8B%BC%E7%AA%9D"
        )
    }

    func testLiveRoomURLBuildsLiveScheme() {
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://live.douyin.com/123456")?.absoluteString,
            "snssdk1128://live?room_id=123456"
        )
        XCTAssertEqual(
            DouyinLink.target(finalURL: "https://webcast.amemv.com/douyin/webcast/reflow/1?room_id=654321")?.absoluteString,
            "snssdk1128://live?room_id=654321"
        )
    }

    func testRaceOrganizerDouyinUIDIsConfigured() {
        XCTAssertEqual(Race.orgDouyinUID["寰际"], "1275896809130923")
    }
}
