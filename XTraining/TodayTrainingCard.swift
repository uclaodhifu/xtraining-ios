import SwiftUI

// 首页「今日训练」：今天已经练了什么（动作、每组重量×次数、和上次比），今天有记录才显示
// 注意：TodayCard 这个名字地球页用了，这里叫 TodayTrainingCard
enum TodayCompare: Equatable {
    case up(Double)       // 最大重量比上次重
    case moreSets(Int)    // 重量一样，组数更多
    case same             // 完全一样
    case lower            // 比上次轻（不显示标签）
    case first            // 以前没练过
}

enum TodayTraining {
    static func best(_ sets: [SetRow]) -> Double { sets.map(\.weight).max() ?? 0 }

    // 和今天之前最近一次同名动作比
    static func compare(today: [SetRow], previous: [SetRow]?) -> TodayCompare {
        guard let previous, !previous.isEmpty else { return .first }
        let a = best(today), b = best(previous)
        if a > b + 0.001 { return .up(((a - b) * 10).rounded() / 10) }
        if a < b - 0.001 { return .lower }
        if today.count > previous.count { return .moreSets(today.count - previous.count) }
        if today.count < previous.count { return .lower }
        return .same
    }

    // 副标题：部位 · H:mm 开始 · N 分钟（时长算不准就不显示）
    // startMs：最早的 createdAt（毫秒）；endSec：最晚的 editedAt（秒）
    static func subtitle(parts: [String], startMs: Double, endSec: Double) -> String {
        var out: [String] = []
        if !parts.isEmpty { out.append(parts.joined(separator: " + ")) }
        if startMs > 0 {
            let f = DateFormatter(); f.dateFormat = "H:mm"
            out.append(f.string(from: Date(timeIntervalSince1970: startMs / 1000)) + " 开始")
        }
        if let m = minutes(startMs: startMs, endSec: endSec) { out.append("\(m) 分钟") }
        return out.joined(separator: " · ")
    }
    static func minutes(startMs: Double, endSec: Double) -> Int? {
        guard startMs > 0, endSec > 0 else { return nil }
        let m = Int(((endSec - startMs / 1000) / 60).rounded())
        return (1...300).contains(m) ? m : nil
    }

    // 一组的显示文字
    static func chip(_ s: SetRow, cardio: Bool) -> String {
        if cardio { return "\(s.min.isEmpty ? "0" : s.min) 分钟" }
        if s.w.isEmpty && s.r.isEmpty && (s.inkW != nil || s.inkR != nil) { return "✎" }
        return "\(s.w.isEmpty ? "0" : s.w)×\(s.r.isEmpty ? "0" : s.r)"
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
        let cmp: TodayCompare
        let pr: Int?   // 破上次纪录的那一组（最重的一组）
    }

    private var ws: [Workout] { store.todays.sorted { $0.createdAt < $1.createdAt } }

    private var items: [Item] {
        ws.flatMap { w in
            w.exercises.filter { !$0.name.isEmpty || !$0.sets.isEmpty }.map { x in
                let prev = store.previousSets(x.name)
                let cmp: TodayCompare = x.isCardio ? .lower : TodayTraining.compare(today: x.sets, previous: prev)   // 有氧不比
                var pr: Int? = nil
                if case .up = cmp, let i = x.sets.indices.max(by: { x.sets[$0].weight < x.sets[$1].weight }) { pr = i }
                return Item(id: x.id, ex: x, workout: w, cmp: cmp, pr: pr)
            }
        }
    }

    var body: some View {
        let all = items
        let shown = expanded ? all : Array(all.prefix(3))
        VStack(alignment: .leading, spacing: 0) {
            header
            stats.padding(.vertical, 16)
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
                    Text(expanded ? "收起" : "展开全部 \(all.count) 个动作")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var header: some View {
        let set = Set(ws.flatMap(\.parts))
        let parts = Parts.all.filter { set.contains($0) }
        let start = ws.map(\.createdAt).filter { $0 > 0 }.min() ?? 0
        let end = ws.map(\.editedAt).max() ?? 0
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今日训练").font(.title3.bold())
                Text(TodayTraining.subtitle(parts: parts, startMs: start, endSec: end))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                Haptic.tap()
                if let w = ws.max(by: { $0.createdAt < $1.createdAt }) { onOpen(w) }
            } label: {
                HStack(spacing: 2) {
                    Text("继续记")
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.pink)
            }
            .buttonStyle(PressScale())
        }
    }

    private var stats: some View {
        let exCount = ws.reduce(0) { $0 + $1.exercises.count }
        let sets = ws.reduce(0) { $0 + $1.setCount }
        let vol = ws.reduce(0.0) { $0 + $1.volume }
        return HStack(spacing: 8) {
            box("\(exCount)", "动作")
            box("\(sets)", "组")
            box(Int(vol.rounded()).formatted(.number.grouping(.automatic)), "容量 \(WU.s)")
        }
    }

    private func box(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    private func row(_ it: Item) -> some View {
        Button { Haptic.tap(); onOpen(it.workout) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(Parts.color(Parts.of(it.ex.name) ?? "")).frame(width: 8, height: 8)
                    Text(it.ex.name.isEmpty ? "未命名动作" : it.ex.name)
                        .font(.callout.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 8)
                    badge(it.cmp)
                }
                ChipWrap(spacing: 8) {
                    ForEach(Array(it.ex.sets.enumerated()), id: \.offset) { i, s in
                        let hi = i == it.pr
                        Text(TodayTraining.chip(s, cardio: it.ex.isCardio))
                            .font(.footnote.weight(hi ? .semibold : .regular)).monospacedDigit()
                            .foregroundStyle(hi ? Color.white : Color.primary)
                            .padding(.vertical, 4).padding(.horizontal, 8)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(hi ? Brand.pink : Color(.tertiarySystemFill)))
                    }
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }

    @ViewBuilder private func badge(_ c: TodayCompare) -> some View {
        switch c {
        case .up(let d): tag("↑ \(fmtNum(d))\(WU.s)", accent: true)
        case .moreSets(let n): tag("多 \(n) 组", accent: false)
        case .same: tag("和上次一样", accent: false)
        case .first: tag("第一次", accent: false)
        case .lower: EmptyView()
        }
    }

    private func tag(_ t: String, accent: Bool) -> some View {
        Text(t).font(.caption.weight(.semibold))
            .foregroundStyle(accent ? Brand.pink : Color.secondary)
            .padding(.vertical, 4).padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(accent ? Brand.pink.opacity(0.12) : Color(.tertiarySystemFill)))
    }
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
