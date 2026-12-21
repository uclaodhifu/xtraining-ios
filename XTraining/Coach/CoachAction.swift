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

enum CoachAction: Equatable {
    case logMeal(meal: DietMeal, items: [CoachMealItem])
    case logSets(exercise: String, sets: [SetRow], unit: CoachWeightUnit)
    case logWeight(kg: Double)

    struct ParseResult: Equatable {
        var clean: String
        var actions: [CoachAction]
        var quickReplies: [String]
    }

    // MARK: - 解析正文中的 xt-action / xt-quick 代码块（含流式半截块屏蔽）

    static func parse(_ text: String, allowDiet: Bool = true) -> (clean: String, actions: [CoachAction]) {
        let r = parseAll(text, allowDiet: allowDiet)
        return (r.clean, r.actions)
    }

    static func parseAll(_ text: String, allowDiet: Bool = true) -> ParseResult {
        var actions: [CoachAction] = []
        var quickReplies: [String] = []
        var out = ""
        var idx = text.startIndex

        while idx < text.endIndex {
            // 寻找下一个 ``` 围栏开头
            guard let fenceStart = text[idx...].range(of: "```") else {
                // 流式保护：若末尾刚好是未闭合的 ` 或 ``，不误删正常文本，只在遇到 ```xt- 前缀时截断
                out += text[idx...]
                break
            }

            // 把围栏前的普通文本拼进结果
            out += text[idx..<fenceStart.lowerBound]

            let afterFence = fenceStart.upperBound
            let rest = text[afterFence...]

            // 识别标签行
            let tagLineEnd = rest.firstIndex(of: "\n") ?? text.endIndex
            let rawTag = String(rest[..<tagLineEnd]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            let isActionBlock = rawTag == "xt-action"
            let isQuickBlock = rawTag == "xt-quick"
            let isPartialSpecialTag: Bool = {
                guard tagLineEnd == text.endIndex, !rawTag.isEmpty else { return false }
                return "xt-action".hasPrefix(rawTag) || "xt-quick".hasPrefix(rawTag)
            }()

            if isPartialSpecialTag {
                // 流式刚吐出 ```xt-act 之类的半截标签，隐藏后续内容
                break
            }

            if !isActionBlock && !isQuickBlock {
                // 不是我们的特殊块，原样保留 ``` 并继续向后扫描
                out += "```"
                idx = afterFence
                continue
            }

            // 是 xt-action / xt-quick 块：找闭合的 ```
            if tagLineEnd == text.endIndex {
                // 标签行还没换行结束（流式半截块），直接隐藏
                break
            }

            let bodyStart = text.index(after: tagLineEnd)
            guard let closeRange = text[bodyStart...].range(of: "```") else {
                // 未闭合的半截块（流式生成中）：隐藏从 ```xt-action 开始的全部内容
                break
            }

            let payload = String(text[bodyStart..<closeRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if isActionBlock {
                if let parsed = decodeAction(payload, allowDiet: allowDiet) {
                    actions.append(parsed)
                }
            } else if isQuickBlock {
                if let replies = decodeQuickReplies(payload) {
                    for r in replies where !quickReplies.contains(r) {
                        quickReplies.append(r)
                    }
                }
            }

            idx = closeRange.upperBound
            // 吞掉紧跟闭合围栏后的单个换行，避免正文底部多出空行
            if idx < text.endIndex && text[idx] == "\r" {
                idx = text.index(after: idx)
            }
            if idx < text.endIndex && text[idx] == "\n" {
                idx = text.index(after: idx)
            }
        }

        // 清理多余尾部空白与连续 3+ 换行
        let cleaned = out
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return ParseResult(clean: cleaned, actions: actions, quickReplies: quickReplies)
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
