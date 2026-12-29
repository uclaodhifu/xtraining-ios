import SwiftUI

// MARK: 选年月（滚轮）
struct MonthPicker: View {
    @Environment(\.dismiss) private var dismiss
    let month: String                 // "2026-11"
    var onPick: (String) -> Void
    @State private var y = 2026
    @State private var m = 11

    private var thisYear: Int { Int(Day.today.prefix(4)) ?? 2026 }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Picker("Year", selection: $y) {
                    ForEach((thisYear - 6)...thisYear, id: \.self) { yr in
                        let d = Calendar.current.date(from: DateComponents(year: yr, month: 1, day: 1)) ?? Day.nowDate
                        Text(d.formatted(.dateTime.year())).tag(yr)
                    }
                }
                .pickerStyle(.wheel)
                Picker("Month", selection: $m) {
                    ForEach(1...12, id: \.self) { mo in
                        let d = Calendar.current.date(from: DateComponents(year: 2026, month: mo, day: 1)) ?? Day.nowDate
                        Text(d.formatted(.dateTime.month(.abbreviated))).tag(mo)
                    }
                }
                .pickerStyle(.wheel)
            }
            .padding(.horizontal)
            .navigationTitle("Jump to Month").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Button("This Month") { y = thisYear; m = Int(Day.today.dropFirst(5).prefix(2)) ?? 1 }.font(.subheadline)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        var s = String(format: "%04d-%02d", y, m)
                        if s > String(Day.today.prefix(7)) { s = String(Day.today.prefix(7)) }
                        onPick(s); Haptic.tap(); dismiss()
                    }.bold()
                }
            }
        }
        .toggleStyle(GreenSwitch())
        .onAppear {
            let p = month.split(separator: "-")
            if p.count == 2 { y = Int(p[0]) ?? thisYear; m = Int(p[1]) ?? 1 }
        }
    }
}

func ymCN(_ m: String) -> String {
    guard let d = Day.fmt.date(from: m + "-01") else { return m }
    return d.formatted(.dateTime.year().month(.abbreviated))
}
func prevMonth(_ m: String) -> String {
    String(Day.str(Calendar.current.date(byAdding: .month, value: -1, to: Day.date(m + "-01")) ?? Day.nowDate).prefix(7))
}

// 多了绿、少了红
func diffColor(_ a: Double, _ b: Double) -> Color { a > b ? ProgressColor.up : a < b ? ProgressColor.down : ProgressColor.same }
func diffText(_ a: Double, _ b: Double, _ unit: String = "") -> String {
    let d = a - b
    if abs(d) < 0.001 { return String(localized: "Even") }
    return (d > 0 ? "+" : "") + fmtNum((d * 10).rounded() / 10) + unit
}

private func compareSetLabel(_ s: SetRow, inLb: Bool = WU.lb, timed: Bool = false) -> String {
    if timed { return TimedExercise.setLabel(s, inLb: inLb) }
    if let pt = s.platesText {
        return s.r.isEmpty ? String(localized: "\(pt) plates") : "\(pt)×\(s.r)"
    }
    let w = WU.displayString(fromStoredKg: s.w, inLb: inLb)
    return w.isEmpty ? (s.r.isEmpty ? "—" : String(localized: "\(s.r) reps")) : (s.r.isEmpty ? w : "\(w)×\(s.r)")
}

// MARK: 月份对比：两个月的运动量和每个动作的最好成绩
struct MonthCompare: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var a: String
    @State private var b = ""
    @State private var pickA = false
    @State private var pickB = false
    @State private var ha: [String: DayAct] = [:]
    @State private var hb: [String: DayAct] = [:]
    @AppStorage("xt.cmpEx") private var cmpRaw = ""     // 自己选的 3 个对比动作，用 | 分开；空着就用练得最多的

    // 练得最多的动作（按练过几次算）
    private var topNames: [String] {
        var n: [String: Int] = [:]
        for w in store.workouts { for x in Set(w.exercises.filter { !$0.isCardio }.map(\.name)) { n[x, default: 0] += 1 } }
        return n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }
    private var cmpNames: [String] {
        let saved = cmpRaw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        let top = topNames
        for i in 0..<3 {
            if i < saved.count, !saved[i].isEmpty { out.append(saved[i]) }
            else if let t = top.first(where: { !out.contains($0) && !saved.contains($0) }) { out.append(t) }
        }
        return out
    }
    private func setCmp(_ i: Int, _ name: String?) {
        var saved = cmpRaw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        while saved.count < 3 { saved.append("") }
        saved[i] = name ?? ""
        cmpRaw = saved.joined(separator: "|")
    }

    init(a: String) { _a = State(initialValue: a) }

    private struct Stat { var days = 0, count = 0, sets = 0; var minutes = 0.0, kcal = 0.0; var parts: [String: Int] = [:] }

    private func stat(_ m: String, _ h: [String: DayAct]) -> Stat {
        var s = Stat()
        let ws = store.workouts.filter { $0.date.hasPrefix(m) }
        var days = Set(ws.map(\.date))
        for (d, x) in h where d.hasPrefix(m) && x.count > 0 { days.insert(d); s.minutes += x.minutes; s.kcal += x.kcal; s.count += x.count }
        if s.count == 0 { s.count = ws.count }
        s.days = days.count
        for w in ws {
            for x in w.exercises where !x.isCardio {
                s.sets += x.sets.count
                let p = Parts.of(x.name) ?? w.parts.first { $0 != "有氧" } ?? ""
                if !p.isEmpty { s.parts[p, default: 0] += x.sets.count }
            }
        }
        return s
    }

    // 每个动作这个月最好的一组正式组（力量分最高，和全 App 的进步判定同一把尺子；热身 / 递减组不算）
    private func bests(_ m: String) -> [String: SetRow] {
        var out: [String: SetRow] = [:]
        for w in store.workouts where w.date.hasPrefix(m) {
            for x in w.exercises where !x.isCardio {
                for s in ProgressJudge.scoredSets(x.sets) {
                    if let o = out[x.name] {
                        let so = Overload.e1(o.weight, o.reps), sn = Overload.e1(s.weight, s.reps)
                        if so > sn || (so == sn && o.weight >= s.weight) { continue }
                    }
                    out[x.name] = s
                }
            }
        }
        return out
    }

    var body: some View {
        let sa = stat(a, ha), sb = stat(b, hb)
        let ba = bests(a), bb = bests(b)
        let both = store.allExerciseNames.filter { ba[$0] != nil && bb[$0] != nil }
        NavigationStack {
            List {
                Section {
                    HStack {
                        monthButton(b) { pickB = true }
                        Image(systemName: "arrow.right").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        monthButton(a) { pickA = true }
                    }
                    .buttonStyle(.plain)
                } footer: { Text("Right vs. left: green is higher, red is lower. Tap a month to change.") }
                Section {
                    HStack(spacing: 8) {
                        ForEach(Array(cmpNames.enumerated()), id: \.offset) { i, n in
                            exTile(i, n, bb[n], ba[n])
                        }
                    }
                    .buttonStyle(.borderless)
                    .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                } header: { Text("Exercise Comparison") } footer: { Text("Defaults to your 3 most frequent exercises. Tap an exercise to switch.") }
                Section("Workout Volume") {
                    row(String(localized: "Active Days"), Double(sb.days), Double(sa.days), String(localized: "\(fmtNum(Double(sa.days)))d"))
                    row(String(localized: "Workouts"), Double(sb.count), Double(sa.count), String(localized: "\(fmtNum(Double(sa.count)))×"))
                    if sa.minutes + sb.minutes > 0 {
                        row(String(localized: "Duration"), sb.minutes.rounded(), sa.minutes.rounded(), String(localized: "\(fmtNum(sa.minutes.rounded())) min"))
                        row(String(localized: "Calories"), sb.kcal.rounded(), sa.kcal.rounded(), "\(fmtNum(sa.kcal.rounded())) kcal")
                    }
                    row(String(localized: "Total Strength Sets"), Double(sb.sets), Double(sa.sets), String(localized: "\(fmtNum(Double(sa.sets))) sets"))
                }
                Section("Sets by Muscle Group") {
                    ForEach(Parts.strength, id: \.self) { p in
                        let newSets = Double(sa.parts[p] ?? 0)
                        row(Parts.display(p), Double(sb.parts[p] ?? 0), newSets, String(localized: "\(fmtNum(newSets)) sets"))
                    }
                }
                Section {
                    if both.isEmpty {
                        Text("No shared exercises between these two months").foregroundStyle(.secondary)
                    }
                    ForEach(both, id: \.self) { n in
                        let x = bb[n]!, y = ba[n]!
                        HStack {
                            Text(DataVocab.exercise(n)).font(.subheadline.bold()).lineLimit(1)
                            Spacer()
                            let exLb = WU.lb(for: n)
                            let timed = TimedExercise.isTimed(n)
                            Text(compareSetLabel(x, inLb: exLb, timed: timed)).foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                            Text(compareSetLabel(y, inLb: exLb, timed: timed)).bold().monospacedDigit()
                                .foregroundStyle(y.weight != x.weight ? diffColor(y.weight, x.weight) : diffColor(y.reps, x.reps))
                        }
                    }
                } header: { Text("Best Set per Exercise") }
            }
            .navigationTitle("Month Comparison").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $pickA) { MonthPicker(month: a) { a = $0 }.presentationDetents([.height(320)]) }
            .sheet(isPresented: $pickB) { MonthPicker(month: b) { b = $0 }.presentationDetents([.height(320)]) }
            .task(id: a) { ha = await Health.shared.fetch(month: Day.date(a + "-01")) }
            .task(id: b) { if !b.isEmpty { hb = await Health.shared.fetch(month: Day.date(b + "-01")) } }
            .onAppear { if b.isEmpty { b = prevMonth(a) } }
        }
        .toggleStyle(GreenSwitch())
    }

    // 一个动作两个月最好的一组：上面小字是上个月，下面大字是这个月，再盖个涨跌小章
    private func exTile(_ i: Int, _ name: String, _ old: SetRow?, _ new: SetRow?) -> some View {
        let exLb = WU.lb(for: name)
        let exUnit = WU.symbol(for: name)
        // 涨跌结论统一用 ProgressJudge（力量分 ±0.5% 内持平，同重量多做次数算进步）
        let t: Trend = {
            guard let o = old, let n = new else { return .none }
            return ProgressJudge.verdict(ProgressJudge.Best(weight: n.weight, reps: n.reps),
                                         ProgressJudge.Best(weight: o.weight, reps: o.reps)).trend
        }()
        let tag: String = {
            guard let o = old, let n = new else { return new == nil ? String(localized: "Not Trained") : String(localized: "New") }
            if abs(n.weight - o.weight) > 0.001 {
                let dw = ((WU.display(n.weight, inLb: exLb) - WU.display(o.weight, inLb: exLb)) * 100).rounded() / 100
                let mag = abs(dw) >= 0.01 ? fmtNum(abs(dw)) : WU.deltaText(n.weight - o.weight, inLb: exLb)
                return (n.weight > o.weight ? "+" : "−") + mag + exUnit
            }
            if n.reps != o.reps {
                let dr = fmtNum(abs(n.reps - o.reps))
                return n.reps > o.reps ? String(localized: "+\(dr) reps") : String(localized: "−\(dr) reps")
            }
            return String(localized: "Even")
        }()
        return VStack(alignment: .leading, spacing: 6) {
            Menu {
                ForEach(topNames.prefix(40), id: \.self) { n in
                    Button { setCmp(i, n); Haptic.tap() } label: {
                        if n == name { Label(DataVocab.exercise(n), systemImage: "checkmark") } else { Text(DataVocab.exercise(n)) }
                    }
                }
                Divider()
                Button("Reset to Default") { setCmp(i, nil) }
            } label: {
                HStack(spacing: 2) {
                    Circle().fill(Parts.of(name).map(Parts.color) ?? .gray).frame(width: 6, height: 6)
                    Text(DataVocab.exercise(name)).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                }
                .foregroundStyle(Color.primary)
            }
            let timed = TimedExercise.isTimed(name)
            Text(old.map { compareSetLabel($0, inLb: exLb, timed: timed) } ?? "—").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Text(new.map { compareSetLabel($0, inLb: exLb, timed: timed) } ?? "—").font(.system(size: 19, weight: .heavy, design: .rounded)).monospacedDigit()
                .foregroundStyle(Tone.text(t)).lineLimit(1).minimumScaleFactor(0.6)
            Text(t == .same ? String(localized: "= Even") : tag)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(t == .none ? Color.secondary : Tone.text(t))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(t == .none ? Color.primary.opacity(0.06) : Tone.fill(t)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Tone.fill(t == .none ? .same : t).opacity(0.6)))
    }

    private func monthButton(_ m: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(ymCN(m)).font(.headline)
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(Color(.tertiarySystemFill)))
        }
    }

    private func row(_ t: String, _ old: Double, _ new: Double, _ formattedNew: String) -> some View {
        HStack {
            Text(t)
            Spacer()
            Text(fmtNum(old)).foregroundStyle(.secondary).monospacedDigit()
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
            Text(formattedNew).bold().monospacedDigit()
            Text(diffText(new, old)).font(.caption.bold()).foregroundStyle(diffColor(new, old))
                .frame(minWidth: 52, alignment: .trailing)
        }
    }
}

// MARK: 个人纪录：选一个动作显示
struct PRPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("prPinned") private var pinned = ""

    private struct Row { let name: String; let kg: Double; let reps: Double; let date: String }
    private var rows: [Row] {
        var best: [String: Row] = [:]
        for w in store.workouts.sorted(by: { $0.date < $1.date }) {
            for x in w.exercises where !x.isCardio {
                for s in x.sets where s.weight > 0 {
                    if let o = best[x.name], o.kg > s.weight || (o.kg == s.weight && o.reps >= s.reps) { continue }
                    best[x.name] = Row(name: x.name, kg: s.weight, reps: s.reps, date: w.date)
                }
            }
        }
        return best.values.sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { pinned = ""; Haptic.tap(); dismiss() } label: {
                        HStack {
                            Label("Auto: Show latest PR exercise", systemImage: "sparkles")
                            Spacer()
                            if pinned.isEmpty { Image(systemName: "checkmark").foregroundStyle(Brand.pink) }
                        }
                    }
                    .foregroundStyle(.primary)
                }
                Section("Pin an Exercise") {
                    ForEach(rows, id: \.name) { r in
                        Button { pinned = r.name; Haptic.tap(); dismiss() } label: {
                            HStack {
                                Circle().fill(Parts.of(r.name).map(Parts.color) ?? .gray).frame(width: 8, height: 8)
                                Text(DataVocab.exercise(r.name)).font(.subheadline.bold())
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text("\(WU.displayText(r.kg))\(WU.s)" + (r.reps > 0 ? " × \(fmtNum(r.reps))" : "")).monospacedDigit().bold()
                                    Text(slashDate(r.date)).font(.caption).foregroundStyle(.secondary)
                                }
                                if pinned == r.name { Image(systemName: "checkmark").foregroundStyle(Brand.pink) }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("Personal Records").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .toggleStyle(GreenSwitch())
    }
}

// MARK: 阶段对比：自定义阶段（增肌期、减脂期…）+ 锚点（某个动作固定重量×次数）
struct Phase: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = String(localized: "Bulk")
    var start = Day.today
    var end = ""                     // 空 = 至今
    func contains(_ d: String) -> Bool { d >= start && (end.isEmpty || d <= end) }
    var range: String { slashDate(start) + " – " + (end.isEmpty ? String(localized: "Present") : slashDate(end)) }
}
struct Anchor: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var kg = ""
    var reps = ""
}

@MainActor
final class AnchorStore: ObservableObject {
    static let shared = AnchorStore()
    @Published var phases: [Phase] = AnchorStore.load("xt.phases") ?? [] { didSet { save(phases, "xt.phases") } }
    @Published var anchors: [Anchor] = AnchorStore.load("xt.anchors") ?? [] { didSet { save(anchors, "xt.anchors") } }
    private static func load<T: Decodable>(_ k: String) -> T? {
        UserDefaults.standard.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func save<T: Encodable>(_ v: T, _ k: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: k)
    }
}

struct AnchorView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var st = AnchorStore.shared
    @State private var filter: UUID? = nil         // nil = 全部
    @State private var editPhase: Phase? = nil
    @State private var editAnchor: Anchor? = nil

    private var phase: Phase? { st.phases.first { $0.id == filter } }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(String(localized: "All"), filter == nil) { filter = nil }
                        ForEach(st.phases) { p in
                            chip(p.name, filter == p.id) { filter = p.id }
                                .contextMenu {
                                    Button("Edit") { editPhase = p }
                                    Button("Delete", role: .destructive) { st.phases.removeAll { $0.id == p.id }; if filter == p.id { filter = nil } }
                                }
                        }
                        Button { editPhase = Phase() } label: {
                            Label("Phase", systemImage: "plus").font(.subheadline.bold())
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().strokeBorder(Color.primary.opacity(0.2)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
                if let p = phase {
                    HStack {
                        Text("\(p.name) · \(p.range)").font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Button("Edit") { editPhase = p }.font(.footnote.bold())
                    }
                }
            } footer: {
                Text("Define your own training phases (e.g. Bulk, Cut, Contest Prep) with start and end dates. Long-press a phase to edit or delete.")
            }

            if st.anchors.isEmpty {
                Section {
                    Text("Add an anchor: pick an exercise and set a fixed weight and reps, like \(DataVocab.exercise("卧推")) \(WU.lb ? "185lb" : "80kg") × 8. Future sessions are compared against it to see if reps or load go up or down.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(st.anchors) { a in
                anchorSection(a)
            }
            Section {
                Button { editAnchor = Anchor() } label: { Label("Add Anchor", systemImage: "scope") }
            }
        }
        .navigationTitle("Phase Comparison")
        .trackPerfPage("阶段对比")
        .sheet(item: $editPhase) { p in PhaseEditor(p: p) }
        .sheet(item: $editAnchor) { a in AnchorEditor(a: a) }
    }

    private func chip(_ t: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() }; Haptic.tap() } label: {
            Text(t).font(.subheadline.bold())
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                .background(Capsule().fill(on ? Color.primary : Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
    }

    private struct Hit { let date: String; let label: String; let dReps: Double?; let dDisp: Double? }

    // 每次练这个动作，跟锚点比：
    // 做到锚点重量 → 比次数；没到锚点重量但次数够 → 比重量；都不够 → 只显示
    private func hits(_ a: Anchor) -> [Hit] {
        let exLb = WU.lb(for: a.name)
        let kg = Double(a.kg) ?? 0, reps = Double(a.reps) ?? 0
        let targetDisp = WU.display(kg, inLb: exLb)
        var out: [Hit] = []
        for w in store.sorted where phase?.contains(w.date) ?? true {
            guard let x = w.exercises.first(where: { $0.name == a.name }), !x.sets.isEmpty else { continue }
            let sets = x.sets.filter { $0.weight > 0 || $0.reps > 0 }
            guard !sets.isEmpty else { continue }
            if let s = sets.filter({ abs(WU.display($0.weight, inLb: exLb) - targetDisp) < 0.01 }).max(by: { $0.reps < $1.reps }) {
                out.append(Hit(date: w.date, label: compareSetLabel(s, inLb: exLb), dReps: s.reps - reps, dDisp: nil))
            } else if let s = sets.filter({ $0.reps >= reps }).max(by: { $0.weight < $1.weight }) {
                out.append(Hit(date: w.date, label: compareSetLabel(s, inLb: exLb), dReps: nil, dDisp: WU.display(s.weight, inLb: exLb) - targetDisp))
            } else if let s = sets.max(by: { $0.weight < $1.weight }) {
                out.append(Hit(date: w.date, label: compareSetLabel(s, inLb: exLb), dReps: nil, dDisp: WU.display(s.weight, inLb: exLb) - targetDisp))
            }
        }
        return out
    }

    @ViewBuilder private func anchorSection(_ a: Anchor) -> some View {
        let exLb = WU.lb(for: a.name)
        let exUnit = WU.symbol(for: a.name)
        let hs = hits(a)
        let up = hs.filter { ($0.dReps ?? $0.dDisp ?? 0) > 0 }.count
        let down = hs.filter { ($0.dReps ?? $0.dDisp ?? 0) < 0 }.count
        Section {
            HStack(spacing: 14) {
                summary("\(hs.count)", String(localized: "Sessions"), .primary)
                summary("\(up)", String(localized: "Above Anchor"), ProgressColor.up)
                summary("\(down)", String(localized: "Below Anchor"), ProgressColor.down)
            }
            if hs.isEmpty {
                Text(phase == nil ? String(localized: "Not trained yet") : String(localized: "Not trained in this phase")).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(hs.prefix(30), id: \.date) { h in
                HStack {
                    Text(slashDate(h.date)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .leading)
                    Text(h.label).font(.subheadline.bold()).monospacedDigit()
                    Spacer()
                    if let d = h.dReps {
                        Text(d == 0 ? String(localized: "Reps Even") : String(localized: "Reps \(diffText(d, 0))")).font(.caption.bold()).foregroundStyle(diffColor(d, 0))
                    } else if let d = h.dDisp {
                        Text(abs(d) < 0.01 ? String(localized: "Weight Even") : String(localized: "Weight \(diffText(d, 0, exUnit))")).font(.caption.bold()).foregroundStyle(diffColor(d, 0))
                    }
                }
            }
        } header: {
            HStack {
                Text("\(DataVocab.exercise(a.name)) · Anchor \(WU.displayString(fromStoredKg: a.kg, inLb: exLb))\(exUnit) × \(a.reps)")
                Spacer()
                Menu {
                    Button("Edit") { editAnchor = a }
                    Button("Delete", role: .destructive) { st.anchors.removeAll { $0.id == a.id } }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }

    private func summary(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundStyle(c)
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct PhaseEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var st = AnchorStore.shared
    @State var p: Phase
    @State private var hasEnd = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Bulk", text: $p.name)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach([String(localized: "Bulk"), String(localized: "Cut"), String(localized: "Maintenance"), String(localized: "Contest Prep"), String(localized: "Recovery")], id: \.self) { n in
                                Button(n) { p.name = n }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                            }
                        }
                    }
                }
                Section("Dates") {
                    DatePicker("Start", selection: Binding(get: { Day.date(p.start) }, set: { p.start = Day.str($0) }), displayedComponents: .date)
                    Toggle("End Date", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("End", selection: Binding(get: { Day.date(p.end.isEmpty ? Day.today : p.end) }, set: { p.end = Day.str($0) }),
                                   in: Day.date(p.start)..., displayedComponents: .date)
                    }
                }
            }
            .navigationTitle("Phase").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if !hasEnd { p.end = "" } else if p.end.isEmpty { p.end = Day.today }
                        if let i = st.phases.firstIndex(where: { $0.id == p.id }) { st.phases[i] = p } else { st.phases.append(p) }
                        Haptic.success(); dismiss()
                    }
                    .bold().disabled(p.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { hasEnd = !p.end.isEmpty }
        }
        .toggleStyle(GreenSwitch())
    }
}

struct AnchorEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var st = AnchorStore.shared
    @State var a: Anchor
    @State private var nameInput = ""
    @State private var weightInput = ""

    private var names: [String] {
        let all = store.allExerciseNames.filter { Parts.of($0) != "有氧" }
        let q = nameInput.trimmingCharacters(in: .whitespaces)
        return Array((q.isEmpty ? all : all.filter {
            let disp = DataVocab.exercise($0)
            return ($0.localizedCaseInsensitiveContains(q) || disp.localizedCaseInsensitiveContains(q)) && $0 != q && disp != q
        }).prefix(12))
    }

    private var resolvedAnchorName: String {
        let trimmed = nameInput.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return a.name }
        if trimmed == DataVocab.exercise(a.name) { return a.name }
        if let mapped = DataVocab.englishToChineseExercise[trimmed.lowercased()], store.allExerciseNames.contains(mapped) {
            return mapped
        }
        return trimmed
    }

    var body: some View {
        let exLb = WU.lb(for: resolvedAnchorName)
        let exUnit = WU.symbol(for: resolvedAnchorName)
        NavigationStack {
            Form {
                Section {
                    TextField("Exercise, e.g. Bench Press", text: $nameInput)
                    if !names.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(names, id: \.self) { n in
                                    Button(DataVocab.exercise(n)) { pick(n) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                                }
                            }
                        }
                    }
                } header: { Text("Exercise") }
                Section {
                    HStack {
                        NumField(value: $weightInput, decimal: true, label: "Anchor Weight", placeholder: String(localized: "Weight"),
                                 font: .systemFont(ofSize: 20, weight: .bold), color: .label)
                        Text("\(exUnit) ×").foregroundStyle(.secondary)
                        NumField(value: $a.reps, decimal: false, label: "Anchor Reps", placeholder: String(localized: "Reps"),
                                 font: .systemFont(ofSize: 20, weight: .bold), color: .label)
                        Text("reps").foregroundStyle(.secondary)
                    }
                    .font(.title3.bold())
                } header: { Text("Anchor (Fixed Weight & Reps)") } footer: {
                    Text("At the anchor weight, sessions compare reps; below anchor weight with enough reps, sessions compare weight.")
                }
            }
            .navigationTitle("Anchor").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let targetName = resolvedAnchorName
                        a.name = targetName
                        a.kg = WU.storedKgString(fromInput: weightInput, fromLb: WU.lb(for: targetName))
                        if let i = st.anchors.firstIndex(where: { $0.id == a.id }) { st.anchors[i] = a } else { st.anchors.append(a) }
                        Haptic.success(); dismiss()
                    }
                    .bold().disabled(nameInput.trimmingCharacters(in: .whitespaces).isEmpty || Double(weightInput.replacingOccurrences(of: ",", with: ".")) == nil || Double(a.reps) == nil)
                }
            }
            .onAppear {
                nameInput = DataVocab.exercise(a.name)
                weightInput = WU.displayString(fromStoredKg: a.kg, inLb: WU.lb(for: a.name))
            }
        }
        .toggleStyle(GreenSwitch())
    }

    // 选动作时，用最近一次最重的一组当默认锚点
    private func pick(_ n: String) {
        a.name = n
        nameInput = DataVocab.exercise(n)
        if weightInput.isEmpty, let x = store.sorted.lazy.compactMap({ $0.exercises.first { $0.name == n } }).first,
           let s = x.sets.filter({ $0.weight > 0 }).max(by: { $0.weight < $1.weight }) {
            weightInput = WU.displayString(fromStoredKg: s.w, inLb: WU.lb(for: n)); a.reps = s.r
        }
    }
}
