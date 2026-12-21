import Foundation

// MARK: - 把 X Training 里的真实训练数据整理成大队长能读的档案（已拆分为 CoachSnapshot 采集 + 渲染两段）

struct CoachContext: Equatable {
    var items: [(String, String)] = []
    var summary = ""          // 输入框上方那一行：今天 胸 12 组 · 近7天 46 组 · 3 个动作的历史
    var snapshot: CoachSnapshot? = nil

    static let injuryKey = "xt.coach.injury"

    static func == (lhs: CoachContext, rhs: CoachContext) -> Bool {
        lhs.summary == rhs.summary
            && lhs.snapshot == rhs.snapshot
            && lhs.items.count == rhs.items.count
            && zip(lhs.items, rhs.items).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    /// 同步构建（保持兼容现有调用方与单元测试，恢复数据使用缓存）
    @MainActor
    static func build(store: Store, current: Workout?, viewingContext: String? = nil, budget: Int = 3500) -> CoachContext {
        let snap = CoachSnapshot.collectSync(store: store, current: current, viewingContext: viewingContext)
        return from(snapshot: snap, budget: budget)
    }

    /// 异步构建（每次发消息调用：重新采集全部 Store + 带 300ms 超时兜底的 HealthKit 恢复数据）
    @MainActor
    static func buildAsync(store: Store, current: Workout?, viewingContext: String? = nil, budget: Int = 3500) async -> CoachContext {
        let snap = await CoachSnapshot.collect(store: store, current: current, viewingContext: viewingContext)
        return from(snapshot: snap, budget: budget)
    }

    static func from(
        snapshot: CoachSnapshot,
        budget: Int = 3500,
        enabledGroups: Set<CoachShareGroup>? = nil,
        healthConsented: Bool? = nil
    ) -> CoachContext {
        CoachContext(
            items: CoachSnapshot.render(
                snapshot,
                budget: budget,
                enabledGroups: enabledGroups,
                healthConsented: healthConsented
            ),
            summary: CoachSnapshot.summary(snapshot),
            snapshot: snapshot
        )
    }
}
