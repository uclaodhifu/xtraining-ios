import SwiftUI

enum Trend { case up, same, down, none }

// 和上一次同一动作比：计时动作比最长秒数；其他动作统一调用 ProgressJudge
func trend(_ a: Exercise, _ b: Exercise?) -> Trend {
    if a.isTimed {
        guard let b else { return .none }
        let ca = TimedExercise.bestSeconds(in: a.sets)
        let cb = TimedExercise.bestSeconds(in: b.sets)
        guard ca > 0, cb > 0 else { return .none }
        if ca > cb + 0.5 { return .up }
        if ca < cb - 0.5 { return .down }
        return .same
    }
    return ProgressJudge.verdict(a, b).trend
}
// 整格数字的颜色：涨绿跌红，持平不变色
func trendColor(_ t: Trend) -> Color {
    t == .same ? .primary : ProgressColor.trend(t)
}
func setLabel(_ s: SetRow, inLb: Bool = WU.lb, timed: Bool = false) -> String {
    if timed { return TimedExercise.setLabel(s, inLb: inLb) }
    if let pt = s.platesText { return s.r.isEmpty ? String(localized: "\(pt) pl") : "\(pt)×\(s.r)" }
    let w = WU.displayString(fromStoredKg: s.w, inLb: inLb)
    return w.isEmpty ? (s.r.isEmpty ? "—" : String(localized: "\(s.r) reps")) : (s.r.isEmpty ? w : "\(w)×\(s.r)")
}

// 每个月可以指定一次训练当“初始重量”：这个月之后的训练都跟它比（不再跟上一次比）
// 存成 { "胸|2026-11": 训练id }
enum Baseline {
    static let key = "xt.baseline"
    static func all(_ data: Data) -> [String: String] { (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:] }
    static func id(_ data: Data, part: String, month: String) -> String? { all(data)[part + "|" + month] }
    static func toggle(_ data: inout Data, part: String, month: String, id: String) {
        var m = all(data); let k = part + "|" + month
        m[k] = m[k] == id ? nil : id
        data = (try? JSONEncoder().encode(m)) ?? data
    }
    // 这次训练该跟谁比：同月、在初始训练之后 → 初始那次；否则 → 上一次
    static func ref(_ data: Data, part: String, name: String, w: Workout, all hist: [Workout], prev: Exercise?) -> (Exercise?, Bool) {
        let month = String(w.date.prefix(7))
        guard let bid = id(data, part: part, month: month), bid != w.id,
              let bw = hist.first(where: { $0.id == bid }), bw.date <= w.date,
              let bx = bw.exercises(of: part).first(where: { $0.name == name }) else { return (prev, false) }
        return (bx, true)
    }
}

// 长按动作名：改它属于哪个部位
struct PartMenuItems: View {
    @EnvironmentObject var store: Store
    let name: String
    var body: some View {
        Section("Assign \"\(DataVocab.exercise(name))\" to Muscle") {
            ForEach(Parts.all, id: \.self) { p in
                Button { store.setPart(name, p); Haptic.success() } label: {
                    if Parts.of(name) == p { Label(DataVocab.part(p), systemImage: "checkmark") } else { Text(DataVocab.part(p)) }
                }
            }
        }
    }
}

// 动作名的手写笔迹（最近一次写过的）
func inkName(_ name: String, part: String, in ws: [Workout]) -> String? {
    for w in ws.reversed() { if let x = w.exercises(of: part).first(where: { $0.name == name }), let ink = InkStore.has(x.inkName) { return ink } }
    return nil
}

// 训练日志表（竖屏）：固定显示最近几次（colCount）练这个部位的训练，不用左右滑
// 每格是那天这个动作最重的一组：手写的显示原样笔迹，下面小字是认出来的数字；比上次进步绿↑、退步红↓
struct TrainingLogTable: View {
    static let colCount = 4          // 竖屏显示最近几次训练
    let part: String
    let workouts: [Workout]          // 只传当前部位的训练（按 store.sorted 降序），无关部位改动不重建整表
    var maxRows = 5
    @State private var showAll = false
    @AppStorage(Baseline.key) private var baseData = Data()
    var onOpen: (Workout) -> Void = { _ in }
    var onExpand: (() -> Void)? = nil

    // 同一天练两次合成一列
    private var history: [Workout] {
        var out: [Workout] = []
        for w in workouts.reversed() {
            guard var last = out.last, last.date == w.date else { out.append(w); continue }
            for x in w.exercises(of: part) {
                if let k = last.exercises.firstIndex(where: { $0.name == x.name }) { last.exercises[k].sets += x.sets }
                else { last.exercises.append(x) }
            }
            for p in w.parts where !last.parts.contains(p) { last.parts.append(p) }
            out[out.count - 1] = last
        }
        return out
    }
    // 一个动作那天最重的一组（计时动作取秒数最长的一组）
    private func top(_ x: Exercise) -> SetRow? {
        if x.isTimed {
            return x.sets.filter { TimedExercise.seconds(of: $0) > 0 || $0.weight > 0 }
                .max { (TimedExercise.seconds(of: $0), $0.weight) < (TimedExercise.seconds(of: $1), $1.weight) } ?? x.sets.last
        }
        return x.sets.filter { $0.weight > 0 || $0.reps > 0 || $0.p != nil }
            .max { ($0.weight, $0.reps) < ($1.weight, $1.reps) } ?? x.sets.last
    }
    private func original(_ w: Workout) -> Workout {
        workouts.filter { $0.date == w.date }.max { $0.createdAt < $1.createdAt } ?? w
    }

    var body: some View {
        let hist = history
        let cols = Array(hist.suffix(Self.colCount))
        let first = hist.count - cols.count
        let names = orderByLatest(cols)
        let rows = showAll ? names : Array(names.prefix(maxRows))
        let line = Color.primary.opacity(0.1)
        let nameW: CGFloat = 64, rowH: CGFloat = 66, headH: CGFloat = 34

        return VStack(alignment: .leading, spacing: 8) {
            if cols.isEmpty {
                Text("No \(DataVocab.part(part)) workouts yet. Log a session to see your table here.").font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            } else {
                VStack(spacing: 0) {
                    // 日期行：点日期打开那次训练修改，长按设本月初始重量
                    HStack(spacing: 0) {
                        Text("Exercise").font(.caption).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.secondary).frame(width: nameW, height: headH)
                        ForEach(cols, id: \.date) { w in
                            let isBase = Baseline.id(baseData, part: part, month: String(w.date.prefix(7))) == w.id
                            VStack(spacing: 0) {
                                Text(Day.shortDate(w.date)).font(.caption.bold()).monospacedDigit()
                                if isBase { Text("Base").font(.system(size: 12, weight: .heavy)).foregroundStyle(Tone.gold) }
                            }
                            .foregroundStyle(w.date == Day.today ? Parts.color(part) : Color.primary)
                            .frame(maxWidth: .infinity).frame(height: headH)
                            .overlay(alignment: .leading) { Rectangle().fill(line).frame(width: 1) }
                            .contentShape(Rectangle())
                            .onTapGesture { onOpen(original(w)) }
                            .contextMenu {
                                Button { Baseline.toggle(&baseData, part: part, month: String(w.date.prefix(7)), id: w.id); Haptic.success() } label: {
                                    Label(isBase ? String(localized: "Clear Monthly Baseline") : String(localized: "Set as Monthly Baseline"), systemImage: "flag")
                                }
                            }
                        }
                    }
                    ForEach(Array(rows.enumerated()), id: \.element) { ri, n in
                        HStack(spacing: 0) {
                            VStack(spacing: 2) {
                                Text("\(ri + 1)").font(.caption.bold()).foregroundStyle(Parts.color(part))
                                if let ink = inkName(n, part: part, in: cols) { InkView(id: ink, height: 16) }
                                else { Text(DataVocab.exercise(n)).font(.caption.bold()).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center) }
                                if cols.contains(where: { $0.exercises.contains { $0.name == n && $0.isRP } }) {
                                    Text("(RP)").font(.system(size: 12, weight: .bold)).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.6)
                                }
                            }
                            .frame(width: nameW, height: rowH)
                            .contentShape(Rectangle())
                            .contextMenu { PartMenuItems(name: n) }
                            ForEach(Array(cols.enumerated()), id: \.element.date) { ci, w in
                                cell(n, w, hist, first + ci)
                                    .frame(maxWidth: .infinity).frame(height: rowH)
                                    .overlay(alignment: .leading) { Rectangle().fill(line).frame(width: 1) }
                                    .contentShape(Rectangle())
                                    .onTapGesture { onOpen(original(w)) }
                            }
                        }
                        .overlay(alignment: .top) { Rectangle().fill(line).frame(height: 1) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04)))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack(spacing: 8) {
                    legend("arrow.up", .green, String(localized: "Up"))
                    legend("arrow.down", .red, String(localized: "Down"))
                    legend("equal", .primary, String(localized: "Same"))
                    Text("Hold to edit").foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    if names.count > maxRows {
                        Button(showAll ? String(localized: "Collapse") : String(localized: "All \(names.count)")) { withAnimation(.snappy) { showAll.toggle() } }
                            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75).tint(Brand.pink)
                    }
                    if let onExpand {
                        Button { onExpand() } label: { Label("Full Month", systemImage: "arrow.up.left.and.arrow.down.right") }
                            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75).tint(Brand.pink)
                    }
                }
                .font(.caption)
            }
        }
        .onChange(of: part) { _, _ in
            showAll = false
        }
    }

    // 动作顺序：按最近一次训练里的顺序，最近没练的跟在后面
    private func orderByLatest(_ cols: [Workout]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for w in cols.reversed() { for x in w.exercises(of: part) where seen.insert(x.name).inserted { out.append(x.name) } }
        return out
    }

    private func legend(_ icon: String, _ c: Color, _ t: String) -> some View {
        HStack(spacing: 2) { Image(systemName: icon).foregroundStyle(c); Text(t).foregroundStyle(.secondary) }
    }

    @ViewBuilder private func cell(_ name: String, _ w: Workout, _ hist: [Workout], _ idx: Int) -> some View {
        if let x = w.exercises(of: part).first(where: { $0.name == name }), let s = top(x) {
            let last = hist[..<idx].reversed().lazy.compactMap { $0.exercises(of: self.part).first { $0.name == name } }.first
            let prev = Baseline.ref(baseData, part: part, name: name, w: w, all: hist, prev: last).0
            let t = trend(x, prev)
            let c: Color = t == .up || t == .down ? ProgressColor.trend(t) : ProgressColor.same
            let inked = InkStore.has(s.inkW) != nil || InkStore.has(s.inkR) != nil
            let exLb = WU.lb(for: name)
            VStack(spacing: 1) {
                SetInkLabel(s: s, h: 26, font: .system(size: 15, weight: .semibold, design: .rounded), inLb: exLb, timed: x.isTimed)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(inked ? Color.primary : (t == .up || t == .down ? c : .primary))
                if inked {
                    Text(setLabel(s, inLb: exLb, timed: x.isTimed)).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.6)
                }
                // 器械设置跟上一次不一样（或第一次写）就显示一行小黄字
                if let su = x.setup?.trimmingCharacters(in: .whitespaces), !su.isEmpty, su != (last?.setup ?? "").trimmingCharacters(in: .whitespaces) {
                    Text(su).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0xe8a300))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if t == .up || t == .down {
                    Image(systemName: t == .up ? "arrow.up" : "arrow.down").font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(c).padding(3)
                }
            }
        } else {
            Color.clear
        }
    }
}

// 首页的训练日志：上面选部位（左右滑），下面是表格
struct HomeLog: View {
    @EnvironmentObject var store: Store
    @State private var part = ""
    @State private var full = false
    @State private var prep = false
    var onOpen: (Workout) -> Void

    private var defaultPart: String {
        store.sorted.first?.parts.first { $0 != "有氧" } ?? "胸"
    }

    var body: some View {
        let p = part.isEmpty ? defaultPart : part
        VStack(alignment: .leading, spacing: 10) {
            // 2026.12.21 home-chips-v3：和其他分组一样，小号灰色标题 + 右侧灰色文字按钮
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("Training Log")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button { Haptic.tap(); prep = true } label: {
                    Text("Prep")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { Haptic.tap(); full = true } label: {
                    Text("Expand")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Full-Screen Monthly Log")
            }
            PartSegmentPicker(
                selection: Binding(get: { p }, set: { v in withAnimation(.snappy) { part = v } }),
                showTodayDots: true
            )
            TrainingLogTable(
                part: p,
                workouts: store.sorted.filter { !$0.exercises(of: p).isEmpty },
                onOpen: onOpen,
                onExpand: { Haptic.tap(); full = true }
            )
            .transition(.opacity)
        }
        .card()
        .fullScreenCover(isPresented: $full) { LogFullScreen(part: p) }
        .sheet(isPresented: $prep) { PrepLogView() }
    }
}

// 训练日志全屏：竖着横着都能看，手机转过来就跟着转
struct LogFullScreen: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var part: String
    @State private var month = String(Day.today.prefix(7))
    @State private var editing: Workout? = nil
    @State private var picking = false
    @State private var comparing = false
    @Environment(\.verticalSizeClass) private var vClass
    private var landscape: Bool { vClass == .compact }

    private func shift(_ n: Int) {
        let d = Calendar.current.date(byAdding: .month, value: n, to: Day.date(month + "-01")) ?? Date()
        withAnimation(.snappy) { month = String(Day.str(d).prefix(7)) }
    }

    var body: some View {
        NavigationStack {
            // 表格自己上下滚，日期行固定在表格顶上
            VStack(spacing: 12) {
                PartSegmentPicker(selection: $part, showTodayDots: true)
                if landscape {
                    MonthLogTable(part: part, month: month) { w in editing = w }
                        .id(part + month)   // 不要跟着数据刷新重建，不然横着滑会被弹回去
                        .frame(maxHeight: .infinity, alignment: .top)
                        .card()
                } else {
                    // 竖着拿：跟首页一样，最近 4 次；转横屏才看整月
                    ScrollView {
                        TrainingLogTable(
                            part: part,
                            workouts: store.sorted.filter { !$0.exercises(of: part).isEmpty },
                            maxRows: 99,
                            onOpen: { w in editing = w }
                        )
                        .card()
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if landscape { ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 4) {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                        Button { picking = true } label: {
                            HStack(spacing: 3) {
                                Text(Day.date(month + "-01").formatted(.dateTime.year().month(.abbreviated))).font(.headline).monospacedDigit()
                                Image(systemName: "chevron.down").font(.caption.bold())
                            }
                            .foregroundStyle(Color.primary)
                        }
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(month >= String(Day.today.prefix(7)))
                    }
                } }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        Button { comparing = true } label: { Label("Compare", systemImage: "arrow.left.arrow.right") }
                        Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
                    }
                }
            }
            .sheet(item: $editing) { w in WorkoutEditor(workout: w) }
            .sheet(isPresented: $picking) { MonthPicker(month: month) { month = $0 }.presentationDetents([.height(320)]) }
            .sheet(isPresented: $comparing) { MonthCompare(a: month) }
        }
        // 不强制横屏：竖着看，把手机转横就自动变横屏
        .onAppear { Orientation.allow(.allButUpsideDown) }
        .onDisappear { Orientation.set(.portrait) }
    }
}

// 部位标签下面的小红点：今天练了哪个部位就点亮
struct TodayPartDots: View {
    @EnvironmentObject var store: Store
    private var done: Set<String> {
        var d = Set<String>()
        for w in store.workouts where w.date == Day.today {
            d.formUnion(w.parts)
            for x in w.exercises where !x.sets.isEmpty { if let p = Parts.of(x.name) { d.insert(p) } }
        }
        return d
    }
    var body: some View {
        let done = self.done
        HStack(spacing: 0) {
            ForEach(Parts.strength, id: \.self) { p in
                Circle().fill(Color(hex: 0xff3b30)).frame(width: 5, height: 5)
                    .opacity(done.contains(p) ? 1 : 0)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 3)
        .allowsHitTesting(false)
    }
}
