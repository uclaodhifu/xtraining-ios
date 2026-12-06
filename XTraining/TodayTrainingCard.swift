import SwiftUI

// 首页「今日训练」：今天已经练了什么（动作、每组重量×次数、和上次比），今天有记录才显示
// 注意：TodayCard 这个名字地球页用了，这里叫 TodayTrainingCard
enum TodayCompare: Equatable {
    case up(Double)       // 最大重量比上次重
    case moreSets(Int)    // 重量一样，组数更多
    case same             // 持平
    case down(Double)     // 最大重量比上次轻
    case first            // 以前没练过
}

// 每一组和上次同一组比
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

    // 副标题：部位 · 开始时间（startMs：最早的 createdAt，毫秒）
    // 时长：endSec 是最晚的 editedAt（秒），算不准返回 nil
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

    // 一组的显示文字
    static func chip(_ s: SetRow, cardio: Bool) -> String {
        if cardio { return String(localized: "\(s.min.isEmpty ? "0" : s.min) min") }
        if s.w.isEmpty && s.r.isEmpty && (s.inkW != nil || s.inkR != nil) { return "✎" }
        let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w)
        return "\(w)×\(s.r.isEmpty ? "0" : s.r)"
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
        let cmp: TodayCompare?          // 有氧不比
        let states: [SetTrend]
    }

    private var ws: [Workout] { store.todays.sorted { $0.createdAt < $1.createdAt } }

    private var items: [Item] {
        ws.flatMap { w in
            w.exercises.filter { !$0.name.isEmpty || !$0.sets.isEmpty }.map { x in
                if x.isCardio { return Item(id: x.id, ex: x, workout: w, cmp: nil, states: x.sets.map { _ in .flat }) }
                let prev = store.previousSets(x.name)
                return Item(id: x.id, ex: x, workout: w, cmp: TodayTraining.compare(today: x.sets, previous: prev),
                            states: TodayTraining.trends(today: x.sets, previous: prev))
            }
        }
    }

    var body: some View {
        let all = items
        let shown = expanded ? all : Array(all.prefix(3))
        VStack(alignment: .leading, spacing: 0) {
            header
            stats.padding(.top, 12).padding(.bottom, 8)
            legend.padding(.horizontal, 4).padding(.bottom, 8)
            ForEach(shown) { it in
                Divider()
                row(it)
            }
            if all.count > 3 {
                Divider()
                Button {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { expanded.toggle() }
                } label: {
                    Text(expanded ? String(localized: "Collapse") : String(localized: "Show all \(all.count) exercises"))
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var times: (start: Double, end: Double) {
        (ws.map(\.createdAt).filter { $0 > 0 }.min() ?? 0, ws.map(\.editedAt).max() ?? 0)
    }

    private var header: some View {
        let set = Set(ws.flatMap(\.parts))
        let parts = Parts.all.filter { set.contains($0) }
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: AppLang.isChinese ? "今日训练" : "Today").font(.headline)
                Text(TodayTraining.subtitle(parts: parts, startMs: times.start))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                Haptic.tap()
                if let w = ws.max(by: { $0.createdAt < $1.createdAt }) { onOpen(w) }
            } label: {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(Circle().fill(Brand.pink))
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Continue Logging")
        }
    }

    private var stats: some View {
        let exCount = ws.reduce(0) { $0 + $1.exercises.count }
        let sets = ws.reduce(0) { $0 + $1.setCount }
        let mins = TodayTraining.minutes(startMs: times.start, endSec: times.end)
        return HStack(spacing: 0) {
            stat("\(exCount)", String(localized: "Exercises"))
            Divider().frame(height: 40)
            stat("\(sets)", String(localized: "Sets"))
            Divider().frame(height: 40)
            stat(mins.map(String.init) ?? "—", String(localized: "Min"))
        }
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    private func stat(_ v: String, _ l: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(v).font(.system(size: 40, weight: .heavy)).monospacedDigit().tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Text(l).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(TrendColor.up).frame(width: 8, height: 8); Text("Heavier") }
            HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(TrendColor.down).frame(width: 8, height: 8); Text("Lighter") }
            HStack(spacing: 4) { Text("PR").font(.system(size: 10, weight: .heavy)).foregroundStyle(TrendColor.up); Text("New PR") }
        }
        .font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.secondary)
    }

    private func row(_ it: Item) -> some View {
        Button { Haptic.tap(); onOpen(it.workout) } label: {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(Parts.color(Parts.of(it.ex.name) ?? "")).frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(it.ex.name.isEmpty ? String(localized: "Untitled Exercise") : it.ex.displayName)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        Spacer(minLength: 8)
                        if let c = it.cmp { badge(c) }
                    }
                    ChipWrap(spacing: 4) {
                        ForEach(Array(it.ex.sets.enumerated()), id: \.offset) { i, s in
                            chip(TodayTraining.chip(s, cardio: it.ex.isCardio), i < it.states.count ? it.states[i] : .flat)
                        }
                    }
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }

    @ViewBuilder private func chip(_ t: String, _ st: SetTrend) -> some View {
        let fg: Color = st == .pr ? .white : st == .up ? TrendColor.up : st == .down ? TrendColor.down : .primary
        let bg: Color = st == .pr ? TrendColor.up : st == .up ? TrendColor.up.opacity(0.14) : st == .down ? TrendColor.down.opacity(0.12) : Color(.tertiarySystemFill)
        HStack(spacing: 2) {
            Text(t).font(.caption.weight(st == .flat ? .regular : .semibold)).monospacedDigit()
            if st == .pr { Text("PR").font(.system(size: 9, weight: .heavy)) }
        }
        .foregroundStyle(fg)
        .padding(.vertical, 2).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(bg))
    }

    @ViewBuilder private func badge(_ c: TodayCompare) -> some View {
        switch c {
        case .up(let d): tag("↑ \(WU.deltaText(d))\(WU.s)", TrendColor.up)
        case .down(let d): tag("↓ \(WU.deltaText(d))\(WU.s)", TrendColor.down)
        case .moreSets(let n): tag(String(localized: "+\(n) sets"), TrendColor.up)
        case .same: tag(String(localized: "Same"), nil)
        case .first: tag(String(localized: "First"), nil)
        }
    }

    private func tag(_ t: String, _ c: Color?) -> some View {
        Text(t).font(.caption2.weight(.bold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(c ?? Color.secondary)
            .padding(.vertical, 2).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(c.map { $0.opacity(0.14) } ?? Color(.tertiarySystemFill)))
    }
}

// 绿涨红跌：白天用深一点的绿/红，夜间用亮一点的
enum TrendColor {
    static let up = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.19, green: 0.82, blue: 0.35, alpha: 1) : UIColor(red: 0.14, green: 0.54, blue: 0.24, alpha: 1) })
    static let down = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.41, blue: 0.38, alpha: 1) : UIColor(red: 0.84, green: 0, blue: 0.08, alpha: 1) })
}

// 小胶囊自动换行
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
