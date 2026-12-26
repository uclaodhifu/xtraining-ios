import SwiftUI

// 全 App 统一的小件（specs/ui-rules.md 第 12–16 条）。新页面直接用，不再各写一套。

/// 切换条：灰底白块，全 App 只有这一种
struct GraySegments: View {
    /// (编号, 显示的字)
    let options: [(String, String)]
    @Binding var selection: String
    var height: CGFloat = 36
    var fontSize: CGFloat = 14
    @Environment(\.colorScheme) private var scheme
    @Namespace private var pill

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(expand: true)
            ScrollView(.horizontal, showsIndicators: false) { row(expand: false) }
        }
        .background(Capsule().fill(Color(.tertiarySystemFill)))
        .clipShape(Capsule())
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func row(expand: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { id, title in
                let on = selection == id
                Button {
                    withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.3, dampingFraction: 0.85)) { selection = id }
                } label: {
                    Text(verbatim: title)
                        .font(.system(size: fontSize, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .fixedSize()
                        .padding(.horizontal, expand ? 6 : 14)
                        .frame(maxWidth: expand ? .infinity : nil)
                        .frame(height: height)
                        .background {
                            if on {
                                Capsule()
                                    .fill(scheme == .dark ? Color(white: 0.38) : .white)
                                    .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.1), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: expand ? "pill" : "pill-scroll", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
    }
}

/// 一个统一的主按钮：粉色胶囊，一页只放一个
struct PrimaryPillLabel: View {
    let title: String
    var enabled = true

    var body: some View {
        Text(verbatim: title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(enabled ? (Skin.current == .x ? Color(.systemBackground) : .white) : .secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Capsule().fill(enabled ? Theme.accent : Color(.tertiarySystemFill)))
            .contentShape(Capsule())
    }
}
