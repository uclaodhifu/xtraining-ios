import XCTest
@testable import XTraining

// 大队长原创循证知识库专项验收测试
final class CoachKBV6Tests: XCTestCase {
    func testVersionAndChunkCount() {
        let kb = CoachKB.shared
        kb.load()
        XCTAssertEqual(kb.version, "7.0.0")
        XCTAssertGreaterThanOrEqual(kb.chunkCount, 70)
        XCTAssertLessThan(kb.corePrompt.count, 2000)
        XCTAssertEqual(CoachKB.boost(for: "guide"), 1.4)
        // 主 App 排除 coach-kb.json（只在测试 bundle 中可用）
        XCTAssertNil(Bundle.main.url(forResource: "coach-kb", withExtension: "json"), "主 App 不应打包 coach-kb.json")
    }

    func testNoThirdPartyPersonaOrVideoCommentChunks() throws {
        let kb = CoachKB.shared
        kb.load()
        let allowedTypes: Set<String> = ["core", "paper", "guide"]
        for ch in kb.allChunks {
            XCTAssertTrue(allowedTypes.contains(ch.type), "不应存在非循证类型切片：\(ch.id) (\(ch.type))")
        }
        let testBundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(testBundle.url(forResource: "coach-kb", withExtension: "json"))
        let raw = try String(contentsOf: url, encoding: .utf8)
        let lower = raw.lowercased()
        for banned in ["史蒂夫", "steve", "狼窝", "wolf", "肌肉播客"] {
            XCTAssertFalse(lower.contains(banned.lowercased()), "coach-kb.json 不应包含禁用词：\(banned)")
        }
    }

    func testLegacyChunkDecodesWithoutTagsOrSource() throws {
        let json = """
        {"id":"c_legacy_0","type":"core","title":"核心卡片 · 测试","text":"老格式没有 tags 和 source 也要能正常解码。"}
        """
        let chunk = try JSONDecoder().decode(CoachChunk.self, from: Data(json.utf8))
        XCTAssertEqual(chunk.id, "c_legacy_0")
        XCTAssertNil(chunk.tags)
        XCTAssertNil(chunk.source)
    }

    func testAllPapersAndGuidesHaveHttpsSourceURL() {
        let kb = CoachKB.shared
        let refs = kb.allChunks.filter { $0.type == "paper" || $0.type == "guide" }
        XCTAssertGreaterThanOrEqual(refs.count, 50, "应包含 43 篇 paper + 9 篇 guide")
        for item in refs {
            let url = item.source?.url ?? ""
            XCTAssertTrue(url.hasPrefix("https://"), "缺少合法 https 出处：\(item.id) - \(item.title)")
            XCTAssertFalse((item.source?.citation ?? "").isEmpty, "缺少 citation：\(item.id)")
        }
    }

    func testSynonymExpansionFindsFatLossForDiaoCheng() {
        let hits = CoachKB.shared.search("怎么掉秤", topK: 5)
        XCTAssertFalse(hits.isEmpty)
        XCTAssertTrue(
            hits.contains { ($0.title + $0.text + ($0.tags ?? []).joined()).contains("减脂") },
            "search(\"怎么掉秤\") 应通过同义词命中含「减脂」的切片"
        )
    }

    func testSystemPromptIncludesSourceCitationAndAntiHallucinationRule() {
        let hit = CoachHit(
            id: "p_test_1",
            title: "权威指南 · ISSN 肌酸立场声明（2017）",
            type: "guide",
            text: "每天 3-5g 一水肌酸即可饱和。",
            score: 10.0,
            tags: ["肌酸"],
            source: CoachSource(kind: "doi", url: "https://doi.org/10.1186/s12970-017-0173-z", citation: "Kreider et al. JISSN. 2017;14:18", date: "2017-06")
        )
        let prompt = CoachClient.systemPrompt(mode: .coach, profile: [], hits: [hit])
        XCTAssertTrue(prompt.contains("出处：Kreider et al. JISSN. 2017;14:18"))
        XCTAssertTrue(prompt.contains("不得自己编造论文名或数据"))
    }

    // 15 道固定问答命中题（全部只命中 paper / guide / core）
    func testFifteenFixedQuestions() {
        let kb = CoachKB.shared
        let allowed: Set<String> = ["core", "paper", "guide"]

        func hitMatches(_ hit: CoachHit, any keywords: [String]) -> Bool {
            guard allowed.contains(hit.type) else { return false }
            let blob = (hit.title + " " + hit.text + " " + (hit.tags ?? []).joined(separator: " ")).lowercased()
            return keywords.contains { blob.contains($0.lowercased()) }
        }

        // 1. 50 岁了还能练出肌肉吗 -> 中老年
        let h1 = kb.search("50 岁了还能练出肌肉吗", topK: 5)
        XCTAssertTrue(h1.contains { hitMatches($0, any: ["中老年"]) }, "题1未命中 中老年: \(h1.map(\.title))")

        // 2. 女生经期能不能练腿 -> 月经 / 女性
        let h2 = kb.search("女生经期能不能练腿", topK: 5)
        XCTAssertTrue(h2.contains { hitMatches($0, any: ["月经", "女性"]) }, "题2未命中 月经/女性: \(h2.map(\.title))")

        // 3. 跑步会不会影响增肌 -> 干扰 / 同期训练
        let h3 = kb.search("跑步会不会影响增肌", topK: 5)
        XCTAssertTrue(h3.contains { hitMatches($0, any: ["干扰", "同期训练"]) }, "题3未命中 干扰/同期训练: \(h3.map(\.title))")

        // 4. 能不能一边减脂一边增肌 -> 身体重组 / 增肌减脂
        let h4 = kb.search("能不能一边减脂一边增肌", topK: 5)
        XCTAssertTrue(h4.contains { hitMatches($0, any: ["身体重组", "增肌减脂"]) }, "题4未命中 身体重组/增肌减脂: \(h4.map(\.title))")

        // 5. 练完喝酒影响恢复吗 -> 酒精
        let h5 = kb.search("练完喝酒影响恢复吗", topK: 5)
        XCTAssertTrue(h5.contains { hitMatches($0, any: ["酒精"]) }, "题5未命中 酒精: \(h5.map(\.title))")

        // 6. 握力不行硬拉抓不住 -> 握力 / 前臂
        let h6 = kb.search("握力不行硬拉抓不住", topK: 5)
        XCTAssertTrue(h6.contains { hitMatches($0, any: ["握力", "前臂"]) }, "题6未命中 握力/前臂: \(h6.map(\.title))")

        // 7. 小腿怎么练都不长 -> 小腿
        let h7 = kb.search("小腿怎么练都不长", topK: 5)
        XCTAssertTrue(h7.contains { hitMatches($0, any: ["小腿"]) }, "题7未命中 小腿: \(h7.map(\.title))")

        // 8. 肌酸要不要冲击期 -> 肌酸（paper 或 guide）
        let h8 = kb.search("肌酸要不要冲击期", topK: 5)
        XCTAssertTrue(
            h8.contains { ($0.type == "paper" || $0.type == "guide") && hitMatches($0, any: ["肌酸"]) },
            "题8未命中 paper/guide 肌酸: \(h8.map { "\($0.type):\($0.title)" })"
        )

        // 9. 咖啡因训练前多少合适 -> 咖啡因
        let h9 = kb.search("咖啡因训练前多少合适", topK: 5)
        XCTAssertTrue(h9.contains { hitMatches($0, any: ["咖啡因"]) }, "题9未命中 咖啡因: \(h9.map(\.title))")

        // 10. 每组离力竭留几个 -> RIR
        let h10 = kb.search("每组离力竭留几个", topK: 5)
        XCTAssertTrue(h10.contains { hitMatches($0, any: ["RIR"]) }, "题10未命中 RIR: \(h10.map(\.title))")

        // 11. 刚进健身房第一周怎么练 -> 新手
        let h11 = kb.search("刚进健身房第一周怎么练", topK: 5)
        XCTAssertTrue(h11.contains { hitMatches($0, any: ["新手"]) }, "题11未命中 新手: \(h11.map(\.title))")

        // 12. 两周没练肌肉会掉吗 -> 停训
        let h12 = kb.search("两周没练肌肉会掉吗", topK: 5)
        XCTAssertTrue(h12.contains { hitMatches($0, any: ["停训"]) }, "题12未命中 停训: \(h12.map(\.title))")

        // 13. 每周练几组胸 -> 容量（命中 paper）
        let h13 = kb.search("每周练几组胸", topK: 5)
        XCTAssertTrue(
            h13.contains { $0.type == "paper" && hitMatches($0, any: ["容量"]) },
            "题13未命中 paper 容量: \(h13.map { "\($0.type):\($0.title)" })"
        )

        // 14. 酸痛是不是说明练到了 -> 第一条为 core
        let h14 = kb.search("酸痛是不是说明练到了", topK: 5)
        XCTAssertEqual(h14.first?.type, "core", "题14第一条应为 core，实际: \(h14.map { "\($0.type):\($0.title)" })")

        // 15. 一周有氧多少分钟够 -> 有氧 + WHO/ACSM
        let h15 = kb.search("一周有氧多少分钟够", topK: 5)
        XCTAssertTrue(
            h15.contains { hitMatches($0, any: ["有氧"]) && hitMatches($0, any: ["WHO", "ACSM"]) },
            "题15未命中 有氧+WHO/ACSM: \(h15.map(\.title))"
        )
    }

    func testLoadAndSearchPerformanceUnder300ms() {
        let start = CFAbsoluteTimeGetCurrent()
        CoachKB.shared.load()
        _ = CoachKB.shared.search("50岁中老年增肌和有氧怎么安排", topK: 5)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        XCTAssertLessThan(elapsedMs, 300.0, "load + search 耗时 \(elapsedMs) ms，超过 300 ms 上限")
    }
}
