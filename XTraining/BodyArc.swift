import SwiftUI

// 身体页顶上的状态弧线：很宽的哑光灰轨道，只点亮分数所在的那一段，实心圆点停在分数上。
// 只在打开时走一次，不循环、不闪（2027-01-01 用户定稿，见 specs/ui-rules.md 第 23 条）。

enum BodyArcShape {
    static let start = -172.0
    static let sweep = 164.0
    static let lineWidth: CGFloat = 42
    static let radius: CGFloat = 156
    /// 参数都按 408pt 宽的效果图写，窄屏整体缩小
    static let designWidth: CGFloat = 408
    static let centerY: CGFloat = 184

    static func degrees(_ f: Double) -> Double { start + sweep * f }

    /// 分数所在那一段点亮到哪里。线头是圆的，会多出半个线宽，这里已经让开
    static func zone(score: Int) -> ClosedRange<Double> {
        if score >= 80 { return 0.78...1 }
        if score >= 60 { return 0.63...0.76 }
        return 0...0.55
    }
}

/// 弧线下面的一项依据：睡了多久、静息心率、歇够没有
struct ReadinessFactor: Equatable, Identifiable {
    let symbol: String
    let text: String
    let ok: Bool
    var id: String { symbol }

    static func list(
        sleepMin: Double?,
        sleepGoalMin: Double,
        restingHR: Double?,
        baselineHR: Double?,
        trainedDays: Set<Int>,
        isChinese zh: Bool = AppLang.isChinese
    ) -> [ReadinessFactor] {
        var out: [ReadinessFactor] = []
        if let sleepMin, sleepMin > 0 {
            out.append(.init(
                symbol: "bed.double.fill",
                text: SleepTile.formatDuration(sleepMin * 60, isChinese: zh),
                ok: sleepMin >= sleepGoalMin * 0.85
            ))
        }
        if let restingHR, restingHR > 0 {
            out.append(.init(
                symbol: "heart.fill",
                text: "\(Int(restingHR.rounded()))",
                ok: restingHR <= (baselineHR ?? restingHR) + 2
            ))
        }
        // 两样身体数据都没有时，单说练了几天没意义
        guard !out.isEmpty else { return [] }
        var streak = 0
        while trainedDays.contains(streak + 1) { streak += 1 }
        let text: String
        if trainedDays.contains(0) {
            text = zh ? "今天练过" : "Trained"
        } else if streak == 0 {
            text = zh ? "休息够了" : "Rested"
        } else {
            text = zh ? "连练 \(streak) 天" : "\(streak)-day run"
        }
        out.append(.init(symbol: "figure.run", text: text, ok: streak < 3))
        return out
    }
}

private enum ArcTone {
    private static func dyn(_ l: UInt, _ d: UInt) -> Color { Color(uiColor: TileColor.dynamic(light: l, dark: d)) }
    static var track1: Color { dyn(0xE6E6EE, 0x26282E) }
    static var track2: Color { dyn(0xD5D7E1, 0x3A3D46) }
    static var zone1: Color { dyn(0xC6DDF5, 0x1F4468) }
    static var zone2: Color { dyn(0xA6CCF4, 0x2B6199) }
}

/// 弧线本体。shown 从 0 走到分数，lit 是那一段亮起来的程度
private struct ArcFigure: View, Animatable {
    var shown: Double
    var lit: Double
    let score: Int?
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(shown, lit) }
        set { shown = newValue.first; lit = newValue.second }
    }

    private var s: CGFloat { min(1, width / BodyArcShape.designWidth) }
    private var center: CGPoint { CGPoint(x: width / 2, y: BodyArcShape.centerY * s) }

    private func arc(_ a: Double, _ b: Double) -> Path {
        Path { p in
            p.addArc(
                center: center, radius: BodyArcShape.radius * s,
                startAngle: .degrees(BodyArcShape.degrees(a)), endAngle: .degrees(BodyArcShape.degrees(b)), clockwise: false
            )
        }
    }

    var body: some View {
        let line = BodyArcShape.lineWidth * s
        let style = StrokeStyle(lineWidth: line, lineCap: .round)
        let z = BodyArcShape.zone(score: score ?? 0)
        let angle = BodyArcShape.degrees(min(1, max(0, shown / 100))) * .pi / 180
        let r = BodyArcShape.radius * s
        ZStack {
            arc(0, 1).stroke(
                LinearGradient(colors: [ArcTone.track1, ArcTone.track2], startPoint: .leading, endPoint: .trailing),
                style: style
            )
            if score != nil {
                arc(z.lowerBound, z.upperBound)
                    .stroke(HomeChipColor.status, style: StrokeStyle(lineWidth: line - 8, lineCap: .round))
                    .blur(radius: 14)
                    .opacity(lit * (scheme == .dark ? 0.34 : 0.20))
                arc(z.lowerBound, z.upperBound)
                    .stroke(LinearGradient(colors: [ArcTone.zone1, ArcTone.zone2], startPoint: .topLeading, endPoint: .bottomTrailing), style: style)
                    .opacity(lit)
                Circle()
                    .fill(HomeChipColor.status)
                    .frame(width: 25 * s, height: 25 * s)
                    .position(x: center.x + r * CGFloat(cos(angle)), y: center.y + r * CGFloat(sin(angle)))
            }
            Text(verbatim: score == nil ? "–" : "\(Int(min(100, max(0, shown)).rounded()))")
                .font(.system(size: 76 * s, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(score == nil ? Color.secondary : HomeChipColor.status)
                .position(x: center.x, y: 128 * s)
        }
    }
}

/// 状态弧线 + 大数字 + 一句结论 + 三项依据
struct ReadinessArc: View {
    let readiness: Readiness
    let factors: [ReadinessFactor]
    var needsHealth = false
    var onConnect: () -> Void = {}
    var onFillSleep: () -> Void = {}
    var onBand: () -> Void = {}

    @State private var shown = 0.0
    @State private var lit = 0.0
    @State private var textIn = false

    private static var still: Bool { DemoMode.active || Motion.reduce }

    /// 健康连着，但睡眠和心率都没读到（没戴表睡觉，或没给权限）
    private var noData: Bool { readiness.level == .unknown && !needsHealth }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                ArcFigure(shown: shown, lit: lit, score: readiness.score, width: g.size.width)
            }
            .frame(height: 180)
            Text(verbatim: noData ? (AppLang.isChinese ? "没读到昨晚的睡眠和心率" : "No sleep or heart rate yet") : readiness.headline())
                .font(.system(size: 24, weight: .bold))
                .multilineTextAlignment(.center)
                .opacity(textIn ? 1 : 0)
                .offset(y: textIn ? 0 : 8)
            if !factors.isEmpty { factorRow.padding(.top, 6) }
            if noData {
                Text("Wear your band or watch to bed for automatic scores, or enter your sleep.")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if readiness.score == nil, !needsHealth {
                link("Enter Last Night's Sleep", "bodyFillSleep", onFillSleep)
                link("Set Up Xiaomi Band", "bodySetUpBand", onBand)
            }
            if needsHealth { link("Connect Apple Health", "bodyConnectHealth", onConnect) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: readiness.score == nil ? .contain : .combine)
        .accessibilityIdentifier("bodyReadiness")
        .onAppear { run() }
        .onChange(of: readiness.score) { _, _ in run() }
    }

    private func link(_ title: LocalizedStringKey, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(title) { Haptic.tap(); action() }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(HomeChipColor.status)
            .frame(minHeight: 44)
            .accessibilityIdentifier(id)
    }

    /// 分数有了才走；分数变了从现在的位置滑过去
    private func run() {
        let target = Double(readiness.score ?? 0)
        guard !Self.still else {
            shown = target
            lit = readiness.score == nil ? 0 : 1
            textIn = true
            return
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.9).delay(0.55)) { textIn = true }
        guard readiness.score != nil, shown != target else { return }
        let first = lit == 0
        withAnimation(.spring(response: 1.0, dampingFraction: 0.86).delay(first ? 0.25 : 0)) { shown = target }
        if first { withAnimation(.spring(response: 0.55, dampingFraction: 0.9).delay(0.65)) { lit = 1 } }
    }

    private var factorRow: some View {
        HStack(spacing: 10) {
            ForEach(Array(factors.enumerated()), id: \.element.id) { i, f in
                if i > 0 {
                    Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 1, height: 14)
                }
                HStack(spacing: 5) {
                    Image(systemName: f.symbol).font(.system(size: 13)).foregroundStyle(.secondary)
                    Text(verbatim: f.text).font(.system(size: 14, weight: .medium)).monospacedDigit()
                    Image(systemName: f.ok ? "checkmark.circle.fill" : "minus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(f.ok ? HomeChipColor.status : Color(.tertiaryLabel))
                        .scaleEffect(textIn ? 1 : 0.01)
                        .animation(Motion.reduce ? nil : .spring(response: 0.35, dampingFraction: 0.62).delay(0.75 + Double(i) * 0.11), value: textIn)
                }
                .lineLimit(1)
            }
        }
        .minimumScaleFactor(0.75)
        .opacity(textIn ? 1 : 0)
    }
}

/// 往上滑以后留在标题旁边的小圈
struct MiniReadinessRing: View {
    let score: Int
    var size: CGFloat = 36

    var body: some View {
        let w = size * 0.14
        let z = BodyArcShape.zone(score: score)
        // 开口朝下的大半圈：从 150° 走 240°
        let span = 240.0 / 360
        ZStack {
            Circle().trim(from: 0, to: span)
                .stroke(ArcTone.track2, style: StrokeStyle(lineWidth: w, lineCap: .round))
                .rotationEffect(.degrees(150))
            Circle().trim(from: span * z.lowerBound, to: span * z.upperBound)
                .stroke(ArcTone.zone2, style: StrokeStyle(lineWidth: w, lineCap: .round))
                .rotationEffect(.degrees(150))
            Circle().trim(from: 0, to: 0.0001)
                .stroke(HomeChipColor.status, style: StrokeStyle(lineWidth: w, lineCap: .round))
                .rotationEffect(.degrees(150 + 240 * Double(min(100, max(0, score))) / 100))
            Text(verbatim: "\(score)")
                .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                .foregroundStyle(HomeChipColor.status)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
