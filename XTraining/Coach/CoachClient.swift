import Foundation
import Security

// MARK: - 大队长：BYOK（自己填 API Key），App 直接连你选的服务商，不经过任何服务器

struct CoachModelOption: Identifiable, Hashable {
    var id: String { model }
    let model: String
    let zhNote: String
    let enNote: String

    var note: String { AppLang.isChinese ? zhNote : enNote }
}

enum CoachProvider: String, CaseIterable, Identifiable {
    case gemini, deepseek, siliconflow, openai, custom
    var id: String { rawValue }
    var name: String {
        switch self {
        case .gemini: return String(localized: "Google Gemini (Free tier)")
        case .deepseek: return String(localized: "DeepSeek")
        case .siliconflow: return String(localized: "SiliconFlow (Fast)")
        case .openai: return "OpenAI"
        case .custom: return String(localized: "Custom (OpenAI-compatible)")
        }
    }
    var short: String {
        switch self {
        case .gemini: return "Gemini"
        case .deepseek: return "DeepSeek"
        case .siliconflow: return String(localized: "SiliconFlow")
        case .openai: return "OpenAI"
        case .custom: return String(localized: "Custom")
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
        case .gemini: return "gemini-helium"
        case .deepseek: return "deepseek-flash"
        case .siliconflow: return "deepseek-ai/DeepSeek-V3"
        case .openai: return "gpt-6.2-sol"
        case .custom: return ""
        }
    }
    var recommendedModels: [CoachModelOption] {
        switch self {
        case .gemini:
            return [
                CoachModelOption(model: "gemini-helium", zhNote: "推荐：又快又聪明", enNote: "Recommended: fast and smart"),
                CoachModelOption(model: "gemini-4-neon", zhNote: "更强，回答慢一些", enNote: "Stronger, slightly slower"),
                CoachModelOption(model: "gemini-3.5-flash-lite", zhNote: "最省钱，理解力弱", enNote: "Cheapest, weaker reasoning"),
            ]
        case .deepseek:
            return [
                CoachModelOption(model: "deepseek-flash", zhNote: "推荐：又快又聪明", enNote: "Recommended: fast and smart"),
                CoachModelOption(model: "deepseek-v4-pro", zhNote: "更强，不支持看图", enNote: "Stronger, no image input"),
            ]
        case .openai:
            return [
                CoachModelOption(model: "gpt-6.2-sol", zhNote: "推荐：又快又聪明", enNote: "Recommended: fast and smart"),
                CoachModelOption(model: "gpt-6.3-astra", zhNote: "更强，回答慢一些", enNote: "Stronger, slightly slower"),
                CoachModelOption(model: "gpt-6-luna", zhNote: "最省钱，理解力弱", enNote: "Cheapest, weaker reasoning"),
            ]
        case .siliconflow:
            return [
                CoachModelOption(model: "deepseek-ai/DeepSeek-V3", zhNote: "推荐：又快又聪明", enNote: "Recommended: fast and smart"),
                CoachModelOption(model: "deepseek-ai/DeepSeek-R1", zhNote: "更强，回答慢一些", enNote: "Stronger reasoning, slower"),
                CoachModelOption(model: "Qwen/Qwen3.6-27B", zhNote: "均衡省钱", enNote: "Balanced and budget-friendly"),
            ]
        case .custom:
            return []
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
    @discardableResult
    static func setStatus(_ value: String, _ account: String) -> OSStatus {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return errSecSuccess }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil)
    }
    static func set(_ value: String, _ account: String) {
        _ = setStatus(value, account)
    }
    static func delete(_ account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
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

    /// 历史旧版默认模型名，自动升级为新版主力默认模型（用户自行填写的其他模型名不动）
    static let deprecatedDefaultModels: [CoachProvider: Set<String>] = [
        .deepseek: ["deepseek-chat", "deepseek-reasoner"],
        .gemini: ["gemini-3.5-flash-lite"],
    ]

    static func load(_ p: CoachProvider? = nil, defaults: UserDefaults = .standard) -> CoachConfig {
        let pv = p ?? CoachProvider(rawValue: defaults.string(forKey: providerKey) ?? "") ?? .deepseek
        let base = defaults.string(forKey: baseKey(pv)).flatMap { $0.isEmpty ? nil : $0 } ?? pv.baseURL
        let model = defaults.string(forKey: modelKey(pv)).flatMap { $0.isEmpty ? nil : $0 } ?? pv.model
        return CoachConfig(provider: pv, baseURL: base, model: model, apiKey: Keychain.get("key." + pv.rawValue) ?? "")
    }
    func save(defaults: UserDefaults = .standard) {
        defaults.set(provider.rawValue, forKey: CoachConfig.providerKey)
        defaults.set(baseURL == provider.baseURL ? "" : baseURL, forKey: CoachConfig.baseKey(provider))
        defaults.set(model == provider.model ? "" : model, forKey: CoachConfig.modelKey(provider))
        Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), "key." + provider.rawValue)
    }

    @discardableResult
    static func migrateLegacyModelIfNeeded(
        for provider: CoachProvider? = nil,
        defaults: UserDefaults = .standard
    ) -> (provider: CoachProvider, oldModel: String, newModel: String)? {
        let pv = provider ?? CoachProvider(rawValue: defaults.string(forKey: providerKey) ?? "") ?? .deepseek
        guard let deprecated = deprecatedDefaultModels[pv],
              let stored = defaults.string(forKey: modelKey(pv))?.trimmingCharacters(in: .whitespacesAndNewlines),
              !stored.isEmpty,
              deprecated.contains(stored) else {
            return nil
        }
        defaults.set("", forKey: modelKey(pv))
        return (pv, stored, pv.model)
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
    var name: String { self == .coach ? String(localized: "Form Check") : String(localized: "Program Review") }
    var prompt: String {
        switch self {
        case .coach: return "【模式：1v1 动作问诊】不要说客服套话。遇到常见伪科学或低效盲练，直接指出逻辑漏洞，再给物理直觉类比、运动科学机制与无痛落地方案（关节无痛永远排第一）。"
        case .plan: return "【模式：训练计划与容量审计】检查每周有效组数（协同肌按 0.5 组折算）与恢复负荷，砍掉低质量垃圾容量，给出清晰、可持续的顶组 + 减负组进阶安排。"
        }
    }
}

struct CoachError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct CoachDateContext: Equatable {
    let today: String
    let weekdayIndex: Int      // 周一=0 ... 周日=6（与 Cycle.weekdayIndex 一致）
    let weekdayZh: String
    let timeHHmm: String
    let timeZoneID: String
    let yesterday: String
    let tomorrow: String
    let thisWeekStart: String
    let thisWeekEnd: String
    let lastWeekStart: String
    let lastWeekEnd: String
    let thisMonthStart: String
    let lastMonthStart: String
    let lastMonthEnd: String
    let last30Start: String

    static func make(now: Date = Date(), timeZone: TimeZone = .current) -> CoachDateContext {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: now)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        let hh = comps.hour ?? 0
        let mm = comps.minute ?? 0
        let today = String(format: "%04d-%02d-%02d", y, m, d)
        let timeHHmm = String(format: "%02d:%02d", hh, mm)
        let rawWeekday = comps.weekday ?? 2 // Sun=1, Mon=2 ... Sat=7
        let wdIdx = (rawWeekday + 5) % 7
        return makeFromDay(today, weekdayIndex: wdIdx, timeHHmm: timeHHmm, timeZoneID: timeZone.identifier)
    }

    static func makeFromDay(
        _ today: String,
        weekdayIndex: Int? = nil,
        timeHHmm: String = "12:00",
        timeZoneID: String = TimeZone.current.identifier
    ) -> CoachDateContext {
        let wdIdx = weekdayIndex ?? Self.weekdayIndex(of: today)
        let wdZh = Cycle.weekdayName(wdIdx, isChinese: true)
        let yesterday = Self.addDays(today, -1)
        let tomorrow = Self.addDays(today, 1)
        let thisWeekStart = Self.addDays(today, -wdIdx)
        let thisWeekEnd = Self.addDays(thisWeekStart, 6)
        let lastWeekStart = Self.addDays(thisWeekStart, -7)
        let lastWeekEnd = Self.addDays(thisWeekStart, -1)

        let parts = today.split(separator: "-").compactMap { Int($0) }
        let y = parts.count >= 1 ? parts[0] : 2026
        let m = parts.count >= 2 ? parts[1] : 1
        let thisMonthStart = String(format: "%04d-%02d-01", y, m)
        let prevY = (m == 1) ? (y - 1) : y
        let prevM = (m == 1) ? 12 : (m - 1)
        let lastMonthStart = String(format: "%04d-%02d-01", prevY, prevM)
        let lastMonthEnd = Self.addDays(thisMonthStart, -1)
        let last30Start = Self.addDays(today, -29)

        return CoachDateContext(
            today: today,
            weekdayIndex: wdIdx,
            weekdayZh: wdZh,
            timeHHmm: timeHHmm,
            timeZoneID: timeZoneID,
            yesterday: yesterday,
            tomorrow: tomorrow,
            thisWeekStart: thisWeekStart,
            thisWeekEnd: thisWeekEnd,
            lastWeekStart: lastWeekStart,
            lastWeekEnd: lastWeekEnd,
            thisMonthStart: thisMonthStart,
            lastMonthStart: lastMonthStart,
            lastMonthEnd: lastMonthEnd,
            last30Start: last30Start
        )
    }

    static func weekdayIndex(of ymd: String) -> Int {
        let parts = ymd.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Cycle.weekdayIndex(ymd) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var dc = DateComponents()
        dc.year = parts[0]; dc.month = parts[1]; dc.day = parts[2]; dc.hour = 12
        guard let dt = cal.date(from: dc) else { return Cycle.weekdayIndex(ymd) }
        let w = cal.component(.weekday, from: dt) // Sun=1 ... Sat=7
        return (w + 5) % 7
    }

    static func addDays(_ ymd: String, _ delta: Int) -> String {
        let parts = ymd.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Day.add(ymd, delta) }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var dc = DateComponents()
        dc.year = parts[0]; dc.month = parts[1]; dc.day = parts[2]; dc.hour = 12
        guard let base = cal.date(from: dc),
              let shifted = cal.date(byAdding: .day, value: delta, to: base) else {
            return Day.add(ymd, delta)
        }
        let out = cal.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", out.year ?? parts[0], out.month ?? parts[1], out.day ?? parts[2])
    }

    var promptBlock: String {
        """
        【现在】\(today) \(weekdayZh) \(timeHHmm)（用户所在时区 \(timeZoneID)）
        日期换算：昨天=\(yesterday)；本周=\(thisWeekStart) 到 \(thisWeekEnd)；上周=\(lastWeekStart) 到 \(lastWeekEnd)；本月=\(thisMonthStart) 到 \(today)；上个月=\(lastMonthStart) 到 \(lastMonthEnd)；最近 30 天=\(last30Start) 到 \(today)
        """
    }
}

enum CoachClient {
    private static func sourceSuffix(for hit: CoachHit) -> String {
        guard let src = hit.source else { return "" }
        if let cite = src.citation, !cite.isEmpty {
            return "（出处：\(cite)）"
        }
        if let url = src.url, !url.isEmpty {
            return "（出处：\(url)）"
        }
        return ""
    }

    static func systemPrompt(
        mode: CoachMode = .coach,
        profile: [(String, String)],
        hits: [CoachHit],
        webEnabled: Bool? = nil,
        intent: CoachIntent? = nil,
        allowDiet: Bool = FeatureFlags.diet,
        includeCoachChat: Bool = FeatureFlags.coachChat,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let kb = CoachKB.shared
        kb.load()
        let dc = CoachDateContext.make(now: now, timeZone: timeZone)
        var parts: [String] = [
            dc.promptBlock,
            FeatureFlags.isInternal
                ? "在 X Training App 里，用户叫你「大队长」，你也以「大队长」自称（对外称呼自己是大队长，不主动提英文名）。你同时负责用户的饮食与补剂营养建议，回答营养、饮食与补剂问题时请结合档案里的饮食、目标、补剂与体检异常数据。"
                : "在 X Training App 里，你是原创虚拟 AI 运动科学教练「大队长」（不是真人）。你同时负责饮食与补剂营养建议，回答营养问题时请结合档案里的饮食与健康数据。",
            kb.corePrompt,
            "\n" + mode.prompt,
            "\n【回答格式】这是手机聊天界面：先给结论，再分点讲，整体控制在 400 字内；可以用 **加粗**，不要用表格和多级标题。引用论文只能用参考里给出的出处，不得自己编造论文名或数据。",
        ]
        if FeatureFlags.coachChat {
            var actionLines: [String] = [
                "\n【结构化记录与快捷建议规则】",
                "当用户说自己吃了什么、练了什么动作组数、或称了体重时，先用一句话简洁复述确认，再在回答末尾输出一个 ```xt-action 代码块（严格合法 JSON，不要注释）：",
            ]
            if FeatureFlags.diet {
                actionLines.append("- 记饮食（log_meal，meal 取 breakfast/lunch/dinner/snack，未说则按当前时段猜）：\n```xt-action\n{\"type\":\"log_meal\",\"meal\":\"lunch\",\"items\":[{\"name\":\"牛肉面\",\"qty\":\"1 碗\",\"grams\":500,\"kcal\":560,\"protein\":28,\"carb\":75,\"fat\":15}]}\n```")
            }
            actionLines.append("- 记训练组（log_sets，unit 取 kg 或 lb）：\n```xt-action\n{\"type\":\"log_sets\",\"exercise\":\"卧推\",\"sets\":[{\"w\":80,\"r\":8},{\"w\":80,\"r\":8},{\"w\":80,\"r\":8}],\"unit\":\"kg\"}\n```")
            actionLines.append("- 记体重（log_weight，单位固定 kg）：\n```xt-action\n{\"type\":\"log_weight\",\"kg\":72.4}\n```")
            actionLines.append("- 改训练模板（edit_template，所有改动都必须通过确认卡，不能直接修改）：\n```xt-action\n{\"type\":\"edit_template\",\"day\":\"thu\",\"summary\":\"胸每周只有 8 组，周四加一节胸：\",\"exercises\":[{\"name\":\"上斜卧推\",\"sets\":4,\"reps\":\"8-10\"},{\"name\":\"蝴蝶机夹胸\",\"sets\":3,\"reps\":\"12-15\"}]}\n```")
            if FeatureFlags.diet {
                actionLines.append("- 改饮食目标（set_diet_goal，支持 protein 和/或 kcal，必须走确认卡）：\n```xt-action\n{\"type\":\"set_diet_goal\",\"protein\":150,\"summary\":\"把每日蛋白目标调到 150g\"}\n```")
            }
            actionLines.append("- 后台排下周训练计划（当用户说「帮我排下周计划」之类时输出 xt-task）：\n```xt-task\n{\"type\":\"plan_week\",\"days\":4,\"avoid\":[\"wed\"]}\n```")
            actionLines.append("- 长期记忆（xt-memory，支持 op: add/update/remove，kind 取 goal/body/diet/schedule/preference）：只记对训练和饮食有长期用处的事实和偏好，不记一次性的话，不记体检数值等敏感细节（已在快照里）：\n```xt-memory\n{\"op\":\"add\",\"kind\":\"diet\",\"text\":\"喝牛奶胀气，用无乳糖蛋白粉\"}\n```")
            actionLines.append("- 当你回答用到了档案「大队长记得」里的记忆时，在末尾输出 xt-used 列出用到的记忆短名：\n```xt-used\n[\"喝牛奶胀气\"]\n```")
            actionLines.append("当你反问用户并给出 2 个快捷回复选项时，可附加：\n```xt-quick\n[\"好，就这么办\",\"先不用\"]\n```")
            actionLines.append("当回答涉及动作 12 周力量走势、本周容量分布、今日饮食进度或某天训练模板全部动作的进步图时，可按需输出一个 ```xt-card 块让 App 用本地真实数据画小卡（支持 type: lift_trend[需带 exercise]、volume_week、diet_today、template_progress[可选 day 如 day2]）：\n```xt-card\n{\"type\":\"template_progress\",\"day\":\"day2\"}\n```")
            actionLines.append("当建议用户打开 App 内对应页面时，可附加 ```xt-jump 块（仅限 prep/diet/diet_goal/progress/supplements/log）：\n```xt-jump\n[\"prep\",\"diet\",\"diet_goal\"]\n```")
            actionLines.append("""
            【按需本机查询协议 xt-query】
            快照只有今天和近 14 天平均，装不下几个月明细与完整食物库。当你遇到以下问题时，必须先输出 ```xt-query 块（一次最多 3 个，App 会在本机查完把结果交给你再回答），不要凭快照猜也不要编造：
            - 问超过近 14 天的饮食、某天具体吃了什么、这个月蛋白平均够不够 → `{"type":"diet_log","from":"\(dc.thisMonthStart)","to":"\(dc.today)"}`（≤31 天）或 `{"type":"diet_stats","from":"\(dc.thisMonthStart)","to":"\(dc.today)"}`（≤90 天）
            - 查食物营养、记饮食或排餐前核对食物库 → `{"type":"food_search","q":"牛肉面","limit":8}` 或 `{"type":"food_frequent","days":30}`（库里有的用库值，没有才估算并标「估算」）
            - 查某段时间的训练明细、查某动作几个月/一年前的全部历史、读当前训练模板 → `{"type":"workout_log","from":"\(dc.lastMonthStart)","to":"\(dc.lastMonthEnd)","exercise":"卧推"}`、`{"type":"exercise_history","exercise":"卧推"}`、`{"type":"template"}`、`{"type":"diet_plan","day":"\(dc.tomorrow)"}`
            引用查到的数字时，务必在回答里写明对应日期范围。
            """)
            let isWebOn = webEnabled ?? CoachWebSettings.isEnabled(for: CoachConfig.load().provider)
            if isWebOn {
                actionLines.append("""
                【联网搜索规则】
                - 只有问到新研究、补剂或产品信息、比赛规则、最新新闻这类会变化的信息时才联网搜索；问用户自己的训练、饮食、体重或恢复数据时不要去搜。
                - 搜索关键词里严禁携带用户的体重、伤病、体检数值等任何个人隐私数据。
                - 引用了网上查到的内容时，要在句子里自然说明出处。
                """)
            }
            parts.append(actionLines.joined(separator: "\n"))
        }
        let filled = profile.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !filled.isEmpty {
            parts.append("\n【当前用户训练档案（来自 X Training 真实记录，请结合这些数据回答，数据不够就直说）】\n" + filled.map { "- \($0.0): \($0.1)" }.joined(separator: "\n"))
        }
        if !hits.isEmpty {
            parts.append("\n【按需检索到的循证核心卡、研究与权威指南】\n" + hits.enumerated().map { "[参考 \($0.offset + 1)] \($0.element.title)\(sourceSuffix(for: $0.element))：\n\($0.element.text)" }.joined(separator: "\n\n"))
        }
        if !AppLang.isChinese {
            parts.append("\nReply in English.")
        }
        return parts.joined(separator: "\n")
    }

    // 流式对话：一边收一边回调；返回完整回答
    static func stream(config cfg: CoachConfig, system: String, messages: [(role: String, content: String)],
                       temperature: Double = 0.5,
                       onDelta: @MainActor (String) -> Void) async throws -> String {
        guard cfg.ready, let url = URL(string: cfg.baseURL.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/+$", with: "", options: .regularExpression) + "/chat/completions") else {
            throw CoachError(message: String(localized: "Tap the key icon to add your own API Key (Gemini, DeepSeek, SiliconFlow, or OpenAI)."))
        }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !cfg.apiKey.isEmpty { req.setValue("Bearer " + cfg.apiKey, forHTTPHeaderField: "Authorization") }
        let msgs: [[String: String]] = [["role": "system", "content": system]] + messages.suffix(30).map { ["role": $0.role, "content": $0.content] }
        let body: [String: Any] = ["model": cfg.model, "temperature": temperature, "stream": true, "messages": msgs]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CoachError(message: String(localized: "No response received from provider.")) }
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
            await onDelta(full)
        }
        if full.isEmpty { throw CoachError(message: String(localized: "Provider returned no content. Try another model or retry later.")) }
        return full
    }

    // 非流式一次请求（复用鉴权与 baseURL，供饮食识别 / 热量表 / 首页今日处方使用）
    static func complete(config cfg: CoachConfig, system: String, user: String, timeout: TimeInterval = 60) async throws -> String {
        guard cfg.ready, let url = URL(string: cfg.baseURL.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/+$", with: "", options: .regularExpression) + "/chat/completions") else {
            throw CoachError(message: String(localized: "Tap the key icon to add your own API Key (Gemini, DeepSeek, SiliconFlow, or OpenAI)."))
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !cfg.apiKey.isEmpty { req.setValue("Bearer " + cfg.apiKey, forHTTPHeaderField: "Authorization") }
        let msgs: [[String: String]] = [
            ["role": "system", "content": system],
            ["role": "user", "content": user],
        ]
        let body: [String: Any] = ["model": cfg.model, "temperature": 0.2, "stream": false, "messages": msgs]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw CoachError(message: String(localized: "No response received from provider."))
        }
        if http.statusCode != 200 {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw CoachError(message: friendly(http.statusCode, text))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoachError(message: String(localized: "Provider returned no content. Try another model or retry later."))
        }
        return content
    }

    private static func friendly(_ code: Int, _ text: String) -> String {
        CoachTransportRunner.friendlyHTTPMessage(code, text)
    }
}
