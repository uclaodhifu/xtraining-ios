import Foundation

// 训练流程的纯逻辑（方案 train-flow-1226）：目标重量自动填、每个动作自己的休息时间、热身组、换动作。
// 界面只调用这里，锁屏卡、休息条、记录页三处用同一套数。

/// 今天每组该填多少。优先级：自己填的 → 模板里写的 → 今天目标 → 上次
enum SetTargetPlanner {
    /// 把「上次」换成「今天目标」：返回一份假想的动作，记录页的灰色提示、打勾填入、休息条、锁屏卡都拿它当参考。
    /// 加重：上次最重的那几组换成新重量，次数回到区间下限；
    /// 同重量：重量不变，次数比上次多 1，最多到区间上限（上次已经超过上限就照上次）；
    /// 减载：每组减 10%，次数照上次。热身组和递减组照上次，不动。
    static func reference(
        previous: Exercise?,
        recent: [[SetRow]],
        range: ProgressJudge.RepRange,
        inLb: Bool
    ) -> Exercise? {
        guard var ex = previous, !ex.isCardio, !ex.isTimed else { return previous }
        let history = recent.isEmpty ? [ex.sets] : recent
        let target = ProgressJudge.nextTarget(history: history, range: range, name: ex.name, inLb: inLb)
        let top = ProgressJudge.scoredSets(ex.sets).map(\.weight).max() ?? 0
        let inc = ProgressJudge.step(for: ex.name, inLb: inLb)
        for i in ex.sets.indices where ex.sets[i].normalizedTag == nil {
            let s = ex.sets[i]
            let isTop = top > 0 && abs(s.weight - top) <= 0.001
            switch target.kind {
            case .addWeight where isTop:
                if let w = target.weight { ex.sets[i].w = WU.storeKgString(w) }
                ex.sets[i].r = "\(range.low)"
            case .deload where s.weight > 0:
                let shown = WU.display(s.weight, inLb: inLb)
                let less = max(inc, ((shown * 0.9) / inc).rounded() * inc)
                ex.sets[i].w = WU.storeKgString(WU.toKg(min(less, shown), fromLb: inLb))
            case .addWeight, .addReps, .first, .deload:
                ex.sets[i].r = nextReps(after: s.r, high: range.high)
            }
        }
        return ex
    }

    /// 上次次数 +1，封顶区间上限；组内暂停（10+5）和空着的照原样
    static func nextReps(after last: String, high: Int) -> String {
        guard let n = Int(last.trimmingCharacters(in: .whitespaces)), n > 0 else { return last }
        return "\(max(n, min(n + 1, high)))"
    }
}

/// 每个动作自己的休息时间：深蹲 / 卧推 / 硬拉 3 分钟，其他复合动作 2 分钟，孤立动作 90 秒；改过就记住
enum RestPrefs {
    static let storageKey = "xt.restByExercise"
    /// 「我」页的默认休息：0 = 按动作自动，其他 = 固定秒数
    static let modeKey = "xt.restDefaultMode"
    static let minSeconds = 15
    static let maxSeconds = 600

    static func recommended(for name: String) -> Int {
        let lower = name.lowercased()
        let cn = DataVocab.englishToChineseExercise[lower] ?? name
        if ["深蹲", "硬拉", "卧推"].contains(cn) { return 180 }
        return ProgressJudge.kind(of: name) == .compound ? 120 : 90
    }

    private static func key(_ name: String) -> String {
        DataVocab.englishToChineseExercise[name.lowercased()] ?? name
    }

    static func seconds(for name: String, defaults: UserDefaults = .standard) -> Int {
        let saved = defaults.dictionary(forKey: storageKey) as? [String: Int]
        if let s = saved?[key(name)] { return clamp(s) }
        let fixed = defaults.integer(forKey: modeKey)
        return fixed > 0 ? fixed : recommended(for: name)
    }

    static func remember(_ seconds: Int, for name: String, defaults: UserDefaults = .standard) {
        guard !name.isEmpty else { return }
        var saved = (defaults.dictionary(forKey: storageKey) as? [String: Int]) ?? [:]
        saved[key(name)] = clamp(seconds)
        defaults.set(saved, forKey: storageKey)
    }

    static func clamp(_ s: Int) -> Int { min(maxSeconds, max(minSeconds, s)) }
}

/// 热身三组：目标重量的 45% / 70% / 85%，标 W，不算进正式组
enum WarmUp {
    static let steps: [(ratio: Double, reps: Int)] = [(0.45, 8), (0.70, 5), (0.85, 3)]

    static func sets(targetKg: Double, name: String, inLb: Bool) -> [SetRow] {
        guard targetKg > 0 else { return [] }
        let inc = ProgressJudge.step(for: name, inLb: inLb)
        let shown = WU.display(targetKg, inLb: inLb)
        var out: [SetRow] = []
        var last = 0.0
        for s in steps {
            let w = max(inc, ((shown * s.ratio) / inc).rounded() * inc)
            // 重量很轻时几档会取成一样，或者已经到正式重量：跳过
            guard w > last, w < shown else { continue }
            last = w
            out.append(SetRow(w: WU.storeKgString(WU.toKg(w, fromLb: inLb)), r: "\(s.reps)", tag: "W"))
        }
        return out
    }

    /// 能不能加：还没有热身组，而且一组都没打勾
    static func canAdd(to ex: Exercise) -> Bool {
        !ex.isCardio && !ex.isTimed && !ex.sets.contains { $0.isDone || $0.normalizedTag == "W" }
    }
}

/// 练到一半换动作：只改这一次，打过勾的组留在原来的动作里
enum SwapExercise {
    /// 把 id 这个动作没做完的组换成 newName。原动作有打过勾的组就保留，新动作插在它后面；返回新动作 id
    static func replace(in exercises: inout [Exercise], id: UUID, with newName: String, setup: String? = nil) -> UUID? {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let i = exercises.firstIndex(where: { $0.id == id }), exercises[i].name != name else { return nil }
        let done = exercises[i].sets.filter(\.isDone)
        let left = exercises[i].sets.filter { !$0.isDone && $0.normalizedTag == nil }.count
        // 重量不带过去：新动作按它自己的目标填
        var fresh = Exercise(name: name, sets: (0..<max(1, left)).map { _ in SetRow() })
        fresh.setup = setup
        if done.isEmpty {
            exercises[i] = fresh
        } else {
            exercises[i].sets = done
            exercises.insert(fresh, at: i + 1)
        }
        return fresh.id
    }

    /// 器械被占：先做下一个，这个排到后面（和后面第一个没做完的动作换位置）；返回先做的动作 id
    static func doNextFirst(in exercises: inout [Exercise], id: UUID) -> UUID? {
        guard let i = exercises.firstIndex(where: { $0.id == id }),
              let j = exercises.indices.first(where: { $0 > i && !exercises[$0].isCardio && exercises[$0].sets.contains { !$0.isDone } })
        else { return nil }
        let moved = exercises.remove(at: j)
        exercises.insert(moved, at: i)
        return moved.id
    }

    /// 同部位可以替的动作：不重复今天已有的，练过的排前面
    static func alternatives(for name: String, library: [LibEx], existing: Set<String>, trained: Set<String>, limit: Int = 6) -> [LibEx] {
        let cur = library.first { $0.name == name || $0.enName.lowercased() == name.lowercased() }
        guard let part = cur?.part ?? Parts.of(name) else { return [] }
        let pool = library.filter { $0.part == part && $0.name != cur?.name && !existing.contains($0.name) }
        return Array((pool.filter { trained.contains($0.name) } + pool.filter { !trained.contains($0.name) }).prefix(limit))
    }
}

/// 新记录页要显示的数（纯逻辑，便于单测）
enum FocusLogic {
    /// 自重动作：没有重量时写「自重」，不写 0
    static func isBodyweight(_ name: String) -> Bool {
        let cn = DataVocab.englishToChineseExercise[name.lowercased()] ?? name
        return ["引体", "双杠", "俯卧撑", "卷腹", "举腿", "健腹轮", "转体", "平板"].contains { cn.contains($0) }
    }

    /// 改这一组的重量：后面还没做、原本和这组一样重的正式组跟着改，不用每组重调
    static func setWeight(_ kg: String, in ex: inout Exercise, at i: Int, reference: Exercise?) {
        guard ex.sets.indices.contains(i) else { return }
        let old = EntryFlowLogic.resolveTargetValues(for: ex, setIndex: i, historyPrevExercise: reference).weightKg
        let follow = ex.sets.indices.filter { j in
            j > i && !ex.sets[j].isDone && ex.sets[j].normalizedTag == nil && ex.sets[i].normalizedTag == nil
                && EntryFlowLogic.resolveTargetValues(for: ex, setIndex: j, historyPrevExercise: reference).weightKg == old
        }
        ex.sets[i].w = kg
        ex.sets[i].p = nil
        for j in follow { ex.sets[j].w = kg; ex.sets[j].p = nil }
    }

    /// 完成这一组后休息页上那行绿字：重量破了历史最重才说新纪录
    static func recordLine(weightKg: Double, allBest: Double?, lastBest: Double?, unit: String, inLb: Bool, isChinese: Bool) -> String? {
        guard weightKg > 0, let allBest, allBest > 0, weightKg > allBest + 0.001 else { return nil }
        let base = lastBest ?? allBest
        let d = WU.deltaText(weightKg - base, inLb: inLb)
        return isChinese ? "新纪录，比上次多 \(d) \(unit)" : "New record, \(d) \(unit) more than last time"
    }

    /// 结束时丢掉模板里没做、也没填次数的空组；一组都没打勾的旧式记录不动
    static func dropUntouched(_ exercises: [Exercise]) -> [Exercise] {
        guard AutoRest.usesCheckedMode(in: exercises) else { return exercises }
        return exercises.compactMap { ex in
            guard !ex.isCardio else { return ex }
            var e = ex
            e.sets.removeAll { !$0.isDone && $0.r.trimmingCharacters(in: .whitespaces).isEmpty && $0.inkR == nil && $0.inkW == nil }
            return e.sets.isEmpty ? nil : e
        }
    }

    /// 点「今天休息」时收掉没练完的训练：只留真做过的组。
    /// 打过勾就只算打勾的；没打过勾的，去掉和模板一模一样、没动过的。什么都没做返回 nil
    static func closedForRest(_ draft: Workout, plans: [[PrepEx]]) -> Workout? {
        func key(_ name: String, _ s: SetRow) -> String { "\(name)|\(s.w)|\(s.r)|\(s.min)" }
        let planned = Set(plans.flatMap { $0 }.flatMap { x in x.setRows.map { key(x.name, $0) } })
        let checked = AutoRest.usesCheckedMode(in: draft.exercises)
        var w = draft
        w.exercises = draft.exercises.compactMap { ex in
            var e = ex
            e.name = ex.name.trimmingCharacters(in: .whitespaces)
            guard !e.name.isEmpty else { return nil }
            e.sets.removeAll { s in
                if s.isDone || s.inkR != nil || s.inkW != nil { return false }
                if ex.isCardio {
                    return s.min.trimmingCharacters(in: .whitespaces).isEmpty || planned.contains(key(ex.name, s))
                }
                return checked || !AutoRest.isComplete(s) || planned.contains(key(ex.name, s))
            }
            return e.sets.isEmpty ? nil : e
        }
        if w.exercises.isEmpty && w.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        for x in w.exercises { if let p = Parts.of(x.name), !w.parts.contains(p) { w.parts.append(p) } }
        w.parts = Parts.all.filter { w.parts.contains($0) }
        return w
    }
}
