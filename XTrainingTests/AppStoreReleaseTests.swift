import XCTest
@testable import XTraining

final class AppStoreReleaseTests: XCTestCase {

    /// 2026-12-29：上架版除了大队长和同步码找回，功能和测试版一样
    func testAppStoreBuildHasSameFeaturesExceptCoachAndWebSync() {
        XCTAssertFalse(FeatureFlags.isInternal)
        XCTAssertFalse(FeatureFlags.hotTab)
        XCTAssertFalse(FeatureFlags.racesTab)
        XCTAssertFalse(FeatureFlags.coachChat)
        XCTAssertFalse(FeatureFlags.webSync)
        XCTAssertTrue(FeatureFlags.healthLab)
        XCTAssertTrue(FeatureFlags.diet)
    }

    func testAIConsentIsPerProviderAndOffByDefault() {
        let name = "ai-consent-test"
        let ud = UserDefaults(suiteName: name)!
        ud.removePersistentDomain(forName: name)
        defer { ud.removePersistentDomain(forName: name) }
        func cfg(_ p: CoachProvider, _ base: String = "") -> CoachConfig {
            CoachConfig(provider: p, baseURL: base, model: "m", apiKey: "k")
        }
        XCTAssertFalse(CoachPrivacy.hasAIConsent(cfg(.gemini), defaults: ud))
        CoachPrivacy.grantAIConsent(cfg(.gemini), defaults: ud)
        XCTAssertTrue(CoachPrivacy.hasAIConsent(cfg(.gemini), defaults: ud))
        XCTAssertFalse(CoachPrivacy.hasAIConsent(cfg(.deepseek), defaults: ud))
        CoachPrivacy.grantAIConsent(cfg(.custom, "https://a.example/v1"), defaults: ud)
        XCTAssertFalse(CoachPrivacy.hasAIConsent(cfg(.custom, "https://b.example/v1"), defaults: ud))
    }

    func testDefaultBuildExcludesInternalKBAndRealPersonPrompt() {
        XCTAssertNil(Bundle.main.url(forResource: "coach-kb-internal", withExtension: "json"))
        XCTAssertNil(Bundle.main.url(forResource: "coach-kb", withExtension: "json"))
        let prompt = CoachClient.systemPrompt(mode: .coach, profile: [], hits: [])
        XCTAssertTrue(prompt.contains("不是真人"), "送审版 systemPrompt 应声明虚拟教练（不是真人）")
        for banned in ["史蒂夫", "Steve 张", "狼窝"] {
            XCTAssertFalse(prompt.contains(banned), "送审版 systemPrompt 不应包含 \(banned)")
        }
    }

    func testNickFilterAcceptsValidAndRejectsInvalidNames() {
        XCTAssertTrue(NickFilter.isValidNickname("X"))
        XCTAssertTrue(NickFilter.isValidNickname("Alex"))
        XCTAssertTrue(NickFilter.isValidNickname("力量小铁"))
        XCTAssertFalse(NickFilter.isValidNickname(""))
        XCTAssertFalse(NickFilter.isValidNickname("   "))
        XCTAssertFalse(NickFilter.isValidNickname("12345678901234567")) // 17 chars > 16
        XCTAssertFalse(NickFilter.isValidNickname("https://spam.com"))
        XCTAssertFalse(NickFilter.isValidNickname("加微信abc123"))
        XCTAssertFalse(NickFilter.isValidNickname("联系13800138000"))
        XCTAssertFalse(NickFilter.isValidNickname("操你"))
        XCTAssertFalse(NickFilter.isValidNickname("fuckyou"))

        XCTAssertTrue(NickFilter.isValidGymName("Iron Lab"))
        XCTAssertTrue(NickFilter.isValidGymName("市体育馆力量房"))
        XCTAssertFalse(NickFilter.isValidGymName("http://ad.cn"))
        XCTAssertFalse(NickFilter.isValidGymName("加vx领课"))
    }

    @MainActor
    func testBlockAndUnblockUser() {
        let gs = GymStore.shared
        let target = "test-blocked-uid-123"
        gs.unblockUser(target)
        XCTAssertFalse(gs.isBlocked(target))

        gs.blockUser(uid: target, nick: "BadUser")
        XCTAssertTrue(gs.isBlocked(target))
        XCTAssertEqual(gs.blockedNames[target], "BadUser")

        gs.unblockUser(target)
        XCTAssertFalse(gs.isBlocked(target))
        XCTAssertNil(gs.blockedNames[target])
    }

    func testPrivacyManifestPresentAndConfigured() throws {
        let url = Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy")
        XCTAssertNotNil(url, "主 App 必须包含 PrivacyInfo.xcprivacy")
        if let url {
            let data = try Data(contentsOf: url)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            XCTAssertEqual(plist?["NSPrivacyTracking"] as? Bool, false)
            let apis = plist?["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
            let hasUserDefaults = apis.contains {
                ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults"
                    && (($0["NSPrivacyAccessedAPITypeReasons"] as? [String])?.contains("CA92.1") == true)
            }
            XCTAssertTrue(hasUserDefaults, "PrivacyInfo 必须声明 UserDefaults CA92.1")
            let collected = plist?["NSPrivacyCollectedDataTypes"] as? [[String: Any]] ?? []
            XCTAssertGreaterThanOrEqual(collected.count, 5)
        }
    }

    func testCoachKBExcludedFromMainAppBundleAndDoesNotCrash() {
        XCTAssertNil(
            Bundle.main.url(forResource: "coach-kb", withExtension: "json"),
            "主 App bundle 不应打包 coach-kb.json"
        )
        // 即使主 App 找不到知识库文件，也不会崩溃
        let hits = CoachKB.shared.search("卧推", topK: 3)
        XCTAssertGreaterThanOrEqual(hits.count, 0)
    }

    /// 上架版没地方填 key：AI 识别要直接让用户手动填，不能提示去大队长
    func testAIScanWithoutCoachFallsBackToManualEntry() async {
        do {
            _ = try await DietScan.analyzeWithAI(ocrText: "配料：燕麦", mode: .singleLabelOrIngredients)
            XCTFail("不应该联网")
        } catch {
            guard case DietScanError.aiParseFailed = error else { return XCTFail("\(error)") }
            XCTAssertFalse(error.localizedDescription.contains("大队长") || error.localizedDescription.contains("Coach"))
        }
    }

    /// 英文界面不能露出中文的参考来源
    func testHealthSourcesHaveEnglishNames() {
        let kb = HealthKB.shared
        XCTAssertFalse(kb.indicators.isEmpty)
        for meta in kb.indicators {
            for src in meta.sources {
                let en = src.nameEn ?? src.name
                XCTAssertNil(en.range(of: "\\p{Han}", options: .regularExpression), en)
            }
        }
    }

    func testDemoDataCompleteness() {
        let workouts = DemoData.buildWorkouts()
        XCTAssertGreaterThanOrEqual(workouts.count, 28, "应生成约 8 周的完整训练记录")
        XCTAssertTrue(workouts.contains { $0.date == DemoMode.fixedToday }, "应包含固定日期 2026-12-08 当天训练")

        let weights = DemoData.buildWeights()
        XCTAssertEqual(weights.first?.kg, 78.0)
        XCTAssertEqual(weights.last?.kg, 75.0)

        XCTAssertEqual(DemoData.followedRaceIDs.count, 3)

        let world = DemoData.buildGymWorld()
        XCTAssertFalse(world.gyms.isEmpty)
        XCTAssertTrue(world.gyms.allSatisfy { $0.dy == nil && $0.photos.isEmpty && $0.cover == nil })

        let res = DemoData.sampleResistanceResult()
        XCTAssertEqual(res.points.count, 21)
        XCTAssertNotNil(res.lengthenedMatch)
    }
}
