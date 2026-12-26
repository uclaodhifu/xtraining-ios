import SwiftUI
import UIKit

/// 首页品牌渐变 X 几何图形（右半幅贯穿上下边缘的双斜杠 X）
struct BrandXGraphic: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        let barW = h * 0.24
        let cx = w * 0.77
        let cy = h * 0.50
        let dx = h * 0.42

        // 左上 → 右下斜杠
        p.move(to: CGPoint(x: cx - dx - barW * 0.5, y: -4))
        p.addLine(to: CGPoint(x: cx - dx + barW * 0.5, y: -4))
        p.addLine(to: CGPoint(x: cx + dx + barW * 0.5, y: h + 4))
        p.addLine(to: CGPoint(x: cx + dx - barW * 0.5, y: h + 4))
        p.closeSubpath()

        // 右上 → 左下斜杠
        p.move(to: CGPoint(x: cx + dx - barW * 0.5, y: -4))
        p.addLine(to: CGPoint(x: cx + dx + barW * 0.5, y: -4))
        p.addLine(to: CGPoint(x: cx - dx + barW * 0.5, y: h + 4))
        p.addLine(to: CGPoint(x: cx - dx - barW * 0.5, y: h + 4))
        p.closeSubpath()

        _ = cy
        return p
    }
}

/// 首页滚动状态：抽离到独立 ObservableObject，只有真正依赖它的小视图（顶部遮罩 / 小地球）去观察
final class HomeScrollState: ObservableObject {
    @Published var isScrolled = false
    @Published var isScrolling = false

    func setScrolled(_ next: Bool) {
        if isScrolled != next {
            isScrolled = next
        }
    }

    func setScrolling(_ next: Bool) {
        if isScrolling != next {
            isScrolling = next
        }
    }
}

/// 零 @Published 的生命周期容器：让 HomeView 用 @StateObject 稳定持有 HomeScrollState，却不订阅其 objectWillChange
private final class HomeScrollBox: ObservableObject {
    let state: HomeScrollState
    init(state: HomeScrollState = HomeScrollState()) {
        self.state = state
    }
}

private struct HomeScrollPastTopKey: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = nextValue()
    }
}

/// iOS 17 兜底：使用 .global 坐标与固定阈值比较，不再依赖外层 GeometryReader 传 safeTop
private struct LegacyScrollThresholdReader: View {
    private static var topThreshold: CGFloat {
        let safeTop = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .windows
            .first?
            .safeAreaInsets.top ?? 47
        return max(16, safeTop - 4)
    }

    var body: some View {
        GeometryReader { g in
            Color.clear.preference(
                key: HomeScrollPastTopKey.self,
                value: g.frame(in: .global).minY < Self.topThreshold
            )
        }
    }
}

/// 首页右上角 40×40 打卡地球小圆球（滚动或离屏自动停转，避免首页掉帧）
private struct HomeGlobeBallButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var scroll: HomeScrollState
    @ObservedObject private var gs = GymStore.shared
    let onTap: () -> Void
    @State private var isVisible = false
    @State private var cachedDots: [(Double, Double)] = []

    var body: some View {
        Button {
            Haptic.tap()
            onTap()
        } label: {
            ZStack {
                TimelineView(.animation(minimumInterval: 1 / 10, paused: Motion.calm || scroll.isScrolling || !isVisible)) { tl in
                    let spin = Motion.calm ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) * 8
                    GlobeBall(
                        proj: GlobeProj(lon0: 112 - spin, lat0: 25, r: 20, c: CGPoint(x: 20, y: 20)),
                        dots: cachedDots,
                        small: true
                    )
                }
                .frame(width: 40, height: 40)
                .clipShape(Circle())

                // 强调色小红点表示「我的健身房」
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 6, height: 6)
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                    .offset(x: 6, y: -5)
            }
            .frame(width: 40, height: 40)
            .overlay(
                Circle().strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10),
                    lineWidth: 0.5
                )
            )
            .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeGlobeBall")
        .accessibilityLabel(AppLang.isChinese ? "打卡地球" : "Gym Globe")
        .onAppear {
            isVisible = true
            cachedDots = (gs.world?.gyms ?? []).prefix(30).map { ($0.lon, $0.lat) }
        }
        .onDisappear {
            isVisible = false
        }
        .onReceive(gs.$world) { world in
            cachedDots = (world?.gyms ?? []).prefix(30).map { ($0.lon, $0.lat) }
        }
    }
}

/// 顶部渐隐遮罩：独立观察 scroll，常驻视图树用 opacity 切换，内部自读安全区，不包裹首页主体。
/// iOS 26 已去掉昂贵的 .ultraThinMaterial 材质层，仅保留极轻量的背景色渐变以防隐藏导航栏时内容与状态栏重叠；
/// iOS 17–25 保持原有 .ultraThinMaterial + 背景色外观。
private struct HomeTopFade: View {
    @ObservedObject var scroll: HomeScrollState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            VStack(spacing: 0) {
                topFill
                    .frame(height: max(0, safeTop + 18))
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.78),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)
            .opacity(scroll.isScrolled && safeTop > 0 ? 1 : 0)
            .animation(.easeOut(duration: 0.16), value: scroll.isScrolled)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var topFill: some View {
        if #available(iOS 26.0, *) {
            Theme.bg(colorScheme).opacity(0.96)
        } else {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                Theme.bg(colorScheme)
                    .opacity(0.88)
            }
        }
    }
}

private struct CheckinBadge: Identifiable {
    let id: String
    let text: String
    let fill: Color
    let zIndex: Double
}

/// 首页右上好友头像胶囊：独立观察 GymStore，后台刷新打卡地球时不触发 HomeView 整页重算
private struct HomeFriendAvatarsCapsule: View {
    @ObservedObject private var gs = GymStore.shared
    let fallbackNickname: String
    let onTap: () -> Void

    private var recentCheckinBadges: [CheckinBadge] {
        let people = (gs.world?.gyms ?? [])
            .flatMap(\.recent)
            .filter { !gs.isBlocked($0.uid) && !$0.nick.trimmingCharacters(in: .whitespaces).isEmpty }
        var seen = Set<String>()
        var pickedPeople: [(uid: String, ch: String, fill: Color)] = []
        let palette: [Color] = [Color(hex: 0x6E6E77), Color(hex: 0x6366F1), Color(hex: 0x3A3A40)]
        for p in people {
            guard seen.insert(p.uid).inserted else { continue }
            let ch = String(p.nick.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
            pickedPeople.append((p.uid, ch, palette[pickedPeople.count % palette.count]))
            if pickedPeople.count == 2 { break }
        }
        if pickedPeople.isEmpty {
            let myInitial = String((fallbackNickname.isEmpty ? "X" : fallbackNickname).prefix(1)).uppercased()
            return [CheckinBadge(id: "me", text: myInitial, fill: Color(hex: 0x6E6E77), zIndex: 1)]
        }
        let total = pickedPeople.count
        return pickedPeople.enumerated().map { idx, item in
            CheckinBadge(id: item.uid, text: item.ch, fill: item.fill, zIndex: Double(total - idx))
        }
    }

    var body: some View {
        let badges = recentCheckinBadges
        GlassCapsuleButton(height: 40, horizontalPadding: 8) {
            Haptic.tap()
            onTap()
        } label: {
            HStack(spacing: -6) {
                ForEach(badges) { b in
                    ZStack {
                        Circle()
                            .fill(b.fill)
                        Text(verbatim: b.text)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 1))
                    .zIndex(b.zIndex)
                }
            }
        }
        .accessibilityLabel("Gym Globe")
    }
}

/// 首页固定「有氧」小胶囊按钮：独立观察 CardioController，计时中点击直接回到计时页
private struct HomeCardioQuickButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var cardio = CardioController.shared
    let onTap: () -> Void

    var body: some View {
        let active = cardio.isActive
        let dark = (colorScheme == .dark)
        Button {
            Haptic.tap()
            onTap()
        } label: {
            HStack(spacing: 6) {
                if active {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 7, height: 7)
                } else {
                    Image(systemName: "figure.run")
                        .font(.system(size: 13, weight: .medium))
                }
                Text(active
                     ? (AppLang.isChinese ? "有氧计时中" : "Cardio Live")
                     : (AppLang.isChinese ? "有氧" : "Cardio"))
                    .font(.system(size: 14, weight: active ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Theme.accent : Color.secondary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule()
                    .fill(
                        active
                            ? Theme.accent.opacity(dark ? 0.16 : 0.10)
                            : (dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            active
                                ? Theme.accent.opacity(dark ? 0.42 : 0.30)
                                : (dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)),
                            lineWidth: active ? 0.8 : 0.5
                        )
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeCardioQuickButton")
    }
}

/// 备赛入口小按钮：独立观察 PrepStore，避免影响 HomeView 与 HeroCardView 等值比较
private struct HomePrepButton: View {
    @ObservedObject private var prep = PrepStore.shared
    let onTap: () -> Void

    var body: some View {
        Button {
            Haptic.tap()
            onTap()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "trophy")
                    .font(.system(size: 12, weight: .medium))
                Text(
                    prep.daysLeft.map { $0 >= 0 ? String(localized: "Prep \($0)d") : String(localized: "Prep") }
                        ?? (prep.active ? String(localized: "Prep") : String(localized: "+ Prep"))
                )
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 独立 Equatable 首页大卡子视图

enum HomePhase: Equatable {
    case rest, before, during, after
}

struct HeroTopBannerView: View, Equatable {
    let tag: String
    let title: String
    let subtitle: String
    let buttonTitle: String
    let restGlass: Bool
    let isDoneGlass: Bool
    let onStartTap: () -> Void
    /// 首页顶部独立大卡：四个角都是圆角 28（老的一体大卡只圆上面两个角）
    var roundAllCorners: Bool = false
    /// 点文字区域进「开始训练」二级页（练到一半要完成训练、换一天等都在那里）
    var onOpenDetails: (() -> Void)? = nil
    /// 练到一半时的细进度条（0...1），nil 时不显示
    var progress: Double? = nil

    @State private var didPulseStart = false
    @State private var startPulseScale: CGFloat = 1.0

    static func == (lhs: HeroTopBannerView, rhs: HeroTopBannerView) -> Bool {
        lhs.tag == rhs.tag
            && lhs.title == rhs.title
            && lhs.subtitle == rhs.subtitle
            && lhs.buttonTitle == rhs.buttonTitle
            && lhs.restGlass == rhs.restGlass
            && lhs.isDoneGlass == rhs.isDoneGlass
            && lhs.progress == rhs.progress
    }

    var body: some View {
        let bottomRadius: CGFloat = roundAllCorners ? 28 : 0
        let topShape = UnevenRoundedRectangle(
            topLeadingRadius: 28,
            bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: bottomRadius,
            topTrailingRadius: 28,
            style: .continuous
        )

        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 2) {
                    Text(tag)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if onOpenDetails != nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .foregroundStyle(.white.opacity(0.65))
                Text(title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(subtitle)
                    .font(.system(size: 14, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .contentShape(Rectangle())
            .onTapGesture {
                guard let onOpenDetails else { return }
                Haptic.tap()
                onOpenDetails()
            }
            .accessibilityAddTraits(onOpenDetails != nil ? .isButton : [])
            .accessibilityIdentifier("homeHeroDetailsArea")

            if let progress {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.20))
                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(progress > 0 ? 6 : 0, g.size.width * min(1, max(0, progress))))
                    }
                }
                .frame(height: 5)
                .padding(.horizontal, 20)
                .padding(.top, -6)
            }

            Button(action: onStartTap) {
                HStack(spacing: 10) {
                    if isDoneGlass {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .bold))
                    } else if !restGlass {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .black))
                    }
                    Text(buttonTitle)
                        .font(.system(size: 19, weight: .heavy))
                        .lineLimit(1)
                }
                .foregroundStyle(restGlass ? Color.white : Color.black)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background {
                    if restGlass {
                        ZStack {
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 4)
                                .padding(-4)
                            Capsule()
                                .fill(Color.white.opacity(0.16))
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.5)
                        }
                    } else {
                        ZStack {
                            Capsule()
                                .stroke(Color.white.opacity(0.24), lineWidth: 8)
                            Capsule()
                                .fill(Color.white)
                        }
                        .shadow(color: Theme.accent.opacity(0.38), radius: 16, y: 6)
                    }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("homeHeroActionButton")
            .scaleEffect(startPulseScale)
            .onAppear {
                guard !didPulseStart else { return }
                didPulseStart = true
                // 开屏动画还盖在上面时不做 pulse，避免白白占帧
                guard !Motion.reduce, LaunchGate.shared.splashDone else { return }
                startPulseScale = 0.94
                withAnimation(.spring(response: 0.44, dampingFraction: 0.58)) {
                    startPulseScale = 1.0
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: HomeView.heroBannerHeight)
        .background {
            ZStack {
                Color(hex: 0x121216)
                BrandXGraphic()
                    .fill(Theme.heroXGradient)
                    .drawingGroup()
            }
        }
        .clipShape(topShape)
    }
}

struct CycleDaySummary: Equatable {
    let exercises: Int
    let sets: Int
    let lastAgo: String?
}

struct CycleRowView: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme
    let steps: [[String]]
    let activeIndex: Int
    let isChinese: Bool
    var weekly: Bool = false
    var todayIndex: Int? = nil
    var orderedIndices: [Int]? = nil
    var summaries: [Int: CycleDaySummary] = [:]
    let onSelect: (Int) -> Void

    static func == (lhs: CycleRowView, rhs: CycleRowView) -> Bool {
        lhs.steps == rhs.steps
            && lhs.activeIndex == rhs.activeIndex
            && lhs.isChinese == rhs.isChinese
            && lhs.weekly == rhs.weekly
            && lhs.todayIndex == rhs.todayIndex
            && lhs.orderedIndices == rhs.orderedIndices
            && lhs.summaries == rhs.summaries
    }

    private var displayIndices: [Int] {
        if let orderedIndices, !orderedIndices.isEmpty {
            return orderedIndices.filter { $0 >= 0 && $0 < steps.count }
        }
        var base = Array(steps.indices)
        if let todayIndex, todayIndex >= 0, todayIndex < base.count, let pos = base.firstIndex(of: todayIndex) {
            base.remove(at: pos)
            base.insert(todayIndex, at: 0)
        }
        return base
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let indices = displayIndices
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(indices, id: \.self) { k in
                        let s = steps[k]
                        let on = (k == activeIndex)
                        let isToday = (todayIndex == k)
                        let dayLabel = weekly
                            ? Cycle.weekdayName(k, isChinese: isChinese)
                            : (isChinese ? "第\(k + 1)天" : "Day \(k + 1)")
                        let partTitle = s.isEmpty
                            ? (isChinese ? "休息" : "Rest")
                            : HomeView.partNamesJoined(s, separator: " + ", isChinese: isChinese)
                        let subText: String = {
                            if let sum = summaries[k], sum.exercises > 0 {
                                return isChinese
                                    ? "\(sum.exercises) 动作 · \(sum.sets) 组"
                                    : "\(sum.exercises) ex · \(sum.sets) sets"
                            }
                            if isToday {
                                return isChinese ? "计划今天" : "Scheduled today"
                            }
                            if let ago = summaries[k]?.lastAgo {
                                return isChinese ? "上次 \(ago)" : "Last \(ago)"
                            }
                            return isChinese ? "点此开练" : "Tap to train"
                        }()

                        Button {
                            Haptic.tap()
                            onSelect(k)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 4) {
                                    HStack(spacing: 3) {
                                        Text(dayLabel)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(on ? Theme.accent : Color.secondary)
                                        if isToday {
                                            Text(isChinese ? "· 今天" : "· Today")
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(on ? Theme.accent.opacity(0.85) : Color.secondary)
                                        }
                                    }
                                    .lineLimit(1)

                                    Spacer(minLength: 4)

                                    ZStack {
                                        if on {
                                            Circle()
                                                .fill(Theme.accent)
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : Color.white)
                                        } else {
                                            Circle()
                                                .strokeBorder(
                                                    Color.primary.opacity(dark ? 0.18 : 0.14),
                                                    lineWidth: 1.2
                                                )
                                        }
                                    }
                                    .frame(width: 18, height: 18)
                                }

                                Text(partTitle)
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)

                                Text(subText)
                                    .font(.system(size: 12, weight: .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                            .frame(minWidth: 106, alignment: .leading)
                            .background {
                                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                                shape
                                    .fill(
                                        on
                                            ? Theme.accent.opacity(dark ? 0.14 : 0.08)
                                            : Color(.tertiarySystemFill)
                                    )
                                    .overlay(
                                        shape.strokeBorder(
                                            on ? Theme.accent : Color.primary.opacity(dark ? 0.08 : 0.05),
                                            lineWidth: on ? 1.5 : 0.5
                                        )
                                    )
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("cycleDayCard_\(k)")
                        .id(k)
                    }
                }
                .padding(.vertical, 1)
                .padding(.trailing, 2)
            }
            .onAppear {
                if indices.contains(activeIndex) {
                    proxy.scrollTo(activeIndex, anchor: .center)
                }
            }
            .onChange(of: activeIndex) { _, next in
                if indices.contains(next) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
            }
        }
    }
}

struct IdeaRowItem: Equatable, Identifiable {
    let id: String
    let displayName: String
    let lastText: String?
    var rawName: String = ""
    var setCount: Int? = nil
    var targetReps: String? = nil
    var lastOnlyText: String? = nil
}

struct IdeasView: View, Equatable {
    let items: [IdeaRowItem]

    var body: some View {
        if !items.isEmpty {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item.id != items.first?.id {
                        GlassDivider()
                    }
                    HStack(spacing: 8) {
                        Text(item.displayName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer()
                        if let lastText = item.lastText {
                            Text(lastText)
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Not trained yet")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }
}

struct PlanBottomBar: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme
    let trained: Bool
    let setCount: Int
    let isRest: Bool
    let isDone: Bool
    let cycleOn: Bool
    let onToggleRest: () -> Void
    let onFinishWorkout: () -> Void
    let onKeepTraining: () -> Void
    var onOpenCardio: () -> Void = {}
    let onShowCycle: () -> Void
    let onShowPrep: () -> Void

    static func == (lhs: PlanBottomBar, rhs: PlanBottomBar) -> Bool {
        lhs.trained == rhs.trained
            && lhs.setCount == rhs.setCount
            && lhs.isRest == rhs.isRest
            && lhs.isDone == rhs.isDone
            && lhs.cycleOn == rhs.cycleOn
    }

    var body: some View {
        if !trained {
            HStack(spacing: 8) {
                graySmallCapsuleButton(
                    title: isRest ? String(localized: "Train Anyway") : String(localized: "Rest Today"),
                    systemImage: isRest ? "figure.strengthtraining.traditional" : "moon.zzz",
                    action: onToggleRest
                )
                .accessibilityIdentifier("homeRestToggleButton")
                if FeatureFlags.cardioWatch {
                    HomeCardioQuickButton(onTap: onOpenCardio)
                }
                Spacer(minLength: 8)
                cycleAndPrepButtons
            }
        } else if !isDone {
            VStack(spacing: 16) {
                AccentCapsuleButton(
                    title: String(localized: "Finish Workout · \(setCount) sets"),
                    systemImage: "checkmark",
                    height: 48,
                    action: onFinishWorkout
                )
                .accessibilityIdentifier("homeFinishWorkoutButton")

                HStack(spacing: 8) {
                    if FeatureFlags.cardioWatch {
                        HomeCardioQuickButton(onTap: onOpenCardio)
                    }
                    Spacer(minLength: 8)
                    cycleAndPrepButtons
                }
            }
        } else {
            HStack(spacing: 8) {
                graySmallCapsuleButton(
                    title: String(localized: "Keep Training"),
                    systemImage: "arrow.uturn.backward",
                    action: onKeepTraining
                )
                .accessibilityIdentifier("homeKeepTrainingButton")
                if FeatureFlags.cardioWatch {
                    HomeCardioQuickButton(onTap: onOpenCardio)
                }
                Spacer(minLength: 8)
                cycleAndPrepButtons
            }
        }
    }

    private func graySmallCapsuleButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                    .overlay(
                        Capsule().strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                            lineWidth: 0.5
                        )
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }

    private var cycleAndPrepButtons: some View {
        HStack(spacing: 16) {
            Button {
                Haptic.tap()
                onShowCycle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "repeat")
                        .font(.system(size: 12, weight: .medium))
                    Text(cycleOn ? String(localized: "Split Cycle") : String(localized: "+ Cycle"))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HomePrepButton(onTap: onShowPrep)
        }
    }
}

struct HeroCardView: View, Equatable {
    let banner: HeroTopBannerView
    let cycleOn: Bool
    let cycleSteps: [[String]]
    let cycleIndex: Int
    var cycleWeekly: Bool = false
    var todayCycleIndex: Int? = nil
    var orderedCycleIndices: [Int] = []
    var cycleDaySummaries: [Int: CycleDaySummary] = [:]
    var templateDayLabel: String = ""
    var manualPicked: Bool = false
    let isChinese: Bool
    let chosenParts: [String]
    let restItems: [(String, String)]
    let ideaItems: [IdeaRowItem]
    // 今天有动作模板：默认收起部位按钮（可一键展开自选，选部位自动匹配同部位模板日），下方列表展示模板动作
    var templateMode: Bool = false
    let trained: Bool
    let setCount: Int
    let isRest: Bool
    let isDone: Bool
    let onSelectCycle: (Int) -> Void
    let onChangeChosen: ([String]) -> Void
    let onToggleRest: () -> Void
    let onFinishWorkout: () -> Void
    let onKeepTraining: () -> Void
    var onOpenCardio: () -> Void = {}
    let onShowCycle: () -> Void
    let onShowPrep: () -> Void

    @State private var showManualParts = false

    static func == (lhs: HeroCardView, rhs: HeroCardView) -> Bool {
        lhs.banner == rhs.banner
            && lhs.cycleOn == rhs.cycleOn
            && lhs.cycleSteps == rhs.cycleSteps
            && lhs.cycleIndex == rhs.cycleIndex
            && lhs.cycleWeekly == rhs.cycleWeekly
            && lhs.todayCycleIndex == rhs.todayCycleIndex
            && lhs.orderedCycleIndices == rhs.orderedCycleIndices
            && lhs.cycleDaySummaries == rhs.cycleDaySummaries
            && lhs.templateDayLabel == rhs.templateDayLabel
            && lhs.manualPicked == rhs.manualPicked
            && lhs.templateMode == rhs.templateMode
            && lhs.isChinese == rhs.isChinese
            && lhs.chosenParts == rhs.chosenParts
            && lhs.restItems.count == rhs.restItems.count
            && zip(lhs.restItems, rhs.restItems).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
            && lhs.ideaItems == rhs.ideaItems
            && lhs.trained == rhs.trained
            && lhs.setCount == rhs.setCount
            && lhs.isRest == rhs.isRest
            && lhs.isDone == rhs.isDone
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let chosenBinding = Binding<[String]>(
            get: { chosenParts },
            set: { onChangeChosen($0) }
        )
        let showingParts = !templateMode || showManualParts || manualPicked

        VStack(alignment: .leading, spacing: 0) {
            banner.equatable()
            GlassDivider()
            VStack(alignment: .leading, spacing: 16) {
                if cycleOn {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(isChinese ? "选哪天练（计划不变）" : "Pick any day (keeps schedule)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.secondary)
                            Spacer(minLength: 4)
                            if templateMode {
                                Button {
                                    Haptic.tap()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                        showManualParts.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(
                                            showingParts
                                                ? (isChinese ? "收起部位" : "Hide Parts")
                                                : (isChinese ? "自选部位" : "Pick Parts")
                                        )
                                        Image(systemName: showingParts ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(showingParts ? Theme.accent : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("homeToggleManualPartsButton")
                            }
                        }

                        CycleRowView(
                            steps: cycleSteps,
                            activeIndex: cycleIndex,
                            isChinese: isChinese,
                            weekly: cycleWeekly,
                            todayIndex: todayCycleIndex,
                            orderedIndices: orderedCycleIndices,
                            summaries: cycleDaySummaries,
                            onSelect: { k in
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                    showManualParts = false
                                    onSelectCycle(k)
                                }
                            }
                        )
                        .equatable()
                    }
                }
                if showingParts {
                    PartChips(parts: Parts.all, selected: chosenBinding)
                }
                if !templateMode {
                    FlowRow(items: restItems)
                        .equatable()
                }
                if templateMode {
                    let tplHeader: String = {
                        if templateDayLabel.isEmpty {
                            return isChinese ? "今天的模板" : "Today's Template"
                        }
                        return isChinese ? "\(templateDayLabel)的模板" : "\(templateDayLabel) Template"
                    }()
                    Text(tplHeader)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                        .padding(.bottom, -8)
                }
                IdeasView(items: ideaItems)
                    .equatable()
                PlanBottomBar(
                    trained: trained,
                    setCount: setCount,
                    isRest: isRest,
                    isDone: isDone,
                    cycleOn: cycleOn,
                    onToggleRest: onToggleRest,
                    onFinishWorkout: onFinishWorkout,
                    onKeepTraining: onKeepTraining,
                    onOpenCardio: onOpenCardio,
                    onShowCycle: onShowCycle,
                    onShowPrep: onShowPrep
                )
                .equatable()
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(shape)
        .solidCardSurface(in: shape)
    }
}

enum HomeRoute: Hashable, CaseIterable {
    case supplements
    case sleep
    case steps
    case diet
    case prList
    case progress
    case streak
}

struct HomeView: View {
    enum TestProbe {
        case banner
        case card
        case homeHero
        case startPage
    }

    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var weatherStore = HomeWeatherStore.shared
    @ObservedObject private var moodStore = MoodStore.shared
    @ObservedObject private var musicStore = WorkoutMusicStore.shared
    var onSelectProgressTab: (() -> Void)? = nil
    var testProbe: TestProbe? = nil
    var onBodyEval: (() -> Void)? = nil

    @StateObject private var scrollBox: HomeScrollBox
    @AppStorage("brandTitle") private var brandTitle = ""
    @State private var editTitle = false
    @State private var celebrate = false
    @State private var picked: [String]? = nil
    @State private var editing: Workout? = nil
    @State private var entryScrollToExID: UUID? = nil
    @State private var viewing: Workout? = nil   // 点已有记录：纯有氧开有氧详情，其他开记录页
    @State private var summaryWorkout: Workout? = nil   // 练完后点「看小结」只读打开小结页
    @State private var hasDraft = EntryDraft.hasDraft
    @State private var draftSnapshot: Workout? = nil
    @State private var homeUndo: UndoItem? = nil
    @State private var path: [HomeRoute] = []
    @State private var showCycle = false
    @State private var showStartPage = false   // 首页大卡「开始训练」→ 二级页
    @State private var showLayoutEditor = false
    @AppStorage(HomeLayout.orderKey) private var layoutOrderRaw = ""
    @AppStorage(HomeLayout.hiddenKey) private var layoutHiddenRaw = ""
    @State private var pickedDay: Int? = nil   // 按星期排时，临时换成别的一天的模板（只影响今天）
    @State private var pickedDayDate = ""
    @State private var showPrep = false
    @State private var showGlobe = false
    @State private var showWeight = false
    @State private var showMoodSheet = false
    @State private var showWeatherSheet = false
    @State private var showWeatherPermissionAlert = false
    @State private var showMusicEmptyGuide = false
    @State private var showCardioSetup = false
    @State private var showCardioLive = false
    @State private var showMusicHub = false
    @State private var musicDetailSession: WorkoutMusicSession? = nil
    @State private var todayDateTick = Date()
    @State private var contentAppeared = DemoMode.active || Motion.reduce

    init(
        onSelectProgressTab: (() -> Void)? = nil,
        testProbe: TestProbe? = nil,
        scrollState: HomeScrollState? = nil,
        onBodyEval: (() -> Void)? = nil
    ) {
        self.onSelectProgressTab = onSelectProgressTab
        self.testProbe = testProbe
        self.onBodyEval = onBodyEval
        _scrollBox = StateObject(wrappedValue: HomeScrollBox(state: scrollState ?? HomeScrollState()))
    }

    private var cycleOn: Bool { store.cycle.on && (store.cycle.isWeekly || !store.cycle.start.isEmpty) }
    private var scheduledTodayIndex: Int { store.cycle.index(on: Day.today) }
    private var effectivePickedDay: Int? { pickedDayDate == Day.today ? pickedDay : nil }
    private var selectedDayIndex: Int {
        Self.selectedCycleIndex(cycle: store.cycle, pickedDay: effectivePickedDay)
    }
    private var matchedTemplate: (dayIndex: Int, plan: [PrepEx])? {
        Self.resolvedTemplateDay(
            cycle: store.cycle,
            cycleOn: cycleOn,
            selectedDayIndex: selectedDayIndex,
            pickedParts: picked
        )
    }
    private var cycleIndex: Int {
        matchedTemplate?.dayIndex ?? selectedDayIndex
    }
    // 今天用的动作模板：点任何一天用那天的模板；手动选部位时自动匹配同部位模板日，找不到才回落为空
    private var activePlan: [PrepEx] {
        matchedTemplate?.plan ?? []
    }

    static func activeCycleIndex(cycle: Cycle, pickedDay: Int?, on day: String = Day.today) -> Int {
        if cycle.isWeekly, let k = pickedDay, k >= 0, k < cycle.steps.count { return k }
        return cycle.index(on: day)
    }

    /// 首页任选一天（无论按星期还是按循环，都只影响今天，不改计划原顺序）
    static func selectedCycleIndex(cycle: Cycle, pickedDay: Int?, on day: String = Day.today) -> Int {
        if let k = pickedDay, k >= 0, k < cycle.steps.count { return k }
        return cycle.index(on: day)
    }

    /// 解析首页当前应使用的动作模板：手动选部位自动匹配同部位模板日，找不到返回 nil
    static func resolvedTemplateDay(
        cycle: Cycle,
        cycleOn: Bool,
        selectedDayIndex: Int,
        pickedParts: [String]?
    ) -> (dayIndex: Int, plan: [PrepEx])? {
        guard cycleOn else { return nil }
        if let pickedParts {
            guard let matched = cycle.matchingPlanDayIndex(for: pickedParts) else { return nil }
            let plan = cycle.plan(at: matched)
            return plan.isEmpty ? nil : (matched, plan)
        }
        let plan = cycle.plan(at: selectedDayIndex)
        return plan.isEmpty ? nil : (selectedDayIndex, plan)
    }

    private var cycleStep: [String] { cycleOn && cycleIndex < store.cycle.steps.count ? store.cycle.steps[cycleIndex] : [] }

    // MARK: - 可单测的纯逻辑函数
    /// 与移除底部统计条前的实测渲染高度一致（843px @ 3x = 281pt，iPhone / iPad 相同）
    static let heroBannerHeight: CGFloat = 281

    static func resolvedChosen(
        picked: [String]?,
        cycleOn: Bool,
        cycleStep: [String],
        todaysParts: [String]
    ) -> [String] {
        if let picked { return picked }
        if cycleOn { return cycleStep }
        if !todaysParts.isEmpty {
            return Parts.all.filter { todaysParts.contains($0) }
        }
        return []
    }

    static func partNamesJoined(
        _ parts: [String],
        separator: String = " + ",
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        parts.map { isChinese ? $0 : Parts.englishName($0) }.joined(separator: separator)
    }

    static func homePhase(hasDraft: Bool, trained: Bool, isRestOnly: Bool, done: Bool) -> HomePhase {
        if hasDraft { return .during }
        if trained { return done ? .after : .during }
        return isRestOnly ? .rest : .before
    }

    /// 草稿进度：与小结共用 `AutoRest.effectiveProgress` 同一口径
    static func draftProgress(in exercises: [Exercise]) -> (done: Int, total: Int) {
        AutoRest.effectiveProgress(in: exercises)
    }

    /// 这周计划 / 大队长 / 今天还差 三个模块只在有未保存草稿时收起，没有草稿就一直显示
    static func shouldCollapseHomeModules(hasDraft: Bool) -> Bool {
        hasDraft
    }

    /// 判断今天存盘的训练是否只有有氧（没有任何力量或计时动作）
    static func isCardioOnlyToday(_ todays: [Workout]) -> Bool {
        guard !todays.isEmpty else { return false }
        return todays.allSatisfy { w in
            if w.exercises.isEmpty {
                return !w.parts.isEmpty && w.parts.allSatisfy { $0 == "有氧" }
            }
            return w.exercises.allSatisfy(\.isCardio)
        }
    }

    /// 今天所有已记录有氧的总分钟数
    static func cardioMinutes(in todays: [Workout]) -> Int {
        Int(todays.reduce(0.0) { $0 + $1.cardioMin }.rounded())
    }

    /// 从首页打开只读小结：使用该次训练最后的 editedAt 作为截止时间，避免隔几小时再看时长漂移
    static func summaryForWorkout(
        _ w: Workout,
        history: [Workout],
        now: Date = Date(),
        isChinese: Bool = AppLang.isChinese
    ) -> WorkoutSummary {
        let ref = w.editedAt > 0 ? Date(timeIntervalSince1970: w.editedAt) : now
        return WorkoutSummary.build(workout: w, history: history, now: ref, isChinese: isChinese)
    }

    struct DuringHeroContent: Equatable {
        let tag: String
        let title: String
        let subtitle: String?
        let progress: Double?
    }

    /// `.during` 状态的大卡文案纯函数（覆盖：有草稿 / 无草稿仅做有氧 / 无草稿已练力量；拿不到时长时不编数）
    static func duringHeroContent(
        draft: Workout?,
        todays: [Workout],
        targetSetsForSaved: Int,
        now: Date = Date(),
        isChinese: Bool = AppLang.isChinese
    ) -> DuringHeroContent {
        if let draft {
            let prog = draftProgress(in: draft.exercises)
            let left = max(0, prog.total - prog.done)
            let elapsedMin = TodayTraining.minutes(startMs: draft.createdAt, endSec: now.timeIntervalSince1970)
            let rawParts = draft.parts.isEmpty ? Array(Set(draft.exercises.compactMap { Parts.of($0.name) })) : draft.parts
            let orderedParts = Parts.all.filter { rawParts.contains($0) }
            let partLabel = orderedParts.isEmpty
                ? (isChinese ? "训练" : "Workout")
                : partNamesJoined(orderedParts, separator: " + ", isChinese: isChinese)
            let tag: String = {
                if let m = elapsedMin {
                    return isChinese ? "正在练 · \(m) 分钟" : "In progress · \(m) min"
                }
                return isChinese ? "正在练" : "In progress"
            }()
            let title = left > 0
                ? (isChinese ? "\(partLabel)，还差 \(left) 组" : "\(partLabel) · \(left) sets left")
                : (isChinese ? "\(partLabel)，已做 \(prog.done) 组" : "\(partLabel) · \(prog.done) sets done")
            let subtitle: String = {
                if let next = AutoRest.nextUp(in: draft.exercises, anchor: nil) {
                    let nextEx = draft.exercises[next.exerciseIndex]
                    let nextSet = nextEx.sets[next.setIndex]
                    let exLb = WU.lb(for: nextEx.name)
                    let targetStr: String = {
                        if nextEx.isTimed {
                            let sec = TimedExercise.seconds(of: nextSet)
                            return sec > 0 ? TimedExercise.setLabel(nextSet, inLb: exLb) : ""
                        }
                        let wDisp = WU.displayString(fromStoredKg: nextSet.w, inLb: exLb)
                        let unit = WU.symbol(for: nextEx.name)
                        if !wDisp.isEmpty && !nextSet.r.isEmpty { return "\(wDisp) \(unit) × \(nextSet.r)" }
                        if !wDisp.isEmpty { return "\(wDisp) \(unit)" }
                        return ""
                    }()
                    let exName = nextEx.displayName
                    let body = targetStr.isEmpty ? exName : "\(exName) \(targetStr)"
                    return isChinese ? "下一组：\(body)" : "Next: \(body)"
                }
                return isChinese ? "都练完了，点继续保存" : "All sets done — tap Continue to save"
            }()
            let progress = prog.total > 0 ? Double(prog.done) / Double(prog.total) : nil
            return DuringHeroContent(tag: tag, title: title, subtitle: subtitle, progress: progress)
        }

        if isCardioOnlyToday(todays) {
            let mins = cardioMinutes(in: todays)
            let tag = isChinese ? "今天练过了" : "Trained today"
            let title = isChinese ? "有氧" : "Cardio"
            let subtitle: String = {
                if mins > 0 {
                    return isChinese ? "\(mins) 分钟" : "\(mins) min"
                }
                return isChinese ? "已完成有氧" : "Cardio logged"
            }()
            return DuringHeroContent(tag: tag, title: title, subtitle: subtitle, progress: nil)
        }

        let ws = todays.sorted { $0.createdAt < $1.createdAt }
        let parts = Array(Set(ws.flatMap(\.parts)))
        let orderedParts = Parts.all.filter { parts.contains($0) }
        let partLabel = orderedParts.isEmpty
            ? (isChinese ? "训练" : "Workout")
            : partNamesJoined(orderedParts, separator: " + ", isChinese: isChinese)
        let doneSets = ws.reduce(0) { $0 + AutoRest.effectiveProgress(in: $1.exercises).done }
        let left = max(0, targetSetsForSaved - doneSets)
        let startMs = ws.map(\.createdAt).filter { $0 > 0 }.min() ?? 0
        let endSec = ws.map(\.editedAt).max() ?? 0
        let mins = TodayTraining.minutes(startMs: startMs, endSec: endSec)
        let tag: String = {
            if let mins {
                return isChinese ? "今天练过了 · \(mins) 分钟" : "Trained today · \(mins) min"
            }
            return isChinese ? "今天练过了" : "Trained today"
        }()
        let title = left > 0
            ? (isChinese ? "\(partLabel)，还差 \(left) 组" : "\(partLabel) · \(left) sets left")
            : partLabel
        let progress = targetSetsForSaved > 0 ? min(1, Double(doneSets) / Double(targetSetsForSaved)) : nil
        return DuringHeroContent(tag: tag, title: title, subtitle: nil, progress: progress)
    }

    /// `.after` 状态的大卡副标题（组数和总重量与小结共用同一口径）
    static func afterHeroSubtitle(
        todays: [Workout],
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        let doneSets = todays.reduce(0) { $0 + AutoRest.effectiveProgress(in: $1.exercises).done }
        let totalVolKg = todays.reduce(0.0) { $0 + AutoRest.effectiveVolumeKg(in: $1.exercises) }
        let ws = todays.sorted { $0.createdAt < $1.createdAt }
        let startMs = ws.map(\.createdAt).filter { $0 > 0 }.min() ?? 0
        let endSec = ws.map(\.editedAt).max() ?? 0
        let mins = TodayTraining.minutes(startMs: startMs, endSec: endSec)
        var segs: [String] = [isChinese ? "\(doneSets) 组" : "\(doneSets) sets"]
        if totalVolKg > 0 {
            let volDisp = Int(WU.display(totalVolKg).rounded())
            let volStr = NumberFormatter.localizedString(from: NSNumber(value: volDisp), number: .decimal)
            segs.append("\(volStr) \(WU.unit)")
        }
        if let mins {
            segs.append(isChinese ? "\(mins) 分钟" : "\(mins) min")
        }
        return segs.joined(separator: " · ")
    }

    static func startButtonTitle(
        hasDraft: Bool,
        trained: Bool,
        isRestOnly: Bool,
        chosen: [String],
        done: Bool = false,
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        if done && !hasDraft {
            return isChinese ? "看小结" : String(localized: "View Summary")
        }
        if hasDraft || trained {
            return isChinese ? "继续训练" : String(localized: "Continue Workout")
        }
        if isRestOnly {
            return isChinese ? "照常训练" : "Train Anyway"
        }
        if chosen.isEmpty {
            return isChinese ? "开始训练" : String(localized: "Start Workout")
        }
        let joined = partNamesJoined(chosen, isChinese: isChinese)
        return isChinese ? "开始 · \(joined)" : String(localized: "Start · \(joined)")
    }

    static func isRestGlassButton(
        hasDraft: Bool,
        trained: Bool,
        isRestOnly: Bool,
        done: Bool = false
    ) -> Bool {
        (!hasDraft && !trained && isRestOnly) || (done && !hasDraft)
    }

    /// 首页大卡白色按钮是不是「开始训练 → 进二级页」：还没练、没草稿、不是休息日、没完成时才是；
    /// 练到一半是「继续训练」、休息日是「照常训练」、练完是「查看今天训练」，这些仍直接执行
    /// 今天有写好的动作模板时点一下直接开始，不用再进二级页
    static func homeHeroOpensStartPage(
        hasDraft: Bool,
        trained: Bool,
        isRestOnly: Bool,
        done: Bool = false,
        hasPlan: Bool = false
    ) -> Bool {
        !hasDraft && !trained && !isRestOnly && !done && !hasPlan
    }

    static func heroTitleText(
        isRestOnly: Bool,
        todaysParts: [String],
        chosen: [String],
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        if isRestOnly {
            return isChinese ? "休息日" : String(localized: "Rest Day")
        }
        if !todaysParts.isEmpty {
            let ordered = Parts.all.filter { todaysParts.contains($0) }
            if !ordered.isEmpty {
                return partNamesJoined(ordered, separator: " + ", isChinese: isChinese)
            }
        }
        if !chosen.isEmpty {
            let joined = partNamesJoined(chosen, separator: " + ", isChinese: isChinese)
            return isChinese ? "今天练\(joined)" : String(localized: "Today: \(joined)")
        }
        return isChinese ? "今天练什么" : String(localized: "Today's Plan")
    }

    static func makeWorkout(
        parts: [String],
        draft: Workout?,
        existingWorkoutIDs: Set<String>
    ) -> Workout {
        if let d = draft, !existingWorkoutIDs.contains(d.id) {
            return d
        }
        var w = Workout()
        w.parts = parts
        return w
    }

    @ViewBuilder
    static func destinationView(for route: HomeRoute) -> some View {
        switch route {
        case .supplements:
            SupplementsCabinetView()
        case .sleep:
            SleepDetailView()
        case .steps:
            StepsDetailView()
        case .diet:
            DietView()
        case .prList:
            PRListView()
        case .progress:
            ProgressDetailDestination()
        case .streak:
            StreakDetailView()
        }
    }

    @ViewBuilder
    var body: some View {
        let _ = onBodyEval?()
        switch testProbe {
        case .banner:
            heroTopBanner
        case .card:
            heroCard
        case .homeHero:
            makeHomeHero(todays: store.todays)
        case .startPage:
            NavigationStack {
                StartTrainingView(card: makeHeroCard(todays: store.todays), onEditCycle: {})
            }
        case nil:
            mainBody
        }
    }

    private var mainBody: some View {
        let scroll = scrollBox.state
        return NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                homeScrollView(proxy: proxy, scroll: scroll)
            }
            .overlay {
                HomeTopFade(scroll: scroll)
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                Self.destinationView(for: route)
            }
            .navigationDestination(isPresented: $showStartPage) {
                StartTrainingView(
                    card: makeHeroCard(todays: store.todays),
                    onEditCycle: { showCycle = true }
                )
            }
            .navigationDestination(isPresented: $showMusicHub) {
                MusicPlaylistsView()
            }
            .overlay { if celebrate && !Motion.reduce { Confetti() } }
            .sheet(isPresented: $editTitle) { TitleEditor() }
            // 练的时候整屏；左上角往下的箭头收起，草稿留着
            .fullScreenCover(item: $editing, onDismiss: {
                entryScrollToExID = nil
                refreshDraftState()
            }) { w in
                EntryView(workout: w, initialScrollToExerciseID: entryScrollToExID)
            }
            .sheet(item: $viewing, onDismiss: { refreshDraftState() }) { w in WorkoutEditor(workout: w) }
            .sheet(item: $summaryWorkout, onDismiss: { refreshDraftState() }) { w in
                WorkoutSummaryView(
                    summary: Self.summaryForWorkout(w, history: store.workouts),
                    mood: .constant(w.mood),
                    note: .constant(w.note),
                    readOnly: true,
                    onBack: {
                        summaryWorkout = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            viewing = w
                        }
                    },
                    onConfirm: {
                        summaryWorkout = nil
                    }
                )
            }
            .safeAreaInset(edge: .bottom) {
                UndoBar(item: $homeUndo)
                    .padding(.bottom, 8)
            }
            .onChange(of: homeUndo?.id) { oldID, newID in
                if oldID != nil && newID == nil {
                    HabitStore.shared.flushPendingWaterToHealth()
                }
            }
            .onChange(of: scenePhase) { _, p in
                if p != .active {
                    HabitStore.shared.flushPendingWaterToHealth()
                }
            }
            .sheet(isPresented: $showCycle) { CycleEditor() }
            .sheet(isPresented: $showPrep) { PrepView() }
            .sheet(isPresented: $showWeight) { WeightView() }
            .sheet(isPresented: $showMoodSheet) {
                MoodPickerSheet()
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showWeatherSheet) {
                if let snap = weatherStore.activeSnapshot(for: colorScheme) {
                    WeatherDetailSheet(snapshot: snap)
                        .presentationDetents([.medium, .large])
                }
            }
            .sheet(item: $musicDetailSession) { session in
                WorkoutMusicDetailSheet(session: session)
            }
            .sheet(isPresented: $showMusicEmptyGuide) {
                WorkoutMusicEmptyGuideSheet()
                    .presentationDetents([.medium])
            }
            .alert(
                AppLang.isChinese ? "需要定位权限" : "Location Permission Needed",
                isPresented: $showWeatherPermissionAlert
            ) {
                Button(AppLang.isChinese ? "去设置" : "Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            } message: {
                Text(AppLang.isChinese
                     ? "开启「使用 App 期间」大致定位后，首页右上角才能显示当地户外天气。"
                     : "Allow approximate location while using the app to show local outdoor workout weather.")
            }
            .fullScreenCover(isPresented: $showCardioSetup) {
                CardioWorkoutListView(
                    onManualLog: {
                        editing = newWorkout(["有氧"])
                    }
                )
            }
            .fullScreenCover(isPresented: $showCardioLive) {
                CardioLiveView()
            }
            .onReceive(CardioController.shared.$isActive) { active in
                if active && !DemoMode.active && !showCardioSetup && !showCardioLive {
                    showCardioLive = true
                }
            }
            .fullScreenCover(isPresented: $showGlobe) { GlobeScreen() }
            .sheet(isPresented: $showLayoutEditor) { HomeLayoutEditor() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                todayDateTick = Date()
            }
            .task {
                if FeatureFlags.homeTopWeatherMood {
                    await LaunchGate.shared.waitUntilSplashDone()
                    await weatherStore.refreshIfNeeded()
                    await moodStore.refreshTodayFromHealthIfNeeded()
                }
            }
            .trackPerfPage("首页")
        }
    }

    /// 冷启动时有没练完的训练：直接回到记录页的当前组
    private func resumeDraftOnLaunch() {
        guard !DemoMode.active, !LaunchGate.shared.splashDone, !LaunchGate.shared.resumed, editing == nil,
              let draft = draftSnapshot, draft.exercises.contains(where: { !$0.isCardio }) else { return }
        LaunchGate.shared.resumed = true
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { editing = draft }
    }

    private func refreshDraftState() {
        let nextHasDraft = EntryDraft.hasDraft
        if nextHasDraft != hasDraft { hasDraft = nextHasDraft }
        let nextSnap = nextHasDraft ? EntryDraft.load() : nil
        if nextSnap != draftSnapshot { draftSnapshot = nextSnap }
    }

    private func currentPhase(todays: [Workout]) -> HomePhase {
        let today = Day.today
        let trained = !todays.isEmpty
        let isRest = store.restDays.contains(today)
        let isDone = store.doneDays.contains(today) && trained
        let isRestOnly = isRest && !trained && picked == nil
        return Self.homePhase(hasDraft: hasDraft, trained: trained, isRestOnly: isRestOnly, done: isDone)
    }

    @ViewBuilder
    private func homeModule(_ m: HomeModule, phase: HomePhase, todays: [Workout], scroll: HomeScrollState, proxy: ScrollViewProxy) -> some View {
        switch m {
        case .week:
            HomeWeekCard { showCycle = true }
        case .todo:
            if FeatureFlags.habitTracker && !Self.shouldCollapseHomeModules(hasDraft: hasDraft) {
                HomeTodoCard(
                    phase: phase,
                    onOpenDiet: { path.append(.diet) },
                    onScrollToHabits: {
                        withAnimation(Motion.reduce ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.86)) {
                            proxy.scrollTo("habitTrackerSection", anchor: .top)
                        }
                    },
                    onShowUndo: { item, isWater in
                        // 喝水已在 addWater 前 flush 过上一杯；只有非喝水（如补剂）顶掉上一条撤销时才在此 flush
                        if !isWater && homeUndo != nil {
                            HabitStore.shared.flushPendingWaterToHealth()
                        }
                        homeUndo = item
                    }
                )
            }
        case .musicGlobe:
            if FeatureFlags.homeTopWeatherMood {
                HomeMusicRowCard(
                    session: musicStore.latestSession,
                    isDuringWorkout: phase == .during
                ) {
                    if musicStore.latestSession != nil || TrainingMusicPlayer.isAuthorized || DemoMode.active {
                        showMusicHub = true
                    } else {
                        showMusicEmptyGuide = true
                    }
                }
            } else {
                GlobeHomeCard(scroll: scroll, compact: false)
            }
        case .today:
            if !todays.isEmpty {
                TodayTrainingCard { w in viewing = w }
            }
        case .coach:
            if FeatureFlags.coachChat {
                CoachHomeCard()
            }
        case .race:
            RaceAlert()
        case .body:
            DataWall(
                onWeight: { showWeight = true },
                onProgress: onSelectProgressTab,
                onOpen: { route in path.append(route) },
                initialShowEditor: DemoMode.screen == "datawall-edit"
            )
            .id("bodyStatsSection")
        case .habits:
            if FeatureFlags.habitTracker {
                HabitTrackerSection()
                    .id("habitTrackerSection")
            }
        case .friends:
            FriendsTodayCard()
        case .log:
            HomeLog { w in viewing = w }
        }
    }

    @ViewBuilder
    private func duringDraftExercisesCard(_ draft: Workout) -> some View {
        let isZh = AppLang.isChinese
        let strengthExercises = draft.exercises.filter { !$0.isCardio }
        if !strengthExercises.isEmpty {
            HomeChipGroup(title: String(localized: "Today's Exercises")) {
                VStack(spacing: 0) {
                    ForEach(Array(strengthExercises.enumerated()), id: \.element.id) { idx, ex in
                        if idx > 0 {
                            GlassDivider().padding(.vertical, 10)
                        }
                        let doneCount = AutoRest.completedSets(of: ex, in: draft.exercises).count
                        let totalCount = ex.sets.count
                        let exLb = WU.lb(for: ex.name)
                        let subText: String = {
                            if ex.isTimed {
                                let bestSec = TimedExercise.bestSeconds(in: ex.sets)
                                return bestSec > 0 ? TimedExercise.text(bestSec) : String(localized: "Timed")
                            }
                            if ex.best > 0 {
                                return "\(WU.displayText(ex.best, inLb: exLb)) \(WU.symbol(for: ex.name))"
                            }
                            return isZh ? "未填重量" : "No weight yet"
                        }()

                        Button {
                            Haptic.tap()
                            entryScrollToExID = ex.id
                            editing = draft
                        } label: {
                            HStack(spacing: 12) {
                                if let lib = ExerciseLib.find(ex.name), let motion = ExerciseMotionLib.motion(for: lib) {
                                    ExerciseThumb(motion: motion)
                                        .frame(width: 44, height: 44)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                } else {
                                    let p = Parts.of(ex.name)
                                    let ch = p.map { String(DataVocab.part($0).prefix(1)) } ?? String(ex.displayName.prefix(1))
                                    Text(ch)
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HomeChipColor.surface))
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ex.displayName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(subText)
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                Text(isZh ? "\(doneCount)/\(totalCount) 组" : "\(doneCount)/\(totalCount) sets")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(doneCount >= totalCount && totalCount > 0 ? ProgressColor.up : .secondary)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .accessibilityIdentifier("homeDuringExercisesCard")
        }
    }

    @ViewBuilder
    private var tomorrowPlanCard: some View {
        if cycleOn && !store.cycle.steps.isEmpty {
            let isZh = AppLang.isChinese
            let tomorrowDate = Day.add(Day.today, 1)
            let tomorrowIdx = store.cycle.index(on: tomorrowDate)
            let parts = store.cycle.effectiveParts(at: tomorrowIdx)
            let plan = store.cycle.plan(at: tomorrowIdx)
            let sets = plan.filter { !$0.cardio }.reduce(0) { $0 + $1.setRows.count }

            if parts.isEmpty {
                HomeChipGroup(title: String(localized: "Tomorrow")) {
                    HStack(spacing: 10) {
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(String(localized: "Rest tomorrow"))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
                .accessibilityIdentifier("homeTomorrowCard")
            } else {
                let joined = Self.partNamesJoined(parts, separator: " + ", isChinese: isZh)
                let partLevel: [String: Double] = {
                    var m: [String: Double] = [:]
                    for p in parts { m[p] = 1.0 }
                    for ex in plan {
                        if let lib = ExerciseLib.find(ex.name) {
                            for ap in lib.assist { m[ap] = max(m[ap] ?? 0, 0.35) }
                        }
                    }
                    return m
                }()

                let openTomorrow = {
                    pickedDay = tomorrowIdx
                    pickedDayDate = Day.today
                    picked = nil
                    showStartPage = true
                }

                HomeChipGroup(
                    title: String(localized: "Tomorrow"),
                    actionTitle: String(localized: "Preview"),
                    action: openTomorrow
                ) {
                    Button {
                        Haptic.tap()
                        openTomorrow()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(joined)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if !plan.isEmpty {
                                    Text(
                                        isZh
                                            ? "\(plan.count) 个动作 · \(sets) 组 · 约 \(max(15, sets * 4)) 分钟"
                                            : "\(plan.count) exercises · \(sets) sets · ~\(max(15, sets * 4)) min"
                                    )
                                    .font(.system(size: 13))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                } else {
                                    Text(store.cycle.dayLabel(tomorrowIdx))
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 8)
                            BodyFigure(back: parts.contains("背")) { p in partLevel[p] ?? 0 }
                                .frame(width: 40, height: 72)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .accessibilityIdentifier("homeTomorrowCard")
            }
        }
    }

    @ViewBuilder
    private func homeScrollView(proxy: ScrollViewProxy, scroll: HomeScrollState) -> some View {
        let todays = store.todays
        let phase = currentPhase(todays: todays)
        let visibleModules = HomeLayout.visible(orderRaw: layoutOrderRaw, hiddenRaw: layoutHiddenRaw)
        let baseScroll = ScrollView {
            VStack(spacing: 20) {
                header(todays: todays, scroll: scroll)
                    .id("homeTop")
                    .background {
                        if #unavailable(iOS 18.0) {
                            LegacyScrollThresholdReader()
                        }
                    }
                makeHomeHero(todays: todays)
                    .equatable()
                    .background {
                        // 开屏黑底要收到这张大卡的位置，先把位置报过去
                        GeometryReader { g in
                            Color.clear
                                .onAppear { LaunchGate.shared.reportHero(g.frame(in: .global)) }
                                .onChange(of: g.frame(in: .global)) { _, f in LaunchGate.shared.reportHero(f) }
                        }
                    }
                if Self.shouldCollapseHomeModules(hasDraft: hasDraft) {
                    if visibleModules.contains(.musicGlobe) {
                        homeModule(.musicGlobe, phase: phase, todays: todays, scroll: scroll, proxy: proxy)
                    }
                    if let draft = draftSnapshot {
                        duringDraftExercisesCard(draft)
                    }
                    ForEach(visibleModules.filter { $0 != .week && $0 != .coach && $0 != .todo && $0 != .musicGlobe }) { m in
                        homeModule(m, phase: phase, todays: todays, scroll: scroll, proxy: proxy)
                    }
                } else {
                    ForEach(visibleModules) { m in
                        homeModule(m, phase: phase, todays: todays, scroll: scroll, proxy: proxy)
                        if phase == .after && m == .todo {
                            tomorrowPlanCard
                        }
                    }
                    if phase == .after && !visibleModules.contains(.todo) {
                        tomorrowPlanCard
                    }
                }
                Button {
                    Haptic.tap()
                    showLayoutEditor = true
                } label: {
                    Label(AppLang.isChinese ? "编辑首页" : "Edit Home", systemImage: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("homeEditLayoutButton")
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .scaleEffect(contentAppeared ? 1.0 : 0.97)
            .offset(y: contentAppeared ? 0 : 8)
            .opacity(contentAppeared ? 1.0 : 0.0)
        }
        .onAppear {
            if !contentAppeared {
                if LaunchGate.shared.splashDone {
                    withAnimation(.spring(response: 0.46, dampingFraction: 0.86)) {
                        contentAppeared = true
                    }
                } else {
                    // 开屏期间首页被盖住：直接到位，不播入场动画
                    contentAppeared = true
                }
            }
            refreshDraftState()
            resumeDraftOnLaunch()
            if DemoMode.screen == "home-start", !showStartPage {
                if store.cycle.steps.count > 3, !store.cycle.plan(at: 3).isEmpty {
                    pickedDay = 3
                    pickedDayDate = Day.today
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showStartPage = true }
            }
            if DemoMode.screen == "tpl-home", pickedDay == nil, store.cycle.steps.count > 3, !store.cycle.plan(at: 3).isEmpty {
                pickedDay = 3
                pickedDayDate = Day.today
            }
            if DemoMode.screen == "home-scroll" || DemoMode.screen == "home-chips" || DemoMode.screen == "datawall-edit" || DemoMode.screen == "home-datawall-color" || DemoMode.screen == "home-sleep-steps" || DemoMode.screen == "sleep-steps-flow" {
                scroll.setScrolled(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                    proxy.scrollTo("bodyStatsSection", anchor: .top)
                }
            } else if DemoMode.screen == "home-habits" || DemoMode.screen == "home-pr3-habits" {
                scroll.setScrolled(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                    proxy.scrollTo("habitTrackerSection", anchor: .top)
                }
            }
        }

        if #available(iOS 26.0, *) {
            baseScroll
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top > 4
                } action: { _, v in
                    scroll.setScrolled(v)
                }
                .onScrollPhaseChange { _, phase in
                    scroll.setScrolling(phase != .idle)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else if #available(iOS 18.0, *) {
            baseScroll
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top > 4
                } action: { _, v in
                    scroll.setScrolled(v)
                }
                .onScrollPhaseChange { _, phase in
                    scroll.setScrolling(phase != .idle)
                }
        } else {
            baseScroll
                .onPreferenceChange(HomeScrollPastTopKey.self) { next in
                    scroll.setScrolled(next)
                }
        }
    }

    // MARK: - 首页顶部日期格式化（按系统语言，跨午夜自动刷新）
    static func formattedHeaderDate(_ date: Date, isChinese: Bool = AppLang.isChinese) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: isChinese ? "zh_CN" : "en_US")
        f.dateFormat = isChinese ? "M 月 d 日 EEEE" : "EEEE, MMM d"
        return f.string(from: date)
    }

    /// 首页顶部是否显示「打卡地球」小圆球入口（homeTopWeatherMood 开启时取代原好友头像胶囊入口）
    static func showsTopGlobeBall(homeTopWeatherMood: Bool = FeatureFlags.homeTopWeatherMood) -> Bool {
        homeTopWeatherMood
    }

    // MARK: - 顶部：左 日期 + XTRAINING 字标，右 今日心情 + 天气胶囊 + 打卡地球小球（40pt 高，间距 8）
    private func header(todays: [Workout], scroll: HomeScrollState) -> some View {
        let headerDate: Date = DemoMode.active ? Day.date(DemoMode.fixedToday) : todayDateTick
        let _ = todays
        return HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if FeatureFlags.homeTopWeatherMood {
                    Text(Self.formattedHeaderDate(headerDate))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Button { editTitle = true } label: {
                    if brandTitle.isEmpty {
                        XLogo(size: 28)
                    } else {
                        Text(brandTitle)
                            .font(.system(size: 28, weight: .heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if FeatureFlags.homeTopWeatherMood {
                GlassButtonGroup(spacing: 8) {
                    HomeMoodButton(entry: moodStore.todayEntry(for: colorScheme)) {
                        showMoodSheet = true
                    }
                    if weatherStore.shouldShowCapsule, let snap = weatherStore.activeSnapshot(for: colorScheme) {
                        HomeWeatherCapsule(snapshot: snap) {
                            showWeatherSheet = true
                        }
                    } else if weatherStore.shouldShowPlaceholder {
                        HomeWeatherPlaceholderCapsule(isLoading: weatherStore.isLoading) {
                            if weatherStore.isLocationDenied {
                                showWeatherPermissionAlert = true
                            } else if weatherStore.authorizationStatus == .notDetermined {
                                weatherStore.requestPermissionAndRefresh()
                            } else {
                                Task { await weatherStore.refreshIfNeeded(force: true) }
                            }
                        }
                    }
                    HomeGlobeBallButton(scroll: scroll) {
                        showGlobe = true
                    }
                }
            } else {
                let todaysParts = Array(Set(todays.flatMap(\.parts)))
                let currentChosen = Self.resolvedChosen(
                    picked: picked,
                    cycleOn: cycleOn,
                    cycleStep: cycleStep,
                    todaysParts: todaysParts
                )
                GlassButtonGroup(spacing: 8) {
                    HomeFriendAvatarsCapsule(fallbackNickname: store.nickname) {
                        showGlobe = true
                    }

                    GlassCircleButton(systemName: "plus", size: 40, iconSize: 17, weight: .semibold) {
                        Haptic.tap(.medium)
                        editing = newWorkout(currentChosen)
                    }
                    .accessibilityLabel("Log Workout")
                }
            }
        }
        .padding(.top, 8)
    }

    // MARK: - 首页一体大卡组装（单次读取缓存，按值传给 Equatable 子视图）
    var heroTopBanner: some View {
        makeHeroBanner(todays: store.todays)
    }

    private var heroCard: some View {
        makeHeroCard(todays: store.todays)
    }

    /// 首页顶部「开始训练」大卡：只有品牌 X 大卡，选哪天、休息、完成训练都在二级页
    private func makeHomeHero(todays: [Workout]) -> HeroTopBannerView {
        makeHeroBanner(todays: todays, forHome: true)
    }

    private func makeHeroBanner(todays: [Workout], forHome: Bool = false) -> HeroTopBannerView {
        let isZh = AppLang.isChinese
        let today = Day.today
        let trained = !todays.isEmpty
        let setCount = todays.reduce(0) { $0 + $1.setCount }
        let todaysParts = Array(Set(todays.flatMap(\.parts)))
        let currentChosen = Self.resolvedChosen(
            picked: picked,
            cycleOn: cycleOn,
            cycleStep: cycleStep,
            todaysParts: todaysParts
        )
        let isRest = store.restDays.contains(today)
        let isDone = store.doneDays.contains(today) && trained
        let isRestOnly = isRest && !trained && picked == nil
        let phase = Self.homePhase(hasDraft: hasDraft, trained: trained, isRestOnly: isRestOnly, done: isDone)
        let isRestGlassOnly = !hasDraft && !trained && isRestOnly
        let isDoneGlass = isDone && !hasDraft
        let restGlass = Self.isRestGlassButton(
            hasDraft: hasDraft,
            trained: trained,
            isRestOnly: isRestOnly,
            done: isDone
        )

        var tag: String = isZh ? "今天练什么" : String(localized: "Today's Plan")
        var title: String = Self.heroTitleText(
            isRestOnly: isRestOnly,
            todaysParts: todaysParts,
            chosen: currentChosen
        )
        var subtitle: String = heroSubtitle(today: today, todays: todays, todaySets: setCount, isRestOnly: isRestOnly)
        var progress: Double? = nil

        switch phase {
        case .rest:
            tag = String(localized: "Today's Plan")
        case .before:
            tag = isZh ? "今天练什么" : String(localized: "Today's Plan")
            let plan = activePlan
            if !plan.isEmpty {
                let sets = plan.filter { !$0.cardio }.reduce(0) { $0 + $1.setRows.count }
                let mins = max(15, sets * 4)
                subtitle = isZh
                    ? "\(plan.count) 个动作 · \(sets) 组 · 约 \(mins) 分钟"
                    : "\(plan.count) exercises · \(sets) sets · ~\(mins) min"
            }
        case .during:
            let ws = todays.sorted { $0.createdAt < $1.createdAt }
            let parts = Array(Set(ws.flatMap(\.parts)))
            let orderedParts = Parts.all.filter { parts.contains($0) }
            let targetSets: Int = {
                if let p = orderedParts.first, let prev = store.lastSession(p, before: Day.add(today, -1)) {
                    return max(12, prev.setCount)
                }
                return 16
            }()
            let during = Self.duringHeroContent(
                draft: draftSnapshot,
                todays: todays,
                targetSetsForSaved: targetSets,
                isChinese: isZh
            )
            tag = during.tag
            title = during.title
            if let sub = during.subtitle {
                subtitle = sub
            }
            progress = during.progress
        case .after:
            tag = isZh ? "今天练完了" : String(localized: "Workout Done")
            subtitle = Self.afterHeroSubtitle(todays: todays, isChinese: isZh)
        }

        let opensStartPage = forHome && Self.homeHeroOpensStartPage(
            hasDraft: hasDraft,
            trained: trained,
            isRestOnly: isRestOnly,
            done: isDone,
            hasPlan: !activePlan.isEmpty
        )
        let oneTap = forHome && phase == .before && !opensStartPage
        let buttonTitle = opensStartPage || oneTap
            ? (isZh ? "开始训练" : String(localized: "Start Workout"))
            : Self.startButtonTitle(
                hasDraft: hasDraft,
                trained: trained,
                isRestOnly: isRestOnly,
                chosen: currentChosen,
                done: isDone
            )

        return HeroTopBannerView(
            tag: tag,
            title: title,
            subtitle: subtitle,
            buttonTitle: buttonTitle,
            restGlass: restGlass,
            isDoneGlass: isDoneGlass,
            onStartTap: {
                if opensStartPage {
                    Haptic.tap(.medium)
                    showStartPage = true
                    return
                }
                Haptic.tap(.medium)
                if isRestGlassOnly {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                        store.setRest(false)
                    }
                    return
                }
                if isRest && !trained {
                    store.setRest(false)
                }
                let action = CardioEntryRouter.homeHeroAction(
                    cardioWatchEnabled: FeatureFlags.cardioWatch,
                    isCardioActive: CardioController.shared.isActive,
                    chosenParts: currentChosen,
                    todaysWorkouts: todays
                )
                switch action {
                case .openLive:
                    showCardioLive = true
                    return
                case .openCardioList:
                    showCardioSetup = true
                    return
                case .openEntryView:
                    break
                }
                if isDoneGlass {
                    if let latest = todays.max(by: { $0.createdAt < $1.createdAt }) {
                        summaryWorkout = latest
                    } else {
                        editing = newWorkout(currentChosen)
                    }
                    return
                }
                editing = hasDraft
                    ? newWorkout(currentChosen)
                    : (todays.max { $0.createdAt < $1.createdAt } ?? templateOrNewWorkout(currentChosen))
            },
            roundAllCorners: forHome,
            onOpenDetails: forHome ? { showStartPage = true } : nil,
            progress: progress
        )
    }

    private func makeHeroCard(todays: [Workout]) -> HeroCardView {
        let today = Day.today
        let trained = !todays.isEmpty
        let setCount = todays.reduce(0) { $0 + $1.setCount }
        let todaysParts = Array(Set(todays.flatMap(\.parts)))
        let currentChosen = Self.resolvedChosen(
            picked: picked,
            cycleOn: cycleOn,
            cycleStep: cycleStep,
            todaysParts: todaysParts
        )
        let isRest = store.restDays.contains(today)
        let isDone = store.doneDays.contains(today)
        let lastByPart = store.lastTrainedByPart
        let restItems: [(String, String)] = Parts.all.map { p in
            guard let d = lastByPart[p] else { return (p, String(localized: "Never")) }
            let n = Day.between(d, today)
            return (p, n == 0 ? String(localized: "Today") : String(localized: "\(n)d"))
        }
        let plan = activePlan
        let ideaItems = plan.isEmpty ? makeIdeaItems(for: currentChosen) : makeTemplateItems(plan)
        let banner = makeHeroBanner(todays: todays)
        let orderedDays = store.cycle.orderedSelectableDayIndices(scheduledToday: scheduledTodayIndex)
        var summaries: [Int: CycleDaySummary] = [:]
        for k in orderedDays {
            let p = store.cycle.plan(at: k)
            let totalSets = p.filter { !$0.cardio }.reduce(0) { $0 + $1.setRows.count }
            let dayParts = k < store.cycle.steps.count ? store.cycle.steps[k] : []
            let agoText: String? = dayParts.compactMap { lastByPart[$0] }.max().map { d in
                let diff = Day.between(d, today)
                if diff <= 0 { return AppLang.isChinese ? "今天" : "Today" }
                return AppLang.isChinese ? "\(diff) 天前" : "\(diff)d ago"
            }
            summaries[k] = CycleDaySummary(exercises: p.count, sets: totalSets, lastAgo: agoText)
        }
        let tplDayLabel = cycleOn ? store.cycle.dayLabel(cycleIndex) : ""

        return HeroCardView(
            banner: banner,
            cycleOn: cycleOn,
            cycleSteps: store.cycle.steps,
            cycleIndex: cycleIndex,
            cycleWeekly: store.cycle.isWeekly,
            todayCycleIndex: scheduledTodayIndex,
            orderedCycleIndices: orderedDays,
            cycleDaySummaries: summaries,
            templateDayLabel: tplDayLabel,
            manualPicked: picked != nil,
            isChinese: AppLang.isChinese,
            chosenParts: currentChosen,
            restItems: restItems,
            ideaItems: ideaItems,
            templateMode: !plan.isEmpty,
            trained: trained,
            setCount: setCount,
            isRest: isRest,
            isDone: isDone,
            onSelectCycle: { k in
                // 无论按星期还是按循环，都只临时切换今天用的模板日，不改变计划原顺序
                pickedDay = (k == scheduledTodayIndex) ? nil : k
                pickedDayDate = Day.today
                picked = nil
            },
            onChangeChosen: { next in
                picked = next
                if let matched = store.cycle.matchingPlanDayIndex(for: next) {
                    pickedDay = (matched == scheduledTodayIndex) ? nil : matched
                    pickedDayDate = Day.today
                }
            },
            onToggleRest: {
                Haptic.tap()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    if !isRest {
                        picked = nil
                    }
                    store.setRest(!isRest)
                }
            },
            onFinishWorkout: {
                Haptic.success()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                    store.setDone(true)
                }
                if !DemoMode.active {
                    SupplementNotifier.notifyPostWorkoutIfNeeded(store: store)
                }
                celebrate = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { celebrate = false }
            },
            onKeepTraining: {
                Haptic.tap()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    store.setDone(false)
                }
            },
            onOpenCardio: {
                let action = CardioEntryRouter.cardioQuickButtonAction(
                    cardioWatchEnabled: FeatureFlags.cardioWatch,
                    isCardioActive: CardioController.shared.isActive
                )
                switch action {
                case .openLive:
                    showCardioLive = true
                case .openCardioList:
                    showCardioSetup = true
                case .openEntryView:
                    editing = newWorkout(["有氧"])
                }
            },
            onShowCycle: { showCycle = true },
            onShowPrep: { showPrep = true }
        )
    }

    private func makeIdeaItems(for chosenParts: [String]) -> [IdeaRowItem] {
        let raw = chosenParts.flatMap { (Parts.library[$0] ?? []).prefix(2) }
        var seen = Set<String>()
        let names = raw.filter { seen.insert($0).inserted }
        return names.map { n in
            let lastText: String? = store.lastSet(n).map { s in
                let exLb = WU.lb(for: n)
                if TimedExercise.isTimed(n) {
                    let t = TimedExercise.setLabel(s, inLb: exLb)
                    return AppLang.isChinese ? "上次 \(t)" : "Last \(t)"
                }
                let exUnit = WU.symbol(for: n)
                let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w, inLb: exLb)
                let r = s.r.isEmpty ? "0" : s.r
                return String(localized: "Last \(w)\(exUnit) × \(r)")
            }
            return IdeaRowItem(
                id: n,
                displayName: DataVocab.exercise(n),
                lastText: lastText,
                rawName: n,
                setCount: nil,
                targetReps: nil,
                lastOnlyText: lastText
            )
        }
    }

    private func heroSubtitle(today: String, todays: [Workout], todaySets: Int, isRestOnly: Bool) -> String {
        if isRestOnly {
            return String(localized: "Muscles grow while you rest — eat well and sleep well.")
        }
        let ws = todays.sorted { $0.createdAt < $1.createdAt }
        if !ws.isEmpty {
            // 目标组数：优先按上次同部位总组数估算，默认 16 组
            let parts = Array(Set(ws.flatMap(\.parts)))
            let targetSets: Int = {
                if let p = parts.first, let prev = store.lastSession(p, before: Day.add(today, -1)) {
                    return max(12, prev.setCount)
                }
                return 16
            }()
            let doneSets = ws.reduce(0) { $0 + AutoRest.effectiveProgress(in: $1.exercises).done }
            let left = max(0, targetSets - doneSets)
            let startMs = ws.map(\.createdAt).filter { $0 > 0 }.min() ?? 0
            let endSec = ws.map(\.editedAt).max() ?? 0
            let mins = TodayTraining.minutes(startMs: startMs, endSec: endSec)
            if store.doneDays.contains(today) || left == 0 {
                if let mins {
                    return AppLang.isChinese ? "已完成 \(doneSets) 组 · 已练 \(mins) 分钟" : "\(doneSets) sets done · \(mins) min"
                }
                return AppLang.isChinese ? "已完成 \(doneSets) 组" : "\(doneSets) sets done"
            }
            if let mins {
                return AppLang.isChinese ? "还差 \(left) 组 · 已练 \(mins) 分钟" : "\(left) sets left · \(mins) min"
            }
            return AppLang.isChinese ? "还差 \(left) 组" : "\(left) sets left"
        }
        return why(today: today)
    }

    private func why(today: String) -> String {
        let plan = activePlan
        if !plan.isEmpty {
            let sets = plan.filter { !$0.cardio }.reduce(0) { $0 + $1.setRows.count }
            let label = store.cycle.dayLabel(cycleIndex)
            return AppLang.isChinese
                ? "\(label)的模板 · \(plan.count) 个动作 · \(sets) 组"
                : "\(label) Template · \(plan.count) exercises · \(sets) sets"
        }
        if cycleOn && store.cycle.isWeekly {
            let label = store.cycle.dayLabel(cycleIndex)
            return cycleStep.isEmpty
                ? (AppLang.isChinese ? "\(label) · 计划休息" : "\(label) · Scheduled Rest Day")
                : "\(label) · \(Cycle.name(cycleStep))"
        }
        if cycleOn {
            let n = store.cycle.steps.count
            return cycleStep.isEmpty
                ? String(localized: "Cycle Day \(cycleIndex + 1)/\(n) · Scheduled Rest Day")
                : String(localized: "Cycle Day \(cycleIndex + 1)/\(n) · \(Cycle.name(cycleStep))")
        }
        if store.workouts.isEmpty { return String(localized: "No workouts yet — pick a muscle group to start") }
        let lastByPart = store.lastTrainedByPart
        let rest = Parts.all.map { p in (p, lastByPart[p].map { Day.between($0, today) }) }
        guard let top = rest.max(by: { ($0.1 ?? 99) < ($1.1 ?? 99) }) else { return "" }
        let partName = DataVocab.part(top.0)
        if top.1 == nil { return String(localized: "\(partName) hasn't been trained yet") }
        if top.1 == 0 { return String(localized: "Everything trained today — time to recover") }
        return String(localized: "\(partName) last trained \(top.1!)d ago")
    }

    // 今天有模板就按模板生成（动作+组数），没有就和原来一样
    private func templateOrNewWorkout(_ parts: [String]) -> Workout {
        let plan = activePlan
        guard !plan.isEmpty, !EntryDraft.hasDraft else { return newWorkout(parts) }
        return Cycle.workout(from: plan, parts: parts.isEmpty ? cycleStep : parts)
    }

    private func makeTemplateItems(_ plan: [PrepEx]) -> [IdeaRowItem] {
        plan.enumerated().map { i, x in
            var detail = Cycle.planDetail(x)
            var lastOnly: String? = nil
            if !x.cardio, let s = store.lastSet(x.name), !s.w.isEmpty || !s.r.isEmpty {
                let exLb = WU.lb(for: x.name)
                if TimedExercise.isTimed(x.name) {
                    let t = TimedExercise.setLabel(s, inLb: exLb)
                    lastOnly = AppLang.isChinese ? "上次 \(t)" : "Last \(t)"
                    detail += " · \(lastOnly!)"
                } else {
                    let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w, inLb: exLb)
                    let r = s.r.isEmpty ? "0" : s.r
                    lastOnly = AppLang.isChinese ? "上次 \(w)\(WU.symbol(for: x.name)) × \(r)" : "Last \(w)\(WU.symbol(for: x.name)) × \(r)"
                    detail += " · \(lastOnly!)"
                }
            }
            return IdeaRowItem(
                id: "\(i)-\(x.id.uuidString)",
                displayName: DataVocab.exercise(x.name),
                lastText: detail,
                rawName: x.name,
                setCount: x.cardio ? nil : x.setRows.count,
                targetReps: x.cardio ? nil : (x.reps.isEmpty ? nil : x.reps),
                lastOnlyText: lastOnly
            )
        }
    }

    private func newWorkout(_ parts: [String]) -> Workout {
        Self.makeWorkout(
            parts: parts,
            draft: EntryDraft.hasDraft ? EntryDraft.load() : nil,
            existingWorkoutIDs: Set(store.workouts.map(\.id))
        )
    }
}

// 每个部位多久没练：单色灰圆点 + 13 号灰字，间距 8 的倍数
struct FlowRow: View, Equatable {
    let items: [(String, String)]

    static func == (lhs: FlowRow, rhs: FlowRow) -> Bool {
        lhs.items.count == rhs.items.count
            && zip(lhs.items, rhs.items).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.0) { p, t in
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.secondary.opacity(0.45))
                        .frame(width: 5, height: 5)
                    Text(verbatim: "\(DataVocab.part(p)) \(t)")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }
}

// 按下去弹簧缩放（按下立即响应）
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

// 改首页标题
struct TitleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("brandTitle") private var brandTitle = ""
    @AppStorage("brandEmo") private var brandEmo = ""
    @State private var t = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 6) {
                        if t.trimmingCharacters(in: .whitespaces).isEmpty {
                            XLogo()
                        } else {
                            Text(t).font(.system(size: 30, weight: .heavy))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                }
                Section("Title") {
                    TextField("Leave blank for X TRAINING", text: $t)
                }
            }
            .navigationTitle("Home Title").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        brandTitle = String(t.trimmingCharacters(in: .whitespaces).prefix(16))
                        brandEmo = ""
                        dismiss()
                    }
                    .bold()
                }
            }
            .onAppear { t = brandTitle }
        }
    }
}
