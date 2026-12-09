import Foundation

/// 完成一组自动开始休息规则（纯逻辑，便于单测）
enum AutoRest {
    /// UserDefaults 键（`xt.` 前缀确保清空所有数据时一并清除），默认开启（true）
    static let enabledKey = "xt.autoRest"

    /// 一组算「填完」：次数格不为空（重量可空，给自重动作用）
    static func isComplete(_ s: SetRow) -> Bool {
        !s.r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 判断要不要自动开始：开关开着 + 这一组填完 + 这一组之前没触发过 + 不是有氧
    static func shouldStart(enabled: Bool, set: SetRow, isCardio: Bool, fired: Set<UUID>) -> Bool {
        enabled && !isCardio && isComplete(set) && !fired.contains(set.id)
    }

    /// 打开已有训练时，把已填完的组 id 全部标记为已触发（改旧组不重新计时）
    static func initialFired(_ w: Workout) -> Set<UUID> {
        var out = Set<UUID>()
        for ex in w.exercises where !ex.isCardio {
            for s in ex.sets where isComplete(s) {
                out.insert(s.id)
            }
        }
        return out
    }
}
