import SwiftUI

// 训练进步判定：全 App 统一一把尺子（方案「训练逻辑优化-加重减重颜色」2026-12-21）
//
// ① 颜色：比上次多 = 绿，少 = 红，一样 = 灰「=」，按计划减载 = 蓝，不算退步。
//    热身组 W、递减组 D 变淡，不参与比较；正式组按顺序和上次的正式组对齐。
// ② 进步：取这个动作最好的一组正式组，力量分 = 重量 × (1 + 次数 ÷ 30)（Overload.e1）。
//    比上次高 0.5% 以上 = 进步；±0.5% 内 = 持平；更低 = 退步。同重量多做次数一定算进步。
// ③ 下次练多少：次数区间（模板优先，否则按动作类型默认）+ 双进阶 + 连续 3 次退步建议减 10%。
//
// 首页今日卡、记录页、训练日志、进步页花瓣、渐进超负荷页都调用这里。

/// 一个动作这次和上次比的结论
enum ProgressVerdict: Equatable {
    case up       // ↑ 进步
    case same     // = 持平
    case down     // ↓ 退步
    case deload   // ↓ 减载（按计划主动减，不算退步）
    case none     // 没有上次，无法比较

    /// 旧的三态涨跌（训练日志、表格等只认 up/same/down/none 的地方用）
    var trend: Trend {
        switch self {
        case .up: return .up
        case .same: return .same
        case .down: return .down
        case .deload, .none: return .none
        }
    }

    var color: Color { ProgressColor.verdict(self) }

    var symbol: String? {
        switch self {
        case .up: return "arrow.up"
        case .same: return "equal"
        case .down, .deload: return "arrow.down"
        case .none: return nil
        }
    }

    var label: String {
        let zh = AppLang.isChinese
        switch self {
        case .up: return zh ? "进步" : "Up"
        case .same: return zh ? "持平" : "Same"
        case .down: return zh ? "退步" : "Down"
        case .deload: return zh ? "减载" : "Deload"
        case .none: return ""
        }
    }
}

/// 涨跌颜色常量：全 App 只用这一组（ui-rules 第 4 条：系统绿 / 系统红，只改文字颜色）
enum ProgressColor {
    static let up = Color(.systemGreen)
    static let down = Color(.systemRed)
    static let same = Color.secondary
    static let deload = Color(.systemBlue)
    /// 热身组 / 递减组：变淡
    static let muted = Color.secondary.opacity(0.55)

    static func verdict(_ v: ProgressVerdict) -> Color {
        switch v {
        case .up: return up
        case .same: return same
        case .down: return down
        case .deload: return deload
        case .none: return Color.primary
        }
    }

    static func trend(_ t: Trend) -> Color {
        switch t {
        case .up: return up
        case .down: return down
        case .same: return same
        case .none: return Color.primary
        }
    }
}

enum ProgressJudge {
    /// 力量分差在 ±0.5% 内算持平
    static let tolerance = 0.005

    // MARK: - 正式组

    /// 正式组：去掉热身组 W 和递减组 D
    static func workingSets(_ sets: [SetRow]) -> [SetRow] {
        sets.filter { $0.normalizedTag == nil }
    }

    /// 参与比较的正式组：重量、次数都填了
    static func scoredSets(_ sets: [SetRow]) -> [SetRow] {
        workingSets(sets).filter { $0.weight > 0 && $0.reps > 0 }
    }

    /// 这一组是第几个正式组（从 0 数）；热身 / 递减组返回 nil
    static func workingIndex(at index: Int, in sets: [SetRow]) -> Int? {
        guard index >= 0, index < sets.count, sets[index].normalizedTag == nil else { return nil }
        return sets[..<index].filter { $0.normalizedTag == nil }.count
    }

    /// 记录页每组的「上次」：正式组按顺序和上次的正式组对齐；热身 / 递减组和上次同标记的组按顺序对齐（只显示，不比较）
    static func alignedPrevious(at index: Int, in sets: [SetRow], previous: [SetRow]?) -> SetRow? {
        guard let previous, index >= 0, index < sets.count else { return nil }
        let tag = sets[index].normalizedTag
        let k = sets[..<index].filter { $0.normalizedTag == tag }.count
        let same = previous.filter { $0.normalizedTag == tag }
        return k < same.count ? same[k] : nil
    }

    // MARK: - 最好一组 + 结论

    struct Best: Equatable {
        let weight: Double   // kg
        let reps: Double
        var score: Double { Overload.e1(weight, reps) }
    }

    /// 这个动作最好的一组正式组（力量分最高；一样高取更重的）
    static func best(_ sets: [SetRow]) -> Best? {
        let ss = scoredSets(sets)
        guard let top = ss.max(by: { a, b in
            let sa = Overload.e1(a.weight, a.reps), sb = Overload.e1(b.weight, b.reps)
            return sa != sb ? sa < sb : a.weight < b.weight
        }) else { return nil }
        return Best(weight: top.weight, reps: top.reps)
    }

    /// 统一结论。deloadPlanned = 上次之前已连续 3 次退步（这次是建议的减载）
    static func verdict(_ cur: Best?, _ prev: Best?, deloadPlanned: Bool = false) -> ProgressVerdict {
        guard let cur, let prev else { return .none }
        let raw: ProgressVerdict
        if abs(cur.weight - prev.weight) <= 0.001, abs(cur.reps - prev.reps) > 0.001 {
            // 同重量：多做次数一定算进步，少做算退步
            raw = cur.reps > prev.reps ? .up : .down
        } else if cur.score > prev.score * (1 + tolerance) {
            raw = .up
        } else if cur.score >= prev.score * (1 - tolerance) {
            raw = .same
        } else {
            raw = .down
        }
        if raw == .down && deloadPlanned { return .deload }
        return raw
    }

    static func verdict(_ cur: [SetRow], _ prev: [SetRow]?, deloadPlanned: Bool = false) -> ProgressVerdict {
        guard let prev else { return .none }
        return verdict(best(cur), best(prev), deloadPlanned: deloadPlanned)
    }

    static func verdict(_ cur: Exercise, _ prev: Exercise?, deloadPlanned: Bool = false) -> ProgressVerdict {
        verdict(cur.sets, prev?.sets, deloadPlanned: deloadPlanned)
    }

    /// 连续退步几次后建议减载
    static let deloadAfter = 3

    /// 按时间顺序（旧 → 新）的每次最好一组 → 每次的结论（第一次是 .none）。
    /// 连续 3 次退步后，下一次如果更低 = 减载（蓝色，不算退步），减载后重新计数。
    static func verdicts(_ bests: [Best?]) -> [ProgressVerdict] {
        var out: [ProgressVerdict] = []
        var downStreak = 0
        var lastBest: Best? = nil
        for b in bests {
            guard let b else { out.append(.none); continue }
            let v = verdict(b, lastBest, deloadPlanned: downStreak >= deloadAfter)
            out.append(v)
            switch v {
            case .down: downStreak += 1
            case .none: break
            default: downStreak = 0
            }
            lastBest = b
        }
        return out
    }

    /// 只看历史（旧 → 新）末尾连续退步了几次
    static func downStreak(_ bests: [Best?]) -> Int {
        var n = 0
        for v in verdicts(bests).reversed() {
            if v == .down { n += 1 } else if v == .none { continue } else { break }
        }
        return n
    }

    /// 历史（旧 → 新，不含这次）是否已经到了该减载的时候
    static func deloadDue(_ history: [Best?]) -> Bool { downStreak(history) >= deloadAfter }

    // MARK: - 每组的重量 / 次数各自涨跌（记录页每组一行）

    /// 一组正式组和上次同一组比：重量、次数各自给出涨跌（同时显示）。热身 / 递减组不比较。
    static func setTrends(_ cur: SetRow, _ prev: SetRow?) -> (weight: Trend, reps: Trend) {
        guard cur.normalizedTag == nil, let prev, prev.normalizedTag == nil else { return (.none, .none) }
        func cmp(_ a: Double?, _ b: Double?) -> Trend {
            guard let a, a > 0, let b, b > 0 else { return .none }
            if a > b + 0.001 { return .up }
            if a < b - 0.001 { return .down }
            return .same
        }
        return (cmp(Double(cur.w), Double(prev.w)), cmp(SetRow.total(cur.r), SetRow.total(prev.r)))
    }

    /// 每组小字差值：重量 +2.5 / −5 / =，次数 +1 / −1 / =（重量按该动作显示单位换算后再相减）
    static func deltaLabel(cur: Double, prev: Double, isWeight: Bool, inLb: Bool) -> String {
        let a = isWeight ? WU.display(cur, inLb: inLb) : cur
        let b = isWeight ? WU.display(prev, inLb: inLb) : prev
        let d = ((a - b) * 100).rounded() / 100
        if abs(d) < 0.01 { return "=" }
        return (d > 0 ? "+" : "−") + fmtNum(abs(d))
    }

    // MARK: - 下次练多少（双进阶）

    struct RepRange: Equatable {
        let low: Int
        let high: Int
        var text: String { low == high ? "\(low)" : "\(low)–\(high)" }
    }

    /// 解析模板里写的次数：「6-8」「6–8」「8~12」「10」
    static func parseRange(_ s: String?) -> RepRange? {
        guard let s else { return nil }
        let nums = s.split(whereSeparator: { !"0123456789".contains($0) }).compactMap { Int($0) }.filter { $0 > 0 && $0 < 100 }
        guard let a = nums.first else { return nil }
        let b = nums.count >= 2 ? nums[1] : a
        return RepRange(low: min(a, b), high: max(a, b))
    }

    enum ExerciseKind: Equatable { case compound, isolation, highRep }

    /// 按动作名粗分：复合 6–10，孤立 10–15，侧平举 / 提踵 / 面拉 12–20
    static func kind(of name: String) -> ExerciseKind {
        let lower = name.lowercased()
        let cn = DataVocab.englishToChineseExercise[lower] ?? name
        func has(_ keys: [String]) -> Bool { keys.contains { cn.contains($0) || lower.contains($0) } }
        if has(["侧平举", "提踵", "面拉", "lateral raise", "calf", "face pull"]) { return .highRep }
        if has(["深蹲", "硬拉", "卧推", "推举", "划船", "引体", "腿举", "臀推", "双杠", "箭步", "弓步", "下拉", "哈克", "保加利亚",
                "squat", "deadlift", "bench", "press", "row", "pull-up", "pullup", "chin-up", "dip", "lunge", "pulldown", "hip thrust", "rdl"]) {
            return .compound
        }
        return .isolation
    }

    static func defaultRange(for name: String) -> RepRange {
        switch kind(of: name) {
        case .compound: return RepRange(low: 6, high: 10)
        case .isolation: return RepRange(low: 10, high: 15)
        case .highRep: return RepRange(low: 12, high: 20)
        }
    }

    /// 次数区间：模板里写了优先用模板，没写按动作类型默认
    static func repRange(for name: String, template: String?) -> RepRange {
        parseRange(template) ?? defaultRange(for: name)
    }

    /// 模板（训练周期里每天的动作）里这个动作写的次数
    static func templateReps(for name: String, cycle: Cycle) -> String? {
        (cycle.plans ?? []).flatMap { $0 }.first { $0.name == name && parseRange($0.reps) != nil }?.reps
    }

    /// 加重一档（显示单位）：杠铃 2.5 kg / 5 lb；哑铃 2 kg / 5 lb；器械 / 其他按最小档 2.5 kg / 5 lb
    static func step(for name: String, inLb: Bool) -> Double {
        if inLb { return 5 }
        let lower = name.lowercased()
        let cn = DataVocab.englishToChineseExercise[lower] ?? name
        return (cn.contains("哑铃") || lower.contains("dumbbell") || lower.contains("db ")) ? 2 : 2.5
    }

    struct Target: Equatable {
        enum Kind: Equatable { case first, addWeight, addReps, deload }
        let kind: Kind
        let weight: Double?    // kg；第一次练为 nil
        let range: RepRange

        /// 卡片上的主文案：「今天 102.5 kg × 6–8」
        func title(unit: String, inLb: Bool) -> String {
            let zh = AppLang.isChinese
            guard let weight else { return zh ? "今天 \(range.text) 次" : "Today \(range.text) reps" }
            let w = WU.displayText(weight, inLb: inLb)
            return zh ? "今天 \(w) \(unit) × \(range.text)" : "Today \(w) \(unit) × \(range.text)"
        }

        /// 下面一行小字：为什么
        func reason(lastWeight: Double?, sets: Int, unit: String, inLb: Bool) -> String {
            let zh = AppLang.isChinese
            switch kind {
            case .first:
                return zh ? "第一次练：选一个能做到 \(range.high) 次、还留 1–2 次余力的重量"
                          : "First time: pick a weight you can do for \(range.high) with 1–2 reps left"
            case .addWeight:
                let d = (weight ?? 0) - (lastWeight ?? 0)
                let dt = WU.deltaText(d, inLb: inLb)
                return zh ? "上次 \(sets) 组都做满 \(range.high) 次 → 加 \(dt) \(unit)，次数从 \(range.low) 次重新开始"
                          : "All \(sets) sets hit \(range.high) last time → add \(dt) \(unit), restart at \(range.low)"
            case .addReps:
                return zh ? "上次没做满 \(range.high) 次 → 同重量，每组争取 +1 次"
                          : "Didn't hit \(range.high) last time → same weight, aim for +1 rep each set"
            case .deload:
                return zh ? "连续 \(ProgressJudge.deloadAfter) 次没涨 → 先减 10% 养一养，下周再冲"
                          : "\(ProgressJudge.deloadAfter) sessions without progress → drop 10% to recover, then push again"
            }
        }
    }

    /// 下次目标。history = 以前每次这个动作的组（旧 → 新，不含这次）
    static func nextTarget(history: [[SetRow]], range: RepRange, name: String, inLb: Bool) -> Target {
        let last = history.last.map { scoredSets($0) } ?? []
        guard let top = last.map(\.weight).max(), top > 0 else {
            return Target(kind: .first, weight: nil, range: range)
        }
        let inc = step(for: name, inLb: inLb)
        let curDisp = WU.display(top, inLb: inLb)
        if deloadDue(history.map { best($0) }) {
            let d = max(inc, ((curDisp * 0.9) / inc).rounded() * inc)
            return Target(kind: .deload, weight: WU.toKg(min(d, curDisp), fromLb: inLb), range: range)
        }
        // 最重那个重量的正式组都做满区间上限 → 加重，次数回到下限
        let topSets = last.filter { abs($0.weight - top) <= 0.001 }
        if !topSets.isEmpty, topSets.allSatisfy({ $0.reps >= Double(range.high) - 0.001 }) {
            let next = ((curDisp + inc) / inc).rounded() * inc
            return Target(kind: .addWeight, weight: WU.toKg(max(next, curDisp + inc), fromLb: inLb), range: range)
        }
        return Target(kind: .addReps, weight: top, range: range)
    }
}

/// 动作右上角的结论胶囊：绿 ↑进步 / 灰 =持平 / 红 ↓退步 / 蓝 ↓减载
struct VerdictPill: View {
    let verdict: ProgressVerdict
    var body: some View {
        if verdict != .none {
            HStack(spacing: 3) {
                if let s = verdict.symbol {
                    Image(systemName: s).font(.system(size: 12, weight: .bold))
                }
                Text(verdict.label).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(verdict.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(verdict.color.opacity(0.14)))
            .accessibilityElement(children: .combine)
        }
    }
}

/// 记录页动作卡顶部的「今天目标」条：今天 102.5 kg × 6–8，下面一行小字说明为什么
struct TargetBar: View {
    let target: ProgressJudge.Target
    let lastSets: [SetRow]?
    let unit: String
    let inLb: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var neutral: Bool { target.kind == .addReps || target.kind == .first }
    private var tint: Color {
        switch target.kind {
        case .addWeight: return ProgressColor.up
        case .deload: return ProgressColor.deload
        case .addReps, .first: return Theme.accent
        }
    }

    var body: some View {
        let working = lastSets.map { ProgressJudge.scoredSets($0) } ?? []
        let dark = colorScheme == .dark
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: target.kind == .deload ? "arrow.triangle.2.circlepath" : "scope")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(target.title(unit: unit, inLb: inLb))
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(target.reason(lastWeight: working.map(\.weight).max(), sets: working.count, unit: unit, inLb: inLb))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(neutral ? Color.primary.opacity(dark ? 0.08 : 0.05) : tint.opacity(dark ? 0.18 : 0.10))
        )
        .accessibilityElement(children: .combine)
    }
}
