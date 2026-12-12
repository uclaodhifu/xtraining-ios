import SwiftUI
import Charts

// 进步页：按部位左右滑动看
// 进步页上哪张图的长按弹框开着（同一时间只开一个，点空白处收起）
final class ChartPopup: ObservableObject {
    static let shared = ChartPopup()
    @Published var owner: String? = nil
}

struct ProgressPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var popup = ChartPopup.shared
    @State private var part = "胸"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PartSegmentPicker(selection: $part)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                TabView(selection: $part) {
                    ForEach(Parts.strength, id: \.self) { p in
                        Group {
                            if p == part {
                                PartProgress(part: p)
                            } else {
                                Color.clear
                            }
                        }
                        .tag(p)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                // 长按弹框开着时，点屏幕任意地方（包括空白处）都收起
                .overlay {
                    if popup.owner != nil {
                        Color.black.opacity(0.001).contentShape(Rectangle())
                            .onTapGesture { popup.owner = nil }
                            .gesture(DragGesture(minimumDistance: 8).onEnded { _ in popup.owner = nil })
                    }
                }
            }
            .background(PageBackground())
            .navigationTitle("Progress")
            .trackPerfPage("进步")
        }
    }
}

struct PartProgress: View {
    @EnvironmentObject var store: Store
    let part: String
    @State private var picked: String? = nil
    @State private var showAll = false
    @State private var editing: Workout? = nil

    private var sessions: [Workout] { store.workouts.filter { $0.parts.contains(part) }.sorted { $0.date < $1.date } }
    private var month: String { String(Day.today.prefix(7)) }

    var body: some View {
        let ss = sessions          // 只排一次序，下面几块都用它（以前每块各算一遍，滑动卡）
        let nm = names(ss)
        return ScrollView {
            LazyVStack(spacing: 14) {
                if ss.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: 32, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("No \(Parts.display(part)) workouts yet").font(.headline)
                        Text("Log a few workouts to see your progress analysis here").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 50).card()
                    MuscleMapCard()
                } else {
                    ProgressSections(part: part, ss: ss, names: nm, sets: SetsChart(part: part, rows: setRows(ss)))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .sheet(item: $editing) { w in EntryView(workout: w) }
    }

    // 每次训练的日期框，左右滑，点开看那次练了什么
    @ViewBuilder private func sessionStrip(_ list: [Workout]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(list) { w in
                            let on = picked == w.id
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { picked = on ? nil : w.id }
                                Haptic.tap()
                            } label: {
                                VStack(spacing: 3) {
                                    Text(slashDate(w.date)).font(.headline).monospacedDigit()
                                    Text(weekdayCN(w.date)).font(.system(size: 12)).opacity(0.7)
                                }
                                .foregroundStyle(on ? Color.white : (w.date == Day.today ? Parts.color(part) : Color.primary))
                                .frame(minWidth: 60, minHeight: 56).padding(.horizontal, 4)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(on ? AnyShapeStyle(Parts.color(part).gradient) : AnyShapeStyle(.regularMaterial)))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                                .scaleEffect(on ? 1.06 : 1)
                            }
                            .buttonStyle(.plain)
                            .id(w.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onAppear { if let last = list.last { proxy.scrollTo(last.id, anchor: .trailing) } }
            }
            if let id = picked, let w = list.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(Day.label(w.date)) · \(Day.ago(w.date))").font(.headline)
                        Spacer()
                        Button("Edit") { editing = w }.font(.subheadline)
                    }
                    ForEach(w.exercises(of: part)) { x in
                        HStack(alignment: .firstTextBaseline) {
                            Text(x.displayName).font(.subheadline)
                            Spacer()
                            Text(setsText(x)).font(.caption.bold()).foregroundStyle(Parts.color(part)).lineLimit(1)
                        }
                    }
                    let others = w.exercises.filter { (Parts.of($0.name) ?? w.parts.first ?? "") != part }
                    if !others.isEmpty {
                        let sep = AppLang.isChinese ? "、" : ", "
                        Text("Also trained: \(others.map(\.displayName).joined(separator: sep))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .card()
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
    }

    // 这个部位练过的所有动作
    private func names(_ ss: [Workout]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for w in ss.reversed() { for x in w.exercises(of: part) where seen.insert(x.name).inserted { out.append(x.name) } }
        return out
    }
    private var charts: [String] {
        if let c = store.liftCharts[part], !c.isEmpty { return c }
        let def = part == "肩" ? "飞鸟" : part == "腿" ? "深蹲" : "__first"
        return [def]
    }

    private func tiles(_ ss: [Workout]) -> some View {
        let m = ss.filter { $0.date.hasPrefix(month) }
        let sets = m.reduce(0) { $0 + $1.exercises(of: part).reduce(0) { $0 + $1.sets.count } }
        let last = ss.last.map { Day.ago($0.date) } ?? "—"
        return HStack {
            StatTile(value: "\(m.count)", label: String(localized: "Monthly Sessions"))
            StatTile(value: "\(sets)", label: String(localized: "Monthly Sets"))
            StatTile(value: last, label: String(localized: "Last"))
        }
        .card()
    }

    // 每月平均每次练几组（固定最近 8 个月，没练的是 0）
    private func setRows(_ ss: [Workout]) -> [Pt] {
        var byMonth: [String: (Int, Int)] = [:]
        for w in ss {
            let k = String(w.date.prefix(7))
            let n = w.exercises(of: part).reduce(0) { $0 + $1.sets.count }
            let v = byMonth[k] ?? (0, 0)
            byMonth[k] = (v.0 + n, v.1 + 1)
        }
        let start = Day.date(String(Day.today.prefix(7)) + "-01")
        return (0..<8).reversed().map { back in
            let d = Calendar.current.date(byAdding: .month, value: -back, to: start) ?? start
            let k = String(Day.str(d).prefix(7))
            let v = byMonth[k] ?? (0, 0)
            return Pt(id: k, v: v.1 == 0 ? 0 : Double(v.0) / Double(v.1))
        }
    }

    // 每个动作：第一次 → 最近一次的最佳重量
    private func exerciseList(_ sessions: [Workout], _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Exercise Progress").font(.title3.bold())
            ForEach(showAll ? names : Array(names.prefix(3)), id: \.self) { n in
                let hist = sessions.compactMap { w in w.exercises(of: part).first { $0.name == n }.map { (w.date, $0.best) } }.filter { $0.1 > 0 }
                if let first = hist.first, let last = hist.last {
                    let pct = first.1 > 0 ? (last.1 - first.1) / first.1 * 100 : 0
                    let pr = hist.map { $0.1 }.max() ?? 0
                    let exLb = WU.lb(for: n)
                    let exUnit = WU.symbol(for: n)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(DataVocab.exercise(n)).font(.subheadline.bold())
                            Text("\(hist.count) sessions · Best \(WU.displayText(pr, inLb: exLb))\(exUnit)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(WU.displayText(first.1, inLb: exLb)) → \(WU.displayText(last.1, inLb: exLb))\(exUnit)").font(.caption).monospacedDigit()
                        Text(pct >= 0 ? "+\(Int(pct.rounded()))%" : "\(Int(pct.rounded()))%")
                            .font(.caption.bold())
                            .foregroundStyle(pct > 0 ? Color.green : pct < 0 ? Color.orange : Color.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                    Divider()
                }
            }
            if names.count > 3 {
                Button {
                    withAnimation(.snappy) { showAll.toggle() }
                } label: {
                    HStack {
                        Text(showAll ? String(localized: "Show Less") : String(localized: "View All \(names.count) Exercises"))
                        Spacer()
                        Image(systemName: "chevron.right").rotationEffect(.degrees(showAll ? 90 : 0))
                    }
                    .font(.subheadline)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .card()
    }
}

func weekdayCN(_ d: String) -> String {
    Day.weekday(d)
}
func slashDate(_ d: String) -> String {
    Day.shortDate(d)
}
func monthCN(_ d: String) -> String {
    guard let date = Day.fmt.date(from: d) else { return "" }
    return date.formatted(.dateTime.month(.abbreviated))
}

func monthLabel(_ ym: String) -> String {
    guard let date = Day.fmt.date(from: ym + "-01") else { return ym }
    return date.formatted(.dateTime.month(.abbreviated))
}

// 目标重量图：给动作自己定一个目标重量，每次训练的最重一组都跟它比
struct LiftChart: View {
    @EnvironmentObject var store: Store
    let part: String
    let index: Int
    let name: String
    let options: [String]
    let sessions: [Workout]
    @AppStorage("xt.targets") private var targetsData = Data()   // { 动作名: 目标kg }
    @State private var sel: Int? = nil
    @State private var editing = false
    @State private var input = ""

    private var resolved: String {
        if name == "__first" { return options.first ?? "" }
        return options.first { $0 == name } ?? options.first { $0.contains(name) } ?? name
    }
    private var targets: [String: Double] { (try? JSONDecoder().decode([String: Double].self, from: targetsData)) ?? [:] }
    private func setTarget(_ v: Double?) {
        var t = targets; t[resolved] = v
        targetsData = (try? JSONEncoder().encode(t)) ?? targetsData
    }

    var body: some View {
        let ex = resolved
        let exLb = WU.lb(for: ex)
        let exUnit = WU.symbol(for: ex)
        let pts: [(date: String, best: Double)] = sessions.compactMap { w in
            let ws = w.exercises.filter { $0.name == ex }.flatMap(\.sets).map(\.weight).filter { $0 > 0 }
            return ws.max().map { (w.date, $0) }
        }
        let shown = Array(pts.suffix(8))
        let target = targets[ex]
        let accent = Theme.accent, good = TrendColor.up
        let hit = target.map { t in shown.filter { WU.display($0.best, inLb: exLb) >= WU.display(t, inLb: exLb) }.count } ?? 0
        let bestEver = pts.map(\.best).max() ?? 0
        let exDisplay = DataVocab.exercise(ex)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Target Weight").font(.title3.bold())
                Spacer()
                Menu {
                    ForEach(options, id: \.self) { n in Button(DataVocab.exercise(n)) { set(n) } }
                    if index > 0 { Divider(); Button("Remove Chart", role: .destructive) { remove() } }
                } label: {
                    HStack(spacing: 4) { Text(ex.isEmpty ? String(localized: "Select Exercise") : exDisplay); Image(systemName: "chevron.down") }.font(.subheadline.bold())
                }
            }
            if let latest = shown.last {
                let cur = sel.flatMap { $0 < shown.count ? shown[$0] : nil } ?? latest
                Text(verdict(cur.best, target, sel == nil ? String(localized: "Latest") : slashDate(cur.date), inLb: exLb)).font(.subheadline.bold())
                Divider()
                HStack(alignment: .top, spacing: 28) {
                    Button { input = target.map { WU.displayText($0, inLb: exLb) } ?? ""; editing = true } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 3) { Text("Target").font(.caption); Image(systemName: "pencil").font(.system(size: 12)) }.foregroundStyle(.secondary)
                            if let target { kg(target, inLb: exLb).foregroundStyle(.primary) } else { Text("Tap to Set").font(.title3.bold()).foregroundStyle(Theme.accent).padding(.vertical, 4) }
                        }
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(sel != nil ? slashDate(cur.date) : (latest.date == Day.today ? String(localized: "Today") : String(localized: "Latest"))).font(.caption).foregroundStyle(accent)
                        kg(cur.best, inLb: exLb).foregroundStyle(target.map { WU.display(cur.best, inLb: exLb) >= WU.display($0, inLb: exLb) } == true ? good : accent)
                    }
                    Spacer()
                }
                let pad = 8 - shown.count
                let hi = sel ?? (shown.count - 1)
                Chart {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, p in
                        let ok = target.map { WU.display(p.best, inLb: exLb) >= WU.display($0, inLb: exLb) } == true
                        let base = ok ? good : accent
                        let disp = WU.display(p.best, inLb: exLb)
                        BarMark(x: .value("Session", "\(i + pad)"), y: .value("Heaviest", disp), width: .ratio(0.45))
                            .foregroundStyle(i == hi ? base : base.opacity(sel == nil ? 0.5 : 0.25))
                            .cornerRadius(6)
                            .annotation(position: .top) {
                                Text(WU.displayText(p.best, inLb: exLb)).font(.system(size: 12, weight: i == hi ? .semibold : .regular)).foregroundStyle(i == hi ? base : .secondary)
                            }
                    }
                    if let target {
                        let dispTarget = WU.display(target, inLb: exLb)
                        RuleMark(y: .value("Target", dispTarget))
                            .foregroundStyle(Color.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                            .annotation(position: .top, alignment: .leading) { Text("Target \(WU.displayText(target, inLb: exLb))").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) }
                    }
                }
                .chartXScale(domain: (0..<8).map { "\($0)" })
                .chartXAxis {
                    AxisMarks { v in
                        AxisValueLabel {
                            if let s = v.as(String.self), let k = Int(s), k - pad >= 0, k - pad < shown.count {
                                Text(slashDate(shown[k - pad].date)).font(.system(size: 12)).foregroundStyle(k - pad == hi ? accent : Color.secondary)
                            }
                        }
                    }
                }
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...(max(WU.display(bestEver, inLb: exLb), target.map { WU.display($0, inLb: exLb) } ?? 0) * 1.15 + 1))
                .chartOverlay { proxy in
                    GeometryReader { g in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { loc in
                                guard let f = proxy.plotFrame, let s: String = proxy.value(atX: loc.x - g[f].origin.x), let k = Int(s) else { return }
                                let i = k - pad
                                var t = Transaction(); t.disablesAnimations = true
                                withTransaction(t) { sel = (i < 0 || i >= shown.count || sel == i) ? nil : i }
                                Haptic.tap()
                            }
                    }
                }
                .transaction { $0.animation = nil }
                .frame(height: 190)
                Divider()
                HStack {
                    StatTile(value: target == nil ? "—" : "\(hit)/\(shown.count)", label: String(localized: "Hit Rate"))
                    StatTile(value: WU.displayText(bestEver, inLb: exLb) + exUnit, label: String(localized: "Best Ever"))
                    StatTile(value: target.map { t in
                        let gap = WU.display(t, inLb: exLb) - WU.display(latest.best, inLb: exLb)
                        return gap <= 0 ? String(localized: "Reached") : String(localized: "\(fmtNum(gap))\(exUnit) to go")
                    } ?? "—", label: String(localized: "To Target"))
                }
            } else {
                Text("No weight records for \"\(exDisplay)\" yet").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 20)
            }
        }
        .card()
        .alert(String(localized: "Target Weight for \(exDisplay)"), isPresented: $editing) {
            TextField(exLb ? String(localized: "e.g. 135") : String(localized: "e.g. 60"), text: $input).keyboardType(.decimalPad)
            Button("Save") { if let v = Double(input.replacingOccurrences(of: ",", with: ".")), v > 0 { setTarget((WU.toKg(v, fromLb: exLb) * 100).rounded() / 100) } }
            if target != nil { Button("Clear Target", role: .destructive) { setTarget(nil) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your heaviest set each session is compared against this weight.") }
    }

    private func kg(_ v: Double, inLb: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(WU.displayText(v, inLb: inLb)).font(.system(size: 30, weight: .bold, design: .rounded))
            Text(inLb ? "lb" : "kg").font(.subheadline.bold())
        }
    }
    private func verdict(_ v: Double, _ target: Double?, _ who: String, inLb: Bool) -> String {
        let u = inLb ? "lb" : "kg"
        guard let target else { return String(localized: "\(who) \(WU.displayText(v, inLb: inLb))\(u) · Set a target weight to track every session") }
        let dv = WU.display(v, inLb: inLb), dt = WU.display(target, inLb: inLb)
        if dv >= dt {
            return dv > dt
                ? String(localized: "\(who) beat target by \(fmtNum(dv - dt))\(u) — time to raise it")
                : String(localized: "\(who) hit target")
        }
        return String(localized: "\(who) is \(fmtNum(dt - dv))\(u) shy of target")
    }
    private func current() -> [String] {
        if let c = store.liftCharts[part], !c.isEmpty { return c }
        return [part == "肩" ? "飞鸟" : part == "腿" ? "深蹲" : "__first"]
    }
    private func set(_ n: String) {
        var c = current(); if index < c.count { c[index] = n }; store.liftCharts[part] = c
        sel = nil
    }
    private func remove() {
        var c = current(); if index < c.count { c.remove(at: index) }; store.liftCharts[part] = c
    }
}

// 平均组数柱状图：单独一个小视图，点柱子只重画这张图，颜色立刻变（不带动画，跟手）
struct SetsChart: View {
    let part: String
    let rows: [Pt]
    @State private var sel: String? = nil
    var body: some View {
        let blue = Theme.accent
        VStack(alignment: .leading, spacing: 8) {
            Text("Average Sets").font(.title3.bold())
            Text("Avg sets per \(Parts.display(part)) session by month").font(.caption).foregroundStyle(.secondary)
            Chart(rows) { r in
                let on = r.id == (sel ?? rows.last?.id)
                BarMark(x: .value("Month", monthLabel(r.id)), y: .value("Sets", r.v), width: .ratio(0.45))
                    .foregroundStyle(on ? blue : (sel == nil ? blue.opacity(0.45) : Color.gray.opacity(0.35)))
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        Text(r.v > 0 ? fmtNum(r.v) : "").font(.system(size: 12, weight: on && sel != nil ? .semibold : .regular))
                            .foregroundStyle(on && sel != nil ? blue : .secondary)
                    }
            }
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        // 点哪根就立刻亮哪根（不带动画；再点一次取消）
                        .onTapGesture { loc in
                            guard let f = proxy.plotFrame,
                                  let lab: String = proxy.value(atX: loc.x - g[f].origin.x),
                                  let r = rows.first(where: { monthLabel($0.id) == lab }) else { return }
                            var t = Transaction(); t.disablesAnimations = true
                            withTransaction(t) { sel = sel == r.id ? nil : r.id }
                            Haptic.tap()
                        }
                }
            }
            .transaction { $0.animation = nil }
            .frame(height: 170)
        }
        .card()
    }
}

struct Pt: Identifiable {
    let id: String
    let v: Double
}
