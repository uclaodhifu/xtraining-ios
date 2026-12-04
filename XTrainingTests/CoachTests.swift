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
        XCTAssertFalse(kb.corePrompt.isEmpty, "coach-kb.json 没打进 App")
        XCTAssertFalse(hits.isEmpty)
        XCTAssertLessThanOrEqual(hits.count, 5)
        // 同一个标题最多两条
        let titles = Dictionary(grouping: hits, by: \.title)
        XCTAssertTrue(titles.values.allSatisfy { $0.count <= 2 })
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
