import Foundation

// MARK: - 本地意图识别与自动预查（每条用户消息发出前在手机本机跑完，不靠模型自觉）

enum CoachIntentKind: String, Hashable, CaseIterable, Codable {
    case recall     // 问以前练了 / 吃了什么
    case progress   // 进步、涨没涨、平台、多重了
    case diet       // 吃够没、蛋白、热量
    case log        // 我刚吃了 / 刚练了 / 称了体重
    case plan       // 帮我排、明天练什么、计划审计
    case advice     // 怎么练、疼、动作要领、替代动作
    case chat       // 其他日常闲聊
}

struct CoachDateRange: Equatable, Hashable, Codable {
    var from: String        // yyyy-MM-dd
    var to: String          // yyyy-MM-dd
    var label: String
    var isLastSession: Bool = false

    var spanDays: Int {
        max(1, Day.between(from, to) + 1)
    }
}

struct CoachIntent: Equatable {
    var dateRange: CoachDateRange?
    var exercises: [String]
    var bodyParts: [String]
    var foods: [String]
    var kinds: Set<CoachIntentKind>
    var isComplex: Bool
    var queries: [CoachQuery]
    var isTomorrowOrNextWeek: Bool
    var carriedOverFromPrevious: Bool

    /// 按意图与轮次给出推荐 temperature（普通 0.5；查后/记录/排计划 0.3；闲聊 0.7）
    func recommendedTemperature(afterQuery: Bool = false) -> Double {
        if afterQuery || kinds.contains(.log) || kinds.contains(.plan) {
            return 0.3
        }
        if kinds == [.chat] {
            return 0.7
        }
        return 0.5
    }

    // MARK: - 主入口：纯本地识别 + 多轮延续 + 预查规划

    @MainActor
    static func detect(
        _ text: String,
        today: String = Day.today,
        store: Store,
        previous: CoachIntent? = nil,
        enabledGroups: Set<CoachShareGroup>? = nil,
        allowDiet: Bool = FeatureFlags.diet,
        prepPlan: PrepPlan? = nil,
        builtinFoods: [BuiltinFood]? = nil
    ) -> CoachIntent {
        let userExercises = Array(Set(store.workouts.flatMap { $0.exercises.map(\.name) }))
        let userFoodNames = store.foods.map(\.name)
        let builtins: [BuiltinFood]
        if let injected = builtinFoods {
            builtins = injected
        } else {
            FoodDatabase.shared.loadCacheIfNeeded()
            builtins = FoodDatabase.shared.items
        }
        let plan = prepPlan ?? PrepStore.shared.plan
        let groups = enabledGroups ?? CoachPrivacy.enabledGroups()

        return detectPure(
            text,
            today: today,
            userExercises: userExercises,
            userFoodNames: userFoodNames,
            builtinFoods: builtins,
            prepPlan: plan,
            previous: previous,
            enabledGroups: groups,
            allowDiet: allowDiet
        )
    }

    /// 无 UI/Store 依赖的纯函数版本，便于离线单元测试与复用
    static func detectPure(
        _ rawText: String,
        today: String,
        userExercises: [String] = [],
        userFoodNames: [String] = [],
        builtinFoods: [BuiltinFood] = [],
        prepPlan: PrepPlan = PrepPlan(days: [], next: 0),
        previous: CoachIntent? = nil,
        enabledGroups: Set<CoachShareGroup> = Set(CoachShareGroup.allCases),
        allowDiet: Bool = true
    ) -> CoachIntent {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()

        // 1) 时间与日期范围
        let (parsedRange, isTomorrowOrNext) = parseDateRange(text, lower: lower, today: today)

        // 2) 食物（先识食物，避免「鸡腿」「火腿」误识别成身体部位「腿」）
        let foods = detectFoods(text, lower: lower, userFoodNames: userFoodNames, builtinFoods: builtinFoods)

        // 3) 动作（动作库 + coach-synonyms.json + 口语/错别字/英文简称表 + 用户历史动作）
        let exercises = detectExercises(text, lower: lower, userExercises: userExercises)

        // 4) 部位（胸 / 背 / 腿 / 肩 / 手臂 / 腹肌）
        let bodyParts = detectBodyParts(text, lower: lower, matchedFoods: foods)

        // 5) 意图类型（可多选）
        var kinds = detectKinds(
            text,
            lower: lower,
            dateRange: parsedRange,
            exercises: exercises,
            bodyParts: bodyParts,
            foods: foods,
            isTomorrowOrNext: isTomorrowOrNext
        )

        // 6) 多轮延续（「那深蹲呢」「刚才那个」「这周呢」等）
        var finalRange = parsedRange
        var finalExercises = exercises
        var finalBodyParts = bodyParts
        var finalFoods = foods
        var finalTomorrowOrNext = isTomorrowOrNext
        var carried = false

        if let prev = previous, shouldCarryOver(text: text, lower: lower, parsedRange: parsedRange, exercises: exercises, bodyParts: bodyParts, foods: foods, kinds: kinds) {
            if finalRange == nil, let prevRange = prev.dateRange {
                finalRange = prevRange
                finalTomorrowOrNext = finalTomorrowOrNext || prev.isTomorrowOrNextWeek
                carried = true
            }
            if finalExercises.isEmpty && finalBodyParts.isEmpty {
                if !prev.exercises.isEmpty {
                    finalExercises = prev.exercises
                    carried = true
                }
                if !prev.bodyParts.isEmpty {
                    finalBodyParts = prev.bodyParts
                    carried = true
                }
            }
            if finalFoods.isEmpty && finalExercises.isEmpty && finalBodyParts.isEmpty && !prev.foods.isEmpty {
                finalFoods = prev.foods
                carried = true
            }
            if kinds == [.chat] || kinds.isEmpty {
                let carriedKinds = prev.kinds.subtracting([.chat])
                if !carriedKinds.isEmpty {
                    kinds = carriedKinds
                    carried = true
                }
            } else if carried && kinds == [.recall] && prev.kinds.contains(.progress) {
                kinds.insert(.progress)
            }
        }

        if kinds.isEmpty {
            kinds = [.chat]
        }

        // 7) 复杂度（recall / progress / plan / 多动作 / 长时间范围 → 复杂，打开 DeepSeek 思考）
        let longRange = (finalRange?.spanDays ?? 0) >= 14
        let isComplex = kinds.contains(.recall)
            || kinds.contains(.progress)
            || kinds.contains(.plan)
            || finalExercises.count >= 2
            || longRange

        // 8) 预查规划（最多 3 个，受分享权限开关限制）
        let queries = planQueries(
            today: today,
            dateRange: finalRange,
            exercises: finalExercises,
            bodyParts: finalBodyParts,
            foods: finalFoods,
            kinds: kinds,
            isTomorrowOrNextWeek: finalTomorrowOrNext,
            prepPlan: prepPlan,
            enabledGroups: enabledGroups,
            allowDiet: allowDiet
        )

        return CoachIntent(
            dateRange: finalRange,
            exercises: finalExercises,
            bodyParts: finalBodyParts,
            foods: finalFoods,
            kinds: kinds,
            isComplex: isComplex,
            queries: queries,
            isTomorrowOrNextWeek: finalTomorrowOrNext,
            carriedOverFromPrevious: carried
        )
    }

    // MARK: - 自动预查执行器（生成隐藏数据块 + 状态提示）

    @MainActor
    static func runPreQueries(
        for intent: CoachIntent,
        store: Store,
        today: String = Day.today,
        enabledGroups: Set<CoachShareGroup>? = nil,
        allowDiet: Bool = FeatureFlags.diet,
        prepPlan: PrepPlan? = nil,
        builtinFoods: [BuiltinFood]? = nil,
        isChinese: Bool = AppLang.isChinese,
        onStatus: (@MainActor (String) -> Void)? = nil
    ) -> (hiddenMessage: String?, executed: [CoachQuery]) {
        guard !intent.queries.isEmpty else { return (nil, []) }
        let batch = Array(intent.queries.prefix(CoachQuery.maxQueriesPerTurn))
        var sections: [String] = []
        var executed: [CoachQuery] = []

        for q in batch {
            onStatus?(q.statusText(isChinese: isChinese))
            let raw = CoachQuery.run(
                q,
                store: store,
                today: today,
                enabledGroups: enabledGroups,
                allowDiet: allowDiet,
                prepPlan: prepPlan,
                builtinFoods: builtinFoods,
                isChinese: isChinese
            )
            let formatted = normalizeEmptyResult(raw, query: q, isChinese: isChinese)
            sections.append(formatted)
            executed.append(q)
        }

        guard !sections.isEmpty else { return (nil, []) }
        let header = isChinese
            ? "【App 已经帮你查好的数据，用户看不到】"
            : "[Data pre-fetched by App, hidden from user]"
        return (header + "\n" + sections.joined(separator: "\n\n"), executed)
    }

    private static func normalizeEmptyResult(_ raw: String, query: CoachQuery, isChinese: Bool) -> String {
        let lower = raw.lowercased()
        let isEmptyHit = raw.contains("还没有") || raw.contains("没有饮食记录") || raw.contains("没有训练记录")
            || raw.contains("没有「") || raw.contains("没查到") || raw.contains("未找到")
            || lower.contains("no logs") || lower.contains("no diet logs") || lower.contains("no historical logs")
            || lower.contains("no workouts logged") || lower.contains("no matching food")
        guard isEmptyHit else { return raw }

        let target: String
        switch query {
        case .exerciseHistory(let ex, _, _):
            target = ex
        case .workoutLog(_, _, let ex):
            target = ex ?? (isChinese ? "该时间段训练" : "workouts in that range")
        case .dietLog(let from, let to), .dietStats(let from, let to):
            target = isChinese ? "\(from) 到 \(to) 的饮食" : "diet logs (\(from) to \(to))"
        case .foodSearch(let q, _):
            target = isChinese ? "食物「\(q)」" : "food '\(q)'"
        case .foodFrequent:
            target = isChinese ? "常吃食物" : "frequent foods"
        case .dietPlan(let day):
            target = isChinese ? "\(day) 的饮食计划" : "meal plan for \(day)"
        case .template:
            target = isChinese ? "训练模板" : "workout template"
        }

        if isChinese {
            if raw.contains("没有找到") { return raw }
            return "没有找到 \(target) 的记录（\(raw)）。请如实告知用户，不要编造数据。"
        } else {
            return "No records found for \(target) (\(raw)). Tell the user honestly and do not fabricate numbers."
        }
    }

    // MARK: - 1. 时间解析（纯函数，支持跨月/跨年/星期/口语数字/上次）

    private static func parseDateRange(_ text: String, lower: String, today: String) -> (CoachDateRange?, Bool) {
        let dc = CoachDateContext.makeFromDay(today)
        let todayParts = today.split(separator: "-").compactMap { Int($0) }
        let curYear = todayParts.count >= 1 ? todayParts[0] : 2026
        let curMonth = todayParts.count >= 2 ? todayParts[1] : 1
        let curDay = todayParts.count >= 3 ? todayParts[2] : 1

        // A) 明确日期区间：「12月1号到12月15号」「12/1-12/15」
        if let rangeHit = parseExplicitRange(text, curYear: curYear, today: today) {
            return (rangeHit, false)
        }

        // B) 完整日期 YYYY-MM-DD / YYYY年M月D日(号)
        if let fullDate = firstMatch(text, pattern: #"(20\d{2})\s*[-/年]\s*(\d{1,2})\s*[-/月]\s*(\d{1,2})\s*[日号]?"#),
           fullDate.count == 4,
           let y = Int(fullDate[1]), let m = Int(fullDate[2]), let d = Int(fullDate[3]),
           isValidCalendarDate(y: y, m: m, d: d) {
            let ymd = String(format: "%04d-%02d-%02d", y, m, d)
            return (CoachDateRange(from: ymd, to: ymd, label: ymd), ymd > today)
        }

        // C) 「去年 M 月 D 号」或「M 月 D 号/日」或「M/D」
        if let md = firstMatch(text, pattern: #"(去年)?\s*(\d{1,2})\s*[月/]\s*(\d{1,2})\s*[日号]?"#),
           md.count == 4,
           let m = Int(md[2]), let d = Int(md[3]),
           m >= 1 && m <= 12 && d >= 1 && d <= 31 {
            let explicitLastYear = !md[1].isEmpty
            var y = explicitLastYear ? (curYear - 1) : curYear
            if !explicitLastYear {
                let candidate = String(format: "%04d-%02d-%02d", y, m, d)
                // 未写年份且该月日在今天之后超过 7 天，且不是「计划」场景 → 自动回退到去年（解决跨年如 1 月问 12 月）
                if candidate > CoachDateContext.addDays(today, 7) {
                    y -= 1
                }
            }
            if isValidCalendarDate(y: y, m: m, d: d) {
                let ymd = String(format: "%04d-%02d-%02d", y, m, d)
                return (CoachDateRange(from: ymd, to: ymd, label: md[0]), ymd > today)
            }
        }

        // D) 滚动 N 天 / 周 / 个月（支持口语数字：俩月、两周、半个月、3天、半年、一年）
        if lower.contains("半年") || lower.contains("6 months") || lower.contains("six months") {
            let from = CoachDateContext.addDays(today, -179)
            return (CoachDateRange(from: from, to: today, label: "近半年"), false)
        }
        if lower.contains("半个月") || lower.contains("半月") {
            let from = CoachDateContext.addDays(today, -14)
            return (CoachDateRange(from: from, to: today, label: "近半个月"), false)
        }
        if lower.contains("近一年") || lower.contains("最近一年") || lower.contains("过去一年") || lower.contains("这一年") || lower.contains("past year") {
            let from = CoachDateContext.addDays(today, -364)
            return (CoachDateRange(from: from, to: today, label: "近一年"), false)
        }
        if let nMatch = firstMatch(text, pattern: #"(?:最近|近|过去|这|前)?([0-9]+|[一二两俩三四五六七八九十]+)\s*(?:个)?(天|日|周|星期|礼拜|月)(?!计划|分化|训练)"#),
           nMatch.count == 3,
           let n = parseChineseOrArabicInt(nMatch[1]), n > 0 {
            let full = nMatch[0]
            let unit = nMatch[2]
            let hasPastPrefix = full.hasPrefix("最近") || full.hasPrefix("近")
                || full.hasPrefix("过去") || full.hasPrefix("这") || full.hasPrefix("前")
            let hasFutureCue = lower.contains("下周") || lower.contains("明天") || lower.contains("后天")
            let daysBack: Int
            if hasFutureCue && !hasPastPrefix {
                daysBack = -1
            } else if unit == "天" || unit == "日" {
                daysBack = min(365, n) - 1
            } else if unit == "周" || unit == "星期" || unit == "礼拜" {
                daysBack = min(52, n) * 7 - 1
            } else {
                // 避免把「12月」误当成「12个月」：只有带前缀或带「个」或口语「俩/两」才按月跨度算
                let hasRangeHint = full.contains("个") || hasPastPrefix
                    || nMatch[1] == "俩" || nMatch[1] == "两"
                if !hasRangeHint {
                    daysBack = -1
                } else {
                    daysBack = min(24, n) * 30 - 1
                }
            }
            if daysBack >= 0 {
                let from = CoachDateContext.addDays(today, -daysBack)
                return (CoachDateRange(from: from, to: today, label: nMatch[0]), false)
            }
        }

        // E) 相对星期：「上周三」「这周二」「下周一」「周三」「礼拜五」
        if let wdHit = parseWeekdayMention(text, dc: dc) {
            return wdHit
        }

        // F) 相对天/周/月/年
        if lower.contains("大前天") {
            let d = CoachDateContext.addDays(today, -3)
            return (CoachDateRange(from: d, to: d, label: "大前天"), false)
        }
        if lower.contains("前天") {
            let d = CoachDateContext.addDays(today, -2)
            return (CoachDateRange(from: d, to: d, label: "前天"), false)
        }
        if lower.contains("昨天") || lower.contains("昨日") || lower.contains("昨儿") || lower.contains("yesterday") {
            return (CoachDateRange(from: dc.yesterday, to: dc.yesterday, label: "昨天"), false)
        }
        if lower.contains("明天") || lower.contains("明日") || lower.contains("明儿") || lower.contains("tomorrow") {
            return (CoachDateRange(from: dc.tomorrow, to: dc.tomorrow, label: "明天"), true)
        }
        if lower.contains("后天") {
            let d = CoachDateContext.addDays(today, 2)
            return (CoachDateRange(from: d, to: d, label: "后天"), true)
        }
        if lower.contains("上上周") || lower.contains("前一周") {
            let from = CoachDateContext.addDays(dc.lastWeekStart, -7)
            let to = CoachDateContext.addDays(dc.lastWeekEnd, -7)
            return (CoachDateRange(from: from, to: to, label: "上上周"), false)
        }
        if lower.contains("上周") || lower.contains("上星期") || lower.contains("上礼拜") || lower.contains("last week") {
            return (CoachDateRange(from: dc.lastWeekStart, to: dc.lastWeekEnd, label: "上周"), false)
        }
        if lower.contains("下周") || lower.contains("下星期") || lower.contains("下礼拜") || lower.contains("next week") {
            let from = CoachDateContext.addDays(dc.thisWeekStart, 7)
            let to = CoachDateContext.addDays(dc.thisWeekEnd, 7)
            return (CoachDateRange(from: from, to: to, label: "下周"), true)
        }
        if lower.contains("这周") || lower.contains("本周") || lower.contains("这一周") || lower.contains("这礼拜") || lower.contains("this week") {
            return (CoachDateRange(from: dc.thisWeekStart, to: dc.thisWeekEnd, label: "本周"), false)
        }
        if lower.contains("上个月") || lower.contains("上月") || lower.contains("last month") {
            return (CoachDateRange(from: dc.lastMonthStart, to: dc.lastMonthEnd, label: "上个月"), false)
        }
        if lower.contains("这个月") || lower.contains("本月") || lower.contains("这月") || lower.contains("this month") {
            return (CoachDateRange(from: dc.thisMonthStart, to: today, label: "本月"), false)
        }

        // G) 「去年12月」或单独「11月」「11月份」
        if let monMatch = firstMatch(text, pattern: #"(去年)?\s*(\d{1,2})\s*月份?"#),
           monMatch.count == 3,
           let m = Int(monMatch[2]), m >= 1 && m <= 12 {
            let explicitLastYear = !monMatch[1].isEmpty
            var y = explicitLastYear ? (curYear - 1) : curYear
            if !explicitLastYear && m > curMonth {
                y -= 1
            }
            let start = String(format: "%04d-%02d-01", y, m)
            let nextY = (m == 12) ? (y + 1) : y
            let nextM = (m == 12) ? 1 : (m + 1)
            let end = CoachDateContext.addDays(String(format: "%04d-%02d-01", nextY, nextM), -1)
            return (CoachDateRange(from: start, to: min(end, today), label: monMatch[0]), false)
        }

        // H) 单独「X号 / X日」（如「3号吃了啥」「3 号」）
        if let dayOnly = firstMatch(text, pattern: #"(?<![0-9月/-])(\d{1,2})\s*[号日]"#),
           dayOnly.count == 2,
           let d = Int(dayOnly[1]), d >= 1 && d <= 31 {
            var y = curYear
            var m = curMonth
            if d > curDay {
                m -= 1
                if m == 0 { m = 12; y -= 1 }
            }
            if isValidCalendarDate(y: y, m: m, d: d) {
                let ymd = String(format: "%04d-%02d-%02d", y, m, d)
                return (CoachDateRange(from: ymd, to: ymd, label: dayOnly[0]), false)
            }
        }

        // I) 今天 / 最近 / 上次 / 去年 / 今年
        if lower.contains("今天") || lower.contains("今日") || lower.contains("今儿") || lower.contains("today") {
            return (CoachDateRange(from: today, to: today, label: "今天"), false)
        }
        if lower.contains("上次") || lower.contains("上回") || lower.contains("前一次") || lower.contains("last time") {
            let from = CoachDateContext.addDays(today, -89)
            return (CoachDateRange(from: from, to: today, label: "上次", isLastSession: true), false)
        }
        if lower.contains("去年") {
            let y = curYear - 1
            return (CoachDateRange(from: "\(y)-01-01", to: "\(y)-12-31", label: "去年"), false)
        }
        if lower.contains("今年") {
            return (CoachDateRange(from: "\(curYear)-01-01", to: today, label: "今年"), false)
        }
        if lower.contains("最近") || lower.contains("这段时间") || lower.contains("近期") || lower.contains("lately") || lower.contains("recently") {
            let from = CoachDateContext.addDays(today, -29)
            return (CoachDateRange(from: from, to: today, label: "最近"), false)
        }

        return (nil, false)
    }

    private static func parseExplicitRange(_ text: String, curYear: Int, today: String) -> CoachDateRange? {
        guard let m = firstMatch(text, pattern: #"(\d{1,2})\s*[月/]\s*(\d{1,2})\s*[日号]?\s*(?:到|至|-|~|—)\s*(\d{1,2})\s*[月/]\s*(\d{1,2})\s*[日号]?"#),
              m.count == 5,
              let m1 = Int(m[1]), let d1 = Int(m[2]), let m2 = Int(m[3]), let d2 = Int(m[4]),
              m1 >= 1 && m1 <= 12 && m2 >= 1 && m2 <= 12 else {
            return nil
        }
        var y1 = curYear
        var y2 = curYear
        if m1 > m2 {
            // 跨年区间，如「12月25号到1月3号」
            y1 = curYear - 1
        } else {
            let cand2 = String(format: "%04d-%02d-%02d", y2, m2, d2)
            if cand2 > CoachDateContext.addDays(today, 7) {
                y1 -= 1; y2 -= 1
            }
        }
        guard isValidCalendarDate(y: y1, m: m1, d: d1), isValidCalendarDate(y: y2, m: m2, d: d2) else { return nil }
        let f = String(format: "%04d-%02d-%02d", y1, m1, d1)
        let t = String(format: "%04d-%02d-%02d", y2, m2, d2)
        return CoachDateRange(from: min(f, t), to: max(f, t), label: m[0])
    }

    private static func parseWeekdayMention(_ text: String, dc: CoachDateContext) -> (CoachDateRange, Bool)? {
        guard let m = firstMatch(text, pattern: #"(上|这|本|下)?(?:周|星期|礼拜)([一二三四五六日天1-7])(?!天|次|个|组)"#),
              m.count == 3 else { return nil }
        let prefix = m[1]
        let dayChar = m[2]
        let wdMap: [String: Int] = [
            "一": 0, "1": 0,
            "二": 1, "2": 1,
            "三": 2, "3": 2,
            "四": 3, "4": 3,
            "五": 4, "5": 4,
            "六": 5, "6": 5,
            "日": 6, "天": 6, "7": 6,
        ]
        guard let targetWd = wdMap[dayChar] else { return nil }
        let ymd: String
        var future = false
        switch prefix {
        case "上":
            ymd = CoachDateContext.addDays(dc.lastWeekStart, targetWd)
        case "下":
            ymd = CoachDateContext.addDays(dc.thisWeekStart, 7 + targetWd)
            future = true
        case "这", "本":
            ymd = CoachDateContext.addDays(dc.thisWeekStart, targetWd)
            future = targetWd > dc.weekdayIndex
        default:
            // 单独「周三」：若本周周三已过或是今天则取本周，否则取上周（历史回查默认往前找）
            if targetWd <= dc.weekdayIndex {
                ymd = CoachDateContext.addDays(dc.thisWeekStart, targetWd)
            } else {
                ymd = CoachDateContext.addDays(dc.lastWeekStart, targetWd)
            }
        }
        return (CoachDateRange(from: ymd, to: ymd, label: m[0]), future)
    }

    // MARK: - 2. 动作匹配（动作库 + coach-synonyms.json + 口语/错别字/英文简称表）

    /// 按动作库实际标准名映射口语别名、错别字与英文简称
    static let colloquialExerciseAliases: [(alias: String, canonical: String)] = [
        // 胸
        ("平板杠铃卧推", "卧推"), ("杠铃平板卧推", "卧推"), ("平板卧推", "卧推"), ("杠铃卧推", "卧推"),
        ("上斜杠铃卧推", "上斜卧推"), ("上斜哑铃卧推", "上斜卧推"), ("上斜卧推", "上斜卧推"), ("上斜推胸", "上斜卧推"),
        ("哑铃卧推", "哑铃卧推"), ("哑铃平推", "哑铃卧推"), ("db bench", "哑铃卧推"),
        ("窄距卧推", "窄距卧推"), ("窄握卧推", "窄距卧推"), ("close grip bench", "窄距卧推"),
        ("卧推", "卧推"), ("握推", "卧推"), ("我推", "卧推"), ("bench press", "卧推"), ("incline bench", "上斜卧推"), ("bench", "卧推"), ("bp", "卧推"),
        ("蝴蝶机夹胸", "蝴蝶机夹胸"), ("蝴蝶机", "蝴蝶机夹胸"), ("夹胸", "蝴蝶机夹胸"), ("pec deck", "蝴蝶机夹胸"),
        ("双杠臂屈伸", "双杠臂屈伸"), ("双杠", "双杠臂屈伸"), ("臂屈伸", "双杠臂屈伸"), ("dips", "双杠臂屈伸"), ("dip", "双杠臂屈伸"),
        ("绳索夹胸", "绳索夹胸"), ("龙门架夹胸", "绳索夹胸"), ("cable fly", "绳索夹胸"),
        ("俯卧撑", "俯卧撑"), ("push-up", "俯卧撑"), ("push up", "俯卧撑"), ("pushup", "俯卧撑"),
        // 腿
        ("保加利亚分腿蹲", "保加利亚分腿蹲"), ("保加利亚蹲", "保加利亚分腿蹲"), ("分腿蹲", "保加利亚分腿蹲"), ("bulgarian split squat", "保加利亚分腿蹲"), ("bulgarian", "保加利亚分腿蹲"),
        ("杠铃深蹲", "深蹲"), ("颈后深蹲", "深蹲"), ("深蹲", "深蹲"), ("深屯", "深蹲"), ("深顿", "深蹲"), ("squat", "深蹲"), ("sq", "深蹲"),
        ("倒蹬", "腿举"), ("哈克腿举", "腿举"), ("腿举", "腿举"), ("leg press", "腿举"),
        ("罗马尼亚硬拉", "罗马尼亚硬拉"), ("直腿硬拉", "罗马尼亚硬拉"), ("romanian deadlift", "罗马尼亚硬拉"), ("rdl", "罗马尼亚硬拉"),
        ("传统硬拉", "硬拉"), ("杠铃硬拉", "硬拉"), ("硬拉", "硬拉"), ("硬啦", "硬拉"), ("deadlift", "硬拉"), ("dl", "硬拉"),
        ("臀推", "臀推"), ("臀冲", "臀推"), ("hip thrust", "臀推"),
        ("坐姿腿弯举", "腿弯举"), ("俯卧腿弯举", "腿弯举"), ("腿弯举", "腿弯举"), ("leg curl", "腿弯举"),
        ("坐姿腿屈伸", "腿屈伸"), ("腿屈伸", "腿屈伸"), ("leg extension", "腿屈伸"),
        ("站姿提踵", "提踵"), ("坐姿提踵", "提踵"), ("提踵", "提踵"), ("calf raise", "提踵"),
        // 背
        ("引体向上", "引体向上"), ("引体", "引体向上"), ("拉单杠", "引体向上"), ("pull-up", "引体向上"), ("pull up", "引体向上"), ("pullup", "引体向上"), ("chin up", "引体向上"),
        ("高位下拉", "高位下拉"), ("单臂下拉", "单臂下拉"), ("下拉", "高位下拉"), ("lat pulldown", "高位下拉"), ("pulldown", "高位下拉"),
        ("单臂哑铃划船", "单臂哑铃划船"), ("单臂划船", "单臂哑铃划船"), ("哑铃划船", "单臂哑铃划船"), ("db row", "单臂哑铃划船"),
        ("杠铃划船", "杠铃划船"), ("俯身划船", "杠铃划船"), ("barbell row", "杠铃划船"),
        ("坐姿划船", "坐姿划船"), ("绳索划船", "坐姿划船"), ("seated row", "坐姿划船"), ("cable row", "坐姿划船"),
        ("t杠划船", "T杠划船"), ("t杠", "T杠划船"), ("t-bar row", "T杠划船"),
        ("划船", "杠铃划船"),
        // 肩
        ("哑铃推举", "哑铃推举"), ("坐姿哑铃推举", "哑铃推举"), ("哑铃肩推", "哑铃推举"),
        ("杠铃推举", "推举"), ("站姿推举", "推举"), ("肩推", "推举"), ("推举", "推举"), ("overhead press", "推举"), ("ohp", "推举"),
        ("哑铃侧平举", "侧平举"), ("侧平举", "侧平举"), ("lateral raise", "侧平举"),
        ("绳索面拉", "面拉"), ("面拉", "面拉"), ("face pull", "面拉"),
        ("反向飞鸟", "反向飞鸟"), ("后束飞鸟", "反向飞鸟"), ("reverse fly", "反向飞鸟"),
        ("前平举", "前平举"), ("front raise", "前平举"),
        // 手臂
        ("锤式弯举", "锤式弯举"), ("hammer curl", "锤式弯举"),
        ("二头弯举", "二头弯举"), ("哑铃弯举", "二头弯举"), ("杠铃弯举", "二头弯举"), ("弯举", "二头弯举"), ("bicep curl", "二头弯举"), ("curl", "二头弯举"),
        ("三头下压", "三头下压"), ("绳索下压", "三头下压"), ("下压", "三头下压"), ("triceps pushdown", "三头下压"), ("pushdown", "三头下压"),
        ("过头臂屈伸", "过头臂屈伸"), ("颈后臂屈伸", "过头臂屈伸"),
        // 腹肌
        ("绳索卷腹", "绳索卷腹"), ("卷腹", "卷腹"), ("crunch", "卷腹"),
        ("悬垂举腿", "悬垂举腿"), ("平板支撑", "平板支撑"), ("plank", "平板支撑"),
        ("健腹轮", "健腹轮"), ("俄罗斯转体", "俄罗斯转体"),
    ]

    private static let synonymGroups: [[String]] = {
        guard let url = Bundle.main.url(forResource: "coach-synonyms", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = obj["groups"] as? [[String]] else {
            return []
        }
        return groups
    }()

    private static func detectExercises(_ text: String, lower: String, userExercises: [String]) -> [String] {
        // 合并：别名表 + ExerciseLib 标准中英文名 + 用户历史自定义动作名（长词优先，避免「上斜卧推」拆成「卧推」）
        var pairs: [(pattern: String, canonical: String, isASCII: Bool)] = []
        for item in colloquialExerciseAliases {
            let p = item.alias.lowercased()
            pairs.append((p, item.canonical, p.allSatisfy { $0.isASCII }))
        }
        for ex in ExerciseLib.all {
            let zh = ex.name.lowercased()
            let en = ex.enName.lowercased()
            pairs.append((zh, ex.name, false))
            pairs.append((en, ex.name, true))
        }
        for raw in userExercises {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { continue }
            let p = trimmed.lowercased()
            let canonical = ExerciseLib.find(trimmed)?.name ?? trimmed
            pairs.append((p, canonical, p.allSatisfy { $0.isASCII }))
        }
        // 也利用 coach-synonyms.json 中含动作的同义词组（如「小腿/提踵」）
        for group in synonymGroups {
            if let canonical = group.compactMap({ ExerciseLib.find($0)?.name }).first {
                for term in group where term.count >= 2 {
                    let p = term.lowercased()
                    pairs.append((p, canonical, p.allSatisfy { $0.isASCII }))
                }
            }
        }

        // 长词优先排序
        pairs.sort { $0.pattern.count > $1.pattern.count }

        var matched: [String] = []
        var consumedRanges: [Range<String.Index>] = []

        for entry in pairs {
            guard let range = findMatchRange(in: lower, needle: entry.pattern, wordBoundaryASCII: entry.isASCII) else {
                continue
            }
            if consumedRanges.contains(where: { $0.overlaps(range) }) {
                continue
            }
            consumedRanges.append(range)
            if !matched.contains(entry.canonical) {
                matched.append(entry.canonical)
            }
        }
        return matched
    }

    // MARK: - 3. 部位识别

    private static func detectBodyParts(_ text: String, lower: String, matchedFoods: [String]) -> [String] {
        // 剔除含「腿/胸」的食物词，防止「鸡胸肉」「鸡腿」「火腿」误识别为训练部位
        var cleaned = lower
        for foodWord in ["鸡胸肉", "鸡胸", "鸡腿肉", "鸡腿", "鸭腿", "火腿", "猪蹄", "牛腩", "羊腿"] + matchedFoods.map({ $0.lowercased() }) {
            cleaned = cleaned.replacingOccurrences(of: foodWord, with: " ")
        }

        let partRules: [(part: String, tokens: [String])] = [
            ("胸", ["胸肌", "练胸", "胸日", "胸", "chest"]),
            ("背", ["背部", "背阔", "练背", "背日", "背", "back"]),
            ("腿", ["练腿", "腿日", "下肢", "股四", "腘绳", "臀腿", "腿", "legs", "leg"]),
            ("肩", ["三角肌", "练肩", "肩日", "肩膀", "肩", "shoulders", "shoulder"]),
            ("手臂", ["手臂", "胳膊", "二头", "三头", "小臂", "练手", "arms", "arm"]),
            ("腹肌", ["腹肌", "练腹", "腹日", "核心", "abs", "core"]),
        ]

        var out: [String] = []
        for rule in partRules {
            let hit = rule.tokens.contains { tok in
                let isASCII = tok.allSatisfy { $0.isASCII }
                return findMatchRange(in: cleaned, needle: tok, wordBoundaryASCII: isASCII) != nil
            }
            if hit && !out.contains(rule.part) {
                out.append(rule.part)
            }
        }
        return out
    }

    // MARK: - 4. 食物匹配

    private static let fallbackCommonFoods: [String] = [
        "鸡胸肉", "牛肉面", "水煮蛋", "全麦面包", "无乳糖蛋白粉", "乳清蛋白粉", "蛋白粉",
        "三文鱼", "鸡腿肉", "西兰花", "牛油果", "金枪鱼", "鸡蛋", "鸡腿", "牛肉", "牛排",
        "米饭", "糙米", "燕麦", "红薯", "香蕉", "牛奶", "酸奶", "豆腐", "豆浆",
        "拿铁", "美式", "咖啡", "沙拉", "意面", "馒头", "包子", "饺子", "虾仁",
        "面条", "拌面", "拉面", "汉堡", "薯条", "烤鸡", "鸡肉", "猪肉", "鱼肉",
    ]

    private static func detectFoods(
        _ text: String,
        lower: String,
        userFoodNames: [String],
        builtinFoods: [BuiltinFood]
    ) -> [String] {
        var candidates: [(needle: String, display: String)] = []
        for name in userFoodNames where name.count >= 2 {
            candidates.append((name.lowercased(), name))
        }
        for f in builtinFoods {
            if f.name.count >= 2 {
                candidates.append((f.name.lowercased(), f.name))
            }
            for al in (f.alias ?? []) where al.count >= 2 {
                candidates.append((al.lowercased(), f.name))
            }
        }
        for f in fallbackCommonFoods {
            candidates.append((f.lowercased(), f))
        }
        candidates.sort { $0.needle.count > $1.needle.count }

        var matched: [String] = []
        var consumed: [Range<String.Index>] = []
        for item in candidates {
            let isASCII = item.needle.allSatisfy { $0.isASCII }
            guard let r = findMatchRange(in: lower, needle: item.needle, wordBoundaryASCII: isASCII) else {
                continue
            }
            if consumed.contains(where: { $0.overlaps(r) }) { continue }
            consumed.append(r)
            if !matched.contains(item.display) {
                matched.append(item.display)
            }
            if matched.count >= 4 { break }
        }
        return matched
    }

    // MARK: - 5. 意图类型识别

    private static func detectKinds(
        _ text: String,
        lower: String,
        dateRange: CoachDateRange?,
        exercises: [String],
        bodyParts: [String],
        foods: [String],
        isTomorrowOrNext: Bool
    ) -> Set<CoachIntentKind> {
        var kinds = Set<CoachIntentKind>()

        let isQuestion = text.contains("?") || text.contains("？")
            || containsAny(lower, ["吗", "没", "咋", "怎么", "什么", "啥", "多少", "几", "哪", "是不是", "够不够", "能不能", "还能", "行不行", "如何", "为何", "为什么"])

        // advice（疼、动作要领、怎么练、替代）
        if containsAny(lower, ["疼", "痛", "不舒服", "弹响", "拉伤", "伤", "受伤", "酸痛", "怎么练", "咋练", "要领", "姿势", "标准", "替代", "还能蹲", "还能推", "还能拉", "握距", "站距", "发力", "借力", "肩峰", "半月板", "腰椎", "膝盖", "手腕", "为什么"]) {
            kinds.insert(.advice)
        }

        // plan（帮我排、计划、明天练啥、下周、模板、容量审计）
        if containsAny(lower, ["帮我排", "排一下", "排个", "排计划", "训练计划", "下周计划", "模板", "明天练", "后天练", "下周练", "练啥", "练什么", "怎么安排", "咋安排", "安排一下", "分化", "加一天", "改模板", "加一节", "每周几组", "容量够", "审计"])
            || (isTomorrowOrNext && (!bodyParts.isEmpty || containsAny(lower, ["练", "吃", "餐", "计划"]))) {
            kinds.insert(.plan)
        }

        // progress（进步、涨没涨、平台、多重了、最近怎么样）
        if containsAny(lower, ["进步", "涨没涨", "涨了", "有涨", "不涨", "咋还不涨", "怎么不涨", "卡住", "卡在", "平台", "瓶颈", "多重", "多少kg", "多少公斤", "1rm", "走势", "趋势", "变化", "最近怎么样", "最近咋样", "强了没", "提升", "退步", "掉了", "进步图"]) {
            kinds.insert(.progress)
        }

        // diet（蛋白、热量、吃够没、饮食、吃了啥、食物营养）
        if containsAny(lower, ["蛋白", "热量", "卡路里", "大卡", "碳水", "脂肪", "吃够", "够不够", "缺多少", "饮食", "吃了啥", "吃了什么", "具体吃", "都吃了", "吃得咋样", "吃得怎么样", "吃的咋样", "吃的怎么样", "营养", "kcal", "食谱", "热卡", "减脂期吃", "增肌期吃"])
            || (!foods.isEmpty && !containsAny(lower, ["练", "深蹲", "卧推", "硬拉"])) {
            kinds.insert(.diet)
        }

        // log（陈述式记录：刚吃了/吃了什么量/刚练了组数重量/称了体重）
        let hasQuantityOrSetPattern = firstMatch(text, pattern: #"(\d+(?:\.\d+)?\s*(?:kg|公斤|磅|lb|g|克|碗|个|勺|杯|根|块|片|斤|ml|毫升|组|次)|[一二两三四五六七八九十半]\s*(?:碗|个|勺|杯|根|块|片|组|顿))"#) != nil
        let hasLogVerb = containsAny(lower, ["刚吃", "刚才吃", "刚练", "刚才练", "帮我记", "记一下", "记一笔", "记录一下", "称了", "刚称", "体重是", "体重到"])
            || (!isQuestion && containsAny(lower, ["吃了", "喝了", "练了", "推了", "蹲了", "拉了", "做了", "中午", "早饭", "早餐", "午饭", "午餐", "晚饭", "晚餐", "加餐"]) && (hasQuantityOrSetPattern || !foods.isEmpty || !exercises.isEmpty))
        if hasLogVerb && !kinds.contains(.plan) {
            kinds.insert(.log)
            if !foods.isEmpty || containsAny(lower, ["吃", "喝", "碗", "蛋", "面", "饭", "早饭", "午饭", "晚饭", "中午", "加餐"]) {
                kinds.insert(.diet)
            }
        }

        // recall（问过去练了/吃了什么、几次、上次、翻记录）
        let hasRecallCue = containsAny(lower, ["几次", "练了几", "练了啥", "练了什么", "吃了啥", "吃了什么", "具体吃", "具体练", "上次", "上回", "以前", "记录", "翻一下", "查一下", "看看我", "多少次", "都练了", "都吃了", "吃够了吗", "练够了吗", "平均吃", "日均"])
        if hasRecallCue {
            kinds.insert(.recall)
        } else if dateRange != nil && !isTomorrowOrNext && !kinds.contains(.log) && !kinds.contains(.plan) {
            // 有过去时间范围 + 动作/部位/饮食 → 默认带 recall
            if !exercises.isEmpty || !bodyParts.isEmpty || kinds.contains(.diet) || containsAny(lower, ["练", "吃", "重量", "组"]) {
                kinds.insert(.recall)
            }
        }

        // 有具体动作/部位 + 问「怎么样/咋样/表现」→ 归入 progress
        if (!exercises.isEmpty || !bodyParts.isEmpty) && containsAny(lower, ["怎么样", "咋样", "行不行", "表现", "水平", "情况"]) {
            kinds.insert(.progress)
        }

        if kinds.isEmpty {
            kinds.insert(.chat)
        }
        return kinds
    }

    // MARK: - 6. 多轮延续判断

    private static func shouldCarryOver(
        text: String,
        lower: String,
        parsedRange: CoachDateRange?,
        exercises: [String],
        bodyParts: [String],
        foods: [String],
        kinds: Set<CoachIntentKind>
    ) -> Bool {
        if containsAny(lower, ["刚才那个", "刚才那", "那个呢", "这个呢", "它呢", "那它", "刚才", "同上", "也看看", "再看看", "也查", "换个"]) {
            return true
        }
        // 「那深蹲呢」「那上周呢」「那背呢」「深蹲呢」「这周呢」
        if (lower.hasPrefix("那") || lower.hasSuffix("呢") || lower.contains("呢？") || lower.contains("呢?")) && text.count <= 16 {
            return true
        }
        if containsAny(lower, ["这个", "那个", "它们", "它"]) && (exercises.isEmpty || parsedRange == nil) && text.count <= 20 {
            return true
        }
        // 极短追问且只换了一个维度（例如上一句「卧推最近怎么样」，这一句只说「深蹲」或「上周」）
        if text.count <= 8 && kinds == [.chat] && (!exercises.isEmpty || !bodyParts.isEmpty || parsedRange != nil) {
            return true
        }
        return false
    }

    // MARK: - 7. 预查规划（最多 3 个，受分享开关门控）

    private static func planQueries(
        today: String,
        dateRange: CoachDateRange?,
        exercises: [String],
        bodyParts: [String],
        foods: [String],
        kinds: Set<CoachIntentKind>,
        isTomorrowOrNextWeek: Bool,
        prepPlan: PrepPlan,
        enabledGroups: Set<CoachShareGroup>,
        allowDiet: Bool
    ) -> [CoachQuery] {
        var out: [CoachQuery] = []
        func add(_ q: CoachQuery) {
            guard out.count < CoachQuery.maxQueriesPerTurn else { return }
            if !out.contains(q) {
                out.append(q)
            }
        }

        let canWorkoutLog = enabledGroups.contains(.today)
        let canExerciseHistory = enabledGroups.contains(.today) || enabledGroups.contains(.lifts)
        let canPlan = enabledGroups.contains(.plan)
        let canDiet = allowDiet && enabledGroups.contains(.diet)
        let dc = CoachDateContext.makeFromDay(today)

        // 1) 「明天」「下周」+ 计划 → template + 明天的 diet_plan
        if isTomorrowOrNextWeek && kinds.contains(.plan) {
            if canPlan { add(.template) }
            if canDiet { add(.dietPlan(day: dc.tomorrow)) }
        } else if kinds.contains(.plan) {
            if canPlan { add(.template) }
        }

        // 2) 动作 +（进步 / 时间 / 多重 / 回顾）→ exercise_history
        if canExerciseHistory && !exercises.isEmpty && (kinds.contains(.progress) || kinds.contains(.recall) || dateRange != nil) {
            let fromArg: String? = (dateRange?.isLastSession == true) ? nil : dateRange?.from
            let toArg: String? = (dateRange?.isLastSession == true) ? nil : dateRange?.to
            for ex in exercises {
                add(.exerciseHistory(exercise: ex, from: fromArg, to: toArg))
            }
        }

        // 3) 部位 + 进步（没有具体动作名）→ 模板里这个部位那天的动作 → 每个动作 exercise_history
        if canExerciseHistory && exercises.isEmpty && !bodyParts.isEmpty && kinds.contains(.progress) {
            let matchedExercises = templateExercises(for: bodyParts, in: prepPlan)
            if !matchedExercises.isEmpty {
                let fromArg: String? = (dateRange?.isLastSession == true) ? nil : dateRange?.from
                let toArg: String? = (dateRange?.isLastSession == true) ? nil : dateRange?.to
                for ex in matchedExercises {
                    add(.exerciseHistory(exercise: ex, from: fromArg, to: toArg))
                }
            } else if canPlan {
                add(.template)
            }
        }

        // 4) 时间 + 训练相关 → workout_log（例如「上周练了几次腿」「昨天练了啥」「上周卧推做了几组」）
        let workoutRelated = !exercises.isEmpty || !bodyParts.isEmpty || (kinds.contains(.recall) && !kinds.contains(.diet))
        if canWorkoutLog, let range = dateRange, !isTomorrowOrNextWeek, workoutRelated {
            let needsLog = kinds.contains(.recall) || !bodyParts.isEmpty || range.isLastSession
            if needsLog {
                add(.workoutLog(from: range.from, to: range.to, exercise: exercises.first))
            }
        }

        // 5) 食物名 + 记录 / 营养 → food_search
        if canDiet && !foods.isEmpty && (kinds.contains(.log) || kinds.contains(.diet)) {
            for f in foods {
                add(.foodSearch(query: f, limit: 8))
            }
        }

        // 6) 时间 + 饮食相关（或问今天吃得咋样）→ 范围 ≤ 7 天 diet_log，否则 diet_stats
        if canDiet && kinds.contains(.diet) && !kinds.contains(.log) {
            if let range = dateRange, !isTomorrowOrNextWeek {
                if range.spanDays <= 7 {
                    add(.dietLog(from: range.from, to: range.to))
                } else {
                    add(.dietStats(from: range.from, to: range.to))
                }
            } else if kinds.contains(.recall) {
                add(.dietLog(from: today, to: today))
            }
        }

        return Array(out.prefix(CoachQuery.maxQueriesPerTurn))
    }

    private static func templateExercises(for bodyParts: [String], in plan: PrepPlan) -> [String] {
        var result: [String] = []
        for day in plan.days {
            let dayName = day.name
            let dayHitsPart = bodyParts.contains { part in
                dayName.contains(part) || day.exercises.contains { ex in
                    Parts.of(ex.name) == part || ExerciseLib.find(ex.name)?.part == part
                }
            }
            guard dayHitsPart else { continue }
            for ex in day.exercises {
                let name = ex.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let exPart = Parts.of(name) ?? ExerciseLib.find(name)?.part
                if exPart == nil || bodyParts.contains(exPart!) || dayName.contains(where: { ch in bodyParts.contains(String(ch)) }) {
                    if !result.contains(name) {
                        result.append(name)
                    }
                }
            }
        }
        return result
    }

    // MARK: - 通用匹配与工具

    private static func containsAny(_ lower: String, _ tokens: [String]) -> Bool {
        tokens.contains { lower.contains($0) }
    }

    private static func findMatchRange(in haystack: String, needle: String, wordBoundaryASCII: Bool) -> Range<String.Index>? {
        guard !needle.isEmpty else { return nil }
        var searchStart = haystack.startIndex
        while searchStart < haystack.endIndex,
              let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex) {
            if !wordBoundaryASCII {
                return range
            }
            let leftOK: Bool = {
                guard range.lowerBound > haystack.startIndex else { return true }
                let prev = haystack[haystack.index(before: range.lowerBound)]
                return !(prev.isASCII && (prev.isLetter || prev.isNumber))
            }()
            let rightOK: Bool = {
                guard range.upperBound < haystack.endIndex else { return true }
                let next = haystack[range.upperBound]
                return !(next.isASCII && (next.isLetter || next.isNumber))
            }()
            if leftOK && rightOK {
                return range
            }
            searchStart = range.upperBound
        }
        return nil
    }

    private static func firstMatch(_ text: String, pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let m = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        var groups: [String] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
        }
        return groups
    }

    private static func parseChineseOrArabicInt(_ s: String) -> Int? {
        if let v = Int(s) { return v }
        let map: [Character: Int] = [
            "一": 1, "二": 2, "两": 2, "俩": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10,
        ]
        if s.count == 1, let c = s.first, let v = map[c] { return v }
        if s == "十几" { return 14 }
        if s.hasPrefix("十"), s.count == 2, let c = s.last, let v = map[c] { return 10 + v }
        if s.hasSuffix("十"), s.count == 2, let c = s.first, let v = map[c] { return v * 10 }
        if s.count == 3, s[s.index(after: s.startIndex)] == "十",
           let a = s.first.flatMap({ map[$0] }), let b = s.last.flatMap({ map[$0] }) {
            return a * 10 + b
        }
        return nil
    }

    private static func isValidCalendarDate(y: Int, m: Int, d: Int) -> Bool {
        guard y >= 2000 && y <= 2100 && m >= 1 && m <= 12 && d >= 1 && d <= 31 else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var dc = DateComponents()
        dc.year = y; dc.month = m; dc.day = d; dc.hour = 12
        guard let dt = cal.date(from: dc) else { return false }
        let check = cal.dateComponents([.year, .month, .day], from: dt)
        return check.year == y && check.month == m && check.day == d
    }
}
