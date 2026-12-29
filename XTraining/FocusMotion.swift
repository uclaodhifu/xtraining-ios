import SwiftUI

// 新记录页的动效部件。时间和弹簧参数照定稿 8-训练记录动效（rec.js），改之前先看那条视频。

/// t 秒 → 进度，和系统 .spring(duration:bounce:) 同一套公式。写成时间函数，断在哪一帧都对得上
enum RecCurve {
    static func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
    static func mix(_ a: Double, _ b: Double, _ u: Double) -> Double { a + (b - a) * u }

    static func spring(_ t: Double, _ d: Double = 0.5, _ bounce: Double = 0) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * Double.pi / d
        if bounce <= 0 { return 1 - (1 + w * t) * exp(-w * t) }
        let z = 1 - bounce, wd = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * t) * (cos(wd * t) + z * w / wd * sin(wd * t))
    }

    static func ease(_ x: Double) -> Double {
        let v = clamp(x)
        return v * v * (3 - 2 * v)
    }

    /// 倒计时：按结束时刻算，真实一秒一跳
    static func secondsLeft(end: Date, now: Date) -> Int {
        max(0, Int((end.timeIntervalSince(now) - 0.02).rounded(.up)))
    }

    static func clock(_ s: Int) -> String { "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)" }
}

/// 滚动数字：每一位固定宽度，只有变了的那一位会动，别的位一动不动
struct RollingDigits: View {
    let text: String
    let size: CGFloat
    var weight: Font.Weight = .bold
    /// 数字变大往上滚，变小往下滚
    var up = true

    private struct Slot: Identifiable {
        let id: String
        let ch: Character
    }

    /// 整数位从个位往左编号，小数位从小数点往右编号：100 → 97.5 时个位还是个位
    private var slots: [Slot] {
        let chars = Array(text)
        let dot = chars.firstIndex(of: ".") ?? chars.count
        return chars.enumerated().map { i, c in
            Slot(id: i < dot ? "i\(dot - i)" : (i == dot ? "dot" : "d\(i - dot)"), ch: c)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(slots) { s in
                let narrow = s.ch == ":" || s.ch == "."
                ZStack {
                    Text(String(s.ch))
                        .font(.system(size: size, weight: weight))
                        .offset(y: s.ch == ":" ? -size * 0.05 : 0)
                        .id(s.ch)
                        .transition(Motion.reduce ? .opacity : .asymmetric(
                            insertion: .modifier(active: DigitRoll(y: size * 0.55 * (up ? 1 : -1), k: 0.8, o: 0), identity: DigitRoll(y: 0, k: 1, o: 1)),
                            removal: .modifier(active: DigitRoll(y: -size * 0.55 * (up ? 1 : -1), k: 0.8, o: 0), identity: DigitRoll(y: 0, k: 1, o: 1))
                        ))
                }
                .frame(width: size * (narrow ? 0.3 : 0.62))
                .transition(.opacity)
            }
        }
        .animation(.spring(duration: 0.34, bounce: 0), value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

private struct DigitRoll: ViewModifier {
    let y: CGFloat, k: CGFloat, o: Double
    func body(content: Content) -> some View {
        content.scaleEffect(k).offset(y: y).opacity(o)
    }
}

/// 滑动刻度：手指跟手，每过一格数字变一次、轻震一下，松手弹到最近一格
struct RulerPicker: View {
    /// 当前值（显示单位）
    let value: Double
    let step: Double
    let major: Int
    var tick: CGFloat = 14.4
    let label: String
    let valueText: String
    let onChange: (Double) -> Void

    @State private var pos: Double
    @State private var from: Double? = nil
    @State private var sent: Double

    init(value: Double, step: Double, major: Int, tick: CGFloat = 14.4, label: String, valueText: String, onChange: @escaping (Double) -> Void) {
        self.value = value
        self.step = step
        self.major = major
        self.tick = tick
        self.label = label
        self.valueText = valueText
        self.onChange = onChange
        _pos = State(initialValue: value / step)
        _sent = State(initialValue: value)
    }

    var body: some View {
        RulerTicks(pos: pos, major: major, tick: tick)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { g in
                        let base = from ?? pos
                        if from == nil { from = base }
                        pos = max(0, base - Double(g.translation.width / tick))
                        send(pos.rounded())
                    }
                    .onEnded { g in
                        let base = from ?? pos
                        from = nil
                        // 轻轻一甩能多走几格，但不会飞出去
                        let extra = max(-4, min(4, Double((g.predictedEndTranslation.width - g.translation.width) / tick) * 0.35))
                        let target = max(0, (base - Double(g.translation.width / tick) - extra).rounded())
                        withAnimation(.spring(duration: 0.42, bounce: 0.12)) { pos = target }
                        send(target)
                    }
            )
            .onChange(of: value) { _, v in
                guard from == nil, abs(v - sent) > 0.001 else { return }
                sent = v
                withAnimation(Motion.reduce ? nil : .spring(duration: 0.75, bounce: 0)) { pos = v / step }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(valueText)
            .accessibilityAdjustableAction { d in
                let next = max(0, (value / step).rounded() + (d == .increment ? 1 : -1))
                pos = next
                send(next)
            }
    }

    private func send(_ k: Double) {
        let v = k * step
        guard abs(v - sent) > 0.001 else { return }
        sent = v
        UISelectionFeedbackGenerator().selectionChanged()
        onChange(v)
    }
}

private struct RulerTicks: View, Animatable {
    var pos: Double
    let major: Int
    let tick: CGFloat
    var animatableData: Double {
        get { pos }
        set { pos = newValue }
    }

    var body: some View {
        Canvas { g, size in
            let mid = size.width / 2
            let n = Int(mid / tick) + 2
            let c = Int(pos.rounded(.down))
            for k in (c - n)...(c + n) where k >= 0 {
                let x = mid + CGFloat(Double(k) - pos) * tick
                guard x > -2, x < size.width + 2 else { continue }
                let near = exp(-Double((x - mid) * (x - mid)) / 60)
                let h = (k % major == 0 ? 21.0 : 12.0) + 8 * near
                // 两边淡出，不要一刀切
                let edge = min(1, Double(min(x, size.width - x)) / 34)
                g.fill(
                    Path(roundedRect: CGRect(x: x - 1, y: 2, width: 2, height: h), cornerRadius: 1),
                    with: .color(.primary.opacity(max(0, edge) * (0.28 + 0.3 * near)))
                )
            }
            g.fill(Path(roundedRect: CGRect(x: mid - 1.5, y: 0, width: 3, height: 34), cornerRadius: 1.5), with: .color(Theme.accent))
        }
    }
}

/// 休息圈：长度按结束时刻算；加减 15 秒时平滑过去；最后 3 秒跟着秒针轻轻跳
struct RestRing: View {
    let start: Date
    let end: Date
    /// 从点「完成」算起的秒数；不在开头动画里时传很大的数
    let drawFrom: Date?
    let scale: CGFloat

    @State private var shownFrom: Double? = nil
    @State private var shiftedAt = Date.distantPast

    private func remaining(_ now: Date) -> Double {
        let total = max(1, end.timeIntervalSince(start))
        let real = RecCurve.clamp(end.timeIntervalSince(now) / total)
        guard let shownFrom else { return real }
        return RecCurve.mix(shownFrom, real, RecCurve.ease(now.timeIntervalSince(shiftedAt) / 0.3))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { ctx in
            let now = ctx.date
            let el = drawFrom.map { now.timeIntervalSince($0) } ?? 99
            let left = end.timeIntervalSince(now)
            let q = left > 0 && left <= 3 ? left.rounded(.up) - left : 1
            let pulse = Motion.reduce ? 0 : exp(-q * 7) * sin(min(q * 14, .pi))
            let grow = Motion.reduce ? 1 : RecCurve.ease((el - 0.6) / 0.62)
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 20 * scale)
                    .opacity(RecCurve.ease((el - 0.55) / 0.35))
                Circle()
                    .trim(from: 0, to: max(0.0001, remaining(now) * grow))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 20 * scale, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(el < 0.6 ? 0 : 1)
            }
            .frame(width: 244 * scale, height: 244 * scale)
            .scaleEffect(1 + 0.025 * pulse)
            .overlay {
                RollingDigits(text: RecCurve.clock(RecCurve.secondsLeft(end: end, now: now)), size: 74 * scale, up: true)
                    .scaleEffect((1 + 0.1 * pulse) * RecCurve.mix(0.72, 1, RecCurve.spring(el - 0.54, 0.5, 0.2)))
                    .opacity(RecCurve.clamp((el - 0.54) / 0.2))
            }
        }
        .onChange(of: end) { old, _ in
            let total = max(1, old.timeIntervalSince(start))
            shownFrom = RecCurve.clamp(old.timeIntervalSinceNow / total)
            shiftedAt = Date()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Rest"))
        .accessibilityValue(Text(timerInterval: start...max(start, end), countsDown: true))
    }
}
