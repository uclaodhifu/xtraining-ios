import Foundation

// MARK: - 对话结构化动作（说一句就记：饮食 / 训练组 / 体重）+ 快捷建议按钮

enum CoachActionState: String, Codable, Equatable {
    case pending
    case done
    case dismissed
}

enum CoachWeightUnit: String, Codable, Equatable {
    case kg
    case lb
}

struct CoachMealItem: Equatable, Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var qty: String
    var grams: Double
    var kcal: Double
    var protein: Double
    var carb: Double
    var fat: Double
    var isEstimated: Bool = true
    var matchedFoodId: UUID? = nil

    enum CodingKeys: String, CodingKey {
        case name, qty, grams, kcal, protein, carb, fat, isEstimated, matchedFoodId
    }

    static func == (lhs: CoachMealItem, rhs: CoachMealItem) -> Bool {
        lhs.name == rhs.name
            && lhs.qty == rhs.qty
            && abs(lhs.grams - rhs.grams) < 0.01
            && abs(lhs.kcal - rhs.kcal) < 0.01
            && abs(lhs.protein - rhs.protein) < 0.01
            && abs(lhs.carb - rhs.carb) < 0.01
            && abs(lhs.fat - rhs.fat) < 0.01
            && lhs.isEstimated == rhs.isEstimated
            && lhs.matchedFoodId == rhs.matchedFoodId
    }
}

enum CoachCardRequest: Codable, Equatable {
    case liftTrend(exercise: String)
    case volumeWeek
    case dietToday
    case templateProgress(day: String?)

    var oneLineSummary: String {
        switch self {
        case .liftTrend(let ex): return "12周走势(\(ex))"
        case .volumeWeek: return "本周训练量"
        case .dietToday: return "今日饮食"
        case .templateProgress(let day): return "模板进步图(\(day ?? "当前"))"
        }
    }
}

enum CoachJumpTarget: String, CaseIterable, Codable, Equatable, Identifiable {
    case prep
    case diet
    case dietGoal = "diet_goal"
    case progress
    case supplements
    case log
    case settings

    var id: String { rawValue }

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .prep: return isChinese ? "改训练模板" : String(localized: "Edit Template")
        case .diet: return isChinese ? "看饮食记录" : String(localized: "View Diet Log")
        case .dietGoal: return isChinese ? "设蛋白目标" : String(localized: "Set Protein Goal")
        case .progress: return isChinese ? "在进步页打开" : String(localized: "Open in Progress")
        case .supplements: return isChinese ? "看补剂柜" : String(localized: "Open Supplements")
        case .log: return isChinese ? "看今天训练" : String(localized: "View Today's Log")
        case .settings: return isChinese ? "去设置换一个" : String(localized: "Change in Settings")
        }
    }
}

enum CoachCardData: Equatable {
    struct VolumeRow: Equatable {
        var part: String
        var displayName: String
        var sets: Int
    }

    struct TemplateProgressPoint: Equatable {
        var weekStart: String   // 周一 yyyy-MM-dd
        var value: Double       // 力量为估算 1RM (kg)；有氧为当周总分钟数
    }

    struct TemplateProgressRow: Equatable, Identifiable {
        var id: String { exercise }
        var exercise: String
        var displayName: String
        var isCardio: Bool
        var weeklyPoints: [TemplateProgressPoint]
        var latestValue: Double?
        var delta4Weeks: Double?
        var isLb: Bool
        var unitSymbol: String
    }

    case liftTrend(
        exercise: String,
        displayName: String,
        latest1RMKg: Double,
        statusText: String,
        points: [Double],
        isLb: Bool,
        unitSymbol: String
    )
    case volumeWeek(totalSets: Int, rows: [VolumeRow])
    case dietToday(
        kcal: Double,
        targetKcal: Double,
        protein: Double,
        targetProtein: Double,
        carb: Double,
        targetCarb: Double,
        fat: Double,
        targetFat: Double
    )
    case templateProgress(dayTitle: String, rows: [TemplateProgressRow])
}

struct CoachWatchingPill: Equatable, Identifiable {
    enum Destination: Equatable {
        case log
        case diet
        case sleep
        case progress
    }

    let id: String
    let group: CoachShareGroup
    let text: String
    let destination: Destination
}

struct CoachTemplateExerciseSpec: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var sets: Int
    var reps: String

    enum CodingKeys: String, CodingKey {
        case name, sets, reps
    }

    init(id: UUID = UUID(), name: String, sets: Int = 3, reps: String = "8-12") {
        self.id = id
        self.name = name
        self.sets = max(1, sets)
        self.reps = reps
    }

    static func == (lhs: CoachTemplateExerciseSpec, rhs: CoachTemplateExerciseSpec) -> Bool {
        lhs.name == rhs.name && lhs.sets == rhs.sets && lhs.reps == rhs.reps
    }
}

struct CoachTemplateDayEdit: Codable, Equatable {
    var day: String
    var title: String? = nil
    var exercises: [CoachTemplateExerciseSpec]
}

enum CoachApprovalDraft: Codable, Equatable {
    case editTemplate(summary: String?, days: [CoachTemplateDayEdit])
    case setDietGoal(summary: String?, protein: Double?, kcal: Double?)
}

struct CoachPlanWeekSpec: Codable, Equatable {
    var days: Int
    var avoid: [String] = []
    var note: String? = nil
}

enum CoachAction: Codable, Equatable {
    case logMeal(meal: DietMeal, items: [CoachMealItem])
    case logSets(exercise: String, sets: [SetRow], unit: CoachWeightUnit)
    case logWeight(kg: Double)

    struct ParseResult: Equatable {
        var clean: String
        var actions: [CoachAction]
        var quickReplies: [String]
        var cards: [CoachCardRequest] = []
        var jumps: [CoachJumpTarget] = []
        var approvalDrafts: [CoachApprovalDraft] = []
        var tasks: [CoachPlanWeekSpec] = []
        var memoryOps: [CoachMemoryOp] = []
        var usedMemories: [String] = []
        var queries: [CoachQuery] = []
        /// 模型没写 xt- 标签、靠内容认出来的块数（只用来记日志）
        var fenceFallbacks = 0
    }

    var oneLineSummary: String {
        switch self {
        case .logMeal(let meal, let items):
            let kcal = Int(items.reduce(0.0) { $0 + $1.kcal }.rounded())
            let pro = Int(items.reduce(0.0) { $0 + $1.protein }.rounded())
            return "记\(meal.title) \(kcal)kcal 蛋白\(pro)g"
        case .logSets(let ex, let sets, _):
            return "记训练 \(ex) \(sets.count)组"
        case .logWeight(let kg):
            return "记体重 \(fmtNum(kg))kg"
        }
    }

    // MARK: - 解析正文中的 xt-action / xt-quick / xt-card / xt-jump 代码块（含流式半截块屏蔽）

    static func parse(_ text: String, allowDiet: Bool = true) -> (clean: String, actions: [CoachAction]) {
        let r = parseAll(text, allowDiet: allowDiet)
        return (r.clean, r.actions)
    }

    static func parseAll(
        _ text: String,
        allowDiet: Bool = true,
        allowHealthLab: Bool = true
    ) -> ParseResult {
        var actions: [CoachAction] = []
        var quickReplies: [String] = []
        var cards: [CoachCardRequest] = []
        var jumps: [CoachJumpTarget] = []
        var approvalDrafts: [CoachApprovalDraft] = []
        var tasks: [CoachPlanWeekSpec] = []
        var memoryOps: [CoachMemoryOp] = []
        var usedMemories: [String] = []
        var queries: [CoachQuery] = []
        var fenceFallbacks = 0
        var out = ""
        var idx = text.startIndex

        let knownTags = [
            "xt-action", "xt-quick", "xt-card", "xt-jump",
            "xt-task", "xt-memory", "xt-used", "xt-query",
        ]
        // 模型有时不写 xt- 标签，写成 ```json 或者干脆不写
        let jsonTags = ["json", "jsonc", "javascript"]

        while idx < text.endIndex {
            guard let fenceStart = text[idx...].range(of: "```") else {
                out += text[idx...]
                break
            }

            out += text[idx..<fenceStart.lowerBound]

            let afterFence = fenceStart.upperBound
            let rest = text[afterFence...]

            // 标签：``` 后面紧跟的字母、数字、横线；JSON 写在同一行也认
            let tagStart = rest.firstIndex { $0 != " " } ?? text.endIndex
            let tagEnd = text[tagStart...].firstIndex { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
                ?? text.endIndex
            let rawTag = text[tagStart..<tagEnd].lowercased()

            // 流式：标签还没写完，可能是我们的块，先不显示
            if tagEnd == text.endIndex, !rawTag.isEmpty,
               (knownTags + jsonTags).contains(where: { $0.hasPrefix(rawTag) }) {
                break
            }

            let closing = text[tagEnd...].range(of: "```")
            let payload = text[tagEnd..<(closing?.lowerBound ?? text.endIndex)]
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let blockTag: String
            if knownTags.contains(rawTag) {
                guard closing != nil else { break }
                blockTag = rawTag
            } else {
                let mayBeJSON = rawTag.isEmpty || jsonTags.contains(rawTag)
                if closing == nil {
                    // 半截的 JSON 块先藏着，免得闪一下；别的代码块照常显示
                    if !(mayBeJSON && (payload.isEmpty || payload.hasPrefix("{"))) {
                        out += text[fenceStart.lowerBound...]
                    }
                    break
                }
                guard mayBeJSON, let guessed = inferTag(payload) else {
                    let end = closing?.upperBound ?? text.endIndex
                    out += text[fenceStart.lowerBound..<end]
                    idx = end
                    continue
                }
                blockTag = guessed
                fenceFallbacks += 1
            }
            guard let closeRange = closing else { break }

            let isActionBlock = blockTag == "xt-action"
            let isQuickBlock = blockTag == "xt-quick"
            let isCardBlock = blockTag == "xt-card"
            let isJumpBlock = blockTag == "xt-jump"
            let isTaskBlock = blockTag == "xt-task"
            let isMemoryBlock = blockTag == "xt-memory"
            let isUsedBlock = blockTag == "xt-used"
            let isQueryBlock = blockTag == "xt-query"

            if isActionBlock {
                if let parsed = decodeAction(payload, allowDiet: allowDiet) {
                    actions.append(parsed)
                } else if let draft = decodeApprovalDraft(payload, allowDiet: allowDiet) {
                    approvalDrafts.append(draft)
                }
            } else if isQuickBlock {
                if let replies = decodeQuickReplies(payload) {
                    for r in replies where !quickReplies.contains(r) {
                        quickReplies.append(r)
                    }
                }
            } else if isCardBlock {
                if let card = decodeCard(payload, allowDiet: allowDiet), !cards.contains(card) {
                    cards.append(card)
                }
            } else if isJumpBlock {
                if let parsedJumps = decodeJumps(payload, allowDiet: allowDiet, allowHealthLab: allowHealthLab) {
                    for j in parsedJumps where !jumps.contains(j) {
                        jumps.append(j)
                    }
                }
            } else if isTaskBlock {
                if let spec = decodeTask(payload) {
                    tasks.append(spec)
                }
            } else if isMemoryBlock {
                let ops = decodeMemoryOps(payload)
                memoryOps.append(contentsOf: ops)
            } else if isUsedBlock {
                if let used = decodeUsedMemories(payload) {
                    for u in used where !usedMemories.contains(u) {
                        usedMemories.append(u)
                    }
                }
            } else if isQueryBlock {
                if queries.count < CoachQuery.maxQueriesPerTurn,
                   let parsedQ = CoachQuery.decode(from: payload) {
                    queries.append(parsedQ)
                }
            }

            idx = closeRange.upperBound
            if idx < text.endIndex && text[idx] == "\r" {
                idx = text.index(after: idx)
            }
            if idx < text.endIndex && text[idx] == "\n" {
                idx = text.index(after: idx)
            }
        }

        let cleaned = out
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return ParseResult(
            clean: cleaned,
            actions: actions,
            quickReplies: quickReplies,
            cards: cards,
            jumps: jumps,
            approvalDrafts: approvalDrafts,
            tasks: tasks,
            memoryOps: memoryOps,
            usedMemories: usedMemories,
            queries: queries,
            fenceFallbacks: fenceFallbacks
        )
    }

    /// 没写 xt- 标签的 JSON 块，按内容判断是哪一种；认不出返回 nil，照原样显示
    private static func inferTag(_ payload: String) -> String? {
        guard payload.hasPrefix("{"),
              let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let type = (obj["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            switch type {
            case "log_meal", "log_sets", "log_weight", "edit_template", "set_diet_goal":
                return "xt-action"
            case "diet_log", "diet_stats", "food_search", "food_frequent", "workout_log",
                 "exercise_history", "template", "diet_plan":
                return "xt-query"
            case "plan_week":
                return "xt-task"
            case "lift_trend", "volume_week", "diet_today", "template_progress":
                return "xt-card"
            default:
                return nil
            }
        }
        if let op = (obj["op"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           ["add", "update", "remove", "delete"].contains(op) {
            return "xt-memory"
        }
        return nil
    }

    // MARK: - JSON 解析（容错：坏 JSON 返回 nil，不崩不报错）

    private static func decodeAction(_ jsonText: String, allowDiet: Bool) -> CoachAction? {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawType = (obj["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }

        switch rawType {
        case "log_meal":
            guard allowDiet else { return nil }
            let mealStr = (obj["meal"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let meal = DietMeal(rawValue: mealStr) ?? DietMeal.currentMeal()
            guard let rawItems = obj["items"] as? [[String: Any]], !rawItems.isEmpty else { return nil }
            let items: [CoachMealItem] = rawItems.compactMap { it in
                guard let name = (it["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else { return nil }
                let qty = (it["qty"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let grams = max(1, flexDouble(it["grams"]) ?? 100)
                let kcal = max(0, flexDouble(it["kcal"]) ?? 0)
                let protein = max(0, flexDouble(it["protein"]) ?? 0)
                let carb = max(0, flexDouble(it["carb"]) ?? 0)
                let fat = max(0, flexDouble(it["fat"]) ?? 0)
                return CoachMealItem(
                    name: name,
                    qty: qty.isEmpty ? "\(Int(grams.rounded()))g" : qty,
                    grams: grams,
                    kcal: kcal,
                    protein: protein,
                    carb: carb,
                    fat: fat,
                    isEstimated: true
                )
            }
            guard !items.isEmpty else { return nil }
            return .logMeal(meal: meal, items: items)

        case "log_sets":
            guard let exercise = (obj["exercise"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !exercise.isEmpty,
                  let rawSets = obj["sets"] as? [[String: Any]],
                  !rawSets.isEmpty else { return nil }
            let unitStr = (obj["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let unit: CoachWeightUnit = {
                if unitStr == "lb" || unitStr == "lbs" { return .lb }
                if unitStr == "kg" { return .kg }
                return WU.lb ? .lb : .kg
            }()
            let sets: [SetRow] = rawSets.compactMap { row in
                let wVal = flexDouble(row["w"]) ?? flexDouble(row["weight"])
                let rStr = flexRepsString(row["r"]) ?? flexRepsString(row["reps"]) ?? ""
                let wStr = wVal.map { $0 > 0 ? fmtNum($0) : "" } ?? ""
                guard !wStr.isEmpty || !rStr.isEmpty else { return nil }
                return SetRow(w: wStr, r: rStr, done: true)
            }
            guard !sets.isEmpty else { return nil }
            return .logSets(exercise: exercise, sets: sets, unit: unit)

        case "log_weight":
            guard let kg = flexDouble(obj["kg"]) ?? flexDouble(obj["weight"]), kg > 20, kg < 350 else {
                return nil
            }
            return .logWeight(kg: (kg * 100).rounded() / 100)

        default:
            return nil
        }
    }

    private static func decodeQuickReplies(_ jsonText: String) -> [String]? {
        guard let data = jsonText.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return nil
        }
        let cleaned = arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return cleaned.isEmpty ? nil : Array(cleaned.prefix(4))
    }

    private static func decodeCard(_ jsonText: String, allowDiet: Bool) -> CoachCardRequest? {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawType = (obj["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        switch rawType {
        case "lift_trend":
            guard let ex = (obj["exercise"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !ex.isEmpty else { return nil }
            return .liftTrend(exercise: ex)
        case "volume_week":
            return .volumeWeek
        case "diet_today":
            return allowDiet ? .dietToday : nil
        case "template_progress":
            let day = (obj["day"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .templateProgress(day: day?.isEmpty == false ? day : nil)
        default:
            return nil
        }
    }

    private static func decodeJumps(_ jsonText: String, allowDiet: Bool, allowHealthLab: Bool) -> [CoachJumpTarget]? {
        guard let data = jsonText.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return nil
        }
        let valid = arr.compactMap { raw -> CoachJumpTarget? in
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let target = CoachJumpTarget(rawValue: key) else { return nil }
            if (target == .diet || target == .dietGoal) && !allowDiet { return nil }
            if target == .supplements && !allowHealthLab { return nil }
            return target
        }
        return valid.isEmpty ? nil : Array(valid.prefix(4))
    }

    private static func decodeApprovalDraft(_ jsonText: String, allowDiet: Bool) -> CoachApprovalDraft? {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawType = (obj["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        let summary = (obj["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        switch rawType {
        case "edit_template":
            var dayEdits: [CoachTemplateDayEdit] = []
            if let rawDays = obj["days"] as? [[String: Any]], !rawDays.isEmpty {
                for d in rawDays {
                    if let edit = parseTemplateDayEdit(d) {
                        dayEdits.append(edit)
                    }
                }
            } else if let single = parseTemplateDayEdit(obj) {
                dayEdits.append(single)
            }
            guard !dayEdits.isEmpty else { return nil }
            return .editTemplate(summary: summary, days: dayEdits)

        case "set_diet_goal":
            guard allowDiet else { return nil }
            let protein = flexDouble(obj["protein"]).flatMap { $0 >= 30 && $0 <= 450 ? $0.rounded() : nil }
            let kcal = flexDouble(obj["kcal"]).flatMap { $0 >= 800 && $0 <= 7000 ? $0.rounded() : nil }
            guard protein != nil || kcal != nil else { return nil }
            return .setDietGoal(summary: summary, protein: protein, kcal: kcal)

        default:
            return nil
        }
    }

    private static func parseTemplateDayEdit(_ obj: [String: Any]) -> CoachTemplateDayEdit? {
        let day = (obj["day"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rawExs = obj["exercises"] as? [[String: Any]], !rawExs.isEmpty else { return nil }
        let exs: [CoachTemplateExerciseSpec] = rawExs.compactMap { row in
            guard let name = (row["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return nil }
            let sets = max(1, min(12, Int(flexDouble(row["sets"]) ?? 3)))
            let reps = flexRepsString(row["reps"]) ?? "8-12"
            return CoachTemplateExerciseSpec(name: name, sets: sets, reps: reps)
        }
        guard !exs.isEmpty else { return nil }
        return CoachTemplateDayEdit(day: day.isEmpty ? "day1" : day, title: title, exercises: exs)
    }

    private static func decodeTask(_ jsonText: String) -> CoachPlanWeekSpec? {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawType = (obj["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              rawType == "plan_week" else {
            return nil
        }
        let days = max(1, min(7, Int(flexDouble(obj["days"]) ?? 4)))
        let avoid = (obj["avoid"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let note = (obj["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return CoachPlanWeekSpec(days: days, avoid: avoid, note: note)
    }

    private static func decodeMemoryOps(_ jsonText: String) -> [CoachMemoryOp] {
        guard let data = jsonText.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        let dicts: [[String: Any]]
        if let single = raw as? [String: Any] {
            dicts = [single]
        } else if let arr = raw as? [[String: Any]] {
            dicts = arr
        } else {
            return []
        }
        return dicts.compactMap { obj in
            guard let op = (obj["op"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  ["add", "update", "remove", "delete"].contains(op) else { return nil }
            let id = (obj["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let kindStr = (obj["kind"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let kind = kindStr.flatMap(CoachMemoryKind.init(rawValue:))
            let text = (obj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if op == "add" || op == "update" {
                guard let text, !text.isEmpty else { return nil }
            }
            return CoachMemoryOp(op: op, id: id, kind: kind, text: text)
        }
    }

    private static func decodeUsedMemories(_ jsonText: String) -> [String]? {
        guard let data = jsonText.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return nil
        }
        let cleaned = arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return cleaned.isEmpty ? nil : Array(cleaned.prefix(5))
    }

    // MARK: - 用本地快照求值嵌入式 App 卡片（数字 100% 来自快照，不信任模型）

    static func resolveCard(
        _ req: CoachCardRequest,
        snapshot: CoachSnapshot,
        isChinese: Bool = AppLang.isChinese
    ) -> CoachCardData? {
        switch req {
        case .liftTrend(let rawExercise):
            let trimmed = rawExercise.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let canonical = DataVocab.englishToChineseExercise[lower] ?? trimmed
            guard let lift = snapshot.lifts.first(where: {
                $0.name == canonical
                    || $0.name.lowercased() == lower
                    || $0.displayName.lowercased() == lower
            }) else {
                return nil
            }
            let points = lift.weeklyBest.map(\.estimated1RM)
            let latest1RM = points.last ?? lift.prKg
            guard latest1RM > 0 else { return nil }

            let statusText: String = {
                guard points.count >= 2 else {
                    return isChinese ? "近期纪录" : "Recent best"
                }
                let latest = points.last ?? 0
                let tol = max(1.0, latest * 0.015)
                var flatWeeks = 1
                for v in points.dropLast().reversed() {
                    if abs(v - latest) <= tol { flatWeeks += 1 } else { break }
                }
                if flatWeeks >= 3 {
                    return isChinese ? "\(flatWeeks) 周持平" : "\(flatWeeks)w plateau"
                }
                let first = points.first ?? latest
                let diff = latest - first
                if diff > tol {
                    return isChinese
                        ? "12 周 +\(WU.deltaText(diff, inLb: lift.isLb))\(lift.unitSymbol)"
                        : "12w +\(WU.deltaText(diff, inLb: lift.isLb))\(lift.unitSymbol)"
                }
                if diff < -tol {
                    return isChinese
                        ? "12 周 -\(WU.deltaText(diff, inLb: lift.isLb))\(lift.unitSymbol)"
                        : "12w -\(WU.deltaText(diff, inLb: lift.isLb))\(lift.unitSymbol)"
                }
                return isChinese ? "走势平稳" : "Steady"
            }()

            return .liftTrend(
                exercise: lift.name,
                displayName: lift.displayName,
                latest1RMKg: latest1RM,
                statusText: statusText,
                points: points.isEmpty ? [latest1RM] : points,
                isLb: lift.isLb,
                unitSymbol: lift.unitSymbol
            )

        case .volumeWeek:
            guard snapshot.volume7d.totalSets > 0 else { return nil }
            let rows = Parts.strength.compactMap { p -> CoachCardData.VolumeRow? in
                guard let c = snapshot.volume7d.byPart[p], c > 0 else { return nil }
                return CoachCardData.VolumeRow(part: p, displayName: Parts.display(p), sets: c)
            }
            guard !rows.isEmpty else { return nil }
            return .volumeWeek(totalSets: snapshot.volume7d.totalSets, rows: rows)

        case .dietToday:
            guard let d = snapshot.diet else { return nil }
            return .dietToday(
                kcal: d.today.kcal,
                targetKcal: d.target.kcal,
                protein: d.today.protein,
                targetProtein: d.target.protein,
                carb: d.today.carb,
                targetCarb: d.target.carb,
                fat: d.today.fat,
                targetFat: d.target.fat
            )

        case .templateProgress(let dayHint):
            return resolveTemplateProgress(
                dayHint: dayHint,
                prepPlan: snapshot.plan.prepPlan,
                workouts: [],
                today: snapshot.today.date,
                isChinese: isChinese
            )
        }
    }

    /// 纯函数：按模板某一天 + 全部历史训练记录，本地计算每个动作的每周最好 e1RM（有氧按每周总分钟）与 4 周变化
    static func resolveTemplateProgress(
        dayHint: String?,
        prepPlan: PrepPlan,
        workouts: [Workout],
        today: String = Day.today,
        isChinese: Bool = AppLang.isChinese
    ) -> CoachCardData? {
        guard !prepPlan.days.isEmpty else { return nil }

        let targetDay: PrepDay = {
            if let hint = dayHint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
                if let idx = CoachApprovalEngine.findMatchingDayIndex(for: hint, in: prepPlan) {
                    return prepPlan.days[idx]
                }
                let lower = hint.lowercased()
                if let match = prepPlan.days.first(where: { $0.name.lowercased().contains(lower) || lower.contains($0.name.lowercased()) }) {
                    return match
                }
            }
            let idx = min(max(0, prepPlan.next), prepPlan.days.count - 1)
            return prepPlan.days[idx]
        }()

        let validExs = targetDay.exercises.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !validExs.isEmpty else { return nil }

        let validWorkouts = workouts.filter { $0.date <= today }.sorted { $0.date < $1.date }

        let rows: [CoachCardData.TemplateProgressRow] = validExs.map { prepEx in
            let canonical = DataVocab.englishToChineseExercise[prepEx.name.lowercased()] ?? prepEx.name
            let lower = canonical.lowercased()
            let isCardio = prepEx.cardio || Parts.of(canonical) == "有氧"
            let inLb = WU.lb(for: canonical)
            let sym = isCardio ? (isChinese ? "分钟" : "min") : WU.symbol(for: canonical)
            let disp = isChinese ? canonical : DataVocab.exercise(canonical)

            var byWeek: [String: Double] = [:]
            for w in validWorkouts {
                for ex in w.exercises where (ex.name == canonical || ex.name.lowercased() == lower || ex.displayName.lowercased() == lower) {
                    let wk = CoachSnapshot.weekStartMonday(for: w.date)
                    if isCardio || ex.isCardio {
                        let mins = ex.sets.compactMap { Double($0.min) }.reduce(0, +)
                        if mins > 0 {
                            byWeek[wk, default: 0] += mins
                        }
                    } else {
                        let scored = ProgressJudge.scoredSets(ex.sets)
                        let candidates = scored.isEmpty ? ex.sets.filter { $0.weight > 0 } : scored
                        for s in candidates {
                            let reps = max(1, s.reps)
                            let e1 = CoachSnapshot.epley1RM(weightKg: s.weight, reps: reps)
                            if e1 > (byWeek[wk] ?? 0) {
                                byWeek[wk] = e1
                            }
                        }
                    }
                }
            }

            let points = byWeek.keys.sorted().map { wk in
                CoachCardData.TemplateProgressPoint(weekStart: wk, value: byWeek[wk] ?? 0)
            }
            let latest = points.last
            let delta4w: Double? = {
                guard let last = latest, points.count >= 2 else { return nil }
                let cutoff = Day.add(last.weekStart, -28)
                // 优先找 4 周前及之前最近的一周；若历史不足 4 周则与最早一周对比
                let ref = points.dropLast().last(where: { $0.weekStart <= cutoff }) ?? points.first
                guard let r = ref else { return nil }
                return last.value - r.value
            }()

            return CoachCardData.TemplateProgressRow(
                exercise: canonical,
                displayName: disp,
                isCardio: isCardio,
                weeklyPoints: points,
                latestValue: latest?.value,
                delta4Weeks: delta4w,
                isLb: inLb,
                unitSymbol: sym
            )
        }

        return .templateProgress(dayTitle: targetDay.name, rows: rows)
    }

    // MARK: - 顶部「他正在看」数据胶囊（关闭分享开关或未同意健康数据时不显示）

    static func watchingPills(
        from snapshot: CoachSnapshot,
        enabledGroups: Set<CoachShareGroup>? = nil,
        healthConsented: Bool? = nil,
        includeDiet: Bool = FeatureFlags.diet,
        isChinese: Bool = AppLang.isChinese
    ) -> [CoachWatchingPill] {
        let enabled = enabledGroups ?? CoachPrivacy.enabledGroups()
        let consented = healthConsented ?? CoachPrivacy.isHealthConsented()
        var out: [CoachWatchingPill] = []

        if enabled.contains(.today) {
            let text: String
            if snapshot.today.isRestDay {
                text = isChinese ? "今天 休息日" : "Today Rest"
            } else if snapshot.today.cycleOn,
                      let idx = snapshot.today.cycleDayIndex,
                      snapshot.today.cycleTotalDays > 0 {
                let name = Cycle.name(snapshot.today.cycleStepParts)
                text = isChinese
                    ? "今天 \(name)日 \(idx + 1)/\(snapshot.today.cycleTotalDays)"
                    : "Today \(name) \(idx + 1)/\(snapshot.today.cycleTotalDays)"
            } else if !snapshot.today.plannedParts.isEmpty {
                let p = DataVocab.partsJoined(snapshot.today.plannedParts, separator: "+")
                text = isChinese ? "今天 \(p)" : "Today \(p)"
            } else {
                text = isChinese ? "今天 训练" : "Today"
            }
            out.append(CoachWatchingPill(id: "today", group: .today, text: text, destination: .log))
        }

        if includeDiet, enabled.contains(.diet), let d = snapshot.diet {
            let kcalStr = Health.formatIntWithCommas(Int(d.today.kcal.rounded()))
            let text = isChinese ? "已吃 \(kcalStr) kcal" : "Eaten \(kcalStr) kcal"
            out.append(CoachWatchingPill(id: "diet", group: .diet, text: text, destination: .diet))
        }

        if enabled.contains(.recovery), consented, let sleepMin = snapshot.recovery?.lastSleepMin, sleepMin > 0 {
            let total = Int(sleepMin.rounded())
            let h = total / 60, m = total % 60
            let sleepText = String(format: "%dh%02d", h, m)
            let text = isChinese ? "睡眠 \(sleepText)" : "Sleep \(sleepText)"
            out.append(CoachWatchingPill(id: "sleep", group: .recovery, text: text, destination: .sleep))
        }

        if enabled.contains(.volume), snapshot.volume7d.totalSets > 0 {
            let text = isChinese ? "本周 \(snapshot.volume7d.totalSets) 组" : "Week \(snapshot.volume7d.totalSets) sets"
            out.append(CoachWatchingPill(id: "volume", group: .volume, text: text, destination: .progress))
        }

        return out
    }

    private static func flexDouble(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String {
            let trimmed = s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(trimmed)
        }
        return nil
    }

    private static func flexRepsString(_ raw: Any?) -> String? {
        if let s = raw as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        if let i = raw as? Int, i > 0 { return String(i) }
        if let d = raw as? Double, d > 0 { return fmtNum(d) }
        return nil
    }

    // MARK: - 食物库优先校验（用户食物库 store.foods + 内置食物库 FoodDatabase；未命中则标「估算」）

    static func resolveMealItems(
        _ items: [CoachMealItem],
        userFoods: [FoodItem],
        builtinFoods: [BuiltinFood]
    ) -> [CoachMealItem] {
        items.map { item in
            let q = DietFoodKey.normalizedName(item.name)
            guard !q.isEmpty else { return item }

            // 1. 先查用户自己的食物库 store.foods
            if let userHit = matchUserFood(query: q, in: userFoods) {
                let g = item.grams > 0 ? item.grams : (userHit.unitGrams ?? 100)
                let scaled = userHit.per.scaled(grams: g)
                return CoachMealItem(
                    id: item.id,
                    name: item.name,
                    qty: item.qty,
                    grams: g,
                    kcal: scaled.kcal,
                    protein: scaled.protein,
                    carb: scaled.carb,
                    fat: scaled.fat,
                    isEstimated: false,
                    matchedFoodId: userHit.id
                )
            }

            // 2. 再查内置常见食物库 FoodDatabase
            if let builtinHit = FoodDatabase.search(item.name, in: builtinFoods, limit: 1).first {
                let g = item.grams > 0 ? item.grams : (builtinHit.unitGrams ?? 100)
                let scaled = builtinHit.nutrition.scaled(grams: g)
                return CoachMealItem(
                    id: item.id,
                    name: item.name,
                    qty: item.qty,
                    grams: g,
                    kcal: scaled.kcal,
                    protein: scaled.protein,
                    carb: scaled.carb,
                    fat: scaled.fat,
                    isEstimated: false,
                    matchedFoodId: nil
                )
            }

            // 3. 找不到则保留模型数值，标「估算」
            var est = item
            est.isEstimated = true
            return est
        }
    }

    @MainActor
    static func resolve(_ action: CoachAction, store: Store, foodDB: FoodDatabase = .shared) -> CoachAction {
        guard case let .logMeal(meal, items) = action else { return action }
        foodDB.loadCacheIfNeeded()
        let resolved = resolveMealItems(items, userFoods: store.foods, builtinFoods: foodDB.items)
        return .logMeal(meal: meal, items: resolved)
    }

    private static func matchUserFood(query: String, in foods: [FoodItem]) -> FoodItem? {
        if let exact = foods.first(where: { DietFoodKey.normalizedName($0.name) == query }) {
            return exact
        }
        if let prefix = foods.first(where: { DietFoodKey.normalizedName($0.name).hasPrefix(query) }) {
            return prefix
        }
        return foods.first(where: { DietFoodKey.normalizedName($0.name).contains(query) })
    }

    // MARK: - 写入 Store（确认后才调用）

    @MainActor
    static func apply(
        _ action: CoachAction,
        store: Store,
        current: Workout? = nil,
        day: String = Day.today,
        allowDiet: Bool = true
    ) {
        switch action {
        case .logMeal(let meal, let items):
            guard allowDiet else { return }
            let now = Date()
            for (offset, item) in items.enumerated() {
                let entry = MealEntry(
                    id: UUID(),
                    day: day,
                    meal: meal,
                    name: item.name,
                    grams: item.grams,
                    total: Nutrition(
                        kcal: item.kcal,
                        protein: item.protein,
                        fat: item.fat,
                        carb: item.carb
                    ),
                    foodId: item.matchedFoodId,
                    source: "coach",
                    createdAt: now.addingTimeInterval(Double(offset) * 0.001),
                    unitLabel: item.qty.isEmpty ? nil : item.qty
                )
                store.addMealEntry(entry)
            }

        case .logSets(let rawExercise, let rawSets, let unit):
            let trimmed = rawExercise.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !rawSets.isEmpty else { return }
            let canonicalName = DataVocab.englishToChineseExercise[trimmed.lowercased()] ?? trimmed
            let fromLb = (unit == .lb)
            let convertedSets: [SetRow] = rawSets.map { s in
                let storedW = s.w.isEmpty ? "" : WU.storedKgString(fromInput: s.w, fromLb: fromLb)
                return SetRow(w: storedW, r: s.r, min: s.min, p: s.p, done: true, tag: s.tag)
            }

            var target: Workout
            if let cur = current, let existing = store.workouts.first(where: { $0.id == cur.id }) {
                target = existing
            } else if let cur = current {
                target = cur
            } else if let latestToday = store.workouts
                .filter({ $0.date == day })
                .max(by: { $0.createdAt < $1.createdAt }) {
                target = latestToday
            } else {
                var w = Workout()
                w.date = day
                target = w
            }

            if let idx = target.exercises.firstIndex(where: { $0.name == canonicalName }) {
                target.exercises[idx].sets.append(contentsOf: convertedSets)
            } else {
                target.exercises.append(Exercise(name: canonicalName, sets: convertedSets))
            }

            if let part = Parts.of(canonicalName), !target.parts.contains(part) {
                target.parts.append(part)
                target.parts = Parts.all.filter { target.parts.contains($0) }
            }
            store.upsert(target)

        case .logWeight(let kg):
            guard kg > 0 else { return }
            store.logWeight(kg, on: day)
        }
    }

    // MARK: - 「改一下」回填文本

    func editPrefillText(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .logMeal(let meal, let items):
            let list = items.map { "\($0.name) \($0.qty)" }.joined(separator: isChinese ? "，" : ", ")
            return isChinese ? "\(meal.title)：\(list)" : "\(meal.title): \(list)"
        case .logSets(let exercise, let sets, let unit):
            let first = sets.first
            let w = first?.w ?? ""
            let r = first?.r ?? ""
            if isChinese {
                return "\(exercise) \(w)\(unit.rawValue) \(r)个 \(sets.count)组"
            }
            return "\(exercise) \(w)\(unit.rawValue) × \(r) for \(sets.count) sets"
        case .logWeight(let kg):
            return isChinese ? "今天体重 \(fmtNum(kg)) kg" : "Body weight \(fmtNum(kg)) kg today"
        }
    }
}
