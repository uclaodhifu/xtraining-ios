import Foundation

// MARK: - 饮食热量记录数据模型（内部测试功能，受 FeatureFlags.diet 控制）

struct Nutrition: Codable, Hashable {
    var kcal: Double
    var protein: Double
    var fat: Double
    var carb: Double
    var sodiumMg: Double? = nil

    static let zero = Nutrition(kcal: 0, protein: 0, fat: 0, carb: 0, sodiumMg: nil)

    /// 按摄入克数（基于每 100g/100ml）换算本次营养总量；热量四舍五入取整，三大营养素保留 1 位小数
    func scaled(grams: Double) -> Nutrition {
        let ratio = max(0, grams) / 100.0
        return Nutrition(
            kcal: (kcal * ratio).rounded(),
            protein: ((protein * ratio) * 10).rounded() / 10,
            fat: ((fat * ratio) * 10).rounded() / 10,
            carb: ((carb * ratio) * 10).rounded() / 10,
            sodiumMg: sodiumMg.map { ($0 * ratio).rounded() }
        )
    }

    /// 按份或任意基准克数换算到每 100g
    func normalizedPer100(fromGrams basisGrams: Double) -> Nutrition {
        guard basisGrams > 0 else { return self }
        let ratio = 100.0 / basisGrams
        return Nutrition(
            kcal: (kcal * ratio).rounded(),
            protein: ((protein * ratio) * 10).rounded() / 10,
            fat: ((fat * ratio) * 10).rounded() / 10,
            carb: ((carb * ratio) * 10).rounded() / 10,
            sodiumMg: sodiumMg.map { ($0 * ratio).rounded() }
        )
    }

    /// 宏量估算热量：蛋白×4 + 碳水×4 + 脂肪×9
    var macroKcal: Double {
        protein * 4.0 + carb * 4.0 + fat * 9.0
    }

    /// 校验宏量热量与标称 kcal 误差是否超过 25%
    var hasMacroMismatch: Bool {
        guard kcal > 20, macroKcal > 0 else { return false }
        return abs(macroKcal - kcal) / kcal > 0.25
    }

    static func + (lhs: Nutrition, rhs: Nutrition) -> Nutrition {
        let sod: Double? = (lhs.sodiumMg != nil || rhs.sodiumMg != nil)
            ? (lhs.sodiumMg ?? 0) + (rhs.sodiumMg ?? 0)
            : nil
        return Nutrition(
            kcal: lhs.kcal + rhs.kcal,
            protein: ((lhs.protein + rhs.protein) * 10).rounded() / 10,
            fat: ((lhs.fat + rhs.fat) * 10).rounded() / 10,
            carb: ((lhs.carb + rhs.carb) * 10).rounded() / 10,
            sodiumMg: sod
        )
    }
}

struct FoodItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var per: Nutrition            // 每 100 g（或 100 ml）
    var unitName: String? = nil   // "份" / "碗" / "个"，可空
    var unitGrams: Double? = nil  // 1 份多少克，可空
    var source: String            // "拍照" / "热量表·<表名>" / "手动" / "常见食物" / "扫码"
    var edited: Set<String> = []  // 用户改过的字段名：kcal / protein / fat / carb / name
    var photoFile: String? = nil       // 本地照片文件名，如 "7F3A….jpg"（仅存本机，不进 CloudSync）
    var barcode: String? = nil         // 条形码
    var builtinId: String? = nil       // 内置常见食物 ID
    var remoteImageURL: String? = nil  // Open Food Facts 商品图 URL

    /// 1 份对应的热量（若有 unitGrams）；否则返回每 100g 热量
    var displayRefKcal: Double {
        if let g = unitGrams, g > 0 {
            return per.scaled(grams: g).kcal
        }
        return per.kcal.rounded()
    }
}

/// 餐次枚举（为避免与旧 Models.swift 的 `struct Meal` 冲突命名为 `DietMeal`）
enum DietMeal: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: return AppLang.isChinese ? "早餐" : "Breakfast"
        case .lunch: return AppLang.isChinese ? "午餐" : "Lunch"
        case .dinner: return AppLang.isChinese ? "晚餐" : "Dinner"
        case .snack: return AppLang.isChinese ? "加餐" : "Snack"
        }
    }

    /// 默认餐次：5–10 点早餐、10–15 点午餐、17–21 点晚餐，其他时间加餐
    static func defaultMeal(for date: Date = Date(), calendar: Calendar = .current) -> DietMeal {
        let h = calendar.component(.hour, from: date)
        if h >= 5 && h < 10 { return .breakfast }
        if h >= 10 && h < 15 { return .lunch }
        if h >= 17 && h < 21 { return .dinner }
        return .snack
    }

    /// 今日页当前时段对应餐次（5–10 早餐，10–15 午餐，15–21 晚餐，其余加餐）
    static func currentMeal(for date: Date = Date(), calendar: Calendar = .current) -> DietMeal {
        let h = calendar.component(.hour, from: date)
        if h >= 5 && h < 10 { return .breakfast }
        if h >= 10 && h < 15 { return .lunch }
        if h >= 15 && h < 21 { return .dinner }
        return .snack
    }

    var emptyIconName: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .dinner: return "moon"
        case .snack: return "cup.and.saucer"
        }
    }

    var frequentTabTitle: String {
        if AppLang.isChinese {
            switch self {
            case .breakfast: return "早上常吃"
            case .lunch: return "中午常吃"
            case .dinner: return "晚上常吃"
            case .snack: return "加餐常吃"
            }
        } else {
            switch self {
            case .breakfast: return "Breakfast"
            case .lunch: return "Lunch"
            case .dinner: return "Dinner"
            case .snack: return "Snacks"
            }
        }
    }
}

struct MealEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var day: String               // "yyyy-MM-dd" 本地时区
    var meal: DietMeal
    var name: String
    var grams: Double
    var total: Nutrition          // 这一次的总量（已按克数换算）
    var foodId: UUID? = nil
    var source: String
    var createdAt: Date = Date()
    var supplementId: UUID? = nil // 补剂柜同步过来时记录补剂 id
    var unitLabel: String? = nil  // 可选份量标签，如 "1 碗" / "1 勺 30 g"

    var isFromSupplement: Bool {
        source == "supplement" || supplementId != nil
    }
}

/// 某样食物的最近一次份量与营养快照（供「上次份量」与一键加餐盘使用）
struct LastPortion: Equatable {
    let key: String
    let foodId: UUID?
    let name: String
    let grams: Double
    let total: Nutrition
    let per100: Nutrition
    let date: Date
    let source: String
    let unitLabel: String?
}

/// 「常吃 / 最近」列表条目（由 Store 一次遍历 mealLog 聚合缓存）
struct DietFrequentItem: Equatable, Identifiable {
    let id: String          // 稳定 foodKey
    let foodId: UUID?
    let name: String
    let count: Int
    let lastDate: Date
    let lastGrams: Double
    let lastPer100: Nutrition
    let lastTotal: Nutrition
    let source: String
    let unitLabel: String?
}

/// 蛋白建议卡片数据模型
struct DietProteinSuggestion: Equatable {
    let foodKey: String
    let foodId: UUID?
    let name: String
    let grams: Double
    let nutrition: Nutrition
    let per100: Nutrition
    let photoFile: String?
    let meal: DietMeal
    let remainingProteinAfter: Double
    let source: String
    let unitLabel: String?
}

/// 训练日 / 休息日热量档位
enum DietTrainingTier: String, Codable, Hashable, CaseIterable {
    case legBack
    case upper
    case cardio
    case rest

    var rank: Int {
        switch self {
        case .legBack: return 3
        case .upper: return 2
        case .cardio: return 1
        case .rest: return 0
        }
    }

    var defaultOffset: Double {
        switch self {
        case .legBack: return 200
        case .upper: return 50
        case .cardio: return -50
        case .rest: return -250
        }
    }

    var title: String {
        if AppLang.isChinese {
            switch self {
            case .legBack: return "练腿 / 练背"
            case .upper: return "胸 / 肩 / 手臂"
            case .cardio: return "只做有氧"
            case .rest: return "休息日"
            }
        } else {
            switch self {
            case .legBack: return "Legs / Back"
            case .upper: return "Chest / Shoulders / Arms"
            case .cardio: return "Cardio Only"
            case .rest: return "Rest Day"
            }
        }
    }

    var subtitle: String? {
        guard self == .legBack else { return nil }
        return AppLang.isChinese ? "大肌群，多给碳水" : "Large muscles, more carbs"
    }

    static func tier(for parts: [String]) -> DietTrainingTier {
        var best: DietTrainingTier = .rest
        for raw in parts {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let cur: DietTrainingTier
            if trimmed.contains("腿") || trimmed.contains("背") || lower.contains("leg") || lower.contains("back") {
                cur = .legBack
            } else if trimmed.contains("胸") || trimmed.contains("肩") || trimmed.contains("手") || trimmed.contains("臂") || trimmed.contains("腹")
                || lower.contains("chest") || lower.contains("shoulder") || lower.contains("arm") || lower.contains("abs") || lower.contains("core") {
                cur = .upper
            } else if trimmed.contains("有氧") || lower.contains("cardio") {
                cur = .cardio
            } else {
                cur = .rest
            }
            if cur.rank > best.rank {
                best = cur
            }
        }
        return best
    }

    static func badgeTitle(for parts: [String], tier: DietTrainingTier, isChinese: Bool = AppLang.isChinese) -> String {
        switch tier {
        case .legBack:
            let hasLeg = parts.contains { $0.contains("腿") || $0.lowercased().contains("leg") }
            let hasBack = parts.contains { $0.contains("背") || $0.lowercased().contains("back") }
            if hasLeg && !hasBack { return isChinese ? "练腿日" : "Leg Day" }
            if hasBack && !hasLeg { return isChinese ? "练背日" : "Back Day" }
            return isChinese ? "腿背日" : "Leg/Back"
        case .upper:
            return isChinese ? "上肢日" : "Upper Day"
        case .cardio:
            return isChinese ? "有氧日" : "Cardio Day"
        case .rest:
            return isChinese ? "休息日" : "Rest Day"
        }
    }
}

struct DietDayTarget: Equatable {
    let tier: DietTrainingTier
    let kcal: Double
    let protein: Double
    let carb: Double
    let fat: Double
    let deltaFromRest: Double
    let isSplitEnabled: Bool
}

enum DietFoodKey {
    static func make(foodId: UUID?, name: String) -> String {
        if let foodId { return "id:\(foodId.uuidString)" }
        return "name:\(normalizedName(name))"
    }

    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

struct DietGoal: Codable, Hashable {
    var kcal: Double = 2200
    var protein: Double? = nil   // nil = 自动
    var carb: Double? = nil      // nil = 自动
    var fat: Double? = nil       // nil = 自动
    var splitByTraining: Bool = false
    var legBackKcal: Double? = nil
    var upperKcal: Double? = nil
    var cardioKcal: Double? = nil
    var restKcal: Double? = nil

    static let fatRatio = 0.25

    init(
        kcal: Double = 2200,
        protein: Double? = nil,
        carb: Double? = nil,
        fat: Double? = nil,
        splitByTraining: Bool = false,
        legBackKcal: Double? = nil,
        upperKcal: Double? = nil,
        cardioKcal: Double? = nil,
        restKcal: Double? = nil
    ) {
        self.kcal = kcal
        self.protein = protein
        self.carb = carb
        self.fat = fat
        self.splitByTraining = splitByTraining
        self.legBackKcal = legBackKcal
        self.upperKcal = upperKcal
        self.cardioKcal = cardioKcal
        self.restKcal = restKcal
    }

    /// 旧数据迁移：旧版默认值 carb == 250 && fat == 70 自动迁移为 nil（自动），其他旧值保留为手动值；缺字段用默认值
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedKcal = (try? c.decodeIfPresent(Double.self, forKey: .kcal)) ?? 2200
        let decodedProtein = try? c.decodeIfPresent(Double.self, forKey: .protein)
        let decodedCarb = try? c.decodeIfPresent(Double.self, forKey: .carb)
        let decodedFat = try? c.decodeIfPresent(Double.self, forKey: .fat)

        self.kcal = decodedKcal > 0 ? decodedKcal : 2200
        self.protein = decodedProtein
        if let dc = decodedCarb, let df = decodedFat, abs(dc - 250) < 0.001, abs(df - 70) < 0.001 {
            self.carb = nil
            self.fat = nil
        } else {
            self.carb = decodedCarb
            self.fat = decodedFat
        }
        self.splitByTraining = (try? c.decodeIfPresent(Bool.self, forKey: .splitByTraining)) ?? false
        self.legBackKcal = try? c.decodeIfPresent(Double.self, forKey: .legBackKcal)
        self.upperKcal = try? c.decodeIfPresent(Double.self, forKey: .upperKcal)
        self.cardioKcal = try? c.decodeIfPresent(Double.self, forKey: .cardioKcal)
        self.restKcal = try? c.decodeIfPresent(Double.self, forKey: .restKcal)
    }

    static func roundTo50(_ value: Double) -> Double {
        max(800, (value / 50.0).rounded() * 50.0)
    }

    /// 首次打开「训练日和休息日分开」时，按当前总热量 K 自动预填四档（四舍五入到 50）
    mutating func populateSplitDefaultsIfNeeded() {
        if legBackKcal == nil { legBackKcal = Self.roundTo50(kcal + 200) }
        if upperKcal == nil { upperKcal = Self.roundTo50(kcal + 50) }
        if cardioKcal == nil { cardioKcal = Self.roundTo50(kcal - 50) }
        if restKcal == nil { restKcal = Self.roundTo50(kcal - 250) }
    }

    func kcal(for tier: DietTrainingTier) -> Double {
        guard splitByTraining else { return kcal }
        switch tier {
        case .legBack: return legBackKcal ?? Self.roundTo50(kcal + 200)
        case .upper: return upperKcal ?? Self.roundTo50(kcal + 50)
        case .cardio: return cardioKcal ?? Self.roundTo50(kcal - 50)
        case .rest: return restKcal ?? Self.roundTo50(kcal - 250)
        }
    }

    mutating func setKcal(_ value: Double, for tier: DietTrainingTier) {
        let clamped = max(800, value.rounded())
        switch tier {
        case .legBack: legBackKcal = clamped
        case .upper: upperKcal = clamped
        case .cardio: cardioKcal = clamped
        case .rest: restKcal = clamped
        }
    }

    /// 纯函数：按当天训练部位计算当天热量与三大营养素目标（供 UI 与单测共用）
    func target(for parts: [String], latestWeightKg: Double? = nil) -> DietDayTarget {
        let tier = DietTrainingTier.tier(for: parts)
        let dayKcal = splitByTraining ? kcal(for: tier) : kcal
        let p = effectiveProteinGoal(latestWeightKg: latestWeightKg)
        let f: Double = {
            if let manualFat = fat, manualFat >= 0 { return manualFat.rounded() }
            return (dayKcal * Self.fatRatio / 9.0).rounded()
        }()
        let c: Double = {
            if let manualCarb = carb, manualCarb >= 0 { return manualCarb.rounded() }
            return max(0, ((dayKcal - p * 4.0 - f * 9.0) / 4.0).rounded())
        }()
        let restBase = splitByTraining ? kcal(for: .rest) : dayKcal
        let delta = (splitByTraining && tier != .rest) ? (dayKcal - restBase) : 0
        return DietDayTarget(
            tier: tier,
            kcal: dayKcal,
            protein: p,
            carb: c,
            fat: f,
            deltaFromRest: delta,
            isSplitEnabled: splitByTraining
        )
    }

    /// 蛋白质目标为空时 = 最近体重(kg) × 1.6 四舍五入；没体重默认 120g（体重始终固定 kg）
    func effectiveProteinGoal(latestWeightKg: Double?) -> Double {
        if let p = protein, p > 0 { return p.rounded() }
        if let kg = latestWeightKg, kg > 0 { return (kg * 1.6).rounded() }
        return 120
    }

    /// 脂肪目标为空时 = 总热量 × 25% ÷ 9 四舍五入；手动填 0 也算手动
    func effectiveFatGoal() -> Double {
        if let f = fat, f >= 0 { return f.rounded() }
        return (kcal * Self.fatRatio / 9.0).rounded()
    }

    /// 碳水目标为空时 = (总热量 − 生效蛋白质×4 − 生效脂肪×9) ÷ 4 四舍五入，最小 0；手动填 0 也算手动
    func effectiveCarbGoal(latestWeightKg: Double?) -> Double {
        if let c = carb, c >= 0 { return c.rounded() }
        let p = effectiveProteinGoal(latestWeightKg: latestWeightKg)
        let f = effectiveFatGoal()
        return max(0, ((kcal - p * 4.0 - f * 9.0) / 4.0).rounded())
    }
}

// MARK: - 手动填写 / 点数字修改的纯逻辑（便于单元测试）

enum DietEditField: String, Hashable, CaseIterable {
    case name, kcal, protein, fat, carb
}

enum DietNumberParse {
    /// 解析用户输入的数字：去空格，兼容中文/欧洲键盘的逗号小数点和全角句号；空或非法返回 nil
    static func parse(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "，", with: ".")
            .replacingOccurrences(of: "。", with: ".")
        guard !t.isEmpty, let v = Double(t), v.isFinite else { return nil }
        return v
    }
}

extension FoodItem {
    /// 把一个输入框的文字写回食物（每 100g）。改动了返回 true，并记进 edited。
    /// 热量取整，三大营养素保留 1 位小数；负数、空、非法输入忽略。
    @discardableResult
    mutating func applyManualEdit(_ field: DietEditField, text: String) -> Bool {
        if field == .name {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != name else { return false }
            name = trimmed
            edited.insert("name")
            return true
        }
        guard let v = DietNumberParse.parse(text), v >= 0 else { return false }
        let r = field == .kcal ? v.rounded() : (v * 10).rounded() / 10
        switch field {
        case .kcal:
            guard abs(r - per.kcal) > 0.01 else { return false }
            per.kcal = r
        case .protein:
            guard abs(r - per.protein) > 0.01 else { return false }
            per.protein = r
        case .fat:
            guard abs(r - per.fat) > 0.01 else { return false }
            per.fat = r
        case .carb:
            guard abs(r - per.carb) > 0.01 else { return false }
            per.carb = r
        case .name:
            return false
        }
        edited.insert(field.rawValue)
        return true
    }

    /// 食物库「添加」表单：直接用填写的文字生成食物；名称为空返回 nil
    static func manual(
        name: String,
        kcal: String,
        protein: String,
        fat: String,
        carb: String,
        unitName: String = "",
        unitGrams: String = "",
        source: String,
        photoFile: String? = nil,
        barcode: String? = nil,
        builtinId: String? = nil,
        remoteImageURL: String? = nil
    ) -> FoodItem? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        func n(_ s: String) -> Double { max(0, DietNumberParse.parse(s) ?? 0) }
        let per = Nutrition(
            kcal: n(kcal).rounded(),
            protein: (n(protein) * 10).rounded() / 10,
            fat: (n(fat) * 10).rounded() / 10,
            carb: (n(carb) * 10).rounded() / 10
        )
        let uName = unitName.trimmingCharacters(in: .whitespacesAndNewlines)
        let uG = DietNumberParse.parse(unitGrams).flatMap { $0 > 0 ? $0 : nil }
        return FoodItem(
            name: trimmed,
            per: per,
            unitName: uName.isEmpty ? nil : uName,
            unitGrams: uG,
            source: source,
            photoFile: photoFile,
            barcode: barcode,
            builtinId: builtinId,
            remoteImageURL: remoteImageURL
        )
    }
}
