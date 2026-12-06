import SwiftUI
import WebKit

// MARK: - 像素大队长陪练：动画用透明 WKWebView 承载，手势和气泡都在原生界面做

enum PetState: String {
    case idle, walking, thinking, speaking, lifting, sleeping, lying, flexing, jumping
}

// 纯函数逻辑：吸附、随机不重复动作、空闲趴下判定、位置编解码（方便单元测试）
struct PetLogic {
    static let tapActions: [PetState] = [.lifting, .flexing, .jumping]
    static let actionDuration: [PetState: Double] = [
        .lifting: 1.6,
        .flexing: 1.2,
        .jumping: 1.0,
    ]
    static let idleToLieSeconds: TimeInterval = 8
    static let edgeInset: CGFloat = 6

    static func snap(point: CGPoint, petSize: CGSize, bounds: CGRect, minY: CGFloat, maxY: CGFloat) -> (leading: Bool, yRatio: CGFloat) {
        let leading = point.x < bounds.midX
        let halfH = petSize.height / 2
        let lo = minY + halfH
        let hi = max(lo, maxY - halfH)
        let clampedY = min(max(point.y, lo), hi)
        let span = hi - lo
        let ratio: CGFloat = span > 0 ? (clampedY - lo) / span : 1
        return (leading, min(max(ratio, 0), 1))
    }

    static func position(leading: Bool, yRatio: CGFloat, petSize: CGSize, bounds: CGRect,
                         minY: CGFloat, maxY: CGFloat, edgeInset: CGFloat = edgeInset) -> CGPoint {
        let halfW = petSize.width / 2
        let halfH = petSize.height / 2
        let x = leading ? (bounds.minX + edgeInset + halfW) : (bounds.maxX - edgeInset - halfW)
        let lo = minY + halfH
        let hi = max(lo, maxY - halfH)
        let r = min(max(yRatio, 0), 1)
        let y = lo + (hi - lo) * r
        return CGPoint(x: x, y: y)
    }

    static func clampDrag(point: CGPoint, petSize: CGSize, bounds: CGRect, minY: CGFloat, maxY: CGFloat) -> CGPoint {
        let halfW = petSize.width / 2
        let halfH = petSize.height / 2
        let minX = bounds.minX + halfW
        let maxX = max(minX, bounds.maxX - halfW)
        let lo = minY + halfH
        let hi = max(lo, maxY - halfH)
        return CGPoint(
            x: min(max(point.x, minX), maxX),
            y: min(max(point.y, lo), hi)
        )
    }

    static func nextAction(after last: PetState?, random: Double) -> PetState {
        let pool = tapActions.filter { $0 != last }
        let choices = pool.isEmpty ? tapActions : pool
        let clamped = min(max(random, 0), 0.999999999)
        let idx = Int(clamped * Double(choices.count))
        return choices[min(idx, choices.count - 1)]
    }

    static func shouldLie(lastActivity: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastActivity) >= idleToLieSeconds
    }

    static func encodePos(leading: Bool, yRatio: CGFloat) -> String {
        let r = min(max(yRatio, 0), 1)
        return "\(leading ? "L" : "R"),\(String(format: "%.4f", r))"
    }

    static func decodePos(_ raw: String) -> (leading: Bool, yRatio: CGFloat) {
        let parts = raw.split(separator: ",")
        guard parts.count == 2, let y = Double(parts[1]) else {
            return (false, 1)
        }
        return (parts[0] == "L", min(max(CGFloat(y), 0), 1))
    }
}

@MainActor
final class PetBus: ObservableObject {
    static let shared = PetBus()
    static let enabledKey = "xt.coach.pet"     // 我 → 大队长 → 训练页显示像素大队长
    static let posKey = "xt.coach.pet.pos"     // 吸附的左/右 + 纵向比例（0~1）

    @Published var state: PetState = .idle
    @Published var bubble: String? = nil
    @Published var facingLeft = false

    private(set) var lastActivity = Date()
    private var isDragging = false
    private var isCheering = false
    private var playingAction = false
    private var lyingTransition = false
    private var lastTapAction: PetState? = nil
    private var actionQueue: [PetState] = []

    private var resetTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?

    func touch() {
        lastActivity = Date()
        if lyingTransition {
            actionTask?.cancel()
            actionTask = nil
            lyingTransition = false
        }
    }

    func set(_ s: PetState) {
        touch()
        resetTask?.cancel()
        resetTask = nil
        actionTask?.cancel()
        actionTask = nil
        actionQueue.removeAll()
        playingAction = false
        isCheering = false
        facingLeft = false
        state = s
    }

    // 点一下小人：随机做一个不重复动作（举铁 / 秀肌肉 / 原地跳），连点最多排 2 个
    func tap() {
        touch()
        Haptic.tap()
        let prev = actionQueue.last ?? lastTapAction
        let next = PetLogic.nextAction(after: prev, random: Double.random(in: 0..<1))

        if playingAction {
            if actionQueue.count < 2 {
                actionQueue.append(next)
            }
            return
        }

        if isCheering {
            resetTask?.cancel()
            resetTask = nil
            isCheering = false
            withAnimation(.easeOut(duration: 0.2)) { bubble = nil }
        }

        let wasLying = (state == .lying)
        lastTapAction = next
        playingAction = true
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            if wasLying {
                self.facingLeft = false
                self.state = .idle
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
            }
            var current: PetState? = next
            while let act = current {
                guard !Task.isCancelled else { return }
                self.lastTapAction = act
                self.facingLeft = false
                self.state = act
                self.lastActivity = Date()
                let dur = PetLogic.actionDuration[act] ?? 1.2
                try? await Task.sleep(nanoseconds: UInt64(dur * 1_000_000_000))
                guard !Task.isCancelled else { return }
                if !self.actionQueue.isEmpty {
                    current = self.actionQueue.removeFirst()
                } else {
                    current = nil
                }
            }
            self.playingAction = false
            self.actionTask = nil
            self.lastActivity = Date()
            if !self.isDragging && !self.isCheering {
                self.state = .idle
            }
        }
    }

    func beginDrag() {
        touch()
        actionTask?.cancel()
        actionTask = nil
        actionQueue.removeAll()
        playingAction = false
        lyingTransition = false
        if isCheering {
            resetTask?.cancel()
            resetTask = nil
            isCheering = false
            bubble = nil
        }
        isDragging = true
        state = .walking
    }

    func updateDrag(dx: CGFloat) {
        touch()
        if dx < -1 {
            facingLeft = true
        } else if dx > 1 {
            facingLeft = false
        }
    }

    func endDrag() {
        isDragging = false
        facingLeft = false
        touch()
        if !playingAction && !isCheering {
            state = .idle
        }
    }

    // 举铁 + 说一句，过几秒回到待机，之后 8 秒无互动再趴下
    func cheer(_ text: String, seconds: Double = 3.2) {
        touch()
        resetTask?.cancel()
        actionTask?.cancel()
        actionTask = nil
        actionQueue.removeAll()
        playingAction = false
        lyingTransition = false
        facingLeft = false
        isCheering = true
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            state = .lifting
            bubble = text
        }
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.isCheering = false
            self.lastActivity = Date()
            withAnimation(.easeOut(duration: 0.25)) {
                self.bubble = nil
                if !self.isDragging && !self.playingAction {
                    self.state = .idle
                }
            }
        }
    }

    func say(_ text: String, seconds: Double = 3) {
        touch()
        resetTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { bubble = text }
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.bubble = nil }
        }
    }

    // 仅训练页浮窗展示时开启 1 秒空闲检查；视图消失时取消
    func startIdleWatch() {
        touch()
        if state == .lying {
            state = .idle
        }
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.checkIdle()
            }
        }
    }

    func stopIdleWatch() {
        idleTask?.cancel()
        idleTask = nil
        if lyingTransition || playingAction {
            actionTask?.cancel()
            actionTask = nil
            actionQueue.removeAll()
            playingAction = false
            lyingTransition = false
        }
        if isDragging {
            isDragging = false
            facingLeft = false
        }
        if state == .lying || state == .walking || state == .flexing || state == .jumping {
            state = .idle
        }
    }

    private func checkIdle() {
        guard !isDragging, !playingAction, !isCheering, !lyingTransition else { return }
        guard state != .lying, state != .thinking, state != .speaking else { return }
        guard PetLogic.shouldLie(lastActivity: lastActivity, now: Date()) else { return }

        lyingTransition = true
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            self.facingLeft = false
            self.state = .idle
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self.lyingTransition = false
            self.actionTask = nil
            if !self.isDragging && !self.playingAction && !self.isCheering
                && PetLogic.shouldLie(lastActivity: self.lastActivity, now: Date()) {
                self.facingLeft = false
                self.state = .lying
            }
        }
    }

    static var setLines: [String] {
        [
            String(localized: "Nice set!"),
            String(localized: "Control the eccentric"),
            String(localized: "Grab some water between sets"),
            String(localized: "Form comes first"),
            String(localized: "Don't hold your breath too long"),
            String(localized: "Pain-free training comes first!"),
            String(localized: "Good feel matters, progressive overload too"),
        ]
    }
}

// 像素小人本体
struct PixelPet: UIViewRepresentable {
    var state: PetState
    var size: CGFloat = 76
    var autonomy = true
    var facingLeft = false

    func makeCoordinator() -> Coord { Coord() }

    private func makeSpec(context: Context) -> Coord.Spec {
        let reduce = Motion.reduce || context.environment.accessibilityReduceMotion
        return Coord.Spec(
            state: state,
            size: Int(size),
            autonomy: autonomy && !reduce,
            facingLeft: facingLeft,
            isDark: context.environment.colorScheme == .dark,
            reduceMotion: reduce
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.suppressesIncrementalRendering = true
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.isOpaque = false
        v.backgroundColor = .clear
        v.scrollView.backgroundColor = .clear
        v.scrollView.isScrollEnabled = false
        v.scrollView.contentInsetAdjustmentBehavior = .never
        v.isUserInteractionEnabled = false        // 手势全部交给原生 SwiftUI
        v.accessibilityElementsHidden = true      // 读屏由原生视图负责
        v.isAccessibilityElement = false
        v.navigationDelegate = context.coordinator
        context.coordinator.want = makeSpec(context: context)
        if let url = Bundle.main.url(forResource: "coach-pet", withExtension: "html") {
            v.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {
        context.coordinator.want = makeSpec(context: context)
        context.coordinator.apply(v)
    }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coord) {
        v.stopLoading()
        v.navigationDelegate = nil
    }

    final class Coord: NSObject, WKNavigationDelegate {
        struct Spec: Equatable {
            var state: PetState
            var size: Int
            var autonomy: Bool
            var facingLeft: Bool
            var isDark: Bool
            var reduceMotion: Bool
        }

        var want = Spec(state: .idle, size: 76, autonomy: true, facingLeft: false, isDark: false, reduceMotion: false)
        private var ready = false
        private var shown: Spec? = nil

        func webView(_ v: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            shown = nil
            apply(v)
        }

        func apply(_ v: WKWebView) {
            guard ready, shown != want else { return }
            let prev = shown
            shown = want
            var cmds: [String] = []
            if prev?.size != want.size { cmds.append("xtSize(\(want.size))") }
            if prev?.autonomy != want.autonomy { cmds.append("xtAuto(\(want.autonomy ? "true" : "false"))") }
            if prev?.isDark != want.isDark { cmds.append("xtTheme(\(want.isDark ? "true" : "false"))") }
            if prev?.reduceMotion != want.reduceMotion { cmds.append("xtReduce(\(want.reduceMotion ? "true" : "false"))") }
            if prev?.state != want.state { cmds.append("xtState('\(want.state.rawValue)')") }
            if prev?.facingLeft != want.facingLeft || prev?.state != want.state {
                cmds.append("xtFace(\(want.facingLeft ? "true" : "false"))")
            }
            guard !cmds.isEmpty else { return }
            v.evaluateJavaScript(cmds.joined(separator: ";"), completionHandler: nil)
        }
    }
}

// 原生气泡：白底/夜间深底的小圆角卡片，跟系统风格一致
struct PetBubble: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(2)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// 训练页可拖动陪练：能拖靠边、点一下随机做动作、8 秒无互动趴着
struct FloatingPet: View {
    static let petSize = CGSize(width: 72, height: 72)

    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 8

    @ObservedObject var bus = PetBus.shared
    @AppStorage(PetBus.posKey) private var posRaw = ""
    @State private var dragPos: CGPoint? = nil
    @State private var dragStartCenter: CGPoint = .zero
    @State private var lastDragX: CGFloat = 0
    @State private var dragging = false
    @State private var lastDragEndedAt: Date = .distantPast

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > 0 && geo.size.height > 0 {
                let bounds = CGRect(origin: .zero, size: geo.size)
                let minY = max(0, topInset)
                let maxY = max(minY + Self.petSize.height, bounds.height - bottomInset)
                let saved = PetLogic.decodePos(posRaw)
                let anchor = PetLogic.position(
                    leading: saved.leading,
                    yRatio: saved.yRatio,
                    petSize: Self.petSize,
                    bounds: bounds,
                    minY: minY,
                    maxY: maxY
                )
                let pos = dragPos ?? anchor

                ZStack {
                    if let b = bus.bubble, !dragging {
                        let onRight = pos.x >= bounds.midX
                        let maxW = min(220, max(120, onRight
                            ? (pos.x - Self.petSize.width / 2 - 12)
                            : (bounds.width - pos.x - Self.petSize.width / 2 - 12)))
                        PetBubble(text: b)
                            .frame(width: maxW, alignment: onRight ? .trailing : .leading)
                            .position(
                                x: onRight
                                    ? (pos.x - Self.petSize.width / 2 - 6 - maxW / 2)
                                    : (pos.x + Self.petSize.width / 2 + 6 + maxW / 2),
                                y: max(minY + 28, pos.y - 18)
                            )
                            .allowsHitTesting(false)
                            .transition(.scale(scale: 0.6, anchor: onRight ? .bottomTrailing : .bottomLeading).combined(with: .opacity))
                    }

                    PixelPet(state: bus.state, size: 64, facingLeft: bus.facingLeft)
                        .frame(width: Self.petSize.width, height: Self.petSize.height)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Coach, tap for an action or drag to move")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { bus.tap() }
                        .gesture(
                            DragGesture(minimumDistance: 6, coordinateSpace: .named("petStage"))
                                .onChanged { value in
                                    if !dragging {
                                        dragging = true
                                        dragStartCenter = anchor
                                        lastDragX = value.location.x
                                        bus.beginDrag()
                                    }
                                    let raw = CGPoint(
                                        x: dragStartCenter.x + value.translation.width,
                                        y: dragStartCenter.y + value.translation.height
                                    )
                                    dragPos = PetLogic.clampDrag(
                                        point: raw,
                                        petSize: Self.petSize,
                                        bounds: bounds,
                                        minY: minY,
                                        maxY: maxY
                                    )
                                    let dx = value.location.x - lastDragX
                                    if abs(dx) > 1 {
                                        bus.updateDrag(dx: dx)
                                        lastDragX = value.location.x
                                    }
                                }
                                .onEnded { value in
                                    let raw = CGPoint(
                                        x: dragStartCenter.x + value.translation.width,
                                        y: dragStartCenter.y + value.translation.height
                                    )
                                    let snapped = PetLogic.snap(
                                        point: raw,
                                        petSize: Self.petSize,
                                        bounds: bounds,
                                        minY: minY,
                                        maxY: maxY
                                    )
                                    let applySnap = {
                                        posRaw = PetLogic.encodePos(leading: snapped.leading, yRatio: snapped.yRatio)
                                        dragPos = nil
                                        dragging = false
                                    }
                                    lastDragEndedAt = Date()
                                    if Motion.reduce {
                                        applySnap()
                                    } else {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) {
                                            applySnap()
                                        }
                                    }
                                    bus.endDrag()
                                }
                        )
                        .simultaneousGesture(
                            TapGesture().onEnded {
                                guard !dragging, Date().timeIntervalSince(lastDragEndedAt) > 0.15 else { return }
                                bus.tap()
                            }
                        )
                        .position(x: pos.x, y: pos.y)
                }
            }
        }
        .coordinateSpace(name: "petStage")
        .onAppear { bus.startIdleWatch() }
        .onDisappear {
            if dragging {
                dragging = false
                dragPos = nil
                bus.endDrag()
            }
            bus.stopIdleWatch()
        }
    }
}
