import Foundation
import Security

// MARK: - 大队长：BYOK（自己填 API Key），App 直接连你选的服务商，不经过任何服务器

enum CoachProvider: String, CaseIterable, Identifiable {
    case gemini, deepseek, siliconflow, openai, custom
    var id: String { rawValue }
    var name: String {
        switch self {
        case .gemini: return "Google Gemini（有免费额度）"
        case .deepseek: return "DeepSeek（国内直连）"
        case .siliconflow: return "硅基流动（国内高速）"
        case .openai: return "OpenAI"
        case .custom: return "自定义（兼容 OpenAI 接口）"
        }
    }
    var short: String {
        switch self {
        case .gemini: return "Gemini"
        case .deepseek: return "DeepSeek"
        case .siliconflow: return "硅基流动"
        case .openai: return "OpenAI"
        case .custom: return "自定义"
        }
    }
    var baseURL: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .siliconflow: return "https://api.siliconflow.cn/v1"
        case .openai: return "https://api.openai.com/v1"
        case .custom: return ""
        }
    }
    var model: String {
        switch self {
        case .gemini: return "gemini-3.5-flash-lite"
        case .deepseek: return "deepseek-chat"
        case .siliconflow: return "Qwen/Qwen2.5-72B-Instruct"
        case .openai: return "gpt-4o-mini"
        case .custom: return ""
        }
    }
    var helpURL: URL? {
        switch self {
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")
        case .siliconflow: return URL(string: "https://cloud.siliconflow.cn/account/ak")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .custom: return nil
        }
    }
}

// 钥匙串：Key 只存这台设备，不进 iCloud 备份、不进 UserDefaults
enum Keychain {
    private static let service = "com.kaigreen.xtraining.coach"
    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ value: String, _ account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct CoachConfig: Equatable {
    var provider: CoachProvider
    var baseURL: String
    var model: String
    var apiKey: String

    static let providerKey = "xt.coach.provider"
    static func baseKey(_ p: CoachProvider) -> String { "xt.coach.base." + p.rawValue }
    static func modelKey(_ p: CoachProvider) -> String { "xt.coach.model." + p.rawValue }

    static func load(_ p: CoachProvider? = nil) -> CoachConfig {
        let ud = UserDefaults.standard
        let pv = p ?? CoachProvider(rawValue: ud.string(forKey: providerKey) ?? "") ?? .deepseek
        let base = ud.string(forKey: baseKey(pv)).flatMap { $0.isEmpty ? nil : $0 } ?? pv.baseURL
        let model = ud.string(forKey: modelKey(pv)).flatMap { $0.isEmpty ? nil : $0 } ?? pv.model
        return CoachConfig(provider: pv, baseURL: base, model: model, apiKey: Keychain.get("key." + pv.rawValue) ?? "")
    }
    func save() {
        let ud = UserDefaults.standard
        ud.set(provider.rawValue, forKey: CoachConfig.providerKey)
        ud.set(baseURL == provider.baseURL ? "" : baseURL, forKey: CoachConfig.baseKey(provider))
        ud.set(model == provider.model ? "" : model, forKey: CoachConfig.modelKey(provider))
        Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), "key." + provider.rawValue)
    }
    var ready: Bool {
        let local = baseURL.contains("127.0.0.1") || baseURL.contains("localhost")
        return URL(string: baseURL) != nil && !baseURL.isEmpty && !model.isEmpty && (!apiKey.isEmpty || local)
    }
    static var hasKey: Bool { load().ready }
}

enum CoachMode: String, CaseIterable, Identifiable {
    case coach, plan
    var id: String { rawValue }
    var name: String { self == .coach ? "动作问诊" : "训练计划" }
    var prompt: String {
        switch self {
        case .coach: return "【模式：1v1 铁馆毒舌问诊】严禁客服客套话！遇到伪科学、老派玄学或自我感动直接带刺反问怼醒对方，再甩物理直觉类比 + 底层力学机制 + 无痛落地方案（无痛永远排第一）。"
        case .plan: return "【模式：训练计划与容量审计】看到盲目堆组数直接开喷，结合 2025 Pelland(协同肌0.5组)、2026 Steele(9 vs 36组) 与顶组+减负组逻辑砍掉垃圾容量，给高效可持续计划。"
        }
    }
}

struct CoachError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum CoachClient {
    private static func sourceSuffix(for hit: CoachHit) -> String {
        guard let src = hit.source else { return "" }
        if let cite = src.citation, !cite.isEmpty {
            return "（出处：\(cite)）"
        }
        if src.kind == "douyin", let date = src.date, !date.isEmpty {
            return "（出处：抖音视频 \(date)）"
        }
        if let url = src.url, !url.isEmpty {
            return "（出处：\(url)）"
        }
        return ""
    }

    static func systemPrompt(mode: CoachMode, profile: [(String, String)], hits: [CoachHit]) -> String {
        let kb = CoachKB.shared
        kb.load()
        var parts: [String] = [
            "在 X Training App 里，用户叫你「大队长」，你也以「大队长」自称（对外称呼自己是大队长，不主动提英文名）。",
            kb.corePrompt,
            "\n" + mode.prompt,
            "\n【回答格式】这是手机聊天界面：先给结论，再分点讲，整体控制在 400 字内；可以用 **加粗**，不要用表格和多级标题。引用论文只能用参考里给出的出处，不得自己编造论文名或数据。",
        ]
        let filled = profile.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !filled.isEmpty {
            parts.append("\n【当前用户训练档案（来自 X Training 真实记录，请结合这些数据回答，数据不够就直说）】\n" + filled.map { "- \($0.0): \($0.1)" }.joined(separator: "\n"))
        }
        if !hits.isEmpty {
            parts.append("\n【按需检索到的核心卡片、原话与顶刊依据】\n" + hits.enumerated().map { "[参考 \($0.offset + 1)] \($0.element.title)\(sourceSuffix(for: $0.element))：\n\($0.element.text)" }.joined(separator: "\n\n"))
        }
        return parts.joined(separator: "\n")
    }

    // 流式对话：一边收一边回调；返回完整回答
    static func stream(config cfg: CoachConfig, system: String, messages: [(role: String, content: String)],
                       onDelta: @MainActor (String) -> Void) async throws -> String {
        guard cfg.ready, let url = URL(string: cfg.baseURL.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/+$", with: "", options: .regularExpression) + "/chat/completions") else {
            throw CoachError(message: "先点右上角钥匙，填你自己的 API Key（支持 Gemini / DeepSeek / 硅基流动 / OpenAI）。")
        }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !cfg.apiKey.isEmpty { req.setValue("Bearer " + cfg.apiKey, forHTTPHeaderField: "Authorization") }
        let msgs: [[String: String]] = [["role": "system", "content": system]] + messages.suffix(12).map { ["role": $0.role, "content": $0.content] }
        let body: [String: Any] = ["model": cfg.model, "temperature": 0.78, "stream": true, "messages": msgs]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CoachError(message: "没有收到服务商的回应") }
        if http.statusCode != 200 {
            var text = ""
            for try await line in bytes.lines { text += line; if text.count > 300 { break } }
            throw CoachError(message: friendly(http.statusCode, text))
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
            await onDelta(full)
        }
        if full.isEmpty { throw CoachError(message: "服务商没有返回内容，换个模型或稍后再试。") }
        return full
    }

    private static func friendly(_ code: Int, _ text: String) -> String {
        switch code {
        case 401, 403: return "API Key 不对或没有权限（\(code)）。点右上角钥匙检查一下。"
        case 402: return "这个 Key 的余额不够了（402）。"
        case 404: return "找不到这个模型或地址（404）。检查一下模型名和接口地址。"
        case 429: return "请求太频繁或额度用完了（429），稍等一会儿再问。"
        default: return "服务商返回 \(code)：" + String(text.prefix(160))
        }
    }
}
