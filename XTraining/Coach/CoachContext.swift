import Foundation

// MARK: - 把 X Training 里的真实训练数据整理成大队长能读的档案
// 正在练的动作和组、今天的计划、近 7 天每个部位的组数、这些动作最近几次的重量、体重、身体备注

struct CoachContext {
    var items: [(String, String)] = []
    var summary = ""          // 输入框上方那一行：今天 胸 12 组 · 近7天 46 组 · 3 个动作的历史

    static let injuryKey = "xt.coach.injury"

    @MainActor
    static func build(store: Store, current: Workout?) -> CoachContext {
        var c = CoachContext()
        let u = WU.s
        let today = Day.today
        // 正在练的这次（训练页打开时）或今天已经保存的训练
        let live: [Workout] = {
            if let w = current, !w.exercises.isEmpty { return [w] }
            return store.todays
        }()

        // 今天的计划
        var plan = ""
        if store.restDays.contains(today) { plan = "今天是休息日" }
        else if store.cycle.on && !store.cycle.start.isEmpty {
            let i = store.cycle.index()
            if i < store.cycle.steps.count {
                plan = "训练循环第 \(i + 1)/\(store.cycle.steps.count) 天：" + Cycle.name(store.cycle.steps[i])
            }
        }
        let parts = Array(Set(live.flatMap(\.parts))).sorted { (Parts.all.firstIndex(of: $0) ?? 9) < (Parts.all.firstIndex(of: $1) ?? 9) }
        if !parts.isEmpty { plan += (plan.isEmpty ? "" : "；") + "今天在练：" + parts.joined(separator: "+") }
        if !plan.isEmpty { c.items.append(("今日计划", plan)) }

        // 正在练的动作和每一组
        var liveNames: [String] = []
        var lines: [String] = []
        for w in live {
            for x in w.exercises where !x.name.isEmpty {
                liveNames.append(x.name)
                let filled = x.sets.filter { !$0.r.isEmpty || !$0.w.isEmpty || !$0.min.isEmpty }
                if x.isCardio {
                    let m = filled.compactMap { Double($0.min) }.reduce(0, +)
                    lines.append("\(x.name) \(m > 0 ? fmtNum(m) + "分钟" : "还没记")")
                } else {
                    let s = filled.map { setText($0, u) }.joined(separator: "，")
                    lines.append("\(x.name)：" + (s.isEmpty ? "还没开始" : s) + (x.setup.map { $0.isEmpty ? "" : "（器械设置：\($0)）" } ?? ""))
                }
            }
        }
        if !lines.isEmpty { c.items.append((current != nil ? "这次训练（正在练）" : "今天已练", lines.joined(separator: "；"))) }
        if let w = live.first {
            var extra: [String] = []
            if let m = w.mood, m >= 0, m < Parts.moods.count { extra.append("感受：" + Parts.moods[m]) }
            let n = w.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { extra.append("备注：" + String(n.prefix(120))) }
            if !extra.isEmpty { c.items.append(("这次的感受/备注", extra.joined(separator: "；"))) }
        }

        // 近 7 天每个部位的直接组数（有氧不算组）
        let week = store.workouts.filter { Day.between($0.date, today) < 7 && Day.between($0.date, today) >= 0 && $0.id != current?.id }
            + (current.map { [$0] } ?? [])
        var byPart: [String: Int] = [:]
        var total = 0
        for w in week {
            for x in w.exercises where !x.isCardio {
                let n = x.sets.filter { !$0.r.isEmpty }.count
                guard n > 0 else { continue }
                let p = Parts.of(x.name) ?? w.parts.first(where: { $0 != "有氧" }) ?? "其他"
                byPart[p, default: 0] += n
                total += n
            }
        }
        let cardio = week.reduce(0.0) { $0 + $1.cardioMin }
        if total > 0 || cardio > 0 {
            let ps = (Parts.strength + ["其他"]).compactMap { p in byPart[p].map { "\(p) \($0) 组" } }
            var s = "共 \(total) 组（只算直接组，协同肌没折算）"
            if !ps.isEmpty { s += "：" + ps.joined(separator: "、") }
            let skipped = Parts.strength.filter { byPart[$0] == nil }
            if !skipped.isEmpty && total > 0 { s += "；这周还没练：" + skipped.joined(separator: "、") }
            if cardio > 0 { s += "；有氧 \(fmtNum(cardio)) 分钟" }
            c.items.append(("近7天容量", s))
        }
        let trainDays = Set(store.workouts.filter { Day.between($0.date, today) < 28 && !$0.exercises.isEmpty }.map(\.date)).count
        if trainDays > 0 { c.items.append(("训练频率", "近 4 周练了 \(trainDays) 天，连续打卡 \(store.streak) 天")) }

        // 这些动作最近 3 次（今天以前）的记录；没在练就看最近练得最多的 4 个动作
        var names = (NSOrderedSet(array: liveNames.filter { Parts.of($0) != "有氧" }).array as? [String]) ?? []
        if names.isEmpty {
            var cnt: [String: Int] = [:]
            for w in store.sorted.prefix(12) { for x in w.exercises where !x.isCardio { cnt[x.name, default: 0] += 1 } }
            names = cnt.sorted { $0.value > $1.value }.prefix(4).map(\.key)
        }
        var hist: [String] = []
        for name in names.prefix(6) {
            let past = store.sorted.filter { $0.id != current?.id && $0.date <= today }
                .compactMap { w in w.exercises.first(where: { $0.name == name }).map { (w.date, $0) } }
                .filter { $0.1.best > 0 }
                .prefix(3)
            guard !past.isEmpty else { continue }
            let s = past.map { p -> String in
                let x: Exercise = p.1
                let top = x.sets.max(by: { $0.weight < $1.weight }).map { setText($0, u) } ?? ""
                return "\(Day.label(p.0)) \(x.sets.count)组 顶组 \(top)"
            }.joined(separator: "；")
            let best = store.workouts.compactMap { $0.exercises.first(where: { $0.name == name })?.best }.max() ?? 0
            hist.append("\(name)（历史最重 \(fmtNum(best))\(u)）：\(s)")
        }
        if !hist.isEmpty { c.items.append(("近期重量记录", hist.joined(separator: "\n  "))) }

        // 体重
        let ws = store.weights.sorted { $0.date < $1.date }
        if let last = ws.last {
            var s = "\(fmtNum(last.kg))kg（\(Day.label(last.date))）"
            if let old = ws.last(where: { Day.between($0.date, last.date) >= 28 }) {
                let d = last.kg - old.kg
                s += "，近一个月 \(d >= 0 ? "+" : "")\(fmtNum((d * 10).rounded() / 10))kg"
            }
            c.items.append(("体重", s))
        }

        // 伤病 / 身体备注（大队长设置里自己写的）
        let injury = (UserDefaults.standard.string(forKey: injuryKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !injury.isEmpty { c.items.append(("伤病/身体备注", String(injury.prefix(300)))) }
        c.items.append(("重量单位", u))

        // 一行摘要
        var sum: [String] = []
        var todaySets = 0
        for w in live { for x in w.exercises where !x.isCardio { todaySets += x.sets.filter { !$0.r.isEmpty }.count } }
        let strong = parts.filter { $0 != "有氧" }.joined(separator: "·")
        if !live.isEmpty { sum.append("今天 " + (strong.isEmpty ? "" : strong + " ") + "\(todaySets) 组") }
        if total > 0 { sum.append("近7天 \(total) 组") }
        if !hist.isEmpty { sum.append("\(hist.count) 个动作的历史") }
        if !injury.isEmpty { sum.append("身体备注") }
        c.summary = sum.isEmpty ? "还没有训练记录，先练一次再来问更准" : sum.joined(separator: " · ")
        return c
    }

    private static func setText(_ s: SetRow, _ u: String) -> String {
        let w = s.w.isEmpty ? "" : s.w + u
        let r = s.r.isEmpty ? "" : s.r + "次"
        if w.isEmpty { return r.isEmpty ? "—" : "自重×" + r }
        return r.isEmpty ? w : w + "×" + r
    }
}
