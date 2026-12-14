import ActivityKit
import Foundation

/// 有氧训练的灵动岛 / 锁屏实时活动。开始有氧时开，结束、放弃、重新开始时一定关掉。
@MainActor
final class CardioLiveActivityManager {
    static let shared = CardioLiveActivityManager()

    private var activity: Activity<CardioActivityAttributes>?
    private var lastState: CardioActivityAttributes.ContentState?
    private var lastPush: Date?

    private var isUnitTest: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    func start(sport: CardioSportKind, state: CardioActivityAttributes.ContentState) {
        guard !isUnitTest, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endAll()
        let zh = AppLang.isChinese
        let attr = CardioActivityAttributes(sportRaw: sport.rawValue, title: sport.title(isChinese: zh), symbol: sport.symbolName, isChinese: zh)
        activity = try? Activity.request(attributes: attr, content: .init(state: state, staleDate: nil))
        lastState = state
        lastPush = Date()
        BugLog.add("Cardio: live activity start \(activity == nil ? "failed" : "ok")")
    }

    func update(_ state: CardioActivityAttributes.ContentState, now: Date = Date()) {
        guard let activity else { return }
        guard CardioLiveActivityLogic.shouldPush(old: lastState, new: state, lastPush: lastPush, now: now) else { return }
        lastState = state
        lastPush = now
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    /// 关掉所有有氧实时活动（包括上次 App 被杀后残留的）
    func endAll() {
        let current = activity
        activity = nil
        lastState = nil
        lastPush = nil
        guard !isUnitTest else { return }
        // 先同步拍下现有的，避免把紧接着新开的那个也关掉
        var old = Activity<CardioActivityAttributes>.activities
        if let current, !old.contains(where: { $0.id == current.id }) { old.append(current) }
        guard !old.isEmpty else { return }
        Task {
            for a in old { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
