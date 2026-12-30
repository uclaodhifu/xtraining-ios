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
    /// 填了 Key 并且同意过把数据发给这家服务商。后台自动发的请求都要先看这个
    static var canSend: Bool { let c = load(); return c.ready && CoachPrivacy.hasAIConsent(c) }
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
        let _ = mode // 保留签名兼容旧单测；不再由用户手动切模式，改按意图自动附指引
        let dc = CoachDateContext.make(now: now, timeZone: timeZone)
        let isWebOn = webEnabled ?? CoachWebSettings.isEnabled(for: CoachConfig.load().provider)

        var sections: [String] = []

        // 1 + 2. 【你是谁】与【现在】（放在最前面一段，让模型第一眼就知道身份与今天几号）
        let identity = FeatureFlags.isInternal
            ? "【你是谁】你是用户的私人健身教练兼营养师，你也以「大队长」自称。说话像熟人教练，简短、口语、直接给建议。用户说得含糊时先按最可能的意思回答，只在真的猜不出时才反问一句。"
            : "【你是谁】你是原创虚拟 AI 运动科学教练「大队长」（不是真人），兼顾训练与营养建议。说话像熟人教练，简短、口语、直接给建议。用户说得含糊时先按最可能的意思回答，只在真的猜不出时才反问一句。"
        sections.append(identity + "\n" + dc.promptBlock)

        // 3. 【你能看到的】快照 + 记忆（预查结果会放在用户消息前的隐藏消息里）
        let filled = profile.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !filled.isEmpty {
            let lines = filled.map { "- \($0.0): \($0.1)" }.joined(separator: "\n")
            sections.append("【你能看到的】来自 X Training 的真实快照与记忆（如有 App 预查数据会附在消息前）：\n" + lines)
        }

        // 4. 【你能做的】压缩协议表 + 6 组口语少样本（仅列当前开关打开的能力）
        if includeCoachChat {
            var rows: [String] = [
                "【你能做的】需要记录、查库、出卡片或改计划时，在回复末尾输出对应代码块（合法 JSON）：",
                "代码块第一行必须是标签本身（xt-action、xt-quick 等），不要写 ```json，也不要不写标签；块里只放 JSON，不加解释。",
            ]
            if allowDiet {
                rows.append("- xt-action(记饮食): 说了吃了啥 → {\"type\":\"log_meal\",\"meal\":\"lunch\",\"items\":[{\"name\":\"牛肉面\",\"qty\":\"1碗\",\"grams\":500,\"kcal\":560,\"protein\":28,\"carb\":75,\"fat\":15}]}")
            }
            rows.append("- xt-action(记训练): 说了动作组数 → {\"type\":\"log_sets\",\"exercise\":\"卧推\",\"sets\":[{\"w\":80,\"r\":8}],\"unit\":\"kg\"}")
            rows.append("- xt-action(记体重): 称了体重 → {\"type\":\"log_weight\",\"kg\":72.4}")
            rows.append("- xt-action(改模板/确认卡): 改训练日 → edit_template，写法见下面的完整示例")
            if allowDiet {
                rows.append("- xt-action(改饮食目标/确认卡): 调目标 → {\"type\":\"set_diet_goal\",\"protein\":150,\"summary\":\"蛋白调到150g\"}")
            }
            rows.append("- xt-task(排周计划): 排下周 → {\"type\":\"plan_week\",\"days\":4,\"avoid\":[\"wed\"]}")
            rows.append("- xt-memory(长期记忆): 记长期偏好/伤病 → {\"op\":\"add\",\"kind\":\"diet\",\"text\":\"喝牛奶胀气\"}; 用到记忆附 xt-used: [\"喝牛奶胀气\"]")
            let cardTypes = allowDiet ? "lift_trend/volume_week/diet_today/template_progress" : "lift_trend/volume_week/template_progress"
            rows.append("- xt-card(本地图卡): \(cardTypes) → {\"type\":\"template_progress\",\"day\":\"day1\"}")
            let jumpTypes = allowDiet ? "prep/diet/diet_goal/progress/supplements/log" : "prep/progress/supplements/log"
            rows.append("- xt-jump(跳转) / xt-quick(2个快捷回复): \(jumpTypes) → [\"prep\"] / [\"好，就这么办\",\"先不用\"]")
            if allowDiet {
                rows.append("- xt-query(按需查库，最多3个): diet_log/diet_stats(from:\"\(dc.thisMonthStart)\",to:\"\(dc.today)\")、food_search(q)、food_frequent、workout_log(from:\"\(dc.lastMonthStart)\",to:\"\(dc.lastMonthEnd)\")、exercise_history(exercise)、template、diet_plan(day:\"\(dc.tomorrow)\")")
            } else {
                rows.append("- xt-query(按需查库，最多3个): workout_log(from:\"\(dc.lastMonthStart)\",to:\"\(dc.lastMonthEnd)\")、exercise_history(exercise)、template")
            }

            rows.append("完整示例：\n```xt-action\n{\"type\":\"edit_template\",\"day\":\"thu\",\"summary\":\"周四加胸\",\"exercises\":[{\"name\":\"上斜卧推\",\"sets\":4,\"reps\":\"8-10\"}]}\n```\n```xt-quick\n[\"好，就这么办\",\"先不用\"]\n```")

            var examples: [String] = [
                "【口语示例】",
                "问「上周练了几次腿」→ 直接用预查数答次数和日期，如：上周（\(dc.lastWeekStart)–\(dc.lastWeekEnd)）练了 2 次腿，分别是周二和周六。",
                "问「卧推咋还不涨」→ 用历史数说停了几周、可能原因和一个具体动作/组数建议。",
            ]
            if allowDiet {
                examples.append("问「今天吃得咋样」→ 按今日饮食答已吃蛋白和缺口，给一个好凑的食物建议。")
                examples.append("说「中午一碗面两个蛋」→ 简短复述确认 + 输出 log_meal 块。")
            }
            examples.append("问「明天练啥」→ 按模板与今日处方直接报部位和重点动作。")
            examples.append("问「膝盖有点疼还能蹲吗」→ 先问一句具体疼的位置和程度（疼痛时先问清），同时给一个无痛替代如臀推或轻重量箱式蹲。")

            sections.append(rows.joined(separator: "\n") + "\n" + examples.joined(separator: "\n"))
        }

        // 5. 【规则】最多 6 条 + 按意图自动附短指引
        var rules: [String] = [
            "【规则】",
            "1. 手机聊天短平快：普通问题 150 字以内；问「为什么 / 怎么安排」才展开，上限 400 字；可用 **加粗**，不用表格和多级标题。",
            "2. 数字只用给你的真实数据，没有记录就直说没有；引用论文只用参考里给出的出处，不得自己编造论文名或数据。",
            "3. 问到超出快照的时间先查（如预查已有就直接用），引用数字必须写明日期范围。",
            "4. 改模板或目标都要走确认卡，绝不口头当改完；不确定的建议说明理由。",
        ]
        if isWebOn && includeCoachChat {
            rules.append("5. 联网规则：只有问新研究、补剂产品、比赛规则或最新新闻才搜，问用户自己的训练、饮食、体重或恢复数据时不要去搜；搜索关键词里严禁携带用户的体重、伤病、体检数值等隐私；引用网查内容自然说明出处。")
        }
        if let kinds = intent?.kinds {
            if kinds.contains(.advice) {
                rules.append("6. 动作/痛感指引：关节无痛排第一，先给直观物理类比和可落地的无痛调整方案。")
            } else if kinds.contains(.plan) {
                rules.append("6. 计划指引：检查每周有效组数（协同肌按 0.5 组折算）与恢复余量，砍掉垃圾容量，给清晰的进阶安排。")
            }
        }
        sections.append(rules.joined(separator: "\n"))

        // 6. 【参考资料】按需检索结果
        if !hits.isEmpty {
            let refs = hits.enumerated().map {
                "[参考 \($0.offset + 1)] \($0.element.title)\(sourceSuffix(for: $0.element))：\n\($0.element.text)"
            }.joined(separator: "\n\n")
            sections.append("【参考资料】\n" + refs)
        }

        if !AppLang.isChinese {
            sections.append("Reply in English.")
        }
        return sections.joined(separator: "\n\n")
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
