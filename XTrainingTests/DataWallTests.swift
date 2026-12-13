import XCTest
import UIKit
@testable import XTraining

@MainActor
final class DataWallTests: XCTestCase {
    private let ud = UserDefaults.standard

    private func hexString(of color: UIColor, style: UIUserInterfaceStyle) -> String {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(
            format: "#%02X%02X%02X",
            Int((r * 255).rounded()),
            Int((g * 255).rounded()),
            Int((b * 255).rounded())
        )
    }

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
        store1.flushSaves()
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
        let availableWhenOff = HomeTileKind.available(healthLab: false, diet: false).map(\.rawValue)
        XCTAssertFalse(availableWhenOff.contains("supplements"))
        XCTAssertFalse(availableWhenOff.contains("diet"))
        XCTAssertEqual(availableWhenOff, ["weight", "volume", "pr", "streak", "sleep", "steps"])

        let availableWhenOn = HomeTileKind.available(healthLab: true, diet: true).map(\.rawValue)
        XCTAssertTrue(availableWhenOn.contains("supplements"))
        XCTAssertTrue(availableWhenOn.contains("diet"))
        XCTAssertTrue(availableWhenOn.contains("sleep"))
        XCTAssertTrue(availableWhenOn.contains("steps"))

        let sanitizedOff = DataWallConfig.sanitize(["weight", "supplements", "diet", "pr"], healthLab: false, diet: false)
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

    func testTileColorHexInLightAndDarkModes() {
        let cases: [(UIColor, String, String, String)] = [
            (UIColor(TileColor.weight), "#1F9D68", "#30D158", "weight"),
            (UIColor(TileColor.volume), "#79A81E", "#FFD60A", "volume"),
            (UIColor(TileColor.pr), "#E57A1F", "#FF9F0A", "pr"),
            (UIColor(TileColor.streak), "#F07C00", "#FF9F0A", "streak"),
            (UIColor(TileColor.supplementPending), "#2E7CF6", "#64D2FF", "supplementPending"),
            (UIColor(TileColor.supplementDone), "#1F9D68", "#30D158", "supplementDone"),
            (UIColor(TileColor.sleep), "#6E56CF", "#BF5AF2", "sleep"),
            (UIColor(TileColor.steps), "#E57A1F", "#FF9F0A", "steps"),
            (UIColor(TileColor.diet), "#2E7CF6", "#64D2FF", "diet"),
        ]
        for (uiColor, lightHex, darkHex, name) in cases {
            XCTAssertEqual(hexString(of: uiColor, style: .light), lightHex, "\(name) light hex mismatch")
            XCTAssertEqual(hexString(of: uiColor, style: .dark), darkHex, "\(name) dark hex mismatch")
        }
    }

    func testTileSurfaceLightPastelsAndDarkCardBase() {
        let surfaceCases: [(TileColor.SurfaceKind, String, String)] = [
            (.weight, "#E2F3EC", "weight"),
            (.volume, "#EDF5D9", "volume"),
            (.pr, "#FCECE1", "pr"),
            (.supplements, "#E8EEF9", "supplements"),
        ]
        for (kind, lightHex, name) in surfaceCases {
            let ui = TileColor.surfaceUIColor(kind)
            XCTAssertEqual(hexString(of: ui, style: .light), lightHex, "\(name) light surface mismatch")
            XCTAssertEqual(hexString(of: ui, style: .dark), "#1C1C1E", "\(name) dark surface mismatch")
        }
    }

    func testSupplementHomeTileState() {
        XCTAssertEqual(SupplementHomeTile.state(total: 0, taken: 0), .empty)
        XCTAssertEqual(SupplementHomeTile.state(total: 6, taken: 0), .pending)
        XCTAssertEqual(SupplementHomeTile.state(total: 6, taken: 3), .pending)
        XCTAssertEqual(SupplementHomeTile.state(total: 6, taken: 6), .done)
        XCTAssertEqual(SupplementHomeTile.state(total: 6, taken: 8), .done)
    }

    func testPRTileSubtitleShowsNewPRWithin7DaysAndDaysAgoBeyond() {
        let exName = DataVocab.exercise("卧推")
        let recent = PRRecord(name: "卧推", kg: 100, reps: 5, date: "2026-12-06", gain: 2.5)
        XCTAssertEqual(PRTile.subtitle(for: recent, today: "2026-12-08", isChinese: true), "\(exName) · 新纪录")
        XCTAssertEqual(PRTile.subtitle(for: recent, today: "2026-12-08", isChinese: false), "\(exName) · New PR")

        let old = PRRecord(name: "卧推", kg: 100, reps: 5, date: "2026-11-20", gain: 2.5)
        XCTAssertEqual(PRTile.subtitle(for: old, today: "2026-12-08", isChinese: true), "\(exName) · 18 天前")
        XCTAssertEqual(PRTile.subtitle(for: old, today: "2026-12-08", isChinese: false), "\(exName) · 18d ago")
    }
}
