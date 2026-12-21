import Foundation

// MARK: - 联网搜索开关设置（DeepSeek / Gemini 默认开，其他服务商不支持）

enum CoachWebSettings {
    static func storageKey(for provider: CoachProvider) -> String {
        "xt.coach.web.\(provider.rawValue)"
    }

    static func supportsWeb(_ provider: CoachProvider) -> Bool {
        provider == .deepseek || provider == .gemini
    }

    static func isEnabled(for provider: CoachProvider, defaults: UserDefaults = .standard) -> Bool {
        guard supportsWeb(provider) else { return false }
        let key = storageKey(for: provider)
        if defaults.object(forKey: key) == nil { return true }
        return defaults.bool(forKey: key)
    }

    static func setEnabled(_ on: Bool, for provider: CoachProvider, defaults: UserDefaults = .standard) {
        guard supportsWeb(provider) else { return }
        defaults.set(on, forKey: storageKey(for: provider))
    }
}

// MARK: - 传输层协议与数据结构

struct CoachTurn: Codable, Equatable {
    var role: String        // "user" / "assistant"
    var content: String
    var raw: Data? = nil    // DeepSeek 多轮原样回传的 server_tool_calls JSON
}

enum CoachStreamEvent: Equatable {
    case text(String)           // 到目前为止的完整正文
    case thinking               // 正在思考（DeepSeek reasoning_content，不展示思考原文）
    case searching([String])    // 正在搜的关键词
    case reading(String)        // 正在读的网址
}

struct CoachRequestOptions: Equatable {
    var web: Bool = false
    var thinking: Bool = false
    var temperature: Double = 0.5
}

struct CoachWebSource: Hashable, Codable, Identifiable {
    var id: String { url }
    var url: String
    var title: String
    var site: String?

    var displayLabel: String {
        if let site = site?.trimmingCharacters(in: .whitespacesAndNewlines), !site.isEmpty {
            return site
        }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return String(t.prefix(24)) }
        return URL(string: url)?.host ?? url
    }
}

struct CoachReply: Equatable {
    var text: String
    var sources: [CoachWebSource] = []
    var searchSuggestionsHTML: String? = nil
    var raw: Data? = nil
    var fellBackOffline: Bool = false
}

struct CoachHTTPError: LocalizedError, Equatable {
    let statusCode: Int
    let body: String
    let friendlyMessage: String

    var isModelUnavailable: Bool {
        CoachTransportRunner.isModelUnavailable(statusCode: statusCode, body: body)
    }

    var errorDescription: String? { friendlyMessage }
}

protocol CoachTransport {
    func stream(
        system: String,
        history: [CoachTurn],
        web: Bool,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply

    func stream(
        system: String,
        history: [CoachTurn],
        options: CoachRequestOptions,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply
}

extension CoachTransport {
    func stream(
        system: String,
        history: [CoachTurn],
        options: CoachRequestOptions,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        try await stream(system: system, history: history, web: options.web, onEvent: onEvent)
    }
}

// MARK: - 400 自动降级重试（带工具请求返回 400 且非模型停用错误时，自动去掉工具重试一次并标「离线回答」）

enum CoachTransportRunner {
    static func streamWithFallback(
        transport: CoachTransport,
        system: String,
        history: [CoachTurn],
        web: Bool,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        try await streamWithFallback(
            transport: transport,
            system: system,
            history: history,
            options: CoachRequestOptions(web: web),
            onEvent: onEvent
        )
    }

    static func streamWithFallback(
        transport: CoachTransport,
        system: String,
        history: [CoachTurn],
        options: CoachRequestOptions,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        do {
            return try await transport.stream(system: system, history: history, options: options, onEvent: onEvent)
        } catch let httpErr as CoachHTTPError where options.web && httpErr.statusCode == 400 && !httpErr.isModelUnavailable {
            var offlineOpts = options
            offlineOpts.web = false
            var fallback = try await transport.stream(system: system, history: history, options: offlineOpts, onEvent: onEvent)
            fallback.fellBackOffline = true
            return fallback
        }
    }

    static func makeTransport(config: CoachConfig) -> CoachTransport {
        switch config.provider {
        case .deepseek:
            return DeepSeekTransport(config: config)
        case .gemini:
            return GeminiTransport(config: config)
        case .siliconflow, .openai, .custom:
            return OpenAICompatTransport(config: config)
        }
    }

    static func isModelUnavailable(statusCode: Int, body: String) -> Bool {
        (statusCode == 400 || statusCode == 404) && body.lowercased().contains("model")
    }

    static func friendlyHTTPMessage(_ code: Int, _ text: String, isChinese: Bool = AppLang.isChinese) -> String {
        if isModelUnavailable(statusCode: code, body: text) {
            return isChinese
                ? "这个模型已经停用了，去设置换一个"
                : String(localized: "This model is no longer available. Choose another model in Settings.")
        }
        switch code {
        case 401, 403: return String(localized: "Invalid API Key or unauthorized (\(code)). Check your key in settings.")
        case 402: return String(localized: "Insufficient API Key balance (402).")
        case 404: return String(localized: "Model or endpoint not found (404). Check your model name and base URL.")
        case 429: return String(localized: "Rate limit reached or quota exceeded (429). Try again shortly.")
        default: return String(localized: "Provider error \(code): \(String(text.prefix(160)))")
        }
    }

    static func hostDisplay(from urlString: String) -> String {
        guard let host = URL(string: urlString)?.host, !host.isEmpty else {
            return urlString
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

// MARK: - 1. OpenAI 兼容传输层（硅基流动 / OpenAI / 自定义，忽略 web 参数）

struct OpenAICompatTransport: CoachTransport {
    let config: CoachConfig

    static func buildRequest(
        config cfg: CoachConfig,
        system: String,
        history: [CoachTurn],
        temperature: Double = 0.5
    ) throws -> (URLRequest, [String: Any]) {
        guard cfg.ready,
              let url = URL(string: cfg.baseURL.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/+$", with: "", options: .regularExpression) + "/chat/completions") else {
            throw CoachError(message: String(localized: "Tap the key icon to add your own API Key (Gemini, DeepSeek, SiliconFlow, or OpenAI)."))
        }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !cfg.apiKey.isEmpty { req.setValue("Bearer " + cfg.apiKey, forHTTPHeaderField: "Authorization") }
        let msgs: [[String: String]] = [["role": "system", "content": system]] + history.suffix(30).map {
            ["role": $0.role, "content": $0.content]
        }
        let body: [String: Any] = ["model": cfg.model, "temperature": temperature, "stream": true, "messages": msgs]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return (req, body)
    }

    func stream(
        system: String,
        history: [CoachTurn],
        web: Bool,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        try await stream(system: system, history: history, options: CoachRequestOptions(web: web), onEvent: onEvent)
    }

    func stream(
        system: String,
        history: [CoachTurn],
        options: CoachRequestOptions,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        let (req, _) = try Self.buildRequest(config: config, system: system, history: history, temperature: options.temperature)
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw CoachError(message: String(localized: "No response received from provider."))
        }
        if http.statusCode != 200 {
            var text = ""
            for try await line in bytes.lines { text += line; if text.count > 300 { break } }
            throw CoachHTTPError(
                statusCode: http.statusCode,
                body: text,
                friendlyMessage: CoachTransportRunner.friendlyHTTPMessage(http.statusCode, text)
            )
        }
        var full = ""
        for try await raw in bytes.lines {
            try Task.checkCancellation()
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let d = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let tok = delta["content"] as? String, !tok.isEmpty else { continue }
            full += tok
            await onEvent(.text(full))
        }
        if full.isEmpty {
            throw CoachError(message: String(localized: "Provider returned no content. Try another model or retry later."))
        }
        return CoachReply(text: full)
    }
}

// MARK: - 2. DeepSeek 传输层（联网强制 deepseek-flash + deepseek_web_search / deepseek_read_url + server_tool_event）

struct DeepSeekTransport: CoachTransport {
    static let webModel = "deepseek-flash"
    let config: CoachConfig

    static func buildRequest(
        config cfg: CoachConfig,
        system: String,
        history: [CoachTurn],
        web: Bool,
        thinking: Bool = false,
        temperature: Double = 0.5
    ) throws -> (URLRequest, [String: Any]) {
        let cleanBase = cfg.baseURL.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        guard cfg.ready, let url = URL(string: cleanBase + "/chat/completions") else {
            throw CoachError(message: String(localized: "Tap the key icon to add your own API Key (Gemini, DeepSeek, SiliconFlow, or OpenAI)."))
        }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !cfg.apiKey.isEmpty {
            req.setValue("Bearer " + cfg.apiKey, forHTTPHeaderField: "Authorization")
        }

        var msgs: [[String: Any]] = [["role": "system", "content": system]]
        for turn in history.suffix(30) {
            var item: [String: Any] = ["role": turn.role, "content": turn.content]
            if turn.role == "assistant",
               let raw = turn.raw,
               let calls = try? JSONSerialization.jsonObject(with: raw) {
                item["server_tool_calls"] = calls
            }
            msgs.append(item)
        }

        var body: [String: Any] = [
            "model": web ? Self.webModel : cfg.model,
            "temperature": temperature,
            "stream": true,
            "messages": msgs,
        ]
        if web {
            body["tools"] = [
                ["type": "deepseek_web_search"],
                ["type": "deepseek_read_url"],
            ]
            // 严禁同时传 web_search_options（会导致 DeepSeek 400）
        }
        // deepseek-flash 默认开启思考；仅简单/闲聊关闭思考以加速响应，复杂问题无论是否联网均保留思考
        if !thinking {
            body["thinking"] = ["type": "disabled"]
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return (req, body)
    }

    func stream(
        system: String,
        history: [CoachTurn],
        web: Bool,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        try await stream(system: system, history: history, options: CoachRequestOptions(web: web), onEvent: onEvent)
    }

    func stream(
        system: String,
        history: [CoachTurn],
        options: CoachRequestOptions,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        let (req, _) = try Self.buildRequest(
            config: config,
            system: system,
            history: history,
            web: options.web,
            thinking: options.thinking,
            temperature: options.temperature
        )
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw CoachError(message: String(localized: "No response received from provider."))
        }
        if http.statusCode != 200 {
            var text = ""
            for try await line in bytes.lines { text += line; if text.count > 300 { break } }
            throw CoachHTTPError(
                statusCode: http.statusCode,
                body: text,
                friendlyMessage: CoachTransportRunner.friendlyHTTPMessage(http.statusCode, text)
            )
        }

        var parser = DeepSeekSSEParser()
        for try await raw in bytes.lines {
            try Task.checkCancellation()
            let events = parser.feedLine(raw)
            for ev in events {
                await onEvent(ev)
            }
        }
        let reply = parser.finalize()
        if reply.text.isEmpty {
            throw CoachError(message: String(localized: "Provider returned no content. Try another model or retry later."))
        }
        return reply
    }
}

/// 纯函数状态机：解析 DeepSeek SSE（delta.content + server_tool_event + 结尾 annotations/server_tool_calls）
struct DeepSeekSSEParser {
    struct CitationSpan: Equatable {
        var url: String
        var title: String
        var startScalarIndex: Int
        var endScalarIndex: Int
    }

    private(set) var fullText = ""
    private(set) var sources: [CoachWebSource] = []
    private(set) var citations: [CitationSpan] = []
    private(set) var rawServerToolCalls: Data? = nil
    private var seenURLs = Set<String>()
    private var emittedThinking = false

    mutating func feedLine(_ rawLine: String) -> [CoachStreamEvent] {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" || payload.isEmpty { return [] }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first else {
            return []
        }

        var events: [CoachStreamEvent] = []

        // 1) server_tool_event（正在搜索 / 正在读网页）
        if let ste = first["server_tool_event"] as? [String: Any],
           let evType = ste["type"] as? String,
           evType == "call_started",
           let call = ste["call"] as? [String: Any],
           let action = call["action"] as? [String: Any] {
            if let queries = action["queries"] as? [String], !queries.isEmpty {
                events.append(.searching(queries))
            } else if let q = action["query"] as? String, !q.isEmpty {
                events.append(.searching([q]))
            }
            if let urlStr = action["url"] as? String, !urlStr.isEmpty {
                events.append(.reading(urlStr))
            }
        }

        // 2) delta.reasoning_content（仅触发「正在想…」，不展示思考原文）+ delta.content + annotations + server_tool_calls
        if let delta = first["delta"] as? [String: Any] {
            if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty, fullText.isEmpty, !emittedThinking {
                emittedThinking = true
                events.append(.thinking)
            }
            if let tok = delta["content"] as? String, !tok.isEmpty {
                fullText += tok
                events.append(.text(fullText))
            }
            if let annotations = delta["annotations"] as? [[String: Any]] {
                extractAnnotations(annotations)
            }
            if let toolCalls = delta["server_tool_calls"] as? [[String: Any]], !toolCalls.isEmpty {
                extractServerToolCalls(toolCalls)
            }
        }

        // 兼容放在 choice 顶层的 server_tool_calls / annotations
        if let annotations = first["annotations"] as? [[String: Any]] {
            extractAnnotations(annotations)
        }
        if let toolCalls = first["server_tool_calls"] as? [[String: Any]], !toolCalls.isEmpty {
            extractServerToolCalls(toolCalls)
        }

        return events
    }

    mutating func feedSSE(_ sseText: String) -> [CoachStreamEvent] {
        var all: [CoachStreamEvent] = []
        for line in sseText.components(separatedBy: .newlines) {
            all.append(contentsOf: feedLine(line))
        }
        return all
    }

    func finalize() -> CoachReply {
        CoachReply(text: fullText, sources: sources, searchSuggestionsHTML: nil, raw: rawServerToolCalls, fellBackOffline: false)
    }

    /// 按 Unicode 码点（unicodeScalars）切片，确保中文正文的 url_citation 索引精确
    static func extractScalarSlice(_ text: String, start: Int, end: Int) -> String? {
        let scalars = text.unicodeScalars
        guard start >= 0, end >= start, end <= scalars.count else { return nil }
        let startIdx = scalars.index(scalars.startIndex, offsetBy: start)
        let endIdx = scalars.index(scalars.startIndex, offsetBy: end)
        return String(scalars[startIdx..<endIdx])
    }

    private mutating func extractAnnotations(_ annotations: [[String: Any]]) {
        for ann in annotations {
            let type = (ann["type"] as? String)?.lowercased()
            guard type == "url_citation" else { continue }
            let inner = (ann["url_citation"] as? [String: Any]) ?? ann
            guard let url = (inner["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !url.isEmpty else { continue }
            let title = (inner["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let site = (inner["site_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let s = inner["start_index"] as? Int, let e = inner["end_index"] as? Int {
                citations.append(CitationSpan(url: url, title: title, startScalarIndex: s, endScalarIndex: e))
            }
            addSource(url: url, title: title, site: site)
        }
    }

    private mutating func extractServerToolCalls(_ calls: [[String: Any]]) {
        if let encoded = try? JSONSerialization.data(withJSONObject: calls) {
            rawServerToolCalls = encoded
        }
        for call in calls {
            let candidates = (call["sources"] as? [[String: Any]])
                ?? ((call["result"] as? [String: Any])?["sources"] as? [[String: Any]])
                ?? []
            for src in candidates {
                guard let url = (src["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !url.isEmpty else { continue }
                let title = (src["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let site = (src["site_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                addSource(url: url, title: title, site: site)
            }
        }
    }

    private mutating func addSource(url: String, title: String, site: String?) {
        if let idx = sources.firstIndex(where: { $0.url == url }) {
            // 补齐之前缺的 title 或 site
            if sources[idx].title.isEmpty && !title.isEmpty { sources[idx].title = title }
            if (sources[idx].site == nil || sources[idx].site?.isEmpty == true), let site, !site.isEmpty {
                sources[idx].site = site
            }
            return
        }
        seenURLs.insert(url)
        sources.append(CoachWebSource(url: url, title: title, site: site?.isEmpty == true ? nil : site))
    }
}

// MARK: - 3. Gemini 原生 Interactions API 传输层（/v1beta/interactions + store:false + google_search）

struct GeminiTransport: CoachTransport {
    static let endpointURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    static let apiRevision = "2026-05-20"
    let config: CoachConfig

    static func buildRequest(
        config cfg: CoachConfig,
        system: String,
        history: [CoachTurn],
        web: Bool,
        temperature: Double = 0.5
    ) throws -> (URLRequest, [String: Any]) {
        guard cfg.ready else {
            throw CoachError(message: String(localized: "Tap the key icon to add your own API Key (Gemini, DeepSeek, SiliconFlow, or OpenAI)."))
        }
        var req = URLRequest(url: Self.endpointURL, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue(cfg.apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.setValue(Self.apiRevision, forHTTPHeaderField: "Api-Revision")

        // 因为 store: false，每次请求携带完整多轮历史
        let inputTurns: [[String: Any]] = history.suffix(30).map { turn in
            let geminiRole = turn.role == "assistant" ? "model" : "user"
            return [
                "role": geminiRole,
                "content": [["type": "text", "text": turn.content]],
            ]
        }

        var body: [String: Any] = [
            "model": cfg.model,
            "system_instruction": system,
            "input": inputTurns,
            "generation_config": ["temperature": temperature],
            "store": false,
            "stream": true,
        ]
        if web {
            body["tools"] = [["type": "google_search"]]
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return (req, body)
    }

    func stream(
        system: String,
        history: [CoachTurn],
        web: Bool,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        try await stream(system: system, history: history, options: CoachRequestOptions(web: web), onEvent: onEvent)
    }

    func stream(
        system: String,
        history: [CoachTurn],
        options: CoachRequestOptions,
        onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
    ) async throws -> CoachReply {
        let (req, _) = try Self.buildRequest(config: config, system: system, history: history, web: options.web, temperature: options.temperature)
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw CoachError(message: String(localized: "No response received from provider."))
        }
        if http.statusCode != 200 {
            var text = ""
            for try await line in bytes.lines { text += line; if text.count > 300 { break } }
            throw CoachHTTPError(
                statusCode: http.statusCode,
                body: text,
                friendlyMessage: CoachTransportRunner.friendlyHTTPMessage(http.statusCode, text)
            )
        }

        var parser = GeminiInteractionsSSEParser()
        for try await raw in bytes.lines {
            try Task.checkCancellation()
            let events = parser.feedLine(raw)
            for ev in events {
                await onEvent(ev)
            }
        }
        let reply = parser.finalize()
        if reply.text.isEmpty {
            throw CoachError(message: String(localized: "Provider returned no content. Try another model or retry later."))
        }
        return reply
    }
}

/// 纯函数状态机：解析 Gemini Interactions API SSE（step.start / step.delta / model_output annotations / google_search_result）
struct GeminiInteractionsSSEParser {
    private(set) var fullText = ""
    private(set) var sources: [CoachWebSource] = []
    private(set) var searchSuggestionsHTML: String? = nil

    mutating func feedLine(_ rawLine: String) -> [CoachStreamEvent] {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" || payload.isEmpty { return [] }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var events: [CoachStreamEvent] = []
        let eventType = (obj["event_type"] as? String)?.lowercased() ?? ""

        // 1) step.start：识别 google_search_call / google_search_result
        if eventType == "step.start", let step = obj["step"] as? [String: Any] {
            let stepType = (step["type"] as? String)?.lowercased() ?? ""
            if stepType == "google_search_call" {
                let args = step["arguments"] as? [String: Any]
                if let queries = args?["queries"] as? [String], !queries.isEmpty {
                    events.append(.searching(queries))
                } else if let q = args?["query"] as? String, !q.isEmpty {
                    events.append(.searching([q]))
                }
            }
            inspectStep(step)
        }

        // 2) step.delta：增量文字、annotations 或 search_suggestions
        if eventType == "step.delta", let delta = obj["delta"] as? [String: Any] {
            let deltaType = (delta["type"] as? String)?.lowercased() ?? ""
            if deltaType == "text", let tok = delta["text"] as? String, !tok.isEmpty {
                fullText += tok
                events.append(.text(fullText))
            }
            if let anns = delta["annotations"] as? [[String: Any]] {
                extractAnnotations(anns)
            }
            if let sug = extractSuggestionsHTML(from: delta) {
                searchSuggestionsHTML = sug
            }
        }

        // 3) step.stop / interaction.completed / 完整 step 数组：提取 model_output annotations 与 search_suggestions
        if let step = obj["step"] as? [String: Any] {
            inspectStep(step)
        }
        if let interaction = obj["interaction"] as? [String: Any],
           let steps = interaction["steps"] as? [[String: Any]] {
            for s in steps { inspectStep(s) }
        }
        if let steps = obj["steps"] as? [[String: Any]] {
            for s in steps { inspectStep(s) }
        }

        return events
    }

    mutating func feedSSE(_ sseText: String) -> [CoachStreamEvent] {
        var all: [CoachStreamEvent] = []
        for line in sseText.components(separatedBy: .newlines) {
            all.append(contentsOf: feedLine(line))
        }
        return all
    }

    func finalize() -> CoachReply {
        CoachReply(
            text: fullText,
            sources: sources,
            searchSuggestionsHTML: searchSuggestionsHTML,
            raw: nil,
            fellBackOffline: false
        )
    }

    private mutating func inspectStep(_ step: [String: Any]) {
        let stepType = (step["type"] as? String)?.lowercased() ?? ""
        if stepType == "google_search_result" {
            if let sug = extractSuggestionsHTML(from: step) {
                searchSuggestionsHTML = sug
            }
            if let result = step["result"] as? [String: Any], let sug = extractSuggestionsHTML(from: result) {
                searchSuggestionsHTML = sug
            }
            if let results = step["results"] as? [[String: Any]] {
                for r in results {
                    if let url = (r["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
                        let title = (r["title"] as? String) ?? ""
                        addSource(url: url, title: title, site: nil)
                    }
                }
            }
        }
        if stepType == "model_output" || step["content"] != nil || step["outputs"] != nil {
            let blocks = (step["content"] as? [[String: Any]]) ?? (step["outputs"] as? [[String: Any]]) ?? []
            for blk in blocks {
                if let anns = blk["annotations"] as? [[String: Any]] {
                    extractAnnotations(anns)
                }
            }
            if let anns = step["annotations"] as? [[String: Any]] {
                extractAnnotations(anns)
            }
        }
    }

    private func extractSuggestionsHTML(from dict: [String: Any]) -> String? {
        if let html = dict["search_suggestions"] as? String, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return html
        }
        if let sugObj = dict["search_suggestions"] as? [String: Any],
           let html = (sugObj["rendered_content"] as? String) ?? (sugObj["html"] as? String),
           !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return html
        }
        if let html = dict["rendered_content"] as? String, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return html
        }
        return nil
    }

    private mutating func extractAnnotations(_ anns: [[String: Any]]) {
        for ann in anns {
            let type = (ann["type"] as? String)?.lowercased()
            guard type == "url_citation" else { continue }
            let inner = (ann["url_citation"] as? [String: Any]) ?? ann
            guard let url = (inner["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !url.isEmpty else { continue }
            let title = (inner["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let site = (inner["site_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            addSource(url: url, title: title, site: site)
        }
    }

    private mutating func addSource(url: String, title: String, site: String?) {
        if let idx = sources.firstIndex(where: { $0.url == url }) {
            if sources[idx].title.isEmpty && !title.isEmpty { sources[idx].title = title }
            return
        }
        sources.append(CoachWebSource(url: url, title: title, site: site?.isEmpty == true ? nil : site))
    }
}
