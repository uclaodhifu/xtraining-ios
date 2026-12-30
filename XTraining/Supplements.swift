import Foundation
import SwiftUI
import UserNotifications
import Vision
import UIKit

// MARK: - 2.1 补剂柜核心数据模型（严格对应需求规格 2.1）

struct Nutrient: Codable, Hashable, Identifiable {
    var id: String { "\(key)-\(unit)" }
    var key: String     // "vitD","iron","calcium","magnesium","zinc","fishOil","creatine","vitC","b12","folate","b6","vitA"
    var amount: Double  // 每粒/每勺含量
    var unit: String    // IU / mg / μg / g
}

struct Supplement: Codable, Identifiable, Hashable {
    enum Slot: String, Codable, CaseIterable, Identifiable {
        case wake
        case breakfast
        case lunch
        case dinner
        case postWorkout
        case bedtime

        var id: String { rawValue }

        var title: String {
            switch self {
            case .wake: return AppLang.isChinese ? "起床空腹" : String(localized: "Empty Stomach")
            case .breakfast: return AppLang.isChinese ? "早饭后" : String(localized: "After Breakfast")
            case .lunch: return AppLang.isChinese ? "午饭后" : String(localized: "After Lunch")
            case .dinner: return AppLang.isChinese ? "晚饭后" : String(localized: "After Dinner")
            case .postWorkout: return AppLang.isChinese ? "练后" : String(localized: "Post-Workout")
            case .bedtime: return AppLang.isChinese ? "睡前" : String(localized: "Bedtime")
            }
        }

        var shortTitle: String {
            switch self {
            case .wake: return AppLang.isChinese ? "起床" : String(localized: "Wake")
            case .breakfast: return AppLang.isChinese ? "早饭后" : String(localized: "Breakfast")
            case .lunch: return AppLang.isChinese ? "午饭后" : String(localized: "Lunch")
            case .dinner: return AppLang.isChinese ? "晚饭后" : String(localized: "Dinner")
            case .postWorkout: return AppLang.isChinese ? "练后" : String(localized: "Post-Workout")
            case .bedtime: return AppLang.isChinese ? "睡前" : String(localized: "Bedtime")
            }
        }

        var defaultHourMinute: (hour: Int, minute: Int)? {
            switch self {
            case .wake: return (7, 30)
            case .breakfast: return (8, 30)
            case .lunch: return (12, 30)
            case .dinner: return (18, 30)
            case .postWorkout: return nil
            case .bedtime: return (22, 30)
            }
        }

        /// 补剂打卡同步进饮食时对应的餐次
        var mappedDietMeal: DietMeal {
            switch self {
            case .wake, .breakfast: return .breakfast
            case .lunch: return .lunch
            case .dinner: return .dinner
            case .postWorkout, .bedtime: return .snack
            }
        }
    }

    enum DoseSource: String, Codable, Hashable {
        case report
        case custom
    }

    var id: UUID = UUID()
    var name: String
    var nutrients: [Nutrient]
    var perServing: String      // "粒" / "片" / "勺" / "g"
    var dose: Double            // 每天几粒/几勺
    var slot: Slot
    var doseSource: DoseSource
    var remaining: Int?
    var active: Bool = true
    var nutrition: Nutrition? = nil   // 可选：每次打卡计入饮食的热量与宏量

    var isLoggedToDiet: Bool {
        guard let n = nutrition else { return false }
        return n.kcal > 0 || n.protein > 0 || n.carb > 0 || n.fat > 0
    }

    /// 名字含蛋白粉 / 乳清 / whey / 增肌粉 / 鱼油 / 酪蛋白 时返回默认营养预设
    static func defaultNutritionPreset(for name: String) -> Nutrition? {
        let raw = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let lower = raw.lowercased()
        if raw.contains("增肌粉") || lower.contains("mass gainer") || lower.contains("weight gainer") {
            return Nutrition(kcal: 380, protein: 30, fat: 2, carb: 60)
        }
        if raw.contains("蛋白粉") || raw.contains("乳清") || raw.contains("酪蛋白")
            || lower.contains("whey") || lower.contains("casein") || lower.contains("protein powder") {
            return Nutrition(kcal: 120, protein: 24, fat: 1.5, carb: 3)
        }
        if raw.contains("鱼油") || lower.contains("fish oil") || lower.contains("omega") {
            return Nutrition(kcal: 18, protein: 0, fat: 2, carb: 0)
        }
        return nil
    }

    /// 同步饮食条目时使用的估算克数（仅作记录克数，总营养直接用 nutrition）
    var estimatedDietGrams: Double {
        let raw = name.lowercased()
        if raw.contains("增肌粉") || raw.contains("gainer") { return max(1, (100 * max(dose, 1)).rounded()) }
        if raw.contains("蛋白粉") || raw.contains("乳清") || raw.contains("酪蛋白") || raw.contains("whey") || raw.contains("casein") {
            return max(1, (30 * max(dose, 1)).rounded())
        }
        if perServing == "g" { return max(1, dose) }
        return max(1, dose * 2)
    }

    /// 记入饮食的补剂在列表页使用的副标题（如「1 勺 30 g · 蛋白 24 g · 120 kcal」）
    var dietRowSubtitle: String {
        guard let n = nutrition, isLoggedToDiet else { return rowSubtitle }
        var parts: [String] = []
        if let amt = primaryAmountText, amt.replacingOccurrences(of: " ", with: "") != doseText.replacingOccurrences(of: " ", with: "") {
            parts.append("\(doseText) \(amt)")
        } else if (name.contains("蛋白粉") || name.contains("乳清") || name.contains("酪蛋白") || name.lowercased().contains("whey") || name.lowercased().contains("casein")) && perServing == "勺" {
            parts.append("\(doseText) \(Int(estimatedDietGrams.rounded())) g")
        } else {
            parts.append(doseText)
        }
        if n.protein >= 1 {
            parts.append(AppLang.isChinese ? "蛋白 \(fmtNum(n.protein)) g" : "Protein \(fmtNum(n.protein)) g")
        } else if n.fat >= 0.5 {
            parts.append(AppLang.isChinese ? "脂肪 \(fmtNum(n.fat)) g" : "Fat \(fmtNum(n.fat)) g")
        } else if n.carb >= 1 {
            parts.append(AppLang.isChinese ? "碳水 \(fmtNum(n.carb)) g" : "Carbs \(fmtNum(n.carb)) g")
        }
        parts.append("\(Int(n.kcal.rounded())) kcal")
        return parts.joined(separator: " · ")
    }

    /// 剩余可吃天数（例如 96 粒 ÷ 每天 2 粒 = 48 天）
    var remainingDays: Int? {
        SupplementRules.remainingDays(remaining: remaining, dailyDose: dose)
    }

    var isRunningLow: Bool {
        guard active, let days = remainingDays else { return false }
        return days <= 7
    }

    var displayPerServing: String {
        if AppLang.isChinese { return perServing }
        switch perServing {
        case "粒": return dose == 1 ? "cap" : "caps"
        case "片": return dose == 1 ? "tab" : "tabs"
        case "勺": return dose == 1 ? "scoop" : "scoops"
        default: return perServing
        }
    }

    var doseText: String {
        let dStr = fmtNum(dose)
        if AppLang.isChinese {
            return "\(dStr) \(perServing)"
        }
        return "\(dStr) \(displayPerServing)"
    }

    var primaryAmountText: String? {
        guard let first = nutrients.first, first.amount > 0 else { return nil }
        let total = first.amount * max(dose, 0)
        return "\(fmtNum(total)) \(first.unit)"
    }

    var briefTip: String? {
        guard let first = nutrients.first,
              let meta = SupplementRules.shared.nutrientMeta(first.key) else { return nil }
        let tip = AppLang.isChinese ? meta.tipZh : meta.tipEn
        return tip.isEmpty ? nil : tip
    }

    var rowSubtitle: String {
        var parts: [String] = [doseText]
        if let amt = primaryAmountText {
            // 若 doseText 已经是 "5 g" 且 amt 也是 "5 g" 则不重复
            if amt.replacingOccurrences(of: " ", with: "") != doseText.replacingOccurrences(of: " ", with: "") {
                parts.append(amt)
            }
        }
        if let tip = briefTip {
            parts.append(tip)
        }
        return parts.joined(separator: " · ")
    }
}

struct IntakeLog: Codable, Hashable, Identifiable {
    enum Status: String, Codable, Hashable {
        case taken
        case skipped
        case missed
    }

    var id: String { "\(date)-\(supplementId.uuidString)" }
    var date: String
    var supplementId: UUID
    var status: Status
}

// MARK: - 补剂提醒时间配置
struct SupplementReminderConfig: Codable, Hashable {
    var enabled: Bool = true
    var morningOverview: Bool = false   // 早上 7:30 一条总览（默认关）
    var slotMinutes: [String: Int] = [  // slot.rawValue -> 距 00:00 的分钟数
        Supplement.Slot.wake.rawValue: 7 * 60 + 30,
        Supplement.Slot.breakfast.rawValue: 8 * 60 + 30,
        Supplement.Slot.lunch.rawValue: 12 * 60 + 30,
        Supplement.Slot.dinner.rawValue: 18 * 60 + 30,
        Supplement.Slot.bedtime.rawValue: 22 * 60 + 30,
    ]

    func minutes(for slot: Supplement.Slot) -> Int? {
        if slot == .postWorkout { return nil }
        if let v = slotMinutes[slot.rawValue] { return v }
        if let def = slot.defaultHourMinute { return def.hour * 60 + def.minute }
        return nil
    }

    mutating func setTime(hour: Int, minute: Int, for slot: Supplement.Slot) {
        guard slot != .postWorkout else { return }
        slotMinutes[slot.rawValue] = max(0, min(23 * 60 + 59, hour * 60 + minute))
    }

    func timeLabel(for slot: Supplement.Slot) -> String {
        if slot == .postWorkout {
            return AppLang.isChinese ? "练完提醒" : String(localized: "After Workout")
        }
        guard let mins = minutes(for: slot) else { return "" }
        return String(format: "%d:%02d", mins / 60, mins % 60)
    }
}

// MARK: - 2.6 规则表与知识库加载（从 health-kb.json + supplement-aliases.json 读取）

struct KBSupplementSource: Codable, Hashable {
    let name: String
    var nameEn: String? = nil
    var displayName: String { AppLang.isChinese ? name : (nameEn ?? name) }
    let year: String
    let url: String
}

struct KBSupplementLabRule: Codable, Hashable {
    let indicatorId: String
    let minVal: Double?
    let maxVal: Double?
    let minDose: Double
    let maxDose: Double
    let defaultDose: Double
    let recheckMonths: Int
    let summaryZh: String
    let summaryEn: String
    let basisZh: String
    let basisEn: String
}

struct KBSupplementMeta: Codable, Hashable, Identifiable {
    var id: String { key }
    let key: String
    let nameZh: String
    let nameEn: String
    let unit: String
    let ulAdult: Double?
    let ulAge51Plus: Double?
    let defaultSlot: String
    let tipZh: String
    let tipEn: String
    let conflictsWith: [String]
    let suggestedAltSlot: String
    let sources: [KBSupplementSource]
    let labRules: [KBSupplementLabRule]

    var displayName: String { AppLang.isChinese ? nameZh : nameEn }
    var slot: Supplement.Slot { Supplement.Slot(rawValue: defaultSlot) ?? .breakfast }
    var altSlot: Supplement.Slot { Supplement.Slot(rawValue: suggestedAltSlot) ?? .bedtime }
}

struct SupplementAliasEntry: Codable, Hashable {
    let key: String
    let nameZh: String
    let nameEn: String
    let defaultUnit: String
    let defaultAmount: Double
    let defaultPerServing: String
    let isComplex: Bool?
    let defaultNutrients: [Nutrient]?
    let aliases: [String]
}

struct NutrientTotalSummary: Identifiable, Hashable {
    var id: String { key }
    let key: String
    let name: String
    let totalAmount: Double
    let unit: String
    let upperLimit: Double?
    var isOverLimit: Bool {
        guard let ul = upperLimit, ul > 0 else { return false }
        return totalAmount > ul + 1e-6
    }
    var ratio: Double {
        guard let ul = upperLimit, ul > 0 else { return 0 }
        return totalAmount / ul
    }
}

struct SupplementConflict: Identifiable, Hashable {
    var id: String { "\(slot.rawValue)-\(firstId.uuidString)-\(secondId.uuidString)" }
    let slot: Supplement.Slot
    let firstId: UUID
    let firstName: String
    let firstKey: String
    let secondId: UUID
    let secondName: String
    let secondKey: String
    let targetSupplementId: UUID
    let targetSupplementName: String
    let suggestedSlot: Supplement.Slot

    var message: String {
        if AppLang.isChinese {
            return "\(firstName) 和 \(secondName) 抢吸收，建议把 \(targetSupplementName) 改到\(suggestedSlot.title)"
        }
        return "\(firstName) and \(secondName) compete for absorption — move \(targetSupplementName) to \(suggestedSlot.title)"
    }
}

struct LabDoseRecommendation: Equatable {
    let nutrientKey: String
    let indicatorId: String
    let indicatorValue: Double
    let minAmount: Double
    let maxAmount: Double
    let recommendedAmount: Double
    let unit: String
    let recommendedServings: Double
    let recheckMonths: Int
    let summary: String
    let basis: String
}

final class SupplementRules: @unchecked Sendable {
    static let shared = SupplementRules()

    private struct KBEnvelope: Decodable {
        let version: String?
        let checkedAt: String?
        let supplements: [KBSupplementMeta]?
    }

    private struct AliasEnvelope: Decodable {
        let items: [SupplementAliasEntry]
    }

    let metas: [KBSupplementMeta]
    let byKey: [String: KBSupplementMeta]
    let aliases: [SupplementAliasEntry]

    private static func resourceURL(name: String, ext: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        for b in Bundle.allBundles where b.bundlePath.hasSuffix(".xctest") {
            if let u = b.url(forResource: name, withExtension: ext) { return u }
        }
        return nil
    }

    init() {
        if let url = Self.resourceURL(name: "health-kb", ext: "json"),
           let data = try? Data(contentsOf: url),
           let env = try? JSONDecoder().decode(KBEnvelope.self, from: data),
           let list = env.supplements, !list.isEmpty {
            self.metas = list
        } else {
            self.metas = Self.fallbackMetas
        }
        self.byKey = Dictionary(uniqueKeysWithValues: self.metas.map { ($0.key, $0) })

        if let url = Self.resourceURL(name: "supplement-aliases", ext: "json"),
           let data = try? Data(contentsOf: url),
           let env = try? JSONDecoder().decode(AliasEnvelope.self, from: data) {
            self.aliases = env.items
        } else {
            self.aliases = []
        }
    }

    func nutrientMeta(_ key: String) -> KBSupplementMeta? {
        byKey[key]
    }

    func upperLimit(for key: String, age: Int = 30) -> Double? {
        guard let m = byKey[key] else { return nil }
        return age >= 51 ? (m.ulAge51Plus ?? m.ulAdult) : m.ulAdult
    }

    /// 单位换算到该成分的标准单位（例如 g -> mg，mcg -> μg）
    static func normalizeAmount(_ amount: Double, fromUnit rawUnit: String, targetUnit: String) -> Double {
        let u = canonicalUnit(rawUnit)
        let t = canonicalUnit(targetUnit)
        if u == t { return amount }
        switch (u, t) {
        case ("g", "mg"): return amount * 1000
        case ("mg", "g"): return amount / 1000
        case ("mg", "μg"): return amount * 1000
        case ("μg", "mg"): return amount / 1000
        case ("g", "μg"): return amount * 1_000_000
        case ("μg", "g"): return amount / 1_000_000
        default: return amount
        }
    }

    static func canonicalUnit(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = s.lowercased()
        if lower == "iu" || s == "国际单位" { return "IU" }
        if lower == "mg" || s == "毫克" { return "mg" }
        if lower == "μg" || lower == "ug" || lower == "mcg" || s == "微克" { return "μg" }
        if lower == "g" || s == "克" { return "g" }
        return s
    }

    /// 计算所有 active 补剂的同成分每日总摄入量并与 UL 对比
    func nutrientTotals(for supplements: [Supplement], age: Int = 30) -> [NutrientTotalSummary] {
        var acc: [String: Double] = [:]
        var order: [String] = []
        for s in supplements where s.active && s.dose > 0 {
            for n in s.nutrients where n.amount > 0 {
                let targetUnit = byKey[n.key]?.unit ?? Self.canonicalUnit(n.unit)
                let norm = Self.normalizeAmount(n.amount * s.dose, fromUnit: n.unit, targetUnit: targetUnit)
                if acc[n.key] == nil { order.append(n.key) }
                acc[n.key, default: 0] += norm
            }
        }
        return order.map { key in
            let meta = byKey[key]
            let unit = meta?.unit ?? "mg"
            let name = meta?.displayName ?? key
            let ul = upperLimit(for: key, age: age)
            return NutrientTotalSummary(
                key: key,
                name: name,
                totalAmount: ((acc[key] ?? 0) * 100).rounded() / 100,
                unit: unit,
                upperLimit: ul
            )
        }
    }

    /// 检测同一时段的吸收冲突：铁 ↔ 钙、铁 ↔ 锌、钙 ↔ 锌
    func detectConflicts(in supplements: [Supplement]) -> [SupplementConflict] {
        let active = supplements.filter(\.active)
        let conflictPairs: [(String, String, Supplement.Slot)] = [
            ("iron", "calcium", .bedtime),
            ("iron", "zinc", .dinner),
            ("calcium", "zinc", .dinner),
        ]
        var out: [SupplementConflict] = []
        var seenPairs = Set<String>()

        let bySlot = Dictionary(grouping: active, by: \.slot)
        for slot in Supplement.Slot.allCases {
            guard let items = bySlot[slot], items.count >= 2 else { continue }
            for (kA, kB, defaultSuggested) in conflictPairs {
                let hasA = items.filter { $0.nutrients.contains { $0.key == kA } }
                let hasB = items.filter { $0.nutrients.contains { $0.key == kB } }
                for a in hasA {
                    for b in hasB where a.id != b.id {
                        let pairID = [a.id.uuidString, b.id.uuidString].sorted().joined(separator: "-") + "-\(kA)-\(kB)"
                        guard seenPairs.insert(pairID).inserted else { continue }
                        let altSlot: Supplement.Slot = {
                            if slot != defaultSuggested { return defaultSuggested }
                            return kB == "calcium" ? .lunch : .bedtime
                        }()
                        out.append(
                            SupplementConflict(
                                slot: slot,
                                firstId: a.id,
                                firstName: a.name,
                                firstKey: kA,
                                secondId: b.id,
                                secondName: b.name,
                                secondKey: kB,
                                targetSupplementId: b.id,
                                targetSupplementName: b.name,
                                suggestedSlot: altSlot
                            )
                        )
                    }
                }
            }
        }
        return out
    }

    /// 按体检指标值给出剂量建议（例如 25-羟维 D = 14.2 ng/mL -> 1000–2000 IU/天，3 个月复查）
    func recommendDose(
        for supplement: Supplement,
        latestIndicators: [String: Double]
    ) -> LabDoseRecommendation? {
        for n in supplement.nutrients {
            guard let meta = byKey[n.key] else { continue }
            for rule in meta.labRules {
                guard let val = latestIndicators[rule.indicatorId] else { continue }
                let passMin = rule.minVal.map { val >= $0 } ?? true
                let passMax = rule.maxVal.map { val < $0 } ?? true
                guard passMin && passMax else { continue }

                let perUnitAmt = Self.normalizeAmount(max(n.amount, 1), fromUnit: n.unit, targetUnit: meta.unit)
                let rawServings = rule.defaultDose / max(perUnitAmt, 0.001)
                let roundedServings = max(0.5, (rawServings * 2).rounded() / 2)
                return LabDoseRecommendation(
                    nutrientKey: n.key,
                    indicatorId: rule.indicatorId,
                    indicatorValue: val,
                    minAmount: rule.minDose,
                    maxAmount: rule.maxDose,
                    recommendedAmount: rule.defaultDose,
                    unit: meta.unit,
                    recommendedServings: roundedServings,
                    recheckMonths: rule.recheckMonths,
                    summary: AppLang.isChinese ? rule.summaryZh : rule.summaryEn,
                    basis: AppLang.isChinese ? rule.basisZh : rule.basisEn
                )
            }
        }
        return nil
    }

    static func remainingDays(remaining: Int?, dailyDose: Double) -> Int? {
        guard let rem = remaining, rem >= 0, dailyDose > 0 else { return nil }
        return Int(floor(Double(rem) / dailyDose))
    }

    // 内置兜底表（即使测试环境未拷贝 json 也能完整运行）
    private static let fallbackMetas: [KBSupplementMeta] = [
        KBSupplementMeta(
            key: "vitD", nameZh: "维生素 D", nameEn: "Vitamin D", unit: "IU",
            ulAdult: 4000, ulAge51Plus: 4000, defaultSlot: "breakfast",
            tipZh: "脂溶性，跟有油的一餐", tipEn: "Fat-soluble; take with a fat-containing meal",
            conflictsWith: [], suggestedAltSlot: "lunch",
            sources: [KBSupplementSource(name: "NIH ODS", year: "2024", url: "https://ods.od.nih.gov")],
            labRules: [
                KBSupplementLabRule(
                    indicatorId: "vit_d", minVal: nil, maxVal: 20.0,
                    minDose: 1000, maxDose: 2000, defaultDose: 2000, recheckMonths: 3,
                    summaryZh: "25-羟维 D < 20 ng/mL → 建议 1000–2000 IU/天，3 个月后复查",
                    summaryEn: "25(OH)D < 20 ng/mL → 1000–2000 IU/day, recheck in 3 months",
                    basisZh: "NIH 补剂办公室 · 美国内分泌学会 2024",
                    basisEn: "NIH ODS · Endocrine Society 2024"
                )
            ]
        ),
        KBSupplementMeta(
            key: "iron", nameZh: "铁", nameEn: "Iron", unit: "mg",
            ulAdult: 45, ulAge51Plus: 45, defaultSlot: "wake",
            tipZh: "空腹吸收最好，配维 C，1 小时内别喝咖啡茶", tipEn: "Empty stomach with Vit C; avoid coffee/tea for 1h",
            conflictsWith: ["calcium", "zinc"], suggestedAltSlot: "wake",
            sources: [KBSupplementSource(name: "NIH ODS", year: "2024", url: "https://ods.od.nih.gov")],
            labRules: []
        ),
        KBSupplementMeta(
            key: "calcium", nameZh: "钙", nameEn: "Calcium", unit: "mg",
            ulAdult: 2500, ulAge51Plus: 2000, defaultSlot: "bedtime",
            tipZh: "和铁隔开 ≥2 小时；单次 ≤500 mg 吸收好", tipEn: "Separate from iron ≥2h; ≤500 mg per dose",
            conflictsWith: ["iron", "zinc"], suggestedAltSlot: "bedtime",
            sources: [KBSupplementSource(name: "NIH ODS", year: "2024", url: "https://ods.od.nih.gov")],
            labRules: []
        ),
        KBSupplementMeta(
            key: "magnesium", nameZh: "镁（补剂来源）", nameEn: "Magnesium", unit: "mg",
            ulAdult: 350, ulAge51Plus: 350, defaultSlot: "bedtime",
            tipZh: "睡前服用温和不伤胃", tipEn: "Gentle before bed; supplemental UL 350 mg",
            conflictsWith: [], suggestedAltSlot: "bedtime",
            sources: [KBSupplementSource(name: "NIH ODS", year: "2024", url: "https://ods.od.nih.gov")],
            labRules: []
        ),
        KBSupplementMeta(
            key: "zinc", nameZh: "锌", nameEn: "Zinc", unit: "mg",
            ulAdult: 40, ulAge51Plus: 40, defaultSlot: "dinner",
            tipZh: "和铁、钙隔开", tipEn: "Separate from iron and calcium",
            conflictsWith: ["iron", "calcium"], suggestedAltSlot: "dinner",
            sources: [KBSupplementSource(name: "NIH ODS", year: "2024", url: "https://ods.od.nih.gov")],
            labRules: []
        ),
        KBSupplementMeta(
            key: "vitC", nameZh: "维生素 C", nameEn: "Vitamin C", unit: "mg",
            ulAdult: 2000, ulAge51Plus: 2000, defaultSlot: "wake",
            tipZh: "促进铁吸收", tipEn: "Enhances iron absorption",
            conflictsWith: [], suggestedAltSlot: "breakfast",
            sources: [], labRules: []
        ),
        KBSupplementMeta(
            key: "folate", nameZh: "叶酸（合成）", nameEn: "Folate", unit: "μg",
            ulAdult: 1000, ulAge51Plus: 1000, defaultSlot: "breakfast",
            tipZh: "补前先排除 B12 缺乏", tipEn: "Rule out B12 deficiency first",
            conflictsWith: [], suggestedAltSlot: "lunch",
            sources: [], labRules: []
        ),
        KBSupplementMeta(
            key: "b6", nameZh: "维生素 B6", nameEn: "Vitamin B6", unit: "mg",
            ulAdult: 100, ulAge51Plus: 100, defaultSlot: "breakfast",
            tipZh: "", tipEn: "",
            conflictsWith: [], suggestedAltSlot: "lunch",
            sources: [], labRules: []
        ),
        KBSupplementMeta(
            key: "vitA", nameZh: "维生素 A", nameEn: "Vitamin A", unit: "μg",
            ulAdult: 3000, ulAge51Plus: 3000, defaultSlot: "breakfast",
            tipZh: "脂溶性", tipEn: "Fat-soluble",
            conflictsWith: [], suggestedAltSlot: "lunch",
            sources: [], labRules: []
        ),
        KBSupplementMeta(
            key: "fishOil", nameZh: "鱼油", nameEn: "Fish Oil", unit: "mg",
            ulAdult: nil, ulAge51Plus: nil, defaultSlot: "breakfast",
            tipZh: "跟餐吃减少反胃", tipEn: "Take with meals to reduce reflux",
            conflictsWith: [], suggestedAltSlot: "dinner",
            sources: [], labRules: []
        ),
        KBSupplementMeta(
            key: "creatine", nameZh: "肌酸", nameEn: "Creatine", unit: "g",
            ulAdult: nil, ulAge51Plus: nil, defaultSlot: "postWorkout",
            tipZh: "每天吃比时间重要，练后好记", tipEn: "Daily consistency matters most",
            conflictsWith: [], suggestedAltSlot: "breakfast",
            sources: [], labRules: []
        ),
        KBSupplementMeta(
            key: "b12", nameZh: "维生素 B12", nameEn: "Vitamin B12", unit: "μg",
            ulAdult: nil, ulAge51Plus: nil, defaultSlot: "breakfast",
            tipZh: "", tipEn: "",
            conflictsWith: [], suggestedAltSlot: "lunch",
            sources: [], labRules: []
        ),
    ]
}

// MARK: - 2.3 拍照瓶身识别解析器（Apple Vision 离线识别 + 本地正则与别名匹配）

struct ScannedSupplementDraft: Equatable {
    var name: String
    var nutrients: [Nutrient]
    var perServing: String
    var bottleCount: Int?
    var slot: Supplement.Slot
    var rawText: String
}

enum SupplementBottleParser {
    struct OCRLine {
        let text: String
        let height: CGFloat
    }

    private static let amountRegex = try! NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)\s*(IU|国际单位|mg|毫克|μg|ug|mcg|微克|g|克)(?![a-zA-Z])"#,
        options: [.caseInsensitive]
    )

    private static let countRegex = try! NSRegularExpression(
        pattern: #"(\d{1,4})\s*(粒|片|软胶囊|胶囊|袋|勺|capsules?|tablets?|softgels?|veggie\s*caps?|servings?)\b"#,
        options: [.caseInsensitive]
    )

    static func recognizeImage(_ cgImage: CGImage) async -> ScannedSupplementDraft {
        await Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            req.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([req])
            let obs = req.results ?? []
            let lines: [OCRLine] = obs.compactMap { o in
                guard let top = o.topCandidates(1).first else { return nil }
                return OCRLine(text: top.string, height: o.boundingBox.height)
            }
            return parse(lines: lines)
        }.value
    }

    static func parse(text: String) -> ScannedSupplementDraft {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { idx, line in OCRLine(text: line, height: idx == 0 ? 0.12 : 0.05) }
        return parse(lines: lines)
    }

    static func parse(lines: [OCRLine]) -> ScannedSupplementDraft {
        let rules = SupplementRules.shared
        let allEntries = rules.aliases
        let rawJoined = lines.map(\.text).joined(separator: "\n")

        // 1. 按字号从大到小优先匹配主名称，同时收集全文出现过的所有成分（支持复合维生素）
        let sortedBySize = lines.sorted { $0.height > $1.height }
        var primaryEntry: SupplementAliasEntry? = nil

        for line in sortedBySize {
            if let hit = matchAlias(in: line.text, entries: allEntries) {
                primaryEntry = hit
                break
            }
        }

        // 收集每一行识别出的 (成分 key, 含量, 单位)
        var detectedNutrients: [Nutrient] = []
        var lastMatchedKey: String? = primaryEntry?.key

        for line in lines {
            let lineHit = matchAlias(in: line.text, entries: allEntries)
            if let lh = lineHit {
                lastMatchedKey = lh.key
            }
            let amounts = extractAmounts(in: line.text)
            if let lh = lineHit, lh.isComplex == true, amounts.isEmpty, let defaults = lh.defaultNutrients {
                for dn in defaults where !detectedNutrients.contains(where: { $0.key == dn.key }) {
                    detectedNutrients.append(dn)
                }
                continue
            }
            for (val, unit) in amounts {
                let key = lineHit?.key ?? lastMatchedKey ?? primaryEntry?.key
                if let k = key, k != "bComplex" {
                    if !detectedNutrients.contains(where: { $0.key == k }) {
                        detectedNutrients.append(Nutrient(key: k, amount: val, unit: unit))
                    }
                }
            }
        }

        if detectedNutrients.isEmpty, let p = primaryEntry {
            if let defaults = p.defaultNutrients, !defaults.isEmpty {
                detectedNutrients = defaults
            } else {
                detectedNutrients = [Nutrient(key: p.key, amount: p.defaultAmount, unit: p.defaultUnit)]
            }
        }

        // 2. 瓶装数量与单位（粒 / 片 / 胶囊 / capsules / tablets）
        var bottleCount: Int? = nil
        var perServing = primaryEntry?.defaultPerServing ?? "粒"
        let nsFull = rawJoined as NSString
        let countMatches = countRegex.matches(in: rawJoined, range: NSRange(location: 0, length: nsFull.length))
        for m in countMatches {
            if let n = Int(nsFull.substring(with: m.range(at: 1))), n >= 5 && n <= 2000 {
                bottleCount = n
                let rawUnit = nsFull.substring(with: m.range(at: 2)).lowercased()
                if rawUnit.contains("片") || rawUnit.contains("tablet") {
                    perServing = "片"
                } else if rawUnit.contains("勺") || rawUnit.contains("serving") {
                    perServing = "勺"
                } else {
                    perServing = "粒"
                }
                break
            }
        }

        let chosenName: String = {
            if let p = primaryEntry {
                return AppLang.isChinese ? p.nameZh : p.nameEn
            }
            if let biggest = sortedBySize.first?.text.trimmingCharacters(in: .whitespacesAndNewlines), !biggest.isEmpty {
                return String(biggest.prefix(28))
            }
            return AppLang.isChinese ? "新补剂" : "Supplement"
        }()

        let firstKey = detectedNutrients.first?.key ?? primaryEntry?.key ?? "vitD"
        let slot = rules.nutrientMeta(firstKey)?.slot ?? .breakfast

        return ScannedSupplementDraft(
            name: chosenName,
            nutrients: detectedNutrients,
            perServing: perServing,
            bottleCount: bottleCount,
            slot: slot,
            rawText: rawJoined
        )
    }

    private static func matchAlias(in text: String, entries: [SupplementAliasEntry]) -> SupplementAliasEntry? {
        let lower = text.lowercased()
        // 按别名长度从长到短匹配，保证 "vitamin b12" / "甘氨酸镁" 优先于短词
        var candidates: [(len: Int, entry: SupplementAliasEntry)] = []
        for entry in entries {
            for alias in entry.aliases {
                let al = alias.lowercased()
                if al.count <= 2 && al.allSatisfy(\.isASCII) {
                    // 短英文缩写（如 d3, b6）要求独立词边界
                    let pattern = #"(?<![a-zA-Z0-9])"# + NSRegularExpression.escapedPattern(for: al) + #"(?![a-zA-Z0-9])"#
                    if lower.range(of: pattern, options: .regularExpression) != nil {
                        candidates.append((al.count, entry))
                    }
                } else if lower.contains(al) {
                    candidates.append((al.count, entry))
                }
            }
        }
        return candidates.max(by: { $0.len < $1.len })?.entry
    }

    private static func extractAmounts(in text: String) -> [(Double, String)] {
        let ns = text as NSString
        let matches = amountRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            guard let val = Double(ns.substring(with: m.range(at: 1))), val > 0 else { return nil }
            let unit = SupplementRules.canonicalUnit(ns.substring(with: m.range(at: 2)))
            // 排除瓶重如 "300 g" 肌酸整罐净含量（单勺含量通常 ≤ 30 g；若 > 50 g 跳过）
            if unit == "g" && val > 50 { return nil }
            return (val, unit)
        }
    }
}

// MARK: - 2.5 本地通知调度与快捷按钮（吃了 / 30 分钟后 / 今天跳过）

enum SupplementNotifier {
    static let categoryID = "XT_SUPPLEMENT_SLOT"
    static let actionTaken = "XT_SUPP_TAKEN"
    static let actionSnooze = "XT_SUPP_SNOOZE"
    static let actionSkip = "XT_SUPP_SKIP"

    static func registerCategories() {
        let taken = UNNotificationAction(
            identifier: actionTaken,
            title: AppLang.isChinese ? "吃了" : String(localized: "Taken"),
            options: [] // 不打开 App，后台直接记 taken
        )
        let snooze = UNNotificationAction(
            identifier: actionSnooze,
            title: AppLang.isChinese ? "30 分钟后" : String(localized: "In 30 min"),
            options: []
        )
        let skip = UNNotificationAction(
            identifier: actionSkip,
            title: AppLang.isChinese ? "今天跳过" : String(localized: "Skip Today"),
            options: [.destructive]
        )
        let cat = UNNotificationCategory(
            identifier: categoryID,
            actions: [taken, snooze, skip],
            intentIdentifiers: [],
            options: []
        )
        let center = UNUserNotificationCenter.current()
        center.getNotificationCategories { existing in
            var all = existing.filter { $0.identifier != categoryID }
            all.insert(cat)
            center.setNotificationCategories(all)
        }
    }

    @MainActor
    static func rescheduleAll(store: Store) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            let ids = reqs.map(\.identifier).filter { $0.hasPrefix("xt.supp.") }
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
        guard FeatureFlags.healthLab, store.supplementReminders.enabled else { return }
        let active = store.supplements.filter(\.active)
        guard !active.isEmpty else { return }

        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        registerCategories()

        let cfg = store.supplementReminders
        let bySlot = Dictionary(grouping: active, by: \.slot)

        // 1. 各固定时段每日重复提醒 + 到点 1 小时未吃二次提醒
        for slot in Supplement.Slot.allCases where slot != .postWorkout {
            guard let list = bySlot[slot], !list.isEmpty,
                  let mins = cfg.minutes(for: slot) else { continue }
            let summary = list.map { "\($0.name) \($0.doseText)" }.joined(separator: AppLang.isChinese ? "、" : ", ")
            let content = UNMutableNotificationContent()
            content.title = slot.title
            content.body = summary
            content.sound = .default
            content.categoryIdentifier = categoryID
            content.userInfo = ["slot": slot.rawValue]

            var dc = DateComponents()
            dc.hour = mins / 60
            dc.minute = mins % 60
            let trig = UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
            center.add(UNNotificationRequest(identifier: "xt.supp.slot.\(slot.rawValue)", content: content, trigger: trig))

            // 到点 1 小时未处理跟进提醒（今天已吃时会被 cancelTodayFollowUp 取消）
            let takenToday = list.allSatisfy { store.intakeStatus(for: $0.id, on: Day.today) != nil }
            if !takenToday {
                let followMins = (mins + 60) % (24 * 60)
                var fdc = DateComponents()
                fdc.hour = followMins / 60
                fdc.minute = followMins % 60
                let followContent = UNMutableNotificationContent()
                followContent.title = AppLang.isChinese ? "\(slot.title)补剂还没打卡" : "\(slot.title) supplements pending"
                followContent.body = summary
                followContent.sound = .default
                followContent.categoryIdentifier = categoryID
                followContent.userInfo = ["slot": slot.rawValue]
                let fTrig = UNCalendarNotificationTrigger(dateMatching: fdc, repeats: false)
                center.add(UNNotificationRequest(identifier: "xt.supp.followup.\(slot.rawValue)", content: followContent, trigger: fTrig))
            }
        }

        // 2. 可选早上 7:30 总览
        if cfg.morningOverview {
            let content = UNMutableNotificationContent()
            content.title = AppLang.isChinese ? "今日补剂计划" : String(localized: "Today's Supplements")
            content.body = active.map { "\($0.slot.shortTitle) \($0.name)" }.joined(separator: " · ")
            content.sound = .default
            var dc = DateComponents(); dc.hour = 7; dc.minute = 30
            center.add(UNNotificationRequest(identifier: "xt.supp.overview", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)))
        }
    }

    /// 训练保存/完成时触发练后补剂即时提醒（休息日不推）
    @MainActor
    static func notifyPostWorkoutIfNeeded(store: Store) {
        guard FeatureFlags.healthLab, store.supplementReminders.enabled else { return }
        let pending = store.supplements.filter {
            $0.active && $0.slot == .postWorkout && store.intakeStatus(for: $0.id, on: Day.today) == nil
        }
        guard !pending.isEmpty else { return }
        registerCategories()
        let summary = pending.map { "\($0.name) \($0.doseText)" }.joined(separator: AppLang.isChinese ? "、" : ", ")
        let content = UNMutableNotificationContent()
        content.title = Supplement.Slot.postWorkout.title
        content.body = summary
        content.sound = .default
        content.categoryIdentifier = categoryID
        content.userInfo = ["slot": Supplement.Slot.postWorkout.rawValue]
        let trig = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "xt.supp.postworkout.\(Day.today)", content: content, trigger: trig)
        )
    }

    /// 快吃完（剩余 ≤ 7 天）提醒一次
    static func notifyLowStockIfNeeded(_ s: Supplement) {
        guard FeatureFlags.healthLab, s.active, let days = s.remainingDays, days <= 7 else { return }
        let flagKey = "xt.supp.lowNotified.\(s.id.uuidString)"
        guard !UserDefaults.standard.bool(forKey: flagKey) else { return }
        UserDefaults.standard.set(true, forKey: flagKey)

        let content = UNMutableNotificationContent()
        content.title = AppLang.isChinese ? "\(s.name)快吃完了" : "\(s.name) running low"
        content.body = AppLang.isChinese ? "\(s.name)快吃完了，约 \(days) 天" : "About \(days) days of \(s.name) left"
        content.sound = .default
        let trig = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "xt.supp.low.\(s.id.uuidString)", content: content, trigger: trig)
        )
    }

    /// 用户手动点「提醒我买」
    static func scheduleRestockReminder(for s: Supplement) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let days = s.remainingDays ?? 0
        let content = UNMutableNotificationContent()
        content.title = AppLang.isChinese ? "记得补货：\(s.name)" : "Restock \(s.name)"
        content.body = AppLang.isChinese ? "当前约剩 \(days) 天用量" : "About \(days) days remaining"
        content.sound = .default
        // 今晚 20:00（若已过 20:00 则 1 小时后）提醒购买
        let trig = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        center.add(UNNotificationRequest(identifier: "xt.supp.buy.\(s.id.uuidString)", content: content, trigger: trig))
    }

    /// 处理通知横幅上的「吃了 / 30 分钟后 / 今天跳过」按钮回调
    @MainActor
    static func handleNotificationAction(actionIdentifier: String, userInfo: [AnyHashable: Any], store: Store?) {
        guard let rawSlot = userInfo["slot"] as? String,
              let slot = Supplement.Slot(rawValue: rawSlot) else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["xt.supp.followup.\(slot.rawValue)"])

        switch actionIdentifier {
        case actionTaken:
            if let store {
                store.markSlot(slot, status: .taken, on: Day.today)
            } else {
                persistSlotActionDirect(slot: slot, status: .taken)
            }
        case actionSkip:
            if let store {
                store.markSlot(slot, status: .skipped, on: Day.today)
            } else {
                persistSlotActionDirect(slot: slot, status: .skipped)
            }
        case actionSnooze:
            let content = UNMutableNotificationContent()
            content.title = slot.title
            content.body = AppLang.isChinese ? "30 分钟前推迟的补剂时间到了" : "Snoozed supplement reminder"
            content.sound = .default
            content.categoryIdentifier = categoryID
            content.userInfo = ["slot": slot.rawValue]
            let trig = UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "xt.supp.snooze.\(slot.rawValue)", content: content, trigger: trig)
            )
        default:
            break
        }
    }

    private static func persistSlotActionDirect(slot: Supplement.Slot, status: IntakeLog.Status) {
        let ud = UserDefaults.standard
        guard let sData = ud.data(forKey: "xt.supplements"),
              var supps = try? JSONDecoder().decode([Supplement].self, from: sData) else { return }
        var logs: [IntakeLog] = (ud.data(forKey: "xt.intakeLogs").flatMap { try? JSONDecoder().decode([IntakeLog].self, from: $0) }) ?? []
        var meals: [MealEntry] = (ud.data(forKey: "xt.mealLog").flatMap { try? JSONDecoder().decode([MealEntry].self, from: $0) }) ?? []
        var mealsChanged = false
        let today = Day.str()
        for i in supps.indices where supps[i].active && supps[i].slot == slot {
            let sid = supps[i].id
            let alreadyTaken = logs.contains { $0.date == today && $0.supplementId == sid && $0.status == .taken }
            logs.removeAll { $0.date == today && $0.supplementId == sid }
            logs.append(IntakeLog(date: today, supplementId: sid, status: status))
            if status == .taken, !alreadyTaken, let rem = supps[i].remaining {
                supps[i].remaining = max(0, rem - Int(ceil(supps[i].dose)))
            }
            if status == .taken, let nut = supps[i].nutrition, supps[i].isLoggedToDiet {
                let exists = meals.contains { $0.day == today && $0.supplementId == sid }
                if !exists {
                    meals.append(MealEntry(
                        day: today,
                        meal: supps[i].slot.mappedDietMeal,
                        name: supps[i].name,
                        grams: supps[i].estimatedDietGrams,
                        total: nut,
                        foodId: nil,
                        source: "supplement",
                        createdAt: Date(),
                        supplementId: sid,
                        unitLabel: supps[i].doseText
                    ))
                    mealsChanged = true
                }
            } else if status != .taken {
                let before = meals.count
                meals.removeAll { $0.day == today && $0.supplementId == sid }
                if meals.count != before { mealsChanged = true }
            }
        }
        if let d1 = try? JSONEncoder().encode(supps) { ud.set(d1, forKey: "xt.supplements") }
        if let d2 = try? JSONEncoder().encode(logs) { ud.set(d2, forKey: "xt.intakeLogs") }
        if mealsChanged, let d3 = try? JSONEncoder().encode(meals) { ud.set(d3, forKey: "xt.mealLog") }
    }
}
