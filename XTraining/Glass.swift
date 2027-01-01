import SwiftUI

// MARK: - X Training 液态玻璃基础组件（严格遵守 specs/ui-rules.md）
// 规则：
// - 夜间纯黑 #000000；白天 #F4F3F7；顶部一层极淡的品牌色环境光（静态，无装饰动效）
// - 卡片圆角 28，按钮全圆；iOS 26 用 .glassEffect()，iOS 17–25 用 .ultraThinMaterial + 0.5pt 描边 + 顶部 1pt 高光
// - 卡片内用 0.5pt 细分隔线分行，不再套小卡片

struct PageBackground: View {
    @Environment(\.colorScheme) private var scheme
    var showGlow: Bool = true

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg(scheme)
            if showGlow {
                if FeatureFlags.newPalette {
                    ZStack(alignment: .top) {
                        Ellipse()
                            .fill(
                                RadialGradient(
                                    colors: [Theme.ambientGlowMint(scheme), .clear],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: 280
                                )
                            )
                            .frame(width: 520, height: 380)
                            .offset(x: -130, y: -150)

                        Ellipse()
                            .fill(
                                RadialGradient(
                                    colors: [Theme.ambientGlowCream(scheme), .clear],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: 280
                                )
                            )
                            .frame(width: 520, height: 380)
                            .offset(x: 150, y: -140)
                    }
                    .allowsHitTesting(false)
                } else {
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Theme.accent.opacity(scheme == .dark ? 0.14 : 0.08),
                                    Theme.accent.opacity(scheme == .dark ? 0.05 : 0.025),
                                    .clear,
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 380
                            )
                        )
                        .frame(width: 760, height: 480)
                        .offset(y: -180)
                        .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct GlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(
                    shape.fill(scheme == .dark ? Color.white.opacity(0.035) : Color.white.opacity(0.76))
                )
                .overlay(
                    shape.strokeBorder(
                        scheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.88),
                        lineWidth: 0.5
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(scheme == .dark ? 0.30 : 0.95),
                                Color.white.opacity(0.0),
                            ],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.045), radius: 14, y: 6)
        }
    }
}

/// 内容卡片统一实色表面（白天白底或指定淡色、夜间深灰 #1C1C1E、0.5pt 细描边、无阴影，避免列表滚动时逐卡离屏模糊）
struct SolidCardModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.richCards) private var rich
    let shape: S
    var customFill: Color? = nil

    func body(content: Content) -> some View {
        if rich, customFill == nil {
            content.richCardSurface(in: shape)   // 首页
        } else {
            content
                .background(
                    shape.fill(customFill ?? (scheme == .dark ? Theme.darkCardBase : Color(.secondarySystemGroupedBackground)))
                )
                .overlay(
                    shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.08 : 0.05), lineWidth: 0.5)
                )
        }
    }
}

extension View {
    func glassSurface<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(GlassSurfaceModifier(shape: shape, interactive: interactive))
    }

    func solidCardSurface<S: InsettableShape>(in shape: S, fill: Color? = nil) -> some View {
        modifier(SolidCardModifier(shape: shape, customFill: fill))
    }
}

/// iOS 26 下把同一区域的多个浮动玻璃按钮包在 GlassEffectContainer 里共享材质采样
struct GlassButtonGroup<Content: View>: View {
    var spacing: CGFloat = 8
    let content: Content

    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                HStack(spacing: spacing) { content }
            }
        } else {
            HStack(spacing: spacing) { content }
        }
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat
    var padding: CGFloat
    var alignment: Alignment
    var surfaceFill: Color?
    let content: Content

    init(
        cornerRadius: CGFloat = 28,
        padding: CGFloat = 16,
        alignment: Alignment = .leading,
        surfaceFill: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.alignment = alignment
        self.surfaceFill = surfaceFill
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: alignment)
            .solidCardSurface(in: shape, fill: surfaceFill)
    }
}

struct GlassDivider: View {
    @Environment(\.colorScheme) private var scheme
    var inset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

struct GlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 16
    var weight: Font.Weight = .semibold
    var tint: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: weight))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .glassSurface(in: Circle(), interactive: true)
        }
        .buttonStyle(PressScale())
    }
}

struct GlassCapsuleButton<Label: View>: View {
    var height: CGFloat
    var horizontalPadding: CGFloat
    let action: () -> Void
    let label: Label

    init(
        height: CGFloat = 38,
        horizontalPadding: CGFloat = 16,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, horizontalPadding)
                .frame(minHeight: height)
                .contentShape(Capsule())
                .glassSurface(in: Capsule(), interactive: true)
        }
        .buttonStyle(PressScale())
    }
}

extension GlassCapsuleButton where Label == Text {
    init(_ title: String, tint: Color = .primary, weight: Font.Weight = .semibold, height: CGFloat = 38, horizontalPadding: CGFloat = 16, action: @escaping () -> Void) {
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.action = action
        self.label = Text(title)
            .font(.system(size: 15, weight: weight))
            .foregroundStyle(tint)
    }
}

/// 唯一响亮的主操作胶囊按钮（强调色 + 顶部 1pt 高光）
struct AccentCapsuleButton: View {
    let title: String
    var systemImage: String? = nil
    var height: CGFloat = 56
    let action: () -> Void
    /// 身体页的二级页面里跟着那一类的颜色走
    @Environment(\.categoryTint) private var categoryTint

    var body: some View {
        let tint = categoryTint ?? Theme.accent
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(categoryTint != nil ? HomeChipColor.ink : (Skin.current == .x ? Color(.systemBackground) : .white))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                Capsule()
                    .fill(tint)
                    .overlay(
                        Capsule().strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    )
                    .shadow(color: tint.opacity(0.28), radius: 14, y: 6)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }
}

/// 记录页重量/次数玻璃输入小方格（圆角 14，高 44）
struct GlassInputBox<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var active: Bool
    var height: CGFloat
    let content: Content

    init(active: Bool = false, height: CGFloat = 44, @ViewBuilder content: () -> Content) {
        self.active = active
        self.height = height
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                shape.fill(
                    scheme == .dark
                        ? Color.white.opacity(active ? 0.14 : 0.08)
                        : Color.black.opacity(active ? 0.07 : 0.04)
                )
            )
            .overlay(
                shape.strokeBorder(
                    active
                        ? Theme.accent.opacity(0.85)
                        : (scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)),
                    lineWidth: active ? 1.2 : 0.5
                )
            )
    }
}

/// 区块标题行（20 粗 + 右侧可选强调色文字按钮）
struct SectionHeaderRow: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.primary)
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sectionAction_\(actionTitle)")
            }
        }
    }
}
