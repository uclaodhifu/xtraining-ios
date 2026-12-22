import Foundation

// MARK: - 按需本地查询协议 xt-query（全部在手机本地跑，受隐私开关控制，结果上限 2500 字）

enum CoachQuery: Codable, Equatable {
    case dietLog(from: String, to: String)
    case dietStats(from: String, to: String)
    case foodSearch(query: String, limit: Int)
    case foodFrequent(days: Int)
    case workoutLog(from: String?, to: String?, exercise: String?)
    case dietPlan(day: String)
    case exerciseHistory(exercise: String, from: String?, to: String?)
    case template

    static let maxQueriesPerTurn = 3
    static let maxResultChars = 2500

    /// 复用 CoachAction.parseAll 解析文本中的 xt-query 代码块（最多返回前 3 个）
    static func parse(_ text: String) -> [CoachQuery] {
        CoachAction.parseAll(text).queries
    }

    /// 解析单段 JSON 为 CoachQuery（坏 JSON 返回 nil，不崩）
    static func decode(from jsonText: String) -> CoachQuery? {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawType = (obj["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }

        func str(_ key: String) -> String? {
            let v = (obj[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (v?.isEmpty == false) ? v : nil
        }
        func intVal(_ key: String) -> Int? {
            if let i = obj[key] as? Int { return i }
            if let d = obj[key] as? Double { return Int(d) }
            if let s = obj[key] as? String { return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return nil
        }

        switch rawType {
        case "diet_log":
            guard let from = str("from"), let to = str("to") else { return nil }
            return .dietLog(from: from, to: to)
        case "diet_stats":
            guard let from = str("from"), let to = str("to") else { return nil }
            return .dietStats(from: from, to: to)
        case "food_search":
            guard let q = str("q") ?? str("query") else { return nil }
            let lim = max(1, min(15, intVal("limit") ?? 8))
            return .foodSearch(query: q, limit: lim)
        case "food_frequent":
            let days = max(1, min(365, intVal("days") ?? 30))
            return .foodFrequent(days: days)
        case "workout_log":
            return .workoutLog(from: str("from"), to: str("to"), exercise: str("exercise"))
        case "diet_plan":
            guard let day = str("day") else { return nil }
            return .dietPlan(day: day)
        case "exercise_history":
            guard let ex = str("exercise") else { return nil }
            return .exerciseHistory(exercise: ex, from: str("from"), to: str("to"))
        case "template":
            return .template
        default:
            return nil
        }
    }

    /// 查询期间在对话区显示的灰字提示
    func statusText(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .dietLog(let from, let to):
            let range = Self.shortRange(from: from, to: to)
            return isChinese ? "正在翻你 \(range) 的饮食记录…" : "Checking your diet logs (\(range))…"
        case .dietStats(let from, let to):
            let range = Self.shortRange(from: from, to: to)
            return isChinese ? "正在统计你 \(range) 的饮食数据…" : "Summarizing your diet stats (\(range))…"
        case .foodSearch(let q, _):
            return isChinese ? "正在查食物库：\(q)…" : "Searching food library: \(q)…"
        case .foodFrequent:
            return isChinese ? "正在看你常吃的食物…" : "Checking your frequent foods…"
        case .workoutLog(let from, let to, let exercise):
            if let ex = exercise, !ex.isEmpty {
                let disp = isChinese ? ex : DataVocab.exercise(ex)
                return isChinese ? "正在看你的\(disp)记录…" : "Checking your \(disp) logs…"
            }
            if let f = from, let t = to {
                let range = Self.shortRange(from: f, to: t)
                return isChinese ? "正在翻你 \(range) 的训练记录…" : "Checking your workout logs (\(range))…"
            }
            return isChinese ? "正在翻你的近期训练记录…" : "Checking your recent workouts…"
        case .dietPlan(let day):
            return isChinese ? "正在看 \(Self.shortDay(day)) 的饮食计划…" : "Checking meal plan for \(Self.shortDay(day))…"
        case .exerciseHistory(let exercise, _, _):
            let disp = isChinese ? exercise : DataVocab.exercise(exercise)
            return isChinese ? "正在看你的\(disp)历史记录…" : "Checking your \(disp) history…"
        case .template:
            return isChinese ? "正在看你的训练模板…" : "Checking your workout templates…"
        }
    }

    // MARK: - 本地执行查询

    @MainActor
    static func run(
        _ q: CoachQuery,
        store: Store,
        today: String = Day.today,
        enabledGroups: Set<CoachShareGroup>? = nil,
        allowDiet: Bool = FeatureFlags.diet,
        prepPlan: PrepPlan? = nil,
        builtinFoods: [BuiltinFood]? = nil,
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        let enabled = enabledGroups ?? CoachPrivacy.enabledGroups()

        switch q {
        case .dietLog(let from, let to):
            guard allowDiet && enabled.contains(.diet) else {
                return isChinese ? "用户关了饮食数据，不能查。" : "Diet data sharing is disabled; cannot query."
            }
            return runDietLog(from: from, to: to, store: store, isChinese: isChinese)

        case .dietStats(let from, let to):
            guard allowDiet && enabled.contains(.diet) else {
                return isChinese ? "用户关了饮食数据，不能查。" : "Diet data sharing is disabled; cannot query."
            }
            return runDietStats(from: from, to: to, store: store, isChinese: isChinese)

        case .foodSearch(let query, let limit):
            guard allowDiet && enabled.contains(.diet) else {
                return isChinese ? "用户关了饮食数据，不能查。" : "Diet data sharing is disabled; cannot query."
            }
            let builtins: [BuiltinFood]
            if let injected = builtinFoods {
                builtins = injected
            } else {
                FoodDatabase.shared.loadCacheIfNeeded()
                builtins = FoodDatabase.shared.items
            }
            return runFoodSearch(query: query, limit: limit, userFoods: store.foods, builtinFoods: builtins, isChinese: isChinese)

        case .foodFrequent(let days):
            guard allowDiet && enabled.contains(.diet) else {
                return isChinese ? "用户关了饮食数据，不能查。" : "Diet data sharing is disabled; cannot query."
            }
            return runFoodFrequent(days: days, today: today, store: store, isChinese: isChinese)

        case .dietPlan(let day):
            guard allowDiet && enabled.contains(.diet) else {
                return isChinese ? "用户关了饮食数据，不能查。" : "Diet data sharing is disabled; cannot query."
            }
            guard isValidDay(day) else {
                return isChinese ? "日期格式不对（需要 yyyy-MM-dd）：\(day)" : "Invalid date format (expected yyyy-MM-dd): \(day)"
            }
            return isChinese ? "\(day) 还没有排好的饮食计划。" : "No planned meals scheduled for \(day) yet."

        case .workoutLog(let from, let to, let exercise):
            guard enabled.contains(.today) else {
                return isChinese ? "用户关了训练数据，不能查。" : "Workout data sharing is disabled; cannot query."
            }
            return runWorkoutLog(from: from, to: to, exercise: exercise, today: today, store: store, isChinese: isChinese)

        case .exerciseHistory(let exercise, let from, let to):
            guard enabled.contains(.today) || enabled.contains(.lifts) else {
                return isChinese ? "用户关了训练数据，不能查。" : "Workout data sharing is disabled; cannot query."
            }
            return runExerciseHistory(exercise: exercise, from: from, to: to, today: today, store: store, isChinese: isChinese)

        case .template:
            guard enabled.contains(.plan) else {
                return isChinese ? "用户关了计划与模板数据，不能查。" : "Plan & template sharing is disabled; cannot query."
            }
            return runTemplate(prepPlan: prepPlan ?? PrepStore.shared.plan, store: store, isChinese: isChinese)
        }
    }

    // MARK: - 各类查询实现

    @MainActor
    private static func runDietLog(from: String, to: String, store: Store, isChinese: Bool) -> String {
        guard isValidDay(from), isValidDay(to) else {
            return isChinese ? "日期格式无效（需要 yyyy-MM-dd），无法查询饮食记录。" : "Invalid date range (expected yyyy-MM-dd)."
        }
        guard from <= to else {
            return isChinese ? "开始日期 \(from) 晚于结束日期 \(to)，请调整后再查。" : "Start date \(from) is after end date \(to)."
        }
        let spanDays = Day.between(from, to) + 1
        guard spanDays <= 31 else {
            return isChinese
                ? "查询区间 \(from) 到 \(to) 共 \(spanDays) 天，超过了单次 31 天上限，请缩小范围再查。"
                : "Date range (\(spanDays) days) exceeds the 31-day limit. Please narrow the range."
        }

        let includeDetails = spanDays <= 7
        let mealsByDay = Dictionary(grouping: store.mealLog.filter { $0.day >= from && $0.day <= to }, by: \.day)
        let days = mealsByDay.keys.sorted()
        guard !days.isEmpty else {
            return isChinese ? "\(from) 到 \(to) 期间没有饮食记录。" : "No diet logs found between \(from) and \(to)."
        }

        var blocks: [String] = []
        let header = isChinese ? "【饮食记录 \(from) ~ \(to)】" : "[Diet Log \(from) ~ \(to)]"

        for d in days {
            let entries = (mealsByDay[d] ?? []).sorted { $0.createdAt < $1.createdAt }
            let sum = entries.reduce(Nutrition.zero) { $0 + $1.total }
            let parts = workoutParts(on: d, store: store)
            let target = store.dietGoal.target(for: parts, latestWeightKg: store.latestWeightKg)
            var block = isChinese
                ? "\(d)：\(Int(sum.kcal.rounded()))/\(Int(target.kcal.rounded()))kcal · 蛋白 \(fmtNum(sum.protein))/\(Int(target.protein.rounded()))g · 碳水 \(fmtNum(sum.carb))g · 脂肪 \(fmtNum(sum.fat))g"
                : "\(d): \(Int(sum.kcal.rounded()))/\(Int(target.kcal.rounded()))kcal · P \(fmtNum(sum.protein))/\(Int(target.protein.rounded()))g · C \(fmtNum(sum.carb))g · F \(fmtNum(sum.fat))g"

            if includeDetails {
                let byMeal = Dictionary(grouping: entries, by: \.meal)
                for meal in DietMeal.allCases {
                    guard let list = byMeal[meal], !list.isEmpty else { continue }
                    let itemsStr = list.map { e in
                        let qty = e.unitLabel ?? "\(Int(e.grams.rounded()))g"
                        return isChinese
                            ? "\(e.name) \(qty)(\(Int(e.total.kcal.rounded()))kcal/蛋白\(fmtNum(e.total.protein))g)"
                            : "\(e.name) \(qty)(\(Int(e.total.kcal.rounded()))kcal/P\(fmtNum(e.total.protein))g)"
                    }.joined(separator: isChinese ? "、" : ", ")
                    block += "\n  - \(meal.title): \(itemsStr)"
                }
            }
            blocks.append(block)
        }

        return truncateBlocks(header: header, blocks: blocks, unitName: isChinese ? "天" : "days", isChinese: isChinese)
    }

    @MainActor
    private static func runDietStats(from: String, to: String, store: Store, isChinese: Bool) -> String {
        guard isValidDay(from), isValidDay(to) else {
            return isChinese ? "日期格式无效（需要 yyyy-MM-dd），无法统计饮食数据。" : "Invalid date range (expected yyyy-MM-dd)."
        }
        guard from <= to else {
            return isChinese ? "开始日期 \(from) 晚于结束日期 \(to)，请调整后再查。" : "Start date \(from) is after end date \(to)."
        }
        let spanDays = Day.between(from, to) + 1
        guard spanDays <= 90 else {
            return isChinese
                ? "统计区间 \(from) 到 \(to) 共 \(spanDays) 天，超过了 90 天上限，请缩小范围再查。"
                : "Stats range (\(spanDays) days) exceeds the 90-day limit. Please narrow the range."
        }

        let entries = store.mealLog.filter { $0.day >= from && $0.day <= to }
        let byDay = Dictionary(grouping: entries, by: \.day)
        let loggedDays = byDay.keys.sorted().filter { d in
            let s = (byDay[d] ?? []).reduce(Nutrition.zero) { $0 + $1.total }
            return s.kcal > 0 || s.protein > 0
        }
        guard !loggedDays.isEmpty else {
            return isChinese ? "\(from) 到 \(to) 期间没有饮食记录。" : "No diet logs found between \(from) and \(to)."
        }

        var sumKcal = 0.0, sumP = 0.0, sumC = 0.0, sumF = 0.0
        var proteinHitDays = 0
        var kcalHitDays = 0
        for d in loggedDays {
            let dayTotal = (byDay[d] ?? []).reduce(Nutrition.zero) { $0 + $1.total }
            sumKcal += dayTotal.kcal
            sumP += dayTotal.protein
            sumC += dayTotal.carb
            sumF += dayTotal.fat

            let parts = workoutParts(on: d, store: store)
            let target = store.dietGoal.target(for: parts, latestWeightKg: store.latestWeightKg)
            if target.protein > 0 && dayTotal.protein >= target.protein * 0.9 {
                proteinHitDays += 1
            }
            if target.kcal > 0 && abs(dayTotal.kcal - target.kcal) <= target.kcal * 0.15 {
                kcalHitDays += 1
            }
        }

        let n = Double(loggedDays.count)
        let avgKcal = (sumKcal / n).rounded()
        let avgP = ((sumP / n) * 10).rounded() / 10
        let avgC = ((sumC / n) * 10).rounded() / 10
        let avgF = ((sumF / n) * 10).rounded() / 10

        var freq: [String: Int] = [:]
        for e in entries {
            let key = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { freq[key, default: 0] += 1 }
        }
        let top10 = freq.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }.prefix(10)

        var lines: [String] = []
        lines.append(isChinese ? "【饮食统计 \(from) ~ \(to)】" : "[Diet Stats \(from) ~ \(to)]")
        lines.append(isChinese
            ? "记录天数：\(loggedDays.count) / \(spanDays) 天"
            : "Logged days: \(loggedDays.count) / \(spanDays)")
        var avgLine = isChinese
            ? "日均：\(Int(avgKcal)) kcal · 蛋白 \(fmtNum(avgP))g · 碳水 \(fmtNum(avgC))g · 脂肪 \(fmtNum(avgF))g"
            : "Daily avg: \(Int(avgKcal)) kcal · P \(fmtNum(avgP))g · C \(fmtNum(avgC))g · F \(fmtNum(avgF))g"
        if let kg = store.latestWeightKg, kg > 0 {
            let pKg = ((avgP / kg) * 100).rounded() / 100
            avgLine += isChinese ? "（蛋白 \(fmtNum(pKg)) g/kg）" : " (\(fmtNum(pKg)) g/kg protein)"
        }
        lines.append(avgLine)
        lines.append(isChinese
            ? "达标天数：蛋白达标(≥90%) \(proteinHitDays) 天，热量接近目标 \(kcalHitDays) 天"
            : "Target hit days: Protein(≥90%) \(proteinHitDays)d, Calories \(kcalHitDays)d")
        if !top10.isEmpty {
            let topStr = top10.map { "\($0.key)×\($0.value)" }.joined(separator: isChinese ? "、" : ", ")
            lines.append(isChinese ? "最常吃前 10：\(topStr)" : "Top 10 foods: \(topStr)")
        }
        return truncateString(lines.joined(separator: "\n"), isChinese: isChinese)
    }

    private static func runFoodSearch(
        query: String,
        limit: Int,
        userFoods: [FoodItem],
        builtinFoods: [BuiltinFood],
        isChinese: Bool
    ) -> String {
        let q = DietFoodKey.normalizedName(query)
        guard !q.isEmpty else {
            return isChinese ? "请输入要搜索的食物关键词。" : "Please provide a food search keyword."
        }
        let maxCount = max(1, min(15, limit))
        var rows: [String] = []
        var seen = Set<String>()

        // 1. 先查用户食物库（按精确 → 前缀 → 包含排序）
        let matchedUser = userFoods.filter {
            DietFoodKey.normalizedName($0.name).contains(q)
        }.sorted { a, b in
            let na = DietFoodKey.normalizedName(a.name)
            let nb = DietFoodKey.normalizedName(b.name)
            let sa = na == q ? 0 : (na.hasPrefix(q) ? 1 : 2)
            let sb = nb == q ? 0 : (nb.hasPrefix(q) ? 1 : 2)
            if sa != sb { return sa < sb }
            return a.name < b.name
        }
        for f in matchedUser {
            guard rows.count < maxCount else { break }
            let key = DietFoodKey.normalizedName(f.name)
            seen.insert(key)
            let portion: String = {
                if let un = f.unitName, let ug = f.unitGrams, ug > 0 {
                    return isChinese ? "常用1\(un)=\(Int(ug.rounded()))g" : "1 \(un)=\(Int(ug.rounded()))g"
                }
                return isChinese ? "按100g计" : "per 100g"
            }()
            let src = isChinese ? "我的" : "Mine"
            rows.append("\(f.name) [\(src)]：每100g \(Int(f.per.kcal.rounded()))kcal / 蛋白\(fmtNum(f.per.protein))g / 碳水\(fmtNum(f.per.carb))g / 脂肪\(fmtNum(f.per.fat))g（\(portion)）")
        }

        // 2. 再查内置食物库
        if rows.count < maxCount {
            let need = maxCount - rows.count
            let hits = FoodDatabase.search(query, in: builtinFoods, limit: maxCount + 5)
            var added = 0
            for b in hits {
                guard added < need else { break }
                let key = DietFoodKey.normalizedName(b.name)
                if seen.contains(key) { continue }
                seen.insert(key)
                let portion: String = {
                    if let un = b.unit, let ug = b.unitGrams, ug > 0 {
                        return isChinese ? "常用1\(un)=\(Int(ug.rounded()))g" : "1 \(un)=\(Int(ug.rounded()))g"
                    }
                    return isChinese ? "按100g计" : "per 100g"
                }()
                let src = isChinese ? "内置" : "Built-in"
                rows.append("\(b.name) [\(src)]：每100g \(Int(b.kcal.rounded()))kcal / 蛋白\(fmtNum(b.protein))g / 碳水\(fmtNum(b.carb))g / 脂肪\(fmtNum(b.fat))g（\(portion)）")
                added += 1
            }
        }

        guard !rows.isEmpty else {
            return isChinese ? "食物库里没找到与「\(query)」相关的食物。" : "No foods matched \"\(query)\" in your library or built-in database."
        }
        let header = isChinese ? "【食物库搜索：\(query)】" : "[Food Search: \(query)]"
        return truncateBlocks(header: header, blocks: rows, unitName: isChinese ? "项" : "items", isChinese: isChinese)
    }

    @MainActor
    private static func runFoodFrequent(days: Int, today: String, store: Store, isChinese: Bool) -> String {
        let from = Day.add(today, -(max(1, days) - 1))
        let entries = store.mealLog
            .filter { $0.day >= from && $0.day <= today }
            .sorted { $0.createdAt > $1.createdAt }
        guard !entries.isEmpty else {
            return isChinese ? "近 \(days) 天还没有饮食记录。" : "No diet logs in the last \(days) days."
        }

        var countByName: [String: Int] = [:]
        var latestByName: [String: MealEntry] = [:]
        for e in entries {
            let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            countByName[name, default: 0] += 1
            if latestByName[name] == nil {
                latestByName[name] = e
            }
        }
        let ranked = countByName.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }.prefix(15)

        let blocks = ranked.map { name, count -> String in
            if let last = latestByName[name] {
                let portion = last.unitLabel ?? "\(Int(last.grams.rounded()))g"
                return isChinese
                    ? "\(name)（\(count)次，最近：\(portion) / \(Int(last.total.kcal.rounded()))kcal / 蛋白\(fmtNum(last.total.protein))g）"
                    : "\(name) (\(count)x, last: \(portion) / \(Int(last.total.kcal.rounded()))kcal / P\(fmtNum(last.total.protein))g)"
            }
            return "\(name) (\(count)x)"
        }
        let header = isChinese ? "【近 \(days) 天最常吃食物】" : "[Frequent Foods (\(days)d)]"
        return truncateBlocks(header: header, blocks: blocks, unitName: isChinese ? "项" : "items", isChinese: isChinese)
    }

    @MainActor
    private static func runWorkoutLog(
        from rawFrom: String?,
        to rawTo: String?,
        exercise rawExercise: String?,
        today: String,
        store: Store,
        isChinese: Bool
    ) -> String {
        let to = (rawTo?.isEmpty == false ? rawTo! : today)
        let from = (rawFrom?.isEmpty == false ? rawFrom! : Day.add(to, -30))
        guard isValidDay(from), isValidDay(to) else {
            return isChinese ? "日期格式无效（需要 yyyy-MM-dd），无法查询训练记录。" : "Invalid date range (expected yyyy-MM-dd)."
        }
        guard from <= to else {
            return isChinese ? "开始日期 \(from) 晚于结束日期 \(to)。" : "Start date \(from) is after end date \(to)."
        }
        let spanDays = Day.between(from, to) + 1
        guard spanDays <= 31 else {
            return isChinese
                ? "训练查询区间 \(from) 到 \(to) 共 \(spanDays) 天，超过了单次 31 天上限，请分段查询。"
                : "Workout log range (\(spanDays) days) exceeds the 31-day limit. Query in smaller ranges."
        }

        let targetCanonical: String? = rawExercise.flatMap { raw in
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return nil }
            return DataVocab.englishToChineseExercise[t.lowercased()] ?? t
        }

        let matchedWorkouts = store.workouts
            .filter { $0.date >= from && $0.date <= to && !$0.exercises.isEmpty }
            .sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }

        var blocks: [String] = []
        for w in matchedWorkouts {
            let exs: [Exercise]
            if let filterName = targetCanonical {
                let lower = filterName.lowercased()
                exs = w.exercises.filter {
                    $0.name == filterName || $0.name.lowercased() == lower || $0.displayName.lowercased() == lower
                }
            } else {
                exs = w.exercises
            }
            guard !exs.isEmpty else { continue }

            let partStr = w.parts.isEmpty ? "" : "（\(w.parts.joined(separator: "+"))）"
            let exStr = exs.map { ex -> String in
                if ex.isCardio {
                    let mins = ex.sets.compactMap { Double($0.min) }.reduce(0, +)
                    return isChinese ? "\(ex.name) \(fmtNum(mins))分钟" : "\(ex.displayName) \(fmtNum(mins))min"
                }
                let inLb = WU.lb(for: ex.name)
                let sym = WU.symbol(for: ex.name)
                let setsStr = ex.sets.filter { !$0.r.isEmpty || !$0.w.isEmpty }.map { s in
                    let wd = WU.displayString(fromStoredKg: s.w, inLb: inLb)
                    if ex.isTimed {
                        let sec = Int(TimedExercise.seconds(of: s).rounded())
                        let dur = isChinese ? "\(sec)秒" : "\(sec)s"
                        return wd.isEmpty ? dur : "\(wd)\(sym) · \(dur)"
                    }
                    return wd.isEmpty ? "BW×\(s.r)" : "\(wd)\(sym)×\(s.r)"
                }.joined(separator: ", ")
                return "\(isChinese ? ex.name : ex.displayName): \(setsStr)"
            }.joined(separator: "；")
            blocks.append("\(w.date)\(partStr)：\(exStr)")
        }

        guard !blocks.isEmpty else {
            if let ex = targetCanonical {
                return isChinese ? "\(from) 到 \(to) 期间没有「\(ex)」的训练记录。" : "No logs for \(ex) between \(from) and \(to)."
            }
            return isChinese ? "\(from) 到 \(to) 期间没有训练记录。" : "No workouts logged between \(from) and \(to)."
        }

        let header = isChinese ? "【训练记录 \(from) ~ \(to)】" : "[Workout Log \(from) ~ \(to)]"
        return truncateBlocks(header: header, blocks: blocks, unitName: isChinese ? "次" : "sessions", isChinese: isChinese)
    }

    @MainActor
    private static func runExerciseHistory(
        exercise rawExercise: String,
        from rawFrom: String?,
        to rawTo: String?,
        today: String,
        store: Store,
        isChinese: Bool
    ) -> String {
        let trimmed = rawExercise.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return isChinese ? "请指定要查的动作名称。" : "Please specify an exercise name."
        }
        let canonical = DataVocab.englishToChineseExercise[trimmed.lowercased()] ?? trimmed
        let lower = canonical.lowercased()

        if let f = rawFrom, !isValidDay(f) {
            return isChinese ? "开始日期格式无效：\(f)" : "Invalid start date: \(f)"
        }
        if let t = rawTo, !isValidDay(t) {
            return isChinese ? "结束日期格式无效：\(t)" : "Invalid end date: \(t)"
        }

        let isCardio = Parts.of(canonical) == "有氧"
        let inLb = WU.lb(for: canonical)
        let sym = WU.symbol(for: canonical)

        struct Bucket {
            var key: String        // 周一 yyyy-MM-dd 或月 yyyy-MM
            var bestWeightKg: Double = 0
            var bestReps: Double = 0
            var best1RM: Double = 0
            var totalSets: Int = 0
            var totalCardioMin: Double = 0
        }

        let matching = store.workouts.compactMap { w -> (String, Exercise)? in
            if let f = rawFrom, w.date < f { return nil }
            if let t = rawTo, w.date > t { return nil }
            guard w.date <= today else { return nil }
            guard let ex = w.exercises.first(where: {
                $0.name == canonical || $0.name.lowercased() == lower || $0.displayName.lowercased() == lower
            }) else { return nil }
            return (w.date, ex)
        }.sorted { $0.0 < $1.0 }

        guard !matching.isEmpty else {
            return isChinese ? "历史记录里还没有「\(canonical)」。" : "No historical logs found for \(canonical)."
        }

        // 判断时间跨度是否超过 52 周 → 超过 52 周按月合并
        let firstDate = matching.first!.0
        let lastDate = matching.last!.0
        let totalSpanDays = Day.between(firstDate, lastDate)
        let groupByMonth = totalSpanDays > 52 * 7

        var buckets: [String: Bucket] = [:]
        for (date, ex) in matching {
            let key = groupByMonth ? String(date.prefix(7)) : CoachSnapshot.weekStartMonday(for: date)
            var b = buckets[key] ?? Bucket(key: key)
            if isCardio || ex.isCardio {
                let mins = ex.sets.compactMap { Double($0.min) }.reduce(0, +)
                b.totalCardioMin += mins
                b.totalSets += max(1, ex.sets.count)
            } else {
                let filled = ex.sets.filter { !$0.r.isEmpty || !$0.w.isEmpty }
                b.totalSets += filled.count
                let scored = ProgressJudge.scoredSets(ex.sets)
                let candidates = scored.isEmpty ? ex.sets.filter { $0.weight > 0 } : scored
                for s in candidates {
                    let reps = max(1, s.reps)
                    let e1 = CoachSnapshot.epley1RM(weightKg: s.weight, reps: reps)
                    if e1 > b.best1RM || (e1 == b.best1RM && s.weight > b.bestWeightKg) {
                        b.best1RM = e1
                        b.bestWeightKg = s.weight
                        b.bestReps = reps
                    }
                }
            }
            buckets[key] = b
        }

        let sortedKeys = buckets.keys.sorted()
        let blocks: [String] = sortedKeys.compactMap { k in
            guard let b = buckets[k] else { return nil }
            if isCardio {
                return isChinese
                    ? "\(b.key)：总计 \(fmtNum(b.totalCardioMin)) 分钟（\(b.totalSets)次）"
                    : "\(b.key): \(fmtNum(b.totalCardioMin)) min (\(b.totalSets) sessions)"
            }
            let wDisp = WU.displayText(b.bestWeightKg, inLb: inLb)
            let e1Disp = WU.displayText(b.best1RM, inLb: inLb)
            return isChinese
                ? "\(b.key)：最好 \(wDisp)\(sym)×\(fmtNum(b.bestReps))（e1RM \(e1Disp)\(sym)）· 共 \(b.totalSets) 组"
                : "\(b.key): best \(wDisp)\(sym)×\(fmtNum(b.bestReps)) (e1RM \(e1Disp)\(sym)) · \(b.totalSets) sets"
        }

        let granularity = groupByMonth
            ? (isChinese ? "按月合并，跨度超过 52 周" : "grouped by month, >52w")
            : (isChinese ? "按周" : "weekly")
        let header = isChinese
            ? "【\(canonical) 历史走势（\(granularity)，\(firstDate) ~ \(lastDate)】"
            : "[\(DataVocab.exercise(canonical)) History (\(granularity), \(firstDate) ~ \(lastDate))]"
        return truncateBlocks(header: header, blocks: blocks, unitName: groupByMonth ? (isChinese ? "个月" : "months") : (isChinese ? "周" : "weeks"), isChinese: isChinese)
    }

    @MainActor
    private static func runTemplate(prepPlan: PrepPlan, store: Store, isChinese: Bool) -> String {
        guard !prepPlan.days.isEmpty else {
            return isChinese ? "当前还没有配置训练模板。" : "No workout templates configured yet."
        }

        var blocks: [String] = []
        for (idx, day) in prepPlan.days.enumerated() {
            let exLines = day.exercises.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { ex -> String in
                let setsCount = max(1, ex.rows?.count ?? ex.sets)
                let reps = ex.reps.isEmpty ? "8-12" : ex.reps
                let lastWeightText: String = {
                    guard !ex.cardio else {
                        return isChinese ? "无历史重量" : "no prior weight"
                    }
                    let recent = store.workouts
                        .sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
                        .compactMap { w in w.exercises.first(where: { $0.name == ex.name && !$0.sets.isEmpty })?.sets }
                        .first
                    guard let lastSets = recent,
                          let maxW = lastSets.map(\.weight).max(), maxW > 0 else {
                        return isChinese ? "无历史重量" : "no prior weight"
                    }
                    let inLb = WU.lb(for: ex.name)
                    return "\(WU.displayText(maxW, inLb: inLb))\(WU.symbol(for: ex.name))"
                }()
                let name = isChinese ? ex.name : DataVocab.exercise(ex.name)
                return isChinese
                    ? "  - \(name)：\(setsCount)×\(reps)（上次 \(lastWeightText)）"
                    : "  - \(name): \(setsCount)×\(reps) (last \(lastWeightText))"
            }
            let nextTag = idx == prepPlan.next ? (isChinese ? " [下次练]" : " [Next]") : ""
            blocks.append("day\(idx + 1) \(day.name)\(nextTag)\n" + exLines.joined(separator: "\n"))
        }

        let header = isChinese ? "【当前训练模板】" : "[Current Workout Templates]"
        return truncateBlocks(header: header, blocks: blocks, unitName: isChinese ? "天" : "days", isChinese: isChinese)
    }

    // MARK: - 辅助：日期校验、2500 字截断、部位查询

    static func isValidDay(_ s: String) -> Bool {
        guard s.count == 10 else { return false }
        return Day.fmt.date(from: s) != nil && Day.fmt.string(from: Day.fmt.date(from: s)!) == s
    }

    @MainActor
    private static func workoutParts(on day: String, store: Store) -> [String] {
        let logged = Array(Set(store.workouts.filter { $0.date == day }.flatMap(\.parts)))
        if !logged.isEmpty { return logged }
        let c = store.cycle
        if c.on && !c.steps.isEmpty && (c.isWeekly || !c.start.isEmpty) {
            let idx = c.index(on: day)
            if idx < c.steps.count { return c.effectiveParts(at: idx) }
        }
        return []
    }

    private static func shortDay(_ s: String) -> String {
        let parts = s.split(separator: "-")
        if parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) {
            return "\(m)/\(d)"
        }
        return s
    }

    private static func shortRange(from: String, to: String) -> String {
        "\(shortDay(from))–\(shortDay(to))"
    }

    static func truncateBlocks(header: String, blocks: [String], unitName: String, isChinese: Bool) -> String {
        var out = header
        var included = 0
        for block in blocks {
            let candidate = out + "\n" + block
            // 给尾部截断提示预留 50 字符
            if candidate.count <= maxResultChars - 50 {
                out = candidate
                included += 1
            } else {
                break
            }
        }
        let omitted = blocks.count - included
        if omitted > 0 {
            let note = isChinese
                ? "\n（还有 \(omitted) \(unitName)没列出，缩小范围再查）"
                : "\n(\(omitted) more \(unitName) omitted—narrow the range to see more)"
            out += note
        }
        return out
    }

    private static func truncateString(_ text: String, isChinese: Bool) -> String {
        guard text.count > maxResultChars else { return text }
        let note = isChinese ? "\n（还有部分内容没列出，缩小范围再查）" : "\n(Some items omitted—narrow the range)"
        return String(text.prefix(max(100, maxResultChars - note.count))) + note
    }
}
