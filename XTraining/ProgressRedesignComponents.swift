import SwiftUI

// MARK: - 共享训练强度条（蓝→绿→黄→橙→红渐变 + 圆点：轻松 / 中等 / 高强度 / 练爆了）
// 复用于：进步页「本月训练」、首页「今日训练」、「我」页历史训练

enum WorkoutIntensityTier: Equatable {
    case easy
    case moderate
    case high
    case extreme

    var title: String {
        switch self {
        case .easy: return AppLang.isChinese ? "轻松" : "Easy"
        case .moderate: return AppLang.isChinese ? "中等" : "Moderate"
        case .high: return AppLang.isChinese ? "高强度" : "Hard"
        case .extreme: return AppLang.isChinese ? "练爆了" : "Max Out"
        }
    }

    var color: Color {
        switch self {
        case .easy: return Color(hex: 0x30D158)
        case .moderate: return Color(hex: 0xF59E0B)
        case .high: return Color(hex: 0xFF7A2F)
        case .extreme: return Color(hex: 0xFF3B30)
        }
    }

    static func evaluate(score: Double) -> (tier: WorkoutIntensityTier, position: Double) {
        let clamped = max(0.08, min(0.96, score))
        if clamped < 0.35 { return (.easy, clamped) }
        if clamped < 0.62 { return (.moderate, clamped) }
        if clamped < 0.84 { return (.high, clamped) }
        return (.extreme, clamped)
    }

    /// 力量按组数/容量对比平时，有氧按时长/心率估分
    static func score(for workout: Workout, averageVolume: Double, averageSets: Double) -> (tier: WorkoutIntensityTier, position: Double) {
        let isCardioOnly = workout.parts == ["有氧"] || (!workout.exercises.isEmpty && workout.exercises.allSatisfy(\.isCardio))
        if isCardioOnly {
            let mins = max(workout.cardioMin, workout.exercises.flatMap(\.sets).reduce(0.0) { $0 + $1.reps })
            let s = min(0.95, max(0.20, mins / 50.0))
            return evaluate(score: s)
        }
        let sets = Double(workout.setCount)
        let vol = workout.volume
        let setRatio = averageSets > 0 ? sets / averageSets : sets / 12.0
        let volRatio = averageVolume > 0 && vol > 0 ? vol / averageVolume : setRatio
        let blended = setRatio * 0.45 + volRatio * 0.55
        // 0.5x → 轻松(0.30), 1.0x → 中等(0.54), 1.3x → 高强度(0.68), 1.65x+ → 练爆了(0.85+)
        let mapped = 0.06 + min(1.85, max(0.2, blended)) * 0.48
        return evaluate(score: mapped)
    }
}

struct WorkoutIntensityBar: View {
    let tier: WorkoutIntensityTier
    let position: Double     // 0...1

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { g in
                let w = max(20, g.size.width)
                let x = min(w - 5, max(5, w * CGFloat(position)))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(hex: 0x38BDF8),
                                    Color(hex: 0x30D158),
                                    Color(hex: 0xFFD60A),
                                    Color(hex: 0xFF7A2F),
                                    Color(hex: 0xFF3B30),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 5)

                    Circle()
                        .fill(Color(.systemBackground))
                        .frame(width: 11, height: 11)
                        .overlay(
                            Circle()
                                .strokeBorder(tier.color, lineWidth: 2.5)
                        )
                        .position(x: x, y: g.size.height / 2)
                }
            }
            .frame(height: 14)

            Text(tier.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tier.color)
                .frame(minWidth: 42, alignment: .trailing)
                .lineLimit(1)
        }
    }
}

// MARK: - 健康趋势横排小卡（红偏高 / 绿正常 / 黄偏低区间色带 + 7 天迷你折线 + 末点空心圆环）

enum HealthBandZone {
    case high, normal, low

    var color: Color {
        switch self {
        case .high: return Color(hex: 0xFF453A)
        case .normal: return Color(hex: 0x30D158)
        case .low: return Color(hex: 0xFFD60A)
        }
    }
}

struct HealthTrendItem: Identifiable {
    let id: String
    let icon: String
    let iconColor: Color
    let value: String
    let unit: String
    let values7d: [Double]
    let lowThreshold: Double
    let highThreshold: Double
    let footer: String
}

struct HealthTrendsRow: View {
    @Environment(\.colorScheme) private var scheme
    let bodyAgeReport: BodyAgeReport
    let trends: [HealthTrendItem]
    let onTapBodyAge: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppLang.isChinese ? "健康趋势 · 近 7 天" : "Health Trends · 7d")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text(AppLang.isChinese ? "全部" : "All")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // 第一张：身体年龄小卡
                    Button {
                        Haptic.tap()
                        onTapBodyAge()
                    } label: {
                        bodyAgeCard
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("progressBodyAgeCard")

                    ForEach(trends) { item in
                        trendMiniCard(item)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var bodyAgeCard: some View {
        let younger = bodyAgeReport.ageDiff <= 0
        let accent = younger ? Color(hex: 0x30D158) : Color(hex: 0xFF453A)
        return GlassCard(cornerRadius: 22, padding: 12, alignment: .center) {
            VStack(spacing: 6) {
                Image(systemName: "clock.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x7C6FF7))
                Text("\(bodyAgeReport.bodyAge)")
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(AppLang.isChinese ? "身体年龄" : "Body Age")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 2)

                // 小对比滑条（绿左年轻，实际年龄竖线）
                VStack(spacing: 3) {
                    Text(bodyAgeReport.ageDiff == 0 ? "0" : "\(bodyAgeReport.ageDiff > 0 ? "+" : "−")\(abs(bodyAgeReport.ageDiff)) \(AppLang.isChinese ? "岁" : "yr")")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(accent)
                    GeometryReader { g in
                        let w = g.size.width
                        let mid = w * 0.62
                        let dotX = younger ? max(10, mid - w * 0.24) : min(w - 10, mid + w * 0.22)
                        ZStack {
                            Capsule().fill(Color.primary.opacity(0.10)).frame(height: 5)
                            Rectangle()
                                .fill(Color.secondary.opacity(0.5))
                                .frame(width: 1, height: 14)
                                .position(x: mid, y: g.size.height / 2)
                            Circle()
                                .fill(Color(.systemBackground))
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(accent, lineWidth: 2.5))
                                .position(x: dotX, y: g.size.height / 2)
                        }
                    }
                    .frame(height: 16)
                    Text(AppLang.isChinese ? "实际\(bodyAgeReport.chronologicalAge)" : "Act \(bodyAgeReport.chronologicalAge)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Text(AppLang.isChinese ? "每周一更新" : "Mon Update")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .frame(width: 82, height: 152)
        }
        .frame(width: 106)
    }

    private func trendMiniCard(_ item: HealthTrendItem) -> some View {
        let last = item.values7d.last ?? 0
        let zone: HealthBandZone = last > item.highThreshold ? .high : (last < item.lowThreshold ? .low : .normal)
        return GlassCard(cornerRadius: 22, padding: 12, alignment: .center) {
            VStack(spacing: 6) {
                Image(systemName: item.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(item.iconColor)
                Text(item.value)
                    .font(.system(size: 24, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(item.unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                BandedSparkline(
                    values: item.values7d,
                    low: item.lowThreshold,
                    high: item.highThreshold,
                    endZone: zone,
                    dark: scheme == .dark
                )
                .frame(width: 80, height: 48)

                Text(item.footer)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .frame(width: 82, height: 152)
        }
        .frame(width: 106)
    }
}

private struct BandedSparkline: View {
    let values: [Double]
    let low: Double
    let high: Double
    let endZone: HealthBandZone
    let dark: Bool

    var body: some View {
        Canvas { ctx, sz in
            let bandAlpha: Double = dark ? 0.18 : 0.14
            let h3 = sz.height / 3.0
            let r1 = RoundedRectangle(cornerRadius: 4).path(in: CGRect(x: 0, y: 0, width: sz.width, height: h3))
            let r2 = Path(CGRect(x: 0, y: h3, width: sz.width, height: h3))
            let r3 = RoundedRectangle(cornerRadius: 4).path(in: CGRect(x: 0, y: h3 * 2, width: sz.width, height: h3))
            ctx.fill(r1, with: .color(Color(hex: 0xFF453A).opacity(bandAlpha)))
            ctx.fill(r2, with: .color(Color(hex: 0x30D158).opacity(bandAlpha)))
            ctx.fill(r3, with: .color(Color(hex: 0xFFD60A).opacity(bandAlpha)))

            guard !values.isEmpty else { return }
            let span = max(0.001, high - low)
            let minV = low - span * 0.55
            let maxV = high + span * 0.55
            let totalSpan = max(0.001, maxV - minV)

            let padX: CGFloat = 5
            let w = max(1, sz.width - padX * 2)
            let pts: [CGPoint] = values.enumerated().map { idx, v in
                let x = values.count == 1 ? sz.width / 2 : padX + w * CGFloat(idx) / CGFloat(values.count - 1)
                let norm = max(0.08, min(0.92, (v - minV) / totalSpan))
                let y = sz.height * (1 - CGFloat(norm))
                return CGPoint(x: x, y: y)
            }

            if pts.count >= 2 {
                var line = Path()
                line.move(to: pts[0])
                for p in pts.dropFirst() { line.addLine(to: p) }
                ctx.stroke(
                    line,
                    with: .color(dark ? .white.opacity(0.75) : .black.opacity(0.68)),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )
            }

            if let last = pts.last {
                let ring = CGRect(x: last.x - 4, y: last.y - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: ring), with: .color(dark ? Theme.darkCardBase : .white))
                ctx.stroke(Path(ellipseIn: ring), with: .color(endZone.color), lineWidth: 2.4)
            }
        }
    }
}

// MARK: - 六片圆角花瓣进度图（胸/肩/背/腿/手臂/腹肌，纯函数计算 + 出场动画 + 点花瓣进二级页）

enum PetalStatus: Equatable {
    case untrained
    case pendingCompare
    case measured(improved: Int, total: Int)

    var fraction: Double {
        switch self {
        case .untrained: return 0
        case .pendingCompare: return 0.25
        case .measured(let imp, let tot): return tot == 0 ? 0 : Double(imp) / Double(tot)
        }
    }

    var label: String {
        switch self {
        case .untrained: return AppLang.isChinese ? "没练" : "None"
        case .pendingCompare: return AppLang.isChinese ? "待比较" : "1st"
        case .measured(let imp, let tot):
            let pct = tot == 0 ? 0 : Int((Double(imp) / Double(tot) * 100.0).rounded())
            return "\(pct)%"
        }
    }
}

struct PetalPartMetric: Identifiable, Equatable {
    let part: String
    let colorHex: UInt32
    let status: PetalStatus
    let hasRecentPR: Bool
    var id: String { part }
    var color: Color { Color(hex: colorHex) }
}

struct MonthlyPetalSummary: Equatable {
    let parts: [PetalPartMetric]
    let totalImproved: Int
    let totalSessions: Int
    let streakWeeks: Int
    let averageGainPercent: Double
    let readyToAddWeightCount: Int

    var overallPercent: Int {
        guard totalSessions > 0 else { return 0 }
        return Int((Double(totalImproved) / Double(totalSessions) * 100.0).rounded())
    }
}

/// 花瓣统计的全局缓存：开屏后在后台先算好，第一次点进「进步」不再在主线程现算（原来首次进入会卡一下）。
/// 只在训练数据变化（store.rev）或换月时重算。
@MainActor
final class PetalCache: ObservableObject {
    static let shared = PetalCache()
    @Published private(set) var summary: MonthlyPetalSummary? = nil
    private(set) var key = ""
    private var running: String? = nil

    static func key(rev: Int) -> String { "\(rev)-\(Day.today.prefix(7))" }

    func refresh(workouts: [Workout], rev: Int) async {
        let k = Self.key(rev: rev)
        guard key != k, running != k else { return }
        running = k
        let monthPrefix = String(Day.today.prefix(7))
        let result = await Task.detached(priority: .utility) {
            PetalProgressCalculator.compute(workouts: workouts, monthPrefix: monthPrefix)
        }.value
        // 算的过程中数据又变了：丢掉旧结果，等下一次 refresh
        guard running == k else { return }
        running = nil
        key = k
        if summary != result { summary = result }
    }
}

enum PetalProgressCalculator {
    static let orderedParts: [(part: String, hex: UInt32)] = [
        ("胸", 0xFF2D55),
        ("肩", 0xFF9F0A),
        ("背", 0xFFD60A),
        ("腿", 0x30D158),
        ("手臂", 0x40C8E0),
        ("腹肌", 0xBF5AF2),
    ]

    /// 纯函数计算 6 个部位本月进度：
    /// 进度 = 该部位本月「有进步的次数 ÷ 练的次数」；
    /// 有进步 = 某动作最好一组比上次强（e1RM 更高、或同重量次数更多）。
    static func compute(workouts: [Workout], monthPrefix: String) -> MonthlyPetalSummary {
        let sorted = workouts.sorted { $0.date < $1.date }
        var metrics: [PetalPartMetric] = []
        var grandImproved = 0
        var grandTotal = 0
        var totalAddWeight = 0
        var allGains: [Double] = []
        var bestStreak = 0

        for item in orderedParts {
            let part = item.part
            let partWorkouts = sorted.filter { !$0.exercises(of: part).isEmpty || $0.parts.contains(part) }
            let monthWorkouts = partWorkouts.filter { $0.date.hasPrefix(monthPrefix) }

            guard !monthWorkouts.isEmpty else {
                metrics.append(PetalPartMetric(part: part, colorHex: item.hex, status: .untrained, hasRecentPR: false))
                continue
            }

            // 追踪每个动作上一次的最强组 e1RM、重量、次数
            var prevBest: [String: (e1: Double, weight: Double, reps: Double)] = [:]
            var allTimeBestE1: [String: Double] = [:]
            var monthImprovedSessions = 0
            var monthComparableSessions = 0
            var hadPR = false

            for w in partWorkouts {
                let exs = w.exercises(of: part).filter { !$0.isCardio }
                let isThisMonth = w.date.hasPrefix(monthPrefix)
                var sessionImproved = false
                var sessionCompared = false

                for x in exs {
                    let validSets = ProgressJudge.scoredSets(x.sets)   // 热身 W / 递减 D 不参与比较
                    guard let bestSet = validSets.max(by: { Overload.e1($0.weight, $0.reps) < Overload.e1($1.weight, $1.reps) }) else { continue }
                    let curE1 = Overload.e1(bestSet.weight, bestSet.reps)
                    if let prev = prevBest[x.name] {
                        sessionCompared = true
                        // 统一判定：和首页、记录页、渐进超负荷页同一把尺子
                        if ProgressJudge.verdict(ProgressJudge.Best(weight: bestSet.weight, reps: bestSet.reps),
                                                 ProgressJudge.Best(weight: prev.weight, reps: prev.reps)) == .up {
                            sessionImproved = true
                        }
                    }
                    if isThisMonth, let oldAll = allTimeBestE1[x.name], curE1 > oldAll * 1.005 {
                        hadPR = true
                    }
                    prevBest[x.name] = (curE1, bestSet.weight, bestSet.reps)
                    allTimeBestE1[x.name] = max(allTimeBestE1[x.name] ?? 0, curE1)
                }

                if isThisMonth && sessionCompared {
                    monthComparableSessions += 1
                    if sessionImproved { monthImprovedSessions += 1 }
                }
            }

            let status: PetalStatus
            if monthComparableSessions == 0 {
                status = .pendingCompare
            } else {
                status = .measured(improved: monthImprovedSessions, total: monthComparableSessions)
                grandImproved += monthImprovedSessions
                grandTotal += monthComparableSessions
            }

            // 汇总加重提示与涨幅
            let exNames = Array(Set(partWorkouts.flatMap { $0.exercises(of: part).map(\.name) }))
            let sum = OverloadSummary(part: part, ss: partWorkouts, names: exNames)
            totalAddWeight += sum.addCount
            if sum.gain != 0 { allGains.append(sum.gain) }
            bestStreak = max(bestStreak, sum.streak)

            metrics.append(PetalPartMetric(part: part, colorHex: item.hex, status: status, hasRecentPR: hadPR))
        }

        let avgGain = allGains.isEmpty ? 0 : (allGains.reduce(0, +) / Double(allGains.count)) * 100.0
        return MonthlyPetalSummary(
            parts: metrics,
            totalImproved: grandImproved,
            totalSessions: grandTotal,
            streakWeeks: bestStreak,
            averageGainPercent: avgGain,
            readyToAddWeightCount: totalAddWeight
        )
    }

    /// 后台还没算完时的占位：6 瓣都是灰色轨道
    static let placeholder = MonthlyPetalSummary(
        parts: orderedParts.map { PetalPartMetric(part: $0.part, colorHex: $0.hex, status: .untrained, hasRecentPR: false) },
        totalImproved: 0, totalSessions: 0, streakWeeks: 0, averageGainPercent: 0, readyToAddWeightCount: 0
    )

    static func demoSummary() -> MonthlyPetalSummary {
        MonthlyPetalSummary(
            parts: [
                PetalPartMetric(part: "胸", colorHex: 0xFF2D55, status: .measured(improved: 4, total: 7), hasRecentPR: true),
                PetalPartMetric(part: "肩", colorHex: 0xFF9F0A, status: .measured(improved: 3, total: 5), hasRecentPR: false),
                PetalPartMetric(part: "背", colorHex: 0xFFD60A, status: .measured(improved: 2, total: 5), hasRecentPR: false),
                PetalPartMetric(part: "腿", colorHex: 0x30D158, status: .measured(improved: 7, total: 10), hasRecentPR: false),
                PetalPartMetric(part: "手臂", colorHex: 0x40C8E0, status: .measured(improved: 2, total: 4), hasRecentPR: false),
                PetalPartMetric(part: "腹肌", colorHex: 0xBF5AF2, status: .untrained, hasRecentPR: false),
            ],
            totalImproved: 18,
            totalSessions: 31,
            streakWeeks: 3,
            averageGainPercent: 3.2,
            readyToAddWeightCount: 1
        )
    }
}

private struct PetalSectorShape: Shape {
    let startAngle: Angle
    let endAngle: Angle
    let innerRadius: CGFloat
    let outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let rOut = max(innerRadius + 2, outerRadius)
        var p = Path()
        p.addArc(center: center, radius: rOut, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        p.addArc(center: center, radius: innerRadius, startAngle: endAngle, endAngle: startAngle, clockwise: true)
        p.closeSubpath()
        return p
    }
}

struct MonthlyPetalCard: View {
    @Environment(\.colorScheme) private var scheme
    let summary: MonthlyPetalSummary
    let monthLabel: String
    let onSelectPart: (String) -> Void

    /// 数据还在后台算时为 true：花瓣先显示灰色轨道，算好后再一次性长出来
    var isLoading: Bool = false

    /// 直接画在页面上，不要卡片和标题（进步页）
    var plain: Bool = false

    @State private var grown: Bool = DemoMode.active || Motion.reduce
    @State private var prFlash = false

    var body: some View {
        Group {
            if plain {
                content
            } else {
                GlassCard(cornerRadius: 28, padding: 18) { content }
            }
        }
        // 花瓣只在本卡第一次出现、且数据已经算好时长一次；之后切回来不再重播动画
        .onAppear { startGrowIfReady() }
        .onChange(of: isLoading) { _, _ in startGrowIfReady() }
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 14) {
                if !plain {
                    HStack(alignment: .firstTextBaseline) {
                        Text(AppLang.isChinese ? "本月进度" : "Monthly Progress")
                            .font(.system(size: 17, weight: .semibold))
                        Spacer()
                        Text("\(monthLabel) · \(AppLang.isChinese ? "点花瓣看详情" : "Tap petal")")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                // 花瓣主图 + 6 个外圈同色固定标签
                ZStack {
                    let innerR: CGFloat = 38
                    let maxR: CGFloat = 94
                    let gapDeg: Double = 6
                    let spanDeg: Double = 60 - gapDeg

                    ForEach(Array(summary.parts.enumerated()), id: \.element.id) { idx, m in
                        let centerDeg = -90.0 + Double(idx) * 60.0
                        let start = Angle.degrees(centerDeg - spanDeg / 2)
                        let end = Angle.degrees(centerDeg + spanDeg / 2)
                        let isUntrained = m.status == .untrained
                        let fillFrac: CGFloat = grown ? CGFloat(max(isUntrained ? 0 : 0.24, m.status.fraction)) : 0.02
                        let activeR = innerR + (maxR - innerR) * fillFrac

                        ZStack {
                            // 轨道底瓣
                            PetalSectorShape(startAngle: start, endAngle: end, innerRadius: innerR, outerRadius: maxR)
                                .fill(isUntrained ? Color.primary.opacity(scheme == .dark ? 0.08 : 0.06) : m.color.opacity(scheme == .dark ? 0.18 : 0.14))

                            // 实色进度瓣
                            if !isUntrained {
                                PetalSectorShape(startAngle: start, endAngle: end, innerRadius: innerR, outerRadius: activeR)
                                    .fill(m.color.opacity(m.hasRecentPR && prFlash ? 1.0 : 0.92))
                                    .overlay(
                                        PetalSectorShape(startAngle: start, endAngle: end, innerRadius: innerR, outerRadius: activeR)
                                            .stroke(m.hasRecentPR ? m.color : .clear, lineWidth: 2)
                                    )
                            }
                        }
                        // 6 瓣依次长出：一个状态 + 每瓣自带延迟，不再开 6 个定时器各自触发重绘
                        .animation(Motion.reduce ? nil : .spring(response: 0.45, dampingFraction: 0.72).delay(Double(idx) * 0.05), value: grown)
                        .contentShape(PetalSectorShape(startAngle: start, endAngle: end, innerRadius: innerR, outerRadius: maxR + 10))
                        .onTapGesture {
                            Haptic.tap()
                            onSelectPart(m.part)
                        }
                    }

                    // 圆心总百分比
                    Circle()
                        .fill(plain ? Color.clear : (scheme == .dark ? Theme.darkCardBase : Color.white))
                        .frame(width: 74, height: 74)
                        .overlay {
                            VStack(spacing: 1) {
                                Text(isLoading ? "—" : "\(summary.overallPercent)%")
                                    .font(.system(size: 22, weight: .heavy))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Text(AppLang.isChinese ? "渐进完成" : "Improved")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }

                    // 6 个外圈固定方位文字标签
                    ForEach(Array(summary.parts.enumerated()), id: \.element.id) { idx, m in
                        let rad = (-90.0 + Double(idx) * 60.0) * .pi / 180.0
                        let rx: CGFloat = (idx == 0 || idx == 3) ? 0 : 122
                        let ry: CGFloat = (idx == 0 || idx == 3) ? 116 : 64
                        let x = cos(rad) * (rx == 0 ? 1 : rx) * (rx == 0 ? 0 : 1)
                        let y = sin(rad) * (idx == 0 || idx == 3 ? ry : 112)
                        let isUntrained = m.status == .untrained

                        Button {
                            Haptic.tap()
                            onSelectPart(m.part)
                        } label: {
                            VStack(spacing: 1) {
                                Text(DataVocab.part(m.part))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(isUntrained ? .secondary : m.color)
                                Text(isLoading ? "—" : m.status.label)
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .offset(x: x, y: y)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 274)

                if !plain { GlassDivider() }

                // 底部 4 列汇总
                HStack(spacing: 8) {
                    summaryCol(
                        value: "\(summary.totalImproved)/\(max(summary.totalSessions, 1))",
                        label: AppLang.isChinese ? "有进步" : "Improved",
                        tint: .primary
                    )
                    summaryCol(
                        value: AppLang.isChinese ? "\(summary.streakWeeks) 周" : "\(summary.streakWeeks)w",
                        label: AppLang.isChinese ? "连续完成" : "Streak",
                        tint: .primary
                    )
                    let gainStr = String(format: "%+.1f%%", summary.averageGainPercent)
                    summaryCol(
                        value: summary.averageGainPercent == 0 ? "0%" : gainStr,
                        label: AppLang.isChinese ? "比起起点变强" : "Avg Gain",
                        tint: summary.averageGainPercent > 0 ? Color(hex: 0x30D158) : .primary
                    )
                    summaryCol(
                        value: "\(summary.readyToAddWeightCount)",
                        label: AppLang.isChinese ? "个该加重" : "Add Weight",
                        tint: .primary
                    )
                }
            }
    }

    private func startGrowIfReady() {
        guard !grown, !isLoading else { return }
        grown = true
        guard !DemoMode.active, !Motion.reduce, summary.parts.contains(where: \.hasRecentPR) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.easeInOut(duration: 0.28)) { prFlash = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                withAnimation(.easeInOut(duration: 0.28)) { prFlash = false }
            }
        }
    }

    private func summaryCol(value: String, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 练过的：动作小图 + 部位 + 组数时间，破纪录的写绿字

struct MonthlyWorkoutsSection: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var moodStore = MoodStore.shared
    var onCalendar: () -> Void = {}
    let onTapWorkout: (Workout) -> Void

    var body: some View {
        let list = Array(store.sorted.prefix(6))
        let records = WorkoutRecords.counts(in: store.workouts, rev: store.rev)

        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(
                    title: AppLang.isChinese ? "练过的" : "Workouts",
                    actionTitle: AppLang.isChinese ? "日历" : "Calendar",
                    identifier: "progressCalendar",
                    action: onCalendar
                )
                if list.isEmpty {
                    Text(verbatim: AppLang.isChinese ? "还没有训练，去「训练」开始第一次" : "No workouts yet. Start one in Train.")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                            if idx > 0 { GlassDivider().padding(.vertical, 10) }
                            workoutRow(w, records: records[w.id] ?? 0)
                        }
                    }
                }
            }
        }
    }

    private func workoutRow(_ w: Workout, records: Int) -> some View {
        let zh = AppLang.isChinese
        let isCardio = w.parts == ["有氧"] || (!w.exercises.isEmpty && w.exercises.allSatisfy(\.isCardio))
        let mood = moodStore.entry(on: w.date)
        let title = w.parts.isEmpty ? String(localized: "Workout") : DataVocab.partsJoined(w.parts, separator: " + ")
        let durMin = isCardio ? max(1, Int(w.cardioMin.rounded())) : max(10, w.setCount * 4)
        let detail = isCardio
            ? (zh ? "\(Day.label(w.date)) · \(durMin) 分钟" : "\(Day.label(w.date)) · \(durMin) min")
            : (zh ? "\(Day.label(w.date)) · \(w.setCount) 组 · 约 \(durMin) 分钟" : "\(Day.label(w.date)) · \(w.setCount) sets · ~\(durMin) min")

        return Button {
            Haptic.tap()
            onTapWorkout(w)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let first = w.exercises.first(where: { !$0.isCardio }) {
                        ExercisePoster(name: first.name, initialSize: 16)
                    } else {
                        Image(systemName: "figure.run")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(HomeChipColor.surface)
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let mood {
                            Circle()
                                .fill(mood.level.color)
                                .frame(width: 8, height: 8)
                                .accessibilityLabel(mood.level.label)
                        }
                    }
                    Text(verbatim: detail)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if records > 0 {
                    Text(verbatim: zh ? "\(records) 个纪录" : (records == 1 ? "1 record" : "\(records) records"))
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ProgressColor.up)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 每次训练破了几个动作的最大重量纪录。第一次练某个动作不算破纪录；数据没变就用上次的结果
enum WorkoutRecords {
    private static var cached: (rev: Int, counts: [String: Int])? = nil

    @MainActor
    static func counts(in workouts: [Workout], rev: Int) -> [String: Int] {
        if let cached, cached.rev == rev { return cached.counts }
        let out = compute(workouts)
        cached = (rev, out)
        return out
    }

    static func compute(_ workouts: [Workout]) -> [String: Int] {
        var best: [String: Double] = [:]
        var out: [String: Int] = [:]
        for w in workouts.sorted(by: { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }) {
            var top: [String: Double] = [:]
            for x in w.exercises where !x.isCardio && x.best > 0 {
                top[x.name] = max(top[x.name] ?? 0, x.best)
            }
            for (name, kg) in top {
                if let old = best[name], kg > old + 0.001 { out[w.id, default: 0] += 1 }
                best[name] = max(best[name] ?? 0, kg)
            }
        }
        return out
    }
}
