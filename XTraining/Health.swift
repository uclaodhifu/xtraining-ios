import SwiftUI
import HealthKit

// 每天的运动（从 Apple 健康读）
struct DayAct {
    var minutes = 0.0
    var kcal = 0.0
    var steps = 0.0
    var count = 0
    var types: [String] = []
}

// 一晚睡眠汇总（day = 醒来那天 "yyyy-MM-dd"）
struct SleepNight: Hashable {
    var day: String
    var asleep: TimeInterval
    var start: Date?
    var end: Date?
}

// 首页 Apple 健康今日快照：一次性替换，避免连改 4 个 @Published 触发 4 次整页重画
struct TodaySnapshot: Equatable {
    var todaySteps: Double? = nil
    var yesterdaySteps: Double? = nil
    var lastNight: SleepNight? = nil
    var recentNights: [SleepNight] = []
}

@MainActor
final class Health: ObservableObject {
    static let shared = Health()
    static let stepGoalKey = "xt.stepGoal"
    static let sleepGoalMinKey = "xt.sleepGoalMin"
    static let sleepBedKey = "xt.sleepBed"
    static let sleepWakeKey = "xt.sleepWake"
    static let todayThrottleSeconds: TimeInterval = 60
    static let detailCacheTTL: TimeInterval = 300

    let hk = HKHealthStore()
    @Published var connected = UserDefaults.standard.bool(forKey: "xt.health")
    @Published var days: [String: DayAct] = [:]
    @Published var loading = false
    @Published var today = TodaySnapshot()

    var todaySteps: Double? {
        get { today.todaySteps }
        set { if today.todaySteps != newValue { today.todaySteps = newValue } }
    }
    var yesterdaySteps: Double? {
        get { today.yesterdaySteps }
        set { if today.yesterdaySteps != newValue { today.yesterdaySteps = newValue } }
    }
    var lastNight: SleepNight? {
        get { today.lastNight }
        set { if today.lastNight != newValue { today.lastNight = newValue } }
    }
    var recentNights: [SleepNight] {
        get { today.recentNights }
        set { if today.recentNights != newValue { today.recentNights = newValue } }
    }

    private var lastLoadAt: Date? = nil
    private var steps30Cache: (at: Date, rows: [(String, Double)])? = nil
    private var sleep30Cache: (at: Date, nights: [SleepNight])? = nil
    private var sleep7Cache: (at: Date, nights: [SleepNight])? = nil
    var nowProvider: () -> Date = Date.init
    /// 单测注入钩子：默认 nil 走真实 HealthKit 查询
    var todayFetcherOverride: (() async -> (steps: [(String, Double)], nights: [SleepNight]))? = nil

    @Published var stepGoal: Int {
        didSet {
            let clamped = Self.clampStepGoal(stepGoal)
            if clamped != stepGoal { stepGoal = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Self.stepGoalKey)
        }
    }
    @Published var sleepGoalMin: Int {
        didSet {
            let clamped = Self.clampSleepGoalMin(sleepGoalMin)
            if clamped != sleepGoalMin { sleepGoalMin = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Self.sleepGoalMinKey)
        }
    }
    @Published var sleepBedMin: Int {
        didSet {
            let norm = ((sleepBedMin % 1440) + 1440) % 1440
            if norm != sleepBedMin { sleepBedMin = norm; return }
            UserDefaults.standard.set(norm, forKey: Self.sleepBedKey)
        }
    }
    @Published var sleepWakeMin: Int {
        didSet {
            let norm = ((sleepWakeMin % 1440) + 1440) % 1440
            if norm != sleepWakeMin { sleepWakeMin = norm; return }
            UserDefaults.standard.set(norm, forKey: Self.sleepWakeKey)
        }
    }

    init() {
        let ud = UserDefaults.standard
        let savedStep = ud.object(forKey: Self.stepGoalKey) as? Int ?? 10000
        let savedSleep = ud.object(forKey: Self.sleepGoalMinKey) as? Int ?? 480
        let savedBed = ud.object(forKey: Self.sleepBedKey) as? Int ?? (23 * 60 + 30)
        let savedWake = ud.object(forKey: Self.sleepWakeKey) as? Int ?? (7 * 60 + 30)
        self.stepGoal = Self.clampStepGoal(savedStep)
        self.sleepGoalMin = Self.clampSleepGoalMin(savedSleep)
        self.sleepBedMin = ((savedBed % 1440) + 1440) % 1440
        self.sleepWakeMin = ((savedWake % 1440) + 1440) % 1440
    }

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: - 纯函数工具（单测覆盖）

    nonisolated static func clampStepGoal(_ v: Int) -> Int {
        let stepped = Int((Double(v) / 500.0).rounded()) * 500
        return min(30000, max(2000, stepped))
    }

    nonisolated static func clampSleepGoalMin(_ v: Int) -> Int {
        let stepped = Int((Double(v) / 15.0).rounded()) * 15
        return min(600, max(300, stepped))
    }

    /// 计划入睡 / 计划起床计算目标时长（分钟，支持跨午夜，如 23:30 → 07:30 = 480 分钟）
    nonisolated static func sleepDurationMinutes(bedMin: Int, wakeMin: Int) -> Int {
        let b = ((bedMin % 1440) + 1440) % 1440
        let w = ((wakeMin % 1440) + 1440) % 1440
        let diff = (w - b + 1440) % 1440
        return diff == 0 ? 480 : diff
    }

    /// 步数完成百分比（整数）
    nonisolated static func stepPercent(steps: Double, goal: Int) -> Int {
        guard goal > 0, steps > 0 else { return 0 }
        return Int(((steps / Double(goal)) * 100.0).rounded())
    }

    /// 格式化步数目标（中文：10000 → "1 万步"、12000 → "1.2 万步"、8000 → "8,000 步"；英文："10,000"）
    nonisolated static func formatStepGoal(_ goal: Int, isChinese: Bool = AppLang.isChinese) -> String {
        if isChinese {
            if goal >= 10000 {
                let wan = Double(goal) / 10000.0
                return "\(fmtNum(wan)) 万步"
            }
            return "\(formatIntWithCommas(goal)) 步"
        }
        return formatIntWithCommas(goal)
    }

    nonisolated static func formatIntWithCommas(_ value: Int) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = ","
        return nf.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// 格式化睡眠目标小时数（如 480 → "8 小时" / "8h"，450 → "7.5 小时" / "7.5h"）
    nonisolated static func formatSleepGoal(_ minutes: Int, isChinese: Bool = AppLang.isChinese) -> String {
        let hrs = Double(minutes) / 60.0
        let num = fmtNum(hrs)
        return isChinese ? "\(num) 小时" : "\(num)h"
    }

    nonisolated static func formatMinutesOfDay(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    nonisolated static func dateFromMinutesOfDay(_ minutes: Int, calendar: Calendar = .current) -> Date {
        let m = ((minutes % 1440) + 1440) % 1440
        var comps = calendar.dateComponents([.year, .month, .day], from: Date())
        comps.hour = m / 60
        comps.minute = m % 60
        return calendar.date(from: comps) ?? Date()
    }

    nonisolated static func minutesOfDay(from date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// 合并重叠的睡眠时间段（手机和手表睡眠求并集，避免算成两倍）
    nonisolated static func mergeSleepIntervals(_ spans: [(Date, Date)]) -> [(Date, Date)] {
        let valid = spans.filter { $0.1 > $0.0 }.sorted { $0.0 < $1.0 }
        guard !valid.isEmpty else { return [] }
        var merged: [(Date, Date)] = [valid[0]]
        for span in valid.dropFirst() {
            let lastIdx = merged.count - 1
            if span.0 <= merged[lastIdx].1 {
                if span.1 > merged[lastIdx].1 {
                    merged[lastIdx].1 = span.1
                }
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    /// 某时刻属于哪一晚（一晚 = 前一天 18:00 到当天 18:00，返回醒来那天 "yyyy-MM-dd"）
    nonisolated static func sleepNightDay(for date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let baseDay = Day.str(date)
        return hour >= 18 ? Day.add(baseDay, 1) : baseDay
    }

    /// 按夜晚窗口 [prevDay 18:00, day 18:00] 聚合多源睡眠样本（重叠部分求并集）
    nonisolated static func aggregateSleepNights(
        from spans: [(Date, Date)],
        days: [String],
        calendar: Calendar = .current
    ) -> [SleepNight] {
        days.map { day in
            let wakeDayStart = Day.date(day)
            let prevDayStart = calendar.date(byAdding: .day, value: -1, to: wakeDayStart) ?? wakeDayStart.addingTimeInterval(-86400)
            let winStart = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: prevDayStart) ?? prevDayStart
            let winEnd = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: wakeDayStart) ?? wakeDayStart

            var clipped: [(Date, Date)] = []
            for (s, e) in spans {
                guard e > winStart && s < winEnd else { continue }
                let cs = max(s, winStart)
                let ce = min(e, winEnd)
                if ce > cs { clipped.append((cs, ce)) }
            }
            let merged = mergeSleepIntervals(clipped)
            let total = merged.reduce(0.0) { $0 + $1.1.timeIntervalSince($1.0) }
            return SleepNight(day: day, asleep: total, start: merged.first?.0, end: merged.last?.1)
        }
    }

    /// 判断实际入睡时间是否比计划入睡晚超过 30 分钟
    nonisolated static func isLateBedtime(actualStart: Date?, plannedBedMin: Int, calendar: Calendar = .current) -> Bool {
        guard let actualStart else { return false }
        let actualMin = minutesOfDay(from: actualStart, calendar: calendar)
        // 把晚上 18:00 作为一晚原点（0...1439），方便跨午夜比较
        let shiftedActual = (actualMin - 18 * 60 + 1440) % 1440
        let shiftedPlanned = (plannedBedMin - 18 * 60 + 1440) % 1440
        return (shiftedActual - shiftedPlanned) > 30
    }

    func updateBedTime(_ newBedMin: Int) {
        sleepBedMin = newBedMin
        sleepGoalMin = Self.clampSleepGoalMin(Self.sleepDurationMinutes(bedMin: sleepBedMin, wakeMin: sleepWakeMin))
    }

    func updateWakeTime(_ newWakeMin: Int) {
        sleepWakeMin = newWakeMin
        sleepGoalMin = Self.clampSleepGoalMin(Self.sleepDurationMinutes(bedMin: sleepBedMin, wakeMin: sleepWakeMin))
    }

    private var readTypes: Set<HKObjectType> {
        var set: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.stepCount),
            HKQuantityType(.heartRate),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.appleExerciseTime),
            HKQuantityType(.vo2Max),
            HKQuantityType(.oxygenSaturation),
            HKQuantityType(.dietaryProtein),
            HKQuantityType(.timeInDaylight),
            HKQuantityType(.dietaryWater),
            HKQuantityType(.headphoneAudioExposure),
            HKCategoryType(.headphoneAudioExposureEvent),
            HKCategoryType(.sleepAnalysis),
        ]
        if #available(iOS 18.0, *) {
            set.insert(HKObjectType.stateOfMindType())
        }
        return set
    }

    private var shareTypes: Set<HKSampleType> {
        var set: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.dietaryWater),
        ]
        if #available(iOS 18.0, *) {
            set.insert(HKObjectType.stateOfMindType())
        }
        return set
    }

    func connect() async -> Bool {
        guard available else { return false }
        let read = readTypes
        let share = shareTypes
        do {
            try await hk.requestAuthorization(toShare: share, read: read)
            connected = true
            UserDefaults.standard.set(true, forKey: "xt.health")
            UserDefaults.standard.set(true, forKey: "xt.health2")
            await loadToday(force: true)
            return true
        } catch { return false }
    }

    // 心率需要的权限：没问过就问一次（已经问过不会再弹）
    func ensureHeart() async -> Bool {
        guard available else { return false }
        let share = shareTypes
        let read = readTypes
        if let st = try? await hk.statusForAuthorizationRequest(toShare: share, read: read), st == .unnecessary {
            if !connected { connected = true; UserDefaults.standard.set(true, forKey: "xt.health") }
            return true
        }
        return await connect()
    }

    /// 耳机分贝只读权限补申请：老用户之前连过 Apple 健康时未申请这两个类型，首次记录训练音乐时静默补问一次
    func ensureHeadphoneAudioPermission() async {
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard available, !DemoMode.active, !isUnitTest else { return }
        let read: Set<HKObjectType> = [
            HKQuantityType(.headphoneAudioExposure),
            HKCategoryType(.headphoneAudioExposureEvent),
        ]
        guard let st = try? await hk.statusForAuthorizationRequest(toShare: [], read: read),
              st == .shouldRequest else { return }
        _ = try? await hk.requestAuthorization(toShare: [], read: read)
    }

    func load(month: Date) async {
        guard connected, available else { days = [:]; return }
        loading = true
        defer { loading = false }
        days = await fetch(month: month)
    }

    // MARK: - 首页睡眠 & 步数数据（全部以 Apple 健康为准，60 秒节流 + 5 分钟详情缓存 + 后台处理样本）

    func resetThrottleForTesting() {
        lastLoadAt = nil
        steps30Cache = nil
        sleep30Cache = nil
        sleep7Cache = nil
        todayFetcherOverride = nil
        nowProvider = Date.init
    }

    /// 供详情页在推入瞬间同步读取内存缓存（5 分钟内直接用，避免动画中途空态跳变）
    func cachedSteps(days count: Int) -> [(String, Double)]? {
        let n = max(1, count)
        if DemoMode.active { return demoSteps(days: n) }
        let now = nowProvider()
        if let c = steps30Cache, now.timeIntervalSince(c.at) < Self.detailCacheTTL, c.rows.count >= min(n, 1) {
            return Array(c.rows.suffix(n))
        }
        return nil
    }

    func cachedSleep(days count: Int) -> [SleepNight]? {
        let n = max(1, count)
        if DemoMode.active { return demoSleepNights(days: n) }
        let now = nowProvider()
        if let c = sleep30Cache, now.timeIntervalSince(c.at) < Self.detailCacheTTL {
            return Array(c.nights.suffix(n))
        }
        if n <= 7 {
            if let c = sleep7Cache, now.timeIntervalSince(c.at) < Self.detailCacheTTL {
                return Array(c.nights.suffix(n))
            }
            if !today.recentNights.isEmpty {
                return Array(today.recentNights.suffix(n))
            }
        }
        return nil
    }

    private static func makeTodaySnapshot(steps st: [(String, Double)], nights sl: [SleepNight], todayKey: String = Day.today) -> TodaySnapshot {
        let yestKey = Day.add(todayKey, -1)
        let latest = sl.last.flatMap { $0.asleep > 0 ? $0 : nil }
        return TodaySnapshot(
            todaySteps: st.first(where: { $0.0 == todayKey })?.1,
            yesterdaySteps: st.first(where: { $0.0 == yestKey })?.1,
            lastNight: latest,
            recentNights: sl
        )
    }

    func loadToday(force: Bool = false) async {
        let now = nowProvider()
        if !force, let t = lastLoadAt, now.timeIntervalSince(t) < Self.todayThrottleSeconds {
            return
        }

        if let fetcher = todayFetcherOverride {
            lastLoadAt = now
            let (st, sl) = await fetcher()
            if !sl.isEmpty {
                sleep7Cache = (at: now, nights: Array(sl.suffix(7)))
            }
            let snap = Self.makeTodaySnapshot(steps: st, nights: sl)
            if today != snap {
                today = snap
            }
            return
        }

        if DemoMode.active {
            if DemoMode.screen != "me" && DemoMode.screen != "me-calendar" && !connected {
                connected = true
            }
            let demoNights30 = demoSleepNights(days: 30)
            let demoNights7 = Array(demoNights30.suffix(7))
            let demoSteps30 = demoSteps(days: 30)
            sleep30Cache = (at: now, nights: demoNights30)
            sleep7Cache = (at: now, nights: demoNights7)
            steps30Cache = (at: now, rows: demoSteps30)
            lastLoadAt = now
            let snap = TodaySnapshot(
                todaySteps: 8432,
                yesterdaySteps: 7229,
                lastNight: demoNights7.last,
                recentNights: demoNights7
            )
            if today != snap {
                today = snap
            }
            return
        }

        guard connected, available else {
            let empty = TodaySnapshot()
            if today != empty { today = empty }
            return
        }

        lastLoadAt = now
        BugLog.add("Health loadToday(force: \(force))")
        async let stepList = steps(days: 2, force: force)
        async let sleepList = sleep(days: 7, force: force)
        let (st, sl) = await (stepList, sleepList)
        sleep7Cache = (at: now, nights: sl)
        let snap = Self.makeTodaySnapshot(steps: st, nights: sl)
        if today != snap {
            today = snap
        }
    }

    /// 纯计算（后台线程调用）：按天顺序组装步数数组
    nonisolated static func buildStepRows(byDay: [String: Double], days count: Int, todayKey: String) -> [(String, Double)] {
        (0..<count).reversed().compactMap { back in
            let d = Day.add(todayKey, -back)
            return byDay[d].map { (d, $0) }
        }
    }

    /// 纯计算（后台线程调用）：过滤入睡状态并按夜晚聚合重叠区间
    nonisolated static func processSleepSamples(
        _ rawSamples: [(start: Date, end: Date, value: Int)],
        days targetDays: [String],
        calendar: Calendar = .current
    ) -> [SleepNight] {
        let asleepSet = HKCategoryValueSleepAnalysis.allAsleepValues
        func nights(_ keep: (HKCategoryValueSleepAnalysis) -> Bool) -> [SleepNight] {
            let spans: [(Date, Date)] = rawSamples.compactMap { s in
                guard let val = HKCategoryValueSleepAnalysis(rawValue: s.value), keep(val), s.end > s.start else { return nil }
                return (s.start, s.end)
            }
            return aggregateSleepNights(from: spans, days: targetDays, calendar: calendar)
        }
        let asleep = nights { asleepSet.contains($0) }
        guard rawSamples.contains(where: { $0.value == HKCategoryValueSleepAnalysis.inBed.rawValue }) else { return asleep }
        // 有的手环 App 只写「卧床」：那一晚完全没有睡着的记录时才用它
        let inBed = nights { $0 == .inBed }
        return zip(asleep, inBed).map { $0.asleep > 0 ? $0 : $1 }
    }

    /// 过去 N 天每日步数（旧 → 新，使用 HKStatisticsCollectionQueryDescriptor 自动去重 iPhone & Watch）
    func steps(days count: Int, force: Bool = false) async -> [(String, Double)] {
        let n = max(1, count)
        if DemoMode.active {
            return demoSteps(days: n)
        }
        if !force, let cached = cachedSteps(days: n) {
            return cached
        }
        guard connected, available else { return [] }
        let cal = Calendar.current
        let todayKey = Day.today
        let todayStart = cal.startOfDay(for: Date())
        guard let start = cal.date(byAdding: .day, value: -(n - 1), to: todayStart) else { return [] }
        let end = Date()
        let store = hk

        let rows: [(String, Double)] = await Task.detached(priority: .userInitiated) {
            let pred = HKQuery.predicateForSamples(withStart: start, end: end)
            let sq = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: pred),
                options: .cumulativeSum,
                anchorDate: start,
                intervalComponents: DateComponents(day: 1)
            )
            var byDay: [String: Double] = [:]
            if let coll = try? await sq.result(for: store) {
                coll.enumerateStatistics(from: start, to: end) { s, _ in
                    if let val = s.sumQuantity()?.doubleValue(for: .count()), val > 0 {
                        byDay[Day.str(s.startDate)] = val
                    }
                }
            }
            return Health.buildStepRows(byDay: byDay, days: n, todayKey: todayKey)
        }.value

        if n >= 30 {
            steps30Cache = (at: nowProvider(), rows: rows)
        }
        return rows
    }

    /// 过去 N 晚睡眠汇总（旧 → 新，前一天 18:00 到当天 18:00，只算 allAsleepValues 并合并重叠时间段）
    func sleep(days count: Int, force: Bool = false) async -> [SleepNight] {
        let n = max(1, count)
        if DemoMode.active {
            return demoSleepNights(days: n)
        }
        if !force, let cached = cachedSleep(days: n) {
            return cached
        }
        guard connected, available else { return [] }
        let cal = Calendar.current
        let todayKey = Day.today
        let targetDays = (0..<n).reversed().map { Day.add(todayKey, -$0) }
        guard let firstDay = targetDays.first else { return [] }
        let firstWake = Day.date(firstDay)
        let queryStart = cal.date(byAdding: .day, value: -1, to: firstWake) ?? firstWake.addingTimeInterval(-86400)
        let queryEnd = Date()
        let store = hk

        let nights: [SleepNight] = await Task.detached(priority: .userInitiated) {
            let pred = HKQuery.predicateForSamples(withStart: queryStart, end: queryEnd)
            let q = HKSampleQueryDescriptor(
                predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            let samples = (try? await q.result(for: store)) ?? []
            // iPhone 自己记的「卧床」只是没碰手机，不当睡眠；手环 App 写的才留着
            let raw = samples
                .filter { $0.value != HKCategoryValueSleepAnalysis.inBed.rawValue || !$0.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple") }
                .map { (start: $0.startDate, end: $0.endDate, value: $0.value) }
            return Health.processSleepSamples(raw, days: targetDays, calendar: cal)
        }.value

        let now = nowProvider()
        if n >= 30 {
            sleep30Cache = (at: now, nights: nights)
            sleep7Cache = (at: now, nights: Array(nights.suffix(7)))
        } else if n >= 7 {
            sleep7Cache = (at: now, nights: Array(nights.suffix(7)))
        }
        return nights
    }

    private func demoSteps(days count: Int) -> [(String, Double)] {
        let today = DemoMode.fixedToday
        let preset: [Double] = [
            6820, 9150, 10420, 8110, 7490, 11230, 9870, 6450, 10890, 9320,
            8760, 12140, 7950, 10200, 8640, 9540, 11050, 7280, 10610, 8990,
            9410, 10120, 8340, 11480, 6910, 9650, 10540, 8180, 7229, 8432,
        ]
        let slice = Array(preset.suffix(count))
        let total = slice.count
        return slice.enumerated().map { idx, val in
            let back = total - 1 - idx
            return (Day.add(today, -back), val)
        }
    }

    private func demoSleepNights(days count: Int) -> [SleepNight] {
        let today = DemoMode.fixedToday
        let cal = Calendar.current
        // 最后 7 晚严格遵循规格：6.1 / 6.8 / 5.6 / 7.2 / 6.6 / 6.3 / 7.4 小时，昨晚 23:40 – 07:04
        let recent7: [(hours: Double, bedH: Int, bedM: Int)] = [
            (6.1, 0, 25),
            (6.8, 23, 50),
            (5.6, 0, 45),
            (7.2, 23, 25),
            (6.6, 23, 55),
            (6.3, 0, 15),
            (7.4, 23, 40),
        ]
        let older: [(hours: Double, bedH: Int, bedM: Int)] = [
            (7.5, 23, 20), (6.9, 23, 45), (7.8, 23, 10), (6.4, 0, 10), (7.1, 23, 35),
            (8.1, 23, 05), (6.7, 23, 55), (7.3, 23, 20), (6.2, 0, 20), (7.6, 23, 15),
            (8.0, 23, 15), (6.5, 0, 05), (7.0, 23, 30), (7.4, 23, 25), (6.8, 23, 45),
            (8.2, 23, 00), (6.9, 23, 40), (7.1, 23, 30), (6.0, 0, 30), (7.5, 23, 20),
            (7.2, 23, 30), (6.7, 23, 50), (7.9, 23, 10),
        ]
        let all = older + recent7
        let slice = Array(all.suffix(count))
        let total = slice.count
        return slice.enumerated().map { idx, item in
            let back = total - 1 - idx
            let day = Day.add(today, -back)
            let wakeDay = Day.date(day)
            let bedBaseDay = item.bedH >= 18
                ? (cal.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay.addingTimeInterval(-86400))
                : wakeDay
            let start = cal.date(bySettingHour: item.bedH, minute: item.bedM, second: 0, of: bedBaseDay) ?? bedBaseDay
            let asleepSec = (item.hours * 3600).rounded()
            let end = start.addingTimeInterval(asleepSec)
            return SleepNight(day: day, asleep: asleepSec, start: start, end: end)
        }
    }

    // 读某个月的数据，不改动页面上正在显示的月份（月份对比用）
    func fetch(month: Date) async -> [String: DayAct] {
        guard connected, available else { return [:] }
        let cal = Calendar.current
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let end = cal.date(byAdding: .month, value: 1, to: start) else { return [:] }
        var out: [String: DayAct] = [:]
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        let wq = HKSampleQueryDescriptor(predicates: [.workout(pred)], sortDescriptors: [SortDescriptor(\.startDate)])
        if let ws = try? await wq.result(for: hk) {
            for w in ws {
                let k = Day.str(w.startDate)
                var a = out[k] ?? DayAct()
                a.minutes += w.duration / 60
                a.kcal += w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
                a.types.append(Health.name(w.workoutActivityType))
                a.count += 1
                out[k] = a
            }
        }
        let sq = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: pred),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        if let coll = try? await sq.result(for: hk) {
            coll.enumerateStatistics(from: start, to: end) { s, _ in
                let n = s.sumQuantity()?.doubleValue(for: .count()) ?? 0
                if n > 0 { out[Day.str(s.startDate), default: DayAct()].steps = n }
            }
        }
        return out
    }

    // 某段时间里 Apple 健康的心率（手表、耳机、手环 App 写进去的都算）
    func heart(_ a: Date, _ b: Date) async -> [HRPoint] {
        guard connected, available else { return [] }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: a, end: b))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        let unit = HKUnit.count().unitDivided(by: .minute())
        let ss = (try? await q.result(for: hk)) ?? []
        return ss.map { HRPoint(t: $0.startDate.timeIntervalSince1970, v: Int($0.quantity.doubleValue(for: unit).rounded())) }
    }

    // 最近的心率是哪些设备测的：手表 / 耳机 / 手环
    func heartSources() async -> Set<String> {
        guard connected, available else { return [] }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-30 * 86400), end: nil))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 400)
        var out: Set<String> = []
        for s in (try? await q.result(for: hk)) ?? [] {
            let dev = (s.device?.name ?? "") + " " + (s.device?.model ?? "")
            if dev.contains("AirPods") || dev.contains("Beats") { out.insert("earbuds") }
            else if s.sourceRevision.productType?.contains("Watch") == true || dev.contains("Watch") { out.insert("watch") }
            else if s.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple") == false { out.insert("band") }
        }
        return out
    }

    // 每天的静息心率
    func resting(days: Int) async -> [(String, Double)] {
        guard connected, available else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date().addingTimeInterval(-Double(days) * 86400))
        let sq = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.restingHeartRate), predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .discreteAverage, anchorDate: start, intervalComponents: DateComponents(day: 1))
        var out: [(String, Double)] = []
        if let coll = try? await sq.result(for: hk) {
            coll.enumerateStatistics(from: start, to: Date()) { s, _ in
                if let v = s.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) { out.append((Day.str(s.startDate), v)) }
            }
        }
        return out
    }

    // 某段时间里 Apple 健康记的运动（起止时间）
    func workoutSpans(_ a: Date, _ b: Date) async -> [(Date, Date, String)] {
        guard connected, available else { return [] }
        let wq = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: a, end: b))], sortDescriptors: [SortDescriptor(\.startDate)])
        return ((try? await wq.result(for: hk)) ?? []).map { ($0.startDate, $0.endDate, Health.name($0.workoutActivityType)) }
    }

    // 近 7 天日照时间、饮水量、睡眠时长快照（PR 3 体检解读与 8 周改善计划本地使用，不上传）
    func fetchHealthLabSnapshot() async -> HealthKitSnapshot {
        if DemoMode.active && FeatureFlags.healthLab {
            return HealthKitSnapshot(avgDaylightMinutes7d: 12, avgWaterML7d: 1450, avgSleepHours7d: 6.8)
        }
        guard connected, available else { return HealthKitSnapshot() }
        let cal = Calendar.current
        let end = Day.nowDate
        let start = cal.startOfDay(for: end.addingTimeInterval(-7 * 86400))
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)

        var snap = HealthKitSnapshot()

        // 1. 日照时间（分钟/天）
        let sunQ = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.timeInDaylight), predicate: pred),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        if let coll = try? await sunQ.result(for: hk) {
            var vals: [Double] = []
            coll.enumerateStatistics(from: start, to: end) { s, _ in
                if let m = s.sumQuantity()?.doubleValue(for: .minute()), m > 0 { vals.append(m) }
            }
            if !vals.isEmpty {
                snap.avgDaylightMinutes7d = vals.reduce(0, +) / 7.0
            }
        }

        // 2. 饮水量（mL/天）
        let waterQ = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.dietaryWater), predicate: pred),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        if let coll = try? await waterQ.result(for: hk) {
            var vals: [Double] = []
            coll.enumerateStatistics(from: start, to: end) { s, _ in
                if let ml = s.sumQuantity()?.doubleValue(for: .literUnit(with: .milli)), ml > 0 { vals.append(ml) }
            }
            if !vals.isEmpty {
                snap.avgWaterML7d = vals.reduce(0, +) / Double(vals.count)
            }
        }

        // 3. 睡眠时长（小时/天）
        let sleepQ = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        if let samples = try? await sleepQ.result(for: hk), !samples.isEmpty {
            let asleepSet = HKCategoryValueSleepAnalysis.allAsleepValues
            var sec = 0.0
            for s in samples {
                if let val = HKCategoryValueSleepAnalysis(rawValue: s.value), asleepSet.contains(val) {
                    sec += max(0, s.endDate.timeIntervalSince(s.startDate))
                }
            }
            if sec > 0 {
                snap.avgSleepHours7d = (sec / 3600.0) / 7.0
            }
        }

        return snap
    }

    static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .traditionalStrengthTraining, .functionalStrengthTraining: return String(localized: "Strength")
        case .mixedCardio: return String(localized: "Mixed Cardio")
        case .highIntensityIntervalTraining: return "HIIT"
        case .walking: return String(localized: "Walk")
        case .running: return String(localized: "Run")
        case .cycling: return String(localized: "Cycling")
        case .yoga: return String(localized: "Yoga")
        case .swimming: return String(localized: "Swim")
        case .elliptical: return String(localized: "Elliptical")
        case .rowing: return String(localized: "Rowing")
        case .stairClimbing, .stairs: return String(localized: "Stairs")
        case .coreTraining: return String(localized: "Core")
        case .flexibility: return String(localized: "Stretch")
        case .hiking: return String(localized: "Hike")
        case .jumpRope: return String(localized: "Jump Rope")
        case .dance, .socialDance, .cardioDance: return String(localized: "Dance")
        case .basketball: return String(localized: "Basketball")
        case .badminton: return String(localized: "Badminton")
        default: return String(localized: "Activity")
        }
    }
}

// 「我」页面的运动记录：大月份标题 + 三数一行 + 整格标红日历 + 底部两行（照 me-calendar.png）
struct ActivityCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var health = Health.shared
    @State private var month: Date = DemoMode.active ? Day.date(DemoMode.fixedToday) : Date()
    @State private var denied = false
    @State private var picking = false
    @State private var comparing = false
    @State private var prevMonthHealthDays: [String: DayAct] = [:]

    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; return c }()

    private func monthDays(for base: Date) -> [String] {
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: base)),
              let range = cal.range(of: .day, in: .month, for: start) else { return [] }
        return range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: start).map { Day.str($0) } }
    }

    private var monthDays: [String] { monthDays(for: month) }

    private var prevMonthDate: Date {
        cal.date(byAdding: .month, value: -1, to: month) ?? month
    }

    private var lead: Int {
        guard let first = monthDays.first else { return 0 }
        return (cal.component(.weekday, from: Day.date(first)) + 5) % 7
    }

    private var isNextDisabled: Bool {
        Day.str(month).prefix(7) >= Day.today.prefix(7)
    }

    var body: some View {
        let days = monthDays
        let byDay = Dictionary(grouping: store.workouts, by: \.date)
        let stats = summary(days, byDay, healthDays: health.days)
        let prevStats = summary(monthDays(for: prevMonthDate), byDay, healthDays: prevMonthHealthDays)
        let hasKcal = stats.kcal > 0

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                // 1. 头部：左边大月份标题 + 年份副标题，右边两个 32pt 圆按钮
                HStack(alignment: .center, spacing: 12) {
                    Button {
                        Haptic.tap()
                        picking = true
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(monthBigTitle)
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(monthSubtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    HStack(spacing: 10) {
                        Button {
                            Haptic.tap()
                            shift(-1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptic.tap()
                            shift(1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .disabled(isNextDisabled)
                        .opacity(isNextDisabled ? 0.3 : 1)
                    }
                }

                // 2. 数字行：左对齐一行，竖分隔线分隔，下面一条 0.5pt 横线
                HStack(alignment: .center, spacing: 0) {
                    statColumn(
                        value: "\(stats.days)",
                        unit: AppLang.isChinese ? "天" : "d",
                        label: AppLang.isChinese ? "运动天数" : String(localized: "Active Days"),
                        compact: hasKcal
                    )
                    verticalDivider
                    statColumn(
                        value: "\(stats.count)",
                        unit: AppLang.isChinese ? "次" : "",
                        label: AppLang.isChinese ? "训练次数" : String(localized: "Workouts"),
                        compact: hasKcal
                    )
                    .padding(.leading, 12)
                    verticalDivider
                    statColumn(
                        value: "\(Int(stats.minutes))",
                        unit: AppLang.isChinese ? "分钟" : String(localized: "min"),
                        label: AppLang.isChinese ? "总时长" : String(localized: "Duration"),
                        compact: hasKcal
                    )
                    .padding(.leading, 12)
                    if hasKcal {
                        verticalDivider
                        statColumn(
                            value: "\(Int(stats.kcal))",
                            unit: String(localized: "kcal"),
                            label: String(localized: "Calories Burned"),
                            compact: true
                        )
                        .padding(.leading, 10)
                    }
                }
                .padding(.bottom, 2)

                GlassDivider()

                // 3. 日历（无灰底框、单字星期头、36pt 圆格、练过整格填色、今天描边）
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(weekdayHeaders, id: \.self) { w in
                            Text(w)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                        ForEach(0..<lead, id: \.self) { _ in
                            Color.clear.frame(height: 36)
                        }
                        ForEach(days, id: \.self) { d in
                            dayCell(d, byDay)
                        }
                    }

                    // 右下角图例
                    HStack(spacing: 12) {
                        Spacer()
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Theme.accent)
                                .frame(width: 6, height: 6)
                            Text(AppLang.isChinese ? "练过" : "Trained")
                        }
                        HStack(spacing: 4) {
                            Circle()
                                .strokeBorder(Theme.accent, lineWidth: 1.2)
                                .frame(width: 7, height: 7)
                            Text(AppLang.isChinese ? "今天" : "Today")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 14)

            // 4. 底部两行（与卡片同宽，0.5pt 分隔线，行高 52）
            GlassDivider()

            Button {
                Haptic.tap()
                comparing = true
            } label: {
                HStack(spacing: 8) {
                    Text(String(localized: "Month Comparison"))
                        .font(.system(size: 16))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(prevMonthBadge(daysCount: prevStats.days))
                        .font(.system(size: 15))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(.tertiaryLabel))
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !health.connected {
                GlassDivider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(AppLang.isChinese ? "Apple 健康" : "Apple Health")
                            .font(.system(size: 16))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button {
                            Haptic.tap()
                            Task {
                                denied = !(await health.connect())
                                await health.load(month: month)
                                prevMonthHealthDays = await health.fetch(month: prevMonthDate)
                            }
                        } label: {
                            Text(AppLang.isChinese ? "连接" : "Connect")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(minHeight: 52)

                    if denied {
                        Text(String(localized: "Couldn't connect. Enable permissions in Settings → Health → Data Access & Devices → X Training."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 12)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .sheet(isPresented: $picking) {
            MonthPicker(month: String(Day.str(month).prefix(7))) { m in
                withAnimation(.snappy) { month = Day.date(m + "-01") }
            }
            .presentationDetents([.height(320)])
        }
        .sheet(isPresented: $comparing) { MonthCompare(a: String(Day.str(month).prefix(7))) }
        .task(id: Day.str(month).prefix(7) + (health.connected ? "1" : "0")) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await health.load(month: month)
            prevMonthHealthDays = await health.fetch(month: prevMonthDate)
        }
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(width: 0.5, height: 34)
    }

    private func statColumn(value: String, unit: String, label: String, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: compact ? 22 : 28, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var weekdayHeaders: [String] {
        if AppLang.isChinese {
            return ["一", "二", "三", "四", "五", "六", "日"]
        }
        let syms = Calendar.current.veryShortWeekdaySymbols
        guard syms.count == 7 else { return syms }
        return Array(syms[1...]) + [syms[0]]
    }

    private var monthBigTitle: String {
        let m = cal.component(.month, from: month)
        if AppLang.isChinese { return "\(m)月" }
        return month.formatted(.dateTime.month(.wide))
    }

    private var monthSubtitle: String {
        let y = cal.component(.year, from: month)
        return AppLang.isChinese ? "\(y) · 运动记录" : "\(y) · Activity"
    }

    private func prevMonthBadge(daysCount: Int) -> String {
        let m = cal.component(.month, from: prevMonthDate)
        if AppLang.isChinese {
            return "\(m)月 \(daysCount) 天"
        }
        let label = prevMonthDate.formatted(.dateTime.month(.abbreviated))
        return "\(label) \(daysCount)d"
    }

    private func shift(_ n: Int) {
        if let m = cal.date(byAdding: .month, value: n, to: month) { withAnimation(.snappy) { month = m } }
    }

    private func summary(_ days: [String], _ byDay: [String: [Workout]], healthDays: [String: DayAct]) -> (days: Int, count: Int, minutes: Double, kcal: Double) {
        var d = 0, c = 0, m = 0.0, k = 0.0
        for day in days {
            let h = healthDays[day]
            let app = byDay[day] ?? []
            let hc = h?.count ?? 0
            if hc > 0 || !app.isEmpty { d += 1 }
            c += hc > 0 ? hc : app.count
            m += h?.minutes ?? 0
            k += h?.kcal ?? 0
        }
        return (d, c, m, k)
    }

    @ViewBuilder private func dayCell(_ d: String, _ byDay: [String: [Workout]]) -> some View {
        let h = health.days[d]
        let app = byDay[d] ?? []
        let active = (h?.count ?? 0) > 0 || !app.isEmpty
        let isToday = d == Day.today
        let isFuture = d > Day.today
        let dayNum = "\(Int(d.suffix(2)) ?? 0)"
        let onFillInk: Color = Skin.current == .x ? Color(.systemBackground) : .white

        ZStack {
            if isToday {
                Circle()
                    .strokeBorder(Theme.accent, lineWidth: 1.5)
                    .frame(width: 36, height: 36)
                if active {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 29, height: 29)
                }
            } else if active {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 36, height: 36)
            }

            Text(dayNum)
                .font(.system(size: (isToday && active) ? 14 : 15, weight: (active || isToday) ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(
                    active
                        ? onFillInk
                        : (isFuture ? Color.secondary.opacity(0.55) : Color.primary)
                )
        }
        .frame(width: 36, height: 36)
        .frame(maxWidth: .infinity)
    }
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

// MARK: - PR3 心情（HKStateOfMind iOS 18+）与恢复参考（HRV / 静息心率 / 睡眠）

struct RecoveryBaselineMetrics {
    var lastSleepMin: Double?
    var avg30SleepMin: Double?
    var latestHRV: Double?
    var avg30HRV: Double?
    var latestRHR: Double?
    var avg30RHR: Double?
}

extension Health {
    /// 写入今日心境到 Apple Health（iOS 18+）
    func saveDailyMood(valence: Double, date: Date) async {
        guard available, connected else { return }
        if #available(iOS 18.0, *) {
            let clamped = max(-1.0, min(1.0, valence))
            let sample = HKStateOfMind(
                date: date,
                kind: .dailyMood,
                valence: clamped,
                labels: [],
                associations: [.fitness]
            )
            _ = try? await hk.save(sample)
        }
    }

    /// 读取今天在苹果健康（或手表「正念」）里已记的心境 valence
    func fetchTodayDailyMoodValence() async -> Double? {
        guard available, connected else { return nil }
        if #available(iOS 18.0, *) {
            let cal = Calendar.current
            let start = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: 1, to: start) ?? Date()
            let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
            let desc = HKSampleQueryDescriptor(
                predicates: [.stateOfMind(pred)],
                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
                limit: 10
            )
            guard let samples = try? await desc.result(for: hk) else { return nil }
            if let daily = samples.first(where: { $0.kind == .dailyMood }) {
                return daily.valence
            }
            return samples.first?.valence
        }
        return nil
    }

    /// 查询近 N 天某一数量类型的每日平均值或最新值
    func fetchQuantitySeries(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        days: Int,
        cumulative: Bool = false
    ) async -> [(String, Double)] {
        guard available, connected, let type = HKObjectType.quantityType(forIdentifier: identifier) else { return [] }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart) ?? todayStart
        let end = cal.date(byAdding: .day, value: 1, to: todayStart) ?? Date()
        let pred = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let options: HKStatisticsOptions = cumulative ? .cumulativeSum : .discreteAverage

        return await withCheckedContinuation { cont in
            let q = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: pred,
                options: options,
                anchorDate: start,
                intervalComponents: DateComponents(day: 1)
            )
            q.initialResultsHandler = { _, results, _ in
                var out: [(String, Double)] = []
                results?.enumerateStatistics(from: start, to: todayStart) { stats, _ in
                    let val = cumulative
                        ? stats.sumQuantity()?.doubleValue(for: unit)
                        : stats.averageQuantity()?.doubleValue(for: unit)
                    if let val, val > 0 {
                        out.append((Day.str(stats.startDate), val))
                    }
                }
                cont.resume(returning: out)
            }
            self.hk.execute(q)
        }
    }

    func fetchRecoveryBaseline() async -> RecoveryBaselineMetrics {
        guard available, connected else { return RecoveryBaselineMetrics() }
        async let hrvSeries = fetchQuantitySeries(identifier: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), days: 30)
        async let rhrSeries = fetchQuantitySeries(identifier: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), days: 30)
        let (hrv, rhr) = await (hrvSeries, rhrSeries)

        let lastSleepMin = lastNight.map { $0.asleep / 60.0 }
        let validNights = recentNights.filter { $0.asleep > 0 }
        let avgSleepMin: Double? = validNights.isEmpty ? nil : (validNights.reduce(0.0) { $0 + $1.asleep } / Double(validNights.count) / 60.0)

        let latestHRV = hrv.last?.1
        let avgHRV: Double? = hrv.isEmpty ? nil : (hrv.reduce(0.0) { $0 + $1.1 } / Double(hrv.count))
        // 手环通常不写静息心率：最近两天没有就用普通心率估
        let resting = await restingForReadiness()
        let latestRHR = resting?.latest ?? rhr.last?.1
        let avgRHR: Double? = resting?.baseline ?? (rhr.isEmpty ? nil : (rhr.reduce(0.0) { $0 + $1.1 } / Double(rhr.count)))

        return RecoveryBaselineMetrics(
            lastSleepMin: lastSleepMin,
            avg30SleepMin: avgSleepMin,
            latestHRV: latestHRV,
            avg30HRV: avgHRV,
            latestRHR: latestRHR,
            avg30RHR: avgRHR
        )
    }

    // MARK: - PR4 习惯追踪读写（HealthKit 喝水写回 + 9 项健康指标读取）

    func saveDietaryWater(ml: Double, date: Date = Date()) async {
        guard available, connected, ml > 0 else { return }
        let type = HKQuantityType(.dietaryWater)
        let qty = HKQuantity(unit: .literUnit(with: .milli), doubleValue: ml)
        let sample = HKQuantitySample(type: type, quantity: qty, start: date, end: date)
        _ = try? await hk.save(sample)
    }

    func fetchHabitHealthSnapshot() async -> HabitHealthSnapshot {
        guard available, connected else { return HabitHealthSnapshot() }
        async let water = fetchQuantitySeries(identifier: .dietaryWater, unit: .literUnit(with: .milli), days: 1, cumulative: true)
        async let active = fetchQuantitySeries(identifier: .activeEnergyBurned, unit: .kilocalorie(), days: 7, cumulative: true)
        async let exercise = fetchQuantitySeries(identifier: .appleExerciseTime, unit: .minute(), days: 7, cumulative: true)
        async let rhr = fetchQuantitySeries(identifier: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), days: 7, cumulative: false)
        async let vo2 = fetchQuantitySeries(identifier: .vo2Max, unit: HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute())), days: 30, cumulative: false)
        async let protein = fetchQuantitySeries(identifier: .dietaryProtein, unit: .gram(), days: 1, cumulative: true)

        let (w, a, e, r, v, p) = await (water, active, exercise, rhr, vo2, protein)
        return HabitHealthSnapshot(
            waterML: w.first(where: { $0.0 == Day.today })?.1 ?? 0,
            activeKcal: a.first(where: { $0.0 == Day.today })?.1 ?? 0,
            exerciseMin: e.first(where: { $0.0 == Day.today })?.1 ?? 0,
            restingHR: r.last?.1,
            vo2Max: v.last?.1,
            dietaryProteinG: p.first(where: { $0.0 == Day.today })?.1 ?? 0,
            recentActiveKcal: a.map(\.1),
            recentExerciseMin: e.map(\.1),
            recentRHR: r.map(\.1),
            recentVO2: Array(v.suffix(5).map(\.1))
        )
    }

    // MARK: - 耳机音频分贝（只读 headphoneAudioExposure + headphoneAudioExposureEvent）

    struct HeadphoneSampleInput: Equatable {
        let startDate: Date
        let endDate: Date
        let decibels: Double
    }

    /// 纯计算：按样本时长加权求平均 dB、最高 dB、≥80 dB 累计分钟；无样本返回 nil
    nonisolated static func computeHeadphoneExposure(
        samples: [HeadphoneSampleInput],
        hasHighVolumeEvent: Bool
    ) -> HeadphoneExposureSummary? {
        let valid = samples.filter { $0.decibels.isFinite && $0.decibels > 0 }
        guard !valid.isEmpty else { return nil }

        var weightedSum: Double = 0
        var totalDuration: TimeInterval = 0
        var maxDB: Double = 0
        var over80Seconds: TimeInterval = 0

        for s in valid {
            let dur = max(1, s.endDate.timeIntervalSince(s.startDate))
            weightedSum += s.decibels * dur
            totalDuration += dur
            if s.decibels > maxDB { maxDB = s.decibels }
            if s.decibels >= 80.0 {
                over80Seconds += dur
            }
        }

        let avgDB = totalDuration > 0
            ? (weightedSum / totalDuration)
            : (valid.map(\.decibels).reduce(0, +) / Double(valid.count))
        return HeadphoneExposureSummary(
            averageDB: avgDB,
            maxDB: maxDB,
            over80Minutes: over80Seconds / 60.0,
            hasHighVolumeEvent: hasHighVolumeEvent
        )
    }

    /// 查询训练时间段 [start, end] 内的耳机音量样本与「耳机音量过高」事件（无样本或未授权返回 nil）
    func fetchHeadphoneExposure(start: Date, end: Date) async -> HeadphoneExposureSummary? {
        guard available, end > start else { return nil }
        let store = hk
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        return await Task.detached(priority: .utility) {
            let qtyType = HKQuantityType(.headphoneAudioExposure)
            let qtyQuery = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: qtyType, predicate: pred)],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            let qtySamples = (try? await qtyQuery.result(for: store)) ?? []
            let unit = HKUnit.decibelAWeightedSoundPressureLevel()
            let inputs: [HeadphoneSampleInput] = qtySamples.compactMap { sample in
                let clippedStart = max(sample.startDate, start)
                let clippedEnd = min(sample.endDate, end)
                guard clippedEnd > clippedStart else { return nil }
                return HeadphoneSampleInput(
                    startDate: clippedStart,
                    endDate: clippedEnd,
                    decibels: sample.quantity.doubleValue(for: unit)
                )
            }

            let evtType = HKCategoryType(.headphoneAudioExposureEvent)
            let evtQuery = HKSampleQueryDescriptor(
                predicates: [.categorySample(type: evtType, predicate: pred)],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            let events = (try? await evtQuery.result(for: store)) ?? []
            return Health.computeHeadphoneExposure(samples: inputs, hasHighVolumeEvent: !events.isEmpty)
        }.value
    }
}

struct HabitHealthSnapshot: Equatable {
    var waterML: Double = 0
    var activeKcal: Double = 0
    var exerciseMin: Double = 0
    var restingHR: Double? = nil
    var vo2Max: Double? = nil
    var dietaryProteinG: Double = 0
    var recentActiveKcal: [Double] = []
    var recentExerciseMin: [Double] = []
    var recentRHR: [Double] = []
    var recentVO2: [Double] = []
}
