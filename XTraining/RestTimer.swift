import ActivityKit
import SwiftUI
import UserNotifications

// 组间休息计时：App 里显示倒计时，同时开锁屏/灵动岛实时活动，到点发通知（App 在后台也会响）
@MainActor
final class RestTimer: ObservableObject {
    static let shared = RestTimer()
    @Published private(set) var start: Date?
    @Published private(set) var end: Date?
    @Published private(set) var currentExercise: String = ""
    @Published private(set) var workoutActive: Bool = false
    @Published private(set) var phase: String = "rest"
    /// 这次休息的时长（休息条高亮用）；每个动作默认歇多久看 RestPrefs
    @Published var preset = 90
    private var activity: Activity<RestAttributes>?
    private var exercise = ""
    private(set) var setIndex: Int?
    private(set) var setTotal: Int?
    @Published private(set) var nextWeight: String?
    @Published private(set) var nextReps: Int?
    @Published private(set) var nextExercise: String?
    @Published private(set) var nextSetLabel: String?
    @Published private(set) var nextIndex: Int?
    @Published private(set) var nextTotal: Int?
    @Published private(set) var allSetsDone: Bool = false
    private(set) var isManualRest: Bool = false
    private(set) var daySetsDone: Int?
    private(set) var daySetsTotal: Int?
    private(set) var workoutStartedAt: Date?
    private(set) var setStartedAt: Date?
    private(set) var lastInteractionAt: Date?
    private var tick: Task<Void, Never>?
    private var idleWatch: Task<Void, Never>?
    private var liveBpm: Int?
    private var lastCountdown: Int?
    @Published private(set) var hrHit: Int?      // 上一次是心率降到恢复线提醒的（显示用）
    private var hrPeak: Int?                     // 本次休息里见过的最高心率
    private var hrBelowSince: Date?              // 心率从什么时候开始一直在恢复线以下

    /// 心率提前结束休息的门槛：至少歇 20 秒；本次休息心率真的高过恢复线（+5）；并且连续 5 秒都在线下
    nonisolated static let hrMinRestSeconds: TimeInterval = 20
    nonisolated static let hrPeakMargin = 5
    nonisolated static let hrSustainSeconds: TimeInterval = 5

    /// 心率是否「真的降到了恢复线」。原来只要歇满 20 秒、任意一次读数 ≤ 恢复线就立刻结束，
    /// 练小肌群或热身组时心率本来就没超过线，20 秒就被掐掉；耳机偶尔一个偏低的读数也会掐掉。
    nonisolated static func heartRateRecovered(
        restElapsed: TimeInterval,
        peak: Int?,
        line: Int,
        belowFor: TimeInterval?
    ) -> Bool {
        guard restElapsed >= hrMinRestSeconds else { return false }
        guard let peak, peak >= line + hrPeakMargin else { return false }
        guard let belowFor, belowFor >= hrSustainSeconds else { return false }
        return true
    }

    /// 锁屏「完成这组 · 开始休息」回调：在记录页里打勾当前组并开始休息；找不到当前组返回 false
    var onFinishCurrentSet: (() -> Bool)?

    /// 3 小时没有任何操作自动结束卡片，不留僵尸卡
    static let idleTimeoutSeconds: TimeInterval = 3 * 3600

    var running: Bool { end.map { $0 > Date() } ?? false }
    var hasActiveWorkoutCard: Bool { running || (workoutActive && phase == "set") }

    func isIdleExpired(now: Date = Date()) -> Bool {
        guard let last = lastInteractionAt else { return false }
        return now.timeIntervalSince(last) >= Self.idleTimeoutSeconds
    }

    /// 打开记录页时调用：标记本次训练进行中，休息结束后卡片会切到「做组中」而不是消失
    func beginWorkoutSession(
        startedAt: Date = Date(),
        exercise: String = "",
        setIndex: Int? = nil,
        setTotal: Int? = nil,
        nextWeight: String? = nil,
        nextReps: Int? = nil,
        daySetsDone: Int? = nil,
        daySetsTotal: Int? = nil
    ) {
        workoutActive = true
        if workoutStartedAt == nil {
            workoutStartedAt = startedAt
        }
        lastInteractionAt = Date()
        if !running {
            if !exercise.isEmpty {
                self.exercise = exercise
                self.currentExercise = exercise
            }
            if let setIndex { self.setIndex = setIndex }
            if let setTotal { self.setTotal = setTotal }
            if let nextWeight { self.nextWeight = nextWeight }
            if let nextReps { self.nextReps = nextReps }
            if let daySetsDone { self.daySetsDone = daySetsDone }
            if let daySetsTotal { self.daySetsTotal = daySetsTotal }
        }
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTest {
            TrainingMusicPlayer.shared.activate()
            TrainingMusicPlayer.shared.startWorkoutPolling()
            startIdleWatch()
        }
    }

    /// 记录页离开但仍在休息中：解除打勾回调，并让本次休息结束后自动收掉卡片，不留僵尸卡
    func detachWorkoutSessionKeepingRest() {
        workoutActive = false
        onFinishCurrentSet = nil
        idleWatch?.cancel()
        idleWatch = nil
    }

    /// 结束 / 保存训练、关掉记录页且没在休息、或 3 小时无操作时结束卡片
    func endWorkoutActivity() {
        workoutActive = false
        onFinishCurrentSet = nil
        phase = "rest"
        setStartedAt = nil
        workoutStartedAt = nil
        lastInteractionAt = nil
        nextExercise = nil
        nextSetLabel = nil
        nextIndex = nil
        nextTotal = nil
        nextWeight = nil
        nextReps = nil
        allSetsDone = false
        isManualRest = false
        tick?.cancel(); tick = nil
        idleWatch?.cancel(); idleWatch = nil
        if start != nil { HRLog.endRest(at: min(Date(), end ?? Date())) }
        start = nil; end = nil
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTest {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest-end"])
            RestAlert.shared.cancel()
            TrainingMusicPlayer.shared.stopWorkoutPolling()
            let a = activity; activity = nil
            Task {
                await a?.end(nil, dismissalPolicy: .immediate)
                for x in Activity<RestAttributes>.activities where x.id != a?.id {
                    await x.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    /// 锁屏「完成这组 · 开始休息」按钮触发：优先在记录页打勾当前组并开始休息，找不到时降级为只开始休息倒计时
    func finishCurrentSetFromLiveActivity() {
        lastInteractionAt = Date()
        if let handler = onFinishCurrentSet, handler() {
            return
        }
        BugLog.add("LockCard FinishSetIntent fallback: active set not found, starting rest timer only")
        let nextIdx: Int? = {
            if let ni = nextIndex { return ni }
            guard let idx = setIndex else { return nil }
            guard let total = setTotal, total > 0 else { return idx + 1 }
            return min(idx + 1, total)
        }()
        let nextDayDone: Int? = {
            guard let d = daySetsDone else { return nil }
            guard let t = daySetsTotal, t > 0 else { return d + 1 }
            return min(d + 1, t)
        }()
        begin(
            RestPrefs.seconds(for: nextExercise ?? exercise),
            exercise: nextExercise ?? exercise,
            setIndex: nextIdx,
            setTotal: nextTotal ?? setTotal,
            nextWeight: nextWeight,
            nextReps: nextReps,
            daySetsDone: nextDayDone,
            daySetsTotal: daySetsTotal
        )
    }

    func seedDemo(
        remaining: Int = 84,
        preset: Int = 120,
        exercise: String = "",
        setIndex: Int? = nil,
        setTotal: Int? = nil,
        nextWeight: String? = nil,
        nextReps: Int? = nil,
        nextExercise: String? = nil,
        nextSetLabel: String? = nil,
        nextIndex: Int? = nil,
        nextTotal: Int? = nil,
        allSetsDone: Bool = false
    ) {
        self.preset = preset
        self.exercise = exercise
        self.currentExercise = exercise
        self.setIndex = setIndex
        self.setTotal = setTotal
        self.nextWeight = nextWeight
        self.nextReps = nextReps
        self.nextExercise = nextExercise
        self.nextSetLabel = nextSetLabel
        self.nextIndex = nextIndex
        self.nextTotal = nextTotal
        self.allSetsDone = allSetsDone
        self.isManualRest = (setIndex == nil && nextSetLabel == nil && !allSetsDone)
        let now = Date()
        self.start = now.addingTimeInterval(-TimeInterval(max(0, preset - remaining)))
        self.end = now.addingTimeInterval(TimeInterval(remaining))
    }

    func begin(
        _ sec: Int,
        exercise: String = "",
        setIndex: Int? = nil,
        setTotal: Int? = nil,
        nextWeight: String? = nil,
        nextReps: Int? = nil,
        daySetsDone: Int? = nil,
        daySetsTotal: Int? = nil,
        nextExercise: String? = nil,
        nextSetLabel: String? = nil,
        nextIndex: Int? = nil,
        nextTotal: Int? = nil,
        allSetsDone: Bool = false
    ) {
        preset = sec
        self.daySetsDone = daySetsDone
        self.daySetsTotal = daySetsTotal
        self.exercise = exercise
        self.currentExercise = exercise
        self.setIndex = setIndex
        self.setTotal = setTotal
        self.nextWeight = nextWeight
        self.nextReps = nextReps
        self.nextExercise = nextExercise
        self.nextSetLabel = nextSetLabel
        self.nextIndex = nextIndex
        self.nextTotal = nextTotal
        self.allSetsDone = allSetsDone
        self.isManualRest = (setIndex == nil && nextSetLabel == nil && !allSetsDone)
        let now = Date()
        start = now; end = now.addingTimeInterval(TimeInterval(sec))
        phase = "rest"
        setStartedAt = nil
        lastInteractionAt = now
        if workoutActive && workoutStartedAt == nil {
            workoutStartedAt = now
        }
        hrHit = nil
        hrPeak = HeartLive.shared.fresh
        hrBelowSince = nil
        HRLog.addRest(exercise, at: now)    // 记下这组练完的时间，练完能看每组心率
        HeartLive.shared.start(source: "RestTimer")
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTest {
            schedule()
            TrainingMusicPlayer.shared.activate()   // 锁屏卡下半部分：正在放的歌
            TrainingMusicPlayer.shared.startWorkoutPolling()
            startIdleWatch()
            Task { await live() }
            watch()
            Haptic.tap(.medium)
            RestAlert.shared.restStarted()
        }
    }

    /// 休息中或做组中修改训练内容时，仅同步更新「下一组」信息与锁屏；不动倒计时、exercise 与 setIndex
    func updateNext(
        nextWeight: String?,
        nextReps: Int?,
        nextExercise: String?,
        nextSetLabel: String?,
        nextIndex: Int?,
        nextTotal: Int?,
        allSetsDone: Bool,
        daySetsDone: Int? = nil,
        daySetsTotal: Int? = nil
    ) {
        guard !isManualRest else { return }
        let changed =
            self.nextWeight != nextWeight
            || self.nextReps != nextReps
            || self.nextExercise != nextExercise
            || self.nextSetLabel != nextSetLabel
            || self.nextIndex != nextIndex
            || self.nextTotal != nextTotal
            || self.allSetsDone != allSetsDone
            || (daySetsDone != nil && self.daySetsDone != daySetsDone)
            || (daySetsTotal != nil && self.daySetsTotal != daySetsTotal)
        guard changed else { return }
        self.nextWeight = nextWeight
        self.nextReps = nextReps
        self.nextExercise = nextExercise
        self.nextSetLabel = nextSetLabel
        self.nextIndex = nextIndex
        self.nextTotal = nextTotal
        self.allSetsDone = allSetsDone
        if let daySetsDone { self.daySetsDone = daySetsDone }
        if let daySetsTotal { self.daySetsTotal = daySetsTotal }
        refreshLiveActivity()
    }

    func add(_ sec: Int) {
        guard let e = end, let s = start else { return }
        let ne = max(Date().addingTimeInterval(1), e.addingTimeInterval(TimeInterval(sec)))
        end = ne; start = min(s, ne)
        lastInteractionAt = Date()
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTest {
            schedule()
            Task { await live() }
            Haptic.tap()
        }
    }

    func stop(keepAlert: Bool = false, alertOnEnd: Bool = false) {
        let wasActive = (start != nil || end != nil)
        tick?.cancel()
        tick = nil
        let savedStart = start
        let savedEnd = end
        let now = Date()
        if start != nil { HRLog.endRest(at: min(now, end ?? now)) }
        start = nil; end = nil
        let stayInSet = workoutActive
        if stayInSet {
            phase = "set"
            setStartedAt = now
            lastInteractionAt = now
        } else {
            phase = "rest"
            setStartedAt = nil
        }
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTest {
            // 手动停才取消提醒；时间到了自然结束时让通知照常响
            if !keepAlert { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest-end"]) }
            if !alertOnEnd { RestAlert.shared.cancel() }
            let exTitle = DataVocab.exercise(nextExercise ?? exercise)
            let isZh = AppLang.isChinese
            if stayInSet {
                // 训练还在进行：卡片不消失，切到「做组中」正计时状态
                let setState = makeLiveState(start: now, end: now.addingTimeInterval(Self.idleTimeoutSeconds))
                let stale = now.addingTimeInterval(Self.idleTimeoutSeconds)
                let currentActivity = activity
                Task {
                    let content = ActivityContent(state: setState, staleDate: stale)
                    if let a = currentActivity {
                        if alertOnEnd {
                            let titleRes: LocalizedStringResource = isZh ? "组间休息结束" : "Rest Finished"
                            let bodyRes: LocalizedStringResource = {
                                if exTitle.isEmpty {
                                    return isZh ? "准备开始下一组" : "Time for your next set"
                                }
                                return isZh ? "\(exTitle) · 准备下一组" : "\(exTitle) · Next set"
                            }()
                            let alert = AlertConfiguration(title: titleRes, body: bodyRes, sound: .default)
                            await a.update(content, alertConfiguration: alert)
                        } else {
                            await a.update(content)
                        }
                    } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                        self.activity = try? Activity.request(attributes: RestAttributes(), content: content)
                    }
                }
                startIdleWatch()
            } else {
                TrainingMusicPlayer.shared.stopWorkoutPolling()
                idleWatch?.cancel(); idleWatch = nil
                let a = activity; activity = nil
                let finalState = makeLiveState(start: savedStart ?? now, end: min(now, savedEnd ?? now))
                Task {
                    if alertOnEnd, let a {
                        // 休息结束时灵动岛闪一下并震动（AlertConfiguration），然后自动收起
                        let titleRes: LocalizedStringResource = isZh ? "组间休息结束" : "Rest Finished"
                        let bodyRes: LocalizedStringResource = {
                            if exTitle.isEmpty {
                                return isZh ? "准备开始下一组" : "Time for your next set"
                            }
                            return isZh ? "\(exTitle) · 准备下一组" : "\(exTitle) · Next set"
                        }()
                        let alert = AlertConfiguration(title: titleRes, body: bodyRes, sound: .default)
                        let content = ActivityContent(state: finalState, staleDate: now)
                        await a.update(content, alertConfiguration: alert)
                        try? await Task.sleep(for: .milliseconds(1200))
                        await a.end(content, dismissalPolicy: .immediate)
                    } else {
                        await a?.end(nil, dismissalPolicy: .immediate)
                    }
                    for x in Activity<RestAttributes>.activities where x.id != a?.id {
                        await x.end(nil, dismissalPolicy: .immediate)
                    }
                }
            }
        }
        // 休息计时结束（倒计时到 0、手动跳过或心率达标）且不在记录页 → 让 HeartLive 进入 stopLater（或在后台立即停）
        if wasActive && !HeartLive.shared.inEntry {
            if HeartLive.shared.isInBackground {
                HeartLive.shared.stop(reason: "restFinishedInBackground")
            } else {
                HeartLive.shared.stopLater(reason: "restFinished")
            }
        }
    }

    private func startIdleWatch() {
        idleWatch?.cancel()
        idleWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self else { return }
                guard self.hasActiveWorkoutCard else { return }
                if self.isIdleExpired() {
                    BugLog.add("LockCard idle >3h, ending Live Activity")
                    self.endWorkoutActivity()
                    if !HeartLive.shared.inEntry {
                        HeartLive.shared.stop(reason: "lockCardIdleTimeout")
                    }
                    return
                }
            }
        }
    }

    private func watch() {
        tick?.cancel()
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                guard let self, let e = self.end else { return }
                if Date() >= e {
                    // App 被挂起很久后才回前台：通知早已响过，不再补播
                    if Date().timeIntervalSince(e) < 3 {
                        RestAlert.shared.restFinished(exercise: DataVocab.exercise(self.nextExercise ?? self.exercise), nextWeight: self.nextWeight, nextReps: self.nextReps)
                    } else {
                        RestAlert.shared.cancel()
                    }
                    self.stop(keepAlert: true, alertOnEnd: true)
                    return
                }
                // 最后 3 秒：每秒轻震 + 耳机里「嘀」
                let left = Int(ceil(e.timeIntervalSinceNow))
                if left <= 3, left >= 1, left != self.lastCountdown {
                    self.lastCountdown = left
                    RestAlert.shared.countdown(left)
                } else if left > 3 {
                    self.lastCountdown = nil
                }
                // 心率降到恢复线：不用等倒计时，提醒开下一组（至少歇 20 秒）
                let hr = HeartLive.shared
                // 心率断了（15 秒没新读数）就重新算「连续在线下」，免得恢复读数后立刻满足 5 秒
                if hr.fresh == nil { self.hrBelowSince = nil }
                if let b = hr.fresh, let s = self.start {
                    let now = Date()
                    self.hrPeak = max(self.hrPeak ?? b, b)
                    if b <= hr.line {
                        if self.hrBelowSince == nil { self.hrBelowSince = now }
                    } else {
                        self.hrBelowSince = nil
                    }
                    if hr.alertOn, Self.heartRateRecovered(
                        restElapsed: now.timeIntervalSince(s),
                        peak: self.hrPeak,
                        line: hr.line,
                        belowFor: self.hrBelowSince.map { now.timeIntervalSince($0) }
                    ) {
                        BugLog.add("Rest ended early by HR: bpm=\(b) line=\(hr.line) peak=\(self.hrPeak ?? 0) after \(Int(now.timeIntervalSince(s)))s")
                        self.heartReady(b)
                        return
                    }
                    if b != self.liveBpm, Int(Date().timeIntervalSince1970) % 3 == 0 {
                        self.liveBpm = b
                        await self.live()
                    }
                }
            }
        }
    }

    private func heartReady(_ b: Int) {
        let targetEx = nextExercise ?? exercise
        RestAlert.shared.restFinished(exercise: DataVocab.exercise(targetEx), nextWeight: nextWeight, nextReps: nextReps)
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["rest-end"])
        if UIApplication.shared.applicationState != .active {
            let exDisp = DataVocab.exercise(targetEx)
            let n = UNMutableNotificationContent()
            n.title = String(localized: "HR Recovered to \(b) bpm")
            n.body = exDisp.isEmpty ? String(localized: "Time for your next set 💪") : String(localized: "Time for your next set: \(exDisp) 💪")
            n.sound = .default
            n.interruptionLevel = .timeSensitive
            c.add(UNNotificationRequest(identifier: "rest-hr", content: n, trigger: nil))
        }
        stop(keepAlert: true, alertOnEnd: true)
        hrHit = b
    }

    private func schedule() {
        guard let e = end else { return }
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        c.removePendingNotificationRequests(withIdentifiers: ["rest-end"])
        let exDisp = DataVocab.exercise(nextExercise ?? exercise)
        let n = UNMutableNotificationContent()
        n.title = String(localized: "Rest Finished")
        n.body = exDisp.isEmpty ? String(localized: "Time for your next set 💪") : String(localized: "Time for your next set: \(exDisp) 💪")
        n.sound = .default
        n.interruptionLevel = .timeSensitive
        let t = UNTimeIntervalNotificationTrigger(timeInterval: max(1, e.timeIntervalSinceNow), repeats: false)
        c.add(UNNotificationRequest(identifier: "rest-end", content: n, trigger: t))
    }

    func makeLiveState(start s: Date, end e: Date) -> RestAttributes.ContentState {
        let hr = HeartLive.shared
        let isSet = (phase == "set")
        let nextExDisp = nextExercise.flatMap { $0.isEmpty ? nil : DataVocab.exercise($0) }
        return RestAttributes.ContentState(
            start: s,
            end: e,
            exercise: DataVocab.exercise(exercise),
            bpm: hr.fresh,
            line: hr.fresh != nil && hr.alertOn ? hr.line : nil,
            setIndex: setIndex,
            setTotal: setTotal,
            nextWeight: nextWeight,
            nextReps: nextReps,
            isChinese: AppLang.isChinese,
            daySetsDone: daySetsDone,
            daySetsTotal: daySetsTotal,
            music: TrainingMusicPlayer.shared.liveState(),
            phase: phase,
            setStartedAt: isSet ? (setStartedAt ?? s) : nil,
            workoutStartedAt: workoutStartedAt,
            nextExercise: nextExDisp,
            nextIndex: nextIndex,
            nextTotal: nextTotal
        )
    }

    /// 切歌 / 暂停后把新的歌推到锁屏卡（休息中或做组中都更新）
    func refreshLiveActivity() {
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard hasActiveWorkoutCard, !isUnitTest else { return }
        Task { await live() }
    }

    private func live() async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let s: Date
        let e: Date
        if let rs = start, let re = end, re > Date() {
            s = rs; e = re
        } else if workoutActive, phase == "set" {
            let begin = setStartedAt ?? Date()
            s = begin
            e = begin.addingTimeInterval(Self.idleTimeoutSeconds)
        } else {
            return
        }
        let st = makeLiveState(start: s, end: e)
        let content = ActivityContent(state: st, staleDate: e)
        if let a = activity {
            await a.update(content)
        } else if running {
            activity = try? Activity.request(attributes: RestAttributes(), content: content)
        }
    }
}

// 记录页底部的休息浮条（对齐 log-table.png 与 ui-rules.md：液态玻璃/实色胶囊，单一强调色，删掉旧蓝/绿大卡）
struct RestBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var t = RestTimer.shared
    @ObservedObject private var hr = HeartLive.shared
    @State private var heartSheet = false
    var exercise: String = ""
    private let presets = [60, 90, 120, 180, 300]
    @State private var tapped: Int? = nil
    @State private var chipsW: CGFloat = 0
    @State private var keyboard = false

    private static func formatRemaining(_ sec: Double) -> String {
        let total = max(0, Int(ceil(sec)))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    var body: some View {
        ZStack {
            if !keyboard {
                bar.transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .animation(.easeOut(duration: 0.2), value: keyboard)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
    }

    private var hasNextUpTopLine: Bool {
        t.allSetsDone
            || t.nextSetLabel != nil
            || t.nextExercise != nil
            || t.nextWeight != nil
            || t.nextReps != nil
    }

    private func nextRepsSummary(isZh: Bool) -> String? {
        let w = t.nextWeight?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !w.isEmpty, let r = t.nextReps, r > 0 {
            return "\(w) × \(r)"
        }
        if !w.isEmpty {
            return w
        }
        if let r = t.nextReps, r > 0 {
            return isZh ? "\(r) 次" : "\(r) reps"
        }
        return nil
    }

    private func nextSetLabelText() -> String? {
        guard let lbl = t.nextSetLabel, !lbl.isEmpty else { return nil }
        if lbl == "W" { return String(localized: "Warm-up set") }
        if lbl == "D" { return String(localized: "Drop set") }
        return String(localized: "Set \(lbl)")
    }

    private var bar: some View {
        let dark = (colorScheme == .dark)
        let isZh = AppLang.isChinese
        let twoLine = hasNextUpTopLine
        return Group {
            if let _ = t.start, let e = t.end, t.running {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, e.timeIntervalSince(ctx.date))
                    let urgent = left <= 10
                    VStack(alignment: .leading, spacing: 8) {
                        if twoLine {
                            nextUpHeaderRow(isZh: isZh)
                        }

                        HStack(spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(urgent ? (isZh ? "准备" : "Ready") : (isZh ? "休息" : "Rest"))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(urgent ? Theme.accent : Color.secondary)
                                Text(Self.formatRemaining(left))
                                    .font(.system(size: 26, weight: .bold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText(countsDown: true))
                                    .foregroundStyle(urgent ? Theme.accent : Color.primary)
                                    .animation(Motion.reduce ? nil : .snappy(duration: 0.22), value: Int(ceil(left)))
                                if let b = hr.fresh {
                                    Button { heartSheet = true } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "heart.fill")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(Theme.accent)
                                            Text("\(b)")
                                                .font(.system(size: 12, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(Color.secondary)
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Spacer(minLength: 4)

                            stepPill("−15s", dark: dark) { t.add(-15) }
                            stepPill("+15s", dark: dark) { t.add(15) }

                            Button {
                                Haptic.tap()
                                t.stop()
                            } label: {
                                Text(isZh ? "跳过" : "Skip")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : Color.white)
                                    .padding(.horizontal, 14)
                                    .frame(height: 44)
                                    .background(Capsule().fill(Theme.accent))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(PressScale())
                            .accessibilityLabel("Stop Rest Timer")
                        }
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 10)
                    .padding(.vertical, twoLine ? 10 : 8)
                    .background(barSurface(dark: dark, twoLine: twoLine))
                }
            } else {
                HStack(spacing: 8) {
                    Button { heartSheet = true } label: {
                        TimelineView(.periodic(from: .now, by: 2)) { _ in
                            if let b = hr.fresh {
                                HStack(spacing: 3) {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Text("\(b)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(Color.primary)
                                }
                                .padding(.horizontal, 6)
                            } else if let h = t.hrHit {
                                HStack(spacing: 3) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color(.systemGreen))
                                    Text("\(h)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(Color.secondary)
                                }
                                .padding(.horizontal, 4)
                            } else {
                                Image(systemName: "heart")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Color.secondary)
                                    .frame(width: 28, height: 28)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("HR Recovery")

                    HStack(spacing: 6) {
                        ForEach(presets, id: \.self) { p in
                            let selected = (p == t.preset)
                            Button { start(p) } label: {
                                Text(p % 60 == 0 ? String(localized: "\(p / 60)m") : "\(p / 60):\(String(format: "%02d", p % 60))")
                                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .foregroundStyle(
                                        selected
                                            ? (Skin.current == .x ? Color(.systemBackground) : Color.white)
                                            : Color.secondary
                                    )
                                    .background(
                                        Capsule().fill(
                                            selected
                                                ? Theme.accent
                                                : Color.primary.opacity(dark ? 0.08 : 0.05)
                                        )
                                    )
                                    .scaleEffect(tapped == p ? 1.08 : 1)
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                    .background(GeometryReader { g in
                        Color.clear
                            .onAppear { chipsW = g.size.width }
                            .onChange(of: g.size.width) { _, w in chipsW = w }
                    })
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { v in
                                guard chipsW > 0 else { return }
                                let i = min(presets.count - 1, max(0, Int(v.location.x / (chipsW / CGFloat(presets.count)))))
                                let p = presets[i]
                                if p != t.preset {
                                    withAnimation(.snappy(duration: 0.18)) { t.preset = p }
                                    UISelectionFeedbackGenerator().selectionChanged()
                                }
                            }
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(barSurface(dark: dark))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: t.running)
        .sheet(isPresented: $heartSheet) { HeartSheet().presentationDetents([.medium, .large]) }
    }

    private func start(_ p: Int) {
        Haptic.tap(.medium)
        RestPrefs.remember(p, for: t.currentExercise.isEmpty ? exercise : t.currentExercise)   // 改过一次，这个动作以后都用它
        withAnimation(.spring(response: 0.24, dampingFraction: 0.6)) {
            t.preset = p
            tapped = p
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
                t.begin(p, exercise: exercise)
                tapped = nil
            }
        }
    }

    @ViewBuilder
    private func nextUpHeaderRow(isZh: Bool) -> some View {
        Group {
            if t.allSetsDone {
                Text(String(localized: "All sets done, tap Save above"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                let targetRawName = t.nextExercise ?? t.currentExercise
                let exDisplay = targetRawName.isEmpty ? "" : DataVocab.exercise(targetRawName)
                let metric = nextRepsSummary(isZh: isZh)
                let label = nextSetLabelText()
                HStack(spacing: 6) {
                    Text(String(localized: "Next Up"))
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: true, vertical: false)

                    HStack(spacing: 5) {
                        if !exDisplay.isEmpty {
                            Text(exDisplay)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(0)
                        }
                        if let metric {
                            Text(metric)
                                .font(.system(size: 15, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                        }
                    }

                    Spacer(minLength: 6)

                    if let label {
                        Text(label)
                            .font(.system(size: 15, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(.trailing, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("restNextUpLine")
    }

    @ViewBuilder
    private func barSurface(dark: Bool, twoLine: Bool = false) -> some View {
        if twoLine {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            shape
                .fill(dark ? Theme.darkCardBase : Color.white)
                .overlay(
                    shape.strokeBorder(
                        Color.primary.opacity(dark ? 0.12 : 0.07),
                        lineWidth: 0.5
                    )
                )
                .shadow(color: Color.black.opacity(dark ? 0.35 : 0.08), radius: 14, y: 4)
        } else {
            Capsule()
                .fill(dark ? Theme.darkCardBase : Color.white)
                .overlay(
                    Capsule().strokeBorder(
                        Color.primary.opacity(dark ? 0.12 : 0.07),
                        lineWidth: 0.5
                    )
                )
                .shadow(color: Color.black.opacity(dark ? 0.35 : 0.08), radius: 14, y: 4)
        }
    }

    private func stepPill(_ s: String, dark: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(s)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 10)
                .frame(height: 44)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(dark ? 0.09 : 0.05))
                        .overlay(
                            Capsule().strokeBorder(
                                Color.primary.opacity(dark ? 0.12 : 0.08),
                                lineWidth: 0.5
                            )
                        )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }
}
