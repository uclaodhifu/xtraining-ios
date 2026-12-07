import ActivityKit
import SwiftUI
import UserNotifications

// 组间休息计时：App 里显示倒计时，同时开锁屏/灵动岛实时活动，到点发通知（App 在后台也会响）
@MainActor
final class RestTimer: ObservableObject {
    static let shared = RestTimer()
    @Published private(set) var start: Date?
    @Published private(set) var end: Date?
    @AppStorage("restSec") var preset = 120
    private var activity: Activity<RestAttributes>?
    private var exercise = ""
    private var tick: Task<Void, Never>?
    private var liveBpm: Int?
    @Published private(set) var hrHit: Int?

    var running: Bool { end.map { $0 > Date() } ?? false }

    func seedDemo(remaining: Int = 84, preset: Int = 120) {
        self.preset = preset
        let now = Date()
        self.start = now.addingTimeInterval(-TimeInterval(max(0, preset - remaining)))
        self.end = now.addingTimeInterval(TimeInterval(remaining))
    }

    func begin(_ sec: Int, exercise: String = "") {
        preset = sec
        self.exercise = exercise
        let now = Date()
        start = now; end = now.addingTimeInterval(TimeInterval(sec))
        hrHit = nil
        HRLog.addRest(exercise, at: now)
        HeartLive.shared.start()
        schedule()
        Task { await live() }
        watch()
        Haptic.tap(.medium)
    }

    func add(_ sec: Int) {
        guard let e = end, let s = start else { return }
        let ne = max(Date().addingTimeInterval(1), e.addingTimeInterval(TimeInterval(sec)))
        end = ne; start = min(s, ne)
        schedule()
        Task { await live() }
        Haptic.tap()
    }

    func stop(keepAlert: Bool = false) {
        tick?.cancel()
        if start != nil { HRLog.endRest(at: min(Date(), end ?? Date())) }
        start = nil; end = nil
        if !keepAlert { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest-end"]) }
        let a = activity; activity = nil
        Task { await a?.end(nil, dismissalPolicy: .immediate) }
        Task { for x in Activity<RestAttributes>.activities { await x.end(nil, dismissalPolicy: .immediate) } }
    }

    private func watch() {
        tick?.cancel()
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                guard let self, let e = self.end else { return }
                if Date() >= e {
                    Haptic.success()
                    self.stop(keepAlert: true)
                    return
                }
                let hr = HeartLive.shared
                if let b = hr.fresh, let s = self.start {
                    if hr.alertOn, Date().timeIntervalSince(s) >= 20, b <= hr.line {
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
        Haptic.success()
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["rest-end"])
        if UIApplication.shared.applicationState != .active {
            let exDisp = DataVocab.exercise(exercise)
            let n = UNMutableNotificationContent()
            n.title = String(localized: "HR Recovered to \(b) bpm")
            n.body = exDisp.isEmpty ? String(localized: "Time for your next set") : String(localized: "Time for your next set: \(exDisp)")
            n.sound = .default
            n.interruptionLevel = .timeSensitive
            c.add(UNNotificationRequest(identifier: "rest-hr", content: n, trigger: nil))
        }
        stop(keepAlert: true)
        hrHit = b
    }

    private func schedule() {
        guard let e = end else { return }
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        c.removePendingNotificationRequests(withIdentifiers: ["rest-end"])
        let exDisp = DataVocab.exercise(exercise)
        let n = UNMutableNotificationContent()
        n.title = String(localized: "Rest Finished")
        n.body = exDisp.isEmpty ? String(localized: "Time for your next set") : String(localized: "Time for your next set: \(exDisp)")
        n.sound = .default
        n.interruptionLevel = .timeSensitive
        let t = UNTimeIntervalNotificationTrigger(timeInterval: max(1, e.timeIntervalSinceNow), repeats: false)
        c.add(UNNotificationRequest(identifier: "rest-end", content: n, trigger: t))
    }

    private func live() async {
        guard let s = start, let e = end, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let hr = HeartLive.shared
        let st = RestAttributes.ContentState(start: s, end: e, exercise: DataVocab.exercise(exercise), bpm: hr.fresh, line: hr.fresh != nil && hr.alertOn ? hr.line : nil)
        let content = ActivityContent(state: st, staleDate: e)
        if let a = activity {
            await a.update(content)
        } else {
            activity = try? Activity.request(attributes: RestAttributes(), content: content)
        }
    }
}

// 记录页底部液态玻璃休息计时条：左大号倒计时 + 灰字「休息」，右 1:00 / 2:00 / 3:00，选中项强调色胶囊（不再整条绿色）
struct RestBar: View {
    @ObservedObject private var t = RestTimer.shared
    @ObservedObject private var hr = HeartLive.shared
    @State private var heartSheet = false
    var exercise: String = ""
    private let presets = [60, 120, 180]
    @State private var keyboard = false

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

    private static func formatClock(_ sec: Int) -> String {
        "\(sec / 60):\(String(format: "%02d", sec % 60))"
    }

    private var bar: some View {
        GlassCard(cornerRadius: 26, padding: 12) {
            HStack(spacing: 10) {
                // 左侧：大号倒计时 + 「休息」说明（点击正在运行的倒计时可停止，点心率按钮可设恢复线）
                if let e = t.end, t.running {
                    TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                        let left = max(0, Int(ceil(e.timeIntervalSince(ctx.date))))
                        Button {
                            Haptic.tap()
                            t.stop()
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(Self.formatClock(left))
                                    .font(.system(size: 24, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(left <= 10 ? Theme.accent : Color.primary)
                                Text("Resting")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Stop Rest Timer")
                    }
                } else {
                    Button {
                        Haptic.tap(.medium)
                        let sec = presets.contains(t.preset) ? t.preset : 120
                        t.begin(sec, exercise: exercise)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Self.formatClock(presets.contains(t.preset) ? t.preset : 120))
                                .font(.system(size: 24, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                            Text("Rest")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    Haptic.tap()
                    heartSheet = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: hr.fresh != nil ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .medium))
                        if let b = hr.fresh {
                            Text("\(b)")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("HR Recovery")

                Spacer(minLength: 4)

                // 右侧：1:00 / 2:00 / 3:00，选中项强调色胶囊
                HStack(spacing: 4) {
                    ForEach(presets, id: \.self) { p in
                        let active = (t.preset == p)
                        Button {
                            Haptic.tap(.medium)
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                                if t.running && t.preset == p {
                                    t.stop()
                                } else {
                                    t.begin(p, exercise: exercise)
                                }
                            }
                        } label: {
                            Text(Self.formatClock(p))
                                .font(.system(size: 14, weight: active ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(active ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background {
                                    if active {
                                        Capsule().fill(Theme.accent)
                                    }
                                }
                        }
                        .buttonStyle(PressScale())
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .sheet(isPresented: $heartSheet) { HeartSheet().presentationDetents([.medium, .large]) }
    }
}
