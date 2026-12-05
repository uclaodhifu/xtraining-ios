import XCTest
@testable import XTraining

// 大队长：分词、BM25 检索、知识包能读到
final class CoachTests: XCTestCase {
    func testTokenizeChineseBigramsAndEnglish() {
        let t = CoachKB.tokenize("卧推 RPE8")
        XCTAssertEqual(t, ["卧", "卧推", "推", "rpe8"])
    }

    func testKnowledgeBaseLoadsAndSearches() {
        let kb = CoachKB.shared
        let hits = kb.search("每周训练容量 组数", topK: 5)
        XCTAssertEqual(kb.version, "6.0.0")
        XCTAssertEqual(kb.chunkCount, 971)
        XCTAssertFalse(kb.corePrompt.isEmpty, "coach-kb.json 没打进 App")
        XCTAssertLessThan(kb.corePrompt.count, 2000, "v5.0 常驻 corePrompt 应保持精简")
        XCTAssertFalse(hits.isEmpty)
        XCTAssertLessThanOrEqual(hits.count, 5)
        // v5.0 同标题去重（每个标题最多 1 条）
        let titles = Dictionary(grouping: hits, by: \.title)
        XCTAssertTrue(titles.values.allSatisfy { $0.count == 1 })
        // 容量问题应命中顶刊或核心卡片
        XCTAssertTrue(hits.contains { $0.type == "paper" })
        XCTAssertTrue(hits.contains { $0.type == "core" })
    }

    func testTypeBoostPrioritizesCoreCards() {
        XCTAssertGreaterThan(CoachKB.boost(for: "core"), CoachKB.boost(for: "paper"))
        XCTAssertGreaterThan(CoachKB.boost(for: "paper"), CoachKB.boost(for: "comment"))
        XCTAssertGreaterThan(CoachKB.boost(for: "comment"), CoachKB.boost(for: "video"))
        XCTAssertEqual(CoachKB.boost(for: "unknown"), 1.0)

        let topSetHits = CoachKB.shared.search("顶组 减负组", topK: 4)
        XCTAssertEqual(topSetHits.first?.type, "core")

        let domsHits = CoachKB.shared.search("酸痛 长肌肉", topK: 4)
        XCTAssertEqual(domsHits.first?.type, "core")
    }

    func testSystemPromptCarriesProfile() {
        let p = CoachClient.systemPrompt(mode: .plan, profile: [("近7天容量", "共 40 组"), ("空", " ")], hits: [])
        XCTAssertTrue(p.contains("大队长"))
        XCTAssertTrue(p.contains("近7天容量: 共 40 组"))
        XCTAssertFalse(p.contains("- 空"))
    }

    func testConfigReadyNeedsKey() {
        var c = CoachConfig(provider: .deepseek, baseURL: CoachProvider.deepseek.baseURL, model: "deepseek-chat", apiKey: "")
        XCTAssertFalse(c.ready)
        c.apiKey = "sk-test"
        XCTAssertTrue(c.ready)
    }
}
