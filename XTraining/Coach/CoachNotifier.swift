import BackgroundTasks
import Foundation
import UserNotifications

// MARK: - 提醒开关设置（UserDefaults: xt.coach.notify.<名>）

enum CoachNotifyKind: String, CaseIterable, Codable, Identifiable {
    case morningBrief
    case approval
    case mealReminder
    case weeklyReview
    case inactivity

    var id: String { rawValue }

    var storageKey: String { "xt.coach.notify.\(rawValue)" }

    var defaultEnabled: Bool {
        switch self {
        case .morningBrief: return true
        case .approval: return true
        case .mealReminder: return true
        case .weeklyReview: return true
        case .inactivity: return false
        }
    }
}

struct CoachNotifySettings: Equatable {
    static let briefMinutesKey = "xt.coach.notify.morningBriefMinutes"
    static let defaultBriefMinutes = 7 * 60 + 30   // 07:30

    var morningBrief: Bool
    var morningBriefMinutes: Int
    var approval: Bool
    var mealReminder: Bool
    var weeklyReview: Bool
    var inactivity: Bool

    static func load(defaults: UserDefaults = .standard) -> CoachNotifySettings {
        func readBool(_ kind: CoachNotifyKind) -> Bool {
            if defaults.object(forKey: kind.storageKey) == nil {
                return kind.defaultEnabled
            }
            return defaults.bool(forKey: kind.storageKey)
        }
        let mins = defaults.object(forKey: briefMinutesKey) as? Int ?? defaultBriefMinutes
        return CoachNotifySettings(
            morningBrief: readBool(.morningBrief),
            morningBriefMinutes: max(0, min(23 * 60 + 59, mins)),
            approval: readBool(.approval),
            mealReminder: readBool(.mealReminder),
            weeklyReview: readBool(.weeklyReview),
            inactivity: readBool(.inactivity)
        )
    }

    static func isEnabled(_ kind: CoachNotifyKind, defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: kind.storageKey) == nil {
            return kind.defaultEnabled
        }
        return defaults.bool(forKey: kind.storageKey)
    }

    static func setEnabled(_ kind: CoachNotifyKind, _ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: kind.storageKey)
    }

    static func setBriefMinutes(_ minutes: Int, defaults: UserDefaults = .standard) {
        defaults.set(max(0, min(23 * 60 + 59, minutes)), forKey: briefMinutesKey)
    }

    var briefHour: Int { morningBriefMinutes / 60 }
    var briefMinute: Int { morningBriefMinutes % 60 }

    func briefTimeText(isChinese: Bool = AppLang.isChinese) -> String {
        let hm = String(format: "%d:%02d", briefHour, briefMinute)
        if isChinese {
            let period = briefHour < 12 ? "早上 " : (briefHour < 18 ? "下午 " : "晚上 ")
            return "\(period)\(hm)"
        }
        return hm
    }
}

// MARK: - 提醒规则与每日 2 条上限裁剪（纯函数，可直接离线单测）

struct CoachPendingNotification: Equatable, Identifiable {
    enum Category: String, Codable, Equatable {
        case morningBrief
        case approval
        case taskDone
        case weeklyReview
        case mealReminder
        case inactivity

        /// 数值越大优先级越高；晨报单独不计入每日 2 条额度
        var priority: Int {
            switch self {
            case .morningBrief: return 100
            case .approval: return 90
            case .taskDone: return 85
            case .weeklyReview: return 70
            case .mealReminder: return 50
            case .inactivity: return 30
            }
        }
    }

    var id: String
    var category: Category
    var day: String          // yyyy-MM-dd
    var title: String
    var body: String
    var hour: Int? = nil
    var minute: Int? = nil
    var weekday: Int? = nil  // 1 = Sunday ... 7 = Saturday
    var userInfo: [String: String] = [:]
}

enum CoachNotifyRules {
    /// 饭后提醒规则：14:00 时蛋白 < 目标 35%，或 20:00 时 < 目标 70%，才提醒一次（diet 开时）
    static func shouldTriggerMealReminder(
        hour: Int,
        todayProtein: Double,
        targetProtein: Double,
        includeDiet: Bool = FeatureFlags.diet
    ) -> Bool {
        guard includeDiet, targetProtein > 0 else { return false }
        let ratio = todayProtein / targetProtein
        if hour == 14 { return ratio < 0.35 }
        if hour == 20 { return ratio < 0.70 }
        return false
    }

    /// 两天没练问一句：连续 2 天没有训练记录且这两天（及今天）都不是休息日，第 3 天 18:00 提醒
    static func shouldTriggerInactivity(
        today: String,
        workoutDates: Set<String>,
        restDays: Set<String>,
        cycle: Cycle = Cycle()
    ) -> Bool {
        func isScheduledRest(_ day: String) -> Bool {
            if restDays.contains(day) { return true }
            if cycle.on && !cycle.steps.isEmpty && (cycle.isWeekly || !cycle.start.isEmpty) {
                let idx = cycle.index(on: day)
                if idx < cycle.steps.count {
                    return cycle.effectiveParts(at: idx).isEmpty && cycle.plan(at: idx).isEmpty
                }
            }
            return false
        }

        // 今天是休息日或今天已经练过 → 不提醒
        if workoutDates.contains(today) || isScheduledRest(today) {
            return false
        }
        let d1 = Day.add(today, -1)
        let d2 = Day.add(today, -2)
        // 连续 2 天都没练，且都不是休息日
        let missedD1 = !workoutDates.contains(d1) && !isScheduledRest(d1)
        let missedD2 = !workoutDates.contains(d2) && !isScheduledRest(d2)
        return missedD1 && missedD2
    }

    /// 每天最多 2 条来自大队长的通知（晨报不算），超出按优先级裁剪丢弃低的
    static func selectDailyNotifications(
        _ candidates: [CoachPendingNotification],
        maxNonBriefPerDay: Int = 2
    ) -> [CoachPendingNotification] {
        var result: [CoachPendingNotification] = []
        var nonBriefByDay: [String: [CoachPendingNotification]] = [:]

        for item in candidates {
            if item.category == .morningBrief {
                result.append(item)
            } else {
                nonBriefByDay[item.day, default: []].append(item)
            }
        }

        for day in nonBriefByDay.keys.sorted() {
            let ranked = (nonBriefByDay[day] ?? []).sorted { a, b in
                if a.category.priority != b.category.priority {
                    return a.category.priority > b.category.priority
                }
                return a.id < b.id
            }
            result.append(contentsOf: ranked.prefix(max(0, maxNonBriefPerDay)))
        }
        return result
    }

    /// 构造每周复盘本地通知文案（本地算：本周训练天数、组数、PR）
    static func weeklyReviewBody(workouts: [Workout], today: String, isChinese: Bool = AppLang.isChinese) -> String {
        let monday = CoachSnapshot.weekStartMonday(for: today)
        let weekWorkouts = workouts.filter { $0.date >= monday && $0.date <= today && !$0.exercises.isEmpty }
        let days = Set(weekWorkouts.map(\.date)).count
        let totalSets = weekWorkouts.reduce(0) { sum, w in
            sum + w.exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets.filter { !$0.r.isEmpty }.count }
        }
        // 统计本周刷新的 PR 数（本周动作最高重量严格大于本周前历史最高重量）
        let beforeWorkouts = workouts.filter { $0.date < monday }
        var prevBest: [String: Double] = [:]
        for w in beforeWorkouts {
            for ex in w.exercises where !ex.isCardio {
                prevBest[ex.name] = max(prevBest[ex.name] ?? 0, ex.best)
            }
        }
        var weekBest: [String: Double] = [:]
        for w in weekWorkouts {
            for ex in w.exercises where !ex.isCardio {
                weekBest[ex.name] = max(weekBest[ex.name] ?? 0, ex.best)
            }
        }
        let prCount = weekBest.filter { name, best in
            best > 0 && best > (prevBest[name] ?? 0)
        }.count

        if isChinese {
            if prCount > 0 {
                return "本周练了 \(days) 天，共 \(totalSets) 组，刷新 \(prCount) 项 PR。点开和大队长一起复盘。"
            }
            return "本周练了 \(days) 天，共 \(totalSets) 组。点开和大队长一起复盘。"
        } else {
            if prCount > 0 {
                return "\(days) training days, \(totalSets) sets, and \(prCount) new PRs this week. Tap to review with Coach."
            }
            return "\(days) training days and \(totalSets) sets this week. Tap to review with Coach."
        }
    }
}

// MARK: - 通知点击全局跳转总线

enum CoachRouteDestination: Equatable, Identifiable {
    case chat(scrollToApprovalID: UUID? = nil, autoWeeklyReview: Bool = false)

    var id: String {
        switch self {
        case .chat(let aid, let review):
            return "chat-\(aid?.uuidString ?? "latest")-\(review)"
        }
    }
}

@MainActor
final class CoachRouteBus: ObservableObject {
    static let shared = CoachRouteBus()

    @Published var destination: CoachRouteDestination? = nil

    func openFromNotification(userInfo: [AnyHashable: Any]) {
        guard FeatureFlags.coachChat else { return }
        guard let route = userInfo[CoachNotifier.routeUserInfoKey] as? String else { return }
        let approvalID = (userInfo[CoachNotifier.approvalIDUserInfoKey] as? String).flatMap(UUID.init(uuidString:))
        switch route {
        case "weeklyReview":
            destination = .chat(scrollToApprovalID: nil, autoWeeklyReview: true)
        case "approval":
            destination = .chat(scrollToApprovalID: approvalID, autoWeeklyReview: false)
        default:
            destination = .chat(scrollToApprovalID: nil, autoWeeklyReview: false)
        }
    }

    func openChat(scrollToApprovalID: UUID? = nil, autoWeeklyReview: Bool = false) {
        guard FeatureFlags.coachChat else { return }
        destination = .chat(scrollToApprovalID: scrollToApprovalID, autoWeeklyReview: autoWeeklyReview)
    }
}

// MARK: - 本地通知与 BGAppRefreshTask 控制器（送审版完全静默不注册）

enum CoachNotifier {
    static let bgTaskIdentifier = "com.kaigreen.xtraining.coach.brief"
    static let idPrefix = "xt.coach."
    static let routeUserInfoKey = "xtCoachRoute"
    static let approvalIDUserInfoKey = "xtCoachApprovalID"
    private static let dailyQuotaDateKey = "xt.coach.notify.quotaDate"
    private static let dailyQuotaCountKey = "xt.coach.notify.quotaCount"

    private static var bgTaskRegistered = false

    /// 仅内部版调用：注册夜间补算晨报的 BGAppRefreshTask
    static func registerBackgroundTask() {
        guard FeatureFlags.coachChat, !bgTaskRegistered else { return }
        bgTaskRegistered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handleBackgroundRefresh(refreshTask)
        }
    }

    /// 首次打开任意提醒开关时才请求通知权限
    static func requestAuthorizationIfNeeded(completion: ((Bool) -> Void)? = nil) {
        guard FeatureFlags.coachChat else {
            completion?(false)
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    completion?(granted)
                }
            case .authorized, .provisional, .ephemeral:
                completion?(true)
            default:
                completion?(false)
            }
        }
    }

    /// App 进入后台时：用当前数据预计算明天晨报、重排所有本地通知，并预约晚间 BGAppRefreshTask
    @MainActor
    static func handleEnterBackground(store: Store?) {
        guard FeatureFlags.coachChat, !DemoMode.active, let store else { return }
        rescheduleAll(store: store)
        scheduleBackgroundBriefRefresh()
    }

    /// 预约今晚 23:00 左右（若已过则明晚）的 BGAppRefreshTask 补算一次晨报
    static func scheduleBackgroundBriefRefresh(defaults: UserDefaults = .standard) {
        guard FeatureFlags.coachChat else { return }
        let settings = CoachNotifySettings.load(defaults: defaults)
        guard settings.morningBrief else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: bgTaskIdentifier)
            return
        }
        let req = BGAppRefreshTaskRequest(identifier: bgTaskIdentifier)
        let cal = Calendar.current
        let now = Date()
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = 23
        comps.minute = 0
        let tonight = cal.date(from: comps) ?? now.addingTimeInterval(3600)
        req.earliestBeginDate = tonight > now ? tonight : (cal.date(byAdding: .day, value: 1, to: tonight) ?? now.addingTimeInterval(4 * 3600))
        try? BGTaskScheduler.shared.submit(req)
    }

    private static func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        guard FeatureFlags.coachChat else {
            task.setTaskCompleted(success: false)
            return
        }
        scheduleBackgroundBriefRefresh()
        let work = Task { @MainActor in
            let store = AppDelegate.sharedStore ?? Store()
            rescheduleAll(store: store)
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            work.cancel()
        }
    }

    /// 重排全部定时本地通知（晨报 + 饭后提醒 + 每周复盘 + 两天没练），自动按每天 2 条上限裁剪
    @MainActor
    static func rescheduleAll(
        store: Store,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        guard FeatureFlags.coachChat, !DemoMode.active else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            let old = reqs.map(\.identifier).filter { $0.hasPrefix(idPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
        }

        let settings = CoachNotifySettings.load(defaults: defaults)
        let isChinese = AppLang.isChinese
        let today = Day.str(now)
        let tomorrow = Day.add(today, 1)

        var candidates: [CoachPendingNotification] = []

        // 1. 每天晨报（不占 2 条上限；使用明天日期与本地模板，不调 AI）
        if settings.morningBrief {
            let tomorrowSnap = CoachSnapshot.collectSync(store: store, current: nil, todayOverride: tomorrow)
            let tomorrowBrief = CoachBrief.make(snapshot: tomorrowSnap, isChinese: isChinese)
            candidates.append(CoachPendingNotification(
                id: "\(idPrefix)brief.daily",
                category: .morningBrief,
                day: tomorrow,
                title: isChinese ? "大队长晨报" : String(localized: "Coach Morning Brief"),
                body: tomorrowBrief.fallbackTitle,
                hour: settings.briefHour,
                minute: settings.briefMinute,
                userInfo: [routeUserInfoKey: "morningBrief"]
            ))
        }

        // 2. 饭后提醒（14:00 蛋白 < 35%，或 20:00 蛋白 < 70%，diet 开时）
        if settings.mealReminder, FeatureFlags.diet {
            let snap = CoachSnapshot.collectSync(store: store, current: nil, todayOverride: today)
            if let diet = snap.diet, diet.target.protein > 0 {
                let cal = Calendar.current
                let currentHour = cal.component(.hour, from: now)
                if currentHour < 14,
                   CoachNotifyRules.shouldTriggerMealReminder(
                       hour: 14,
                       todayProtein: diet.today.protein,
                       targetProtein: diet.target.protein,
                       includeDiet: true
                   ) {
                    let remain = max(0, Int((diet.target.protein - diet.today.protein).rounded()))
                    candidates.append(CoachPendingNotification(
                        id: "\(idPrefix)meal.14",
                        category: .mealReminder,
                        day: today,
                        title: isChinese ? "蛋白质别落下" : String(localized: "Protein Check-In"),
                        body: isChinese
                            ? "下午了，今天蛋白还差约 \(remain)g，加餐或晚饭补上。"
                            : "You're still ~\(remain)g short on protein today—plan your next meal.",
                        hour: 14,
                        minute: 0,
                        userInfo: [routeUserInfoKey: "mealReminder"]
                    ))
                } else if currentHour < 20,
                          CoachNotifyRules.shouldTriggerMealReminder(
                              hour: 20,
                              todayProtein: diet.today.protein,
                              targetProtein: diet.target.protein,
                              includeDiet: true
                          ) {
                    let remain = max(0, Int((diet.target.protein - diet.today.protein).rounded()))
                    candidates.append(CoachPendingNotification(
                        id: "\(idPrefix)meal.20",
                        category: .mealReminder,
                        day: today,
                        title: isChinese ? "晚饭蛋白提醒" : String(localized: "Evening Protein Reminder"),
                        body: isChinese
                            ? "今天蛋白还差约 \(remain)g，睡前可以补一勺蛋白粉或酸奶。"
                            : "You still have ~\(remain)g protein left today—top up before bed.",
                        hour: 20,
                        minute: 0,
                        userInfo: [routeUserInfoKey: "mealReminder"]
                    ))
                }
            }
        }

        // 3. 每周复盘（周日 21:00）
        if settings.weeklyReview {
            let body = CoachNotifyRules.weeklyReviewBody(workouts: store.workouts, today: today, isChinese: isChinese)
            candidates.append(CoachPendingNotification(
                id: "\(idPrefix)weekly.review",
                category: .weeklyReview,
                day: nextSundayString(from: today),
                title: isChinese ? "大队长 · 每周复盘" : String(localized: "Coach · Weekly Review"),
                body: body,
                hour: 21,
                minute: 0,
                weekday: 1, // Sunday
                userInfo: [routeUserInfoKey: "weeklyReview"]
            ))
        }

        // 4. 两天没练问一句（第 3 天 18:00）
        if settings.inactivity {
            let workoutDates = Set(store.workouts.filter { !$0.exercises.isEmpty }.map(\.date))
            let restSet = Set(store.restDays)
            let checkDay = today
            if CoachNotifyRules.shouldTriggerInactivity(
                today: checkDay,
                workoutDates: workoutDates,
                restDays: restSet,
                cycle: store.cycle
            ) {
                candidates.append(CoachPendingNotification(
                    id: "\(idPrefix)inactivity.\(checkDay)",
                    category: .inactivity,
                    day: checkDay,
                    title: isChinese ? "大队长问你一句" : String(localized: "Quick Check-In from Coach"),
                    body: isChinese
                        ? "连续两天没训练了，今天状态怎么样？哪怕练 20 分钟也算数。"
                        : "You've missed two training days—how are you feeling? Even 20 minutes counts.",
                    hour: 18,
                    minute: 0,
                    userInfo: [routeUserInfoKey: "inactivity"]
                ))
            }
        }

        let selected = CoachNotifyRules.selectDailyNotifications(candidates, maxNonBriefPerDay: 2)
        for item in selected {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.userInfo = item.userInfo

            var dc = DateComponents()
            if let wd = item.weekday { dc.weekday = wd }
            dc.hour = item.hour
            dc.minute = item.minute
            let repeats = (item.category == .morningBrief || item.category == .weeklyReview)
            let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: repeats)
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
    }

    /// 立即通知（出现新确认卡且在后台，或后台排计划完成时），遵守每日 2 条非晨报配额
    @MainActor
    static func sendImmediateIfInBackground(
        category: CoachPendingNotification.Category,
        title: String,
        body: String,
        route: String,
        approvalID: UUID? = nil,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        guard FeatureFlags.coachChat, !DemoMode.active else { return }
        if category == .approval && !CoachNotifySettings.isEnabled(.approval, defaults: defaults) {
            return
        }
        guard consumeNonBriefQuotaIfAvailable(defaults: defaults, now: now) else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var info: [String: Any] = [routeUserInfoKey: route]
        if let approvalID { info[approvalIDUserInfoKey] = approvalID.uuidString }
        content.userInfo = info

        let trig = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let req = UNNotificationRequest(identifier: "\(idPrefix)now.\(UUID().uuidString)", content: content, trigger: trig)
        UNUserNotificationCenter.current().add(req)
    }

    static func consumeNonBriefQuotaIfAvailable(
        defaults: UserDefaults = .standard,
        now: Date = Date(),
        maxPerDay: Int = 2
    ) -> Bool {
        let today = Day.str(now)
        let savedDay = defaults.string(forKey: dailyQuotaDateKey)
        let currentCount = (savedDay == today) ? defaults.integer(forKey: dailyQuotaCountKey) : 0
        guard currentCount < maxPerDay else { return false }
        defaults.set(today, forKey: dailyQuotaDateKey)
        defaults.set(currentCount + 1, forKey: dailyQuotaCountKey)
        return true
    }

    private static func nextSundayString(from day: String) -> String {
        let idx = Cycle.weekdayIndex(day) // 周一=0 ... 周日=6
        let delta = (6 - idx + 7) % 7
        return Day.add(day, delta)
    }
}
