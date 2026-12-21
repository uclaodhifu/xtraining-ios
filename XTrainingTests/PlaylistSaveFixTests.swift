import XCTest
@testable import XTraining

final class PlaylistSaveFixTests: XCTestCase {
    func testCatalogIDOnlyAcceptsNumericStoreIDs() {
        XCTAssertEqual(AppleMusicPlaylistSaver.catalogID(of: "1440857781"), "1440857781")
        XCTAssertNil(AppleMusicPlaylistSaver.catalogID(of: "Track A|Artist A"))
        XCTAssertNil(AppleMusicPlaylistSaver.catalogID(of: "0"))
        XCTAssertNil(AppleMusicPlaylistSaver.catalogID(of: ""))
    }
}
