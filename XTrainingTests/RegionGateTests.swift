import XCTest
@testable import XTraining

@MainActor
final class RegionGateTests: XCTestCase {
    private let consentKey = PrivacyConsent.storageKey

    override func setUp() {
        super.setUp()
        #if DEBUG
        RegionGate.override = nil
        #endif
        UserDefaults.standard.removeObject(forKey: consentKey)
        PrivacyConsentStore.shared.refresh()
    }

    override func tearDown() {
        #if DEBUG
        RegionGate.override = nil
        #endif
        UserDefaults.standard.removeObject(forKey: consentKey)
        PrivacyConsentStore.shared.refresh()
        super.tearDown()
    }

    func testChinaMainlandDisablesNetworkFeaturesAndRequiresPrivacyConsent() async {
        #if DEBUG
        RegionGate.override = "CHN"
        #endif
        UserDefaults.standard.removeObject(forKey: consentKey)
        PrivacyConsentStore.shared.refresh()

        #if INTERNAL
        // INTERNAL 构建不受地区限制，全部功能照开且不需要同意弹窗
        XCTAssertFalse(RegionGate.isChinaMainland)
        XCTAssertTrue(Net.allowed)
        XCTAssertTrue(FeatureFlags.races)
        XCTAssertTrue(FeatureFlags.gymGlobe)
        XCTAssertTrue(FeatureFlags.bugUpload)
        XCTAssertTrue(PrivacyConsent.granted)
        #else
        XCTAssertTrue(RegionGate.isChinaMainland)
        XCTAssertFalse(Net.allowed)
        XCTAssertFalse(FeatureFlags.races)
        XCTAssertFalse(FeatureFlags.gymGlobe)
        XCTAssertFalse(FeatureFlags.bugUpload)
        XCTAssertFalse(PrivacyConsent.granted)
        XCTAssertFalse(PrivacyConsentStore.shared.isGranted)

        // 所有网络入口硬拦截，绝不发包
        let bugRes = await BugUpload.send("test-china-blocked")
        XCTAssertNil(bugRes)
        let worldRes = await GymAPI.world()
        XCTAssertNil(worldRes)
        let cdnRes = await EventsCDN.fetch("/events.json")
        XCTAssertNil(cdnRes)
        let imgRes = await ImageCache.shared.loadRemoteImage(from: URL(string: "https://events.linshan.cloud/test.png")!)
        XCTAssertNil(imgRes)

        // 同意后记录日期并不再阻断本地使用
        PrivacyConsent.accept()
        XCTAssertTrue(PrivacyConsent.granted)
        XCTAssertNotNil(UserDefaults.standard.string(forKey: consentKey))
        // 即使同意后，中国大陆区仍保持完全离线（赛事/打卡地球/问题上传/全局联网全部关闭）
        XCTAssertFalse(Net.allowed)
        XCTAssertFalse(FeatureFlags.races)
        XCTAssertFalse(FeatureFlags.gymGlobe)
        XCTAssertFalse(FeatureFlags.bugUpload)
        #endif
    }

    func testUSStorefrontKeepsAllFeaturesEnabledWithoutPrivacyConsent() {
        #if DEBUG
        RegionGate.override = "USA"
        #endif
        UserDefaults.standard.removeObject(forKey: consentKey)
        PrivacyConsentStore.shared.refresh()

        XCTAssertFalse(RegionGate.isChinaMainland)
        XCTAssertTrue(Net.allowed)
        XCTAssertTrue(FeatureFlags.races)
        XCTAssertTrue(FeatureFlags.gymGlobe)
        XCTAssertTrue(FeatureFlags.bugUpload)
        XCTAssertTrue(PrivacyConsent.granted)
        XCTAssertTrue(PrivacyConsentStore.shared.isGranted)
    }
}
