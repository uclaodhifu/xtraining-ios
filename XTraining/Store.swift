import SwiftUI
import UserNotifications

private final class DiskWriteCoordinator: @unchecked Sendable {
    private let lock = NSLock()
    private var generations: [String: Int] = [:]

    func nextGen(for key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let g = (generations[key] ?? 0) &+ 1
        generations[key] = g
        return g
    }

    func invalidateAll() {
        lock.lock()
        defer { lock.unlock() }
        for k in generations.keys {
            generations[k] = (generations[k] ?? 0) &+ 1
        }
    }

    func writeIfLatest(key: String, gen: Int, data: Data?, to defaults: UserDefaults) {
        lock.lock()
        defer { lock.unlock() }
        if generations[key] == gen, let data {
            defaults.set(data, forKey: "xt." + key)
        }
    }
}

// 所有数据存在本机（UserDefaults），改了自动防抖后台保存，切后台/退出时立即同步写完
@MainActor
final class Store: ObservableObject {
    @Published var workouts: [Workout] = [] { didSet { rev &+= 1; scheduleSave("workouts") } }
    private(set) var rev = 0     // 训练记录改一次加 1，缓存按它失效
    @Published var weights: [WeightRow] = [] { didSet { scheduleSave("weights") } }
    @Published var food: [String: [String: Meal]] = [:] { didSet { scheduleSave("food") } }
    @Published var restDays: [String] = [] { didSet { scheduleSave("restDays") } }
    @Published var doneDays: [String] = [] { didSet { scheduleSave("doneDays") } }
    @Published var cycle = Cycle() { didSet { scheduleSave("cycle") } }
    @Published var liftCharts: [String: [String]] = [:] { didSet { scheduleSave("liftCharts") } }
    @Published var follow: [String] = [] { didSet { scheduleSave("follow") } }
    @Published var avatar: Data? = nil { didSet { ud.set(avatar, forKey: "xt.avatar") } }
    @Published var nickname: String = "" { didSet { ud.set(nickname, forKey: "xt.nickname") } }
    @Published var plateCfg: [String: PlateCfg] = [:] { didSet { scheduleSave("plateCfg") } }
    @Published var machineInfo: [String: MachineInfo] = [:] { didSet { scheduleSave("machineInfo") } }
    @Published var hero: [HeroItem] = HeroItem.defaults { didSet { scheduleSave("hero") } }
    @Published var homeTiles: [String] = DataWallConfig.defaults { didSet { scheduleSave("homeTiles") } }
    @Published var supplements: [Supplement] = [] { didSet { scheduleSave("supplements") } }
    @Published var intakeLogs: [IntakeLog] = [] { didSet { rebuildIntakeIndex(); scheduleSave("intakeLogs") } }
    @Published var supplementReminders = SupplementReminderConfig() { didSet { scheduleSave("supplementReminders") } }
    @Published var labReports: [LabReport] = [] { didSet { scheduleSave("labReports") } }
    @Published var improvementPlan: HealthImprovementPlan? = nil { didSet { scheduleSave("improvementPlan") } }
    @Published var preCheckupProfile = PreCheckupProfile() { didSet { scheduleSave("preCheckupProfile") } }
    @Published var foods: [FoodItem] = [] { didSet { scheduleSave("foods") } }
    @Published var mealLog: [MealEntry] = [] { didSet { mealRev &+= 1; scheduleSave("mealLog") } }
    private(set) var mealRev = 0
    @Published var dietGoal = DietGoal() { didSet { scheduleSave("dietGoal") } }

    private let ud = UserDefaults.standard
    private var pending = Set<String>()
    private var saveTask: Task<Void, Never>? = nil
    private let diskWriter = DiskWriteCoordinator()

    private var _sortedCache: [Workout]? = nil
    private var _sortedRev = -1
    private var _allExerciseNamesCache: [String]? = nil
    private var _allExerciseNamesRev = -1
    private var _todaysCache: (rev: Int, day: String, value: [Workout])? = nil
    private var _lastTrainedByPartCache: (rev: Int, value: [String: String])? = nil
    private var _dietCacheRev = -1
    private var _dietCacheToday = ""
    private var _mealsByDayCache: [String: [MealEntry]] = [:]
    private var _dietTotalByDayCache: [String: Nutrition] = [:]
    private var _lastPortionByFoodKeyCache: [String: LastPortion] = [:]
    private var _lastPortionByNameCache: [String: LastPortion] = [:]
    private var _recentDietFoodsCache: [DietFrequentItem] = []
    private var _frequentByMealCache: [DietMeal: [DietFrequentItem]] = [:]
    private var _recent30ByMealCache: [DietMeal: [DietFrequentItem]] = [:]
    private var intakeIndex: [String: IntakeLog.Status] = [:]
    /// 默认读取 Day.today；单元测试可覆写以模拟跨天刷新缓存
    var todayProvider: () -> String = { Day.today }

    init() {
        workouts = load("workouts") ?? []
        weights = load("weights") ?? []
        food = load("food") ?? [:]
        restDays = load("restDays") ?? []
        doneDays = load("doneDays") ?? []
        cycle = load("cycle") ?? Cycle()
        liftCharts = load("liftCharts") ?? [:]
        follow = load("follow") ?? []
        avatar = ud.data(forKey: "xt.avatar")
        nickname = ud.string(forKey: "xt.nickname") ?? ""
        plateCfg = load("plateCfg") ?? [:]
        machineInfo = load("machineInfo") ?? [:]
        hero = load("hero") ?? HeroItem.defaults
        homeTiles = DataWallConfig.sanitize(load("homeTiles"))
        supplements = load("supplements") ?? []
        intakeLogs = load("intakeLogs") ?? []
        rebuildIntakeIndex()
        supplementReminders = load("supplementReminders") ?? SupplementReminderConfig()
        labReports = load("labReports") ?? []
        improvementPlan = load("improvementPlan")
        preCheckupProfile = load("preCheckupProfile") ?? PreCheckupProfile()
        foods = load("foods") ?? []
        mealLog = load("mealLog") ?? []
        dietGoal = load("dietGoal") ?? DietGoal()
        migrateLegacyLbStorageIfNeeded()
        backfillMissedIntakes()
        if !pending.isEmpty {
            flushSaves()
        }
    }

    /// 兼容老版本：若老用户此前在旧版“把记录原地转成 lb”模式下存过数据，一次性无损迁移回内部 kg 存储
    private func migrateLegacyLbStorageIfNeeded() {
        guard !ud.bool(forKey: WU.storageV2Key) else { return }
        if ud.string(forKey: WU.key) == "lb" {
            if !workouts.isEmpty {
                workouts = workouts.map { w in
                    var w = w
                    for i in w.exercises.indices {
                        for k in w.exercises[i].sets.indices {
                            let raw = w.exercises[i].sets[k].w
                            if let v = Double(raw), v > 0 {
                                w.exercises[i].sets[k].w = WU.storeKgString(WU.toKg(v, fromLb: true))
                            }
                        }
                    }
                    return w
                }
            }
            if !plateCfg.isEmpty {
                plateCfg = plateCfg.mapValues { c in
                    var c = c
                    c.kg = WU.plate(c.kg, toLb: false)
                    c.base = (WU.toKg(c.base, fromLb: true) * 100).rounded() / 100
                    return c
                }
            }
            if let d = ud.data(forKey: "xt.targets"),
               let t = try? JSONDecoder().decode([String: Double].self, from: d),
               let nd = try? JSONEncoder().encode(t.mapValues { (WU.toKg($0, fromLb: true) * 100).rounded() / 100 }) {
                ud.set(nd, forKey: "xt.targets")
            }
            if !AnchorStore.shared.anchors.isEmpty {
                AnchorStore.shared.anchors = AnchorStore.shared.anchors.map { a in
                    var a = a
                    if let v = Double(a.kg), v > 0 {
                        a.kg = WU.storeKgString(WU.toKg(v, fromLb: true))
                    }
                    return a
                }
            }
        }
        ud.set(true, forKey: WU.storageV2Key)
    }

    private func scheduleSave(_ key: String) {
        pending.insert(key)
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.commitPendingInBackground()
        }
    }

    private func makeEncoder(for key: String) -> (() -> Data?)? {
        switch key {
        case "workouts": let v = workouts; return { try? JSONEncoder().encode(v) }
        case "weights": let v = weights; return { try? JSONEncoder().encode(v) }
        case "food": let v = food; return { try? JSONEncoder().encode(v) }
        case "restDays": let v = restDays; return { try? JSONEncoder().encode(v) }
        case "doneDays": let v = doneDays; return { try? JSONEncoder().encode(v) }
        case "cycle": let v = cycle; return { try? JSONEncoder().encode(v) }
        case "liftCharts": let v = liftCharts; return { try? JSONEncoder().encode(v) }
        case "follow": let v = follow; return { try? JSONEncoder().encode(v) }
        case "plateCfg": let v = plateCfg; return { try? JSONEncoder().encode(v) }
        case "machineInfo": let v = machineInfo; return { try? JSONEncoder().encode(v) }
        case "hero": let v = hero; return { try? JSONEncoder().encode(v) }
        case "homeTiles": let v = homeTiles; return { try? JSONEncoder().encode(v) }
        case "supplements": let v = supplements; return { try? JSONEncoder().encode(v) }
        case "intakeLogs": let v = intakeLogs; return { try? JSONEncoder().encode(v) }
        case "supplementReminders": let v = supplementReminders; return { try? JSONEncoder().encode(v) }
        case "labReports": let v = labReports; return { try? JSONEncoder().encode(v) }
        case "improvementPlan": let v = improvementPlan; return { try? JSONEncoder().encode(v) }
        case "preCheckupProfile": let v = preCheckupProfile; return { try? JSONEncoder().encode(v) }
        case "foods": let v = foods; return { try? JSONEncoder().encode(v) }
        case "mealLog": let v = mealLog; return { try? JSONEncoder().encode(v) }
        case "dietGoal": let v = dietGoal; return { try? JSONEncoder().encode(v) }
        default: return nil
        }
    }

    private func commitPendingInBackground() {
        let keys = pending
        pending.removeAll()
        guard !keys.isEmpty else { return }

        var jobs: [(key: String, gen: Int, encode: () -> Data?)] = []
        jobs.reserveCapacity(keys.count)
        for key in keys {
            guard let enc = makeEncoder(for: key) else { continue }
            jobs.append((key: key, gen: diskWriter.nextGen(for: key), encode: enc))
        }
        guard !jobs.isEmpty else { return }

        let defaults = ud
        let writer = diskWriter
        Task.detached(priority: .utility) {
            for job in jobs {
                let data = job.encode()
                writer.writeIfLatest(key: job.key, gen: job.gen, data: data, to: defaults)
            }
        }
    }

    /// 立刻把所有待存盘的改动同步写进 UserDefaults（切后台、退出、导入备份、清空数据、单元测试用）
    func flushSaves() {
        saveTask?.cancel()
        saveTask = nil
        let keys = pending
        pending.removeAll()
        guard !keys.isEmpty else { return }

        for key in keys {
            guard let enc = makeEncoder(for: key) else { continue }
            let gen = diskWriter.nextGen(for: key)
            let data = enc()
            diskWriter.writeIfLatest(key: key, gen: gen, data: data, to: ud)
        }
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        guard let d = ud.data(forKey: "xt." + key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    // MARK: 训练
    var sorted: [Workout] {
        if let cached = _sortedCache, _sortedRev == rev {
            return cached
        }
        let res = workouts.sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
        _sortedCache = res
        _sortedRev = rev
        return res
    }
    func upsert(_ w: Workout) {
        var w = w; w.editedAt = Date().timeIntervalSince1970
        if let i = workouts.firstIndex(where: { $0.id == w.id }) { workouts[i] = w } else { workouts.append(w) }
    }
    // 把一个动作改到某个部位：以后都按这个算，以前练过这个动作的训练也补上这个部位
    // 换显示重量单位：内部数据永远存 kg，仅切换显示单位，不改写原始记录
    func setUnit(toLb: Bool) {
        WU.setUnit(toLb ? "lb" : "kg")
        objectWillChange.send()
    }

    func switchUnit(toLb: Bool) {
        setUnit(toLb: toLb)
    }

    func setPerExerciseUnitEnabled(_ on: Bool) {
        WU.perExerciseEnabled = on
        objectWillChange.send()
    }

    func setExerciseUnit(_ u: String, for exercise: String) {
        WU.setUnit(u, for: exercise)
        objectWillChange.send()
    }

    func clearExerciseUnit(for exercise: String) {
        WU.clearUnit(for: exercise)
        objectWillChange.send()
    }

    func renameExerciseUnit(from oldName: String, to newName: String) {
        WU.renameExercise(from: oldName, to: newName)
        objectWillChange.send()
    }

    func setPart(_ name: String, _ p: String) {
        Parts.setCustom(name, p)
        var ws = workouts
        for i in ws.indices where ws[i].exercises.contains(where: { $0.name == name }) {
            if !ws[i].parts.contains(p) { ws[i].parts.append(p); ws[i].parts = Parts.all.filter { ws[i].parts.contains($0) } }
            // 这次训练里已经没有别的动作属于原来的部位了，就把那个部位去掉
            ws[i].parts = ws[i].parts.filter { q in q == p || ws[i].exercises.contains { (Parts.of($0.name) ?? "") == q } || !ws[i].exercises.contains { Parts.of($0.name) != nil } }
        }
        if ws != workouts { workouts = ws } else { objectWillChange.send() }
    }
    func delete(_ w: Workout) {
        CloudSync.shared.noteDelete([w.id]); workouts.removeAll { $0.id == w.id }
        if todays.isEmpty { doneDays.removeAll { $0 == Day.today } }   // 今天的都删了，「练完了」也撤掉
    }
    // 今天的训练（空的、一个动作都没有的不算）；按 rev 与日期缓存
    var todays: [Workout] {
        let today = todayProvider()
        if let c = _todaysCache, c.rev == rev, c.day == today {
            return c.value
        }
        let res = workouts.filter { $0.date == today && !$0.exercises.isEmpty }
        _todaysCache = (rev, today, res)
        return res
    }

    // 一次遍历 workouts 算出每个部位最后练的日期，按 rev 缓存
    var lastTrainedByPart: [String: String] {
        if let c = _lastTrainedByPartCache, c.rev == rev {
            return c.value
        }
        var out: [String: String] = [:]
        for w in workouts {
            for p in w.parts {
                if let cur = out[p] {
                    if w.date > cur { out[p] = w.date }
                } else {
                    out[p] = w.date
                }
            }
        }
        _lastTrainedByPartCache = (rev, out)
        return out
    }

    // 每个部位上次是哪天练的
    func lastTrained(_ part: String) -> String? {
        lastTrainedByPart[part]
    }
    // 某部位最近一次训练（记录页“上次练”用）
    func lastSession(_ part: String, before day: String = Day.today, skip: String? = nil) -> Workout? {
        sorted.first { $0.id != skip && $0.date <= day && $0.parts.contains(part) && !$0.exercises(of: part).isEmpty }
    }
    // 某个动作上次最后一组
    func lastSet(_ name: String) -> SetRow? {
        for w in sorted { if let x = w.exercises.first(where: { $0.name == name }), let s = x.sets.last { return s } }
        return nil
    }
    // 今天之前最近一次做这个动作时的所有组（首页「今日训练」和上次比用）
    func previousSets(_ name: String, before day: String = Day.today) -> [SetRow]? {
        for w in sorted where w.date < day {
            if let x = w.exercises.first(where: { $0.name == name }), !x.sets.isEmpty {
                return x.sets
            }
        }
        return nil
    }
    nonisolated static func previousSets(_ name: String, in workouts: [Workout], before day: String) -> [SetRow]? {
        let ws = workouts.filter { $0.date < day }.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
        for w in ws { if let x = w.exercises.first(where: { $0.name == name }), !x.sets.isEmpty { return x.sets } }
        return nil
    }
    var allExerciseNames: [String] {
        if let cached = _allExerciseNamesCache, _allExerciseNamesRev == rev {
            return cached
        }
        var seen = Set<String>(), out: [String] = []
        for w in sorted { for x in w.exercises where !x.name.isEmpty && !seen.contains(x.name) { seen.insert(x.name); out.append(x.name) } }
        _allExerciseNamesCache = out
        _allExerciseNamesRev = rev
        return out
    }

    var streak: Int {
        let days = Set(workouts.map(\.date))
        var d = Day.today
        if !days.contains(d) { d = Day.add(d, -1) }
        var n = 0
        while days.contains(d) { n += 1; d = Day.add(d, -1) }
        return n
    }
    var weekCount: Int {
        let cal = Calendar(identifier: .iso8601)
        let start = cal.dateInterval(of: .weekOfYear, for: Day.nowDate)?.start ?? Day.nowDate
        let mon = Day.str(start)
        return Set(workouts.filter { $0.date >= mon && $0.date <= Day.today }.map(\.date)).count
    }
    var sets7: Int { workouts.filter { Day.between($0.date, Day.today) < 7 }.reduce(0) { $0 + $1.setCount } }

    // MARK: 休息 / 完成
    func setRest(_ on: Bool) {
        guard on != restDays.contains(Day.today) else { return }
        restDays.removeAll { $0 == Day.today }
        if on { restDays.append(Day.today) }
    }
    func setDone(_ on: Bool) {
        doneDays.removeAll { $0 == Day.today }
        if on { doneDays.append(Day.today) }
    }

    // MARK: 体重
    func logWeight(_ kg: Double, on day: String = Day.today) {
        weights.removeAll { $0.date == day }
        weights.append(WeightRow(date: day, kg: kg))
        weights.sort { $0.date < $1.date }
    }

    // MARK: 饮食（旧版简易记录保留）
    func setMeal(_ meal: String, _ v: Meal, on day: String = Day.today) {
        var d = food[day] ?? [:]
        let t = v.t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty && (Int(v.kcal) ?? 0) <= 0 { d[meal] = nil } else { d[meal] = Meal(t: t, kcal: v.kcal) }
        food[day] = d.isEmpty ? nil : d
    }
    func lastMeal(_ meal: String) -> (String, Meal)? {
        food.keys.filter { $0 < Day.today && !(food[$0]?[meal]?.t.isEmpty ?? true) }.max().flatMap { d in food[d]?[meal].map { (d, $0) } }
    }

    // MARK: 饮食热量记录（内部测试）
    private func ensureDietCache() {
        let today = todayProvider()
        if _dietCacheRev == mealRev && _dietCacheToday == today {
            return
        }
        var byDay: [String: [MealEntry]] = [:]
        var totalByDay: [String: Nutrition] = [:]
        var lastByKey: [String: LastPortion] = [:]
        var lastByName: [String: LastPortion] = [:]
        var recentAgg: [String: (entry: MealEntry, count: Int)] = [:]
        var mealAgg: [DietMeal: [String: (entry: MealEntry, count: Int)]] = [:]
        var mealAgg30: [DietMeal: [String: (entry: MealEntry, count: Int)]] = [:]

        let cutoff60 = Day.add(today, -60)
        let cutoff30 = Day.add(today, -30)

        for entry in mealLog {
            byDay[entry.day, default: []].append(entry)
            totalByDay[entry.day] = (totalByDay[entry.day] ?? .zero) + entry.total

            let key = DietFoodKey.make(foodId: entry.foodId, name: entry.name)
            let normName = DietFoodKey.normalizedName(entry.name)
            let per100: Nutrition = entry.grams > 0
                ? entry.total.normalizedPer100(fromGrams: entry.grams)
                : entry.total
            let portion = LastPortion(
                key: key,
                foodId: entry.foodId,
                name: entry.name,
                grams: entry.grams,
                total: entry.total,
                per100: per100,
                date: entry.createdAt,
                source: entry.source,
                unitLabel: entry.unitLabel
            )

            if let cur = lastByKey[key] {
                if entry.createdAt >= cur.date {
                    lastByKey[key] = portion
                }
            } else {
                lastByKey[key] = portion
            }

            if !normName.isEmpty {
                if let cur = lastByName[normName] {
                    if entry.createdAt >= cur.date {
                        lastByName[normName] = portion
                    }
                } else {
                    lastByName[normName] = portion
                }
            }

            if let cur = recentAgg[key] {
                let newer = entry.createdAt >= cur.entry.createdAt ? entry : cur.entry
                recentAgg[key] = (newer, cur.count + 1)
            } else {
                recentAgg[key] = (entry, 1)
            }

            if entry.day >= cutoff60 && entry.day <= today {
                var bucket = mealAgg[entry.meal] ?? [:]
                if let cur = bucket[key] {
                    let newer = entry.createdAt >= cur.entry.createdAt ? entry : cur.entry
                    bucket[key] = (newer, cur.count + 1)
                } else {
                    bucket[key] = (entry, 1)
                }
                mealAgg[entry.meal] = bucket
            }

            if entry.day >= cutoff30 && entry.day <= today {
                var bucket30 = mealAgg30[entry.meal] ?? [:]
                if let cur = bucket30[key] {
                    let newer = entry.createdAt >= cur.entry.createdAt ? entry : cur.entry
                    bucket30[key] = (newer, cur.count + 1)
                } else {
                    bucket30[key] = (entry, 1)
                }
                mealAgg30[entry.meal] = bucket30
            }
        }

        for day in byDay.keys {
            byDay[day]?.sort { $0.createdAt < $1.createdAt }
        }

        func buildFrequentItem(key: String, entry: MealEntry, count: Int) -> DietFrequentItem {
            let per100 = entry.grams > 0 ? entry.total.normalizedPer100(fromGrams: entry.grams) : entry.total
            return DietFrequentItem(
                id: key,
                foodId: entry.foodId,
                name: entry.name,
                count: count,
                lastDate: entry.createdAt,
                lastGrams: entry.grams,
                lastPer100: per100,
                lastTotal: entry.total,
                source: entry.source,
                unitLabel: entry.unitLabel
            )
        }

        let recentSorted = recentAgg
            .map { buildFrequentItem(key: $0.key, entry: $0.value.entry, count: $0.value.count) }
            .sorted { $0.lastDate > $1.lastDate }
        let recentLimited = Array(recentSorted.prefix(30))

        var freqByMeal: [DietMeal: [DietFrequentItem]] = [:]
        var recent30ByMeal: [DietMeal: [DietFrequentItem]] = [:]
        for meal in DietMeal.allCases {
            let bucket = mealAgg[meal] ?? [:]
            let items = bucket
                .map { buildFrequentItem(key: $0.key, entry: $0.value.entry, count: $0.value.count) }
                .sorted {
                    if $0.count != $1.count { return $0.count > $1.count }
                    return $0.lastDate > $1.lastDate
                }
            freqByMeal[meal] = Array(items.prefix(20))

            let bucket30 = mealAgg30[meal] ?? [:]
            recent30ByMeal[meal] = bucket30.map { buildFrequentItem(key: $0.key, entry: $0.value.entry, count: $0.value.count) }
        }

        _mealsByDayCache = byDay
        _dietTotalByDayCache = totalByDay
        _lastPortionByFoodKeyCache = lastByKey
        _lastPortionByNameCache = lastByName
        _recentDietFoodsCache = recentLimited
        _frequentByMealCache = freqByMeal
        _recent30ByMealCache = recent30ByMeal
        _dietCacheRev = mealRev
        _dietCacheToday = today
    }

    var mealsByDay: [String: [MealEntry]] {
        ensureDietCache()
        return _mealsByDayCache
    }

    var dietTotalByDay: [String: Nutrition] {
        ensureDietCache()
        return _dietTotalByDayCache
    }

    var lastPortionByFoodKey: [String: LastPortion] {
        ensureDietCache()
        return _lastPortionByFoodKeyCache
    }

    var recentDietFoods: [DietFrequentItem] {
        ensureDietCache()
        return _recentDietFoodsCache
    }

    func frequentDietFoods(for meal: DietMeal) -> [DietFrequentItem] {
        ensureDietCache()
        return _frequentByMealCache[meal] ?? []
    }

    func lastPortion(foodId: UUID?, name: String) -> LastPortion? {
        ensureDietCache()
        let key = DietFoodKey.make(foodId: foodId, name: name)
        if let hit = _lastPortionByFoodKeyCache[key] {
            return hit
        }
        let norm = DietFoodKey.normalizedName(name)
        return norm.isEmpty ? nil : _lastPortionByNameCache[norm]
    }

    var dietToday: Nutrition {
        dietTotal(on: todayProvider())
    }

    func dietTotal(on day: String) -> Nutrition {
        ensureDietCache()
        return _dietTotalByDayCache[day] ?? .zero
    }

    func mealEntries(on day: String) -> [MealEntry] {
        ensureDietCache()
        return _mealsByDayCache[day] ?? []
    }

    var latestWeightKg: Double? {
        weights.sorted { $0.date < $1.date }.last?.kg
    }

    var effectiveProteinGoal: Double {
        dietGoal.effectiveProteinGoal(latestWeightKg: latestWeightKg)
    }

    var effectiveFatGoal: Double {
        dietGoal.effectiveFatGoal()
    }

    var effectiveCarbGoal: Double {
        dietGoal.effectiveCarbGoal(latestWeightKg: latestWeightKg)
    }

    /// 某天实际练过的部位（从 workouts 收集，若某条训练未填 parts 则按动作名推断）
    func trainingParts(on day: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for w in workouts where w.date == day {
            let list: [String] = w.parts.isEmpty
                ? w.exercises.compactMap { Parts.of($0.name) }
                : w.parts
            for p in list where seen.insert(p).inserted {
                result.append(p)
            }
        }
        return result
    }

    /// 某天的饮食目标（支持训练日/休息日分开）
    func dietTarget(on day: String) -> DietDayTarget {
        dietGoal.target(for: trainingParts(on: day), latestWeightKg: latestWeightKg)
    }

    /// 今日页总览底栏小胶囊文案（如「练腿日 +300」；关闭分开或休息日返回 nil）
    func dietBadgeLabel(on day: String, isChinese: Bool = AppLang.isChinese) -> String? {
        guard dietGoal.splitByTraining else { return nil }
        let parts = trainingParts(on: day)
        let target = dietGoal.target(for: parts, latestWeightKg: latestWeightKg)
        guard target.tier != .rest else { return nil }
        let title = DietTrainingTier.badgeTitle(for: parts, tier: target.tier, isChinese: isChinese)
        let d = Int(target.deltaFromRest.rounded())
        if d > 0 { return "\(title) +\(d)" }
        if d < 0 { return "\(title) \(d)" }
        return title
    }

    /// 按最近 4 周（28 天）实际训练分布计算的一周平均目标热量
    func weeklyAverageDietGoalKcal(asOf today: String? = nil) -> Double {
        guard dietGoal.splitByTraining else { return dietGoal.kcal.rounded() }
        let anchor = today ?? todayProvider()
        var sum = 0.0
        for back in 0..<28 {
            let d = Day.add(anchor, -back)
            let tier = DietTrainingTier.tier(for: trainingParts(on: d))
            sum += dietGoal.kcal(for: tier)
        }
        return (sum / 28.0).rounded()
    }

    /// 查找某个食物已存的本地照片文件名
    func foodPhotoFile(foodId: UUID?, name: String) -> String? {
        if let fid = foodId, let f = foods.first(where: { $0.id == fid }), let pf = f.photoFile, !pf.isEmpty {
            return pf
        }
        let norm = DietFoodKey.normalizedName(name)
        if !norm.isEmpty,
           let f = foods.first(where: { DietFoodKey.normalizedName($0.name) == norm }),
           let pf = f.photoFile, !pf.isEmpty {
            return pf
        }
        return nil
    }

    /// 照昨天同一餐记一份：复制昨天该餐全部条目为目标日新记录，返回新记录数组（用于撤销）
    @discardableResult
    func copyYesterdayMeal(_ meal: DietMeal, to day: String? = nil) -> [MealEntry] {
        let targetDay = day ?? todayProvider()
        let yesterday = Day.add(targetDay, -1)
        let prev = mealEntries(on: yesterday).filter { $0.meal == meal }
        guard !prev.isEmpty else { return [] }
        let now = Date()
        var created: [MealEntry] = []
        for (idx, item) in prev.enumerated() {
            let copy = MealEntry(
                id: UUID(),
                day: targetDay,
                meal: meal,
                name: item.name,
                grams: item.grams,
                total: item.total,
                foodId: item.foodId,
                source: item.source,
                createdAt: now.addingTimeInterval(Double(idx) * 0.01),
                supplementId: nil,
                unitLabel: item.unitLabel
            )
            addMealEntry(copy)
            created.append(copy)
        }
        return created
    }

    /// 蛋白建议卡推荐算法：
    /// 仅在今天、蛋白还差 ≥ 15g、还能吃 ≥ 150 kcal 时，从近 30 天该餐次吃过 ≥ 2 次的食物中，
    /// 选「每 100 kcal 蛋白最多」且按上次份量吃完不超过剩余热量的食物。
    func proteinSuggestion(on day: String, meal: DietMeal, excludingKeys: Set<String> = []) -> DietProteinSuggestion? {
        guard day == todayProvider() else { return nil }
        ensureDietCache()
        let target = dietTarget(on: day)
        let eaten = dietTotal(on: day)
        let proteinGap = target.protein - eaten.protein
        let remainingKcal = target.kcal - eaten.kcal
        guard proteinGap >= 15, remainingKcal >= 150 else { return nil }

        let candidates = (_recent30ByMealCache[meal] ?? [])
            .filter { item in
                item.count >= 2
                    && !excludingKeys.contains(item.id)
                    && item.lastTotal.kcal > 0
                    && item.lastTotal.kcal <= remainingKcal
                    && item.lastTotal.protein >= 8
                    && item.lastPer100.kcal > 0
            }
            .sorted { a, b in
                let da = a.lastPer100.protein / max(1, a.lastPer100.kcal)
                let db = b.lastPer100.protein / max(1, b.lastPer100.kcal)
                if abs(da - db) > 0.0001 { return da > db }
                if a.count != b.count { return a.count > b.count }
                return a.lastDate > b.lastDate
            }

        guard let best = candidates.first else { return nil }
        let remAfter = max(0, proteinGap - best.lastTotal.protein)
        return DietProteinSuggestion(
            foodKey: best.id,
            foodId: best.foodId,
            name: best.name,
            grams: best.lastGrams,
            nutrition: best.lastTotal,
            per100: best.lastPer100,
            photoFile: foodPhotoFile(foodId: best.foodId, name: best.name),
            meal: meal,
            remainingProteinAfter: remAfter,
            source: best.source,
            unitLabel: best.unitLabel
        )
    }

    func updateMealEntry(id: UUID, grams: Double, meal: DietMeal, createdAt: Date, unitLabel: String? = nil) {
        guard let i = mealLog.firstIndex(where: { $0.id == id }) else { return }
        let g = max(1, grams)
        let old = mealLog[i]
        let per100: Nutrition
        if let fid = old.foodId, let f = foods.first(where: { $0.id == fid }) {
            per100 = f.per
        } else if old.grams > 0 {
            per100 = old.total.normalizedPer100(fromGrams: old.grams)
        } else {
            per100 = old.total
        }
        mealLog[i].grams = g
        mealLog[i].total = per100.scaled(grams: g)
        mealLog[i].meal = meal
        mealLog[i].createdAt = createdAt
        if let unitLabel {
            mealLog[i].unitLabel = unitLabel
        }
    }

    func addMealEntry(_ entry: MealEntry) {
        mealLog.append(entry)
        // 第一次记过饮食后，若首页还没有饮食卡，自动加进去（只做一次）
        if FeatureFlags.diet && !ud.bool(forKey: "xt.homeTilesAutoDietDone") {
            ud.set(true, forKey: "xt.homeTilesAutoDietDone")
            var cur = visibleHomeTiles
            if !cur.contains("diet") && cur.count < DataWallConfig.maxCount {
                cur.append("diet")
                homeTiles = DataWallConfig.sanitize(cur)
            }
        }
    }

    func deleteMealEntry(id: UUID) {
        mealLog.removeAll { $0.id == id }
    }

    struct DeletedMealUndo {
        let entry: MealEntry
        let index: Int
    }

    func deleteMealEntryForUndo(id: UUID) -> DeletedMealUndo? {
        guard let idx = mealLog.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = mealLog.remove(at: idx)
        return DeletedMealUndo(entry: removed, index: idx)
    }

    func restoreMealEntry(_ token: DeletedMealUndo) {
        guard !mealLog.contains(where: { $0.id == token.entry.id }) else { return }
        let at = min(token.index, mealLog.count)
        mealLog.insert(token.entry, at: at)
    }

    func updateMealEntryGrams(id: UUID, grams: Double) {
        guard let i = mealLog.firstIndex(where: { $0.id == id }) else { return }
        let g = max(1, grams)
        let old = mealLog[i]
        let per100: Nutrition
        if let fid = old.foodId, let f = foods.first(where: { $0.id == fid }) {
            per100 = f.per
        } else if old.grams > 0 {
            per100 = old.total.normalizedPer100(fromGrams: old.grams)
        } else {
            per100 = old.total
        }
        mealLog[i].grams = g
        mealLog[i].total = per100.scaled(grams: g)
    }

    func upsertFood(_ item: FoodItem, photoStore: FoodPhotoStore = .shared) {
        if let i = foods.firstIndex(where: { $0.id == item.id }) {
            let oldPhoto = foods[i].photoFile
            if let oldPhoto, oldPhoto != item.photoFile {
                photoStore.delete(oldPhoto)
            }
            foods[i] = item
        } else if let i = foods.firstIndex(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }) {
            let oldPhoto = foods[i].photoFile
            if let oldPhoto, oldPhoto != item.photoFile {
                photoStore.delete(oldPhoto)
            }
            foods[i] = item
        } else {
            foods.insert(item, at: 0)
        }
    }

    /// 按 id 更新已存食物（支持改名、改营养、换照片）；若与另一条食物重名返回 false，不修改旧饮食记录名称
    @discardableResult
    func updateFood(_ item: FoodItem, photoStore: FoodPhotoStore = .shared) -> Bool {
        guard let idx = foods.firstIndex(where: { $0.id == item.id }) else { return false }
        let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let key = trimmed.lowercased()
        if foods.contains(where: {
            $0.id != item.id &&
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
        }) {
            return false
        }
        var updated = item
        updated.name = trimmed
        let old = foods[idx]
        if old.name != updated.name {
            updated.edited.insert("name")
        }
        if let oldPhoto = old.photoFile, oldPhoto != updated.photoFile {
            photoStore.delete(oldPhoto)
        }
        foods[idx] = updated
        return true
    }

    func food(byBarcode code: String) -> FoodItem? {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return foods.first { $0.barcode == cleaned }
    }

    func deleteFood(id: UUID, photoStore: FoodPhotoStore = .shared) {
        for f in foods where f.id == id {
            if let pf = f.photoFile {
                photoStore.delete(pf)
            }
        }
        foods.removeAll { $0.id == id }
    }

    struct DeletedFoodUndo {
        let food: FoodItem
        let index: Int
    }

    func deleteFoodForUndo(id: UUID) -> DeletedFoodUndo? {
        guard let idx = foods.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = foods.remove(at: idx)
        return DeletedFoodUndo(food: removed, index: idx)
    }

    func restoreFood(_ token: DeletedFoodUndo) {
        guard !foods.contains(where: { $0.id == token.food.id }) else { return }
        let at = min(token.index, foods.count)
        foods.insert(token.food, at: at)
    }

    // MARK: 追赛
    func toggleFollow(_ e: Race) {
        if follow.contains(e.id) { follow.removeAll { $0 == e.id }; Reminders.cancel(e) }
        else { follow.append(e.id); Reminders.schedule(e, confirm: true) }
    }

    // MARK: 首页身体数据卡片配置
    var visibleHomeTiles: [String] {
        DataWallConfig.sanitize(homeTiles)
    }

    func setHomeTiles(_ ids: [String]) {
        homeTiles = DataWallConfig.sanitize(ids)
    }

    func toggleHomeTile(_ id: String) {
        homeTiles = DataWallConfig.toggle(id: id, in: visibleHomeTiles)
    }

    static let autoSleepTileKey = "xt.homeTilesAutoSleepDone"

    /// 连上 Apple 健康后，首页「身体数据」里自动加一张睡眠小卡（只做一次；用户之后关掉不会再加回来）
    @discardableResult
    func autoAddSleepTileIfNeeded(healthConnected: Bool) -> Bool {
        guard healthConnected, !ud.bool(forKey: Self.autoSleepTileKey) else { return false }
        ud.set(true, forKey: Self.autoSleepTileKey)
        var cur = visibleHomeTiles
        guard !cur.contains("sleep"), cur.count < DataWallConfig.maxCount else { return false }
        cur.append("sleep")
        homeTiles = DataWallConfig.sanitize(cur)
        return true
    }

    // MARK: 补剂柜与打卡（PR 2）
    var activeSupplements: [Supplement] {
        supplements.filter(\.active)
    }

    func upsertSupplement(_ s: Supplement) {
        let isNew = !supplements.contains(where: { $0.id == s.id })
        if let i = supplements.firstIndex(where: { $0.id == s.id }) {
            supplements[i] = s
        } else {
            supplements.append(s)
        }
        // 第一次添加补剂时，若「补剂」不在首页卡片列表里，自动加到第 4 位替换「坚持」（仅执行一次，后续以用户选择为准）
        if isNew && FeatureFlags.healthLab && !ud.bool(forKey: "xt.homeTilesAutoSuppDone") {
            ud.set(true, forKey: "xt.homeTilesAutoSuppDone")
            var cur = visibleHomeTiles
            if !cur.contains("supplements") {
                if let idx = cur.firstIndex(of: "streak") {
                    cur[idx] = "supplements"
                } else if cur.count >= 4 {
                    cur.insert("supplements", at: 3)
                    cur = Array(cur.prefix(DataWallConfig.maxCount))
                } else {
                    cur.append("supplements")
                }
                homeTiles = DataWallConfig.sanitize(cur)
            }
        }
        if !DemoMode.active {
            SupplementNotifier.rescheduleAll(store: self)
            SupplementNotifier.notifyLowStockIfNeeded(s)
        }
    }

    func deleteSupplement(id: UUID) {
        supplements.removeAll { $0.id == id }
        intakeLogs.removeAll { $0.supplementId == id }
        if !DemoMode.active {
            SupplementNotifier.rescheduleAll(store: self)
        }
    }

    struct DeletedSupplementUndo {
        let supplement: Supplement
        let index: Int
        let logs: [IntakeLog]
    }

    func deleteSupplementForUndo(id: UUID) -> DeletedSupplementUndo? {
        guard let idx = supplements.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = supplements.remove(at: idx)
        let removedLogs = intakeLogs.filter { $0.supplementId == id }
        intakeLogs.removeAll { $0.supplementId == id }
        if !DemoMode.active {
            SupplementNotifier.rescheduleAll(store: self)
        }
        return DeletedSupplementUndo(supplement: removed, index: idx, logs: removedLogs)
    }

    func restoreSupplement(_ token: DeletedSupplementUndo) {
        guard !supplements.contains(where: { $0.id == token.supplement.id }) else { return }
        let at = min(token.index, supplements.count)
        supplements.insert(token.supplement, at: at)
        if !token.logs.isEmpty {
            intakeLogs.append(contentsOf: token.logs)
        }
        if !DemoMode.active {
            SupplementNotifier.rescheduleAll(store: self)
        }
    }

    func moveSupplement(id: UUID, to slot: Supplement.Slot) {
        guard let i = supplements.firstIndex(where: { $0.id == id }) else { return }
        supplements[i].slot = slot
        if !DemoMode.active {
            SupplementNotifier.rescheduleAll(store: self)
        }
    }

    private static func intakeKey(date: String, supplementId: UUID) -> String {
        "\(date)|\(supplementId.uuidString)"
    }

    private func rebuildIntakeIndex() {
        var idx: [String: IntakeLog.Status] = [:]
        idx.reserveCapacity(intakeLogs.count)
        for log in intakeLogs {
            idx[Self.intakeKey(date: log.date, supplementId: log.supplementId)] = log.status
        }
        intakeIndex = idx
    }

    func intakeStatus(for supplementId: UUID, on date: String = Day.today) -> IntakeLog.Status? {
        intakeIndex[Self.intakeKey(date: date, supplementId: supplementId)]
    }

    @discardableResult
    func setIntake(for supplementId: UUID, status: IntakeLog.Status?, on date: String = Day.today) -> MealEntry? {
        let oldStatus = intakeStatus(for: supplementId, on: date)
        guard oldStatus != status else { return nil }

        intakeLogs.removeAll { $0.date == date && $0.supplementId == supplementId }
        if let status {
            intakeLogs.append(IntakeLog(date: date, supplementId: supplementId, status: status))
        }

        var syncedMealEntry: MealEntry? = nil
        if let idx = supplements.firstIndex(where: { $0.id == supplementId }) {
            let supp = supplements[idx]
            if let rem = supp.remaining {
                let delta = max(1, Int(ceil(supp.dose)))
                if status == .taken && oldStatus != .taken {
                    supplements[idx].remaining = max(0, rem - delta)
                    if !DemoMode.active {
                        SupplementNotifier.notifyLowStockIfNeeded(supplements[idx])
                    }
                } else if oldStatus == .taken && status != .taken {
                    supplements[idx].remaining = rem + delta
                }
            }

            // 补剂柜联动饮食：打勾自动写入 1 条 MealEntry（同天同补剂不重复），取消打勾同步删除
            if status == .taken, let nut = supp.nutrition, supp.isLoggedToDiet {
                let exists = mealLog.contains { $0.day == date && $0.supplementId == supplementId }
                if !exists {
                    let entry = MealEntry(
                        day: date,
                        meal: supp.slot.mappedDietMeal,
                        name: supp.name,
                        grams: supp.estimatedDietGrams,
                        total: nut,
                        foodId: nil,
                        source: "supplement",
                        createdAt: Date(),
                        supplementId: supplementId,
                        unitLabel: supp.doseText
                    )
                    addMealEntry(entry)
                    syncedMealEntry = entry
                }
            } else if oldStatus == .taken && status != .taken {
                mealLog.removeAll { $0.day == date && $0.supplementId == supplementId }
            }
        }

        if date == Day.today,
           let slot = supplements.first(where: { $0.id == supplementId })?.slot {
            let slotItems = activeSupplements.filter { $0.slot == slot }
            if slotItems.allSatisfy({ intakeStatus(for: $0.id, on: date) != nil }) {
                UNUserNotificationCenter.current().removePendingNotificationRequests(
                    withIdentifiers: ["xt.supp.followup.\(slot.rawValue)"]
                )
            }
        }
        return syncedMealEntry
    }

    @discardableResult
    func markSlot(_ slot: Supplement.Slot, status: IntakeLog.Status, on date: String = Day.today) -> [MealEntry] {
        var created: [MealEntry] = []
        for s in activeSupplements where s.slot == slot {
            if let entry = setIntake(for: s.id, status: status, on: date) {
                created.append(entry)
            }
        }
        return created
    }

    func weeklySupplementAdherenceRate() -> Double {
        let active = activeSupplements
        guard !active.isEmpty else { return 0 }
        let today = Day.today
        var taken = 0
        var scheduled = 0
        for back in 0..<7 {
            let d = Day.add(today, -back)
            for s in active {
                if let st = intakeStatus(for: s.id, on: d) {
                    if st == .skipped { continue }
                    scheduled += 1
                    if st == .taken { taken += 1 }
                } else if d == today {
                    scheduled += 1
                }
            }
        }
        guard scheduled > 0 else { return 1.0 }
        return min(1.0, max(0.0, Double(taken) / Double(scheduled)))
    }

    /// 当天结束仍未处理的固定时段补剂，在次日启动时记为 missed
    func backfillMissedIntakes() {
        let activeFixed = activeSupplements.filter { $0.slot != .postWorkout }
        guard !activeFixed.isEmpty else { return }
        let today = Day.today
        guard intakeLogs.contains(where: { $0.date < today }) else { return }
        let yesterday = Day.add(today, -1)
        var appended = false
        var updated = intakeLogs
        for s in activeFixed {
            if !updated.contains(where: { $0.date == yesterday && $0.supplementId == s.id }) {
                updated.append(IntakeLog(date: yesterday, supplementId: s.id, status: .missed))
                appended = true
            }
        }
        if appended {
            intakeLogs = updated
        }
    }

    /// 供补剂剂量页「按体检建议」读取最近一份体检报告指标值
    func latestLabIndicatorMap() -> [String: Double] {
        guard let latest = sortedLabReports.first else { return [:] }
        var out: [String: Double] = [:]
        for item in latest.items {
            out[item.indicatorId] = item.value
        }
        return out
    }

    // MARK: 体检报告与 8 周改善计划（PR 3，仅存本机，不进 iCloud KV 以保护医疗隐私）
    var sortedLabReports: [LabReport] {
        labReports.sorted { $0.date > $1.date }
    }

    func upsertLabReport(_ r: LabReport) {
        if let i = labReports.firstIndex(where: { $0.id == r.id }) {
            labReports[i] = r
        } else {
            labReports.append(r)
        }
    }

    func deleteLabReport(id: UUID) {
        labReports.removeAll { $0.id == id }
    }

    func startImprovementPlan(_ p: HealthImprovementPlan) {
        improvementPlan = p
    }

    func togglePlanTask(_ taskId: String, on date: String = Day.today) {
        guard var p = improvementPlan else { return }
        var set = p.checkedTaskDates[date] ?? []
        if let idx = set.firstIndex(of: taskId) {
            set.remove(at: idx)
        } else {
            set.append(taskId)
        }
        p.checkedTaskDates[date] = set
        improvementPlan = p
    }

    // MARK: 从网页版备份导入
    // 宽松读取：整个备份 / 只有训练数组 都行；某一条读不了就跳过，不让整份失败
    func importBackup(_ raw: Data) throws -> (Int, Int) {
        var data = raw
        // 去掉 UTF-8 BOM 和前后的空白
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { data = data.dropFirst(3) }
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { throw ImportError.notJSON }
        let json = try JSONSerialization.jsonObject(with: Data(text[start...].utf8))
        var entries: [Any] = [], weightsRaw: [Any] = []
        if let arr = json as? [Any] { entries = arr }
        else if let obj = json as? [String: Any] {
            entries = obj["entries"] as? [Any] ?? []
            weightsRaw = obj["weights"] as? [Any] ?? []
        }
        guard !entries.isEmpty || !weightsRaw.isEmpty else { throw ImportError.empty }
        // 备份里带的手写笔迹先放回去（本机已有的不覆盖）
        if let obj = json as? [String: Any], let ink = obj["ink"] as? [String: String] {
            for (id, b64) in ink { if let d = Data(base64Encoded: b64) { InkStore.restore(id, d) } }
        }
        let dec = JSONDecoder()
        func one<T: Decodable>(_ x: Any, _ t: T.Type) -> T? {
            guard JSONSerialization.isValidJSONObject(x), let d = try? JSONSerialization.data(withJSONObject: x) else { return nil }
            return try? dec.decode(T.self, from: d)
        }
        let have = Set(workouts.map(\.id))
        var fresh: [Workout] = []
        for e in entries {
            guard var w = one(e, Workout.self) else { continue }
            // 备忘录导入的“体重”动作搬到体重记录
            let bwNames: Set<String> = ["体重", "称重", "晨重", "bodyweight", "weight", "bw"]
            for x in w.exercises where bwNames.contains(x.name.replacingOccurrences(of: " ", with: "").lowercased()) {
                if let v = x.sets.compactMap({ Double($0.w) ?? Double($0.r) }).first, v > 20, v < 300 { logWeight(v, on: w.date) }
            }
            w.exercises.removeAll { bwNames.contains($0.name.replacingOccurrences(of: " ", with: "").lowercased()) }
            if !have.contains(w.id) && !fresh.contains(where: { $0.id == w.id }) { fresh.append(w) }
        }
        CloudSync.shared.forgive(fresh.map(\.id))   // 以前清掉又导回来的，别被 iCloud 当成已删除再删一次
        workouts.append(contentsOf: fresh)
        var nw = 0
        for x in weightsRaw { if let r = one(x, WeightRow.self), r.kg > 0 { logWeight(r.kg, on: r.date); nw += 1 } }
        rebuildIntakeIndex()
        flushSaves()
        return (fresh.count, nw)
    }
    func exportBackup() -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        // 用到的手写笔迹一起打包进去
        var ink: [String: String] = [:]
        for w in workouts { for x in w.exercises {
            for id in [x.inkName] + x.sets.flatMap({ [$0.inkW, $0.inkR] }) {
                if let id, ink[id] == nil, let d = InkStore.raw(id) { ink[id] = d.base64EncodedString() }
            }
        } }
        return (try? enc.encode(Backup(entries: workouts, weights: weights, ink: ink.isEmpty ? nil : ink))) ?? Data()
    }

    // 清空本机所有数据 + iCloud 键值存储（我 → 隐私与数据 → 清空本机所有数据）
    func eraseAllLocalData() {
        saveTask?.cancel()
        saveTask = nil
        pending.removeAll()
        diskWriter.invalidateAll()

        let kv = NSUbiquitousKeyValueStore.default
        kv.removeObject(forKey: "xt.sync")
        kv.removeObject(forKey: "xt.syncT")
        kv.synchronize()

        for k in ud.dictionaryRepresentation().keys where k.hasPrefix("xt.") {
            ud.removeObject(forKey: k)
        }
        for k in ["brandTitle", "brandEmo", "theme", "skin", "heroBg", "heroPhoto", "restSec", "prPinned"] {
            ud.removeObject(forKey: k)
        }
        EntryDraft.clear()
        CustomExerciseStore.wipe()
        let fm = FileManager.default
        if let appSup = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? fm.removeItem(at: appSup.appendingPathComponent("ink", isDirectory: true))
            try? fm.removeItem(at: appSup.appendingPathComponent("hr", isDirectory: true))
        }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? fm.removeItem(at: docs.appendingPathComponent("physique", isDirectory: true))
            try? fm.removeItem(at: docs.appendingPathComponent("my-avatar.jpg"))
        }
        workouts = []
        weights = []
        food = [:]
        restDays = []
        doneDays = []
        cycle = Cycle()
        liftCharts = [:]
        follow = []
        avatar = nil
        nickname = ""
        plateCfg = [:]
        MachinePhotoStore.shared.clearAll()
        machineInfo = [:]
        hero = HeroItem.defaults
        homeTiles = DataWallConfig.defaults
        supplements = []
        intakeLogs = []
        supplementReminders = SupplementReminderConfig()
        labReports = []
        improvementPlan = nil
        preCheckupProfile = PreCheckupProfile()
        FoodPhotoStore.shared.clearAll()
        foods = []
        mealLog = []
        dietGoal = DietGoal()
        flushSaves()
    }
}

enum ImportError: LocalizedError {
    case notJSON, empty
    var errorDescription: String? {
        switch self {
        case .notJSON: return String(localized: "Not a valid backup file (no JSON found)")
        case .empty: return String(localized: "No workouts or body-weight entries found in this backup")
        }
    }
}
