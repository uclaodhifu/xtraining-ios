import SwiftUI
import UIKit

// MARK: - 斜体细 X 几何定义（与图标 / 系统启动屏 LaunchX 像素级一致）

enum SplashXGeometry {
    static let refWidth: CGFloat = 1000.0
    static let refHeight: CGFloat = 983.0
    static let baseSize = CGSize(width: 150.0, height: 147.45)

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
}

// MARK: - 动画时间线常量（总时长 0.6 s）

enum SplashTimeline {
    static let holdSeconds: Double = 0.10              // 0–0.10 s 静止，与系统启动屏一致
    static let shrinkResponse: Double = 0.46           // 0.10 s 起整块黑底收成首页 X 大卡
    static let shrinkDamping: Double = 0.92
    static let contentFadeStart: Double = 0.36         // 真正的大卡（文字、按钮）从这里开始淡出来
    static let contentFadeDuration: Double = 0.20
    static let resumeFadeDuration: Double = 0.18       // 有没练完的训练：不播动画，直接淡出回到记录页
    static let reduceMotionFadeDuration: Double = 0.25 // 减弱动态效果直接 0.25 s 淡出

    static var totalDuration: Double { contentFadeStart + contentFadeDuration + 0.04 }

    /// 欠阻尼弹簧在 dt 秒时的理论进度（截图定格和单测用；真正播放交给系统弹簧）
    static func shrinkProgress(elapsed dt: Double) -> Double {
        guard dt > 0 else { return 0 }
        let w = 2 * Double.pi / shrinkResponse
        let z = shrinkDamping
        let wd = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * dt) * (cos(wd * dt) + z * w / wd * sin(wd * dt))
    }
}

// MARK: - 黑底收成首页大卡：几何插值（纯函数）

enum SplashMorph {
    static let screenCorner: CGFloat = 58
    static let cardCorner: CGFloat = 28

    /// 首页还没量到大卡位置时的兜底：左右 16、高 281，贴在安全区下方
    static func fallbackHeroRect(screen: CGSize, safeTop: CGFloat) -> CGRect {
        let w = min(screen.width - 32, 688)
        return CGRect(x: (screen.width - w) / 2, y: safeTop + 90, width: w, height: 281)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ p: CGFloat) -> CGFloat { a + (b - a) * p }

    static func rect(progress p: CGFloat, screen: CGSize, hero: CGRect) -> CGRect {
        CGRect(
            x: lerp(0, hero.minX, p),
            y: lerp(0, hero.minY, p),
            width: max(1, lerp(screen.width, hero.width, p)),
            height: max(1, lerp(screen.height, hero.height, p))
        )
    }

    static func corner(progress p: CGFloat) -> CGFloat {
        lerp(screenCorner, cardCorner, max(0, min(1, p)))
    }

    /// 启动屏 X 的两条斜杠，每条 4 个点（和系统启动屏 LaunchX 像素级一致）
    static func splashBars(screen: CGSize) -> [[CGPoint]] {
        let w = SplashXGeometry.baseSize.width, h = SplashXGeometry.baseSize.height
        let ox = (screen.width - w) / 2, oy = (screen.height - h) / 2
        let q: [[(CGFloat, CGFloat)]] = [
            [(245.1, 0), (401.7, 0), (754.9, 983), (598.3, 983)],
            [(843.3, 0), (1000, 0), (156.7, 983), (0, 983)],
        ]
        return q.map { bar in
            bar.map { CGPoint(x: ox + $0.0 / SplashXGeometry.refWidth * w, y: oy + $0.1 / SplashXGeometry.refHeight * h) }
        }
    }

    /// 首页大卡里 X 的两条斜杠（和 BrandXGraphic 同一套尺寸）
    static func heroBars(_ r: CGRect) -> [[CGPoint]] {
        let b = r.height * 0.24, cx = r.minX + r.width * 0.77, d = r.height * 0.42
        let t = r.minY - 4, u = r.maxY + 4
        return [
            [CGPoint(x: cx - d - b / 2, y: t), CGPoint(x: cx - d + b / 2, y: t), CGPoint(x: cx + d + b / 2, y: u), CGPoint(x: cx + d - b / 2, y: u)],
            [CGPoint(x: cx + d - b / 2, y: t), CGPoint(x: cx + d + b / 2, y: t), CGPoint(x: cx - d + b / 2, y: u), CGPoint(x: cx - d - b / 2, y: u)],
        ]
    }

    static func xPath(progress p: CGFloat, screen: CGSize, hero: CGRect) -> Path {
        var path = Path()
        for (a, b) in zip(splashBars(screen: screen), heroBars(hero)) {
            for i in 0..<4 {
                let pt = CGPoint(x: lerp(a[i].x, b[i].x, p), y: lerp(a[i].y, b[i].y, p))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
        }
        return path
    }
}

/// 一帧：圆角黑底 + 渐变 X。progress 由系统弹簧驱动，只重画两条路径
private struct SplashMorphLayer: View, Animatable {
    var progress: CGFloat
    let hero: CGRect

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { g, size in
            let p = progress
            let box = SplashMorph.rect(progress: p, screen: size, hero: hero)
            let card = Path(roundedRect: box, cornerRadius: SplashMorph.corner(progress: p), style: .continuous)
            // 静止时铺满整屏（直角），不然四个圆角外会露出首页
            let shape = p <= 0 ? Path(CGRect(origin: .zero, size: size)) : card
            g.clip(to: shape)
            g.fill(shape, with: .color(Color(hex: 0x121216)))
            let w = SplashXGeometry.baseSize.width / 2, h = SplashXGeometry.baseSize.height / 2
            func pt(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> CGPoint {
                CGPoint(x: SplashMorph.lerp(ax, bx, p), y: SplashMorph.lerp(ay, by, p))
            }
            g.fill(
                SplashMorph.xPath(progress: p, screen: size, hero: hero),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x9B2C9B), Color(hex: 0xF43F6E), Color(hex: 0xFF7A2F)]),
                    startPoint: pt(size.width / 2 - w, size.height / 2 + h, hero.maxX, hero.maxY),
                    endPoint: pt(size.width / 2 + w, size.height / 2 - h, hero.minX, hero.minY)
                )
            )
        }
    }
}

// MARK: - 开屏闸门：开屏动画期间推迟联网 / HealthKit / 同步等启动工作，避免和动画抢主线程

@MainActor
final class LaunchGate: ObservableObject {
    static let shared = LaunchGate()
    @Published private(set) var splashDone = false
    /// 首页 X 大卡在屏幕上的位置：开屏黑底收到这里（首页在底层第 0 帧就排好版，直接量）
    private(set) var heroFrame: CGRect = .zero
    /// 这次启动已经把没练完的训练打开过了
    var resumed = false

    func reportHero(_ f: CGRect) {
        if !splashDone, f.width > 1 { heroFrame = f }
    }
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
    /// RootView（含系统 TabView 底栏）严禁参与 scale/offset 动画，防止液态玻璃底栏先上弹再下落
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

// MARK: - 启动动画「黑底 X 收成首页大卡」

struct SplashView: View {
    let demoFrozenScreen: String?
    let finish: () -> Void

    @State private var progress: CGFloat
    @State private var opacity: Double
    @State private var shrinking = false
    @State private var hero: CGRect = .zero

    init(demoFrozenScreen: String? = nil, finish: @escaping () -> Void) {
        self.demoFrozenScreen = demoFrozenScreen
        self.finish = finish
        let kf = demoFrozenScreen.flatMap { Self.frozenKeyframe(for: $0) }
        _progress = State(initialValue: kf?.progress ?? 0)
        _opacity = State(initialValue: kf?.opacity ?? 1)
    }

    struct FrozenKeyframe: Equatable {
        let progress: CGFloat
        let opacity: Double
    }

    /// 截图验收关键帧（0 s / 0.2 s / 0.4 s）的精确状态
    static func frozenKeyframe(for screen: String) -> FrozenKeyframe? {
        func at(_ t: Double) -> FrozenKeyframe {
            let fade = max(0, min(1, (t - SplashTimeline.contentFadeStart) / SplashTimeline.contentFadeDuration))
            return FrozenKeyframe(
                progress: CGFloat(SplashTimeline.shrinkProgress(elapsed: t - SplashTimeline.holdSeconds)),
                opacity: 1 - fade
            )
        }
        switch screen {
        case "splash-t0": return at(0)
        case "splash-t20": return at(0.20)
        case "splash-t40": return at(0.40)
        default: return nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            let full = CGSize(
                width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            )
            SplashMorphLayer(
                progress: progress,
                hero: hero == .zero
                    ? SplashMorph.fallbackHeroRect(screen: full, safeTop: geo.safeAreaInsets.top)
                    : hero
            )
            .ignoresSafeArea()
        }
        .opacity(opacity)
        // 一开始收，下面的首页就能点了
        .allowsHitTesting(!shrinking)
        .accessibilityHidden(true)
        .task {
            if demoFrozenScreen.flatMap({ Self.frozenKeyframe(for: $0) }) != nil {
                try? await Task.sleep(for: .milliseconds(300))
                hero = LaunchGate.shared.heroFrame
                return
            }

            // 0–0.10 s：静止，与系统启动屏无缝衔接；顺便等首页排好版
            try? await Task.sleep(for: .milliseconds(Int(SplashTimeline.holdSeconds * 1000)))
            guard !Task.isCancelled else { return }
            hero = LaunchGate.shared.heroFrame
            shrinking = true

            // 有没练完的训练：不播动画，直接回到记录页；减弱动态效果：只淡出
            let resuming = EntryDraft.hasDraft && !DemoMode.active
            if resuming || Motion.reduce {
                let d = resuming ? SplashTimeline.resumeFadeDuration : SplashTimeline.reduceMotionFadeDuration
                withAnimation(.easeOut(duration: d)) { opacity = 0 }
                try? await Task.sleep(for: .milliseconds(Int(d * 1000) + 10))
                guard !Task.isCancelled else { return }
                finish()
                return
            }

            withAnimation(.spring(response: SplashTimeline.shrinkResponse, dampingFraction: SplashTimeline.shrinkDamping)) {
                progress = 1
            }
            // 0.36 s 起黑底淡掉，底下真正的大卡正好在同一个位置
            withAnimation(
                .linear(duration: SplashTimeline.contentFadeDuration)
                    .delay(SplashTimeline.contentFadeStart - SplashTimeline.holdSeconds)
            ) {
                opacity = 0
            }
            try? await Task.sleep(for: .milliseconds(Int((SplashTimeline.totalDuration - SplashTimeline.holdSeconds) * 1000)))
            guard !Task.isCancelled else { return }
            finish()
        }
    }
}
