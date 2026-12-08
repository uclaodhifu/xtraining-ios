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
        let sep = AppLang.isChinese ? "；" : "; "
        let listSep = AppLang.isChinese ? "、" : ", "
        // 正在练的这次（训练页打开时）或今天已经保存的训练
        let live: [Workout] = {
            if let w = current, !w.exercises.isEmpty { return [w] }
            return store.todays
        }()

        // 今天的计划
        var plan = ""
        if store.restDays.contains(today) {
            plan = String(localized: "Today is a rest day")
        } else if store.cycle.on && !store.cycle.start.isEmpty {
            let i = store.cycle.index()
            if i < store.cycle.steps.count {
                plan = String(localized: "Cycle day \(i + 1)/\(store.cycle.steps.count): \(Cycle.name(store.cycle.steps[i]))")
            }
        }
        let parts = Array(Set(live.flatMap(\.parts))).sorted { (Parts.all.firstIndex(of: $0) ?? 9) < (Parts.all.firstIndex(of: $1) ?? 9) }
        if !parts.isEmpty {
            let partsText = DataVocab.partsJoined(parts, separator: "+")
            let trained = String(localized: "Training today: \(partsText)")
            plan += (plan.isEmpty ? "" : sep) + trained
        }
        if !plan.isEmpty { c.items.append((String(localized: "Today's Plan"), plan)) }

        // 正在练的动作和每一组
        var liveNames: [String] = []
        var lines: [String] = []
        for w in live {
            for x in w.exercises where !x.name.isEmpty {
                liveNames.append(x.name)
                let exDisp = x.displayName
                let filled = x.sets.filter { !$0.r.isEmpty || !$0.w.isEmpty || !$0.min.isEmpty }
                if x.isCardio {
                    let m = filled.compactMap { Double($0.min) }.reduce(0, +)
                    let cardioStr = m > 0 ? String(localized: "\(fmtNum(m)) min") : String(localized: "not logged yet")
                    lines.append("\(exDisp) \(cardioStr)")
                } else {
                    let exLb = WU.lb(for: x.name)
                    let exUnit = WU.symbol(for: x.name)
                    let s = filled.map { setText($0, exUnit, inLb: exLb) }.joined(separator: AppLang.isChinese ? "，" : ", ")
                    let setPart = s.isEmpty ? String(localized: "not started") : s
                    let setupPart = x.setup.map { $0.isEmpty ? "" : String(localized: " (Setup: \($0))") } ?? ""
                    lines.append("\(exDisp): \(setPart)\(setupPart)")
                }
            }
        }
        if !lines.isEmpty {
            c.items.append((current != nil ? String(localized: "Current Workout") : String(localized: "Today's Workout"), lines.joined(separator: sep)))
        }
        if let w = live.first {
            var extra: [String] = []
            if let m = w.mood, m >= 0, m < Parts.moods.count { extra.append(String(localized: "Mood: \(Parts.moods[m])")) }
            let n = w.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { extra.append(String(localized: "Notes: \(String(n.prefix(120)))")) }
            if !extra.isEmpty { c.items.append((String(localized: "Session Notes"), extra.joined(separator: sep))) }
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
                let p = Parts.of(x.name) ?? w.parts.first(where: { $0 != "有氧" }) ?? "__other__"
                byPart[p, default: 0] += n
                total += n
            }
        }
        let cardio = week.reduce(0.0) { $0 + $1.cardioMin }
        if total > 0 || cardio > 0 {
            let ps = (Parts.strength + ["__other__"]).compactMap { p -> String? in
                guard let count = byPart[p] else { return nil }
                let label = p == "__other__" ? String(localized: "Other") : Parts.display(p)
                return String(localized: "\(label) \(count) sets")
            }
            var s = String(localized: "\(total) direct sets total")
            if !ps.isEmpty { s += (AppLang.isChinese ? "：" : ": ") + ps.joined(separator: listSep) }
            let skipped = Parts.strength.filter { byPart[$0] == nil }.map { Parts.display($0) }
            if !skipped.isEmpty && total > 0 {
                s += sep + String(localized: "Not trained yet this week: \(skipped.joined(separator: listSep))")
            }
            if cardio > 0 { s += sep + String(localized: "Cardio \(fmtNum(cardio)) min") }
            c.items.append((String(localized: "7-Day Volume"), s))
        }
        let trainDays = Set(store.workouts.filter { Day.between($0.date, today) < 28 && !$0.exercises.isEmpty }.map(\.date)).count
        if trainDays > 0 {
            c.items.append((String(localized: "Frequency"), String(localized: "\(trainDays) training days in past 4 weeks, \(store.streak)-day streak")))
        }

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
            let exLb = WU.lb(for: name)
            let exUnit = WU.symbol(for: name)
            let s = past.map { p -> String in
                let x: Exercise = p.1
                let top = x.sets.max(by: { $0.weight < $1.weight }).map { setText($0, exUnit, inLb: exLb) } ?? ""
                return String(localized: "\(Day.label(p.0)) \(x.sets.count) sets, top \(top)")
            }.joined(separator: sep)
            let best = store.workouts.compactMap { $0.exercises.first(where: { $0.name == name })?.best }.max() ?? 0
            let bestStr = WU.displayText(best, inLb: exLb) + exUnit
            hist.append(String(localized: "\(DataVocab.exercise(name)) (PR \(bestStr)): \(s)"))
        }
        if !hist.isEmpty { c.items.append((String(localized: "Recent Lifts"), hist.joined(separator: "\n  "))) }

        // 体重（始终固定按 kg 输出，不随训练重量 kg/lb 切换）
        let ws = store.weights.sorted { $0.date < $1.date }
        if let last = ws.last {
            var s = "\(WU.displayText(last.kg, inLb: false))kg (\(Day.label(last.date)))"
            if let old = ws.last(where: { Day.between($0.date, last.date) >= 28 }) {
                let d = last.kg - old.kg
                let sign = d >= 0 ? "+" : "-"
                let deltaStr = "\(sign)\(WU.deltaText(d, inLb: false))kg"
                s += (AppLang.isChinese ? "，" : ", ") + String(localized: "past month \(deltaStr)")
            }
            c.items.append((String(localized: "Body Weight"), s))
        }

        // 伤病 / 身体备注（大队长设置里自己写的）
        let injury = (UserDefaults.standard.string(forKey: injuryKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !injury.isEmpty { c.items.append((String(localized: "Injury / Body Notes"), String(injury.prefix(300)))) }
        c.items.append((String(localized: "Weight Unit"), u))

        // 一行摘要
        var sum: [String] = []
        var todaySets = 0
        for w in live { for x in w.exercises where !x.isCardio { todaySets += x.sets.filter { !$0.r.isEmpty }.count } }
        let strong = DataVocab.partsJoined(parts.filter { $0 != "有氧" }, separator: "·")
        if !live.isEmpty {
            if strong.isEmpty {
                sum.append(String(localized: "Today \(todaySets) sets"))
            } else {
                sum.append(String(localized: "Today \(strong) \(todaySets) sets"))
            }
        }
        if total > 0 { sum.append(String(localized: "7d \(total) sets")) }
        if !hist.isEmpty { sum.append(String(localized: "\(hist.count) exercise histories")) }
        if !injury.isEmpty { sum.append(String(localized: "Body notes")) }
        c.summary = sum.isEmpty ? String(localized: "No workouts yet—log a session for tailored advice") : sum.joined(separator: " · ")
        return c
    }

    private static func setText(_ s: SetRow, _ u: String, inLb: Bool = WU.lb) -> String {
        let wDisp = WU.displayString(fromStoredKg: s.w, inLb: inLb)
        let w = wDisp.isEmpty ? "" : wDisp + u
        let r = s.r.isEmpty ? "" : String(localized: "\(s.r) reps")
        if w.isEmpty { return r.isEmpty ? "—" : String(localized: "BW × \(r)") }
        return r.isEmpty ? w : w + " × " + s.r
    }
}
