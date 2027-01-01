import SwiftUI

// 首页「练之前」的几块：今天的动作（大图卡）、肌肉恢复、最近纪录、这个月

// MARK: - 今天的动作

/// 一张动作卡上的两行字：今天做多重、比上次多多少
struct HomePlanTarget: Equatable {
    let text: String
    let delta: String?

    /// 模板里写了重量就用模板的，和上次最重那组比；没写就显示上次做的；都没有就只写组数次数
    static func make(
        _ x: PrepEx,
        previous: [SetRow]?,
        inLb: Bool? = nil,
        unit: String? = nil,
        isChinese: Bool = AppLang.isChinese
    ) -> HomePlanTarget {
        guard !x.cardio, !TimedExercise.isTimed(x.name) else {
            return HomePlanTarget(text: Cycle.planDetail(x, isChinese: isChinese), delta: nil)
        }
        let lb = inLb ?? WU.lb(for: x.name)
        let unit = unit ?? WU.symbol(for: x.name)
        let last = heaviest(previous ?? [])
        if let plan = heaviest(x.setRows) {
            let reps = plan.r.isEmpty ? (x.setRows.first { !$0.r.isEmpty }?.r ?? x.reps) : plan.r
            var delta: String? = nil
            if let last, plan.weight > last.weight + 0.001 {
                delta = "+\(WU.deltaText(plan.weight - last.weight, inLb: lb)) \(unit)"
            }
            return HomePlanTarget(text: line(plan.weight, reps, lb: lb, unit: unit), delta: delta)
        }
        if let last {
            let l = line(last.weight, last.r, lb: lb, unit: unit)
            return HomePlanTarget(text: isChinese ? "上次 \(l)" : "Last \(l)", delta: nil)
        }
        return HomePlanTarget(text: Cycle.planDetail(x, isChinese: isChinese), delta: nil)
    }

    private static func heaviest(_ rows: [SetRow]) -> SetRow? {
        rows.filter { $0.weight > 0 }.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }

    private static func line(_ kg: Double, _ reps: String, lb: Bool, unit: String) -> String {
        let w = "\(WU.displayText(kg, inLb: lb)) \(unit)"
        return reps.isEmpty ? w : "\(w) × \(reps)"
    }
}

/// 横着滑的大图动作卡，点哪张都进开始训练页
struct HomePlanStrip: View {
    struct Item: Identifiable, Equatable {
        let id: Int
        let name: String
        let target: HomePlanTarget
    }

    @Environment(\.colorScheme) private var scheme
    let items: [Item]
    let onOpen: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(items) { item in
                    Button {
                        Haptic.tap()
                        onOpen()
                    } label: {
                        card(item)
                    }
                    .buttonStyle(PressScale())
                }
            }
            .frame(height: 166)
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollClipDisabled()
        .padding(.horizontal, -16)
        .accessibilityIdentifier("homePlanCard")
    }

    private func card(_ item: Item) -> some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let veil = dark ? Color(hex: 0x100810) : Color(hex: 0xFFFCFE)
        return ZStack(alignment: .bottomLeading) {
            ExerciseCutout(name: item.name, size: 176)
                .offset(x: 14, y: -17)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            LinearGradient(
                stops: [
                    .init(color: veil.opacity(0), location: 0.44),
                    .init(color: veil.opacity(dark ? 0.90 : 0.96), location: 0.82),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: DataVocab.exercise(item.name))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                HStack(spacing: 8) {
                    Text(verbatim: item.target.text)
                        .foregroundStyle(.secondary)
                    if let d = item.target.delta {
                        Text(verbatim: d)
                            .fontWeight(.semibold)
                            .foregroundStyle(ProgressColor.up)
                    }
                }
                .font(.system(size: 14))
                .monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 15)
            .padding(.bottom, 13)
        }
        .frame(width: 236, height: 166)
        .clipShape(shape)
        .richCardSurface(in: shape, fill: AnyShapeStyle(ExerciseArtLib.background(dark: dark)))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

/// 动作图放进卡片里：四周淡掉，看不出方框；没有图的动作什么都不画
struct ExerciseCutout: View {
    let name: String
    let size: CGFloat

    static func exists(_ name: String) -> Bool {
        CustomExerciseStore.poster(for: name) != nil || ExerciseArtLib.item(for: name) != nil
    }

    var body: some View {
        if Self.exists(name) {
            ExercisePoster(name: name)
                .frame(width: size, height: size)
                .mask {
                    RadialGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.80),
                            .init(color: .clear, location: 1),
                        ],
                        center: .center, startRadius: 0, endRadius: size * 0.54
                    )
                }
                .accessibilityHidden(true)
        }
    }
}

// MARK: - 肌肉恢复

/// 每个部位几天没练、还有多「红」（1 = 刚练过，0 = 完全歇过来了）
struct MuscleRecovery: Equatable {
    struct Row: Equatable, Identifiable {
        let parts: [String]
        let days: Int?
        var id: String { parts.joined() }
        var level: Double { MuscleRecovery.level(days: days) }
    }

    static let groups: [[String]] = [["胸"], ["背"], ["腿"], ["肩", "手臂"]]

    /// 图上按每个部位各算各的
    let levels: [String: Double]
    /// 右边四行；肩和手臂合成一行，取最近练的那个
    let rows: [Row]

    init(lastTrained: [String: String], today: String) {
        let days = lastTrained.mapValues { max(0, Day.between($0, today)) }
        levels = Dictionary(uniqueKeysWithValues: Parts.strength.map { ($0, Self.level(days: days[$0])) })
        rows = Self.groups.map { g in Row(parts: g, days: g.compactMap { days[$0] }.min()) }
    }

    var hasData: Bool { rows.contains { $0.days != nil } }

    static func level(days: Int?) -> Double {
        guard let days else { return 0 }
        switch days {
        case ...1: return 1
        case 2: return 0.75
        case 3: return 0.5
        case 4: return 0.35
        case 5: return 0.2
        case 6: return 0.1
        case 7: return 0.05
        default: return 0
        }
    }

    /// 底下那句话：今天要练的部位歇够没有
    func note(for parts: [String], isChinese zh: Bool = AppLang.isChinese) -> String {
        let base = zh ? "越红练得越近。" : "Redder means trained more recently."
        let mine = rows.filter { r in r.parts.contains { parts.contains($0) } && r.days != nil }
        guard !mine.isEmpty else { return base }
        let tired = mine.filter { ($0.days ?? 99) <= 1 }
        if !tired.isEmpty {
            let n = Self.name(tired, zh: zh)
            return base + (zh ? "\(n)刚练过，今天轻一点。" : " \(n) just worked, go lighter.")
        }
        guard mine.allSatisfy({ ($0.days ?? 0) >= 3 }) else { return base }
        let n = Self.name(mine, zh: zh)
        return base + (zh ? "\(n)歇够了，正好今天练。" : " \(n) rested and ready.")
    }

    static func name(_ row: Row, zh: Bool = AppLang.isChinese) -> String {
        if row.parts == ["肩", "手臂"] { return zh ? "肩臂" : "Arms" }
        return zh ? row.parts.joined() : row.parts.map { Parts.englishName($0) }.joined(separator: " + ")
    }

    private static func name(_ rows: [Row], zh: Bool) -> String {
        rows.map { name($0, zh: zh) }.joined(separator: zh ? "和" : " and ")
    }
}

struct MuscleRecoveryCard: View {
    @EnvironmentObject private var store: Store
    /// 今天要练的部位
    let todayParts: [String]
    let onOpen: () -> Void

    var body: some View {
        let r = MuscleRecovery(lastTrained: store.lastTrainedByPart, today: Day.today)
        if r.hasData {
            VStack(alignment: .leading, spacing: 12) {
                HomeSectionTitle(title: AppLang.isChinese ? "肌肉恢复" : "Muscle Recovery", action: onOpen)
                Button {
                    Haptic.tap()
                    onOpen()
                } label: {
                    card(r)
                }
                .buttonStyle(PressScale())
            }
            .accessibilityIdentifier("homeRecoveryCard")
        }
    }

    private func card(_ r: MuscleRecovery) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                FlowingBodyFigure(back: false, levels: r.levels).frame(width: 80, height: 160)
                FlowingBodyFigure(back: true, levels: r.levels).frame(width: 80, height: 160)
                VStack(spacing: 0) {
                    ForEach(r.rows) { row($0) }
                }
                .padding(.leading, 16)
            }
            Text(verbatim: r.note(for: todayParts))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topLeading) {
            RadialGradient(colors: [Theme.accent.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 112)
                .frame(width: 230, height: 224)
                .offset(x: -20, y: -10)
        }
        .clipShape(shape)
        .richCardSurface(in: shape)
        .contentShape(shape)
    }

    private func row(_ r: MuscleRecovery.Row) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: MuscleRecovery.name(r))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: AppLang.isChinese ? 34 : 44, alignment: .leading)
            GeometryReader { g in
                Capsule().fill(Color.primary.opacity(0.08))
                    .overlay(alignment: .leading) {
                        if r.level > 0 {
                            Capsule()
                                .fill(LinearGradient(colors: [FlowPalette.warm, Theme.accent], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, g.size.width * r.level))
                        }
                    }
            }
            .frame(height: 6)
            Text(verbatim: r.days == nil ? "–" : dayText(r.days ?? 0))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(height: 34)
        .accessibilityElement(children: .combine)
    }

    private func dayText(_ n: Int) -> String {
        if n == 0 { return String(localized: "Today") }
        if n == 1 { return String(localized: "Yesterday") }
        return AppLang.isChinese ? "\(n) 天前" : "\(n)d ago"
    }
}

enum FlowPalette {
    /// 流动里偏暖的那一头，跟着主题色走
    static var warm: Color {
        switch Skin.current {
        case .ins: return Color(hex: 0xFF8A5C)
        case .x: return Color(hex: 0x7CC8F8)
        default: return (Skin.current.colors.first ?? Theme.accent).blended(with: Theme.accent, 0.2)
        }
    }
    static var deep: Color { Theme.accent.blended(with: .black, 0.16) }
}

/// 人体图：没练的是灰的，练过的地方颜色慢慢往上流。
/// 减弱动态效果、省电模式、滑出屏幕时停住不动。
struct FlowingBodyFigure: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let back: Bool
    let levels: [String: Double]
    @State private var onScreen = true

    /// 每个部位的几块合成一条路径，画一次就行
    private static func merged(_ unit: [(String?, Path)]) -> [(part: String?, path: Path)] {
        var order: [String?] = []
        var out: [String?: Path] = [:]
        for (part, path) in unit {
            if out[part] == nil { order.append(part) }
            var p = out[part] ?? Path()
            p.addPath(path)
            out[part] = p
        }
        return order.compactMap { k in out[k].map { (part: k, path: $0) } }
    }
    private static let front = merged(BodyFigure.frontUnit)
    private static let rear = merged(BodyFigure.backUnit)

    var body: some View {
        let still = reduceMotion || Motion.calm || !onScreen
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: still)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            Canvas { g, size in draw(g, size, t) }
        }
        .modifier(OnScreenTracker(onScreen: $onScreen))
        .accessibilityHidden(true)
    }

    private func draw(_ g: GraphicsContext, _ size: CGSize, _ t: Double) {
        let fit = CGAffineTransform(scaleX: size.width / 100, y: size.height / 200)
        let accent = Theme.accent, warm = FlowPalette.warm, deep = FlowPalette.deep
        for item in back ? Self.rear : Self.front {
            let path = item.path.applying(fit)
            g.fill(path, with: .color(Color.gray.opacity(item.part == nil ? 0.14 : 0.18)))
            guard let part = item.part, let level = levels[part], level > 0 else { continue }
            var layer = g
            layer.opacity = 0.22 + 0.78 * level
            layer.drawLayer { c in
                c.clip(to: path)
                c.fill(path, with: .color(accent))
                for i in 0..<6 {
                    let k = Double(i)
                    // 一边左右晃一边往上走，走出头顶再从脚下回来
                    let x = size.width * (0.5 + 0.42 * sin(t * (0.34 + 0.05 * k) + k * 2.1))
                    let rise = (k / 6 + t * 0.085).truncatingRemainder(dividingBy: 1)
                    let y = size.height * (1.2 - 1.4 * rise)
                    let radius = size.height * (i % 2 == 0 ? 0.22 : 0.18)
                    let color = i % 2 == 0 ? warm : deep
                    c.fill(
                        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                        with: .radialGradient(
                            Gradient(colors: [color, color.opacity(0)]),
                            center: CGPoint(x: x, y: y), startRadius: 0, endRadius: radius
                        )
                    )
                }
            }
        }
    }
}

/// 滑出屏幕就停（iOS 18 起系统能告诉我们；iOS 17 只在离开页面时停）
private struct OnScreenTracker: ViewModifier {
    @Binding var onScreen: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        } else {
            content
                .onAppear { onScreen = true }
                .onDisappear { onScreen = false }
        }
    }
}

// MARK: - 最近纪录 + 这个月

struct HomeMonthStats: Equatable {
    let dayCount: Int
    /// 这个月练过的日子（1...31）
    let trained: Set<Int>
    /// 连着几周每周都练了；这周还没练就从上周往回数
    let weeks: Int

    static func make(workoutDates: Set<String>, today: String) -> HomeMonthStats {
        let cal = Calendar(identifier: .gregorian)
        let date = Day.date(today)
        let count = cal.range(of: .day, in: .month, for: date)?.count ?? 30
        let prefix = String(today.prefix(8))
        let trained = Set(workoutDates.filter { $0.hasPrefix(prefix) && $0 <= today }.compactMap { Int($0.suffix(2)) })

        let monday = Day.add(today, -Cycle.weekdayIndex(today))
        let past = workoutDates.filter { $0 <= today }
        let active = Set(past.map { d -> Int in
            // 离这周一差几周：这周 = 0，上周 = 1
            let gap = Day.between(d, Day.add(monday, 6))
            return gap / 7
        })
        var weeks = 0
        var w = active.contains(0) ? 0 : 1
        while active.contains(w) { weeks += 1; w += 1 }
        return HomeMonthStats(dayCount: count, trained: trained, weeks: weeks)
    }
}

struct HomeRecordMonthRow: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @AppStorage("prPinned") private var pinned = ""
    let onRecord: () -> Void
    let onMonth: () -> Void

    private let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    private let height: CGFloat = 172

    var body: some View {
        let dates = Set(store.workouts.lazy.filter { !$0.exercises.isEmpty }.map(\.date))
        if !dates.isEmpty {
            HStack(spacing: 12) {
                if let r = record {
                    Button { Haptic.tap(); onRecord() } label: { recordCard(r) }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("homeRecordCard")
                }
                Button { Haptic.tap(); onMonth() } label: {
                    monthCard(HomeMonthStats.make(workoutDates: dates, today: Day.today))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("homeMonthCard")
            }
        }
    }

    private var record: PRRecord? {
        let all = PRRecord.latestPerExercise(in: store.workouts)
        return all.first { $0.name == pinned } ?? all.first
    }

    private func recordCard(_ r: PRRecord) -> some View {
        let dark = scheme == .dark
        let zh = AppLang.isChinese
        let veil = dark ? Color(hex: 0x100810) : Color(hex: 0xFFFCFE)
        let name = DataVocab.exercise(r.name)
        let label = r.name == pinned ? (zh ? "最好成绩" : "Best") : (zh ? "最近纪录" : "Latest PR")
        return ZStack(alignment: .bottomLeading) {
            ExerciseCutout(name: r.name, size: 134)
                .offset(x: 14, y: -26)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            LinearGradient(
                stops: [
                    .init(color: veil.opacity(0), location: 0.40),
                    .init(color: veil.opacity(dark ? 0.90 : 0.96), location: 0.86),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(label)\(zh ? "，" : ", ")\(name)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: WU.displayText(r.kg, inLb: WU.lb(for: r.name)))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(verbatim: WU.symbol(for: r.name))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 15)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(shape)
        .richCardSurface(in: shape, fill: AnyShapeStyle(ExerciseArtLib.background(dark: dark)))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }

    /// 银色渐变底，白天夜间都是深色字
    private func monthCard(_ m: HomeMonthStats) -> some View {
        let zh = AppLang.isChinese
        let ink = Color(hex: 0x141218)
        let metal = scheme == .dark
            ? [Color(hex: 0xF1EFF5), Color(hex: 0xC9C5D1), Color(hex: 0xA7A2B1)]
            : [Color(hex: 0xFDFDFF), Color(hex: 0xD9D7E0), Color(hex: 0xC3C0CC)]
        let green = LinearGradient(colors: [Color(hex: 0x4FD873), Color(hex: 0x25A848)], startPoint: .top, endPoint: .bottom)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: zh ? "这个月" : "This Month")
                .font(.system(size: 15, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 7) {
                ForEach(1...max(28, m.dayCount), id: \.self) { d in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(m.trained.contains(d) ? AnyShapeStyle(green) : AnyShapeStyle(ink.opacity(0.10)))
                        .frame(width: 12, height: 12)
                }
            }
            .padding(.top, 12)
            .accessibilityHidden(true)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: "\(m.trained.count)")
                    .font(.system(size: 24, weight: .bold))
                Text(verbatim: (zh ? "天" : (m.trained.count == 1 ? "day" : "days")) + (m.weeks >= 2 ? (zh ? "，" : ",") : ""))
                    .font(.system(size: 14))
                if m.weeks >= 2 {
                    Text(verbatim: zh ? "连续 \(m.weeks) 周" : "\(m.weeks) wks in a row")
                        .font(.system(size: 13))
                        .opacity(0.6)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 16)
        .padding(.top, 15)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .richCardSurface(
            in: shape,
            fill: AnyShapeStyle(LinearGradient(colors: metal, startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - X 大卡左上角的状态分

extension Readiness {
    /// 身体页和首页用同一套算法，两边的分数才对得上
    @MainActor
    static func current(store: Store, health: Health, baseline: RecoveryBaselineMetrics, manualSleepRaw: String) -> Readiness {
        let today = Day.today
        let demo = DemoMode.active
        let slept: Double? = demo
            ? 453
            : (health.lastNight.map { $0.asleep / 60 }.flatMap { $0 > 0 ? $0 : nil } ?? manualSleep(manualSleepRaw, today: today))
        return compute(
            sleepMin: slept,
            sleepGoalMin: Double(health.sleepGoalMin),
            restingHR: demo ? 58 : baseline.latestRHR,
            baselineHR: demo ? 59 : baseline.avg30RHR,
            trainedDays: trainedDays(store: store)
        )
    }

    /// 最近 7 天哪几天练过（0 = 今天）
    @MainActor
    static func trainedDays(store: Store) -> Set<Int> {
        if DemoMode.active { return [2, 4] }
        let today = Day.today
        return Set(store.workouts.lazy.filter { $0.setCount > 0 }.map { Day.between($0.date, today) }.filter { (0...7).contains($0) })
    }

    /// 大卡上的短句
    func shortAdvice(isChinese zh: Bool = AppLang.isChinese) -> String? {
        switch level {
        case .ready: return zh ? "可以加重" : "Go heavier"
        case .normal: return zh ? "按计划练" : "On plan"
        case .easy: return zh ? "今天轻一点" : "Go lighter"
        case .trained, .unknown: return nil
        }
    }
}

/// 有分数才出现；单独一个小视图，健康数据变了不会带着整个首页重算
struct HeroReadinessLine: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var health = Health.shared
    @AppStorage(Readiness.manualSleepKey) private var manualSleepRaw = ""
    @State private var baseline = RecoveryBaselineMetrics()
    @State private var loadedAt: Date? = nil

    var body: some View {
        let r = Readiness.current(store: store, health: health, baseline: baseline, manualSleepRaw: manualSleepRaw)
        ZStack {
            if let score = r.score, let advice = r.shortAdvice() {
                HStack(spacing: 7) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(verbatim: AppLang.isChinese ? "状态 \(score)" : "Readiness \(score)")
                        .fontWeight(.semibold)
                    // 英文太长会压到 X 的斜杠上，只留分数；完整的话在「身体」页
                    if AppLang.isChinese {
                        Text(verbatim: advice)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .font(.system(size: 14))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("homeHeroReadiness")
            }
        }
        .task(id: health.connected) { await load() }
    }

    /// 只读已经给过权限的数据，首页不弹授权
    private func load() async {
        guard !DemoMode.active, health.connected else { return }
        if let loadedAt, Date().timeIntervalSince(loadedAt) < 600 { return }
        loadedAt = Date()
        baseline = await health.fetchRecoveryBaseline()
    }
}
