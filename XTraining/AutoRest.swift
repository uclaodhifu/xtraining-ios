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

    /// 锁屏卡「今天 7 / 22 组」：本次训练所有力量动作的组数，打了勾或填了次数都算完成
    static func dayProgress(_ exercises: [Exercise]) -> (done: Int, total: Int) {
        var done = 0, total = 0
        for ex in exercises where !ex.isCardio {
            for s in ex.sets {
                total += 1
                if s.done == true || isComplete(s) { done += 1 }
            }
        }
        return (done, total)
    }

    /// 整次训练是否进入「打勾口径」：只要任意一组力量或计时动作打过勾，就只算打勾的组；
    /// 一组都没打勾时（兼容未打勾的手填记录），才按「填了次数」算。
    static func usesCheckedMode(in exercises: [Exercise]) -> Bool {
        exercises.contains { !$0.isCardio && $0.sets.contains(where: \.isDone) }
    }

    /// 按统一口径返回某个动作的已完成组（排除有氧）
    static func completedSets(of exercise: Exercise, in workoutExercises: [Exercise]) -> [SetRow] {
        guard !exercise.isCardio else { return [] }
        let checkedOnly = usesCheckedMode(in: workoutExercises)
        return exercise.sets.filter { checkedOnly ? $0.isDone : isComplete($0) }
    }

    /// 按统一口径计算本次训练的力量/计时完成组数与总组数（供小结、首页草稿进度与练完大卡共用）
    static func effectiveProgress(in exercises: [Exercise]) -> (done: Int, total: Int) {
        let checkedOnly = usesCheckedMode(in: exercises)
        var done = 0
        var total = 0
        for ex in exercises where !ex.isCardio {
            for s in ex.sets {
                total += 1
                if checkedOnly ? s.isDone : isComplete(s) {
                    done += 1
                }
            }
        }
        return (done, total)
    }

    /// 按统一口径计算本次训练的总重量（kg），自动跳过有氧和计时动作
    static func effectiveVolumeKg(in exercises: [Exercise]) -> Double {
        let checkedOnly = usesCheckedMode(in: exercises)
        var vol = 0.0
        for ex in exercises where !ex.isCardio && !ex.isTimed {
            for s in ex.sets where (checkedOnly ? s.isDone : isComplete(s)) {
                vol += s.weight * s.reps
            }
        }
        return vol
    }
}

struct NextUp: Equatable {
    let exerciseID: UUID
    let setID: UUID
    let exerciseIndex: Int
    let setIndex: Int
}

extension AutoRest {
    /// 下一组：先找 anchor 这个动作里没打勾的，再往后找，最后回到前面漏掉的
    static func nextUp(in exercises: [Exercise], anchor: UUID?) -> NextUp? {
        nextUp(in: exercises, anchor: anchor, excludingSetID: nil)
    }

    /// 同 `nextUp(in:anchor:)`，但允许临时把刚填完（尚未打勾）的那一组视为已完成，避免指回自己
    static func nextUp(in exercises: [Exercise], anchor: UUID?, excludingSetID: UUID?) -> NextUp? {
        guard !exercises.isEmpty else { return nil }
        let start = anchor.flatMap { id in exercises.firstIndex { $0.id == id } } ?? 0
        for k in 0..<exercises.count {
            let xi = (start + k) % exercises.count
            let ex = exercises[xi]
            guard !ex.isCardio,
                  let si = ex.sets.firstIndex(where: { !$0.isDone && $0.id != excludingSetID }) else { continue }
            return NextUp(exerciseID: ex.id, setID: ex.sets[si].id, exerciseIndex: xi, setIndex: si)
        }
        return nil
    }
}
