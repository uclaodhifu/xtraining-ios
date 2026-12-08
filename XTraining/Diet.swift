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
    var source: String            // "拍照" / "热量表·<表名>" / "手动"
    var edited: Set<String> = []  // 用户改过的字段名：kcal / protein / fat / carb / name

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
}

struct DietGoal: Codable, Hashable {
    var kcal: Double = 2200
    var protein: Double? = nil
    var carb: Double = 250
    var fat: Double = 70

    /// 蛋白质目标为空时 = 最近体重(kg) × 1.6 四舍五入；没体重默认 120g（体重始终固定 kg）
    func effectiveProteinGoal(latestWeightKg: Double?) -> Double {
        if let p = protein, p > 0 { return p.rounded() }
        if let kg = latestWeightKg, kg > 0 { return (kg * 1.6).rounded() }
        return 120
    }
}
