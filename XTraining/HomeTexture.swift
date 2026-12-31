import SwiftUI
import UIKit

// MARK: - 首页质感：底色从 X 大卡往下化开，卡片有受光边和厚度（用户 2026-12-31 定稿，规则见 specs/ui-rules.md 第 22 条）

extension Color {
    /// 两个颜色按比例混成一个不透明色（amount = 1 时全是 other）
    func blended(with other: Color, _ amount: Double) -> Color {
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var b: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        UIColor(other).getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        let t = CGFloat(min(1, max(0, amount)))
        return Color(
            red: Double(a.0 + (b.0 - a.0) * t),
            green: Double(a.1 + (b.1 - a.1) * t),
            blue: Double(a.2 + (b.2 - a.2) * t)
        )
    }
}

/// 首页底色：上面是主题色，往下化到平时的底色；没有光圈，所以不会有弧形的边
struct HomeBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    static func top(_ scheme: ColorScheme) -> Color {
        Theme.bg(scheme).blended(with: Theme.accent, scheme == .dark ? 0.27 : 0.14)
    }

    private static func middle(_ scheme: ColorScheme) -> Color {
        let tail = Skin.current == .x ? Theme.accent : (Skin.current.colors.last ?? Theme.accent)
        return Theme.bg(scheme).blended(with: tail, scheme == .dark ? 0.26 : 0.07)
    }

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Self.top(scheme), location: 0),
                .init(color: Self.middle(scheme), location: 0.42),
                .init(color: Theme.bg(scheme), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

private struct RichCardsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// 首页的卡片用有质感的底；别的页面照旧用实色底
    var richCards: Bool {
        get { self[RichCardsKey.self] }
        set { self[RichCardsKey.self] = newValue }
    }
}

/// 有质感的卡片底：斜着的渐变、顶上一道受光边、一圈细描边，白天带一点影子
struct RichCardModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    var fill: AnyShapeStyle? = nil

    private var base: AnyShapeStyle {
        if let fill { return fill }
        let colors: [Color] = scheme == .dark
            ? [Color.white.opacity(0.15), Color.white.opacity(0.07)]
            : [.white, Color(hex: 0xF7F2F6)]
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                if dark {
                    shape.fill(base)
                } else {
                    shape.fill(base).shadow(color: Color(hex: 0x5A1E46).opacity(0.10), radius: 13, y: 8)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: dark
                            ? [.white.opacity(0.22), .white.opacity(0.06)]
                            : [.white, Color.black.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.7
                )
                .allowsHitTesting(false)
            }
    }
}

extension View {
    func richCardSurface<S: InsettableShape>(in shape: S, fill: AnyShapeStyle? = nil) -> some View {
        modifier(RichCardModifier(shape: shape, fill: fill))
    }
}

/// 首页区块标题：20 粗 + 小箭头，右边灰色文字入口
struct HomeSectionTitle: View {
    let title: String
    var actionTitle: String? = nil
    var identifier: String = "homeSectionAction"
    let action: () -> Void
    /// 右边灰字单独的动作，不给就和点标题一样
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                Haptic.tap()
                action()
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let actionTitle {
                Button {
                    Haptic.tap()
                    (onAction ?? action)()
                } label: {
                    Text(verbatim: actionTitle)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
            }
        }
        .padding(.horizontal, 2)
    }
}
