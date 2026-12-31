import SwiftUI

// 首页「今日训练」：一个动作一张卡（名字 + 彩色文字涨跌，下面灰色组数据，右边动作图），不用红橙方块和图例行
enum TodayCompare: Equatable {
    case up(Double)       // 最大重量比上次重
    case moreSets(Int)    // 重量一样，组数更多
    case same             // 持平
    case down(Double)     // 最大重量比上次轻
    case first            // 以前没练过
}

enum SetTrend { case flat, up, down, pr }

enum TodayTraining {
    static func best(_ sets: [SetRow]) -> Double { sets.map(\.weight).max() ?? 0 }

    // 和今天之前最近一次同名动作比
    static func compare(today: [SetRow], previous: [SetRow]?) -> TodayCompare {
        guard let previous, !previous.isEmpty else { return .first }
        let a = best(today), b = best(previous)
        if a > b + 0.001 { return .up(((a - b) * 10).rounded() / 10) }
        if a < b - 0.001 { return .down(((b - a) * 10).rounded() / 10) }
        if today.count > previous.count { return .moreSets(today.count - previous.count) }
        return .same
    }

    // 每组：比上次同一组重=绿，轻=红；本次最重那组超过上次最好成绩 = PR
    static func trends(today: [SetRow], previous: [SetRow]?) -> [SetTrend] {
        guard let previous, !previous.isEmpty else { return today.map { _ in .flat } }
        var out: [SetTrend] = today.enumerated().map { i, s in
            guard i < previous.count, s.weight > 0, previous[i].weight > 0 else { return .flat }
            if s.weight > previous[i].weight + 0.001 { return .up }
            if s.weight < previous[i].weight - 0.001 { return .down }
            return .flat
        }
        let pb = best(previous)
        if let i = today.indices.max(by: { today[$0].weight < today[$1].weight }), today[i].weight > pb + 0.001 { out[i] = .pr }
        return out
    }

    static func subtitle(parts: [String], startMs: Double) -> String {
        var out: [String] = []
        if !parts.isEmpty { out.append(DataVocab.partsJoined(parts)) }
        if startMs > 0 {
            let t = Date(timeIntervalSince1970: startMs / 1000).formatted(date: .omitted, time: .shortened)
            out.append(String(localized: "Started \(t)"))
        }
        return out.joined(separator: " · ")
    }

    static func minutes(startMs: Double, endSec: Double) -> Int? {
        guard startMs > 0, endSec > 0 else { return nil }
        let m = Int(((endSec - startMs / 1000) / 60).rounded())
        return (1...300).contains(m) ? m : nil
    }

    static func chip(_ s: SetRow, cardio: Bool, timed: Bool = false, inLb: Bool = WU.lb) -> String {
        if cardio { return String(localized: "\(s.min.isEmpty ? "0" : s.min) min") }
        if timed { return TimedExercise.setLabel(s, inLb: inLb) }
        if s.w.isEmpty && s.r.isEmpty && (s.inkW != nil || s.inkR != nil) { return "—" }
        let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w, inLb: inLb)
        return "\(w)×\(s.r.isEmpty ? "0" : s.r)"
    }

    /// 灰色组摘要行：「80 × 10 · 75 × 9」，计时动作显示「1:00 · 0:55」
    static func setsLine(_ ex: Exercise) -> String {
        if ex.isCardio {
            let m = ex.sets.reduce(0.0) { $0 + (Double($1.min) ?? 0) }
            return m > 0 ? String(localized: "\(fmtNum(m)) min") : DataVocab.part("有氧")
        }
        let exLb = WU.lb(for: ex.name)
        let filled = ex.sets.filter { !$0.w.isEmpty || !$0.r.isEmpty || $0.inkW != nil || $0.inkR != nil }
        let source = filled.isEmpty ? ex.sets : filled
        if ex.isTimed {
            let parts = source.prefix(5).map { TimedExercise.setLabel($0, inLb: exLb) }
            if source.count > 5 {
                return parts.joined(separator: " · ") + " · …"
            }
            return parts.joined(separator: " · ")
        }
        let parts = source.prefix(5).map { s -> String in
            let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w, inLb: exLb)
            let r = s.r.isEmpty ? "0" : s.r
            return "\(w) × \(r)"
        }
        if source.count > 5 {
            return parts.joined(separator: " · ") + " · …"
        }
        return parts.joined(separator: " · ")
    }

    /// 右侧纯文字涨跌（只改文字颜色）。结论统一用 ProgressJudge：
    /// PR / 重量差（和结论同向时）/ 同重量的次数差 / 否则直接写结论（如减重但多做很多次 = ↑ 进步）
    static func deltaDisplay(today: [SetRow], previous: [SetRow]?, allTimeBestBeforeToday: Double?, inLb: Bool = WU.lb) -> (text: String, color: Color)? {
        guard let previous, !previous.isEmpty else { return nil }
        let cur = ProgressJudge.best(today), prev = ProgressJudge.best(previous)
        if let cur, let histBest = allTimeBestBeforeToday, cur.weight > histBest + 0.001 {
            return ("PR", ProgressColor.up)
        }
        let v = ProgressJudge.verdict(cur, prev)
        guard v != .none, let cur, let prev else { return nil }
        let verdictText = (v == .up ? "↑ " : v == .same ? "= " : "↓ ") + v.label
        let dw = cur.weight - prev.weight
        if abs(dw) > 0.001 {
            guard v != .same, (dw > 0) == (v == .up) else { return (verdictText, v.color) }
            let unit = inLb ? "lb" : "kg"
            let dispDiff = ((WU.display(cur.weight, inLb: inLb) - WU.display(prev.weight, inLb: inLb)) * 100).rounded() / 100
            let mag = abs(dispDiff) >= 0.01 ? fmtNum(abs(dispDiff)) : WU.deltaText(dw, inLb: inLb)
            return ((dw > 0 ? "+" : "−") + "\(mag) \(unit)", v.color)
        }
        let diff = Int((cur.reps - prev.reps).rounded())
        if diff > 0 {
            return (AppLang.isChinese ? "+\(diff) 次" : "+\(diff) reps", ProgressColor.up)
        } else if diff < 0 {
            return (AppLang.isChinese ? "−\(abs(diff)) 次" : "−\(abs(diff)) reps", v.color)
        }
        return nil
    }
}

struct TodayTrainingCard: View {
    @EnvironmentObject var store: Store
    let onOpen: (Workout) -> Void
    @State private var expanded = false

    private struct Item: Identifiable {
        let id: UUID
        let ex: Exercise
        let workout: Workout
        let delta: (text: String, color: Color)?
    }

    private var ws: [Workout] { store.todays.sorted { $0.createdAt < $1.createdAt } }

    private func historicalBest(_ name: String) -> Double? {
        store.workouts
            .filter { $0.date < Day.today }
            .compactMap { $0.exercises.first { $0.name == name }?.best }
            .filter { $0 > 0 }
            .max()
    }

    private func historicalBestSeconds(_ name: String) -> Double? {
        store.workouts
            .filter { $0.date < Day.today }
            .compactMap { $0.exercises.first { $0.name == name } }
            .map { TimedExercise.bestSeconds(in: $0.sets) }
            .filter { $0 > 0 }
            .max()
    }

    private var items: [Item] {
        ws.flatMap { w in
            w.exercises.filter { !$0.name.isEmpty || !$0.sets.isEmpty }.map { x in
                if x.isCardio {
                    return Item(id: x.id, ex: x, workout: w, delta: nil)
                }
                let prev = store.previousSets(x.name)
                if x.isTimed {
                    let td = TimedExercise.deltaDisplay(
                        today: x.sets,
                        previous: prev,
                        allTimeBestSecondsBeforeToday: historicalBestSeconds(x.name)
                    )
                    let mapped: (text: String, color: Color)? = td.map {
                        ($0.text, $0.trend == .up ? ProgressColor.up : ($0.trend == .down ? ProgressColor.down : ProgressColor.same))
                    }
                    return Item(id: x.id, ex: x, workout: w, delta: mapped)
                }
                let delta = TodayTraining.deltaDisplay(
                    today: x.sets,
                    previous: prev,
                    allTimeBestBeforeToday: historicalBest(x.name),
                    inLb: WU.lb(for: x.name)
                )
                return Item(id: x.id, ex: x, workout: w, delta: delta)
            }
        }
    }

    var body: some View {
        let all = items
        let shown = expanded ? all : Array(all.prefix(3))
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionTitle(
                title: AppLang.isChinese ? "今日训练" : String(localized: "Today's Workout"),
                actionTitle: all.count > 3 && expanded ? String(localized: "Collapse") : String(localized: "All"),
                identifier: "homeTodayAll",
                action: { if let w = ws.last { onOpen(w) } },
                onAction: {
                    if all.count > 3 {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { expanded.toggle() }
                    } else if let w = ws.last {
                        onOpen(w)
                    }
                }
            )

            VStack(spacing: 10) {
                ForEach(shown) { row($0) }
                if FeatureFlags.progressRedesign, let latestToday = ws.last, latestToday.setCount > 0 {
                    let allStrength = store.workouts.filter { $0.setCount > 0 && $0.volume > 0 }
                    let avgVol = allStrength.isEmpty ? 3000 : allStrength.reduce(0.0) { $0 + $1.volume } / Double(allStrength.count)
                    let avgSets = allStrength.isEmpty ? 12 : Double(allStrength.reduce(0) { $0 + $1.setCount }) / Double(allStrength.count)
                    let intensity = WorkoutIntensityTier.score(for: latestToday, averageVolume: avgVol, averageSets: avgSets)
                    WorkoutIntensityBar(tier: intensity.tier, position: intensity.position)
                        .padding(.horizontal, 18)
                        .frame(height: 52)
                        .richCardSurface(in: Capsule())
                }
            }
        }
    }

    /// 一个动作一张卡：左边名字、涨跌和组数据，右边动作图淡出到卡片里
    private func row(_ it: Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let hasArt = ExerciseCutout.exists(it.ex.name)
        return Button {
            Haptic.tap()
            onOpen(it.workout)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(it.ex.name.isEmpty ? String(localized: "Untitled Exercise") : it.ex.displayName)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                    if let d = it.delta {
                        Text(d.text)
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(d.color)
                            .layoutPriority(1)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                SetsInkLine(x: it.ex, text: TodayTraining.setsLine(it.ex))
                    .font(.system(size: 13, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.leading, 18)
            .padding(.trailing, hasArt ? 104 : 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
            .background(alignment: .trailing) {
                if hasArt {
                    ExercisePoster(name: it.ex.name)
                        .frame(width: 152, height: 152)
                        .mask {
                            LinearGradient(
                                stops: [.init(color: .clear, location: 0.02), .init(color: .black, location: 0.42)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .offset(x: 8)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(shape)
            .richCardSurface(in: shape)
            .contentShape(shape)
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeTodayRow")
    }
}

// 绿涨红跌：统一取自 ProgressColor（不加背景色块、不加彩色边框）
enum TrendColor {
    static let up = ProgressColor.up
    static let down = ProgressColor.down
}

// 小胶囊自动换行（保留给其他组件复用）
struct ChipWrap: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += line + spacing; x = 0; line = 0 }
            x += s.width + spacing; line = max(line, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += line + spacing; x = bounds.minX; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; line = max(line, s.height)
        }
    }
}
