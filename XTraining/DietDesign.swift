import SwiftUI

// MARK: - 饮食改版视觉基础（静态渐变表面，严禁使用动态材质或高斯模糊）

enum DietPalette {
    /// 热量青色主色：夜间 #5AC8FA，白天 #0A84C6
    static func teal(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x5AC8FA) : Color(hex: 0x0A84C6)
    }

    /// 热量青色浅端（圆环/柱图渐变起点）
    static func tealLight(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x8CE0FF) : Color(hex: 0x38BDF8)
    }

    /// 热量青色深端（圆环/柱图渐变终点）
    static func tealDeep(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x25A6F0) : Color(hex: 0x0369A1)
    }

    static func ringGradient(_ scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [tealLight(scheme), teal(scheme), tealDeep(scheme)],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
        )
    }

    static func barGradient(_ scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [tealLight(scheme), teal(scheme)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func macroTrack(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
    }

    static func macroSecondaryFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.75) : Color.black.opacity(0.75)
    }

    static func chipFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.05)
    }
}

/// 饮食卡片统一静态表面：
/// - 夜间：LinearGradient(白 11% -> 白 3.5%，左上到右下) + 0.5pt 白 12% 描边 + 顶部 1pt 高光，无阴影
/// - 白天：LinearGradient(白 92% -> 白 70%，左上到右下) + 0.5pt 白 90% 描边 + 顶部 1pt 高光 + 轻阴影(y=8, radius=24, 黑 6%)
struct DietCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 28
    var shadowEnabled: Bool = true

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fillGradient = LinearGradient(
            colors: scheme == .dark
                ? [Color.white.opacity(0.11), Color.white.opacity(0.035)]
                : [Color.white.opacity(0.92), Color.white.opacity(0.70)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let borderColor = scheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.90)
        let topHighlight = LinearGradient(
            colors: [
                Color.white.opacity(scheme == .dark ? 0.24 : 0.96),
                Color.white.opacity(0.0),
            ],
            startPoint: .top,
            endPoint: .center
        )

        content
            .background(shape.fill(fillGradient))
            .overlay(shape.strokeBorder(borderColor, lineWidth: 0.5))
            .overlay(shape.strokeBorder(topHighlight, lineWidth: 1))
            .shadow(
                color: (scheme == .light && shadowEnabled) ? Color.black.opacity(0.06) : .clear,
                radius: (scheme == .light && shadowEnabled) ? 24 : 0,
                x: 0,
                y: (scheme == .light && shadowEnabled) ? 8 : 0
            )
    }
}

extension View {
    func dietCardSurface(cornerRadius: CGFloat = 28, shadowEnabled: Bool = true) -> some View {
        modifier(DietCardSurfaceModifier(cornerRadius: cornerRadius, shadowEnabled: shadowEnabled))
    }
}

/// 饮食卡片容器
struct DietCard<Content: View>: View {
    var cornerRadius: CGFloat
    var padding: CGFloat
    var alignment: Alignment
    var shadowEnabled: Bool
    let content: Content

    init(
        cornerRadius: CGFloat = 28,
        padding: CGFloat = 16,
        alignment: Alignment = .leading,
        shadowEnabled: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.alignment = alignment
        self.shadowEnabled = shadowEnabled
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: alignment)
            .dietCardSurface(cornerRadius: cornerRadius, shadowEnabled: shadowEnabled)
    }
}

/// 静态顶部粉色环境光背景（仅放 .background 层并忽略安全区，不随 ScrollView 重绘）
struct DietAmbientBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg(scheme)
            RadialGradient(
                colors: [
                    Theme.accent.opacity(scheme == .dark ? 0.22 : 0.12),
                    Theme.accent.opacity(scheme == .dark ? 0.08 : 0.04),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: 0.0),
                startRadius: 12,
                endRadius: 340
            )
            .frame(height: 360)
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

/// 饮食强调色全圆主按钮（固定轻阴影，不在动画里改阴影）
struct DietAccentPillButton: View {
    let title: String
    var height: CGFloat = 52
    var fontSize: CGFloat = 17
    var horizontalPadding: CGFloat = 20
    var fullWidth: Bool = true
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                .padding(.horizontal, horizontalPadding)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: height)
                .background {
                    Capsule()
                        .fill(disabled ? Color.primary.opacity(0.18) : Theme.accent)
                        .shadow(
                            color: disabled ? .clear : Theme.accent.opacity(0.28),
                            radius: 14,
                            x: 0,
                            y: 6
                        )
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .disabled(disabled)
    }
}
