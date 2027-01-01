import SwiftUI

// MARK: - 首页小卡统一样式（效果图 2026.12.21 home-chips-v3.png：第一版版式 + 苹果健康分类配色）
//
// 结构：
//   HomeChipGroup —— 一个区块的分组大卡（圆角 28，内边距 16），顶部小号灰色标题 + 右侧灰色「编辑 ›」
//   HomeChip       —— 分组里的小卡（圆角 20，浅灰底 + 0.5pt 细描边），第一行：彩色图标 + 彩色标题 + 右侧灰色时间（今天 / 本周 / 昨晚）
//   HomeChipValue  —— 小卡里的大数字 + 小一号灰色单位
//
// 颜色按 Apple 健康的分类（2027-01-01 定稿）：体重紫、活动橙、心脏/纪录红、补剂蓝、饮食绿、喝水青、睡眠靛、体检青绿。

enum HomeChipColor {
    private static func dyn(_ light: UInt, _ dark: UInt) -> Color {
        Color(uiColor: TileColor.dynamic(light: light, dark: dark))
    }

    /// 状态分
    static var status: Color { dyn(0x2F8FFB, 0x4EA1FF) }
    /// 身体测量（体重）
    static var body: Color { dyn(0xC030D8, 0xDD5CF0) }
    /// 活动（本周组数、步数、连续训练）
    static var activity: Color { dyn(0xFF5B24, 0xFF7A45) }
    /// 个人纪录（心脏类红粉）
    static var record: Color { dyn(0xFF2D55, 0xFF375F) }
    /// 药物（补剂）
    static var medication: Color { dyn(0x0A84FF, 0x3D9BFF) }
    /// 营养（饮食）
    static var nutrition: Color { dyn(0x58B023, 0x8BDC45) }
    /// 喝水
    static var water: Color { dyn(0x06AEDB, 0x3CD0F5) }
    /// 睡眠
    static var sleep: Color { dyn(0x6155F5, 0x8B82FF) }
    /// 体检
    static var lab: Color { dyn(0x00B5A2, 0x2BD9C5) }
    /// 音乐（Apple Music 红）
    static var music: Color { dyn(0xFA2D48, 0xFF375F) }

    /// 三大营养素
    static var protein: Color { dyn(0xFF6B5E, 0xFF8378) }
    static var carb: Color { dyn(0xFFAB1A, 0xFFC04D) }
    static var fat: Color { dyn(0x00B5A2, 0x2BD9C5) }

    /// 压在分类色实底上的字：白天白字；夜间的分类色都很亮，用黑字才看得清
    static var ink: Color { dyn(0xFFFFFF, 0x000000) }

    /// 小卡底色：白天浅灰，夜间比分组大卡亮一档的深灰
    static var surface: Color { dyn(0xF2F2F7, 0x2C2C2E) }
}

// MARK: 分组大卡

struct HomeChipGroup<Content: View>: View {
    let title: String
    var actionTitle: String? = nil
    var showsChevron: Bool = true
    var action: (() -> Void)? = nil
    var actionIdentifier: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let actionTitle, let action {
                        Button {
                            Haptic.tap()
                            action()
                        } label: {
                            HStack(spacing: 2) {
                                Text(actionTitle)
                                if showsChevron {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                            }
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(actionIdentifier ?? "sectionAction_\(actionTitle)")
                    }
                }
                content
            }
        }
    }
}

// MARK: 小卡外壳

private struct ChipOnPageKey: EnvironmentKey { static let defaultValue = false }
private struct ChipOnBodyKey: EnvironmentKey { static let defaultValue = false }
private struct ChipGrownKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// 身体页的小卡：在 chipOnPage 的基础上，标题也用类别颜色，并撑满这一行的高度
    var chipOnBody: Bool {
        get { self[ChipOnBodyKey.self] }
        set { self[ChipOnBodyKey.self] = newValue }
    }

    /// 迷你图长出来没有：身体页刚打开时是 false，变成 true 时柱子和进度条一根根长起来
    var chipGrown: Bool {
        get { self[ChipGrownKey.self] }
        set { self[ChipGrownKey.self] = newValue }
    }

    /// 小卡直接放在页面上（身体页、进步页）：卡片用白底 / 深灰底，标题黑字，只有图标带类别颜色
    var chipOnPage: Bool {
        get { self[ChipOnPageKey.self] }
        set { self[ChipOnPageKey.self] = newValue }
    }
}

struct HomeChipSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.chipOnPage) private var onPage
    @Environment(\.chipOnBody) private var onBody
    var tint: Color = .primary
    var highlighted: Bool = false
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: onBody ? 28 : (onPage ? 24 : cornerRadius), style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(onPage ? Color(.secondarySystemGroupedBackground) : HomeChipColor.surface)
                    if highlighted {
                        shape.fill(tint.opacity(scheme == .dark ? 0.20 : 0.10))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    highlighted ? tint : Color.primary.opacity(scheme == .dark ? 0.08 : 0.06),
                    lineWidth: highlighted ? 1.5 : 0.5
                )
            )
            .contentShape(shape)
    }
}

extension View {
    /// 首页小卡底：浅灰圆角 20 + 细描边；highlighted 时用 tint 淡底 + 1.5pt 描边（个人纪录新纪录）
    func homeChipSurface(tint: Color = .primary, highlighted: Bool = false, cornerRadius: CGFloat = 20) -> some View {
        modifier(HomeChipSurface(tint: tint, highlighted: highlighted, cornerRadius: cornerRadius))
    }
}

/// 小卡第一行：彩色图标 + 彩色标题，右边灰色时间或自定义按钮
struct HomeChipHeader: View {
    @Environment(\.chipOnPage) private var onPage
    @Environment(\.chipOnBody) private var onBody
    let title: String
    var icon: String = ""
    var tint: Color = .primary
    var caption: String? = nil
    var trailingAccessory: AnyView? = nil

    var body: some View {
        HStack(spacing: 6) {
            if !icon.isEmpty {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(onPage && !onBody ? Color.primary : tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if let trailingAccessory {
                trailingAccessory
            } else if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// 通用小卡：标题行 + 内容，左上对齐，固定最小高度，两列网格里高度一致
struct HomeChip<Content: View>: View {
    @Environment(\.chipOnBody) private var onBody
    let title: String
    var icon: String = ""
    var tint: Color = .primary
    var caption: String? = nil
    var highlighted: Bool = false
    var trailingAccessory: AnyView? = nil
    var minHeight: CGFloat = 112
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeChipHeader(title: title, icon: icon, tint: tint, caption: caption, trailingAccessory: trailingAccessory)
            content
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: onBody ? .infinity : nil, alignment: .topLeading)
        .homeChipSurface(tint: tint, highlighted: highlighted)
    }
}

/// 大数字 + 小一号灰色单位（可多段：7 小时 24 分）
struct HomeChipValue: View {
    struct Part: Hashable {
        let value: String
        let unit: String
    }
    let parts: [Part]
    var size: CGFloat = 28

    init(_ value: String, unit: String = "", size: CGFloat = 28) {
        self.parts = [Part(value: value, unit: unit)]
        self.size = size
    }

    init(parts: [Part], size: CGFloat = 28) {
        self.parts = parts
        self.size = size
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                Text(verbatim: p.value)
                    .font(.system(size: size, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if !p.unit.isEmpty {
                    Text(verbatim: p.unit)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.68)
    }
}

/// 小卡底部一行：左边灰色说明，右边迷你图
struct HomeChipFooter<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Text(text)
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            Spacer(minLength: 4)
            trailing
        }
    }
}

extension HomeChipFooter where Trailing == EmptyView {
    init(text: String) {
        self.text = text
        self.trailing = EmptyView()
    }
}

/// 竖条迷你图：最后一根实色，其余淡色（体重 / 组数 / 睡眠）
struct HomeChipBars: View {
    @Environment(\.chipGrown) private var grown
    let values: [Double]
    let tint: Color
    var height: CGFloat = 22
    var barWidth: CGFloat = 5
    /// true：所有柱子等高（体重这种看趋势不看幅度的，按效果图画成一排等高柱）
    var uniform: Bool = false

    var body: some View {
        let maxV = max(values.max() ?? 0, 0.0001)
        let minV = values.filter { $0 > 0 }.min() ?? 0
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { idx, v in
                let isLast = idx == values.count - 1
                let ratio: Double = {
                    guard v > 0 else { return 0.16 }
                    if uniform {
                        // 等高为主，按相对最小值轻微起伏，最后一根略矮做「当前」标记
                        let span = max(0.0001, maxV - minV)
                        return 0.72 + 0.28 * ((v - minV) / span)
                    }
                    return max(0.22, min(1.0, v / maxV))
                }()
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isLast && v > 0 ? tint : tint.opacity(v > 0 ? 0.35 : 0.14))
                    .frame(width: barWidth, height: grown ? max(4, height * ratio) : 3)
                    .animation(Motion.reduce ? nil : .spring(response: 0.5, dampingFraction: 0.7).delay(Double(idx) * 0.05), value: grown)
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// 分段进度（补剂 3/6、步数、饮食）
struct HomeChipSegments: View {
    @Environment(\.chipGrown) private var grown
    let filled: Int
    let total: Int
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(1, total), id: \.self) { i in
                Capsule()
                    .fill(i < filled && grown ? tint : tint.opacity(0.22))
                    .frame(height: 4)
                    .animation(Motion.reduce ? nil : .easeOut(duration: 0.25).delay(Double(i) * 0.08), value: grown)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: 分类色的按钮和进度条

/// 淡底 + 同色字的胶囊（「记一餐」「+ 一杯」）：不跟粉色主按钮抢
struct TintPillLabel: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let tint: Color
    var height: CGFloat = 40
    var fontSize: CGFloat = 15

    var body: some View {
        Text(verbatim: title)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, height * 0.4)
            .frame(height: height)
            .background(Capsule().fill(tint.opacity(scheme == .dark ? 0.22 : 0.14)))
    }
}

/// 淡底圆形里的加号
struct TintPlusBadge: View {
    @Environment(\.colorScheme) private var scheme
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(tint.opacity(scheme == .dark ? 0.22 : 0.14)))
    }
}

/// 一条分类色进度条
struct TintBar: View {
    @Environment(\.chipGrown) private var grown
    @Environment(\.colorScheme) private var scheme
    let value: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        let v = grown ? min(1, max(0, value)) : 0
        Capsule()
            .fill(tint.opacity(scheme == .dark ? 0.24 : 0.16))
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(tint).frame(width: v > 0 ? max(height, g.size.width * v) : 0)
                }
            }
            .animation(Motion.reduce ? nil : .spring(response: 0.6, dampingFraction: 0.85), value: v)
            .accessibilityHidden(true)
    }
}

// MARK: 文案

enum HomeChipText {
    static var today: String { String(localized: "Today") }
    static var thisWeek: String { String(localized: "This Week") }
    static var lastNight: String { String(localized: "Last Night") }

    /// 日期 → 右上角时间：今天 / 昨天 / 12月18日
    static func dayCaption(_ day: String, today: String = Day.today) -> String {
        if day == today { return Self.today }
        if day == Day.add(today, -1) { return String(localized: "Yesterday") }
        return Day.label(day)
    }
}
