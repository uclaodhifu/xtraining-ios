import SwiftUI

// 新记录页：一屏一个动作。小人、标题、组、大数字、一个大按钮。
// 尺寸按 440×956 的定稿画，其他机型整体等比缩放；动效时间点照 rec.js。

/// 这一屏要显示的东西（纯数据，由 EntryView 算好）
struct FocusModel: Equatable {
    var exercise: Exercise
    var exerciseNumber: Int          // 从 1 数
    var exerciseCount: Int
    var setIndex: Int
    var weightKg: Double
    var weightShown: Double          // 显示单位
    var weightStep: Double
    var unit: String
    var inLb: Bool
    var reps: Int
    var lastLine: String?            // 「上次 130 × 8」
    var isTimed: Bool
    var plateCfg: PlateCfg?
    var canWarmUp: Bool
    var hasOpenWarmUp: Bool
    var canSwap: Bool
    var needsArt = false             // 自己写的动作，没有动画
    var canFilm = false              // 杠铃动作可以拍这一组
    var allDone: Bool
    var handwriting = true           // 输入方式：手写（点大数字弹手写板）还是键盘
    var inkTick = 0                  // 同一格重写时让笔迹图刷新

    private var set: SetRow? { exercise.sets.indices.contains(setIndex) ? exercise.sets[setIndex] : nil }
    /// 这一组手写的笔迹：有就原样显示
    @MainActor var weightInk: String? { InkStore.has(set?.inkW) }
    @MainActor var repsInk: String? { InkStore.has(set?.inkR) }

    var bodyweight: Bool { weightKg <= 0 && FocusLogic.isBodyweight(exercise.name) }
    var hasBar: Bool { exercise.sets.indices.contains(setIndex) && exercise.sets[setIndex].bar != nil }
    var setLabel: String { SetRow.displayLabel(at: setIndex, in: exercise.sets) }
}

/// 刚点完「完成」那一下：动画从这里开始算
struct FocusEvent: Equatable {
    var at: Date
    var done: Exercise               // 打完勾之后的样子
    var doneIndex: Int
    var text: String                 // 飞进组里的「135×8」
    var record: String?              // 「新纪录，比上次多 5 kg」
    var switches: Bool               // 这是最后一组，后面换动作
}

struct FocusActions {
    var minimize: () -> Void
    var finish: () -> Void
    var complete: () -> Void
    var setWeight: (Double) -> Void  // 显示单位
    var setReps: (Int) -> Void
    var tapWeight: () -> Void
    var tapReps: () -> Void
    var swap: () -> Void
    var replace: () -> Void
    var warmUp: () -> Void
    var film: () -> Void
    var showAll: () -> Void
    var tapSet: (UUID) -> Void
    var bumpPlate: (Int, Int) -> Void
    var startTimed: () -> Void
    var stopTimed: () -> Void
}

struct FocusRecordView: View {
    let model: FocusModel
    let event: FocusEvent?
    let startedAt: Date
    let timedStart: Date?
    /// 手写板打开时整页上移，数字别被挡住
    var lifted = false
    let actions: FocusActions

    @ObservedObject private var rest = RestTimer.shared
    @Environment(\.colorScheme) private var scheme

    @State private var shown: FocusModel
    @State private var live = false
    @State private var liveTask: Task<Void, Never>? = nil
    @State private var switchTask: Task<Void, Never>? = nil
    @State private var leaving: Exercise? = nil      // 换动作时正往左滑走的那排组
    @State private var switchedAt: Date? = nil
    @State private var restEndedAt: Date? = nil
    @State private var lastLeft: Double = 0          // 休息被跳过时还剩多少，圆环从这里收
    @State private var weightUp = true
    @State private var repsUp = true

    static let switchDelay = 1.05

    init(model: FocusModel, event: FocusEvent?, startedAt: Date, timedStart: Date?, lifted: Bool = false, actions: FocusActions) {
        self.model = model
        self.event = event
        self.startedAt = startedAt
        self.timedStart = timedStart
        self.lifted = lifted
        self.actions = actions
        _shown = State(initialValue: model)
    }

    private var resting: Bool { rest.start != nil && rest.end != nil }

    var body: some View {
        GeometryReader { geo in
            let full = CGSize(width: geo.size.width, height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            let k = min(full.width / 440, full.height / 956, 1.3)
            TimelineView(.animation(paused: !live)) { ctx in
                page(k: k, now: ctx.date)
                    .frame(width: 440 * k, height: 956 * k)
                    .offset(y: lifted ? -150 * k : 0)
                    .animation(.spring(duration: 0.4, bounce: 0.05), value: lifted)
                    .frame(width: full.width, height: full.height)
            }
            .ignoresSafeArea()
        }
        .onChange(of: model) { old, new in
            weightUp = new.weightShown >= shown.weightShown
            repsUp = new.reps >= shown.reps
            let sameExercise = new.exercise.id == shown.exercise.id
            let sinceDone = event.map { Date().timeIntervalSince($0.at) } ?? 99
            guard !sameExercise, sinceDone < Self.switchDelay, event?.switches == true else {
                if !sameExercise { beginSwitch(from: shown.exercise) }
                switchTask?.cancel()
                shown = new
                return
            }
            // 做完最后一组：先看着绿条填满，再换到下一个动作
            switchTask?.cancel()
            switchTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.switchDelay - sinceDone))
                guard !Task.isCancelled else { return }
                beginSwitch(from: event?.done ?? old.exercise)
                shown = new
            }
        }
        .onChange(of: event) { _, e in
            if e != nil { run(for: 2.4) }
        }
        .onChange(of: resting) { was, isOn in
            if was, !isOn {
                restEndedAt = Date()
                run(for: 1.5)
            } else if isOn {
                restEndedAt = nil
            }
        }
        .onDisappear {
            liveTask?.cancel()
            switchTask?.cancel()
        }
    }

    private func beginSwitch(from ex: Exercise) {
        leaving = ex
        switchedAt = Date()
        run(for: 1.2)
    }

    /// 只在有动画的时候逐帧重画，平时停住
    private func run(for seconds: Double) {
        guard !Motion.reduce else { return }
        live = true
        liveTask?.cancel()
        liveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            live = false
            leaving = nil
        }
    }

    // MARK: 一帧

    private struct Clock {
        var el: Double       // 点完成后过了几秒（不在动画里 = 99）
        var e: Double        // 休息结束后过了几秒（不在动画里 = 99）
        var sw: Double       // 换动作后过了几秒
        var calm: Double     // 记录状态的元素露出多少
    }

    private func clock(_ now: Date) -> Clock {
        func since(_ d: Date?) -> Double {
            guard live, let d else { return 99 }
            return max(0, now.timeIntervalSince(d))
        }
        let el = since(event?.at), e = since(restEndedAt)
        let calm = resting ? 1 - RecCurve.ease(el / 0.28) : RecCurve.ease((e - 0.24) / 0.34)
        return Clock(el: el, e: e, sw: since(switchedAt), calm: calm)
    }

    @ViewBuilder
    private func page(k: CGFloat, now: Date) -> some View {
        let c = clock(now)
        ZStack(alignment: .topLeading) {
            Color.clear
            topBar(k)
            figure(k, c)
            restLayer(k, c)
            replaceHint(k, c)
            titles(k, c)
            pills(k, c)
            numbers(k, c)
            chips(k, c)
            restButtons(k, c)
            mainButton(k, c)
            ghost(k, c)
        }
        .frame(width: 440 * k, height: 956 * k, alignment: .topLeading)
    }

    // MARK: 顶部

    private func topBar(_ k: CGFloat) -> some View {
        HStack(spacing: 0) {
            GlassCircleButton(systemName: "chevron.down", size: 44, iconSize: 17) {
                Haptic.tap()
                actions.minimize()
            }
            .accessibilityLabel(Text("Minimize"))
            .accessibilityIdentifier("focusMinimizeButton")
            .frame(width: 84, alignment: .leading)
            Spacer(minLength: 4)
            TimelineView(.periodic(from: startedAt, by: 60)) { ctx in
                let min = max(1, Int(ctx.date.timeIntervalSince(startedAt) / 60) + 1)
                HStack(spacing: 8) {
                    Text("Exercise \(shown.exerciseNumber) / \(shown.exerciseCount)")
                        .fontWeight(.semibold)
                        .contentTransition(.numericText())
                    Text("Minute \(min)")
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 15))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            GlassCapsuleButton(height: 44, horizontalPadding: 18) {
                Haptic.tap()
                actions.finish()
            } label: {
                Text("End").font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary)
            }
            .accessibilityIdentifier("focusFinishButton")
            .frame(width: 84, alignment: .trailing)
        }
        .padding(.horizontal, 16 * k)
        .frame(width: 440 * k, height: 44)
        .offset(y: 64 * k)
        .zIndex(20)
    }

    // MARK: 小人

    private func figure(_ k: CGFloat, _ c: Clock) -> some View {
        let s = resting ? RecCurve.mix(1, 0.9, RecCurve.spring(c.el, 0.35)) : RecCurve.mix(0.9, 1, RecCurve.spring(c.e - 0.24, 0.55, 0.16))
        return ExerciseLoop(name: shown.exercise.name, floating: true, playing: !resting)
            .frame(width: 340 * k, height: 340 * k)
            .id(shown.exercise.name)
            .scaleEffect(s)
            .opacity(c.calm)
            .offset(x: 50 * k, y: 108 * k)
            .allowsHitTesting(false)
    }

    /// 没有动画的动作：在小人的位置给一个入口，换成动作库的
    @ViewBuilder
    private func replaceHint(_ k: CGFloat, _ c: Clock) -> some View {
        if shown.needsArt, !resting, !model.allDone {
            chip(String(localized: "Use a Library Exercise"), "focusReplaceButton", actions.replace)
                .frame(width: 440 * k)
                .offset(y: 384 * k)
                .opacity(c.calm)
                .allowsHitTesting(c.calm > 0.9)
        }
    }

    // MARK: 休息圈

    @ViewBuilder
    private func restLayer(_ k: CGFloat, _ c: Clock) -> some View {
        if let s = rest.start, let e = rest.end {
            RestRing(start: s, end: e, drawFrom: live ? event?.at : nil, scale: k)
                .frame(width: 300 * k, height: 300 * k)
                .offset(x: 70 * k, y: 120 * k)
                .transition(.identity)
                .onDisappear { lastLeft = RecCurve.clamp(e.timeIntervalSinceNow / max(1, e.timeIntervalSince(s))) }
        } else if c.e < 0.3 {
            // 结束：圆环淡掉，剩下的弧收回顶点
            let o = 1 - RecCurve.ease(c.e / 0.22)
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 20 * k)
                Circle()
                    .trim(from: 0, to: max(0.0001, lastLeft * o))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 20 * k, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 244 * k, height: 244 * k)
            .opacity(o)
            .frame(width: 300 * k, height: 300 * k)
            .offset(x: 70 * k, y: 120 * k)
        }
    }

    // MARK: 标题

    @ViewBuilder
    private func titles(_ k: CGFloat, _ c: Clock) -> some View {
        let switching = event?.switches == true
        if resting {
            let u = c.el >= 98 ? 1 : RecCurve.spring(c.el - (switching ? Self.switchDelay : 0.78), 0.45)
            if c.el < 0.3 {
                title(shown.exercise.displayName, shown.lastLine, .secondary, k).opacity(1 - RecCurve.ease(c.el / 0.2))
            }
            title(restTitle, restSubtitle.0, restSubtitle.1, k)
                .opacity(RecCurve.clamp(u))
                .offset(y: (1 - u) * 14 * k)
        } else {
            let u = c.e >= 98 ? 1 : RecCurve.spring(c.e - 0.28, 0.42)
            title(
                model.allDone ? String(localized: "All Done") : shown.exercise.displayName,
                model.allDone ? String(localized: "Every set is logged") : shown.lastLine,
                .secondary, k, ink: model.allDone ? nil : InkStore.has(shown.exercise.inkName)
            )
            .opacity(RecCurve.clamp(u))
            .offset(y: (1 - u) * 14 * k)
        }
    }

    private var restTitle: String {
        shown.setIndex == 0 && (event?.switches ?? true)
            ? String(localized: "Next, \(shown.exercise.displayName)")
            : String(localized: "Take a Breather")
    }

    private var restSubtitle: (String?, Color) {
        if let r = event?.record { return (r, Color(.systemGreen)) }
        let next = shown.bodyweight || shown.isTimed ? nil : "\(fmtNum(shown.weightShown)) \(shown.unit) × \(shown.reps)"
        return (next.map { String(localized: "Next set \($0)") } ?? shown.lastLine, .secondary)
    }

    private func title(_ a: String, _ b: String?, _ color: Color, _ k: CGFloat, ink: String? = nil) -> some View {
        VStack(spacing: 2 * k) {
            // 手写的动作名也显示原样笔迹
            if let ink {
                InkView(id: ink, height: 42 * k).accessibilityLabel(a)
            } else {
                Text(a)
                    .font(.system(size: 34 * k, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(b ?? " ")
                .font(.system(size: max(12, 15 * k), weight: color == .secondary ? .regular : .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 24 * k)
        .frame(width: 440 * k)
        .offset(y: 452 * k)
    }

    // MARK: 组

    @ViewBuilder
    private func pills(_ k: CGFloat, _ c: Clock) -> some View {
        if c.sw < 0.75, let old = leaving {
            pillRow(old, current: nil, anim: nil, k: k,
                    dx: { -260 * RecCurve.ease((c.sw - Double($0) * 0.03) / 0.4) },
                    op: { 1 - RecCurve.ease((c.sw - Double($0) * 0.03) / 0.28) })
            pillRow(shown.exercise, current: shown.setIndex, anim: nil, k: k,
                    dx: { (1 - RecCurve.spring(c.sw - 0.3 - Double($0) * 0.05, 0.5, 0.1)) * 220 },
                    op: { RecCurve.clamp(RecCurve.spring(c.sw - 0.3 - Double($0) * 0.05, 0.5, 0.1) * 1.2) })
        } else {
            let hold = event?.switches == true && shown.exercise.id == event?.done.id
            let ex = hold ? (event?.done ?? shown.exercise) : shown.exercise
            let here = event?.done.id == ex.id && c.el < 2 ? event?.doneIndex : nil
            pillRow(ex, current: hold || model.allDone ? nil : shown.setIndex, anim: here.map { ($0, c.el) }, k: k, dx: { _ in 0 }, op: { _ in 1 })
        }
    }

    private func pillRow(
        _ ex: Exercise, current: Int?, anim: (index: Int, t: Double)?, k: CGFloat,
        dx: @escaping (Int) -> Double, op: @escaping (Int) -> Double
    ) -> some View {
        let n = max(1, ex.sets.count)
        let gap: CGFloat = n > 6 ? 4 : 8
        let w = (408 - gap * CGFloat(n - 1)) / CGFloat(n)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(ex.sets.enumerated()), id: \.element.id) { i, s in
                let slot: CGFloat = 16 + CGFloat(i) * (w + gap)
                let shift = CGFloat(dx(i))
                pill(ex, i, s, isCurrent: i == current, t: anim?.index == i ? anim?.t : nil, currentIn: anim.map { RecCurve.spring($0.t - 0.5, 0.4) } ?? 1, width: w * k, k: k)
                    .opacity(op(i))
                    .offset(x: (slot + shift) * k, y: 536 * k)
            }
        }
        .frame(width: 440 * k, height: 956 * k, alignment: .topLeading)
    }

    private func pill(_ ex: Exercise, _ i: Int, _ s: SetRow, isCurrent: Bool, t: Double?, currentIn: Double, width: CGFloat, k: CGFloat) -> some View {
        let fill = s.isDone ? (t.map { RecCurve.ease(($0 - 0.2) / 0.2) } ?? 1) : 0
        let bounce: Double = t.map { $0 < 0.26 ? 0 : 0.13 * exp(-($0 - 0.26) * 8) * sin(($0 - 0.26) * 13) } ?? 0
        let textIn = t.map { RecCurve.clamp(($0 - 0.36) / 0.08) } ?? 1
        let ord = SetRow.displayLabel(at: i, in: ex.sets)
        let compact = ex.sets.count > 5
        let plain = ord == "W" ? String(localized: "Warm-up") : (ord == "D" ? String(localized: "Drop") : (compact ? ord : String(localized: "Set \(ord)")))
        return Button {
            Haptic.tap()
            actions.tapSet(s.id)
        } label: {
            ZStack {
                Capsule().fill(Color.primary.opacity(0.08))
                if isCurrent {
                    Capsule().fill(Theme.accent.opacity(scheme == .dark ? 0.24 : 0.12)).opacity(currentIn)
                    Capsule().strokeBorder(Theme.accent, lineWidth: 1.8).opacity(currentIn)
                }
                if fill > 0 {
                    Capsule().fill(Color(.systemGreen))
                        .mask { Circle().frame(width: width * 1.25 * fill, height: width * 1.25 * fill) }
                }
                if s.isDone {
                    if !compact, InkStore.has(s.inkW) != nil || InkStore.has(s.inkR) != nil {
                        inkedSet(s, ex, k).opacity(textIn)
                    } else {
                        Text(Self.setText(s, ex)).foregroundStyle(.white).opacity(textIn)
                    }
                } else {
                    Text(plain).foregroundStyle(isCurrent ? Theme.accent : .secondary)
                }
            }
            .font(.system(size: max(12, 14 * k), weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .clipShape(Capsule())
            .frame(width: width, height: 38 * k)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .scaleEffect(1 + bounce)
        .accessibilityLabel(s.isDone ? Text("Set \(ord), \(Self.setText(s, ex))") : Text("Set \(ord)"))
    }

    /// 做完的组里也留原样笔迹，绿底上用白色
    private func inkedSet(_ s: SetRow, _ ex: Exercise, _ k: CGFloat) -> some View {
        HStack(spacing: 2) {
            if let id = InkStore.has(s.inkW) {
                InkView(id: id, height: 22 * k, tint: .white).id("\(id)-\(shown.inkTick)")
            } else {
                let w = WU.displayString(fromStoredKg: s.w, inLb: WU.lb(for: ex.name))
                if !w.isEmpty, w != "0" { Text(w).foregroundStyle(.white) }
            }
            if ex.isTimed == false, s.weight > 0 { Text("×").foregroundStyle(.white.opacity(0.8)) }
            if let id = InkStore.has(s.inkR) {
                InkView(id: id, height: 22 * k, tint: .white).id("\(id)-\(shown.inkTick)")
            } else {
                Text(s.r).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 6)
    }

    static func setText(_ s: SetRow, _ ex: Exercise) -> String {
        if ex.isTimed { return TimedExercise.text(TimedExercise.seconds(of: s)) }
        let w = WU.displayString(fromStoredKg: s.w, inLb: WU.lb(for: ex.name))
        return w.isEmpty || w == "0" ? "\(s.r)" : "\(w)×\(s.r)"
    }

    /// 大数字飞进这一组
    @ViewBuilder
    private func ghost(_ k: CGFloat, _ c: Clock) -> some View {
        if let ev = event, c.el < 0.46 {
            let n = max(1, ev.done.sets.count)
            let gap: CGFloat = n > 6 ? 4 : 8
            let w = (408 - gap * CGFloat(n - 1)) / CGFloat(n)
            let u = RecCurve.spring(c.el - 0.01, 0.4)
            let x = RecCurve.mix(190, Double(16 + CGFloat(ev.doneIndex) * (w + gap) + w / 2), u)
            let y = RecCurve.mix(644, 555, u) - sin(.pi * RecCurve.clamp(u)) * 14
            Text(ev.text)
                .font(.system(size: 14 * k, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(scheme == .light && c.el < 0.3 ? Color.black : .white)
                .fixedSize()
                .scaleEffect(RecCurve.mix(2.7, 1, u))
                .opacity(min(RecCurve.clamp((c.el - 0.05) / 0.07) * 0.95, 1 - RecCurve.clamp((c.el - 0.36) / 0.08)))
                .position(x: x * k, y: y * k)
                .allowsHitTesting(false)
        }
    }

    // MARK: 大数字 + 刻度

    @ViewBuilder
    private func numbers(_ k: CGFloat, _ c: Clock) -> some View {
        if model.allDone {
            EmptyView()
        } else if shown.isTimed {
            timedNumber(k)
        } else {
            HStack(spacing: 4 * k) {
                VStack(spacing: 8 * k) {
                    bigNumber(shown.bodyweight ? nil : fmtNum(shown.weightShown), unit: shown.unit, ink: shown.weightInk, k: k, up: weightUp, action: actions.tapWeight)
                        .accessibilityIdentifier("focusWeight")
                    if let cfg = shown.plateCfg {
                        plates(cfg, k)
                    } else {
                        RulerPicker(value: shown.weightShown, step: shown.weightStep, major: 4, tick: 14.4 * k, label: String(localized: "Weight"),
                                    valueText: "\(fmtNum(shown.weightShown)) \(shown.unit)") { actions.setWeight($0) }
                            .frame(width: 180 * k, height: 50 * k)
                    }
                }
                .frame(width: 200 * k)
                VStack(spacing: 8 * k) {
                    bigNumber("\(shown.reps)", unit: String(localized: "reps unit"), ink: shown.repsInk, k: k, up: repsUp, action: actions.tapReps)
                        .accessibilityIdentifier("focusReps")
                    RulerPicker(value: Double(shown.reps), step: 1, major: 5, tick: 14.4 * k, label: String(localized: "Reps"), valueText: "\(shown.reps)") {
                        actions.setReps(max(1, Int($0)))
                    }
                    .frame(width: 180 * k, height: 50 * k)
                }
                .frame(width: 200 * k)
            }
            .frame(width: 440 * k)
            .offset(y: 598 * k)
            // 休息时也能先把下一组的重量改好
            .id(shown.exercise.id)
            .transition(.identity)
        }
    }

    /// 手写过就显示原样笔迹，右边小字是认出来的数；没写过显示大数字
    private func bigNumber(_ text: String?, unit: String, ink: String?, k: CGFloat, up: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 5 * k) {
                if let ink {
                    HStack(alignment: .bottom, spacing: 6 * k) {
                        InkView(id: ink, height: 62 * k).id("\(ink)-\(shown.inkTick)")
                            .frame(maxWidth: 124 * k)
                        Text(text.map { "\($0) \(unit)" } ?? unit)
                            .font(.system(size: max(12, 15 * k), weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                } else if let text {
                    RollingDigits(text: text, size: 60 * k, up: up)
                    Text(unit).font(.system(size: max(12, 17 * k), weight: .medium)).foregroundStyle(.secondary)
                } else {
                    Text("Bodyweight").font(.system(size: 34 * k, weight: .bold))
                }
            }
            .frame(height: 76 * k)
            // 小铅笔：点这里能手写
            .overlay(alignment: .topTrailing) {
                if shown.handwriting && ink == nil {
                    Image(systemName: "pencil.line")
                        .font(.system(size: max(12, 14 * k), weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .offset(x: 16 * k, y: 10 * k)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(shown.handwriting ? Text("Tap to Write by Hand") : Text("Tap to Type"))
    }

    private func plates(_ cfg: PlateCfg, _ k: CGFloat) -> some View {
        let p = shown.exercise.sets.indices.contains(shown.setIndex) ? (shown.exercise.sets[shown.setIndex].p ?? []) : []
        return HStack(spacing: 10 * k) {
            ForEach(0..<cfg.pegs, id: \.self) { i in
                VStack(spacing: 2) {
                    HStack(spacing: 6 * k) {
                        Button { actions.bumpPlate(i, -1) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.tertiary) }
                        Text("\(i < p.count ? p[i] : 0)").font(.system(size: 17 * k, weight: .semibold)).monospacedDigit().frame(minWidth: 16 * k)
                        Button { actions.bumpPlate(i, 1) } label: { Image(systemName: "plus.circle.fill").foregroundStyle(.primary) }
                    }
                    .font(.system(size: 24 * k))
                    Text(cfg.labels[i]).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(height: 50 * k)
        .minimumScaleFactor(0.7)
    }

    private func timedNumber(_ k: CGFloat) -> some View {
        VStack(spacing: 8 * k) {
            if let t0 = timedStart {
                TimelineView(.periodic(from: t0, by: 1)) { ctx in
                    RollingDigits(text: RecCurve.clock(max(0, Int(ctx.date.timeIntervalSince(t0) + 0.02))), size: 60 * k)
                }
                .frame(height: 76 * k)
                Text("Target \(TimedExercise.text(Double(shown.reps)))").font(.system(size: 15)).foregroundStyle(.secondary)
                    .frame(height: 50 * k, alignment: .top)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 5 * k) {
                    RollingDigits(text: "\(shown.reps)", size: 60 * k, up: repsUp)
                    Text("sec").font(.system(size: max(12, 17 * k), weight: .medium)).foregroundStyle(.secondary)
                }
                .frame(height: 76 * k)
                RulerPicker(value: Double(shown.reps), step: 5, major: 6, tick: 14.4 * k, label: String(localized: "Seconds"), valueText: "\(shown.reps)") {
                    actions.setReps(max(5, Int($0)))
                }
                .frame(width: 300 * k, height: 50 * k)
            }
        }
        .frame(width: 440 * k)
        .offset(y: 598 * k)
    }

    // MARK: 三个小按钮

    private func chips(_ k: CGFloat, _ c: Clock) -> some View {
        // 小屏或英文放不下时可以横着滑
        ViewThatFits(in: .horizontal) {
            chipRow
            ScrollView(.horizontal, showsIndicators: false) { chipRow.padding(.horizontal, 16) }
        }
        .frame(width: 440 * k)
        .offset(y: (764 + (1 - c.calm) * 8) * k)
        .opacity(c.calm)
        .allowsHitTesting(c.calm > 0.9)
    }

    private var chipRow: some View {
        HStack(spacing: 8) {
            if !model.allDone {
                if shown.canSwap { chip(String(localized: "Swap"), "focusSwapButton", actions.swap) }
                if shown.canWarmUp || shown.hasOpenWarmUp {
                    chip(shown.hasOpenWarmUp ? String(localized: "Skip Warm-up") : String(localized: "Warm-up"), "focusWarmUpButton", actions.warmUp)
                }
                if shown.canFilm {
                    chip(shown.hasBar ? String(localized: "Bar Path") : String(localized: "Film Set"), "focusFilmButton", actions.film)
                }
            }
            chip(String(localized: "All Exercises"), "focusAllButton", actions.showAll)
        }
    }

    private func chip(_ t: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Text(t)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier(id)
    }

    // MARK: 休息时的三个按钮

    @ViewBuilder
    private func restButtons(_ k: CGFloat, _ c: Clock) -> some View {
        if resting || c.e < 0.3 {
            HStack(spacing: 8 * k) {
                restButton(String(localized: "−15 s"), 0, k, c) { adjust(-15) }
                restButton(String(localized: "Skip Rest"), 1, k, c) { Haptic.tap(); rest.stop() }
                restButton(String(localized: "+15 s"), 2, k, c) { adjust(15) }
            }
            .frame(width: 408 * k)
            .offset(x: 16 * k, y: 838 * k)
            .allowsHitTesting(resting)
        }
    }

    /// 加减过的时间记到这个动作上，下一组直接用
    private func adjust(_ d: Int) {
        rest.add(d)
        guard let s = rest.start, let e = rest.end else { return }
        RestPrefs.remember(Int(e.timeIntervalSince(s).rounded()), for: rest.currentExercise)
    }

    private func restButton(_ t: String, _ i: Int, _ k: CGFloat, _ c: Clock, _ action: @escaping () -> Void) -> some View {
        let u = RecCurve.spring(c.el - 0.36 - Double(abs(i - 1)) * 0.04, 0.5, 0.14) * (resting ? 1 : 1 - RecCurve.ease(c.e / 0.2))
        return Button(action: action) {
            Text(t)
                .font(.system(size: 17 * k, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 64 * k)
                .background(
                    Capsule().fill(scheme == .dark ? Theme.darkCardBase : .white)
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .opacity(RecCurve.clamp(u))
        .offset(y: (1 - u) * 26 * k)
    }

    // MARK: 大按钮 ↔ 圆点

    private var buttonTitle: String {
        if model.allDone { return String(localized: "Finish and See Summary") }
        if shown.isTimed { return timedStart == nil ? String(localized: "Start Timer") : String(localized: "Stop and Log") }
        if shown.setLabel == "W" { return String(localized: "Warm-up Done") }
        if shown.setLabel == "D" { return String(localized: "Drop Set Done") }
        return String(localized: "Complete Set \(shown.setLabel)")
    }

    private struct Blob {
        var w = 408.0, h = 64.0, y = 870.0, sx = 1.0, sy = 1.0, text = 1.0
        var visible = true
    }

    private func blob(_ c: Clock) -> Blob {
        let top = 148.0
        var b = Blob()
        if resting {
            guard c.el < 0.6 else { b.visible = false; return b }
            let v = RecCurve.clamp((c.el - 0.24) / 0.36)
            let fy = 1 - pow(1 - v, 2.2)
            let vv = v > 0 && v < 1 ? 1 - v : 0
            b.h = RecCurve.mix(64, 20, RecCurve.ease((c.el - 0.16) / 0.24))
            b.w = RecCurve.mix(408, b.h, RecCurve.ease(c.el / 0.3))
            b.y = RecCurve.mix(870, top, fy)
            b.text = 1 - RecCurve.clamp(c.el / 0.1)
            b.sx = 1 - 0.3 * vv
            b.sy = 1 + 1.1 * vv
        } else if c.e < 98 {
            let v = RecCurve.clamp((c.e - 0.06) / 0.38)
            let im = c.e - 0.44
            b.h = im < 0 ? RecCurve.mix(20, 30, v) : RecCurve.mix(30, 64, RecCurve.spring(im, 0.34, 0.1))
            b.w = max(b.h, im < 0.03 ? b.h : RecCurve.mix(b.h, 408, RecCurve.spring(im - 0.03, 0.5, 0.16)))
            b.y = RecCurve.mix(top, 870, v * v)
            b.text = RecCurve.ease((im - 0.16) / 0.2)
            if im < 0 { b.sx = 1 - 0.25 * v; b.sy = 1 + 0.7 * v }
        }
        return b
    }

    @ViewBuilder
    private func mainButton(_ k: CGFloat, _ c: Clock) -> some View {
        let b = blob(c)
        if b.visible {
            Button {
                if model.allDone { Haptic.tap(.medium); actions.finish() }
                else if shown.isTimed { timedStart == nil ? actions.startTimed() : actions.stopTimed() }
                else { actions.complete() }
            } label: {
                Text(buttonTitle)
                    .font(.system(size: 20 * k, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Skin.current.ink)
                    .opacity(b.text)
                    .fixedSize(horizontal: b.w < 300, vertical: false)
                    .frame(width: b.w * k, height: b.h * k)
                    .background(Capsule().fill(Theme.accent))
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(RecPress())
            .scaleEffect(x: b.sx, y: b.sy)
            .position(x: 220 * k, y: b.y * k)
            .disabled(resting || c.e < 0.6 || (live && event?.switches == true && c.el < Self.switchDelay))
            .accessibilityIdentifier("focusCompleteButton")
        }
    }
}

/// 按下去缩到 .955，松手弹回
private struct RecPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.955 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : .spring(duration: 0.35, bounce: 0.3), value: configuration.isPressed)
    }
}

/// 换动作：先做下一个 / 同部位能替的 / 从动作库选。只改这一次，做完的组留在原来的动作里
struct SwapExerciseSheet: View {
    let currentName: String
    let nextName: String?
    let alternatives: [LibEx]
    let onDoNext: () -> Void
    let onPick: (String) -> Void
    let onBrowse: () -> Void
    /// 自己写的动作才有：以后都换成动作库的
    var onReplace: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let nextName {
                        Button {
                            Haptic.tap()
                            dismiss()
                            onDoNext()
                        } label: {
                            row(name: nextName, title: String(localized: "Do \(DataVocab.exercise(nextName)) First"),
                                sub: String(localized: "Come back to \(DataVocab.exercise(currentName)) after"))
                                .padding(12)
                                .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("swapDoNextFirst")
                    }
                    if let onReplace {
                        Button {
                            Haptic.tap()
                            dismiss()
                            onReplace()
                        } label: {
                            ReplaceEntryRow(title: String(localized: "Replace with a Library Exercise"), sub: String(localized: "For good, past workouts come along"))
                        }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("swapReplaceForGood")
                    }
                    if !alternatives.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Same Muscle").font(.system(size: 17, weight: .semibold)).padding(.bottom, 8)
                            ForEach(alternatives) { x in
                                if x.id != alternatives.first?.id { GlassDivider(inset: 68) }
                                Button {
                                    Haptic.tap()
                                    dismiss()
                                    onPick(x.name)
                                } label: {
                                    row(name: x.name, title: x.displayName, sub: x.displayEquip).padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    }
                    Button {
                        Haptic.tap()
                        dismiss()
                        onBrowse()
                    } label: {
                        Text("Pick from Library").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(PageBackground())
            .navigationTitle(Text("Swap Exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(name: String, title: String, sub: String) -> some View {
        HStack(spacing: 12) {
            ExercisePoster(name: name)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                Text(sub).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
