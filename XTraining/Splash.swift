import SwiftUI
import UIKit

// MARK: - 斜体细 X 几何定义与指数放大曲线（与新图标 B2 / 系统启动屏 LaunchX 像素级一致）

enum SplashXGeometry {
    static let refWidth: CGFloat = 1000.0
    static let refHeight: CGFloat = 983.0
    static let baseSize = CGSize(width: 150.0, height: 147.45)
    static let windupScale: CGFloat = 0.88
    static let maxExpandScale: CGFloat = 70.0

    /// 指数缩放映射：scale = baseScale * pow(70 / 0.88, p)
    /// 当 baseScale = 0.88 时即严格等价于 0.88 * pow(70 / 0.88, p)，放大视觉匀速不炸开
    static func effectiveScale(baseScale: CGFloat, expandProgress: CGFloat) -> CGFloat {
        let p = max(0, min(1, expandProgress))
        guard p > 0 else { return baseScale }
        return baseScale * CGFloat(pow(Double(maxExpandScale / windupScale), Double(p)))
    }

    static func expandScale(forProgress p: CGFloat) -> CGFloat {
        effectiveScale(baseScale: windupScale, expandProgress: p)
    }

    /// 临界阻尼弹簧（response = 1.0, dampingFraction = 1.0）在时间 dt 时的理论进度 p(dt)
    static func springProgress(elapsed dt: Double, response: Double = 1.0) -> Double {
        guard dt > 0, response > 0 else { return 0 }
        let omega = 2.0 * .pi / response
        return 1.0 - (1.0 + omega * dt) * exp(-omega * dt)
    }

    /// 两个斜体四边形在 1000×983 外框里的精确外轮廓（12 顶点无自交多边形）：
    /// Quad A: M245.1 0 L401.7 0 L754.9 983 L598.3 983 Z
    /// Quad B: M843.3 0 L1000 0 L156.7 983 L0 983 Z
    /// 使用精确求并集后的 12 顶点单闭合轮廓，确保 eoFill 挖空中心交汇处完全通透，且透明度淡出无重叠伪影
    static let normalizedVertices: [CGPoint] = {
        let dxA: CGFloat = 353.2   // 598.3 - 245.1 == 754.9 - 401.7
        let dxB: CGFloat = 843.3   // 843.3 - 0 == 1000.0 - 156.7
        let denom = dxA + dxB      // 1196.5

        let tTop = (843.3 - 401.7) / denom
        let tRight = (1000.0 - 401.7) / denom
        let tBottom = (1000.0 - 245.1) / denom
        let tLeft = (843.3 - 245.1) / denom

        let topNotch = CGPoint(x: 401.7 + tTop * dxA, y: tTop * refHeight)
        let rightNotch = CGPoint(x: 401.7 + tRight * dxA, y: tRight * refHeight)
        let bottomNotch = CGPoint(x: 245.1 + tBottom * dxA, y: tBottom * refHeight)
        let leftNotch = CGPoint(x: 245.1 + tLeft * dxA, y: tLeft * refHeight)

        let raw: [CGPoint] = [
            CGPoint(x: 245.1, y: 0),
            CGPoint(x: 401.7, y: 0),
            topNotch,
            CGPoint(x: 843.3, y: 0),
            CGPoint(x: 1000.0, y: 0),
            rightNotch,
            CGPoint(x: 754.9, y: 983.0),
            CGPoint(x: 598.3, y: 983.0),
            bottomNotch,
            CGPoint(x: 156.7, y: 983.0),
            CGPoint(x: 0.0, y: 983.0),
            leftNotch,
        ]
        return raw.map { CGPoint(x: $0.x / refWidth, y: $0.y / refHeight) }
    }()

    /// 在给定矩形内画出占满该矩形的斜体细 X 轮廓
    static func unitXPath(in rect: CGRect) -> Path {
        var p = Path()
        guard let first = normalizedVertices.first else { return p }
        p.move(to: CGPoint(x: rect.minX + first.x * rect.width, y: rect.minY + first.y * rect.height))
        for v in normalizedVertices.dropFirst() {
            p.addLine(to: CGPoint(x: rect.minX + v.x * rect.width, y: rect.minY + v.y * rect.height))
        }
        p.closeSubpath()
        return p
    }

    /// 在全屏 rect 正中画出缩放后的 X 轮廓（基础大小 150×147.45 pt）
    static func centeredXPath(in rect: CGRect, scale: CGFloat) -> Path {
        let w = baseSize.width * scale
        let h = baseSize.height * scale
        let box = CGRect(
            x: rect.midX - w * 0.5,
            y: rect.midY - h * 0.5,
            width: w,
            height: h
        )
        return unitXPath(in: box)
    }

    /// 供单测与预览使用：判断全屏某点是否落在缩放后的 X 洞内部（射线法）
    static func containsPoint(_ pt: CGPoint, in rect: CGRect, scale: CGFloat) -> Bool {
        let w = baseSize.width * scale
        let h = baseSize.height * scale
        let ox = rect.midX - w * 0.5
        let oy = rect.midY - h * 0.5
        let poly = normalizedVertices.map { CGPoint(x: ox + $0.x * w, y: oy + $0.y * h) }
        var inside = false
        let n = poly.count
        for i in 0..<n {
            let a = poly[i]
            let b = poly[(i + 1) % n]
            if ((a.y > pt.y) != (b.y > pt.y)) &&
                (pt.x < (b.x - a.x) * (pt.y - a.y) / (b.y - a.y) + a.x) {
                inside.toggle()
            }
        }
        return inside
    }
}

// MARK: - 动画时间线常量（总时长 1.18 s ≤ 1.2 s）

enum SplashTimeline {
    static let holdSeconds: Double = 0.30              // 0–0.30 s 静止，与系统启动屏一致
    static let windupDuration: Double = 0.18           // 0.30–0.48 s 回收到 0.88x 蓄力
    static let xFadeDuration: Double = 0.10            // 0.48–0.58 s X 填充层透明度 1 → 0
    static let expandWaitUntilOver90Pct: Double = 0.62 // 0.48 + 0.62 = 1.10 s（弹簧进度 p ≈ 0.9005 > 0.9）
    static let maskFadeDuration: Double = 0.08         // 1.10–1.18 s 遮罩层整体淡出后移除
    static let reduceMotionFadeDuration: Double = 0.25 // 减弱动态效果直接 0.25 s 淡出

    static var totalDuration: Double {
        holdSeconds + windupDuration + expandWaitUntilOver90Pct + maskFadeDuration
    }
}

// MARK: - 遮罩镂空形状 & 同步指数缩放修饰器

struct SplashMaskCutoutShape: Shape {
    var baseScale: CGFloat
    var expandProgress: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(baseScale, expandProgress) }
        set {
            baseScale = newValue.first
            expandProgress = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let scale = SplashXGeometry.effectiveScale(baseScale: baseScale, expandProgress: expandProgress)
        var p = Path()
        p.addRect(rect)
        p.addPath(SplashXGeometry.centeredXPath(in: rect, scale: scale))
        return p
    }
}

private struct SplashXUnitShape: Shape {
    func path(in rect: CGRect) -> Path {
        SplashXGeometry.unitXPath(in: rect)
    }
}

private struct SplashExponentialScaleModifier: ViewModifier, Animatable {
    var baseScale: CGFloat
    var expandProgress: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(baseScale, expandProgress) }
        set {
            baseScale = newValue.first
            expandProgress = newValue.second
        }
    }

    func body(content: Content) -> some View {
        let scale = SplashXGeometry.effectiveScale(baseScale: baseScale, expandProgress: expandProgress)
        content.scaleEffect(scale)
    }
}

// MARK: - 开屏闸门：开屏动画期间推迟联网 / HealthKit / 同步等启动工作，避免和动画抢主线程

@MainActor
final class LaunchGate: ObservableObject {
    static let shared = LaunchGate()
    @Published private(set) var splashDone = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func markSplashDone() {
        guard !splashDone else { return }
        splashDone = true
        let ws = waiters
        waiters.removeAll()
        ws.forEach { $0.resume() }
    }

    /// 开屏已结束就立即返回；否则等到开屏结束（最多等 3 秒兜底，防止任何情况下卡死启动工作）
    func waitUntilSplashDone() async {
        if splashDone { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.markSplashDone()
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            if splashDone { c.resume() } else { waiters.append(c) }
        }
    }
}

// MARK: - 开屏宿主：RootView 从第 0 帧就在底层正常显示，绝不缩放/位移/加 mask

struct SplashHost: View {
    /// RootView（含系统 TabView 底栏）严禁参与 scale/offset 弹簧动画，防止液态玻璃底栏先上弹再下落
    static let rootUsesScaleTransition = false

    @State private var done: Bool = SplashHost.shouldSkipSplashOnLaunch()

    static func shouldSkipSplashOnLaunch(
        demoActive: Bool = DemoMode.active,
        demoScreen: String? = DemoMode.screen
    ) -> Bool {
        guard demoActive else { return false }
        if let s = demoScreen, s.hasPrefix("splash-") {
            return false
        }
        return true
    }

    var body: some View {
        ZStack {
            RootView()
            if !done {
                SplashView(demoFrozenScreen: DemoMode.active ? DemoMode.screen : nil) {
                    done = true
                    LaunchGate.shared.markSplashDone()
                }
                .zIndex(1)
            }
        }
        .onAppear {
            if done { LaunchGate.shared.markSplashDone() }
        }
    }
}

// MARK: - 启动动画「X 放大露出 App」

struct SplashView: View {
    @Environment(\.colorScheme) private var colorScheme
    let demoFrozenScreen: String?
    let finish: () -> Void

    @State private var baseScale: CGFloat
    @State private var expandProgress: CGFloat
    @State private var xFillOpacity: Double
    @State private var maskOpacity: Double
    @State private var haptic = UIImpactFeedbackGenerator(style: .light)

    init(demoFrozenScreen: String? = nil, finish: @escaping () -> Void) {
        self.demoFrozenScreen = demoFrozenScreen
        self.finish = finish
        if let screen = demoFrozenScreen, let kf = Self.frozenKeyframe(for: screen) {
            _baseScale = State(initialValue: kf.baseScale)
            _expandProgress = State(initialValue: kf.expandProgress)
            _xFillOpacity = State(initialValue: kf.xFillOpacity)
            _maskOpacity = State(initialValue: kf.maskOpacity)
        } else {
            _baseScale = State(initialValue: 1.0)
            _expandProgress = State(initialValue: 0.0)
            _xFillOpacity = State(initialValue: 1.0)
            _maskOpacity = State(initialValue: 1.0)
        }
    }

    /// 品牌渐变（左下 → 右上，与新图标 B2 / 启动屏 LaunchX 一致）
    private static let brandGradient = LinearGradient(
        colors: [Color(hex: 0x9B2C9B), Color(hex: 0xF43F6E), Color(hex: 0xFF7A2F)],
        startPoint: .bottomLeading,
        endPoint: .topTrailing
    )

    private static let darkBackground = Color(hex: 0x141416)

    struct FrozenKeyframe: Equatable {
        let baseScale: CGFloat
        let expandProgress: CGFloat
        let xFillOpacity: Double
        let maskOpacity: Double
    }

    /// 截图验收关键帧（0s / 0.56s / 0.72s）的精确状态
    static func frozenKeyframe(for screen: String) -> FrozenKeyframe? {
        switch screen {
        case "splash-t0":
            return FrozenKeyframe(baseScale: 1.0, expandProgress: 0.0, xFillOpacity: 1.0, maskOpacity: 1.0)
        case "splash-t56":
            let p = CGFloat(SplashXGeometry.springProgress(elapsed: 0.08))
            return FrozenKeyframe(baseScale: SplashXGeometry.windupScale, expandProgress: p, xFillOpacity: 0.20, maskOpacity: 1.0)
        case "splash-t72":
            let p = CGFloat(SplashXGeometry.springProgress(elapsed: 0.24))
            return FrozenKeyframe(baseScale: SplashXGeometry.windupScale, expandProgress: p, xFillOpacity: 0.0, maskOpacity: 1.0)
        default:
            return nil
        }
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        GeometryReader { geo in
            ZStack {
                // 1. 开屏遮罩层：静态全屏背景 + 用 destinationOut 挖掉一个斜体 X。
                //    X 只生成一次路径，放大只改变换矩阵；整层交给 Metal 合成（drawingGroup），不再每帧在 CPU 上重画整屏渐变
                ZStack {
                    if dark {
                        Self.darkBackground
                    } else {
                        Self.brandGradient
                    }
                    SplashXUnitShape()
                        .fill(Color.black)
                        .frame(width: SplashXGeometry.baseSize.width, height: SplashXGeometry.baseSize.height)
                        .modifier(SplashExponentialScaleModifier(baseScale: baseScale, expandProgress: expandProgress))
                        .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                        .blendMode(.destinationOut)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .compositingGroup()
                .drawingGroup()
                .opacity(maskOpacity)

                // 2. X 填充层：与洞完全同形同缩放；白天纯白、夜间品牌渐变。
                //    夜间辉光只在放大前出现（不随 70 倍放大一起被放大）；淡到 0 后整层移除
                if xFillOpacity > 0 {
                    Group {
                        if dark {
                            SplashXUnitShape()
                                .fill(Self.brandGradient)
                                .shadow(color: Brand.pink.opacity(expandProgress > 0 ? 0 : 0.45), radius: expandProgress > 0 ? 0 : 18)
                        } else {
                            SplashXUnitShape()
                                .fill(Color.white)
                        }
                    }
                    .frame(width: SplashXGeometry.baseSize.width, height: SplashXGeometry.baseSize.height)
                    .modifier(SplashExponentialScaleModifier(baseScale: baseScale, expandProgress: expandProgress))
                    .opacity(xFillOpacity)
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(maskOpacity > 0.9)
        .onAppear {
            if let screen = demoFrozenScreen, let kf = Self.frozenKeyframe(for: screen) {
                baseScale = kf.baseScale
                expandProgress = kf.expandProgress
                xFillOpacity = kf.xFillOpacity
                maskOpacity = kf.maskOpacity
            }
        }
        .task {
            if let screen = demoFrozenScreen, let kf = Self.frozenKeyframe(for: screen) {
                baseScale = kf.baseScale
                expandProgress = kf.expandProgress
                xFillOpacity = kf.xFillOpacity
                maskOpacity = kf.maskOpacity
                return
            }

            haptic.prepare()

            // 减弱动态效果：不缩放，直接 0.25 s 淡出
            if Motion.reduce {
                withAnimation(.easeOut(duration: SplashTimeline.reduceMotionFadeDuration)) {
                    xFillOpacity = 0
                    maskOpacity = 0
                }
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled else { return }
                finish()
                return
            }

            // 0–0.30 s：静止，与系统启动屏无缝衔接
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }

            // 0.30 s：X 轻轻回收到 0.88x 蓄力
            withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
                baseScale = SplashXGeometry.windupScale
            }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }

            // 0.48 s：轻震动 + X 填充层 0.1s 淡出成透明窗口 + 洞按指数映射放大铺满全屏
            haptic.impactOccurred()
            withAnimation(.easeOut(duration: SplashTimeline.xFadeDuration)) {
                xFillOpacity = 0
            }
            withAnimation(.spring(response: 1.0, dampingFraction: 1.0)) {
                expandProgress = 1.0
            }

            // 约 1.10 s（弹簧进度 p > 0.9，四个角已被完全打开）：遮罩层整体淡出并移除 Splash
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: SplashTimeline.maskFadeDuration)) {
                maskOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            finish()
        }
    }
}
