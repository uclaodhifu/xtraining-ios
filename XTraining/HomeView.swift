import SwiftUI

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

private struct HomeScrollPastTopKey: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = nextValue()
    }
}

/// iOS 17 兜底：把滚动阈值判断隔在独立小视图里，只在跨过 4pt 阈值时触发 Bool 变化
private struct LegacyScrollThresholdReader: View {
    let safeTop: CGFloat
    var body: some View {
        GeometryReader { g in
            Color.clear.preference(
                key: HomeScrollPastTopKey.self,
                value: g.frame(in: .global).minY < safeTop - 4
            )
        }
    }
}

private struct CheckinBadge: Identifiable {
    let id: String
    let text: String
    let fill: Color
    let zIndex: Double
}

private struct CycleStepRow: Identifiable {
    let id: String
    let index: Int
    let parts: [String]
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
    }

    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var colorScheme
    var onSelectProgressTab: (() -> Void)? = nil
    var testProbe: TestProbe? = nil

    @AppStorage("brandTitle") private var brandTitle = ""
    @State private var editTitle = false
    @State private var celebrate = false
    @State private var picked: [String]? = nil
    @State private var editing: Workout? = nil
    @State private var hasDraft = EntryDraft.hasDraft
    @State private var path: [HomeRoute] = []
    @State private var showCycle = false
    @State private var showPrep = false
    @State private var showGlobe = false
    @ObservedObject private var prep = PrepStore.shared
    @ObservedObject private var gs = GymStore.shared
    @State private var showWeight = false
    @State private var isScrolled = false
    @State private var isScrolling = false
    @State private var didPulseStart = false
    @State private var startPulseScale: CGFloat = 1.0

    private var cycleOn: Bool { store.cycle.on && !store.cycle.start.isEmpty }
    private var cycleIndex: Int { store.cycle.index() }
    private var cycleStep: [String] { cycleOn && cycleIndex < store.cycle.steps.count ? store.cycle.steps[cycleIndex] : [] }
    private var todaysParts: [String] { Array(Set(store.todays.flatMap(\.parts))) }

    private var chosen: Binding<[String]> {
        Binding(
            get: {
                Self.resolvedChosen(
                    picked: picked,
                    cycleOn: cycleOn,
                    cycleStep: cycleStep,
                    todaysParts: todaysParts
                )
            },
            set: { picked = $0 }
        )
    }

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

    static func startButtonTitle(
        hasDraft: Bool,
        trained: Bool,
        isRestOnly: Bool,
        chosen: [String],
        done: Bool = false,
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        if done && !hasDraft {
            return isChinese ? "查看今天训练" : String(localized: "View Today's Workout")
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
        switch testProbe {
        case .banner:
            heroTopBanner
        case .card:
            heroCard
        case nil:
            mainBody
        }
    }

    private var mainBody: some View {
        NavigationStack(path: $path) {
            GeometryReader { outerGeo in
                let safeTop = outerGeo.safeAreaInsets.top
                ScrollViewReader { proxy in
                    homeScrollView(proxy: proxy, safeTop: safeTop)
                }
                .overlay {
                    if isScrolled && safeTop > 0 {
                        VStack(spacing: 0) {
                            ZStack {
                                Rectangle()
                                    .fill(.ultraThinMaterial)
                                Theme.bg(colorScheme)
                                    .opacity(0.88)
                            }
                            .frame(height: safeTop + 18)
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
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
            }
            .background(PageBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { route in
                Self.destinationView(for: route)
            }
            .overlay { if celebrate && !Motion.reduce { Confetti() } }
            .sheet(isPresented: $editTitle) { TitleEditor() }
            .sheet(item: $editing, onDismiss: { hasDraft = EntryDraft.hasDraft }) { w in EntryView(workout: w) }
            .sheet(isPresented: $showCycle) { CycleEditor() }
            .sheet(isPresented: $showPrep) { PrepView() }
            .sheet(isPresented: $showWeight) { WeightView() }
            .fullScreenCover(isPresented: $showGlobe) { GlobeScreen() }
        }
    }

    @ViewBuilder
    private func homeScrollView(proxy: ScrollViewProxy, safeTop: CGFloat) -> some View {
        let baseScroll = ScrollView {
            VStack(spacing: 20) {
                header
                    .id("homeTop")
                    .background {
                        if #unavailable(iOS 18.0) {
                            LegacyScrollThresholdReader(safeTop: safeTop)
                        }
                    }
                heroCard
                if !store.todays.isEmpty {
                    TodayTrainingCard { w in editing = w }
                }
                if FeatureFlags.coachChat {
                    CoachHomeCard()
                }
                GlobeHomeCard(paused: isScrolling)
                RaceAlert()
                DataWall(
                    onWeight: { showWeight = true },
                    onProgress: onSelectProgressTab,
                    onOpen: { route in path.append(route) },
                    initialShowEditor: DemoMode.screen == "datawall-edit"
                )
                .id("bodyStatsSection")
                FriendsTodayCard()
                HomeLog { w in editing = w }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            let nextDraft = EntryDraft.hasDraft
            if nextDraft != hasDraft { hasDraft = nextDraft }
            if DemoMode.screen == "home-scroll" || DemoMode.screen == "datawall-edit" || DemoMode.screen == "home-datawall-color" || DemoMode.screen == "home-sleep-steps" || DemoMode.screen == "sleep-steps-flow" {
                isScrolled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                    proxy.scrollTo("bodyStatsSection", anchor: .top)
                }
            }
        }

        if #available(iOS 26.0, *) {
            baseScroll
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top > 4
                } action: { _, v in
                    if v != isScrolled {
                        withAnimation(.easeOut(duration: 0.16)) { isScrolled = v }
                    }
                }
                .onScrollPhaseChange { _, phase in
                    let moving = phase != .idle
                    if moving != isScrolling { isScrolling = moving }
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else if #available(iOS 18.0, *) {
            baseScroll
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top > 4
                } action: { _, v in
                    if v != isScrolled {
                        withAnimation(.easeOut(duration: 0.16)) { isScrolled = v }
                    }
                }
                .onScrollPhaseChange { _, phase in
                    let moving = phase != .idle
                    if moving != isScrolling { isScrolling = moving }
                }
        } else {
            baseScroll
                .onPreferenceChange(HomeScrollPastTopKey.self) { next in
                    if next != isScrolled {
                        withAnimation(.easeOut(duration: 0.16)) { isScrolled = next }
                    }
                }
        }
    }

    // MARK: - 顶部：左 XTRAINING 字标，右 好友头像组（玻璃胶囊）+ 玻璃圆形「＋」
    private var header: some View {
        HStack(spacing: 8) {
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

            Spacer()

            GlassButtonGroup(spacing: 8) {
                friendAvatarsCapsule

                GlassCircleButton(systemName: "plus", size: 40, iconSize: 17, weight: .semibold) {
                    Haptic.tap(.medium)
                    editing = newWorkout(chosen.wrappedValue)
                }
                .accessibilityLabel("Log Workout")
            }
        }
        .padding(.top, 8)
    }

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
            let myInitial = String((store.nickname.isEmpty ? "X" : store.nickname).prefix(1)).uppercased()
            return [CheckinBadge(id: "me", text: myInitial, fill: Color(hex: 0x6E6E77), zIndex: 1)]
        }
        let total = pickedPeople.count
        return pickedPeople.enumerated().map { idx, item in
            CheckinBadge(id: item.uid, text: item.ch, fill: item.fill, zIndex: Double(total - idx))
        }
    }

    private var friendAvatarsCapsule: some View {
        let badges = recentCheckinBadges
        return GlassCapsuleButton(height: 40, horizontalPadding: 8) {
            Haptic.tap()
            showGlobe = true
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

    // MARK: - 首页一体大卡：上半部分品牌渐变 X 横幅 + 下半部分直接可见的选部位与周期/休息/完训区
    private var heroCard: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            heroTopBanner
            GlassDivider()
            heroPlanBody
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(shape)
        .solidCardSurface(in: shape)
    }

    var heroTopBanner: some View {
        let setCount = store.todays.reduce(0) { $0 + $1.setCount }
        let topShape = UnevenRoundedRectangle(
            topLeadingRadius: 28,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 28,
            style: .continuous
        )

        return VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 8) {
                Text(heroTag)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                Text(heroMainTitle)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(heroSubtitle(todaySets: setCount))
                    .font(.system(size: 14, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            heroStartButton
                .padding(.horizontal, 20)
        }
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.heroBannerHeight)
        .background {
            ZStack {
                Color(hex: 0x121216)
                BrandXGraphic()
                    .fill(Theme.heroXGradient)
            }
        }
        .clipShape(topShape)
    }

    private var heroPlanBody: some View {
        let today = Day.today
        let ws = store.todays
        let trained = !ws.isEmpty
        let setCount = ws.reduce(0) { $0 + $1.setCount }

        return VStack(alignment: .leading, spacing: 16) {
            if cycleOn {
                cycleRow
            }
            PartChips(parts: Parts.all, selected: chosen)
            restRow
            ideas
            planBottomBar(today: today, trained: trained, setCount: setCount)
        }
        .padding(16)
    }

    private var cycleRow: some View {
        let rows: [CycleStepRow] = store.cycle.steps.enumerated().map { k, s in
            CycleStepRow(id: "\(k)-\(s.joined(separator: "+"))", index: k, parts: s)
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(rows) { row in
                    let k = row.index
                    let s = row.parts
                    let on = k == cycleIndex
                    let dayTitle = AppLang.isChinese
                        ? "第\(k + 1)天 · \(Cycle.name(s))"
                        : "Day \(k + 1) · \(Cycle.name(s))"
                    Button {
                        if !on {
                            Haptic.tap()
                            store.cycle.start = Cycle.startFor(k)
                            picked = nil
                        }
                    } label: {
                        Text(dayTitle)
                            .font(.system(size: 13, weight: on ? .semibold : .medium))
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .foregroundStyle(
                                on
                                    ? (Skin.current == .x ? Color(.systemBackground) : Color.white)
                                    : Color.secondary
                            )
                            .background {
                                Capsule()
                                    .fill(on ? Theme.accent : Color(.tertiarySystemFill))
                            }
                    }
                    .buttonStyle(PressScale())
                }
            }
        }
    }

    private var restRow: some View {
        let items = Parts.all.map { p -> (String, String) in
            guard let d = store.lastTrained(p) else { return (p, String(localized: "Never")) }
            let n = Day.between(d, Day.today)
            return (p, n == 0 ? String(localized: "Today") : String(localized: "\(n)d"))
        }
        return FlowRow(items: items)
    }

    @ViewBuilder
    private var ideas: some View {
        let raw = chosen.wrappedValue.flatMap { (Parts.library[$0] ?? []).prefix(2) }
        let names: [String] = {
            var seen = Set<String>()
            return raw.filter { seen.insert($0).inserted }
        }()
        if !names.isEmpty {
            VStack(spacing: 0) {
                ForEach(names, id: \.self) { n in
                    if n != names.first {
                        GlassDivider()
                    }
                    HStack(spacing: 8) {
                        Text(DataVocab.exercise(n))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer()
                        if let s = store.lastSet(n) {
                            let exLb = WU.lb(for: n)
                            let exUnit = WU.symbol(for: n)
                            let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w, inLb: exLb)
                            let r = s.r.isEmpty ? "0" : s.r
                            Text("Last \(w)\(exUnit) × \(r)")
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

    @ViewBuilder
    private func planBottomBar(today: String, trained: Bool, setCount: Int) -> some View {
        if !trained {
            let isRest = store.restDays.contains(today)
            HStack(spacing: 8) {
                graySmallCapsuleButton(
                    title: isRest ? String(localized: "Train Anyway") : String(localized: "Rest Today"),
                    systemImage: isRest ? "figure.strengthtraining.traditional" : "moon.zzz"
                ) {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        if !isRest {
                            picked = nil
                        }
                        store.setRest(!isRest)
                    }
                }
                .accessibilityIdentifier("homeRestToggleButton")
                Spacer(minLength: 8)
                cycleAndPrepButtons
            }
        } else if !store.doneDays.contains(today) {
            VStack(spacing: 16) {
                AccentCapsuleButton(
                    title: String(localized: "Finish Workout · \(setCount) sets"),
                    systemImage: "checkmark",
                    height: 48
                ) {
                    Haptic.success()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                        store.setDone(true)
                    }
                    if !DemoMode.active {
                        SupplementNotifier.notifyPostWorkoutIfNeeded(store: store)
                    }
                    celebrate = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { celebrate = false }
                }
                .accessibilityIdentifier("homeFinishWorkoutButton")

                HStack(spacing: 16) {
                    Spacer(minLength: 0)
                    cycleAndPrepButtons
                }
            }
        } else {
            HStack(spacing: 8) {
                graySmallCapsuleButton(
                    title: String(localized: "Keep Training"),
                    systemImage: "arrow.uturn.backward"
                ) {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        store.setDone(false)
                    }
                }
                .accessibilityIdentifier("homeKeepTrainingButton")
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
            .padding(.horizontal, 16)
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
                showCycle = true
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

            Button {
                Haptic.tap()
                showPrep = true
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

    private var heroStartButton: some View {
        let trained = !store.todays.isEmpty
        let done = store.doneDays.contains(Day.today) && trained
        let isRestOnly = store.restDays.contains(Day.today) && !trained && picked == nil
        let isRestGlassOnly = !hasDraft && !trained && isRestOnly
        let isDoneGlass = done && !hasDraft
        let restGlass = Self.isRestGlassButton(
            hasDraft: hasDraft,
            trained: trained,
            isRestOnly: isRestOnly,
            done: done
        )
        let title = Self.startButtonTitle(
            hasDraft: hasDraft,
            trained: trained,
            isRestOnly: isRestOnly,
            chosen: chosen.wrappedValue,
            done: done
        )
        return Button {
            Haptic.tap(.medium)
            if isRestGlassOnly {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                    store.setRest(false)
                }
                return
            }
            if isDoneGlass {
                editing = store.todays.max { $0.createdAt < $1.createdAt } ?? newWorkout(chosen.wrappedValue)
                return
            }
            if store.restDays.contains(Day.today) && !trained {
                store.setRest(false)
            }
            editing = hasDraft
                ? newWorkout(chosen.wrappedValue)
                : (store.todays.max { $0.createdAt < $1.createdAt } ?? newWorkout(chosen.wrappedValue))
        } label: {
            HStack(spacing: 10) {
                if isDoneGlass {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                } else if !restGlass {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16, weight: .black))
                }
                Text(title)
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
            guard !Motion.reduce else { return }
            startPulseScale = 0.94
            withAnimation(.spring(response: 0.44, dampingFraction: 0.58)) {
                startPulseScale = 1.0
            }
        }
    }

    private var heroTag: String {
        let today = Day.today
        if store.restDays.contains(today) && store.todays.isEmpty && picked == nil {
            return String(localized: "Today's Plan")
        }
        if store.doneDays.contains(today) && !store.todays.isEmpty {
            return String(localized: "Workout Done")
        }
        return AppLang.isChinese ? "今天练什么" : String(localized: "Today's Plan")
    }

    private var heroMainTitle: String {
        let today = Day.today
        let trained = !store.todays.isEmpty
        let isRestOnly = store.restDays.contains(today) && !trained && picked == nil
        return Self.heroTitleText(
            isRestOnly: isRestOnly,
            todaysParts: todaysParts,
            chosen: chosen.wrappedValue
        )
    }

    private func heroSubtitle(todaySets: Int) -> String {
        let today = Day.today
        if store.restDays.contains(today) && store.todays.isEmpty && picked == nil {
            return String(localized: "Muscles grow while you rest — eat well and sleep well.")
        }
        let ws = store.todays.sorted { $0.createdAt < $1.createdAt }
        if !ws.isEmpty {
            // 目标组数：优先按上次同部位总组数估算，默认 16 组
            let parts = Array(Set(ws.flatMap(\.parts)))
            let targetSets: Int = {
                if let p = parts.first, let prev = store.lastSession(p, before: Day.add(today, -1)) {
                    return max(12, prev.setCount)
                }
                return 16
            }()
            let left = max(0, targetSets - todaySets)
            let startMs = ws.map(\.createdAt).filter { $0 > 0 }.min() ?? 0
            let endSec = ws.map(\.editedAt).max() ?? 0
            let mins = TodayTraining.minutes(startMs: startMs, endSec: endSec) ?? max(15, todaySets * 4)
            if store.doneDays.contains(today) || left == 0 {
                return AppLang.isChinese ? "已完成 \(todaySets) 组 · 已练 \(mins) 分钟" : "\(todaySets) sets done · \(mins) min"
            }
            return AppLang.isChinese ? "还差 \(left) 组 · 已练 \(mins) 分钟" : "\(left) sets left · \(mins) min"
        }
        return why
    }

    private var why: String {
        if cycleOn {
            let n = store.cycle.steps.count
            return cycleStep.isEmpty
                ? String(localized: "Cycle Day \(cycleIndex + 1)/\(n) · Scheduled Rest Day")
                : String(localized: "Cycle Day \(cycleIndex + 1)/\(n) · \(Cycle.name(cycleStep))")
        }
        if store.workouts.isEmpty { return String(localized: "No workouts yet — pick a muscle group to start") }
        let rest = Parts.all.map { p in (p, store.lastTrained(p).map { Day.between($0, Day.today) }) }
        guard let top = rest.max(by: { ($0.1 ?? 99) < ($1.1 ?? 99) }) else { return "" }
        let partName = DataVocab.part(top.0)
        if top.1 == nil { return String(localized: "\(partName) hasn't been trained yet") }
        if top.1 == 0 { return String(localized: "Everything trained today — time to recover") }
        return String(localized: "\(partName) last trained \(top.1!)d ago")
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
struct FlowRow: View {
    let items: [(String, String)]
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
