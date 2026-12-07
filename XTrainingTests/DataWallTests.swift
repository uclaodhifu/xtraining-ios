import XCTest
@testable import XTraining

@MainActor
final class DataWallTests: XCTestCase {
    private let ud = UserDefaults.standard

    override func setUp() {
        super.setUp()
        ud.removeObject(forKey: "xt.homeTiles")
        ud.removeObject(forKey: "xt.homeTilesAutoSuppDone")
    }

    override func tearDown() {
        ud.removeObject(forKey: "xt.homeTiles")
        ud.removeObject(forKey: "xt.homeTilesAutoSuppDone")
        super.tearDown()
    }

    func testDefaultFourTiles() {
        let store = Store()
        XCTAssertEqual(store.visibleHomeTiles, ["weight", "volume", "pr", "streak"])
    }

    func testReorderedTilesPersistAcrossStoreReload() {
        let store1 = Store()
        store1.setHomeTiles(["pr", "streak", "weight"])
        XCTAssertEqual(store1.visibleHomeTiles, ["pr", "streak", "weight"])

        let store2 = Store()
        XCTAssertEqual(store2.visibleHomeTiles, ["pr", "streak", "weight"])
    }

    func testCannotDisableWhenOnlyTwoTilesRemain() {
        let two = ["weight", "pr"]
        XCTAssertFalse(DataWallConfig.canDisable(id: "weight", in: two))
        XCTAssertFalse(DataWallConfig.canDisable(id: "pr", in: two))

        let afterAttempt = DataWallConfig.toggle(id: "weight", in: two, healthLab: true)
        XCTAssertEqual(afterAttempt, ["weight", "pr"])

        let store = Store()
        store.setHomeTiles(["volume", "streak"])
        store.toggleHomeTile("volume")
        XCTAssertEqual(store.visibleHomeTiles, ["volume", "streak"])
    }

    func testSupplementsTileHiddenWhenHealthLabIsFalse() {
        let availableWhenOff = HomeTileKind.available(healthLab: false).map(\.rawValue)
        XCTAssertFalse(availableWhenOff.contains("supplements"))
        XCTAssertEqual(availableWhenOff, ["weight", "volume", "pr", "streak"])

        let availableWhenOn = HomeTileKind.available(healthLab: true).map(\.rawValue)
        XCTAssertTrue(availableWhenOn.contains("supplements"))

        let sanitizedOff = DataWallConfig.sanitize(["weight", "supplements", "pr"], healthLab: false)
        XCTAssertEqual(sanitizedOff, ["weight", "pr"])
    }

    func testUnknownTileIDsAreIgnored() {
        let cleaned = DataWallConfig.sanitize(["volume", "future_unknown_card", "weight", "bogus_id"], healthLab: true)
        XCTAssertEqual(cleaned, ["volume", "weight"])

        // 若过滤未知 id 后不足 2 张，自动补齐到至少 2 张，不崩溃
        let recovered = DataWallConfig.sanitize(["only_unknown_id"], healthLab: false)
        XCTAssertEqual(recovered.count, 2)
        XCTAssertEqual(recovered, ["weight", "volume"])
    }
}
