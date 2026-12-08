#if INTERNAL
import XCTest
@testable import XTraining

final class InternalBuildTests: XCTestCase {
    func testInternalFeatureFlagsEnabled() {
        XCTAssertTrue(FeatureFlags.isInternal)
        XCTAssertTrue(FeatureFlags.hotTab)
        XCTAssertTrue(FeatureFlags.coachChat)
        XCTAssertTrue(FeatureFlags.webSync)
        XCTAssertTrue(FeatureFlags.coach2)
        XCTAssertTrue(FeatureFlags.healthLab)
        XCTAssertTrue(FeatureFlags.diet)
    }

    func testInternalCoachKBLoadsFull971ChunksAndFindsVideoCommentSlices() {
        let kb = CoachKB.shared
        kb.load()
        XCTAssertEqual(kb.chunkCount, 971, "内部版应加载完整 971 切片知识库")
        let types = Set(kb.allChunks.map(\.type))
        XCTAssertTrue(types.contains("video"))
        XCTAssertTrue(types.contains("comment"))

        let hits = kb.search("卧推肩疼怎么办", topK: 5)
        XCTAssertEqual(hits.count, 5)
        let prompt = CoachClient.systemPrompt(mode: .coach, profile: [], hits: hits)
        XCTAssertFalse(prompt.contains("不是真人"))
        XCTAssertTrue(prompt.contains("你也以「大队长」自称"))
    }
}
#endif
