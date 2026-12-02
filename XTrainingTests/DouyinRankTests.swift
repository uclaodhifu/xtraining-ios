import XCTest
@testable import XTraining

final class DouyinRankTests: XCTestCase {
    func testDefaultJSONDecodesWithCustomBoards() throws {
        let payload = try JSONDecoder().decode(DouyinRankPayload.self, from: Data(defaultDouyinRankJSON.utf8))
        let boards = DouyinRankLogic.resolvedBoards(from: payload)
        XCTAssertEqual(boards.map(\.id), ["weekly", "all", "prep"])
        XCTAssertFalse(payload.items.isEmpty)
    }

    func testCustomBoardsFilteringAndSorting() throws {
        let payload = try JSONDecoder().decode(DouyinRankPayload.self, from: Data(defaultDouyinRankJSON.utf8))
        let boards = DouyinRankLogic.resolvedBoards(from: payload)
        let weekly = try XCTUnwrap(boards.first { $0.id == "weekly" })
        let all = try XCTUnwrap(boards.first { $0.id == "all" })
        let prep = try XCTUnwrap(boards.first { $0.id == "prep" })

        let weeklyHot = DouyinRankLogic.ranked(items: payload.items, board: weekly, sort: .hot)
        XCTAssertEqual(weeklyHot.count, 9)
        for i in 1..<weeklyHot.count {
            XCTAssertGreaterThanOrEqual(weeklyHot[i - 1].hot, weeklyHot[i].hot)
        }

        let allCollects = DouyinRankLogic.ranked(items: payload.items, board: all, sort: .collects)
        XCTAssertEqual(allCollects.count, payload.items.count)
        for i in 1..<allCollects.count {
            XCTAssertGreaterThanOrEqual(allCollects[i - 1].collects, allCollects[i].collects)
        }

        let prepList = DouyinRankLogic.ranked(items: payload.items, board: prep, sort: .hot)
        XCTAssertEqual(prepList.count, 4)
        XCTAssertTrue(prepList.allSatisfy { $0.belongs(to: prep) })

        let filtered = DouyinRankLogic.ranked(items: payload.items, board: all, sort: .likes, category: "增肌教学")
        XCTAssertFalse(filtered.isEmpty)
        XCTAssertTrue(filtered.allSatisfy { $0.category == "增肌教学" })
    }

    func testFormatCount() {
        XCTAssertEqual(DouyinRankLogic.formatCount(850), "850")
        XCTAssertEqual(DouyinRankLogic.formatCount(10_000), "1万")
        XCTAssertEqual(DouyinRankLogic.formatCount(128_400), "12.8万")
        XCTAssertEqual(DouyinRankLogic.formatCount(100_000_000), "1亿")
    }

    func testExtractVideoID() {
        XCTAssertEqual(
            DouyinLinkResolver.extractVideoID(from: "https://www.douyin.com/video/7412345678901234567"),
            "7412345678901234567"
        )
        XCTAssertEqual(
            DouyinLinkResolver.extractVideoID(from: "https://www.iesdouyin.com/share/video/7412345678901234567/?region=CN"),
            "7412345678901234567"
        )
        XCTAssertEqual(
            DouyinLinkResolver.extractVideoID(from: "https://www.douyin.com/user/MS4w?modal_id=7412345678901234567"),
            "7412345678901234567"
        )
        XCTAssertNil(DouyinLinkResolver.extractVideoID(from: "https://v.douyin.com/abcDEF/"))
    }
}
