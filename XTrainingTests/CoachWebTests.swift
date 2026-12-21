import XCTest
@testable import XTraining

// 大队长联网搜索（coach-web，对应 docs/coach-v1/PLAN.md 第 5 步 + 单测第 8–10 条）
final class CoachWebTests: XCTestCase {

    // MARK: - 8. 联网请求体：DeepSeek 开/关联网 & Gemini 开/关联网

    func testDeepSeekAndGeminiWebRequestPayloads() throws {
        let dsCfg = CoachConfig(
            provider: .deepseek,
            baseURL: CoachProvider.deepseek.baseURL,
            model: "deepseek-chat",
            apiKey: "sk-deepseek-test"
        )
        let prevToolCalls = try JSONSerialization.data(withJSONObject: [
            ["id": "call_1", "type": "deepseek_web_search", "sources": [["url": "https://pubmed.ncbi.nlm.nih.gov/1", "title": "Study 1"]]]
        ])
        let history = [
            CoachTurn(role: "user", content: "2026 年肌酸有什么新研究？"),
            CoachTurn(role: "assistant", content: "有几篇新综述。", raw: prevToolCalls),
            CoachTurn(role: "user", content: "那推荐剂量变了吗？"),
        ]

        // DeepSeek 开联网：deepseek-flash + 两个工具 + thinking disabled + 无 web_search_options + 回传 server_tool_calls
        let (dsWebReq, dsWebBody) = try DeepSeekTransport.buildRequest(
            config: dsCfg,
            system: "你是大队长",
            history: history,
            web: true
        )
        XCTAssertEqual(dsWebReq.url?.absoluteString, "https://api.deepseek.com/v1/chat/completions")
        XCTAssertEqual(dsWebBody["model"] as? String, "deepseek-flash")
        XCTAssertNil(dsWebBody["web_search_options"], "严禁同时传 web_search_options")
        let dsTools = (dsWebBody["tools"] as? [[String: String]])?.compactMap { $0["type"] } ?? []
        XCTAssertEqual(dsTools, ["deepseek_web_search", "deepseek_read_url"])
        let thinking = dsWebBody["thinking"] as? [String: String]
        XCTAssertEqual(thinking?["type"], "disabled")
        let dsMsgs = dsWebBody["messages"] as? [[String: Any]] ?? []
        XCTAssertNotNil(dsMsgs.first(where: { ($0["role"] as? String) == "assistant" })?["server_tool_calls"], "多轮应原样回传 server_tool_calls")

        // DeepSeek 关联网：原模型名，无 tools；简单问题关闭思考，复杂问题打开思考
        let (_, dsOffBody) = try DeepSeekTransport.buildRequest(
            config: dsCfg,
            system: "你是大队长",
            history: history,
            web: false,
            thinking: false
        )
        XCTAssertEqual(dsOffBody["model"] as? String, "deepseek-chat")
        XCTAssertNil(dsOffBody["tools"])
        XCTAssertEqual((dsOffBody["thinking"] as? [String: String])?["type"], "disabled")

        let (_, dsComplexOffBody) = try DeepSeekTransport.buildRequest(
            config: dsCfg,
            system: "你是大队长",
            history: history,
            web: false,
            thinking: true
        )
        XCTAssertNil(dsComplexOffBody["thinking"])

        // Gemini 开联网：原生 /v1beta/interactions + x-goog-api-key + Api-Revision + store:false + google_search
        let gemCfg = CoachConfig(
            provider: .gemini,
            baseURL: CoachProvider.gemini.baseURL,
            model: "gemini-3.5-flash-lite",
            apiKey: "AIza-test-key"
        )
        let (gemWebReq, gemWebBody) = try GeminiTransport.buildRequest(
            config: gemCfg,
            system: "你是大队长",
            history: history,
            web: true
        )
        XCTAssertEqual(gemWebReq.url?.absoluteString, "https://generativelanguage.googleapis.com/v1beta/interactions")
        XCTAssertEqual(gemWebReq.value(forHTTPHeaderField: "x-goog-api-key"), "AIza-test-key")
        XCTAssertEqual(gemWebReq.value(forHTTPHeaderField: "Api-Revision"), "2026-05-20")
        XCTAssertEqual(gemWebBody["store"] as? Bool, false)
        XCTAssertEqual(gemWebBody["stream"] as? Bool, true)
        XCTAssertEqual(gemWebBody["model"] as? String, "gemini-3.5-flash-lite")
        let gemTools = (gemWebBody["tools"] as? [[String: String]])?.compactMap { $0["type"] } ?? []
        XCTAssertEqual(gemTools, ["google_search"])

        // Gemini 关联网：无 tools，依然 store:false
        let (_, gemOffBody) = try GeminiTransport.buildRequest(
            config: gemCfg,
            system: "你是大队长",
            history: history,
            web: false
        )
        XCTAssertEqual(gemOffBody["store"] as? Bool, false)
        XCTAssertNil(gemOffBody["tools"])
    }

    // MARK: - 9. 流式解析：DeepSeek & Gemini 写死 SSE 样例 + 中文码点 citation 索引

    func testDeepSeekSSEParsingAndUnicodeScalarCitations() {
        let sse = """
        data: {"choices":[{"index":0,"delta":{},"server_tool_event":{"type":"call_started","call":{"type":"deepseek_web_search","action":{"queries":["2026 肌酸新研究","creatine cognitive 2026"]}}}}]}

        data: {"choices":[{"index":0,"delta":{},"server_tool_event":{"type":"call_started","call":{"type":"deepseek_read_url","action":{"url":"https://pubmed.ncbi.nlm.nih.gov/2026"}}}}]}

        data: {"choices":[{"index":0,"delta":{"content":"最新研究显示，"}}]}

        data: {"choices":[{"index":0,"delta":{"content":"肌酸能改善熬夜认知。"}}]}

        data: {"choices":[{"index":0,"finish_reason":"stop","delta":{"annotations":[{"type":"url_citation","url_citation":{"url":"https://pubmed.ncbi.nlm.nih.gov/2026","title":"Creatine 2026","site_name":"PubMed","start_index":7,"end_index":16}}],"server_tool_calls":[{"id":"stc_1","type":"deepseek_web_search","sources":[{"url":"https://pubmed.ncbi.nlm.nih.gov/2026","title":"Creatine 2026","site_name":"PubMed"},{"url":"https://examine.com/creatine","title":"Examine Creatine","site_name":"Examine"}]}]}}]}

        data: [DONE]
        """

        var parser = DeepSeekSSEParser()
        let events = parser.feedSSE(sse)
        let reply = parser.finalize()

        XCTAssertTrue(events.contains(.searching(["2026 肌酸新研究", "creatine cognitive 2026"])))
        XCTAssertTrue(events.contains(.reading("https://pubmed.ncbi.nlm.nih.gov/2026")))
        XCTAssertEqual(reply.text, "最新研究显示，肌酸能改善熬夜认知。")
        XCTAssertEqual(reply.sources.count, 2)
        XCTAssertEqual(reply.sources[0].site, "PubMed")
        XCTAssertEqual(reply.sources[1].site, "Examine")
        XCTAssertNotNil(reply.raw, "应保存 server_tool_calls 原样数据用于下一轮回传")

        // 中文正文按 Unicode 码点切片验证：索引 7..<16 = "肌酸能改善熬夜认知"
        XCTAssertEqual(parser.citations.count, 1)
        let span = parser.citations[0]
        let cited = DeepSeekSSEParser.extractScalarSlice(reply.text, start: span.startScalarIndex, end: span.endScalarIndex)
        XCTAssertEqual(cited, "肌酸能改善熬夜认知")
    }

    func testGeminiInteractionsSSEParsingAndSearchSuggestions() {
        let sse = """
        data: {"event_type":"step.start","step":{"type":"google_search_call","arguments":{"queries":["2026 creatine research"]}}}

        data: {"event_type":"step.stop","step":{"type":"google_search_result","search_suggestions":"<div class='chip'>2026 creatine</div>"}}

        data: {"event_type":"step.delta","delta":{"type":"text","text":"根据 2026 年最新研究，"}}

        data: {"event_type":"step.delta","delta":{"type":"text","text":"每日 3-5g 一水肌酸依旧有效。"}}

        data: {"event_type":"step.stop","step":{"type":"model_output","content":[{"type":"text","text":"根据 2026 年最新研究，每日 3-5g 一水肌酸依旧有效。","annotations":[{"type":"url_citation","url":"https://jissn.biomedcentral.com/2026","title":"JISSN 2026"}]}]}}

        data: [DONE]
        """

        var parser = GeminiInteractionsSSEParser()
        let events = parser.feedSSE(sse)
        let reply = parser.finalize()

        XCTAssertTrue(events.contains(.searching(["2026 creatine research"])))
        XCTAssertEqual(reply.text, "根据 2026 年最新研究，每日 3-5g 一水肌酸依旧有效。")
        XCTAssertEqual(reply.sources.count, 1)
        XCTAssertEqual(reply.sources[0].url, "https://jissn.biomedcentral.com/2026")
        XCTAssertEqual(reply.sources[0].title, "JISSN 2026")
        XCTAssertEqual(reply.searchSuggestionsHTML, "<div class='chip'>2026 creatine</div>")
    }

    // MARK: - 10. 400 兜底：模拟带工具请求 400，去掉工具重试一次并标记「离线回答」

    func testHTTP400WithToolsFallsBackToOfflineRetry() async throws {
        final class MockTransport: CoachTransport {
            var calls: [Bool] = []
            func stream(
                system: String,
                history: [CoachTurn],
                web: Bool,
                onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
            ) async throws -> CoachReply {
                calls.append(web)
                if web {
                    throw CoachHTTPError(statusCode: 400, body: "tools not supported", friendlyMessage: "400")
                }
                await onEvent(.text("这是离线重试后的回答。"))
                return CoachReply(text: "这是离线重试后的回答。")
            }
        }

        let mock = MockTransport()
        let reply = try await CoachTransportRunner.streamWithFallback(
            transport: mock,
            system: "sys",
            history: [CoachTurn(role: "user", content: "测试")],
            web: true
        ) { _ in }

        XCTAssertEqual(mock.calls, [true, false], "第一次带工具 400 后应自动以 web=false 重试一次")
        XCTAssertTrue(reply.fellBackOffline, "兜底成功后必须标记 fellBackOffline = true")
        XCTAssertEqual(reply.text, "这是离线重试后的回答。")
    }

    // MARK: - 开关支持与隐私提示词校验

    func testWebSettingsProviderSupportAndSystemPromptPrivacyRules() {
        let suiteName = "CoachWebTests.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        XCTAssertTrue(CoachWebSettings.supportsWeb(.deepseek))
        XCTAssertTrue(CoachWebSettings.supportsWeb(.gemini))
        XCTAssertFalse(CoachWebSettings.supportsWeb(.siliconflow))
        XCTAssertFalse(CoachWebSettings.supportsWeb(.openai))
        XCTAssertFalse(CoachWebSettings.supportsWeb(.custom))

        // 默认开
        XCTAssertTrue(CoachWebSettings.isEnabled(for: .deepseek, defaults: ud))
        XCTAssertTrue(CoachWebSettings.isEnabled(for: .gemini, defaults: ud))
        XCTAssertFalse(CoachWebSettings.isEnabled(for: .openai, defaults: ud))

        // 可关闭
        CoachWebSettings.setEnabled(false, for: .deepseek, defaults: ud)
        XCTAssertFalse(CoachWebSettings.isEnabled(for: .deepseek, defaults: ud))

        // 系统提示词在 webEnabled=true 时带隐私搜索约束（仅内部版/coachChat 开启时注入）
        if FeatureFlags.coachChat {
            let prompt = CoachClient.systemPrompt(mode: .coach, profile: [], hits: [], webEnabled: true)
            XCTAssertTrue(prompt.contains("搜索关键词里严禁携带用户的体重、伤病、体检数值"))
            XCTAssertTrue(prompt.contains("问用户自己的训练、饮食"))
        }
    }
}
