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

/// 各标签页同一位置的大标题：上面一行小灰字，下面大字，右上角头像
struct PageHeader: View {
    let kicker: String
    let title: String
    /// 有值时右上角换成「完成」（身体页排列卡片时）
    var onDone: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: kicker)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(verbatim: title)
                    .font(.system(size: 34, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            if let onDone {
                DonePill(action: onDone).transition(.scale(scale: 0.7).combined(with: .opacity))
            } else {
                AvatarButton()
            }
        }
        .padding(.top, 8)
    }
}

/// 右上角的「完成」
struct DonePill: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: AppLang.isChinese ? "完成" : "Done")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .solidCardSurface(in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("bodyEditDone")
    }
}

/// 右上角头像：点开是大队长、好友、地球、音乐和所有设置
struct AvatarButton: View {
    @State private var show = false

    var body: some View {
        Button {
            Haptic.tap()
            show = true
        } label: {
            AvatarView(size: 36)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(Text(verbatim: AppLang.isChinese ? "我的头像，打开设置" : "Profile and settings"))
        .accessibilityIdentifier("avatarButton")
        .sheet(isPresented: $show) { MeView() }
    }
}

/// 头像页一行的样子：圆底图标 + 标题 + 右边灰字
struct ProfileRowLabel: View {
    let symbol: String
    let title: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(HomeChipColor.surface))
            Text(verbatim: title)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let value {
                Text(verbatim: value)
                    .font(.system(size: 15))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .meRow(vertical: 10)
        .contentShape(Rectangle())
    }
}

struct ProfileRow: View {
    let symbol: String
    let title: String
    var value: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            ProfileRowLabel(symbol: symbol, title: title, value: value)
        }
        .buttonStyle(.plain)
    }
}

struct ProfileLink<Dest: View>: View {
    let symbol: String
    let title: String
    var value: String? = nil
    @ViewBuilder var destination: () -> Dest

    var body: some View {
        NavigationLink(destination: destination) {
            ProfileRowLabel(symbol: symbol, title: title, value: value)
        }
        .buttonStyle(.plain)
    }
}

/// 卡片里的标题：17 半粗，右边灰色入口
struct CardTitle: View {
    let title: String
    var actionTitle: String? = nil
    var identifier: String = "cardTitleAction"
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button {
                    Haptic.tap()
                    action()
                } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: actionTitle)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    }
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
            }
        }
    }
}

/// 全 App 的开关都是绿色。样式不会自动传进弹出的页面，弹出页的 NavigationStack 上要再写一次
struct GreenSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Color(.systemGreen))
    }
}
