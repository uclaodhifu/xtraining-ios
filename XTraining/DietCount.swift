import Foundation

// MARK: - 按个数记：步长、个数和标签都在这里算

enum DietCount {
    static let maxGrams: Double = 1000
    static let looseStep: Double = 50

    /// 小件（鸡蛋、吐司）每次加 1，大件（一块鸡胸、一碗饭）每次加半份
    static func step(unitGrams: Double) -> Double { unitGrams >= 100 ? 0.5 : 1 }

    /// 克数正好是整步数就返回个数，否则 nil（说明是按克数填的）
    static func count(grams: Double, unitGrams: Double?) -> Double? {
        guard let ug = unitGrams, ug > 0, grams > 0 else { return nil }
        let s = step(unitGrams: ug)
        let n = (grams / ug / s).rounded() * s
        return n > 0 && abs(n * ug - grams) < 0.6 ? n : nil
    }

    static func text(_ n: Double) -> String {
        n == n.rounded() ? "\(Int(n))" : String(format: "%.1f", n)
    }

    /// 存进 MealEntry.unitLabel，例如「3 个」「1.5 块」
    static func label(_ n: Double, unit: String) -> String {
        "\(text(n)) \(DietUnit.display(unit))"
    }

    /// 是整份就给「3 个」，按克数填的返回 nil
    static func unitLabel(grams: Double, unit: String?, unitGrams: Double?) -> String? {
        guard let unit, !unit.isEmpty, let n = count(grams: grams, unitGrams: unitGrams) else { return nil }
        return label(n, unit: unit)
    }

    static func portionText(grams: Double, unit: String?, unitGrams: Double?) -> String {
        unitLabel(grams: grams, unit: unit, unitGrams: unitGrams) ?? "\(Int(grams.rounded())) g"
    }

    /// 加减一步后的克数；减到头返回 0（从餐盘拿掉）；到上限不再加
    static func next(grams: Double, unitGrams: Double?, up: Bool) -> Double {
        let target: Double
        if let ug = unitGrams, let n = count(grams: grams, unitGrams: ug) {
            let s = step(unitGrams: ug)
            target = (n + (up ? s : -s)) * ug
        } else {
            target = grams + (up ? looseStep : -looseStep)
        }
        if up { return target > maxGrams ? grams : target }
        return max(0, target)
    }

    /// 克和毫升是计量，不是「几个」
    private static func isMeasure(_ unit: String) -> Bool {
        ["g", "ml", "克", "毫升"].contains(unit.lowercased())
    }

    /// 「3 个」→ (3, 个)；「150 g」「1 勺 30 g」不算
    static func parse(_ label: String?) -> (n: Double, unit: String)? {
        guard let label else { return nil }
        let parts = label.split(separator: " ")
        guard parts.count == 2, let n = Double(parts[0]), n > 0 else { return nil }
        let unit = String(parts[1])
        guard !isMeasure(unit) else { return nil }
        return (n, unit)
    }

    /// 一个单位多重：以前记过「3 个 = 120 g」就按 40 g 算，没有就用食物自带的
    static func resolveUnit(
        label: String?,
        grams: Double?,
        unit: String?,
        unitGrams: Double?
    ) -> (unit: String?, grams: Double?) {
        if let p = parse(label), let grams, grams > 0,
           unit == nil || DietUnit.display(unit ?? "") == p.unit {
            return (unit ?? p.unit, grams / p.n)
        }
        guard let unit, !unit.isEmpty, !isMeasure(unit), let unitGrams, unitGrams > 0 else { return (nil, nil) }
        return (unit, unitGrams)
    }
}

/// 食物数据里的单位只有中文，英文界面换成英文
enum DietUnit {
    private static let english: [String: String] = [
        "个": "pc", "颗": "pc", "只": "pc", "根": "pc", "条": "pc", "支": "pc", "粒": "pc",
        "块": "piece", "段": "piece", "碗": "bowl", "杯": "cup", "片": "slice", "张": "sheet",
        "勺": "scoop", "盒": "carton", "罐": "can", "瓶": "bottle", "把": "handful",
        "包": "pack", "袋": "pack", "小包": "pack", "串": "skewer", "份": "serving",
    ]

    static func display(_ unit: String, isChinese: Bool = AppLang.isChinese) -> String {
        if isChinese { return unit }
        if let en = english[unit] { return en }
        // 没收录的中文单位统一写 serving，用户自己填的英文单位照原样
        return unit.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } ? "serving" : unit
    }
}
