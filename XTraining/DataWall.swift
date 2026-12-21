import SwiftUI
import Charts

// MARK: - 首页「身体数据」可编辑小卡（2–6 张按用户保存顺序两列排，路由统一交给 HomeView 外层单一 navigationDestination）
struct DataWall: View {
    @EnvironmentObject var store: Store
    var onWeight: () -> Void
    var onProgress: (() -> Void)? = nil
    var onOpen: (HomeRoute) -> Void = { _ in }
    var initialShowEditor: Bool = false

    @State private var showEditor = false
    @State private var demoEditorOpened = false

    var body: some View {
        let tiles = store.visibleHomeTiles
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow(
                title: String(localized: "Body Stats"),
                actionTitle: String(localized: "Edit"),
                action: { Haptic.tap(); showEditor = true }
            )

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(tiles, id: \.self) { id in
                    tileView(for: id)
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            DataWallEditor()
                .presentationDetents([.medium, .large])
        }
        .onAppear {
            if initialShowEditor && !demoEditorOpened {
                demoEditorOpened = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    showEditor = true
                }
            }
        }
    }

    @ViewBuilder
    private func tileView(for id: String) -> some View {
        switch id {
        case "weight":
            Button {
                Haptic.tap()
                onWeight()
            } label: {
                WeightTile()
            }
            .buttonStyle(PressScale())
        case "volume":
            Button {
                Haptic.tap()
                if let onProgress {
                    onProgress()
                } else {
                    onOpen(.progress)
                }
            } label: {
                VolumeTile()
            }
            .buttonStyle(PressScale())
        case "pr":
            Button {
                Haptic.tap()
                onOpen(.prList)
            } label: {
                PRTile()
            }
            .buttonStyle(PressScale())
        case "diet":
            DietHomeTile(
                onOpenDiet: {
                    DietView.pendingAutoOpenAdd = false
                    onOpen(.diet)
                },
                onCamera: {
                    DietView.pendingAutoOpenAdd = true
                    onOpen(.diet)
                }
            )
        case "supplements":
            SupplementHomeTile {
                onOpen(.supplements)
            }
        case "sleep":
            Button {
                Haptic.tap()
                if Health.shared.connected {
                    onOpen(.sleep)
                } else {
                    Task { _ = await Health.shared.connect() }
                }
            } label: {
                SleepTile()
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("sleepHomeTile")
        case "steps":
            Button {
                Haptic.tap()
                if Health.shared.connected {
                    onOpen(.steps)
                } else {
                    Task { _ = await Health.shared.connect() }
                }
            } label: {
                StepsTile()
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("stepsHomeTile")
        default:
            Button {
                Haptic.tap()
                onOpen(.streak)
            } label: {
                StreakTile()
            }
            .buttonStyle(PressScale())
        }
    }
}

// 迷你图组件：7 天折线（体重）与 7 根迷你柱（本周组数 / 纪录走势）
struct MiniSparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let pts = normalizedPoints(in: size)
            guard pts.count >= 2 else {
                if let only = pts.first {
                    let dot = CGRect(x: only.x - 3, y: only.y - 3, width: 6, height: 6)
                    ctx.fill(Path(ellipseIn: dot), with: .color(color))
                }
                return
            }
            var path = Path()
            path.move(to: pts[0])
            for p in pts.dropFirst() {
                path.addLine(to: p)
            }
            ctx.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )
            if let last = pts.last {
                let dot = CGRect(x: last.x - 3.2, y: last.y - 3.2, width: 6.4, height: 6.4)
                ctx.fill(Path(ellipseIn: dot), with: .color(color))
            }
        }
        .frame(width: 58, height: 24)
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else { return [] }
        let pad: CGFloat = 4
        let w = max(1, size.width - pad * 2)
        let h = max(1, size.height - pad * 2)
        let minV = values.min() ?? 0
        let maxV = values.max() ?? 0
        let span = max(0.001, maxV - minV)
        if values.count == 1 {
            return [CGPoint(x: size.width - pad, y: size.height / 2)]
        }
        return values.enumerated().map { idx, v in
            let x = pad + w * CGFloat(idx) / CGFloat(values.count - 1)
            let norm = (maxV - minV) < 0.001 ? 0.5 : CGFloat((v - minV) / span)
            let y = pad + h * (1 - norm)
            return CGPoint(x: x, y: y)
        }
    }
}

struct MiniBarSpark: View {
    let values: [Double]
    let color: Color

    var body: some View {
        let maxV = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { idx, v in
                let isLast = idx == values.count - 1
                let ratio = v > 0 ? max(0.22, min(1.0, v / maxV)) : 0.14
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isLast && v > 0 ? color : color.opacity(v > 0 ? 0.34 : 0.14))
                    .frame(width: 5, height: max(4, 24 * ratio))
            }
        }
        .frame(height: 24, alignment: .bottom)
    }
}

// 首页数据卡统一外壳（PR2 新配色：白天淡色底 / 夜间 #1C1C1E 深灰，顶部彩色小图标 + 右上状态小点）
struct Tile<Content: View>: View {
    let title: String
    var icon: String = ""
    var tint: Color = .primary
    var surfaceKind: TileColor.SurfaceKind? = nil
    var statusText: String? = nil
    var statusColor: Color? = nil
    var trailingAccessory: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        let fill: Color? = (FeatureFlags.newPalette ? surfaceKind.map { TileColor.surface($0) } : nil)
        GlassCard(cornerRadius: 24, padding: 14, surfaceFill: fill) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    if FeatureFlags.newPalette, !icon.isEmpty {
                        Image(systemName: icon)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    if let trailingAccessory {
                        trailingAccessory
                    } else if FeatureFlags.newPalette, let statusText, !statusText.isEmpty {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusColor ?? tint)
                                .frame(width: 6, height: 6)
                            Text(statusText)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                content
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
        }
    }
}

// 1. 体重 → WeightView（体重始终固定按 kg 显示，不随训练重量 kg/lb 切换）
struct WeightTile: View {
    @EnvironmentObject var store: Store

    static let unitText = "kg"

    static func formattedKg(_ kg: Double) -> String {
        WU.displayText(kg, inLb: false)
    }

    static func deltaLabel(lastKg: Double, firstKg: Double, isChinese: Bool = AppLang.isChinese) -> String {
        let d = ((WU.display(lastKg, inLb: false) - WU.display(firstKg, inLb: false)) * 10).rounded() / 10
        let sign = d > 0 ? "+" : (d < 0 ? "−" : "")
        let deltaStr = "\(sign)\(fmtNum(abs(d)))"
        return isChinese ? "30 天 \(deltaStr)" : "30d \(deltaStr)"
    }

    private func recentStatus(_ rows: [WeightRow]) -> String? {
        guard rows.count >= 2, let last = rows.last else { return nil }
        let prev = rows[rows.count - 2]
        let diff = last.kg - prev.kg
        if diff <= -0.1 { return AppLang.isChinese ? "下降中" : "Falling" }
        if diff >= 0.1 { return AppLang.isChinese ? "上升中" : "Rising" }
        return AppLang.isChinese ? "稳定" : "Steady"
    }

    var body: some View {
        let rows = store.weights.sorted { $0.date < $1.date }
        let sparkValues = rows.suffix(7).map(\.kg)

        Tile(
            title: String(localized: "Body Weight"),
            icon: "scalemass.fill",
            tint: TileColor.weight,
            surfaceKind: .weight,
            statusText: recentStatus(rows),
            statusColor: TileColor.weight
        ) {
            if let last = rows.last {
                HStack(alignment: .bottom, spacing: 4) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(Self.formattedKg(last.kg))
                                .font(.system(size: 28, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            Text(verbatim: Self.unitText)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TileColor.weight)
                        }

                        if rows.count > 1 {
                            let prev = rows[rows.count - 2]
                            let d = ((last.kg - prev.kg) * 10).rounded() / 10
                            let sign = d > 0 ? "+" : (d < 0 ? "−" : "")
                            Text(AppLang.isChinese ? "比上次 \(sign)\(fmtNum(abs(d)))" : "vs prev \(sign)\(fmtNum(abs(d)))")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text(Day.label(last.date))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 2)
                    if sparkValues.count >= 2 {
                        MiniSparkline(values: sparkValues, color: TileColor.weight)
                    }
                }
            } else {
                Text("—")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.tertiary)
                Text("Tap to log weight")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// 2. 本周组数 → ProgressPage
struct VolumeTile: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let cal = Calendar(identifier: .iso8601)
        let start = cal.dateInterval(of: .weekOfYear, for: Day.nowDate)?.start ?? Day.nowDate
        let mon = Day.str(start), lastMon = Day.add(mon, -7)
        let elapsed = max(0, Day.between(mon, Day.today))
        let thisWeek = store.workouts.filter { $0.date >= mon && $0.date <= Day.today }.reduce(0) { $0 + $1.setCount }
        let prevWeek = store.workouts.filter { $0.date >= lastMon && $0.date <= Day.add(lastMon, elapsed) }.reduce(0) { $0 + $1.setCount }
        let diff = thisWeek - prevWeek
        let isGoalMet = thisWeek > 0 && (prevWeek == 0 ? thisWeek >= 12 : thisWeek >= prevWeek)
        let status = thisWeek > 0
            ? (isGoalMet ? (AppLang.isChinese ? "达标" : "On Track") : (AppLang.isChinese ? "进行中" : "Active"))
            : nil
        let daily7: [Double] = (-6...0).map { offset in
            let day = Day.add(Day.today, offset)
            return Double(store.workouts.filter { $0.date == day }.reduce(0) { $0 + $1.setCount })
        }

        Tile(
            title: String(localized: "Weekly Sets"),
            icon: "bolt.fill",
            tint: TileColor.volume,
            surfaceKind: .volume,
            statusText: status,
            statusColor: isGoalMet ? TileColor.weight : TileColor.volume
        ) {
            HStack(alignment: .bottom, spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(thisWeek)")
                            .font(.system(size: 28, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .contentTransition(.numericText())
                        Text("sets")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(TileColor.volume)
                    }

                    if prevWeek > 0 || thisWeek > 0 {
                        let deltaStr = diff >= 0 ? "+\(diff)" : "−\(abs(diff))"
                        Text(AppLang.isChinese ? "比上周 \(deltaStr)" : "vs last wk \(deltaStr)")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Last 7d: \(store.sets7) sets")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 2)
                MiniBarSpark(values: daily7, color: TileColor.volume)
            }
        }
    }
}

// 3. 个人纪录数据计算与卡片 → PRListView
struct PRRecord: Identifiable, Hashable {
    var id: String { "\(name)-\(date)-\(kg)" }
    let name: String
    let kg: Double
    let reps: Double
    let date: String
    let gain: Double

    static func latestPerExercise(in workouts: [Workout]) -> [PRRecord] {
        var best: [String: PRRecord] = [:]
        for w in workouts.sorted(by: { $0.date < $1.date }) {
            for x in w.exercises where !x.isCardio {
                for s in x.sets where s.weight > 0 {
                    if let old = best[x.name] {
                        if s.weight > old.kg + 0.001 || (abs(s.weight - old.kg) <= 0.001 && s.reps > old.reps) {
                            best[x.name] = PRRecord(name: x.name, kg: s.weight, reps: s.reps, date: w.date, gain: max(0, s.weight - old.kg))
                        }
                    } else {
                        best[x.name] = PRRecord(name: x.name, kg: s.weight, reps: s.reps, date: w.date, gain: 0)
                    }
                }
            }
        }
        return best.values.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.kg > $1.kg
        }
    }
}

struct PRTile: View {
    @EnvironmentObject var store: Store
    @AppStorage("prPinned") private var pinned = ""

    private var current: PRRecord? {
        let records = PRRecord.latestPerExercise(in: store.workouts)
        if !pinned.isEmpty, let found = records.first(where: { $0.name == pinned }) {
            return found
        }
        return records.first
    }

    static func subtitle(for record: PRRecord, today: String = Day.today, isChinese: Bool = AppLang.isChinese) -> String {
        let exName = DataVocab.exercise(record.name)
        let daysAgo = max(0, Day.between(record.date, today))
        if daysAgo <= 7 {
            return isChinese ? "\(exName) · 新纪录" : "\(exName) · New PR"
        } else {
            return isChinese ? "\(exName) · \(daysAgo) 天前" : "\(exName) · \(daysAgo)d ago"
        }
    }

    private func progressionBars(for exerciseName: String) -> [Double] {
        var bests: [Double] = []
        for w in store.workouts.sorted(by: { $0.date < $1.date }) {
            let maxW = w.exercises
                .filter { $0.name == exerciseName && !$0.isCardio }
                .flatMap(\.sets)
                .map(\.weight)
                .max() ?? 0
            if maxW > 0 { bests.append(maxW) }
        }
        let tail = Array(bests.suffix(7))
        if tail.count >= 2 { return tail }
        return tail.isEmpty ? [] : [tail[0] * 0.85, tail[0] * 0.9, tail[0] * 0.94, tail[0]]
    }

    var body: some View {
        let p = current
        let isRecentPR = p.map { max(0, Day.between($0.date, Day.today)) <= 7 } ?? false
        let status: String? = p.map { _ in
            isRecentPR ? (AppLang.isChinese ? "新纪录" : "New PR") : (AppLang.isChinese ? "最佳" : "Best")
        }

        Tile(
            title: String(localized: "Personal Record"),
            icon: "star.fill",
            tint: TileColor.pr,
            surfaceKind: .pr,
            statusText: status,
            statusColor: TileColor.pr
        ) {
            if let p {
                let exLb = WU.lb(for: p.name)
                let bars = progressionBars(for: p.name)
                HStack(alignment: .bottom, spacing: 4) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(WU.displayText(p.kg, inLb: exLb))
                                .font(.system(size: 28, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            Text(WU.symbol(for: p.name))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(TileColor.pr)
                        }
                        Text(DataVocab.exercise(p.name))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if !bars.isEmpty {
                        MiniBarSpark(values: bars, color: TileColor.pr)
                    }
                }
            } else {
                Text("—")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.tertiary)
                Text("Log more lifts to unlock")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// 个人纪录列表页：动作、重量、日期，按日期倒序（可置顶首页显示项）
struct PRListView: View {
    @EnvironmentObject var store: Store
    @AppStorage("prPinned") private var pinned = ""

    var body: some View {
        let rows = PRRecord.latestPerExercise(in: store.workouts)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if rows.isEmpty {
                    GlassCard(cornerRadius: 28, padding: 24, alignment: .center) {
                        VStack(spacing: 8) {
                            Image(systemName: "star")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("No PRs Yet")
                                .font(.system(size: 17, weight: .semibold))
                            Text("Log a few workouts to see your latest PRs")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.name) { idx, r in
                                if idx > 0 {
                                    GlassDivider().padding(.vertical, 12)
                                }
                                Button {
                                    Haptic.tap()
                                    pinned = (pinned == r.name) ? "" : r.name
                                } label: {
                                    HStack(alignment: .center, spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(DataVocab.exercise(r.name))
                                                    .font(.system(size: 17, weight: .medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                if pinned == r.name {
                                                    Image(systemName: "pin.fill")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(Theme.accent)
                                                }
                                            }
                                            Text(Day.fullDate(r.date))
                                                .font(.system(size: 13))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                                            let exLb = WU.lb(for: r.name)
                                            let exUnit = WU.symbol(for: r.name)
                                            Text(WU.displayText(r.kg, inLb: exLb))
                                                .font(.system(size: 22, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(.primary)
                                            Text(exUnit + (r.reps > 0 ? " × \(fmtNum(r.reps))" : ""))
                                                .font(.system(size: 13))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(PageBackground())
        .navigationTitle("Personal Records")
        .navigationBarTitleDisplayMode(.large)
        .fullSwipeBack()
        .trackPerfPage("个人纪录")
    }
}

// 4. 坚持卡（未开启补剂或尚未添加任何补剂时显示）
struct StreakTile: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Tile(
            title: String(localized: "Streak"),
            icon: "flame.fill",
            tint: TileColor.streak,
            surfaceKind: .streak,
            statusText: store.streak > 0 ? (AppLang.isChinese ? "连续中" : "Active") : nil,
            statusColor: TileColor.streak
        ) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(store.streak)")
                    .font(.system(size: 28, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                Text(AppLang.isChinese ? "天" : "days")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(TileColor.streak)
            }
            Text("\(store.weekCount) days this week")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct StreakDetailView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                GlassCard(cornerRadius: 28, padding: 0) {
                    ActivityCard()
                }
            }
            .padding(16)
        }
        .background(PageBackground())
        .navigationTitle("Streak")
        .navigationBarTitleDisplayMode(.inline)
        .fullSwipeBack()
        .trackPerfPage("坚持详情")
    }
}

struct ProgressDetailDestination: View {
    @State private var part = "胸"

    var body: some View {
        VStack(spacing: 0) {
            PartSegmentPicker(selection: $part)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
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
        }
        .background(PageBackground())
        .navigationTitle("Progress")
        .navigationBarTitleDisplayMode(.inline)
        .fullSwipeBack(enabled: part == Parts.strength.first)
        .trackPerfPage("进步详情")
    }
}

// MARK: - 肌肉分布图：人体正面 + 背面，近 14 天组数越多颜色越深（字号 ≥12，唯一强调色）
struct MuscleMapCard: View {
    @EnvironmentObject var store: Store
    @State private var range = 14

    private var sets: [String: Int] {
        var out: [String: Int] = [:]
        for w in store.workouts where Day.between(w.date, Day.today) < range {
            for x in w.exercises where !x.isCardio {
                let p = Parts.of(x.name) ?? w.parts.first { $0 != "有氧" } ?? ""
                out[p, default: 0] += x.sets.count
            }
        }
        return out
    }

    var body: some View {
        let s = sets
        let top = max(s.values.max() ?? 0, 1)
        let level: (String) -> Double = { p in Double(s[p] ?? 0) / Double(top) }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Muscle Distribution", systemImage: "figure.strengthtraining.traditional")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $range.animation(.snappy)) {
                    Text("2W").tag(14); Text("1M").tag(30)
                }
                .pickerStyle(.segmented).frame(width: 120)
            }
            HStack(alignment: .center, spacing: 6) {
                VStack(spacing: 4) {
                    BodyFigure(back: false, level: level).frame(width: 78, height: 156)
                    Text("Front View").font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.secondary)
                }
                VStack(spacing: 4) {
                    BodyFigure(back: true, level: level).frame(width: 78, height: 156)
                    Text("Back View").font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Parts.strength, id: \.self) { p in
                        let n = s[p] ?? 0
                        let isTop = n > 0 && n == (s.values.max() ?? -1)
                        HStack(spacing: 6) {
                            Text(DataVocab.part(p)).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75).frame(width: 58, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(Color.primary.opacity(0.08))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(isTop ? Theme.accent : Theme.accent.opacity(0.45))
                                            .frame(width: max(n > 0 ? 6 : 0, g.size.width * Double(n) / Double(top)))
                                    }
                            }
                            .frame(height: 8)
                            Text("\(n)").font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 26, alignment: .trailing)
                        }
                    }
                    Text(tip(s)).font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 2)
                }
                .padding(.leading, 6)
            }
        }
        .card()
    }

    private func tip(_ s: [String: Int]) -> String {
        let total = s.values.reduce(0, +)
        if total == 0 { return String(localized: "No strength training in this period") }
        let most = Parts.strength.max { (s[$0] ?? 0) < (s[$1] ?? 0) } ?? ""
        let least = Parts.strength.min { (s[$0] ?? 0) < (s[$1] ?? 0) } ?? ""
        let mostName = DataVocab.part(most), leastName = DataVocab.part(least)
        if (s[least] ?? 0) == 0 { return String(localized: "Most: \(mostName) · None: \(leastName)") }
        return String(localized: "Most: \(mostName) · Least: \(leastName)")
    }
}

struct BodyFigure: View {
    let back: Bool
    let level: (String) -> Double

    static let front: [(String?, String)] = [
        (nil, "M 50,3 C 55,3 58,7 58,13 C 58,19 55,23 50,23 C 45,23 42,19 42,13 C 42,7 45,3 50,3 Z"),
        (nil, "M 20,72 C 23,72 26,73 27,75 C 25,82 22,90 19,97 C 17,98 15,98 14,97 C 15,88 17,80 20,72 Z"),
        (nil, "M 80,72 C 77,72 74,73 73,75 C 75,82 78,90 81,97 C 83,98 85,98 86,97 C 85,88 83,80 80,72 Z"),
        (nil, "M 37,186 C 40,185 43,185 45,186 L 46,192 C 42,193 38,193 35,192 Z"),
        (nil, "M 63,186 C 60,185 57,185 55,186 L 54,192 C 58,193 62,193 65,192 Z"),
        (nil, "M 46,23 L 54,23 L 56,31 L 44,31 Z"),
        ("肩", "M 37,31 C 29,29 21,33 20,41 C 19,46 20,50 22,53 C 25,46 30,41 38,37 Z"),
        ("肩", "M 63,31 C 71,29 79,33 80,41 C 81,46 80,50 78,53 C 75,46 70,41 62,37 Z"),
        ("胸", "M 49,34 C 44,33 40,35 38,38 C 34,42 33,48 34,53 C 38,57 44,57 49,55 Z"),
        ("胸", "M 51,34 C 56,33 60,35 62,38 C 66,42 67,48 66,53 C 62,57 56,57 51,55 Z"),
        ("手臂", "M 21,55 C 23,51 27,49 31,51 C 32,58 30,65 27,70 C 24,71 22,70 21,68 C 20,63 20,59 21,55 Z"),
        ("手臂", "M 79,55 C 77,51 73,49 69,51 C 68,58 70,65 73,70 C 76,71 78,70 79,68 C 80,63 80,59 79,55 Z"),
        ("腹肌", "M 34,57 C 36,58 38,60 39,62 L 40,86 C 37,84 35,80 35,76 C 34,70 34,63 34,57 Z"),
        ("腹肌", "M 66,57 C 64,58 62,60 61,62 L 60,86 C 63,84 65,80 65,76 C 66,70 66,63 66,57 Z"),
        ("腹肌", "M 41,58 C 44,58 47,58 49,58 L 49,66 L 41,66 Z"),
        ("腹肌", "M 59,58 C 56,58 53,58 51,58 L 51,66 L 59,66 Z"),
        ("腹肌", "M 41,68 L 49,68 L 49,76 L 41,76 Z"),
        ("腹肌", "M 59,68 L 51,68 L 51,76 L 59,76 Z"),
        ("腹肌", "M 41,78 L 49,78 L 49,90 C 46,89 43,87 41,85 Z"),
        ("腹肌", "M 59,78 L 51,78 L 51,90 C 54,89 57,87 59,85 Z"),
        ("腿", "M 35,92 C 40,93 46,97 48,103 C 49,113 48,125 46,135 C 44,140 41,142 38,141 C 35,135 33,125 33,113 C 33,105 33,98 35,92 Z"),
        ("腿", "M 65,92 C 60,93 54,97 52,103 C 51,113 52,125 54,135 C 56,140 59,142 62,141 C 65,135 67,125 67,113 C 67,105 67,98 65,92 Z"),
        ("腿", "M 36,148 C 39,146 43,146 45,148 C 46,158 45,170 44,180 C 42,184 39,184 38,181 C 36,170 35,158 36,148 Z"),
        ("腿", "M 64,148 C 61,146 57,146 55,148 C 54,158 55,170 56,180 C 58,184 61,184 62,181 C 64,170 65,158 64,148 Z"),
    ]
    static let backSide: [(String?, String)] = [
        (nil, "M 50,3 C 55,3 58,7 58,13 C 58,19 55,23 50,23 C 45,23 42,19 42,13 C 42,7 45,3 50,3 Z"),
        (nil, "M 20,72 C 23,72 26,73 27,75 C 25,82 22,90 19,97 C 17,98 15,98 14,97 C 15,88 17,80 20,72 Z"),
        (nil, "M 80,72 C 77,72 74,73 73,75 C 75,82 78,90 81,97 C 83,98 85,98 86,97 C 85,88 83,80 80,72 Z"),
        (nil, "M 37,186 C 40,185 43,185 45,186 L 46,192 C 42,193 38,193 35,192 Z"),
        (nil, "M 63,186 C 60,185 57,185 55,186 L 54,192 C 58,193 62,193 65,192 Z"),
        ("背", "M 50,24 C 47,28 42,31 37,33 C 42,36 47,42 50,50 C 53,42 58,36 63,33 C 58,31 53,28 50,24 Z"),
        ("肩", "M 36,34 C 28,32 21,35 20,43 C 19,47 20,51 22,53 C 25,46 30,41 36,38 Z"),
        ("肩", "M 64,34 C 72,32 79,35 80,43 C 81,47 80,51 78,53 C 75,46 70,41 64,38 Z"),
        ("背", "M 48,51 C 44,45 39,40 35,40 C 32,46 32,56 34,64 C 38,72 43,78 48,82 Z"),
        ("背", "M 52,51 C 56,45 61,40 65,40 C 68,46 68,56 66,64 C 62,72 57,78 52,82 Z"),
        ("手臂", "M 21,55 C 23,51 27,49 31,51 C 32,58 30,65 27,70 C 24,71 22,70 21,68 C 20,63 20,59 21,55 Z"),
        ("手臂", "M 79,55 C 77,51 73,49 69,51 C 68,58 70,65 73,70 C 76,71 78,70 79,68 C 80,63 80,59 79,55 Z"),
        (nil, "M 49,84 C 45,83 41,81 38,79 L 38,86 C 42,88 46,88 49,88 Z"),
        (nil, "M 51,84 C 55,83 59,81 62,79 L 62,86 C 58,88 54,88 51,88 Z"),
        ("腿", "M 49,90 C 43,88 37,89 34,93 C 32,99 33,105 37,108 C 42,110 46,109 49,106 Z"),
        ("腿", "M 51,90 C 57,88 63,89 66,93 C 68,99 67,105 63,108 C 58,110 54,109 51,106 Z"),
        ("腿", "M 35,111 C 40,112 45,112 48,111 C 48,121 47,131 45,140 C 43,144 39,144 37,141 C 35,132 34,121 35,111 Z"),
        ("腿", "M 65,111 C 60,112 55,112 52,111 C 52,121 53,131 55,140 C 57,144 61,144 63,141 C 65,132 66,121 65,111 Z"),
        ("腿", "M 36,148 C 39,145 43,145 45,148 C 47,156 46,166 44,176 C 42,181 39,181 37,177 C 35,168 34,157 36,148 Z"),
        ("腿", "M 64,148 C 61,145 57,145 55,148 C 53,156 54,166 56,176 C 58,181 61,181 63,177 C 65,168 66,157 64,148 Z"),
    ]

    // SVG 字符串只解析一次（以前每次重绘都要把 50 多条路径重新拆字符串）
    static let frontUnit: [(String?, Path)] = front.map { ($0.0, path($0.1, sx: 1, sy: 1)) }
    static let backUnit: [(String?, Path)] = backSide.map { ($0.0, path($0.1, sx: 1, sy: 1)) }

    static func path(_ d: String, sx: CGFloat, sy: CGFloat) -> Path {
        var p = Path(); var nums: [CGPoint] = []; var cmd = ""
        func flush() {
            switch cmd {
            case "M": if let a = nums.first { p.move(to: a) }
            case "L": nums.forEach { p.addLine(to: $0) }
            case "C": stride(from: 0, to: nums.count - 2, by: 3).forEach { i in p.addCurve(to: nums[i + 2], control1: nums[i], control2: nums[i + 1]) }
            default: break
            }
            nums = []
        }
        for t in d.split(separator: " ") {
            if t.first?.isLetter == true {
                flush(); cmd = String(t)
                if cmd == "Z" { p.closeSubpath() }
            } else {
                let xy = t.split(separator: ",").compactMap { Double($0) }
                if xy.count == 2 { nums.append(CGPoint(x: xy[0] * sx, y: xy[1] * sy)) }
            }
        }
        flush()
        return p
    }

    var body: some View {
        Canvas { g, size in
            let t = CGAffineTransform(scaleX: size.width / 100, y: size.height / 200)
            for (part, unit) in back ? Self.backUnit : Self.frontUnit {
                let path = unit.applying(t)
                if let p = part {
                    let v = level(p)
                    g.fill(path, with: .color(Color.gray.opacity(0.18)))
                    if v > 0 { g.fill(path, with: .color(Theme.accent.opacity(0.22 + 0.78 * v))) }
                } else {
                    g.fill(path, with: .color(Color.primary.opacity(0.08)))
                }
            }
        }
    }
}
