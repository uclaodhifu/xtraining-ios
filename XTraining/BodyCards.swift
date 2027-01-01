import SwiftUI

// 身体页的卡片：每张都能单独排、单独藏。排法是纯计算，界面只管画。

enum BodyCard: String, CaseIterable, Identifiable {
    case todo, diet, water, supp, sleep, weight, steps, lab, more, habits
    var id: String { rawValue }

    /// 半宽的两张并一排，其余整行
    var isHalf: Bool {
        switch self {
        case .water, .supp, .sleep, .weight, .steps, .lab: return true
        case .todo, .diet, .more, .habits: return false
        }
    }

    func title(isChinese zh: Bool = AppLang.isChinese) -> String {
        switch self {
        case .todo: return zh ? "今天还差" : "Left Today"
        case .diet: return zh ? "饮食" : "Diet"
        case .water: return zh ? "喝水" : "Water"
        case .supp: return zh ? "补剂" : "Supplements"
        case .sleep: return zh ? "睡眠" : "Sleep"
        case .weight: return zh ? "体重" : "Weight"
        case .steps: return zh ? "步数" : "Steps"
        case .lab: return zh ? "体检" : "Checkup"
        case .more: return zh ? "心率和心情" : "Heart & Mood"
        case .habits: return zh ? "习惯打卡" : "Habits"
        }
    }

    var symbol: String {
        switch self {
        case .todo: return "checklist"
        case .diet: return "fork.knife"
        case .water: return "drop.fill"
        case .supp: return "pills.fill"
        case .sleep: return "bed.double.fill"
        case .weight: return "scalemass.fill"
        case .steps: return "figure.walk"
        case .lab: return "doc.text.fill"
        case .more: return "heart.fill"
        case .habits: return "checkmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .todo, .habits: return HomeChipColor.status
        case .diet: return HomeChipColor.nutrition
        case .water: return HomeChipColor.water
        case .supp: return HomeChipColor.medication
        case .sleep: return HomeChipColor.sleep
        case .weight: return HomeChipColor.body
        case .steps: return HomeChipColor.activity
        case .lab: return HomeChipColor.lab
        case .more: return HomeChipColor.record
        }
    }

    /// 这个版本里有没有这张卡
    var available: Bool {
        switch self {
        case .todo, .habits: return FeatureFlags.habitTracker
        case .diet: return FeatureFlags.diet
        case .lab: return FeatureFlags.healthLab
        default: return true
        }
    }
}

enum BodyLayout {
    static let orderKey = "body.cards.order.v1"
    static let hiddenKey = "body.cards.hidden.v1"
    static let liftKey = "body.cards.liftDiet.v1"
    /// 还没自己排过：沿用旧的「今天还差 / 身体数据 / 习惯打卡」三大块的设置
    static let inherit = "inherit"

    static func order(from raw: String, oldOrderRaw: String = "") -> [BodyCard] {
        var out: [BodyCard] = []
        if raw == inherit {
            for m in HomeLayout.order(from: oldOrderRaw) { out += cards(in: m) }
        } else {
            out = raw.split(separator: ",").compactMap { BodyCard(rawValue: String($0)) }
        }
        var seen = Set<BodyCard>()
        out = out.filter { seen.insert($0).inserted }
        // 以后新加的卡片补在最后
        return out + BodyCard.allCases.filter { !seen.contains($0) }
    }

    static func hidden(from raw: String, oldHiddenRaw: String = "") -> Set<BodyCard> {
        if raw == inherit {
            return Set(HomeLayout.hidden(from: oldHiddenRaw).flatMap { cards(in: $0) })
        }
        return Set(raw.split(separator: ",").compactMap { BodyCard(rawValue: String($0)) })
    }

    private static func cards(in m: HomeModule) -> [BodyCard] {
        switch m {
        case .todo: return [.todo]
        case .body: return [.diet, .water, .supp, .sleep, .weight, .steps, .lab, .more]
        case .habits: return [.habits]
        default: return []
        }
    }

    static func encode(_ cards: [BodyCard]) -> String { cards.map(\.rawValue).joined(separator: ",") }
    static func encode(_ cards: Set<BodyCard>) -> String { encode(BodyCard.allCases.filter { cards.contains($0) }) }

    /// 实际画的顺序：去掉隐藏的；lifted 时饮食提到最前面（存的顺序不变，第二天又回原位）
    static func visible(order: [BodyCard], hidden: Set<BodyCard>, lifted: Bool) -> [BodyCard] {
        let shown = order.filter { $0.available && !hidden.contains($0) }
        guard lifted, shown.contains(.diet) else { return shown }
        return [.diet] + shown.filter { $0 != .diet }
    }

    /// 把 card 拖到 target 的位置：往后拖放到它后面，往前拖放到它前面
    static func move(_ card: BodyCard, onto target: BodyCard, in order: [BodyCard], lifted: Bool) -> [BodyCard] {
        guard card != target, let from = order.firstIndex(of: card), let to = order.firstIndex(of: target) else { return order }
        var out = order
        out.remove(at: from)
        if lifted && target == .diet {
            // 饮食这时钉在最上面，拖到它那里就是排到最前
            out.insert(card, at: 0)
        } else {
            out.insert(card, at: min(to, out.count))
        }
        return out
    }

    /// 分行：整行的自己一行，半宽的两张一行；前面有空位就把后面的半宽卡补上去
    static func rows(half: [Bool]) -> [[Int]] {
        var rows: [[Int]] = []
        var open: Int? = nil
        for (i, h) in half.enumerated() {
            if !h {
                rows.append([i])
            } else if let r = open {
                rows[r].append(i)
                open = nil
            } else {
                rows.append([i])
                open = rows.count - 1
            }
        }
        return rows
    }
}

private struct HalfWidthKey: LayoutValueKey { static let defaultValue = false }

extension View {
    func bodyHalfWidth(_ on: Bool) -> some View { layoutValue(key: HalfWidthKey.self, value: on) }
}

/// 身体页的卡片排版。卡片一直是同一个视图，换位置时才能滑过去，不会闪一下
struct BodyFlow: Layout {
    var spacing: CGFloat = 12

    private func heights(_ subviews: Subviews, _ rows: [[Int]], _ width: CGFloat) -> [CGFloat] {
        rows.map { row in
            row.map { subviews[$0].sizeThatFits(.init(width: itemWidth(subviews[$0], width), height: nil)).height }.max() ?? 0
        }
    }

    private func itemWidth(_ v: LayoutSubview, _ width: CGFloat) -> CGFloat {
        v[HalfWidthKey.self] ? max(0, (width - spacing) / 2) : width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 360, height: 0)).width
        let rows = BodyLayout.rows(half: subviews.map { $0[HalfWidthKey.self] })
        let hs = heights(subviews, rows, width)
        return CGSize(width: width, height: hs.reduce(0, +) + spacing * CGFloat(max(0, hs.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = BodyLayout.rows(half: subviews.map { $0[HalfWidthKey.self] })
        let hs = heights(subviews, rows, bounds.width)
        var y = bounds.minY
        for (r, row) in rows.enumerated() {
            for (col, i) in row.enumerated() {
                let w = itemWidth(subviews[i], bounds.width)
                subviews[i].place(
                    at: CGPoint(x: bounds.minX + CGFloat(col) * (w + spacing), y: y),
                    anchor: .topLeading,
                    proposal: .init(width: w, height: hs[r])
                )
            }
            y += hs[r] + spacing
        }
    }
}

// MARK: - 动效

/// 刚打开时从下面依次升起来，只走一次
struct CardRise: ViewModifier {
    let index: Int
    let shown: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 36)
            .animation(Motion.reduce ? nil : .spring(response: 0.55, dampingFraction: 0.8).delay(0.12 + Double(index) * 0.06), value: shown)
    }
}

/// 排列卡片时轻轻晃，提示可以拖
struct CardJiggle: ViewModifier {
    let on: Bool
    let seed: Int
    let degrees: Double
    @State private var tilt = false

    func body(content: Content) -> some View {
        let active = on && !Motion.reduce
        content
            .animation(
                tilt && active ? .easeInOut(duration: 0.13 + Double(seed % 4) * 0.012).repeatForever(autoreverses: true) : .easeOut(duration: 0.15)
            ) { view in
                view.rotationEffect(.degrees(tilt && active ? degrees : 0))
            }
            .rotationEffect(.degrees(active ? -degrees / 2 : 0))
            .onAppear { if active { tilt = true } }
            .onChange(of: active) { _, v in tilt = v }
    }
}

/// 喝水卡里的水面：记一杯时涨起来再落回去，走完就停
struct WaterWave: View {
    let tint: Color
    let start: Date
    static let length = 1.3

    var body: some View {
        TimelineView(.animation) { ctx in
            let q = ctx.date.timeIntervalSince(start) / Self.length
            let level = q > 0 && q < 1 ? sin(.pi * q) : 0
            Canvas { g, size in
                guard level > 0.01 else { return }
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height))
                let top = size.height - size.height * 0.53 * level
                for x in stride(from: 0, through: size.width + 6, by: 6) {
                    p.addLine(to: CGPoint(x: x, y: top + sin(x / 24 + q * 12) * 5 * level))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height))
                p.closeSubpath()
                g.fill(p, with: .color(tint.opacity(0.22)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 水滴从「+ 一杯」飞进喝水卡：两头的位置
struct WaterDropKey: PreferenceKey {
    enum End { case from, to }
    static var defaultValue: [End: SwiftUI.Anchor<CGPoint>] = [:]
    static func reduce(value: inout [End: SwiftUI.Anchor<CGPoint>], nextValue: () -> [End: SwiftUI.Anchor<CGPoint>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct WaterDropFlight: View {
    let from: CGPoint
    let to: CGPoint
    @State private var p = 0.0
    static let length = 0.47

    var body: some View {
        DropAt(p: p, from: from, to: to)
            .onAppear { withAnimation(.easeIn(duration: Self.length)) { p = 1 } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private struct DropAt: View, Animatable {
        var p: Double
        let from: CGPoint
        let to: CGPoint
        var animatableData: Double {
            get { p }
            set { p = newValue }
        }

        var body: some View {
            Image(systemName: "drop.fill")
                .font(.system(size: 22))
                .foregroundStyle(HomeChipColor.water)
                .scaleEffect(1.2 - 0.3 * p)
                .opacity(p >= 1 ? 0 : 1)
                .position(
                    x: from.x + (to.x - from.x) * p,
                    y: from.y + (to.y - from.y) * p - 70 * sin(.pi * p)
                )
        }
    }
}

// MARK: - 排列时底下的托盘

struct BodyEditTray: View {
    @Binding var liftDiet: Bool
    let hidden: [BodyCard]
    let onRestore: (BodyCard) -> Void

    var body: some View {
        let zh = AppLang.isChinese
        VStack(alignment: .leading, spacing: 12) {
            if FeatureFlags.diet {
                Toggle(isOn: $liftDiet) {
                    Text(verbatim: zh ? "记过饮食就提到最上面" : "Move Diet up after logging")
                        .font(.system(size: 17, weight: .medium))
                        .lineLimit(2)
                }
                .toggleStyle(GreenSwitch())
                .accessibilityIdentifier("bodyLiftDietToggle")
                GlassDivider()
            }
            Text(verbatim: hidden.isEmpty
                ? (zh ? "现在没有隐藏的卡片" : "No hidden cards")
                : (zh ? "已隐藏，点一下放回来" : "Hidden. Tap to put back."))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if !hidden.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(hidden) { c in
                            Button { onRestore(c) } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: c.symbol).foregroundStyle(c.tint)
                                    Text(verbatim: c.title()).foregroundStyle(Color.primary)
                                    Image(systemName: "plus").foregroundStyle(.secondary)
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(height: 40)
                                .background(Capsule().fill(HomeChipColor.surface))
                                .contentShape(Capsule())
                            }
                            .buttonStyle(PressScale())
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                            .accessibilityIdentifier("bodyRestore_\(c.rawValue)")
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 24, y: 6)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 720)
        .accessibilityIdentifier("bodyEditTray")
    }
}
