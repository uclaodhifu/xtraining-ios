import SwiftUI
import Charts

// 渐进超负荷：按动作看这次比上次有没有变强、该不该加重；训练安排体检；阻力曲线；参考文献 + 最新研究
// 判断方法：把「重量 × 次数」换算成力量估算（重量 × (1 + 次数/30)），加重量或加次数都算进步

enum Overload {
    struct Pt: Identifiable { let id = UUID(); let date: String; let w: Double; let r: Double; var e1: Double { Overload.e1(w, r) } }
    enum State { case done, same, miss, deload, none }

    static func e1(_ w: Double, _ r: Double) -> Double { r <= 1 ? w : w * (1 + min(r, 15) / 30) }

    // 每次训练这个动作最强的一组
    static func points(_ name: String, part: String, in ss: [Workout]) -> [Pt] {
        var byDay: [String: Pt] = [:]
        for w in ss {
            for x in w.exercises(of: part) where x.name == name {
                for s in ProgressJudge.scoredSets(x.sets) {   // 热身 W / 递减 D 不参与比较
                    let p = Pt(date: w.date, w: s.weight, r: s.reps)
                    if (byDay[w.date]?.e1 ?? 0) < p.e1 { byDay[w.date] = p }
                }
            }
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    // 这次比上次：统一调用 ProgressJudge（全 App 一把尺子）
    static func state(_ cur: Pt?, _ prev: Pt?) -> State {
        state(ProgressJudge.verdict(cur.map(best), prev.map(best)))
    }
    static func state(_ v: ProgressVerdict) -> State {
        switch v {
        case .up: return .done
        case .same: return .same
        case .down: return .miss
        case .deload: return .deload
        case .none: return .none
        }
    }
    static func best(_ p: Pt) -> ProgressJudge.Best { ProgressJudge.Best(weight: p.w, reps: p.r) }
    /// 按时间顺序每次的结论（含减载：连续 3 次退步后再减 = 减载，不算退步）
    static func states(_ pts: [Pt]) -> [State] {
        ProgressJudge.verdicts(pts.map { best($0) }).map { state($0) }
    }
    /// 这个动作以前每天的组（旧 → 新，和 points 一样按天合并），给双进阶算下次目标
    static func history(_ name: String, part: String, in ss: [Workout]) -> [[SetRow]] {
        var byDay: [String: [SetRow]] = [:]
        for w in ss {
            for x in w.exercises(of: part) where x.name == name { byDay[w.date, default: []] += x.sets }
        }
        return byDay.keys.sorted().compactMap { d in
            let sets = byDay[d] ?? []
            return ProgressJudge.scoredSets(sets).isEmpty ? nil : sets
        }
    }

    // 动作在哪个位置最吃力（按动作类型粗分）
    enum Zone: String, CaseIterable {
        case long = "拉长位", mid = "中段", short = "缩短位"
        var displayName: String {
            switch self {
            case .long: return String(localized: "Lengthened")
            case .mid: return String(localized: "Mid-Range")
            case .short: return String(localized: "Shortened")
            }
        }
    }
    static func zone(_ n: String) -> Zone {
        if let c = CurveStore.shared.curve(for: n) { return c.kind.zone }   // 录过动作的，按录出来的曲线
        let lower = n.lowercased()
        let canonical = DataVocab.englishToChineseExercise[lower] ?? n
        let long = ["飞鸟", "罗马尼亚", "直腿硬拉", "过头", "上斜弯举", "牧师", "保加利亚", "箭步", "弓步", "深蹲", "直臂下拉", "坐姿腿弯举", "拉伸", "山羊",
                    "fly", "romanian", "rdl", "stiff-leg", "overhead", "incline curl", "preacher", "bulgarian", "lunge", "squat", "straight-arm", "seated leg curl", "pullover", "back extension"]
        let short = ["夹胸", "蝴蝶机", "侧平举", "反向飞鸟", "面拉", "腿屈伸", "臀推", "下压", "耸肩", "提踵", "集中弯举", "俯身臂屈伸", "臀桥",
                     "pec deck", "crossover", "lateral raise", "reverse fly", "rear delt", "face pull", "leg extension", "hip thrust", "pushdown", "shrug", "calf", "concentration", "kickback", "glute bridge"]
        if canonical.contains("反向飞鸟") || lower.contains("reverse fly") || lower.contains("rear delt") { return .short }
        if long.contains(where: { canonical.contains($0) || lower.contains($0) }) { return .long }
        if short.contains(where: { canonical.contains($0) || lower.contains($0) }) { return .short }
        return .mid
    }
    static func longTip(for part: String) -> String {
        switch part {
        case "胸": return String(localized: "Incline DB Fly, Deep Cable Crossover")
        case "肩": return String(localized: "Behind-the-Back Cable Lateral Raise, Incline Lateral Raise")
        case "背": return String(localized: "Straight-Arm Pulldown, Full-ROM Pull-Up")
        case "腿": return String(localized: "Romanian Deadlift, Bulgarian Split Squat")
        case "手臂": return String(localized: "Incline DB Curl, Overhead Triceps Extension")
        case "腹肌": return String(localized: "Ab Wheel Rollout, Hanging Leg Raise")
        default: return ""
        }
    }

    struct Ref: Identifiable { let id = UUID(); let year: String; let text: String; let src: String }
    static let refs: [Ref] = [
        Ref(year: "2026", text: "Phillips SM, et al. ACSM Position Stand: Resistance Training Prescription for Muscle Function, Hypertrophy, and Physical Performance in Healthy Adults.", src: "Med Sci Sports Exerc, 2026"),
        Ref(year: "2026", text: "Lyristakis P, et al. The Influence of Individual Resistance Training Variables on Muscle Strength: A Systematic Review and Meta-analysis.", src: "Sports Med, 2026"),
        Ref(year: "2023", text: "Refalo MC, et al. Influence of Resistance Training Proximity-to-Failure on Skeletal Muscle Hypertrophy: A Systematic Review with Meta-analysis.", src: "Sports Med, 2023"),
        Ref(year: "2023", text: "Kassiano W, et al. Which ROMs Lead to Rome? A Systematic Review of the Effects of Range of Motion on Muscle Hypertrophy.", src: "J Strength Cond Res, 2023"),
        Ref(year: "2022", text: "Plotkin D, et al. Progressive Overload Without Progressing Load? The Effects of Load or Repetition Progression on Muscular Adaptations.", src: "PeerJ, 2022"),
        Ref(year: "2021", text: "Lopez P, et al. Resistance Training Load Effects on Muscle Hypertrophy and Strength Gain: Systematic Review and Network Meta-analysis.", src: "Med Sci Sports Exerc, 2021"),
    ]
}

// 文献和建议数值放在网上（xtraining-events 仓库 public/science.json），每月更新不用发版
final class Science: ObservableObject {
    static let shared = Science()
    struct Ref: Codable { let year: String; let text: String; let src: String; var url: String? = nil }
    struct Rules: Codable {
        var setsMin = 10.0, setsMax = 20.0, freqMin = 2.0, repsMin = 5.0, repsMax = 20.0, gapMax = 5
        var setsTip = ""
        var freqTip = ""
        var repsTip = ""
        var gapTip = ""
        var longTip = ""

        private static func hasCJK(_ s: String) -> Bool {
            s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }
        private func localized(_ remote: String, fallback: String) -> String {
            guard !remote.isEmpty else { return fallback }
            if AppLang.isChinese { return Self.hasCJK(remote) ? remote : fallback }
            return Self.hasCJK(remote) ? fallback : remote
        }
        var displaySetsTip: String { localized(setsTip, fallback: String(localized: "Aim for 10+ sets per muscle group weekly; too much volume impairs recovery.")) }
        var displayFreqTip: String { localized(freqTip, fallback: String(localized: "Training the same muscle group 2+ times per week yields better results.")) }
        var displayRepsTip: String { localized(repsTip, fallback: String(localized: "5–20 reps all build muscle; training close to failure matters more than exact reps.")) }
        var displayGapTip: String { localized(gapTip, fallback: String(localized: "Resting 2–5 days between sessions for the same muscle group works best.")) }
        var displayLongTip: String { localized(longTip, fallback: String(localized: "Low lengthened-position volume. Research suggests loading muscles at long lengths boosts hypertrophy — try adding: ")) }
    }
    struct Doc: Codable { var updated: String; var refs: [Ref]; var rules: Rules }
    @Published var doc: Doc
    private let key = "xt.science"
    init() {
        if let d = UserDefaults.standard.data(forKey: key), let x = try? JSONDecoder().decode(Doc.self, from: d) { doc = x }
        else { doc = Doc(updated: "2026-11-27", refs: Overload.refs.map { Ref(year: $0.year, text: $0.text, src: $0.src) }, rules: Rules()) }
    }
    @MainActor func refresh() async {
        guard let d = await EventsCDN.fetch("/science.json"),
              let x = try? JSONDecoder().decode(Doc.self, from: d), !x.refs.isEmpty else { return }
        doc = x
        UserDefaults.standard.set(d, forKey: key)
    }
}

// 进步页上的入口卡片
struct OverloadEntry: View {
    let part: String
    let sessions: [Workout]
    let names: [String]
    var body: some View {
        let sum = OverloadSummary(part: part, ss: sessions, names: names)
        NavigationLink { OverloadPage(part: part) } label: {
            HStack(spacing: 14) {
                Ring(frac: sum.frac, size: 62, line: 8)
                    .overlay { Text(sum.total == 0 ? "—" : "\(Int(sum.frac * 100))%").font(.system(size: 15, weight: .heavy, design: .rounded)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Progressive Overload").font(.title3.bold()).foregroundStyle(Color.primary)
                    Text(sum.total == 0
                         ? String(localized: "Log the same exercise at least twice to track")
                         : (sum.addCount > 0
                            ? String(localized: "\(sum.done)/\(sum.total) sessions improved · \(sum.addCount) ready to add weight")
                            : String(localized: "\(sum.done)/\(sum.total) sessions improved this month")))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("Program Checkup · Resistance Curve · References").font(.caption).foregroundStyle(.tertiary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
        .card()
    }
}

struct Ring: View {
    let frac: Double
    var size: CGFloat = 96
    var line: CGFloat = 12
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, frac))
                .stroke(Brand.gradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

// 本月汇总
struct OverloadSummary {
    var done = 0, total = 0, streak = 0, addCount = 0
    var gain = 0.0
    var frac: Double { total == 0 ? 0 : Double(done) / Double(total) }
    init(part: String, ss: [Workout], names: [String], cycle: Cycle? = nil) {
        let month = String(Day.today.prefix(7))
        var gains: [Double] = []
        var weeksDone = Set<String>()
        for n in names {
            let pts = Overload.points(n, part: part, in: ss)
            guard pts.count >= 2 else { continue }
            let sts = Overload.states(pts)
            for i in 1..<pts.count {
                let st = sts[i]
                if st == .done { weeksDone.insert(Self.week(pts[i].date)) }
                if pts[i].date.hasPrefix(month) { total += 1; if st == .done { done += 1 } }
            }
            let start = pts.first { $0.date.hasPrefix(month) } ?? pts[0]
            if let last = pts.last, start.e1 > 0, last.date != start.date { gains.append(last.e1 / start.e1 - 1) }
            // 双进阶：上次正式组都做满次数区间上限 = 该加重了
            let range = ProgressJudge.repRange(for: n, template: cycle.flatMap { ProgressJudge.templateReps(for: n, cycle: $0) })
            let target = ProgressJudge.nextTarget(history: Overload.history(n, part: part, in: ss), range: range, name: n, inLb: WU.lb(for: n))
            if target.kind == .addWeight { addCount += 1 }
        }
        gain = gains.isEmpty ? 0 : gains.reduce(0, +) / Double(gains.count)
        var d = Day.nowDate
        while weeksDone.contains(Self.week(Day.str(d))) { streak += 1; d = Calendar.current.date(byAdding: .day, value: -7, to: d) ?? d }
    }
    static func week(_ day: String) -> String {
        let c = Calendar(identifier: .iso8601).dateComponents([.yearForWeekOfYear, .weekOfYear], from: Day.date(day))
        return "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
    }
}

struct OverloadPage: View {
    @EnvironmentObject var store: Store
    @State var part: String
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                PartSegmentPicker(selection: $part)
                OverloadBody(part: part).id(part)
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(PageBackground())
        .navigationTitle("Progressive Overload")
        .navigationBarTitleDisplayMode(.large)
    }
}

struct OverloadBody: View {
    @EnvironmentObject var store: Store
    let part: String
    var body: some View {
        let ss = store.workouts.filter { !$0.exercises(of: part).isEmpty }.sorted { $0.date < $1.date }
        var seen = Set<String>(), names: [String] = []
        for w in ss.reversed() { for x in w.exercises(of: part) where seen.insert(x.name).inserted { names.append(x.name) } }
        let sum = OverloadSummary(part: part, ss: ss, names: names, cycle: store.cycle)
        return VStack(spacing: 14) {
            SummaryCard(sum: sum)
            ExerciseCards(part: part, ss: ss, names: names, cycle: store.cycle)
            CheckupCard(part: part, ss: ss)
            CurveCard(part: part, ss: ss)
            RefsCard()
            Text("Estimates are for tracking your own trends over time.\nConsult a doctor or coach if you have pain or injury.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}


// 进步页（按部位）：渐进超负荷放在最前面，下面是体检、阻力曲线、平均组数、训练分布、参考文献
struct ProgressSections<Sets: View>: View {
    let part: String
    let ss: [Workout]
    let names: [String]
    let sets: Sets
    var body: some View {
        let sum = OverloadSummary(part: part, ss: ss, names: names)
        LazyVStack(spacing: 14) {
            SummaryCard(sum: sum)
            ExerciseCards(part: part, ss: ss, names: names)
            CheckupCard(part: part, ss: ss)
            CurveCard(part: part, ss: ss)
            sets
            MuscleMapCard()
            RefsCard()
            Text("Estimates are for tracking your own trends over time.\nConsult a doctor or coach if you have pain or injury.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

private struct SummaryCard: View {
    let sum: OverloadSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Monthly Progress").font(.title3.bold()); Spacer(); Text(ymCN(String(Day.today.prefix(7)))).font(.subheadline).foregroundStyle(.secondary) }
            HStack(spacing: 16) {
                Ring(frac: sum.frac)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(sum.total == 0 ? "—" : "\(Int(sum.frac * 100))%").font(.system(size: 24, weight: .semibold)).monospacedDigit()
                            Text("Overload").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow { tile("\(sum.done)/\(sum.total)", String(localized: "Sessions Improved")); tile(String(localized: "\(sum.streak) wk"), String(localized: "Week Streak")) }
                    GridRow {
                        tile((sum.gain >= 0 ? "+" : "") + String(format: "%.1f%%", sum.gain * 100), String(localized: "vs. Start"), sum.gain > 0 ? Tone.up : nil)
                        tile("\(sum.addCount)", String(localized: "Ready to Add Load"))
                    }
                }
            }
        }
        .card()
    }
    private func tile(_ v: String, _ l: String, _ c: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 18, weight: .semibold)).monospacedDigit().foregroundStyle(c ?? Color.primary)
            Text(l).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

private struct ExerciseCards: View {
    let part: String
    let ss: [Workout]
    let names: [String]
    var cycle: Cycle = Cycle()
    @State private var showAll = false
    var body: some View {
        let rows = names.map { ($0, Overload.points($0, part: part, in: ss)) }.filter { !$0.1.isEmpty }
        let shown = showAll ? rows : Array(rows.prefix(5))
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("By Exercise").font(.title3.bold()); Spacer(); Text("Best set vs. last session").font(.caption).foregroundStyle(.secondary) }
                .padding(.bottom, 12)
            if rows.isEmpty { Text("No weighted sets logged yet").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 12) }
            ForEach(Array(shown.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider().padding(.vertical, 12) }
                ExerciseRow(name: r.0, pts: r.1, history: Overload.history(r.0, part: part, in: ss),
                            range: ProgressJudge.repRange(for: r.0, template: ProgressJudge.templateReps(for: r.0, cycle: cycle)))
            }
            if rows.count > 5 {
                Button(showAll ? String(localized: "Show Less") : String(localized: "\(rows.count - 5) more exercises")) { withAnimation(.snappy) { showAll.toggle() } }
                    .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.top, 12)
            }
        }
        .card()
    }
}

private struct ExerciseRow: View {
    let name: String
    let pts: [Overload.Pt]
    let history: [[SetRow]]          // 每次的组（旧 → 新，含最近这次）
    let range: ProgressJudge.RepRange
    var body: some View {
        let exLb = WU.lb(for: name)
        let cur = pts.last!, prev = pts.count >= 2 ? pts[pts.count - 2] : nil
        let st = Overload.states(pts).last ?? .none
        // 最近这次的目标 = 拿它之前的记录算出来的双进阶目标
        let target: ProgressJudge.Target? = prev == nil ? nil
            : ProgressJudge.nextTarget(history: Array(history.dropLast()), range: range, name: name, inLb: exLb)
        let misses = missStreak
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(DataVocab.exercise(name)).font(.system(size: 17, weight: .semibold))
                Spacer()
                tag(st, misses)
            }
            HStack(spacing: 6) {
                if let prev {
                    box(String(localized: "Last \(slashDate(prev.date))"), txt(prev.w, prev.r), .primary)
                    arrow
                }
                if let target, let tw = target.weight, st != .done {
                    box(String(localized: "Target"), "\(WU.displayText(tw, inLb: exLb)) × \(target.range.text)", .secondary)
                    arrow
                }
                box(cur.date == Day.today ? String(localized: "Today") : String(localized: "This \(slashDate(cur.date))"), txt(cur.w, cur.r), color(st))
                if let prev, st == .done {
                    arrow
                    box(String(localized: "Est. 1RM"), String(format: "+%.0f%%", (cur.e1 / prev.e1 - 1) * 100), Tone.up)
                }
            }
            if pts.count >= 3 { MiniBars(pts: Array(pts.suffix(8)), inLb: exLb) }
            if let t = tip(st, misses, cur, prev) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: t.0)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    Text(t.1)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
        }
    }
    private var missStreak: Int {
        var n = 0, i = pts.count - 1
        let sts = Overload.states(pts)
        while i >= 1, sts[i] == .miss { n += 1; i -= 1 }
        return n
    }
    private func txt(_ w: Double, _ r: Double) -> String { "\(WU.displayText(w, inLb: WU.lb(for: name))) × \(fmtNum(r))" }
    private var arrow: some View { Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary) }
    private func box(_ l: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Text(v).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
    private func color(_ s: Overload.State) -> Color {
        switch s {
        case .done: return ProgressColor.up
        case .same: return ProgressColor.same
        case .miss: return ProgressColor.down
        case .deload: return ProgressColor.deload
        case .none: return .primary
        }
    }
    @ViewBuilder private func tag(_ s: Overload.State, _ misses: Int) -> some View {
        let (t, c): (String, Color) = {
            switch s {
            case .done: return (String(localized: "Improved"), ProgressColor.up)
            case .same: return (String(localized: "Even"), ProgressColor.same)
            case .miss: return (misses >= 2 ? String(localized: "\(misses) missed") : String(localized: "Missed"), ProgressColor.down)
            case .deload: return (ProgressVerdict.deload.label, ProgressColor.deload)
            case .none: return (String(localized: "First Time"), .secondary)
            }
        }()
        Text(t)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(c)
    }
    // (SF Symbol, 文字, 是不是好消息)
    private func tip(_ s: Overload.State, _ misses: Int, _ cur: Overload.Pt, _ prev: Overload.Pt?) -> (String, String, Bool)? {
        let exLb = WU.lb(for: name)
        let exUnit = WU.symbol(for: name)
        // 下次练多少：双进阶（做满区间上限就加重）/ 连续 3 次退步先减载
        let next = ProgressJudge.nextTarget(history: history, range: range, name: name, inLb: exLb)
        if next.kind == .addWeight || next.kind == .deload {
            let last = history.last.flatMap { ProgressJudge.scoredSets($0).map(\.weight).max() }
            let sets = history.last.map { ProgressJudge.scoredSets($0).count } ?? 0
            let head = next.title(unit: exUnit, inLb: exLb)
            return (next.kind == .addWeight ? "arrow.up.right" : "arrow.down.right",
                    head + "\n" + next.reason(lastWeight: last, sets: sets, unit: exUnit, inLb: exLb), next.kind == .addWeight)
        }
        if misses >= 2, let base = pts.dropLast(misses).last {
            return ("lightbulb", String(localized: "Missed \(misses) sessions in a row. Drop back to \(WU.displayText(base.w, inLb: exLb))\(exUnit) and build reps back up."), false)
        }
        if s == .done, let prev, cur.w > prev.w, cur.r < prev.r {
            return ("checkmark.circle", String(localized: "Heavier load with fewer reps still counts as progress — adding load or reps both drive overload."), true)
        }
        return nil
    }
}

private struct MiniBars: View {
    let pts: [Overload.Pt]
    var inLb: Bool = WU.lb
    var body: some View {
        let sts = Overload.states(pts)
        let lo = (pts.map { WU.display($0.e1, inLb: inLb) }.min() ?? 0) * 0.85, hi = (pts.map { WU.display($0.e1, inLb: inLb) }.max() ?? 1) * 1.02
        Chart {
            ForEach(Array(pts.enumerated()), id: \.offset) { i, p in
                let st = sts[i]
                // 柱子从图的底边开始画（不是从 0），不会画到卡片外面
                BarMark(x: .value("d", "\(i)"), yStart: .value("lo", lo), yEnd: .value("e", WU.display(p.e1, inLb: inLb)), width: .ratio(0.5))
                    .foregroundStyle(st == .done ? Theme.accent : st == .miss ? ProgressColor.down.opacity(0.55) : st == .deload ? ProgressColor.deload.opacity(0.55) : Color.secondary.opacity(0.30))
                    .cornerRadius(4)
            }
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self), let i = Int(s), i < pts.count { Text(slashDate(pts[i].date)).font(.system(size: 12)) }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartYScale(domain: lo...hi)
        .chartPlotStyle { $0.clipped() }
        .frame(height: 64)
        .clipped()
        .transaction { $0.animation = nil }
    }
}

// 训练安排体检：最近 4 周
private struct CheckupCard: View {
    let part: String
    let ss: [Workout]
    @ObservedObject private var sci = Science.shared
    var body: some View {
        let R = sci.doc.rules
        let from = Day.str(Calendar.current.date(byAdding: .day, value: -27, to: Day.nowDate) ?? Day.nowDate)
        let recent = ss.filter { $0.date >= from }
        let sets = recent.flatMap { $0.exercises(of: part).flatMap(\.sets) }.filter { $0.weight > 0 || $0.reps > 0 }
        let days = Array(Set(recent.map(\.date))).sorted()
        let weekly = Double(sets.count) / 4
        let freq = Double(days.count) / 4
        let reps = sets.map(\.reps).filter { $0 > 0 }.sorted()
        let mid = reps.isEmpty ? 0 : reps[reps.count / 2]
        let gaps = zip(days.dropFirst(), days).map { Calendar.current.dateComponents([.day], from: Day.date($1), to: Day.date($0)).day ?? 0 }
        let maxGap = gaps.max() ?? 0
        let wkStr = fmtNum((weekly * 10).rounded() / 10)
        let frStr = fmtNum((freq * 10).rounded() / 10)
        let midStr = fmtNum(mid)
        let items: [(String, String, String, Bool)] = [
            ("chart.bar", weekly >= R.setsMin && weekly <= R.setsMax
                ? String(localized: "\(wkStr) sets/wk")
                : (weekly > R.setsMax ? String(localized: "\(wkStr) sets/wk · High") : String(localized: "\(wkStr) sets/wk · Low")),
             R.displaySetsTip, weekly >= R.setsMin && weekly <= R.setsMax),
            ("calendar", freq >= R.freqMin ? String(localized: "\(frStr)×/wk") : String(localized: "\(frStr)×/wk · Low"), R.displayFreqTip, freq >= R.freqMin),
            ("repeat", mid >= R.repsMin && mid <= R.repsMax
                ? String(localized: "Typical \(midStr) reps")
                : (mid < R.repsMin ? String(localized: "Typical \(midStr) reps · Heavy") : String(localized: "Typical \(midStr) reps · High")),
             R.displayRepsTip, mid >= R.repsMin && mid <= R.repsMax),
            ("clock", maxGap <= R.gapMax ? String(localized: "Max gap \(maxGap)d") : String(localized: "Max gap \(maxGap)d · Long"), R.displayGapTip, maxGap <= R.gapMax),
        ]
        let bad = items.filter { !$0.3 }.count
        let score = max(40, 100 - bad * 14)
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Program Checkup").font(.title3.bold()); Spacer(); Text("Last 4 weeks · \(Parts.display(part))").font(.caption).foregroundStyle(.secondary) }
            if days.count < 3 {
                Text("Trained \(Parts.display(part)) fewer than 3 times in the last 4 weeks — log more sessions for a checkup.").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(score)").font(.system(size: 34, weight: .semibold)).monospacedDigit().foregroundStyle(.primary)
                    Text(bad == 0 ? String(localized: "pts · Solid programming") : String(localized: "pts · \(bad) areas to improve")).font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                    if i > 0 { GlassDivider() }
                    HStack(spacing: 10) {
                        Image(systemName: it.0)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.1).font(.system(size: 15, weight: .semibold))
                            Text(it.2).font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: it.3 ? "checkmark" : "exclamationmark.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(it.3 ? Tone.up : Tone.down)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .card()
    }
}

// 阻力曲线：这个部位的组数分别落在拉长位 / 中段 / 缩短位
private struct CurveCard: View {
    let part: String
    let ss: [Workout]
    @State private var record = false
    @ObservedObject private var cs = CurveStore.shared
    var body: some View {
        let from = Day.str(Calendar.current.date(byAdding: .day, value: -27, to: Day.nowDate) ?? Day.nowDate)
        let xs = ss.filter { $0.date >= from }.flatMap { $0.exercises(of: part) }
        var count: [Overload.Zone: Int] = [:], names: [Overload.Zone: [String]] = [:]
        for x in xs {
            let z = Overload.zone(x.name)
            count[z, default: 0] += max(1, x.sets.count)
            if !(names[z] ?? []).contains(x.name) { names[z, default: []].append(x.name) }
        }
        let total = max(1, count.values.reduce(0, +))
        let longShare = Double(count[.long] ?? 0) / Double(total)
        let maxZoneCount = count.values.max() ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Resistance Profile").font(.title3.bold()); Spacer()
                GlassCapsuleButton(height: 32, horizontalPadding: 12) { record = true } label: {
                    Label("Resistance Curve", systemImage: "video")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            if xs.isEmpty {
                Text("No \(Parts.display(part)) workouts in the last 4 weeks").font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ForEach(Overload.Zone.allCases, id: \.self) { z in
                        let isTop = maxZoneCount > 0 && (count[z] ?? 0) == maxZoneCount
                        VStack(spacing: 3) {
                            Text(z.displayName).font(.system(size: 12)).foregroundStyle(.secondary)
                            Text("\(Int((Double(count[z] ?? 0) / Double(total) * 100).rounded()))%")
                                .font(.system(size: 22, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isTop ? Theme.accent : .primary)
                            Text((names[z] ?? []).prefix(2).map { DataVocab.exercise($0) }.joined(separator: " ").ifEmpty("—"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal, 4)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
                    }
                }
                if longShare < 0.2 {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                        Text(Science.shared.doc.rules.displayLongTip + Overload.longTip(for: part))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
                }
                let mine = (names.values.flatMap { $0 }).compactMap { cs.curve(for: $0) }
                let uniq = mine.reduce(into: [SavedCurve]()) { a, c in if !a.contains(where: { $0.name == c.name }) { a.append(c) } }
                if !uniq.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your Recorded Curves").font(.footnote.bold()).foregroundStyle(.secondary)
                        ForEach(uniq) { c in
                            HStack(spacing: 10) {
                                CurveChart(values: c.values, compact: true).frame(width: 56, height: 26)
                                Text(DataVocab.exercise(c.name)).font(.subheadline.bold())
                                Spacer()
                                Text(c.kind.title).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Text(uniq.isEmpty
                     ? String(localized: "Estimated by exercise type · Tap top-right to record a clip and check machine fit")
                     : String(localized: "Uses your recorded curves where available; others estimated by exercise type"))
                    .font(.system(size: 12)).foregroundStyle(.tertiary)
            }
        }
        .card()
        .sheet(isPresented: $record) {
            ResistanceCurveFlow(names: recentNames)
        }
    }
    private var recentNames: [String] {
        var out: [String] = []
        for w in ss.sorted(by: { $0.date > $1.date }) {
            for x in w.exercises(of: part) where !x.name.isEmpty && !out.contains(x.name) { out.append(x.name) }
        }
        return out
    }
}

private struct RefsCard: View {
    @State private var all = false
    @ObservedObject private var sci = Science.shared
    var body: some View {
        let refs = sci.doc.refs
        let list = all ? refs : Array(refs.prefix(3))
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("References").font(.title3.bold()); Spacer(); Text("Updated \(slashDate(sci.doc.updated))").font(.caption).foregroundStyle(.secondary) }
                .padding(.bottom, 8)
            ForEach(Array(list.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider() }
                (Text(r.year + "  ").font(.caption.bold()).foregroundColor(Color(hex: 0xdd2a7b))
                 + Text(r.text + " ").font(.caption)
                 + Text(r.src).font(.caption).foregroundColor(.secondary))
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if refs.count > 3 { Button(all ? String(localized: "Show Less") : String(localized: "Show All \(refs.count) Papers")) { withAnimation(.snappy) { all.toggle() } }
                .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.top, 6) }
        }
        .card()
        .task { await sci.refresh() }
    }
}

// 最新研究：每周从 PubMed 拉一次（免费公开接口），缓存在本机
final class PaperFeed: ObservableObject {
    static let shared = PaperFeed()
    struct Paper: Codable, Identifiable { let id: String; let title: String; let journal: String; let date: String }
    @Published var papers: [Paper] = []
    @Published var updated: Double = 0
    private let key = "xt.papers"
    init() {
        if let d = UserDefaults.standard.data(forKey: key), let c = try? JSONDecoder().decode(Cache.self, from: d) { papers = c.papers; updated = c.at }
    }
    private struct Cache: Codable { let papers: [Paper]; let at: Double }

    @MainActor func refresh(force: Bool = false) async {
        let now = Date().timeIntervalSince1970
        guard force || papers.isEmpty || now - updated > 7 * 86400 else { return }
        let term = "(\"progressive overload\" OR \"resistance training\") AND (hypertrophy OR strength) AND (meta-analysis[pt] OR systematic review[pt]) AND 2023:3000[dp]"
        var c = URLComponents(string: "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi")!
        c.queryItems = [.init(name: "db", value: "pubmed"), .init(name: "term", value: term), .init(name: "sort", value: "pub_date"),
                        .init(name: "retmax", value: "5"), .init(name: "retmode", value: "json")]
        guard let u = c.url, let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let ids = (j["esearchresult"] as? [String: Any])?["idlist"] as? [String], !ids.isEmpty else { return }
        var s = URLComponents(string: "https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esummary.fcgi")!
        s.queryItems = [.init(name: "db", value: "pubmed"), .init(name: "id", value: ids.joined(separator: ",")), .init(name: "retmode", value: "json")]
        guard let su = s.url, let (sd, _) = try? await URLSession.shared.data(from: su),
              let sj = try? JSONSerialization.jsonObject(with: sd) as? [String: Any],
              let res = sj["result"] as? [String: Any] else { return }
        let list: [Paper] = ids.compactMap { id in
            guard let r = res[id] as? [String: Any], let t = r["title"] as? String else { return nil }
            return Paper(id: id, title: t, journal: (r["source"] as? String) ?? "", date: (r["pubdate"] as? String) ?? "")
        }
        guard !list.isEmpty else { return }
        papers = list; updated = now
        if let d = try? JSONEncoder().encode(Cache(papers: list, at: now)) { UserDefaults.standard.set(d, forKey: key) }
    }
}

private struct LatestPapersCard: View {
    @ObservedObject private var feed = PaperFeed.shared
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Latest Research").font(.title3.bold())
                Spacer()
                Text(feed.updated > 0 ? String(localized: "Updated \(slashDate(Day.str(Date(timeIntervalSince1970: feed.updated))))") : String(localized: "Updated weekly from PubMed"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)
            if feed.papers.isEmpty {
                Text("Fetching latest papers… (internet required)").font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
            }
            ForEach(Array(feed.papers.enumerated()), id: \.offset) { i, p in
                if i > 0 { Divider() }
                Button { if let u = URL(string: "https://pubmed.ncbi.nlm.nih.gov/\(p.id)/") { openURL(u) } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.title).font(.caption).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                        Text("\(p.journal) · \(p.date)").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
        .task { await feed.refresh() }
    }
}
