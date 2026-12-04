import SwiftUI
import WebKit

// MARK: - 像素大队长陪练：动画用 SDK 里的 <steve-pet>（透明 WKWebView 承载），气泡用原生界面画

enum PetState: String {
    case idle, walking, thinking, speaking, lifting, sleeping
}

@MainActor
final class PetBus: ObservableObject {
    static let shared = PetBus()
    static let enabledKey = "xt.coach.pet"     // 我 → 大队长 → 训练页显示像素大队长

    @Published var state: PetState = .idle
    @Published var bubble: String? = nil
    private var resetTask: Task<Void, Never>?

    func set(_ s: PetState) { resetTask?.cancel(); state = s }

    // 举铁 + 说一句，过几秒回到待机
    func cheer(_ text: String, seconds: Double = 3.2) {
        resetTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { state = .lifting; bubble = text }
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.bubble = nil; self?.state = .idle }
        }
    }

    func say(_ text: String, seconds: Double = 3) {
        resetTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { bubble = text }
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.bubble = nil }
        }
    }

    static let setLines = ["这组漂亮！", "稳住，控制离心", "组间喝口水", "动作质量优先", "呼吸别憋太久", "无痛训练第一要位！", "感觉对了还要看渐进超负荷"]
}

// 像素小人本体
struct PixelPet: UIViewRepresentable {
    var state: PetState
    var size: CGFloat = 76
    var autonomy = true

    func makeCoordinator() -> Coord { Coord() }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.suppressesIncrementalRendering = true
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.isOpaque = false
        v.backgroundColor = .clear
        v.scrollView.backgroundColor = .clear
        v.scrollView.isScrollEnabled = false
        v.scrollView.contentInsetAdjustmentBehavior = .never
        v.isUserInteractionEnabled = false        // 点按交给原生（打开对话）
        v.navigationDelegate = context.coordinator
        context.coordinator.want = (state, size, autonomy)
        if let url = Bundle.main.url(forResource: "coach-pet", withExtension: "html") {
            v.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {
        context.coordinator.want = (state, size, autonomy)
        context.coordinator.apply(v)
    }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coord) {
        v.stopLoading()
        v.navigationDelegate = nil
    }

    final class Coord: NSObject, WKNavigationDelegate {
        var want: (PetState, CGFloat, Bool) = (.idle, 76, true)
        private var ready = false
        private var shown: (PetState, CGFloat, Bool)? = nil
        func webView(_ v: WKWebView, didFinish navigation: WKNavigation!) { ready = true; shown = nil; apply(v) }
        func apply(_ v: WKWebView) {
            guard ready else { return }
            if let s = shown, s.0 == want.0, s.1 == want.1, s.2 == want.2 { return }
            shown = want
            let auto = want.2 && !UIAccessibility.isReduceMotionEnabled
            v.evaluateJavaScript("xtSize(\(Int(want.1)));xtAuto(\(auto));xtState('\(want.0.rawValue)')", completionHandler: nil)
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
            .frame(maxWidth: 220, alignment: .trailing)
    }
}

// 训练页右下角的陪练：点一下打开大队长
struct FloatingPet: View {
    @ObservedObject var bus = PetBus.shared
    var onTap: () -> Void
    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            if let b = bus.bubble {
                PetBubble(text: b)
                    .padding(.bottom, 30)
                    .transition(.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity))
            }
            Button(action: { Haptic.tap(); onTap() }) {
                PixelPet(state: bus.state, size: 64)
                    .frame(width: 72, height: 72)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("问大队长")
        }
        .padding(.trailing, 6)
    }
}
