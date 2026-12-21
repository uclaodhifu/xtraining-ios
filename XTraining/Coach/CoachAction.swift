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

enum CoachCardRequest: Equatable {
    case liftTrend(exercise: String)
    case volumeWeek
    case dietToday
}

enum CoachJumpTarget: String, CaseIterable, Equatable, Identifiable {
    case prep
    case diet
    case dietGoal = "diet_goal"
    case progress
    case supplements
    case log

    var id: String { rawValue }

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .prep: return isChinese ? "改训练模板" : String(localized: "Edit Template")
        case .diet: return isChinese ? "看饮食记录" : String(localized: "View Diet Log")
        case .dietGoal: return isChinese ? "设蛋白目标" : String(localized: "Set Protein Goal")
        case .progress: return isChinese ? "在进步页打开" : String(localized: "Open in Progress")
        case .supplements: return isChinese ? "看补剂柜" : String(localized: "Open Supplements")
        case .log: return isChinese ? "看今天训练" : String(localized: "View Today's Log")
        }
    }
}

enum CoachCardData: Equatable {
    struct VolumeRow: Equatable {
        var part: String
        var displayName: String
        var sets: Int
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

enum CoachAction: Equatable {
    case logMeal(meal: DietMeal, items: [CoachMealItem])
    case logSets(exercise: String, sets: [SetRow], unit: CoachWeightUnit)
    case logWeight(kg: Double)

    struct ParseResult: Equatable {
        var clean: String
        var actions: [CoachAction]
        var quickReplies: [String]
        var cards: [CoachCardRequest] = []
        var jumps: [CoachJumpTarget] = []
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
        var out = ""
        var idx = text.startIndex

        while idx < text.endIndex {
            guard let fenceStart = text[idx...].range(of: "```") else {
                out += text[idx...]
                break
            }

            out += text[idx..<fenceStart.lowerBound]

            let afterFence = fenceStart.upperBound
            let rest = text[afterFence...]

            let tagLineEnd = rest.firstIndex(of: "\n") ?? text.endIndex
            let rawTag = String(rest[..<tagLineEnd]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            let isActionBlock = rawTag == "xt-action"
            let isQuickBlock = rawTag == "xt-quick"
            let isCardBlock = rawTag == "xt-card"
            let isJumpBlock = rawTag == "xt-jump"
            let isSpecialBlock = isActionBlock || isQuickBlock || isCardBlock || isJumpBlock
            let isPartialSpecialTag: Bool = {
                guard tagLineEnd == text.endIndex, !rawTag.isEmpty else { return false }
                return ["xt-action", "xt-quick", "xt-card", "xt-jump"].contains { $0.hasPrefix(rawTag) }
            }()

            if isPartialSpecialTag {
                break
            }

            if !isSpecialBlock {
                out += "```"
                idx = afterFence
                continue
            }

            if tagLineEnd == text.endIndex {
                break
            }

            let bodyStart = text.index(after: tagLineEnd)
            guard let closeRange = text[bodyStart...].range(of: "```") else {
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

        return ParseResult(clean: cleaned, actions: actions, quickReplies: quickReplies, cards: cards, jumps: jumps)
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
        }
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
