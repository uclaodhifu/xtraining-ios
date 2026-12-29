import Foundation
import UIKit

// MARK: - 第 3 节：需要你确认（edit_template / set_diet_goal，同意才改，24 小时内可撤销）

enum CoachApprovalKind: String, Codable, Equatable {
    case editTemplate = "edit_template"
    case setDietGoal = "set_diet_goal"

    func displayTitle(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .editTemplate: return isChinese ? "改训练模板" : String(localized: "Edit Template")
        case .setDietGoal: return isChinese ? "改饮食目标" : String(localized: "Edit Diet Goal")
        }
    }
}

enum CoachApprovalStatus: String, Codable, Equatable {
    case pending
    case approved
    case rejected
    case reverted

    func shortText(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .pending: return isChinese ? "待确认" : String(localized: "Pending")
        case .approved: return isChinese ? "已同意" : String(localized: "Approved")
        case .rejected: return isChinese ? "已拒绝" : String(localized: "Skipped")
        case .reverted: return isChinese ? "已撤销" : String(localized: "Reverted")
        }
    }
}

struct CoachApprovalPayload: Codable, Equatable {
    var editDays: [CoachTemplateDayEdit]? = nil
    var replaceAllDays: Bool = false
    var protein: Double? = nil
    var kcal: Double? = nil
}

struct CoachApprovalUndoSnapshot: Codable, Equatable {
    var previousPrepPlan: PrepPlan? = nil
    var previousDietGoal: DietGoal? = nil
}

struct CoachApproval: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: CoachApprovalKind
    var summary: String
    var beforeText: String
    var afterText: String
    var payload: CoachApprovalPayload
    var status: CoachApprovalStatus = .pending
    var createdAt: Date = Date()
    var approvedAt: Date? = nil
    var undoSnapshot: CoachApprovalUndoSnapshot? = nil

    static let undoWindowSeconds: TimeInterval = 24 * 3600

    func canUndo(now: Date = Date()) -> Bool {
        guard status == .approved, let approvedAt, undoSnapshot != nil else { return false }
        let elapsed = now.timeIntervalSince(approvedAt)
        return elapsed >= 0 && elapsed <= Self.undoWindowSeconds
    }
}

enum CoachApprovalEngine {
    static func dayDisplayLabel(_ rawDay: String, isChinese: Bool = AppLang.isChinese) -> String {
        let key = rawDay.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let map: [String: (String, String)] = [
            "mon": ("周一", "Mon"), "monday": ("周一", "Mon"), "周一": ("周一", "Mon"),
            "tue": ("周二", "Tue"), "tuesday": ("周二", "Tue"), "周二": ("周二", "Tue"),
            "wed": ("周三", "Wed"), "wednesday": ("周三", "Wed"), "周三": ("周三", "Wed"),
            "thu": ("周四", "Thu"), "thursday": ("周四", "Thu"), "周四": ("周四", "Thu"),
            "fri": ("周五", "Fri"), "friday": ("周五", "Fri"), "周五": ("周五", "Fri"),
            "sat": ("周六", "Sat"), "saturday": ("周六", "Sat"), "周六": ("周六", "Sat"),
            "sun": ("周日", "Sun"), "sunday": ("周日", "Sun"), "周日": ("周日", "Sun"),
        ]
        if let hit = map[key] { return isChinese ? hit.0 : hit.1 }
        return rawDay
    }

    private static func dayTokens(_ rawDay: String) -> [String] {
        let key = rawDay.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups: [[String]] = [
            ["mon", "monday", "周一"],
            ["tue", "tuesday", "周二"],
            ["wed", "wednesday", "周三"],
            ["thu", "thursday", "周四"],
            ["fri", "friday", "周五"],
            ["sat", "saturday", "周六"],
            ["sun", "sunday", "周日"],
        ]
        if let g = groups.first(where: { $0.contains(key) }) { return g }
        return [key]
    }

    static func findMatchingDayIndex(for rawDay: String, in plan: PrepPlan) -> Int? {
        let tokens = dayTokens(rawDay)
        if let idx = plan.days.firstIndex(where: { day in
            let lower = day.name.lowercased()
            return tokens.contains { lower.contains($0) }
        }) {
            return idx
        }
        // 支持 "day1" / "1" 这样的序号匹配
        let digits = rawDay.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if let num = Int(digits), num >= 1, num <= plan.days.count {
            return num - 1
        }
        return nil
    }

    private static func localizedExerciseName(_ name: String, isChinese: Bool) -> String {
        if isChinese {
            return DataVocab.englishToChineseExercise[name.lowercased()] ?? name
        }
        return DataVocab.exerciseEnglishMap[name] ?? DataVocab.exercise(name)
    }

    static func formatExercises(_ exs: [PrepEx], isChinese: Bool = AppLang.isChinese) -> String {
        guard !exs.isEmpty else { return isChinese ? "无安排" : "Empty" }
        return exs.map { ex in
            let name = localizedExerciseName(ex.name, isChinese: isChinese)
            if ex.cardio {
                return "\(name) \(ex.reps)"
            }
            return isChinese ? "\(name) \(ex.sets) 组" : "\(name) \(ex.sets)×\(ex.reps)"
        }.joined(separator: " + ")
    }

    static func formatSpecs(_ specs: [CoachTemplateExerciseSpec], isChinese: Bool = AppLang.isChinese) -> String {
        guard !specs.isEmpty else { return isChinese ? "无安排" : "Empty" }
        return specs.map { spec in
            let name = localizedExerciseName(spec.name, isChinese: isChinese)
            return isChinese ? "\(name) \(spec.sets) 组" : "\(name) \(spec.sets)×\(spec.reps)"
        }.joined(separator: " + ")
    }

    static func buildApproval(
        from draft: CoachApprovalDraft,
        currentPlan: PrepPlan,
        currentDietGoal: DietGoal,
        replaceAllDays: Bool = false,
        isChinese: Bool = AppLang.isChinese
    ) -> CoachApproval {
        switch draft {
        case .editTemplate(let summary, let days):
            let beforeLines: [String]
            let afterLines: [String]
            if replaceAllDays {
                if currentPlan.days.isEmpty {
                    beforeLines = [isChinese ? "当前无备赛/训练模板" : "No existing template"]
                } else {
                    beforeLines = currentPlan.days.map { d in
                        "\(d.name) · \(formatExercises(d.exercises, isChinese: isChinese))"
                    }
                }
                afterLines = days.map { edit in
                    let label = edit.title ?? dayDisplayLabel(edit.day, isChinese: isChinese)
                    return "\(label) · \(formatSpecs(edit.exercises, isChinese: isChinese))"
                }
            } else {
                beforeLines = days.map { edit in
                    let label = dayDisplayLabel(edit.day, isChinese: isChinese)
                    if let idx = findMatchingDayIndex(for: edit.day, in: currentPlan) {
                        let d = currentPlan.days[idx]
                        return "\(d.name) · \(formatExercises(d.exercises, isChinese: isChinese))"
                    }
                    return isChinese ? "\(label) · 原先未安排" : "\(label) · Unscheduled"
                }
                afterLines = days.map { edit in
                    let label = dayDisplayLabel(edit.day, isChinese: isChinese)
                    return "\(label) · \(formatSpecs(edit.exercises, isChinese: isChinese))"
                }
            }

            let defaultSummary = isChinese
                ? (replaceAllDays ? "将这套 \(days.count) 天计划放进训练模板：" : "按建议调整你的训练模板：")
                : (replaceAllDays ? "Apply this \(days.count)-day plan to your template:" : "Update your training template:")
            return CoachApproval(
                kind: .editTemplate,
                summary: (summary?.isEmpty == false ? summary! : defaultSummary),
                beforeText: beforeLines.joined(separator: "\n"),
                afterText: afterLines.joined(separator: "\n"),
                payload: CoachApprovalPayload(editDays: days, replaceAllDays: replaceAllDays)
            )

        case .setDietGoal(let summary, let protein, let kcal):
            var beforeParts: [String] = []
            var afterParts: [String] = []
            if let newP = protein {
                let oldP = currentDietGoal.protein.map { "\(Int($0.rounded()))g" }
                    ?? (isChinese ? "自动" : "Auto")
                beforeParts.append(isChinese ? "每日蛋白 \(oldP)" : "Protein \(oldP)")
                afterParts.append(isChinese ? "每日蛋白 \(Int(newP.rounded()))g" : "Protein \(Int(newP.rounded()))g")
            }
            if let newK = kcal {
                beforeParts.append(isChinese ? "每日热量 \(Int(currentDietGoal.kcal.rounded())) kcal" : "Calories \(Int(currentDietGoal.kcal.rounded())) kcal")
                afterParts.append(isChinese ? "每日热量 \(Int(newK.rounded())) kcal" : "Calories \(Int(newK.rounded())) kcal")
            }
            let defaultSummary = isChinese ? "调整你的每日饮食目标：" : "Update your daily nutrition goal:"
            return CoachApproval(
                kind: .setDietGoal,
                summary: (summary?.isEmpty == false ? summary! : defaultSummary),
                beforeText: beforeParts.joined(separator: " · "),
                afterText: afterParts.joined(separator: " · "),
                payload: CoachApprovalPayload(protein: protein, kcal: kcal)
            )
        }
    }

    static func makePlanWeekApproval(
        days: [CoachPlannedDay],
        currentPlan: PrepPlan,
        isChinese: Bool = AppLang.isChinese
    ) -> CoachApproval {
        let edits = days.map { d in
            CoachTemplateDayEdit(
                day: d.day,
                title: d.label,
                exercises: d.exercises
            )
        }
        let summary = isChinese
            ? "把排好的下周 \(days.count) 天计划放进训练模板："
            : "Save this \(days.count)-day plan to your workout template:"
        return buildApproval(
            from: .editTemplate(summary: summary, days: edits),
            currentPlan: currentPlan,
            currentDietGoal: DietGoal(),
            replaceAllDays: true,
            isChinese: isChinese
        )
    }

    /// 执行同意：同意前绝不写数据；同意后记录完整 undoSnapshot 再写
    @discardableResult
    static func approve(
        _ approval: inout CoachApproval,
        prepPlan: inout PrepPlan,
        dietGoal: inout DietGoal,
        allowDiet: Bool = FeatureFlags.diet,
        now: Date = Date()
    ) -> Bool {
        guard approval.status == .pending else { return false }

        switch approval.kind {
        case .editTemplate:
            guard let edits = approval.payload.editDays, !edits.isEmpty else { return false }
            let previous = prepPlan
            if approval.payload.replaceAllDays {
                prepPlan.days = edits.map { edit in
                    let title = edit.title ?? dayDisplayLabel(edit.day)
                    let exs = edit.exercises.map { PrepEx(name: $0.name, sets: $0.sets, reps: $0.reps) }
                    return PrepDay(name: title, exercises: exs)
                }
                prepPlan.next = 0
            } else {
                for edit in edits {
                    let exs = edit.exercises.map { PrepEx(name: $0.name, sets: $0.sets, reps: $0.reps) }
                    if let idx = findMatchingDayIndex(for: edit.day, in: prepPlan) {
                        prepPlan.days[idx].exercises = exs
                    } else {
                        let title = edit.title ?? dayDisplayLabel(edit.day)
                        prepPlan.days.append(PrepDay(name: title, exercises: exs))
                    }
                }
            }
            approval.undoSnapshot = CoachApprovalUndoSnapshot(previousPrepPlan: previous)
            approval.status = .approved
            approval.approvedAt = now
            return true

        case .setDietGoal:
            guard allowDiet else { return false }
            let previous = dietGoal
            if let p = approval.payload.protein, p > 0 {
                dietGoal.protein = p.rounded()
            }
            if let k = approval.payload.kcal, k >= 800 {
                dietGoal.kcal = k.rounded()
            }
            approval.undoSnapshot = CoachApprovalUndoSnapshot(previousDietGoal: previous)
            approval.status = .approved
            approval.approvedAt = now
            return true
        }
    }

    /// 拒绝：保持数据不动，仅标记状态
    static func reject(_ approval: inout CoachApproval) {
        guard approval.status == .pending else { return }
        approval.status = .rejected
    }

    /// 24 小时内撤销，完整恢复改前状态
    @discardableResult
    static func undo(
        _ approval: inout CoachApproval,
        prepPlan: inout PrepPlan,
        dietGoal: inout DietGoal,
        now: Date = Date()
    ) -> Bool {
        guard approval.canUndo(now: now), let snap = approval.undoSnapshot else { return false }
        switch approval.kind {
        case .editTemplate:
            if let prev = snap.previousPrepPlan {
                prepPlan = prev
            }
        case .setDietGoal:
            if let prev = snap.previousDietGoal {
                dietGoal = prev
            }
        }
        approval.status = .reverted
        return true
    }
}

// MARK: - 第 4 节：交给他的事（后台排计划 plan_week + 动作库严格校验）

enum CoachTaskStatus: String, Codable, Equatable {
    case running
    case paused       // 切后台没做完 → 「回来接着做」
    case completed
    case failed
}

struct CoachPlannedDay: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var day: String
    var label: String
    var exercises: [CoachTemplateExerciseSpec]

    enum CodingKeys: String, CodingKey {
        case day, label, exercises
    }

    init(id: UUID = UUID(), day: String, label: String, exercises: [CoachTemplateExerciseSpec]) {
        self.id = id
        self.day = day
        self.label = label
        self.exercises = exercises
    }

    static func == (lhs: CoachPlannedDay, rhs: CoachPlannedDay) -> Bool {
        lhs.day == rhs.day && lhs.label == rhs.label && lhs.exercises == rhs.exercises
    }
}

struct CoachTask: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: String = "plan_week"
    var title: String
    var subtitle: String
    var status: CoachTaskStatus
    var spec: CoachPlanWeekSpec
    var plannedDays: [CoachPlannedDay] = []
    var errorMessage: String? = nil
    var createdAt: Date = Date()
}

/// 动作库校验器：plan_week 返回的每个动作名都必须能在动作库里对上，对不上的可重来一次，再不行直接去掉
enum CoachPlanValidator {
    static func knownExerciseNames(extraAllowed: [String] = []) -> Set<String> {
        var set = Set<String>()
        for ex in ExerciseLib.all {
            set.insert(ex.name)
        }
        for list in Parts.library.values {
            for name in list { set.insert(name) }
        }
        for name in DataVocab.exerciseEnglishMap.keys {
            set.insert(name)
        }
        for extra in extraAllowed {
            let t = extra.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { set.insert(t) }
        }
        return set
    }

    /// 尝试把任意动作名匹配到动作库中的规范中文名；对不上返回 nil
    static func resolveExerciseName(_ raw: String, extraAllowed: [String] = []) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let known = knownExerciseNames(extraAllowed: extraAllowed)
        if known.contains(trimmed) { return trimmed }

        let lower = trimmed.lowercased()
        if let mapped = DataVocab.englishToChineseExercise[lower], known.contains(mapped) {
            return mapped
        }
        if let libHit = ExerciseLib.all.first(where: { $0.enName.lowercased() == lower }) {
            return libHit.name
        }
        if let extraHit = extraAllowed.first(where: { $0.lowercased() == lower }) {
            return extraHit
        }
        return nil
    }

    /// 解析模型返回的 JSON 计划
    static func parsePlanJSON(_ raw: String) -> [CoachPlannedDay]? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let nl = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: nl)...])
            }
            if let close = s.range(of: "```", options: .backwards) {
                s = String(s[..<close.lowerBound])
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}") else { return nil }
        let slice = String(s[start...end])
        guard let data = slice.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawDays = obj["days"] as? [[String: Any]], !rawDays.isEmpty else {
            return nil
        }

        let parsed: [CoachPlannedDay] = rawDays.compactMap { d in
            let dayCode = (d["day"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "mon"
            let label = (d["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (d["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? CoachApprovalEngine.dayDisplayLabel(dayCode)
            guard let rawExs = d["exercises"] as? [[String: Any]], !rawExs.isEmpty else { return nil }
            let exs: [CoachTemplateExerciseSpec] = rawExs.compactMap { row in
                guard let name = (row["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else { return nil }
                let sets: Int = {
                    if let i = row["sets"] as? Int { return max(1, min(12, i)) }
                    if let d = row["sets"] as? Double { return max(1, min(12, Int(d))) }
                    return 3
                }()
                let reps: String = {
                    if let s = row["reps"] as? String, !s.isEmpty { return s }
                    if let i = row["reps"] as? Int { return "\(i)" }
                    return "8-12"
                }()
                return CoachTemplateExerciseSpec(name: name, sets: sets, reps: reps)
            }
            guard !exs.isEmpty else { return nil }
            return CoachPlannedDay(day: dayCode, label: label, exercises: exs)
        }
        return parsed.isEmpty ? nil : parsed
    }

    /// 校验并过滤：返回动作库里合法的日程 + 所有对不上的动作名
    static func validateAndFilter(
        days: [CoachPlannedDay],
        extraAllowed: [String] = []
    ) -> (validDays: [CoachPlannedDay], invalidNames: [String]) {
        var invalid: [String] = []
        var validDays: [CoachPlannedDay] = []

        for d in days {
            var goodExs: [CoachTemplateExerciseSpec] = []
            for ex in d.exercises {
                if let canonical = resolveExerciseName(ex.name, extraAllowed: extraAllowed) {
                    goodExs.append(CoachTemplateExerciseSpec(name: canonical, sets: ex.sets, reps: ex.reps))
                } else {
                    if !invalid.contains(ex.name) {
                        invalid.append(ex.name)
                    }
                }
            }
            if !goodExs.isEmpty {
                validDays.append(CoachPlannedDay(day: d.day, label: d.label, exercises: goodExs))
            }
        }
        return (validDays, invalid)
    }

    static func summaryLine(for days: [CoachPlannedDay]) -> String {
        days.map(\.label).joined(separator: " · ")
    }
}

// MARK: - 第 1 节：一条主线程（CoachItem + CoachThreadStore）

struct CoachHitRef: Codable, Identifiable, Equatable {
    var id: String
    var title: String
}

enum CoachItem: Codable, Identifiable, Equatable {
    case user(id: UUID, text: String, createdAt: Date)
    case assistant(
        id: UUID,
        text: String,
        usedMemory: [String],
        savedMemories: [CoachMemoryChange],
        hits: [CoachHitRef],
        quickReplies: [String],
        jumps: [CoachJumpTarget],
        sources: [CoachWebSource] = [],
        searchSuggestionsHTML: String? = nil,
        rawTransportData: Data? = nil,
        fellBackOffline: Bool = false,
        queries: [CoachQuery] = [],
        failed: Bool,
        createdAt: Date
    )
    case brief(id: UUID, brief: CoachBrief, createdAt: Date)
    case approval(id: UUID, approval: CoachApproval, createdAt: Date)
    case task(id: UUID, task: CoachTask, createdAt: Date)
    case action(id: UUID, action: CoachAction, state: CoachActionState, createdAt: Date)
    case card(id: UUID, card: CoachCardRequest, createdAt: Date)
    case dayDivider(id: UUID, date: Date)
    case notice(id: UUID, text: String, createdAt: Date)

    var id: UUID {
        switch self {
        case .user(let id, _, _): return id
        case .assistant(let id, _, _, _, _, _, _, _, _, _, _, _, _, _): return id
        case .brief(let id, _, _): return id
        case .approval(let id, _, _): return id
        case .task(let id, _, _): return id
        case .action(let id, _, _, _): return id
        case .card(let id, _, _): return id
        case .dayDivider(let id, _): return id
        case .notice(let id, _, _): return id
        }
    }

    var timestamp: Date {
        switch self {
        case .user(_, _, let d): return d
        case .assistant(_, _, _, _, _, _, _, _, _, _, _, _, _, let d): return d
        case .brief(_, _, let d): return d
        case .approval(_, _, let d): return d
        case .task(_, _, let d): return d
        case .action(_, _, _, let d): return d
        case .card(_, _, let d): return d
        case .dayDivider(_, let d): return d
        case .notice(_, _, let d): return d
        }
    }

    var isDayDivider: Bool {
        if case .dayDivider = self { return true }
        return false
    }

    private enum TopKeys: String, CodingKey {
        case user, assistant, brief, approval, task, action, card, dayDivider, notice
    }
    private enum AssistantKeys: String, CodingKey {
        case id, text, usedMemory, savedMemories, hits, quickReplies, jumps
        case sources, searchSuggestionsHTML, rawTransportData, fellBackOffline, queries, failed, createdAt
    }
    private enum GenericKeys: String, CodingKey {
        case id, text, createdAt, brief, approval, task, action, state, card, date
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: TopKeys.self)
        if c.contains(.user) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .user)
            self = .user(
                id: try s.decode(UUID.self, forKey: .id),
                text: try s.decode(String.self, forKey: .text),
                createdAt: try s.decode(Date.self, forKey: .createdAt)
            )
        } else if c.contains(.assistant) {
            let s = try c.nestedContainer(keyedBy: AssistantKeys.self, forKey: .assistant)
            self = .assistant(
                id: try s.decode(UUID.self, forKey: .id),
                text: try s.decode(String.self, forKey: .text),
                usedMemory: try s.decodeIfPresent([String].self, forKey: .usedMemory) ?? [],
                savedMemories: try s.decodeIfPresent([CoachMemoryChange].self, forKey: .savedMemories) ?? [],
                hits: try s.decodeIfPresent([CoachHitRef].self, forKey: .hits) ?? [],
                quickReplies: try s.decodeIfPresent([String].self, forKey: .quickReplies) ?? [],
                jumps: try s.decodeIfPresent([CoachJumpTarget].self, forKey: .jumps) ?? [],
                sources: try s.decodeIfPresent([CoachWebSource].self, forKey: .sources) ?? [],
                searchSuggestionsHTML: try s.decodeIfPresent(String.self, forKey: .searchSuggestionsHTML),
                rawTransportData: try s.decodeIfPresent(Data.self, forKey: .rawTransportData),
                fellBackOffline: try s.decodeIfPresent(Bool.self, forKey: .fellBackOffline) ?? false,
                queries: try s.decodeIfPresent([CoachQuery].self, forKey: .queries) ?? [],
                failed: try s.decodeIfPresent(Bool.self, forKey: .failed) ?? false,
                createdAt: try s.decode(Date.self, forKey: .createdAt)
            )
        } else if c.contains(.brief) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .brief)
            self = .brief(id: try s.decode(UUID.self, forKey: .id), brief: try s.decode(CoachBrief.self, forKey: .brief), createdAt: try s.decode(Date.self, forKey: .createdAt))
        } else if c.contains(.approval) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .approval)
            self = .approval(id: try s.decode(UUID.self, forKey: .id), approval: try s.decode(CoachApproval.self, forKey: .approval), createdAt: try s.decode(Date.self, forKey: .createdAt))
        } else if c.contains(.task) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .task)
            self = .task(id: try s.decode(UUID.self, forKey: .id), task: try s.decode(CoachTask.self, forKey: .task), createdAt: try s.decode(Date.self, forKey: .createdAt))
        } else if c.contains(.action) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .action)
            self = .action(id: try s.decode(UUID.self, forKey: .id), action: try s.decode(CoachAction.self, forKey: .action), state: try s.decode(CoachActionState.self, forKey: .state), createdAt: try s.decode(Date.self, forKey: .createdAt))
        } else if c.contains(.card) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .card)
            self = .card(id: try s.decode(UUID.self, forKey: .id), card: try s.decode(CoachCardRequest.self, forKey: .card), createdAt: try s.decode(Date.self, forKey: .createdAt))
        } else if c.contains(.dayDivider) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .dayDivider)
            self = .dayDivider(id: try s.decode(UUID.self, forKey: .id), date: try s.decode(Date.self, forKey: .date))
        } else if c.contains(.notice) {
            let s = try c.nestedContainer(keyedBy: GenericKeys.self, forKey: .notice)
            self = .notice(id: try s.decode(UUID.self, forKey: .id), text: try s.decode(String.self, forKey: .text), createdAt: try s.decode(Date.self, forKey: .createdAt))
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown CoachItem"))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: TopKeys.self)
        switch self {
        case .user(let id, let text, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .user)
            try s.encode(id, forKey: .id); try s.encode(text, forKey: .text); try s.encode(createdAt, forKey: .createdAt)
        case .assistant(let id, let text, let used, let saved, let hits, let quicks, let jumps, let sources, let sugHTML, let rawData, let offline, let queries, let failed, let createdAt):
            var s = c.nestedContainer(keyedBy: AssistantKeys.self, forKey: .assistant)
            try s.encode(id, forKey: .id); try s.encode(text, forKey: .text)
            try s.encode(used, forKey: .usedMemory); try s.encode(saved, forKey: .savedMemories)
            try s.encode(hits, forKey: .hits); try s.encode(quicks, forKey: .quickReplies)
            try s.encode(jumps, forKey: .jumps); try s.encode(sources, forKey: .sources)
            try s.encodeIfPresent(sugHTML, forKey: .searchSuggestionsHTML)
            try s.encodeIfPresent(rawData, forKey: .rawTransportData)
            try s.encode(offline, forKey: .fellBackOffline)
            try s.encode(queries, forKey: .queries)
            try s.encode(failed, forKey: .failed); try s.encode(createdAt, forKey: .createdAt)
        case .brief(let id, let brief, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .brief)
            try s.encode(id, forKey: .id); try s.encode(brief, forKey: .brief); try s.encode(createdAt, forKey: .createdAt)
        case .approval(let id, let approval, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .approval)
            try s.encode(id, forKey: .id); try s.encode(approval, forKey: .approval); try s.encode(createdAt, forKey: .createdAt)
        case .task(let id, let task, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .task)
            try s.encode(id, forKey: .id); try s.encode(task, forKey: .task); try s.encode(createdAt, forKey: .createdAt)
        case .action(let id, let action, let state, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .action)
            try s.encode(id, forKey: .id); try s.encode(action, forKey: .action)
            try s.encode(state, forKey: .state); try s.encode(createdAt, forKey: .createdAt)
        case .card(let id, let card, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .card)
            try s.encode(id, forKey: .id); try s.encode(card, forKey: .card); try s.encode(createdAt, forKey: .createdAt)
        case .dayDivider(let id, let date):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .dayDivider)
            try s.encode(id, forKey: .id); try s.encode(date, forKey: .date)
        case .notice(let id, let text, let createdAt):
            var s = c.nestedContainer(keyedBy: GenericKeys.self, forKey: .notice)
            try s.encode(id, forKey: .id); try s.encode(text, forKey: .text); try s.encode(createdAt, forKey: .createdAt)
        }
    }
}

@MainActor
final class CoachThreadStore: ObservableObject {
    static let shared = CoachThreadStore()
    static let maxItems = 600
    static let maxQueryRounds = 3
    static let maxHistoryTurns = 30
    static let maxHistoryChars = 6000

    typealias StreamExecutor = @Sendable (
        _ config: CoachConfig,
        _ system: String,
        _ messages: [(role: String, content: String)],
        _ onDelta: @MainActor @escaping (String) -> Void
    ) async throws -> String

    @Published private(set) var items: [CoachItem] = []
    @Published var busy = false
    @Published var activeAssistantID: UUID? = nil
    @Published var webStatusText: String? = nil
    @Published var queryStatusText: String? = nil
    private(set) var lastIntent: CoachIntent? = nil

    var transportFactory: (CoachConfig) -> CoachTransport = { cfg in
        CoachTransportRunner.makeTransport(config: cfg)
    }
    var streamExecutor: StreamExecutor? = nil

    private let fileURL: URL
    private let memoryStore: CoachMemoryStore
    private var streamTask: Task<Void, Never>?
    private var backgroundTasks: [UUID: Task<Void, Never>] = [:]
    private var bgTaskIdentifiers: [UUID: UIBackgroundTaskIdentifier] = [:]

    init(fileURL: URL? = nil, memoryStore: CoachMemoryStore = .shared) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        self.memoryStore = memoryStore
        load()
    }

    static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("coach-thread.json")
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            items = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([CoachItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
    }

    func save() {
        trimIfNeeded()
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private func trimIfNeeded() {
        if items.count > Self.maxItems {
            items.removeFirst(items.count - Self.maxItems)
        }
    }

    // MARK: - 便捷查询

    var pendingApprovals: [CoachApproval] {
        items.compactMap { item in
            if case .approval(_, let ap, _) = item, ap.status == .pending { return ap }
            return nil
        }
    }

    var latestTodayBrief: CoachBrief? {
        let today = Day.today
        return items.reversed().compactMap { item in
            if case .brief(_, let b, _) = item, b.date == today { return b }
            return nil
        }.first
    }

    func itemID(forApprovalID approvalID: UUID) -> UUID? {
        items.first(where: {
            if case .approval(_, let ap, _) = $0 { return ap.id == approvalID }
            return false
        })?.id
    }

    // MARK: - 追加元素（自动按天插 dayDivider + 600 条裁剪）

    @discardableResult
    func append(_ item: CoachItem, calendar: Calendar = .current) -> CoachItem {
        if !item.isDayDivider {
            let lastNonDividerDate = items.last(where: { !$0.isDayDivider })?.timestamp
            if let lastDate = lastNonDividerDate {
                if !calendar.isDate(lastDate, inSameDayAs: item.timestamp) {
                    items.append(.dayDivider(id: UUID(), date: item.timestamp))
                }
            } else {
                items.append(.dayDivider(id: UUID(), date: item.timestamp))
            }
        }
        items.append(item)
        save()
        return item
    }

    func replaceAllForDemo(_ demoItems: [CoachItem]) {
        items = demoItems
    }

    // MARK: - 发给模型的历史（最近 30 条且总字数 ≤ 6000 字，从最旧的开始裁剪）

    nonisolated static func trimTurns(_ turns: [CoachTurn], maxTurns: Int = CoachThreadStore.maxHistoryTurns, maxChars: Int = CoachThreadStore.maxHistoryChars) -> [CoachTurn] {
        var sliced = turns.count > maxTurns ? Array(turns.suffix(maxTurns)) : turns
        var total = sliced.reduce(0) { $0 + $1.content.count }
        while sliced.count > 1 && total > maxChars {
            total -= sliced[0].content.count
            sliced.removeFirst()
        }
        return sliced
    }

    func modelMessages(limit: Int = CoachThreadStore.maxHistoryTurns, maxChars: Int = CoachThreadStore.maxHistoryChars) -> [(role: String, content: String)] {
        modelTurns(limit: limit, maxChars: maxChars).map { ($0.role, $0.content) }
    }

    func modelTurns(limit: Int = CoachThreadStore.maxHistoryTurns, maxChars: Int = CoachThreadStore.maxHistoryChars) -> [CoachTurn] {
        var out: [CoachTurn] = []
        for item in items {
            switch item {
            case .dayDivider, .notice:
                continue
            case .user(_, let text, _):
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(CoachTurn(role: "user", content: t)) }
            case .assistant(_, let text, _, _, _, _, _, _, _, let rawData, _, _, let failed, _):
                guard !failed else { continue }
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(CoachTurn(role: "assistant", content: t, raw: rawData)) }
            case .brief(_, let brief, _):
                out.append(CoachTurn(role: "assistant", content: "[晨报] \(brief.oneLineSummary)"))
            case .approval(_, let ap, _):
                out.append(CoachTurn(role: "assistant", content: "[确认卡·\(ap.kind.displayTitle(isChinese: true))] \(ap.summary) \(ap.afterText)（\(ap.status.shortText(isChinese: true))）"))
            case .task(_, let task, _):
                out.append(CoachTurn(role: "assistant", content: "[后台任务] \(task.title)（\(task.status.rawValue)）\(task.subtitle)"))
            case .action(_, let act, let state, _):
                out.append(CoachTurn(role: "assistant", content: "[记录卡] \(act.oneLineSummary)（\(state.rawValue)）"))
            case .card(_, let card, _):
                out.append(CoachTurn(role: "assistant", content: "[数据卡] \(card.oneLineSummary)"))
            }
        }
        return Self.trimTurns(out, maxTurns: limit, maxChars: maxChars)
    }

    // MARK: - 每天第一次打开生成当天晨报（当天只一条，插在当天最上面）

    @discardableResult
    func ensureTodayBrief(
        snapshot: CoachSnapshot,
        includeDiet: Bool = FeatureFlags.diet,
        includeHealthLab: Bool = FeatureFlags.healthLab,
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) -> CoachBrief {
        let today = snapshot.today.date
        if let existing = items.compactMap({ item -> CoachBrief? in
            if case .brief(_, let b, _) = item, b.date == today { return b }
            return nil
        }).first {
            return existing
        }

        var brief = CoachBrief.make(
            snapshot: snapshot,
            includeDiet: includeDiet,
            includeHealthLab: includeHealthLab
        )
        if let cached = CoachBrief.loadCachedTitle(for: today, defaults: defaults) {
            brief.aiTitle = cached
        }

        let cal = Calendar.current
        let approvalToInsert = brief.generatedApproval
        let briefItem = CoachItem.brief(id: UUID(), brief: brief, createdAt: now)

        // 如果今天已经有消息，则插到今天第一条非分隔项之前；否则正常追加到末尾（附带当天 dayDivider）
        if let firstTodayIdx = items.firstIndex(where: { !$0.isDayDivider && cal.isDate($0.timestamp, inSameDayAs: now) }) {
            items.insert(briefItem, at: firstTodayIdx)
            if let ap = approvalToInsert {
                items.insert(.approval(id: UUID(), approval: ap, createdAt: now), at: firstTodayIdx + 1)
            }
            save()
        } else {
            _ = append(briefItem)
            if let ap = approvalToInsert {
                _ = append(.approval(id: UUID(), approval: ap, createdAt: now))
            }
        }
        return brief
    }

    /// 如果今天晨报还没有 AI 标题且已配好 Key，异步补齐一句 ≤30 字标题并缓存
    func populateTodayBriefTitleIfNeeded(defaults: UserDefaults = .standard) async {
        guard !DemoMode.active, CoachConfig.canSend else { return }
        let today = Day.today
        guard let idx = items.firstIndex(where: {
            if case .brief(_, let b, _) = $0 { return b.date == today }
            return false
        }) else { return }

        guard case .brief(let itemID, var brief, let createdAt) = items[idx] else { return }
        if let existing = brief.aiTitle, !existing.isEmpty { return }
        if let cached = CoachBrief.loadCachedTitle(for: today, defaults: defaults) {
            brief.aiTitle = cached
            items[idx] = .brief(id: itemID, brief: brief, createdAt: createdAt)
            save()
            return
        }

        if let title = await CoachBrief.generateAITitle(brief: brief) {
            CoachBrief.saveCachedTitle(title, for: today, defaults: defaults)
            if let curIdx = items.firstIndex(where: { $0.id == itemID }),
               case .brief(_, var latestBrief, let ts) = items[curIdx] {
                latestBrief.aiTitle = title
                items[curIdx] = .brief(id: itemID, brief: latestBrief, createdAt: ts)
                save()
            }
        }
    }

    // MARK: - 发送消息（按服务商走传输层 + 联网搜索 + 400 离线降级 + 最多 3 轮 xt-query 本地查询循环 + 解析全部块）

    @discardableResult
    func migrateLegacyModelIfNeeded(
        for provider: CoachProvider? = nil,
        defaults: UserDefaults = .standard,
        isChinese: Bool = AppLang.isChinese
    ) -> Bool {
        guard let migrated = CoachConfig.migrateLegacyModelIfNeeded(for: provider, defaults: defaults) else {
            return false
        }
        let msg = isChinese
            ? "已经把模型换成 \(migrated.newModel)，回答会更准"
            : "Switched model to \(migrated.newModel) for more accurate replies."
        _ = append(.notice(id: UUID(), text: msg, createdAt: Date()))
        return true
    }

    @discardableResult
    func insertTemplateProgressCard(day: String?) -> UUID {
        let item = CoachItem.card(id: UUID(), card: .templateProgress(day: day), createdAt: Date())
        _ = append(item)
        return item.id
    }

    func send(
        _ text: String,
        mode: CoachMode,
        store: Store,
        current: Workout?,
        useData: Bool,
        viewingContext: String? = nil
    ) {
        streamTask = Task { [weak self] in
            guard let self else { return }
            await self.sendAndAwait(
                text,
                mode: mode,
                store: store,
                current: current,
                useData: useData,
                viewingContext: viewingContext
            )
        }
    }

    func sendAndAwait(
        _ text: String,
        mode: CoachMode,
        store: Store,
        current: Workout?,
        useData: Bool,
        viewingContext: String? = nil,
        allowDietOverride: Bool? = nil,
        enabledGroupsOverride: Set<CoachShareGroup>? = nil
    ) async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }

        let now = Date()
        _ = append(.user(id: UUID(), text: q, createdAt: now))
        var loopTurns = modelTurns(limit: Self.maxHistoryTurns, maxChars: Self.maxHistoryChars)

        let assistantID = UUID()
        _ = append(.assistant(
            id: assistantID,
            text: "",
            usedMemory: [],
            savedMemories: [],
            hits: [],
            quickReplies: [],
            jumps: [],
            sources: [],
            searchSuggestionsHTML: nil,
            rawTransportData: nil,
            fellBackOffline: false,
            queries: [],
            failed: false,
            createdAt: now
        ))

        busy = true
        activeAssistantID = assistantID
        webStatusText = nil
        queryStatusText = nil
        PetBus.shared.set(.thinking)
        let cfg = CoachConfig.load()
        let webOn = CoachWebSettings.isEnabled(for: cfg.provider)
        let allowDiet = allowDietOverride ?? FeatureFlags.diet
        let allowHealthLab = FeatureFlags.healthLab
        let customExecutor = self.streamExecutor
        let transport = customExecutor == nil ? transportFactory(cfg) : nil

        defer {
            self.busy = false
            self.activeAssistantID = nil
            self.webStatusText = nil
            self.queryStatusText = nil
        }

        let freshCtx: CoachContext? = useData
            ? await CoachContext.buildAsync(store: store, current: current, viewingContext: viewingContext)
            : nil
        let intent = CoachIntent.detect(
            q,
            today: Day.today,
            store: store,
            previous: self.lastIntent,
            enabledGroups: enabledGroupsOverride,
            allowDiet: allowDiet
        )
        self.lastIntent = intent

        var executedQueries: [CoachQuery] = []
        if useData && !intent.queries.isEmpty {
            let pre = CoachIntent.runPreQueries(
                for: intent,
                store: store,
                today: Day.today,
                enabledGroups: enabledGroupsOverride,
                allowDiet: allowDiet
            ) { status in
                self.queryStatusText = status
            }
            executedQueries.append(contentsOf: pre.executed)
            if let hiddenMsg = pre.hiddenMessage {
                let insertIdx = max(0, loopTurns.count - 1)
                loopTurns.insert(CoachTurn(role: "user", content: hiddenMsg), at: insertIdx)
            }
            self.queryStatusText = nil
        }

        let extra = freshCtx?.items.first(where: {
            $0.0.hasPrefix("这次训练") || $0.0 == "今天已练"
                || $0.0 == String(localized: "Current Workout")
                || $0.0 == String(localized: "Today's Workout")
        })?.1 ?? ""
        let hits = await Task.detached {
            CoachKB.shared.search(q + " " + String(extra.prefix(60)), topK: 5)
        }.value
        let sys = CoachClient.systemPrompt(mode: mode, profile: freshCtx?.items ?? [], hits: hits, webEnabled: webOn, intent: intent)
        let hitRefs = hits.map { CoachHitRef(id: $0.id, title: AppLang.isChinese ? $0.title : ($0.source?.citation ?? $0.title)) }
        self.updateAssistant(id: assistantID) { $0.hits = hitRefs }

        do {
            var allSources: [CoachWebSource] = []
            var seenSourceURLs: Set<String> = []
            var latestSuggestionsHTML: String? = nil
            var latestRaw: Data? = nil
            var anyFellBackOffline = false
            var finalParsed = CoachAction.ParseResult(clean: "", actions: [], quickReplies: [])
            var queryRound = 0
            var hitQueryCap = false

            while true {
                let reqOptions = CoachRequestOptions(
                    web: webOn,
                    thinking: intent.isComplex,
                    temperature: intent.recommendedTemperature(afterQuery: queryRound > 0 || !executedQueries.isEmpty)
                )
                let reply: CoachReply
                if let customExecutor {
                    let rawFull = try await customExecutor(cfg, sys, loopTurns.map { ($0.role, $0.content) }) { full in
                        let partial = CoachAction.parseAll(full, allowDiet: allowDiet, allowHealthLab: allowHealthLab)
                        self.updateAssistant(id: assistantID) { $0.text = partial.clean }
                        if PetBus.shared.state != .speaking { PetBus.shared.set(.speaking) }
                    }
                    reply = CoachReply(text: rawFull)
                } else {
                    let activeTransport = transport ?? CoachTransportRunner.makeTransport(config: cfg)
                    reply = try await CoachTransportRunner.streamWithFallback(
                        transport: activeTransport,
                        system: sys,
                        history: loopTurns,
                        options: reqOptions
                    ) { event in
                        switch event {
                        case .thinking:
                            self.webStatusText = AppLang.isChinese ? "正在想…" : "Thinking…"
                        case .searching(let queries):
                            let joined = queries.joined(separator: "、")
                            self.webStatusText = AppLang.isChinese ? "正在搜索：\(joined)" : "Searching: \(joined)"
                        case .reading(let urlStr):
                            let host = CoachTransportRunner.hostDisplay(from: urlStr)
                            self.webStatusText = AppLang.isChinese ? "正在读：\(host)" : "Reading: \(host)"
                        case .text(let full):
                            if !full.isEmpty {
                                self.webStatusText = nil
                            }
                            let partial = CoachAction.parseAll(full, allowDiet: allowDiet, allowHealthLab: allowHealthLab)
                            self.updateAssistant(id: assistantID) { $0.text = partial.clean }
                            if PetBus.shared.state != .speaking { PetBus.shared.set(.speaking) }
                        }
                    }
                }

                for src in reply.sources where seenSourceURLs.insert(src.url).inserted {
                    allSources.append(src)
                }
                if let html = reply.searchSuggestionsHTML {
                    latestSuggestionsHTML = html
                }
                if let raw = reply.raw {
                    latestRaw = raw
                }
                if reply.fellBackOffline {
                    anyFellBackOffline = true
                }

                finalParsed = CoachAction.parseAll(reply.text, allowDiet: allowDiet, allowHealthLab: allowHealthLab)
                if finalParsed.fenceFallbacks > 0 {
                    BugLog.add("Coach fence fallback n=\(finalParsed.fenceFallbacks) provider=\(cfg.provider.rawValue)")
                }

                if !finalParsed.queries.isEmpty {
                    let batch = Array(finalParsed.queries.prefix(CoachQuery.maxQueriesPerTurn))
                    executedQueries.append(contentsOf: batch)
                    queryRound += 1

                    if queryRound >= Self.maxQueryRounds {
                        hitQueryCap = true
                        break
                    }

                    // 在回答位置展示灰字查询提示，本地跑完结果交给下一轮模型
                    self.webStatusText = nil
                    self.queryStatusText = batch.first?.statusText()
                    var resultSections: [String] = []
                    for query in batch {
                        self.queryStatusText = query.statusText()
                        let res = CoachQuery.run(
                            query,
                            store: store,
                            today: Day.today,
                            enabledGroups: enabledGroupsOverride,
                            allowDiet: allowDiet
                        )
                        resultSections.append(res)
                    }

                    // 把本轮带查询块的消息和本地结果拼进临时历史，不写入可见线程
                    loopTurns.append(CoachTurn(role: "assistant", content: reply.text, raw: reply.raw))
                    let hiddenResult = "【App 查询结果，用户看不到】\n" + resultSections.joined(separator: "\n\n")
                    loopTurns.append(CoachTurn(role: "user", content: hiddenResult))
                    self.queryStatusText = nil
                    continue
                }
                break
            }

            if hitQueryCap {
                let capNote = AppLang.isChinese
                    ? "查得有点多，你可以说具体点。"
                    : String(localized: "That took several lookups—try narrowing your question a bit.")
                if finalParsed.clean.isEmpty {
                    finalParsed.clean = capNote
                } else {
                    finalParsed.clean += "\n\n" + capNote
                }
            }

            let resolvedActions = finalParsed.actions.map { CoachAction.resolve($0, store: store) }

            // 1) 写入记忆（xt-memory）+ 更新用到记忆（xt-used）
            let memChanges = self.memoryStore.apply(ops: finalParsed.memoryOps)
            if !finalParsed.usedMemories.isEmpty {
                _ = self.memoryStore.markUsed(names: finalParsed.usedMemories)
            }

            // 2) 更新回答文本、来源胶囊、Gemini 搜索建议 HTML、回传 raw、离线降级标记、查询记录与标签
            self.updateAssistant(id: assistantID) { state in
                state.text = finalParsed.clean
                state.used = finalParsed.usedMemories
                state.saved = memChanges
                state.quicks = finalParsed.quickReplies
                state.jumps = finalParsed.jumps
                state.sources = allSources
                state.sugHTML = latestSuggestionsHTML
                state.rawData = latestRaw
                state.offline = anyFellBackOffline
                state.queries = executedQueries
            }

            // 3) 嵌入式本地卡片（xt-card）与记录确认卡（xt-action: log_meal / log_sets / log_weight）
            let cardNow = Date()
            for cardReq in finalParsed.cards {
                _ = self.append(.card(id: UUID(), card: cardReq, createdAt: cardNow))
            }
            for act in resolvedActions {
                _ = self.append(.action(id: UUID(), action: act, state: .pending, createdAt: cardNow))
            }

            // 4) 需要你确认卡（edit_template / set_diet_goal，绝不直接写库）
            let currentPlan = PrepStore.shared.plan
            let currentDiet = store.dietGoal
            for draft in finalParsed.approvalDrafts {
                let approval = CoachApprovalEngine.buildApproval(
                    from: draft,
                    currentPlan: currentPlan,
                    currentDietGoal: currentDiet
                )
                _ = self.append(.approval(id: UUID(), approval: approval, createdAt: cardNow))
                if UIApplication.shared.applicationState != .active {
                    CoachNotifier.sendImmediateIfInBackground(
                        category: .approval,
                        title: AppLang.isChinese ? "大队长有件事等你确认" : String(localized: "Coach Needs Your Confirmation"),
                        body: approval.summary,
                        route: "approval",
                        approvalID: approval.id
                    )
                }
            }

            // 5) 交给他的后台任务（xt-task: plan_week）
            for taskSpec in finalParsed.tasks {
                self.startPlanWeekTask(spec: taskSpec, store: store)
            }

            // 6) 朗读
            if current != nil,
               let firstSetAction = resolvedActions.first(where: { if case .logSets = $0 { return true }; return false }),
               let confirmSpeech = CoachVoice.confirmPrompt(for: firstSetAction) {
                CoachVoiceManager.shared.speakIfNeeded(confirmSpeech)
            } else {
                CoachVoiceManager.shared.speakIfNeeded(finalParsed.clean)
            }

            self.save()
            PetBus.shared.set(.idle)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                PetBus.shared.set(.idle)
                return
            }
            let errMsg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            let isModelGone = (error as? CoachHTTPError)?.isModelUnavailable == true
            self.updateAssistant(id: assistantID) { state in
                state.text = errMsg
                state.failed = true
                if isModelGone {
                    state.jumps = [.settings]
                }
            }
            self.save()
            PetBus.shared.set(.idle)
        }
    }

    private struct AssistantFields {
        var text: String
        var used: [String]
        var saved: [CoachMemoryChange]
        var createdAt: Date
        var hits: [CoachHitRef]
        var quicks: [String]
        var jumps: [CoachJumpTarget]
        var sources: [CoachWebSource]
        var sugHTML: String?
        var rawData: Data?
        var offline: Bool
        var queries: [CoachQuery]
        var failed: Bool
    }

    private func updateAssistant(
        id: UUID,
        mutate: (inout AssistantFields) -> Void
    ) {
        guard let idx = items.firstIndex(where: { $0.id == id }),
              case .assistant(let aid, let text, let used, let saved, let hits, let quicks, let jumps, let sources, let sugHTML, let rawData, let offline, let queries, let failed, let createdAt) = items[idx] else {
            return
        }
        var fields = AssistantFields(
            text: text,
            used: used,
            saved: saved,
            createdAt: createdAt,
            hits: hits,
            quicks: quicks,
            jumps: jumps,
            sources: sources,
            sugHTML: sugHTML,
            rawData: rawData,
            offline: offline,
            queries: queries,
            failed: failed
        )
        mutate(&fields)
        items[idx] = .assistant(
            id: aid,
            text: fields.text,
            usedMemory: fields.used,
            savedMemories: fields.saved,
            hits: fields.hits,
            quickReplies: fields.quicks,
            jumps: fields.jumps,
            sources: fields.sources,
            searchSuggestionsHTML: fields.sugHTML,
            rawTransportData: fields.rawData,
            fellBackOffline: fields.offline,
            queries: fields.queries,
            failed: fields.failed,
            createdAt: fields.createdAt
        )
    }

    // MARK: - 交互状态变更（记录卡 / 确认卡 / 记忆撤销 / 后台任务）

    func markActionState(itemID: UUID, state: CoachActionState) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              case .action(let id, let action, _, let createdAt) = items[idx] else { return }
        items[idx] = .action(id: id, action: action, state: state, createdAt: createdAt)
        save()
    }

    @discardableResult
    func approve(itemID: UUID, store: Store, prepStore: PrepStore = .shared, now: Date = Date()) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              case .approval(let id, var ap, let createdAt) = items[idx] else { return false }
        var plan = prepStore.plan
        var diet = store.dietGoal
        let ok = CoachApprovalEngine.approve(&ap, prepPlan: &plan, dietGoal: &diet, allowDiet: FeatureFlags.diet, now: now)
        guard ok else { return false }
        prepStore.plan = plan
        store.dietGoal = diet
        items[idx] = .approval(id: id, approval: ap, createdAt: createdAt)
        save()
        return true
    }

    func reject(itemID: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              case .approval(let id, var ap, let createdAt) = items[idx] else { return }
        CoachApprovalEngine.reject(&ap)
        items[idx] = .approval(id: id, approval: ap, createdAt: createdAt)
        save()
    }

    @discardableResult
    func undoApproval(itemID: UUID, store: Store, prepStore: PrepStore = .shared, now: Date = Date()) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              case .approval(let id, var ap, let createdAt) = items[idx] else { return false }
        var plan = prepStore.plan
        var diet = store.dietGoal
        let ok = CoachApprovalEngine.undo(&ap, prepPlan: &plan, dietGoal: &diet, now: now)
        guard ok else { return false }
        prepStore.plan = plan
        store.dietGoal = diet
        items[idx] = .approval(id: id, approval: ap, createdAt: createdAt)
        save()
        return true
    }

    func undoMemoryChange(assistantItemID: UUID, changeID: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == assistantItemID }),
              case .assistant(let id, let text, let used, var saved, let hits, let quicks, let jumps, let sources, let sugHTML, let rawData, let offline, let queries, let failed, let createdAt) = items[idx],
              let cIdx = saved.firstIndex(where: { $0.id == changeID }) else { return }
        if memoryStore.undo(saved[cIdx]) {
            saved[cIdx].undone = true
            items[idx] = .assistant(
                id: id,
                text: text,
                usedMemory: used,
                savedMemories: saved,
                hits: hits,
                quickReplies: quicks,
                jumps: jumps,
                sources: sources,
                searchSuggestionsHTML: sugHTML,
                rawTransportData: rawData,
                fellBackOffline: offline,
                queries: queries,
                failed: failed,
                createdAt: createdAt
            )
            save()
        }
    }

    /// 把已完成的 plan_week 任务转为一张 edit_template 确认卡插进线程
    @discardableResult
    func insertApprovalForCompletedTask(taskItemID: UUID, prepStore: PrepStore = .shared) -> CoachApproval? {
        guard let idx = items.firstIndex(where: { $0.id == taskItemID }),
              case .task(_, let task, _) = items[idx],
              task.status == .completed,
              !task.plannedDays.isEmpty else { return nil }
        let approval = CoachApprovalEngine.makePlanWeekApproval(
            days: task.plannedDays,
            currentPlan: prepStore.plan
        )
        _ = append(.approval(id: UUID(), approval: approval, createdAt: Date()))
        return approval
    }

    // MARK: - 后台任务执行（plan_week：动作库校验 + 重试一次 + beginBackgroundTask 保活）

    func startPlanWeekTask(spec: CoachPlanWeekSpec, store: Store) {
        let isChinese = AppLang.isChinese
        let title = isChinese
            ? "正在做：下周 \(spec.days) 天训练计划"
            : "Working on: \(spec.days)-day plan for next week"
        let taskObj = CoachTask(
            title: title,
            subtitle: spec.avoid.isEmpty
                ? (isChinese ? "结合你的近期记录和记忆排课中…" : "Building from your logs & memories…")
                : (isChinese ? "避开 \(spec.avoid.map { CoachApprovalEngine.dayDisplayLabel($0) }.joined(separator: "、"))…" : "Avoiding \(spec.avoid.joined(separator: ", "))…"),
            status: .running,
            spec: spec
        )
        let itemID = UUID()
        _ = append(.task(id: itemID, task: taskObj, createdAt: Date()))
        executePlanWeek(itemID: itemID, spec: spec, store: store)
    }

    /// App 重新回到前台时，自动恢复被后台中断的「回来接着做」任务
    func resumePausedTasksIfNeeded(store: Store) {
        guard FeatureFlags.coachChat, !DemoMode.active, CoachConfig.canSend else { return }
        for item in items {
            if case .task(let id, var task, let createdAt) = item, task.status == .paused {
                task.status = .running
                task.title = AppLang.isChinese
                    ? "正在做：下周 \(task.spec.days) 天训练计划"
                    : "Working on: \(task.spec.days)-day plan for next week"
                updateTaskItem(id: id, task: task, createdAt: createdAt)
                executePlanWeek(itemID: id, spec: task.spec, store: store)
            }
        }
    }

    private func executePlanWeek(itemID: UUID, spec: CoachPlanWeekSpec, store: Store) {
        let cfg = CoachConfig.load()
        let isChinese = AppLang.isChinese

        let bgID = UIApplication.shared.beginBackgroundTask(withName: "coach-plan-week-\(itemID.uuidString)") { [weak self] in
            Task { @MainActor in
                self?.markTaskPaused(itemID: itemID)
            }
        }
        bgTaskIdentifiers[itemID] = bgID

        let runner = Task { [weak self] in
            guard let self else { return }
            defer {
                self.endBackgroundTask(for: itemID)
                self.backgroundTasks[itemID] = nil
            }

            let snap = await CoachSnapshot.collect(store: store, current: nil)
            let profile = CoachSnapshot.render(snap, budget: 2200)
            let extraAllowed = store.allExerciseNames
            let libraryList = Array(CoachPlanValidator.knownExerciseNames(extraAllowed: extraAllowed)).sorted().joined(separator: "、")
            let profileBlock = profile.map { "- \($0.0): \($0.1)" }.joined(separator: "\n")
            let avoidText = spec.avoid.isEmpty ? "无" : spec.avoid.joined(separator: ", ")

            let sys = """
            你是 X Training 私人教练「大队长」。请严格输出合法 JSON（不要任何解释文字），为用户排下周 \(spec.days) 天训练计划，避开：\(avoidText)。
            所有动作的 name 必须严格从以下动作库中选择，禁止编造库外动作名：
            \(libraryList)
            输出格式：
            {"days":[{"day":"mon","label":"周一腿","exercises":[{"name":"深蹲","sets":4,"reps":"6-8"}]}]}
            """
            let userPrompt = "用户当前档案与记忆：\n\(profileBlock)\n\(spec.note ?? "")"

            do {
                let firstReply = try await CoachClient.complete(config: cfg, system: sys, user: userPrompt, timeout: 45)
                var days = CoachPlanValidator.parsePlanJSON(firstReply) ?? []
                var check = CoachPlanValidator.validateAndFilter(days: days, extraAllowed: extraAllowed)

                // 有动作对不上动作库 → 让模型重来一次；再不行就去掉
                if !check.invalidNames.isEmpty || check.validDays.isEmpty {
                    let retryPrompt = """
                    刚才输出的动作名中以下不在动作库：\(check.invalidNames.joined(separator: "、"))。
                    请重新输出完整 JSON，所有 name 必须严格来自允许的动作库列表，不要编造新名字。
                    """
                    if let secondReply = try? await CoachClient.complete(config: cfg, system: sys, user: userPrompt + "\n\n" + retryPrompt, timeout: 45),
                       let retriedDays = CoachPlanValidator.parsePlanJSON(secondReply) {
                        days = retriedDays
                        check = CoachPlanValidator.validateAndFilter(days: days, extraAllowed: extraAllowed)
                    }
                }

                guard !check.validDays.isEmpty else {
                    self.markTaskFailed(itemID: itemID, message: isChinese ? "没能生成有效计划，请再试一次。" : "Could not build a valid plan. Please try again.")
                    return
                }

                let doneTitle = isChinese
                    ? "下周 \(check.validDays.count) 天训练计划已排好"
                    : "Next week's \(check.validDays.count)-day plan is ready"
                let sub = CoachPlanValidator.summaryLine(for: check.validDays)

                if let idx = self.items.firstIndex(where: { $0.id == itemID }),
                   case .task(_, var t, let ts) = self.items[idx] {
                    t.status = .completed
                    t.title = doneTitle
                    t.subtitle = sub
                    t.plannedDays = check.validDays
                    t.errorMessage = nil
                    self.updateTaskItem(id: itemID, task: t, createdAt: ts)
                }

                if UIApplication.shared.applicationState != .active {
                    CoachNotifier.sendImmediateIfInBackground(
                        category: .taskDone,
                        title: isChinese ? "下周计划排好了" : String(localized: "Next Week's Plan Is Ready"),
                        body: sub,
                        route: "taskDone"
                    )
                }
            } catch {
                if Task.isCancelled {
                    self.markTaskPaused(itemID: itemID)
                    return
                }
                self.markTaskFailed(itemID: itemID, message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
        backgroundTasks[itemID] = runner
    }

    private func markTaskPaused(itemID: UUID) {
        backgroundTasks[itemID]?.cancel()
        backgroundTasks[itemID] = nil
        endBackgroundTask(for: itemID)
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              case .task(_, var t, let ts) = items[idx],
              t.status == .running else { return }
        t.status = .paused
        t.subtitle = AppLang.isChinese ? "回来接着做" : String(localized: "Will resume when you return")
        updateTaskItem(id: itemID, task: t, createdAt: ts)
    }

    private func markTaskFailed(itemID: UUID, message: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              case .task(_, var t, let ts) = items[idx] else { return }
        t.status = .failed
        t.errorMessage = message
        t.subtitle = message
        updateTaskItem(id: itemID, task: t, createdAt: ts)
    }

    private func updateTaskItem(id: UUID, task: CoachTask, createdAt: Date) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx] = .task(id: id, task: task, createdAt: createdAt)
        save()
    }

    private func endBackgroundTask(for itemID: UUID) {
        if let bgID = bgTaskIdentifiers.removeValue(forKey: itemID), bgID != .invalid {
            UIApplication.shared.endBackgroundTask(bgID)
        }
    }

    func stop() {
        streamTask?.cancel()
        busy = false
        PetBus.shared.set(.idle)
    }

    func clear() {
        stop()
        for (id, t) in backgroundTasks {
            t.cancel()
            endBackgroundTask(for: id)
        }
        backgroundTasks.removeAll()
        items = []
        lastIntent = nil
        save()
    }
}
