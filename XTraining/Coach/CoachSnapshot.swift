import Foundation

// MARK: - 隐私与数据分享开关（每组独立开关 + Apple 健康数据首次发送明确同意）

enum CoachShareGroup: String, CaseIterable, Identifiable {
    case today
    case memory
    case recovery
    case injury
    case volume
    case diet
    case lifts
    case body
    case plan
    case health
    case moodHabits

    var id: String { rawValue }

    var storageKey: String { "xt.coach.share.\(rawValue)" }

    var isAvailable: Bool {
        switch self {
        case .diet: return FeatureFlags.diet
        case .health: return FeatureFlags.healthLab
        default: return true
        }
    }

    static var availableCases: [CoachShareGroup] {
        allCases.filter(\.isAvailable)
    }

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .today: return isChinese ? "今日训练与计划" : String(localized: "Today's Plan & Workout")
        case .memory: return isChinese ? "记忆" : String(localized: "Memories")
        case .recovery: return isChinese ? "恢复数据（睡眠 / HRV / 静息心率）" : String(localized: "Recovery (Sleep / HRV / RHR)")
        case .injury: return isChinese ? "伤病 / 身体备注" : String(localized: "Injury / Body Notes")
        case .volume: return isChinese ? "训练量（近 7 天 & 12 周）" : String(localized: "Training Volume (7d & 12w)")
        case .diet: return isChinese ? "饮食与营养目标" : String(localized: "Diet & Nutrition Targets")
        case .lifts: return isChinese ? "主项力量走势（12 周）" : String(localized: "Key Lift Trends (12w)")
        case .body: return isChinese ? "体重记录" : String(localized: "Body Weight")
        case .plan: return isChinese ? "分化计划与模板" : String(localized: "Split & Templates")
        case .health: return isChinese ? "补剂与体检异常" : String(localized: "Supplements & Lab Flags")
        case .moodHabits: return isChinese ? "心情与习惯" : String(localized: "Mood & Habits")
        }
    }
}

enum CoachHealthConsent: String, Equatable {
    case unknown
    case granted
    case denied
}

enum CoachPrivacy {
    static let healthConsentKey = "xt.coach.healthConsent"

    static func isEnabled(_ group: CoachShareGroup, defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: group.storageKey) == nil { return true }
        return defaults.bool(forKey: group.storageKey)
    }

    static func setEnabled(_ group: CoachShareGroup, _ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: group.storageKey)
    }

    static func enabledGroups(defaults: UserDefaults = .standard) -> Set<CoachShareGroup> {
        Set(CoachShareGroup.allCases.filter { isEnabled($0, defaults: defaults) })
    }

    static func healthConsent(defaults: UserDefaults = .standard) -> CoachHealthConsent {
        guard let obj = defaults.object(forKey: healthConsentKey) else { return .unknown }
        if let str = obj as? String, let parsed = CoachHealthConsent(rawValue: str) {
            return parsed
        }
        if let b = obj as? Bool {
            return b ? .granted : .denied
        }
        return .unknown
    }

    // 第一次把数据发给某家 AI 服务商前要用户点头，换一家要重新问（App Store 5.1.2）
    static func aiConsentKey(_ cfg: CoachConfig) -> String {
        let host = cfg.provider == .custom ? "." + (URL(string: cfg.baseURL)?.host ?? "") : ""
        return "xt.coach.aiConsent." + cfg.provider.rawValue + host
    }

    static func hasAIConsent(_ cfg: CoachConfig, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: aiConsentKey(cfg))
    }

    static func grantAIConsent(_ cfg: CoachConfig, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: aiConsentKey(cfg))
    }

    static func isHealthConsented(defaults: UserDefaults = .standard) -> Bool {
        healthConsent(defaults: defaults) == .granted
    }

    static func setHealthConsent(_ consent: CoachHealthConsent, defaults: UserDefaults = .standard) {
        defaults.set(consent.rawValue, forKey: healthConsentKey)
        if consent == .denied {
            setEnabled(.recovery, false, defaults: defaults)
        } else if consent == .granted {
            setEnabled(.recovery, true, defaults: defaults)
        }
    }

    static func needsHealthConsentPrompt(hasRecoveryData: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard hasRecoveryData else { return false }
        return isEnabled(.recovery, defaults: defaults) && healthConsent(defaults: defaults) == .unknown
    }
}

// MARK: - 恢复状态本地判定规则（不依赖模型）

enum CoachRecoveryLevel: String, Equatable {
    case good
    case fair
    case poor
    case unknown

    /// 睡眠 < 30 天均值 80% 或 HRV < 30 天均值 85% 为「一般」；两者都低为「差」
    static func evaluate(_ r: CoachSnapshot.Recovery?) -> CoachRecoveryLevel {
        guard let r else { return .unknown }
        var hasBaseline = false
        var sleepLow = false
        var hrvLow = false

        if let s = r.lastSleepMin, let avg = r.avg30SleepMin, avg > 0 {
            hasBaseline = true
            if s < avg * 0.80 { sleepLow = true }
        }
        if let h = r.latestHRV, let avg = r.avg30HRV, avg > 0 {
            hasBaseline = true
            if h < avg * 0.85 { hrvLow = true }
        }
        guard hasBaseline else { return .unknown }
        if sleepLow && hrvLow { return .poor }
        if sleepLow || hrvLow { return .fair }
        return .good
    }

    func badgeText(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .good: return isChinese ? "恢复 好" : String(localized: "Recovery Good")
        case .fair: return isChinese ? "恢复 一般" : String(localized: "Recovery Fair")
        case .poor: return isChinese ? "恢复 差" : String(localized: "Recovery Poor")
        case .unknown: return isChinese ? "恢复 暂无" : String(localized: "Recovery N/A")
        }
    }
}

// MARK: - 数据快照（纯数据，不碰 UI、不碰 HealthKit）

struct CoachSnapshot: Equatable {
    struct LoggedExercise: Equatable {
        var name: String
        var displayName: String
        var isCardio: Bool
        var sets: [SetRow]
        var setup: String?
        var cardioMinutes: Double
        var isLb: Bool
        var unitSymbol: String
    }

    struct LoggedWorkout: Equatable {
        var parts: [String]
        var exercises: [LoggedExercise]
        var moodText: String?
        var note: String?
    }

    struct Today: Equatable {
        var date: String
        var cycleOn: Bool = false
        var cycleWeekly: Bool = false
        var cycleDayIndex: Int? = nil
        var cycleTotalDays: Int = 0
        var cycleStepParts: [String] = []
        var cycleDayLabel: String? = nil
        var plannedParts: [String] = []
        var isRestDay: Bool = false
        var isCurrentWorkout: Bool = false
        var viewingContext: String? = nil
        var workouts: [LoggedWorkout] = []
    }

    struct Recovery: Equatable {
        var lastSleepMin: Double? = nil
        var avg30SleepMin: Double? = nil
        var latestHRV: Double? = nil
        var avg30HRV: Double? = nil
        var latestRHR: Double? = nil
        var avg30RHR: Double? = nil
        var todaySteps: Double? = nil

        var hasAnyMetric: Bool {
            lastSleepMin != nil || latestHRV != nil || latestRHR != nil
        }
    }

    struct Volume7d: Equatable {
        var byPart: [String: Int] = [:]
        var totalSets: Int = 0
        var cardioMinutes: Double = 0
        var trainDays28d: Int = 0
        var streak: Int = 0
        var daysSinceLastWorkout: Int = 0
    }

    struct WeeklyVolume: Equatable {
        var weekStart: String   // 周一 yyyy-MM-dd
        var byPart: [String: Int]
        var totalSets: Int
    }

    struct RecentSession: Equatable {
        var date: String
        var setCount: Int
        var topSet: SetRow?
    }

    struct WeeklyBest: Equatable {
        var weekStart: String   // 周一 yyyy-MM-dd
        var weightKg: Double
        var reps: Double
        var estimated1RM: Double  // Epley: w * (1 + r / 30)
    }

    struct LiftTrend: Equatable {
        var name: String
        var displayName: String
        var prKg: Double
        var lastSets: [SetRow]
        var lastDate: String?
        var recentSessions: [RecentSession]
        var weeklyBest: [WeeklyBest]
        var plateCfg: PlateCfg?
        var isLb: Bool
        var unitSymbol: String
    }

    struct Body: Equatable {
        var latestKg: Double? = nil
        var latestDate: String? = nil
        var monthDeltaKg: Double? = nil
        var points30d: [WeightRow] = []
    }

    struct Diet: Equatable {
        var today: Nutrition
        var target: DietDayTarget
        var targetBadge: String?
        var avg14d: Nutrition?
        var avg14dDays: Int
        var proteinPerKg: Double?
        var proteinMissedDays7d: Int = 0
        var avgProteinDeficit7d: Double = 0
    }

    struct Plan: Equatable {
        var cycleOn: Bool = false
        var cycleWeekly: Bool = false
        var cycleSteps: [[String]] = []
        var cycleTemplates: [Int: [PrepEx]] = [:]
        var prepPlan: PrepPlan = PrepPlan()
    }

    struct HealthInfo: Equatable {
        var activeSupplements: [String] = []
        var takenTodayCount: Int = 0
        var totalActiveCount: Int = 0
        var abnormalLabs: [String] = []
        var labReportDate: String? = nil
        var improvementGoals: [String] = []
    }

    struct MoodItem: Equatable {
        var day: String
        var levelLabel: String
        var tags: [String]
    }

    struct HabitSummary: Equatable {
        var waterTodayML: Double
        var waterGoalML: Double
        var waterAvg7dML: Double?
        var stepsToday: Double?
        var stepGoal: Int
        var sleepGoalMin: Int
    }

    var today: Today
    var recovery: Recovery? = nil
    var volume7d: Volume7d = Volume7d()
    var volumeWeekly: [WeeklyVolume] = []
    var lifts: [LiftTrend] = []
    var body: Body = Body()
    var diet: Diet? = nil
    var plan: Plan = Plan()
    var health: HealthInfo? = nil
    var mood: [MoodItem] = []
    var habits: HabitSummary? = nil
    var injury: String = ""
    var memories: [String] = []
    var weightUnit: String = "kg"

    // MARK: - 恢复数据缓存（HealthKit 超时 300ms 时兜底）

    @MainActor
    private static var lastRecoveryCache: Recovery? = nil

    // MARK: - 采集（唯一读取 Store / Health / PrepStore / MoodStore / HabitStore 的入口）

    @MainActor
    static func collect(store: Store, current: Workout? = nil, viewingContext: String? = nil) async -> CoachSnapshot {
        let recovery = await collectRecoveryFast()
        return collectSync(
            store: store,
            current: current,
            recovery: recovery,
            viewingContext: viewingContext
        )
    }

    /// 同步采集（供同步上下文或单元测试调用；不触发 HealthKit 异步查询）
    @MainActor
    static func collectSync(
        store: Store,
        current: Workout? = nil,
        recovery: Recovery? = nil,
        todayOverride: String? = nil,
        viewingContext: String? = nil,
        includeDiet: Bool = FeatureFlags.diet,
        includeHealthLab: Bool = FeatureFlags.healthLab
    ) -> CoachSnapshot {
        let today = todayOverride ?? Day.today
        let live: [Workout] = {
            if let w = current, !w.exercises.isEmpty { return [w] }
            return store.todays
        }()

        // 1. 今天计划与已练动作
        let cycle = store.cycle
        let cycleIdx: Int? = (cycle.on && !cycle.steps.isEmpty && (cycle.isWeekly || !cycle.start.isEmpty))
            ? cycle.index(on: today)
            : nil
        let stepParts: [String] = {
            guard let i = cycleIdx, i < cycle.steps.count else { return [] }
            return cycle.effectiveParts(at: i)
        }()
        let isRest = store.restDays.contains(today) || (cycleIdx != nil && stepParts.isEmpty && cycle.plan(at: cycleIdx!).isEmpty)
        let loggedParts = Array(Set(live.flatMap(\.parts))).sorted {
            (Parts.all.firstIndex(of: $0) ?? 9) < (Parts.all.firstIndex(of: $1) ?? 9)
        }
        let plannedParts = loggedParts.isEmpty ? stepParts : loggedParts

        let loggedWorkouts: [LoggedWorkout] = live.map { w in
            let exs: [LoggedExercise] = w.exercises.compactMap { x in
                guard !x.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let filled = x.sets.filter { !$0.r.isEmpty || !$0.w.isEmpty || !$0.min.isEmpty }
                let cardioMin = x.isCardio ? filled.compactMap { Double($0.min) }.reduce(0, +) : 0
                return LoggedExercise(
                    name: x.name,
                    displayName: x.displayName,
                    isCardio: x.isCardio,
                    sets: filled,
                    setup: x.setup?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                    cardioMinutes: cardioMin,
                    isLb: WU.lb(for: x.name),
                    unitSymbol: WU.symbol(for: x.name)
                )
            }
            let moodStr: String? = w.mood.flatMap { m in
                (m >= 0 && m < Parts.moods.count) ? Parts.moods[m] : nil
            }
            let noteStr = w.note.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            return LoggedWorkout(parts: w.parts, exercises: exs, moodText: moodStr, note: noteStr)
        }

        let todayInfo = Today(
            date: today,
            cycleOn: cycle.on,
            cycleWeekly: cycle.isWeekly,
            cycleDayIndex: cycleIdx,
            cycleTotalDays: cycle.steps.count,
            cycleStepParts: stepParts,
            cycleDayLabel: cycleIdx.map { cycle.dayLabel($0) },
            plannedParts: plannedParts,
            isRestDay: isRest,
            isCurrentWorkout: current != nil,
            viewingContext: viewingContext?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            workouts: loggedWorkouts
        )

        // 2. 近 7 天容量 & 4 周频率
        let allWorkouts = store.workouts.filter { $0.id != current?.id } + (current.map { [$0] } ?? [])
        let weekWorkouts = allWorkouts.filter {
            let d = Day.between($0.date, today)
            return d >= 0 && d < 7
        }
        var byPart7d: [String: Int] = [:]
        var total7d = 0
        for w in weekWorkouts {
            for x in w.exercises where !x.isCardio {
                let n = x.sets.filter { !$0.r.isEmpty }.count
                guard n > 0 else { continue }
                let p = Parts.of(x.name) ?? w.parts.first(where: { $0 != "有氧" }) ?? "__other__"
                byPart7d[p, default: 0] += n
                total7d += n
            }
        }
        let cardio7d = weekWorkouts.reduce(0.0) { $0 + $1.cardioMin }
        let trainDays28 = Set(allWorkouts.filter {
            let d = Day.between($0.date, today)
            return d >= 0 && d < 28 && !$0.exercises.isEmpty
        }.map(\.date)).count
        let lastWorkoutDate = allWorkouts
            .filter { !$0.exercises.isEmpty && $0.date <= today }
            .map(\.date)
            .max()
        let daysSinceLast = lastWorkoutDate.map { max(0, Day.between($0, today)) } ?? 0
        let vol7d = Volume7d(
            byPart: byPart7d,
            totalSets: total7d,
            cardioMinutes: cardio7d,
            trainDays28d: trainDays28,
            streak: store.streak,
            daysSinceLastWorkout: daysSinceLast
        )

        // 3. 近 12 周每周每部位组数
        let weeklyVols = buildWeeklyVolumes(workouts: allWorkouts, today: today, weeks: 12)

        // 4. 主项走势（练得最多的 6 个动作 + 今天在练/模板里的动作，每个给近 12 周每周最好一组与 Epley 1RM）
        let liveNames = live.flatMap(\.exercises).filter { !$0.name.isEmpty && !$0.isCardio }.map(\.name)
        let templateNames: [String] = {
            var out: [String] = []
            if let i = cycleIdx {
                out += cycle.plan(at: i).filter { !$0.cardio }.map(\.name)
            }
            let prep = PrepStore.shared.plan
            if !prep.days.isEmpty {
                let dIdx = min(max(0, prep.next), prep.days.count - 1)
                out += prep.days[dIdx].exercises.filter { !$0.cardio }.map(\.name)
            }
            return out
        }()
        let lifts = buildLiftTrends(
            workouts: allWorkouts,
            today: today,
            currentWorkoutId: current?.id,
            priorityNames: liveNames + templateNames,
            plateCfg: store.plateCfg
        )

        // 5. 体重（近 30 天体重点 + 最新体重 + 30 天变化，始终固定 kg）
        let sortedWeights = store.weights.sorted { $0.date < $1.date }
        let latestW = sortedWeights.last
        let monthDelta: Double? = latestW.flatMap { last in
            sortedWeights.last(where: { Day.between($0.date, last.date) >= 28 }).map { last.kg - $0.kg }
        }
        let points30d = sortedWeights.filter {
            let d = Day.between($0.date, today)
            return d >= 0 && d <= 30
        }
        let bodyInfo = Body(
            latestKg: latestW?.kg,
            latestDate: latestW?.date,
            monthDeltaKg: monthDelta,
            points30d: points30d
        )

        // 6. 饮食（仅在 FeatureFlags.diet 开启时）
        var dietInfo: Diet? = nil
        if includeDiet {
            let todayDiet = store.dietTotal(on: today)
            let dietParts = !loggedParts.isEmpty ? loggedParts : stepParts
            let target = store.dietGoal.target(for: dietParts, latestWeightKg: store.latestWeightKg)
            let badge: String? = {
                guard store.dietGoal.splitByTraining, target.tier != .rest else { return nil }
                let t = DietTrainingTier.badgeTitle(for: dietParts, tier: target.tier)
                let d = Int(target.deltaFromRest.rounded())
                if d > 0 { return "\(t) +\(d)" }
                if d < 0 { return "\(t) \(d)" }
                return t
            }()
            let byDay = store.dietTotalByDay
            var sumKcal = 0.0, sumP = 0.0, sumC = 0.0, sumF = 0.0
            var loggedDays = 0
            for back in 0..<14 {
                let d = Day.add(today, -back)
                if let n = byDay[d], n.kcal > 0 || n.protein > 0 {
                    sumKcal += n.kcal
                    sumP += n.protein
                    sumC += n.carb
                    sumF += n.fat
                    loggedDays += 1
                }
            }
            let avg14: Nutrition? = loggedDays > 0 ? Nutrition(
                kcal: (sumKcal / Double(loggedDays)).rounded(),
                protein: ((sumP / Double(loggedDays)) * 10).rounded() / 10,
                fat: ((sumF / Double(loggedDays)) * 10).rounded() / 10,
                carb: ((sumC / Double(loggedDays)) * 10).rounded() / 10
            ) : nil
            let pPerKg: Double? = {
                guard let kg = store.latestWeightKg, kg > 0, let p = avg14?.protein, p > 0 else { return nil }
                return ((p / kg) * 100).rounded() / 100
            }()
            var missed7 = 0
            var deficitSum7 = 0.0
            let proteinGoal = target.protein
            if proteinGoal > 0 {
                for back in 1...7 {
                    let d = Day.add(today, -back)
                    if let n = byDay[d], (n.kcal > 0 || n.protein > 0), n.protein < proteinGoal {
                        missed7 += 1
                        deficitSum7 += (proteinGoal - n.protein)
                    }
                }
            }
            let avgDeficit7 = missed7 > 0 ? (deficitSum7 / Double(missed7)).rounded() : 0
            dietInfo = Diet(
                today: todayDiet,
                target: target,
                targetBadge: badge,
                avg14d: avg14,
                avg14dDays: loggedDays,
                proteinPerKg: pPerKg,
                proteinMissedDays7d: missed7,
                avgProteinDeficit7d: avgDeficit7
            )
        }

        // 7. 分化计划与模板
        var templates: [Int: [PrepEx]] = [:]
        for i in cycle.steps.indices {
            let p = cycle.plan(at: i)
            if !p.isEmpty { templates[i] = p }
        }
        let planInfo = Plan(
            cycleOn: cycle.on,
            cycleWeekly: cycle.isWeekly,
            cycleSteps: cycle.steps,
            cycleTemplates: templates,
            prepPlan: PrepStore.shared.plan
        )

        // 8. 补剂 & 体检异常（仅在 FeatureFlags.healthLab 开启时）
        var healthInfo: HealthInfo? = nil
        if includeHealthLab {
            let activeSupps = store.supplements.filter(\.active)
            let takenCount = activeSupps.filter { store.intakeStatus(for: $0.id, on: today) == .taken }.count
            let suppTexts = activeSupps.map { s in
                "\(s.name) \(fmtNum(s.dose))\(s.perServing) (\(s.slot.shortTitle))"
            }
            let latestLab = store.sortedLabReports.first
            let abnormals = (latestLab?.abnormalItems ?? []).prefix(8).map { item in
                let flag = item.printedFlag ?? item.status.title
                return "\(item.name) \(fmtNum(item.rawValue))\(item.rawUnit) (\(flag))"
            }
            let goals = (store.improvementPlan?.goals ?? []).prefix(4).map { "\($0.title) → \($0.targetText)" }
            if !suppTexts.isEmpty || !abnormals.isEmpty || !goals.isEmpty {
                healthInfo = HealthInfo(
                    activeSupplements: suppTexts,
                    takenTodayCount: takenCount,
                    totalActiveCount: activeSupps.count,
                    abnormalLabs: abnormals,
                    labReportDate: latestLab?.date,
                    improvementGoals: goals
                )
            }
        }

        // 9. 近 7 天心情
        var moodItems: [MoodItem] = []
        let moodStore = MoodStore.shared
        for back in 0..<7 {
            let d = Day.add(today, -back)
            if let entry = moodStore.entry(on: d) {
                let tagTitles = entry.tags.compactMap { raw in
                    MoodTag(rawValue: raw)?.title ?? raw
                }
                moodItems.append(MoodItem(day: d, levelLabel: entry.level.label, tags: tagTitles))
            }
        }

        // 10. 近 7 天习惯（饮水、步数、目标）
        let habitStore = HabitStore.shared
        let waterToday = habitStore.todayWaterML(day: today)
        var waterSum = 0.0, waterDays = 0
        for back in 0..<7 {
            let d = Day.add(today, -back)
            let w = habitStore.localWaterByDay[d] ?? (d == today ? waterToday : 0)
            if w > 0 {
                waterSum += w
                waterDays += 1
            }
        }
        let cachedSteps = Health.shared.cachedSteps(days: 7)?.first(where: { $0.0 == today })?.1 ?? Health.shared.todaySteps
        let habitSummary: HabitSummary? = (waterToday > 0 || waterDays > 0 || cachedSteps != nil)
            ? HabitSummary(
                waterTodayML: waterToday,
                waterGoalML: HabitStore.waterGoalML,
                waterAvg7dML: waterDays > 0 ? (waterSum / Double(waterDays)).rounded() : nil,
                stepsToday: cachedSteps,
                stepGoal: Health.shared.stepGoal,
                sleepGoalMin: Health.shared.sleepGoalMin
            )
            : nil

        // 11. 恢复（若未传，则先用内存缓存或 Health 同步缓存的睡眠）
        let effectiveRecovery: Recovery? = recovery ?? fallbackCachedRecovery()

        // 12. 伤病备注（截 300 字）+ 本机记忆（最多 30 条，按 lastUsedAt 排序）
        let injury = (UserDefaults.standard.string(forKey: CoachContext.injuryKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let topMemories = CoachMemoryStore.shared.topForPrompt(limit: 30).map(\.text)

        return CoachSnapshot(
            today: todayInfo,
            recovery: effectiveRecovery,
            volume7d: vol7d,
            volumeWeekly: weeklyVols,
            lifts: lifts,
            body: bodyInfo,
            diet: dietInfo,
            plan: planInfo,
            health: healthInfo,
            mood: moodItems,
            habits: habitSummary,
            injury: String(injury.prefix(300)),
            memories: topMemories,
            weightUnit: WU.s
        )
    }

    // MARK: - 恢复数据快速采集（300ms 超时兜底，绝不弹授权）

    @MainActor
    private static func fallbackCachedRecovery() -> Recovery? {
        if let cached = lastRecoveryCache, cached.hasAnyMetric { return cached }
        if DemoMode.active {
            return Recovery(
                lastSleepMin: 312,       // 5 小时 12 分
                avg30SleepMin: 420,      // 7 小时均值
                latestHRV: 45,
                avg30HRV: 55,            // 低 18%
                latestRHR: 58,
                avg30RHR: 56,
                todaySteps: 7420
            )
        }
        let h = Health.shared
        guard h.connected else { return nil }
        let nights = h.cachedSleep(days: 30) ?? h.recentNights
        let lastMin = h.lastNight.map { $0.asleep / 60.0 } ?? nights.last.flatMap { $0.asleep > 0 ? $0.asleep / 60.0 : nil }
        let valid = nights.filter { $0.asleep > 0 }
        let avgMin = valid.isEmpty ? nil : (valid.reduce(0.0) { $0 + $1.asleep } / Double(valid.count) / 60.0)
        let steps = h.cachedSteps(days: 7)?.last?.1 ?? h.todaySteps
        let r = Recovery(lastSleepMin: lastMin, avg30SleepMin: avgMin, todaySteps: steps)
        return r.hasAnyMetric ? r : nil
    }

    @MainActor
    private static func collectRecoveryFast() async -> Recovery? {
        if DemoMode.active {
            return fallbackCachedRecovery()
        }
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let h = Health.shared
        guard !isUnitTest, h.available, h.connected else {
            return fallbackCachedRecovery()
        }
        let fallback = fallbackCachedRecovery()
        let steps = h.cachedSteps(days: 7)?.last?.1 ?? h.todaySteps

        let fetched: RecoveryBaselineMetrics? = await withTaskGroup(of: RecoveryBaselineMetrics?.self) { group in
            group.addTask { @MainActor in
                await Health.shared.fetchRecoveryBaseline()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 300_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }

        if let m = fetched {
            let r = Recovery(
                lastSleepMin: m.lastSleepMin ?? fallback?.lastSleepMin,
                avg30SleepMin: m.avg30SleepMin ?? fallback?.avg30SleepMin,
                latestHRV: m.latestHRV,
                avg30HRV: m.avg30HRV,
                latestRHR: m.latestRHR,
                avg30RHR: m.avg30RHR,
                todaySteps: steps
            )
            if r.hasAnyMetric {
                lastRecoveryCache = r
                return r
            }
        }
        return fallback
    }

    // MARK: - 12 周组数与主项走势纯计算

    static func weekStartMonday(for day: String) -> String {
        let offset = Cycle.weekdayIndex(day) // 周一 = 0 ... 周日 = 6
        return Day.add(day, -offset)
    }

    static func epley1RM(weightKg: Double, reps: Double) -> Double {
        guard weightKg > 0 else { return 0 }
        guard reps > 0 else { return weightKg }
        return weightKg * (1.0 + reps / 30.0)
    }

    static func buildWeeklyVolumes(workouts: [Workout], today: String, weeks: Int = 12) -> [WeeklyVolume] {
        guard weeks > 0 else { return [] }
        let currentMonday = weekStartMonday(for: today)
        let oldestMonday = Day.add(currentMonday, -(weeks - 1) * 7)

        var byWeek: [String: [String: Int]] = [:]
        for w in workouts {
            guard w.date <= today, w.date >= oldestMonday else { continue }
            let wk = weekStartMonday(for: w.date)
            for x in w.exercises where !x.isCardio {
                let n = x.sets.filter { !$0.r.isEmpty }.count
                guard n > 0 else { continue }
                let p = Parts.of(x.name) ?? w.parts.first(where: { $0 != "有氧" }) ?? "__other__"
                byWeek[wk, default: [:]][p, default: 0] += n
            }
        }
        return byWeek.keys.sorted().map { wk in
            let map = byWeek[wk] ?? [:]
            let sum = map.values.reduce(0, +)
            return WeeklyVolume(weekStart: wk, byPart: map, totalSets: sum)
        }
    }

    static func buildLiftTrends(
        workouts: [Workout],
        today: String,
        currentWorkoutId: String? = nil,
        priorityNames: [String] = [],
        plateCfg: [String: PlateCfg] = [:],
        weeks: Int = 12
    ) -> [LiftTrend] {
        let sorted = workouts.sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
        let currentMonday = weekStartMonday(for: today)
        let oldestMonday = Day.add(currentMonday, -(weeks - 1) * 7)

        // 统计近 12 周（若不足则全量）出现次数最多的 6 个力量动作
        var freq: [String: Int] = [:]
        for w in sorted where w.date >= oldestMonday && w.date <= today {
            for x in w.exercises where !x.name.isEmpty && !x.isCardio {
                freq[x.name, default: 0] += 1
            }
        }
        if freq.isEmpty {
            for w in sorted.prefix(24) {
                for x in w.exercises where !x.name.isEmpty && !x.isCardio {
                    freq[x.name, default: 0] += 1
                }
            }
        }
        let topSix = freq.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }.prefix(6).map(\.key)

        var seen = Set<String>()
        var names: [String] = []
        for n in priorityNames + topSix {
            let trimmed = n.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, Parts.of(trimmed) != "有氧", seen.insert(trimmed).inserted else { continue }
            names.append(trimmed)
        }

        var result: [LiftTrend] = []
        for name in names {
            let matching = sorted.compactMap { w -> (Workout, Exercise)? in
                guard w.date <= today, let ex = w.exercises.first(where: { $0.name == name }) else { return nil }
                return (w, ex)
            }
            let pr = matching.map(\.1.best).max() ?? 0
            let pastSessions = matching.filter { $0.0.id != currentWorkoutId && $0.0.date < today }
            let lastPair = pastSessions.first ?? matching.first(where: { $0.0.id != currentWorkoutId })

            let recent3: [RecentSession] = matching
                .filter { $0.0.id != currentWorkoutId && $0.1.best > 0 }
                .prefix(3)
                .map { pair in
                    let top = pair.1.sets.max(by: { $0.weight < $1.weight })
                    return RecentSession(date: pair.0.date, setCount: pair.1.sets.count, topSet: top)
                }

            // 按周计算最好一组（按 Epley 1RM 最大，同分按重量更大）
            var bestByWeek: [String: WeeklyBest] = [:]
            for (w, ex) in matching where w.date >= oldestMonday {
                let wk = weekStartMonday(for: w.date)
                let scored = ProgressJudge.scoredSets(ex.sets)
                let candidates = scored.isEmpty ? ex.sets.filter { $0.weight > 0 } : scored
                for s in candidates {
                    let reps = max(1, s.reps)
                    let e1 = epley1RM(weightKg: s.weight, reps: reps)
                    if let cur = bestByWeek[wk] {
                        if e1 > cur.estimated1RM || (e1 == cur.estimated1RM && s.weight > cur.weightKg) {
                            bestByWeek[wk] = WeeklyBest(weekStart: wk, weightKg: s.weight, reps: reps, estimated1RM: e1)
                        }
                    } else {
                        bestByWeek[wk] = WeeklyBest(weekStart: wk, weightKg: s.weight, reps: reps, estimated1RM: e1)
                    }
                }
            }
            let weeklyBest = bestByWeek.values.sorted { $0.weekStart < $1.weekStart }
            guard !weeklyBest.isEmpty || !recent3.isEmpty || lastPair != nil else { continue }

            result.append(LiftTrend(
                name: name,
                displayName: DataVocab.exercise(name),
                prKg: pr,
                lastSets: lastPair?.1.sets ?? [],
                lastDate: lastPair?.0.date,
                recentSessions: recent3,
                weeklyBest: weeklyBest,
                plateCfg: plateCfg[name],
                isLb: WU.lb(for: name),
                unitSymbol: WU.symbol(for: name)
            ))
        }
        return result
    }

    // MARK: - 纯函数渲染（按优先级输出，超出字符预算从低优先级裁掉并标注已省略）

    static func render(
        _ s: CoachSnapshot,
        budget: Int = 3500,
        enabledGroups: Set<CoachShareGroup>? = nil,
        healthConsented: Bool? = nil,
        isChinese: Bool = AppLang.isChinese,
        memories: [CoachMemoryItem]? = nil
    ) -> [(String, String)] {
        let enabled = enabledGroups ?? CoachPrivacy.enabledGroups()
        let consented = healthConsented ?? CoachPrivacy.isHealthConsented()
        let sep = isChinese ? "；" : "; "
        let listSep = isChinese ? "、" : ", "

        // 按优先级构造候选段落：(段落短名, 标题, 内容, 是否必须尽量保留)
        struct Section {
            let shortName: String
            let title: String
            let body: String
            let pinned: Bool
        }
        var sections: [Section] = []

        // 1. 今天（最高优先级）
        if enabled.contains(.today) {
            var planText = ""
            if s.today.isRestDay {
                planText = isChinese ? "今天休息日" : String(localized: "Today is a rest day")
            } else if s.today.cycleOn, let idx = s.today.cycleDayIndex, s.today.cycleTotalDays > 0 {
                let name = Cycle.name(s.today.cycleStepParts)
                planText = isChinese
                    ? "分化第 \(idx + 1)/\(s.today.cycleTotalDays) 天：\(name)"
                    : String(localized: "Cycle day \(idx + 1)/\(s.today.cycleTotalDays): \(name)")
            }
            let trainedParts = Array(Set(s.today.workouts.flatMap(\.parts))).sorted {
                (Parts.all.firstIndex(of: $0) ?? 9) < (Parts.all.firstIndex(of: $1) ?? 9)
            }
            if !trainedParts.isEmpty {
                let pText = DataVocab.partsJoined(trainedParts, separator: "+")
                let trained = isChinese ? "今天已练：\(pText)" : String(localized: "Training today: \(pText)")
                planText += (planText.isEmpty ? "" : sep) + trained
            }
            if let vc = s.today.viewingContext, !vc.isEmpty {
                let viewingLine = isChinese ? "正在看：\(vc)" : "Viewing: \(vc)"
                planText += (planText.isEmpty ? "" : sep) + viewingLine
            }
            if !planText.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "今天计划" : "Today",
                    title: String(localized: "Today's Plan"),
                    body: planText,
                    pinned: false
                ))
            }

            var exLines: [String] = []
            for w in s.today.workouts {
                for x in w.exercises {
                    if x.isCardio {
                        let cStr = x.cardioMinutes > 0
                            ? (isChinese ? "\(fmtNum(x.cardioMinutes)) 分钟" : String(localized: "\(fmtNum(x.cardioMinutes)) min"))
                            : (isChinese ? "还没记" : String(localized: "not logged yet"))
                        exLines.append("\(x.displayName) \(cStr)")
                    } else {
                        let isTimed = TimedExercise.isTimed(x.name)
                        let setStr = x.sets.map { formatSet($0, unit: x.unitSymbol, inLb: x.isLb, isChinese: isChinese, timed: isTimed) }
                            .joined(separator: isChinese ? "，" : ", ")
                        let sPart = setStr.isEmpty ? (isChinese ? "未开始" : String(localized: "not started")) : setStr
                        let setupPart = x.setup.map { isChinese ? "（设置：\($0)）" : " (Setup: \($0))" } ?? ""
                        exLines.append("\(x.displayName): \(sPart)\(setupPart)")
                    }
                }
            }
            if !exLines.isEmpty {
                let title = s.today.isCurrentWorkout ? String(localized: "Current Workout") : String(localized: "Today's Workout")
                sections.append(Section(
                    shortName: isChinese ? "今日动作" : "Workout",
                    title: title,
                    body: exLines.joined(separator: sep),
                    pinned: false
                ))
            }
            if let firstW = s.today.workouts.first {
                var extra: [String] = []
                if let m = firstW.moodText { extra.append(isChinese ? "状态：\(m)" : String(localized: "Mood: \(m)")) }
                if let n = firstW.note { extra.append(isChinese ? "备注：\(String(n.prefix(120)))" : String(localized: "Notes: \(String(n.prefix(120)))")) }
                if !extra.isEmpty {
                    sections.append(Section(
                        shortName: isChinese ? "本次备注" : "Notes",
                        title: String(localized: "Session Notes"),
                        body: extra.joined(separator: sep),
                        pinned: false
                    ))
                }
            }
        }

        // 1.5 记忆（优先级仅次于「今天」，最多 30 条按 lastUsedAt 排序；关掉「记忆」开关不发）
        if enabled.contains(.memory) {
            let memTexts: [String]
            if let explicit = memories {
                memTexts = explicit.sorted {
                    if $0.lastUsedAt != $1.lastUsedAt { return $0.lastUsedAt > $1.lastUsedAt }
                    return $0.createdAt > $1.createdAt
                }.prefix(30).map(\.text)
            } else {
                memTexts = Array(s.memories.prefix(30))
            }
            let cleanedMems = memTexts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !cleanedMems.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "记忆" : "Memories",
                    title: isChinese ? "大队长记得" : String(localized: "Coach Memories"),
                    body: cleanedMems.joined(separator: sep),
                    pinned: false
                ))
            }
        }

        // 2. 恢复（仅开关开启 + 已同意 Apple 健康数据发送）
        if enabled.contains(.recovery), consented, let r = s.recovery, r.hasAnyMetric {
            var rParts: [String] = []
            let level = CoachRecoveryLevel.evaluate(r)
            if level != .unknown {
                rParts.append(level.badgeText(isChinese: isChinese))
            }
            if let sleep = r.lastSleepMin, sleep > 0 {
                let cur = formatSleepMinutes(sleep, isChinese: isChinese)
                if let avg = r.avg30SleepMin, avg > 0 {
                    let avgStr = formatSleepMinutes(avg, isChinese: isChinese)
                    rParts.append(isChinese ? "昨晚睡眠 \(cur)（30 天均值 \(avgStr)）" : "Last sleep \(cur) (30d avg \(avgStr))")
                } else {
                    rParts.append(isChinese ? "昨晚睡眠 \(cur)" : "Last sleep \(cur)")
                }
            }
            if let hrv = r.latestHRV, hrv > 0 {
                if let avg = r.avg30HRV, avg > 0 {
                    let pct = Int(((hrv - avg) / avg * 100).rounded())
                    let sign = pct >= 0 ? "+" : ""
                    rParts.append(isChinese ? "HRV \(Int(hrv.rounded()))ms（30 天均值 \(Int(avg.rounded()))ms，\(sign)\(pct)%）" : "HRV \(Int(hrv.rounded()))ms (30d avg \(Int(avg.rounded()))ms, \(sign)\(pct)%)")
                } else {
                    rParts.append("HRV \(Int(hrv.rounded()))ms")
                }
            }
            if let rhr = r.latestRHR, rhr > 0 {
                if let avg = r.avg30RHR, avg > 0 {
                    rParts.append(isChinese ? "静息心率 \(Int(rhr.rounded()))（均值 \(Int(avg.rounded()))）" : "RHR \(Int(rhr.rounded())) (avg \(Int(avg.rounded())))")
                } else {
                    rParts.append(isChinese ? "静息心率 \(Int(rhr.rounded()))" : "RHR \(Int(rhr.rounded()))")
                }
            }
            if !rParts.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "恢复" : "Recovery",
                    title: isChinese ? "恢复状态" : String(localized: "Recovery"),
                    body: rParts.joined(separator: sep),
                    pinned: false
                ))
            }
        }

        // 3. 伤病备注
        if enabled.contains(.injury), !s.injury.isEmpty {
            sections.append(Section(
                shortName: isChinese ? "伤病备注" : "Injury",
                title: String(localized: "Injury / Body Notes"),
                body: String(s.injury.prefix(300)),
                pinned: false
            ))
        }

        // 4. 近 7 天组数 & 4 周频率
        if enabled.contains(.volume) {
            if s.volume7d.totalSets > 0 || s.volume7d.cardioMinutes > 0 {
                let ps = (Parts.strength + ["__other__"]).compactMap { p -> String? in
                    guard let count = s.volume7d.byPart[p] else { return nil }
                    let label = p == "__other__" ? (isChinese ? "其他" : String(localized: "Other")) : Parts.display(p)
                    return isChinese ? "\(label) \(count) 组" : "\(label) \(count) sets"
                }
                var line = isChinese ? "共 \(s.volume7d.totalSets) 直接组" : String(localized: "\(s.volume7d.totalSets) direct sets total")
                if !ps.isEmpty { line += (isChinese ? "：" : ": ") + ps.joined(separator: listSep) }
                let skipped = Parts.strength.filter { s.volume7d.byPart[$0] == nil }.map { Parts.display($0) }
                if !skipped.isEmpty && s.volume7d.totalSets > 0 {
                    line += sep + (isChinese ? "本周未练：\(skipped.joined(separator: listSep))" : "Not trained yet this week: \(skipped.joined(separator: listSep))")
                }
                if s.volume7d.cardioMinutes > 0 {
                    line += sep + (isChinese ? "有氧 \(fmtNum(s.volume7d.cardioMinutes)) 分钟" : "Cardio \(fmtNum(s.volume7d.cardioMinutes)) min")
                }
                sections.append(Section(
                    shortName: isChinese ? "近7天容量" : "7d Volume",
                    title: String(localized: "7-Day Volume"),
                    body: line,
                    pinned: false
                ))
            }
            if s.volume7d.trainDays28d > 0 {
                let freq = isChinese
                    ? "近 4 周练了 \(s.volume7d.trainDays28d) 天，连续 \(s.volume7d.streak) 天"
                    : String(localized: "\(s.volume7d.trainDays28d) training days in past 4 weeks, \(s.volume7d.streak)-day streak")
                sections.append(Section(
                    shortName: isChinese ? "训练频率" : "Frequency",
                    title: String(localized: "Frequency"),
                    body: freq,
                    pinned: false
                ))
            }
        }

        // 5. 饮食今天 + 近 14 天日均
        if enabled.contains(.diet), let d = s.diet {
            var dParts: [String] = []
            dParts.append(
                isChinese
                    ? "今日已吃 \(Int(d.today.kcal.rounded())) kcal（蛋白 \(fmtNum(d.today.protein))g / 碳水 \(fmtNum(d.today.carb))g / 脂肪 \(fmtNum(d.today.fat))g）"
                    : "Today \(Int(d.today.kcal.rounded())) kcal (P \(fmtNum(d.today.protein))g / C \(fmtNum(d.today.carb))g / F \(fmtNum(d.today.fat))g)"
            )
            let badgeSuffix = d.targetBadge.map { "（\($0)）" } ?? ""
            dParts.append(
                isChinese
                    ? "今日目标 \(Int(d.target.kcal.rounded())) kcal（蛋白 \(Int(d.target.protein.rounded()))g / 碳水 \(Int(d.target.carb.rounded()))g / 脂肪 \(Int(d.target.fat.rounded()))g）\(badgeSuffix)"
                    : "Target \(Int(d.target.kcal.rounded())) kcal (P \(Int(d.target.protein.rounded()))g / C \(Int(d.target.carb.rounded()))g / F \(Int(d.target.fat.rounded()))g)"
            )
            if let avg = d.avg14d, d.avg14dDays > 0 {
                var avgStr = isChinese
                    ? "近 14 天日均（\(d.avg14dDays) 天）\(Int(avg.kcal.rounded())) kcal，蛋白 \(fmtNum(avg.protein))g"
                    : "14d avg (\(d.avg14dDays)d) \(Int(avg.kcal.rounded())) kcal, P \(fmtNum(avg.protein))g"
                if let pKg = d.proteinPerKg {
                    avgStr += isChinese ? "（\(fmtNum(pKg))g/kg）" : " (\(fmtNum(pKg))g/kg)"
                }
                dParts.append(avgStr)
            }
            sections.append(Section(
                shortName: isChinese ? "饮食" : "Diet",
                title: isChinese ? "今日饮食" : String(localized: "Today's Diet"),
                body: dParts.joined(separator: sep),
                pinned: false
            ))
        }

        // 6. 主项走势（近 12 周每周最好一组与 Epley 1RM）
        if enabled.contains(.lifts), !s.lifts.isEmpty {
            var liftLines: [String] = []
            for lift in s.lifts {
                let prStr = WU.displayText(lift.prKg, inLb: lift.isLb) + lift.unitSymbol
                if !lift.weeklyBest.isEmpty {
                    let wkStr = lift.weeklyBest.map { wb in
                        let wDisp = WU.displayText(wb.weightKg, inLb: lift.isLb)
                        let e1Disp = WU.displayText(wb.estimated1RM, inLb: lift.isLb)
                        return "\(Day.shortDate(wb.weekStart)) \(wDisp)\(lift.unitSymbol)×\(fmtNum(wb.reps))(e1RM \(e1Disp))"
                    }.joined(separator: " → ")
                    liftLines.append("\(lift.displayName) (PR \(prStr)): \(wkStr)")
                } else if !lift.recentSessions.isEmpty {
                    let recStr = lift.recentSessions.map { rec in
                        let top = rec.topSet.map { formatSet($0, unit: lift.unitSymbol, inLb: lift.isLb, isChinese: isChinese, timed: TimedExercise.isTimed(lift.name)) } ?? ""
                        return "\(Day.label(rec.date)) \(rec.setCount)组 \(top)"
                    }.joined(separator: sep)
                    liftLines.append("\(lift.displayName) (PR \(prStr)): \(recStr)")
                }
            }
            if !liftLines.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "主项走势" : "Lift Trends",
                    title: isChinese ? "主项走势（12周）" : String(localized: "Lift Trends (12w)"),
                    body: liftLines.joined(separator: "\n  "),
                    pinned: false
                ))
            }
        }

        // 7. 12 周每周组数
        if enabled.contains(.volume), !s.volumeWeekly.isEmpty {
            let wkLines = s.volumeWeekly.map { wk in
                let detail = Parts.strength.compactMap { p -> String? in
                    guard let c = wk.byPart[p], c > 0 else { return nil }
                    return "\(Parts.display(p))\(c)"
                }.joined(separator: "/")
                return "\(Day.shortDate(wk.weekStart)):\(wk.totalSets)组(\(detail))"
            }
            sections.append(Section(
                shortName: isChinese ? "12周组数" : "12w Volume",
                title: isChinese ? "12周每周组数" : String(localized: "12-Week Volume"),
                body: wkLines.joined(separator: sep),
                pinned: false
            ))
        }

        // 8. 体重（固定 kg，兼容 LocalizationAndUnitTests）
        if enabled.contains(.body), let kg = s.body.latestKg, let date = s.body.latestDate {
            var line = "\(WU.displayText(kg, inLb: false))kg (\(Day.label(date)))"
            if let d = s.body.monthDeltaKg {
                let sign = d >= 0 ? "+" : "-"
                let deltaStr = "\(sign)\(WU.deltaText(d, inLb: false))kg"
                line += (isChinese ? "，" : ", ") + (isChinese ? "近一个月 \(deltaStr)" : String(localized: "past month \(deltaStr)"))
            }
            if s.body.points30d.count >= 3 {
                let minKg = s.body.points30d.map(\.kg).min() ?? kg
                let maxKg = s.body.points30d.map(\.kg).max() ?? kg
                line += sep + (isChinese ? "30天区间 \(WU.displayText(minKg, inLb: false))–\(WU.displayText(maxKg, inLb: false))kg" : "30d range \(WU.displayText(minKg, inLb: false))–\(WU.displayText(maxKg, inLb: false))kg")
            }
            sections.append(Section(
                shortName: isChinese ? "体重" : "Weight",
                title: String(localized: "Body Weight"),
                body: line,
                pinned: false
            ))
        }

        // 9. 分化计划 / 模板
        if enabled.contains(.plan) {
            var pLines: [String] = []
            if s.plan.cycleOn && !s.plan.cycleSteps.isEmpty {
                let stepStr = s.plan.cycleSteps.enumerated().map { idx, parts in
                    let label = s.plan.cycleWeekly ? Cycle.weekdayName(idx, isChinese: isChinese) : (isChinese ? "D\(idx + 1)" : "D\(idx + 1)")
                    var item = "\(label):\(Cycle.name(parts))"
                    if let exs = s.plan.cycleTemplates[idx], !exs.isEmpty {
                        let names = exs.prefix(5).map { "\(DataVocab.exercise($0.name))(\($0.setRows.count)×\($0.reps))" }.joined(separator: ",")
                        item += "[\(names)]"
                    }
                    return item
                }.joined(separator: sep)
                pLines.append(isChinese ? "分化：\(stepStr)" : "Split: \(stepStr)")
            }
            if !s.plan.prepPlan.days.isEmpty {
                let prepStr = s.plan.prepPlan.days.map { d in
                    let exs = d.exercises.prefix(5).map { "\(DataVocab.exercise($0.name))(\($0.sets)×\($0.reps))" }.joined(separator: ",")
                    return "\(d.name)[\(exs)]"
                }.joined(separator: sep)
                pLines.append(isChinese ? "备赛模板：\(prepStr)" : "Prep templates: \(prepStr)")
            }
            if !pLines.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "计划与模板" : "Plan & Templates",
                    title: isChinese ? "分化计划与模板" : String(localized: "Split & Templates"),
                    body: pLines.joined(separator: "\n  "),
                    pinned: false
                ))
            }
        }

        // 10. 补剂 & 体检
        if enabled.contains(.health), let h = s.health {
            var hParts: [String] = []
            if !h.activeSupplements.isEmpty {
                let suppList = h.activeSupplements.prefix(8).joined(separator: listSep)
                hParts.append(
                    isChinese
                        ? "在吃补剂（今日已打卡 \(h.takenTodayCount)/\(h.totalActiveCount)）：\(suppList)"
                        : "Supplements (\(h.takenTodayCount)/\(h.totalActiveCount) today): \(suppList)"
                )
            }
            if !h.abnormalLabs.isEmpty {
                let dateTag = h.labReportDate.map { "（\($0)）" } ?? ""
                hParts.append(
                    isChinese
                        ? "最近体检异常\(dateTag)：\(h.abnormalLabs.joined(separator: listSep))"
                        : "Recent lab flags\(dateTag): \(h.abnormalLabs.joined(separator: listSep))"
                )
            }
            if !h.improvementGoals.isEmpty {
                hParts.append(
                    isChinese
                        ? "改善目标：\(h.improvementGoals.joined(separator: listSep))"
                        : "Health goals: \(h.improvementGoals.joined(separator: listSep))"
                )
            }
            if !hParts.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "补剂体检" : "Supplements & Labs",
                    title: isChinese ? "补剂与体检" : String(localized: "Supplements & Labs"),
                    body: hParts.joined(separator: sep),
                    pinned: false
                ))
            }
        }

        // 11. 心情与习惯
        if enabled.contains(.moodHabits) {
            var mhParts: [String] = []
            if !s.mood.isEmpty {
                let ms = s.mood.prefix(5).map { m in
                    let tagStr = m.tags.isEmpty ? "" : "(\(m.tags.joined(separator: ",")))"
                    return "\(Day.shortDate(m.day)):\(m.levelLabel)\(tagStr)"
                }.joined(separator: listSep)
                mhParts.append(isChinese ? "近 7 天心情：\(ms)" : "7d mood: \(ms)")
            }
            if let hab = s.habits {
                var hs: [String] = []
                if hab.waterTodayML > 0 {
                    hs.append(isChinese ? "今日喝水 \(Int(hab.waterTodayML))/\(Int(hab.waterGoalML))ml" : "Water \(Int(hab.waterTodayML))/\(Int(hab.waterGoalML))ml")
                }
                if let avgW = hab.waterAvg7dML, avgW > 0 {
                    hs.append(isChinese ? "7天日均喝水 \(Int(avgW))ml" : "7d avg water \(Int(avgW))ml")
                }
                if let steps = hab.stepsToday, steps > 0 {
                    hs.append(isChinese ? "今日步数 \(Int(steps.rounded()))/\(hab.stepGoal)" : "Steps \(Int(steps.rounded()))/\(hab.stepGoal)")
                }
                if !hs.isEmpty { mhParts.append(hs.joined(separator: sep)) }
            }
            if !mhParts.isEmpty {
                sections.append(Section(
                    shortName: isChinese ? "心情习惯" : "Mood & Habits",
                    title: isChinese ? "心情与习惯" : String(localized: "Mood & Habits"),
                    body: mhParts.joined(separator: sep),
                    pinned: false
                ))
            }
        }

        // 训练重量单位（固定小字段）
        sections.append(Section(
            shortName: isChinese ? "单位" : "Unit",
            title: String(localized: "Weight Unit"),
            body: s.weightUnit,
            pinned: true
        ))

        // 按字符预算裁剪（从低优先级往后砍）
        let effectiveBudget = max(80, budget)
        var out: [(String, String)] = []
        var omitted: [String] = []
        var used = 0

        for sec in sections {
            let cost = sec.title.count + sec.body.count + 4
            if sec.pinned {
                if used + cost <= effectiveBudget || out.isEmpty {
                    out.append((sec.title, sec.body))
                    used += cost
                }
                continue
            }
            if used + cost <= effectiveBudget {
                out.append((sec.title, sec.body))
                used += cost
            } else if out.isEmpty {
                // 即使第一段就超出预算，也保留截断版，避免档案全空
                let avail = max(20, effectiveBudget - sec.title.count - 8)
                let trimmed = String(sec.body.prefix(avail)) + "…"
                out.append((sec.title, trimmed))
                used += sec.title.count + trimmed.count + 4
            } else {
                omitted.append(sec.shortName)
            }
        }

        if !omitted.isEmpty {
            let omittedText = isChinese
                ? "（已省略：\(omitted.joined(separator: "、"))）"
                : "（已省略 / Omitted: \(omitted.joined(separator: ", "))）"
            out.append((isChinese ? "已省略" : String(localized: "Omitted"), omittedText))
        }

        return out
    }

    // MARK: - 输入框上方一行摘要

    static func summary(_ s: CoachSnapshot, isChinese: Bool = AppLang.isChinese) -> String {
        var sum: [String] = []
        var todaySets = 0
        var partsSet: [String] = []
        for w in s.today.workouts {
            for p in w.parts where !partsSet.contains(p) { partsSet.append(p) }
            for x in w.exercises where !x.isCardio {
                todaySets += x.sets.filter { !$0.r.isEmpty }.count
            }
        }
        let strong = DataVocab.partsJoined(partsSet.filter { $0 != "有氧" }, separator: "·")
        if !s.today.workouts.isEmpty {
            if strong.isEmpty {
                sum.append(String(localized: "Today \(todaySets) sets"))
            } else {
                sum.append(String(localized: "Today \(strong) \(todaySets) sets"))
            }
        }
        if s.volume7d.totalSets > 0 {
            sum.append(String(localized: "7d \(s.volume7d.totalSets) sets"))
        }
        if !s.lifts.isEmpty {
            sum.append(String(localized: "\(s.lifts.count) exercise histories"))
        }
        if let d = s.diet, d.today.kcal > 0 {
            sum.append(isChinese ? "饮食 \(Int(d.today.kcal.rounded())) kcal" : "Diet \(Int(d.today.kcal.rounded())) kcal")
        }
        if !s.injury.isEmpty {
            sum.append(String(localized: "Body notes"))
        }
        return sum.isEmpty
            ? String(localized: "No workouts yet—log a session for tailored advice")
            : sum.joined(separator: " · ")
    }

    // MARK: - 格式化辅助

    static func formatSleepMinutes(_ mins: Double, isChinese: Bool = AppLang.isChinese) -> String {
        let total = max(0, Int(mins.rounded()))
        let h = total / 60
        let m = total % 60
        if isChinese {
            return m == 0 ? "\(h)小时" : "\(h)小时\(m)分"
        }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    private static func formatSet(_ s: SetRow, unit: String, inLb: Bool, isChinese: Bool, timed: Bool = false) -> String {
        let wDisp = WU.displayString(fromStoredKg: s.w, inLb: inLb)
        let w = wDisp.isEmpty ? "" : wDisp + unit
        if timed {
            let sec = Int(TimedExercise.seconds(of: s).rounded())
            let dur = sec > 0 ? (isChinese ? "\(sec)秒" : "\(sec)s") : ""
            if w.isEmpty { return dur.isEmpty ? "—" : dur }
            return dur.isEmpty ? w : "\(w) · \(dur)"
        }
        let r = s.r.isEmpty ? "" : (isChinese ? "\(s.r)次" : "\(s.r) reps")
        if w.isEmpty { return r.isEmpty ? "—" : (isChinese ? "自重 × \(r)" : "BW × \(r)") }
        return r.isEmpty ? w : "\(w) × \(s.r)"
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
