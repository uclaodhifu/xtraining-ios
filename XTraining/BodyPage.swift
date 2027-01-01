import SwiftUI

// 「身体」标签：一眼看出今天能不能加重，下面是饮食和每天要记的几样
struct BodyPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var health = Health.shared
    @ObservedObject private var habits = HabitStore.shared
    @ObservedObject private var moodStore = MoodStore.shared
    @AppStorage(BodyLayout.orderKey) private var orderRaw = BodyLayout.inherit
    @AppStorage(BodyLayout.hiddenKey) private var hiddenRaw = BodyLayout.inherit
    @AppStorage(BodyLayout.liftKey) private var liftDiet = true
    @AppStorage(HomeLayout.orderKey) private var oldOrderRaw = ""
    @AppStorage(HomeLayout.hiddenKey) private var oldHiddenRaw = ""
    @AppStorage(Readiness.manualSleepKey) private var manualSleepRaw = ""

    @State private var path: [HomeRoute] = []
    @State private var askSleep = false
    @State private var baseline = RecoveryBaselineMetrics()
    @State private var baselineAt: Date? = nil
    @State private var showWeight = false
    @State private var showMood = false
    @State private var showWater = false
    @State private var askWater = false
    @State private var waterText = ""
    @State private var showLab = false
    @State private var showHeart = false
    @State private var showBand = false
    @State private var undo: UndoItem? = nil

    /// 刚打开时卡片升起来没有
    @State private var risen = DemoMode.active || Motion.reduce
    /// 弧线滑出屏幕，标题旁换成小圈
    @State private var collapsed = false
    /// 正在排列卡片
    @State private var editing = false
    @State private var dragging: BodyCard? = nil
    /// 长按已经被「+ 一杯」用掉了
    @State private var holdTaken = false
    /// 饮食卡里展开今天吃的；和「提到最上面」一起变，从饮食页回来时才播
    @State private var dietOpen = false
    @State private var dietSynced = false
    @State private var wave: Date? = nil
    @State private var waterBump = 0
    @State private var dropID: UUID? = nil

    private var sleepMin: Double? {
        if DemoMode.active { return 444 }
        return health.lastNight.map { $0.asleep / 60 }.flatMap { $0 > 0 ? $0 : nil }
            ?? Readiness.manualSleep(manualSleepRaw, today: Day.today)
    }

    private var restingHR: Double? { DemoMode.active ? 58 : baseline.latestRHR }

    private var readiness: Readiness {
        Readiness.current(store: store, health: health, baseline: baseline, manualSleepRaw: manualSleepRaw)
    }

    private var factors: [ReadinessFactor] {
        ReadinessFactor.list(
            sleepMin: sleepMin,
            sleepGoalMin: Double(health.sleepGoalMin),
            restingHR: restingHR,
            baselineHR: DemoMode.active ? 59 : baseline.avg30RHR,
            trainedDays: Readiness.trainedDays(store: store)
        )
    }

    private var order: [BodyCard] { BodyLayout.order(from: orderRaw, oldOrderRaw: oldOrderRaw) }
    private var hidden: Set<BodyCard> { BodyLayout.hidden(from: hiddenRaw, oldHiddenRaw: oldHiddenRaw) }
    private var lifted: Bool { liftDiet && dietOpen }

    private var spring: Animation { Motion.reduce ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.8) }

    var body: some View {
        NavigationStack(path: $path) {
            scroll(readiness)
            .navigationDestination(for: HomeRoute.self) { HomeView.destinationView(for: $0) }
            .navigationDestination(isPresented: $showLab) { HealthLabRootView() }
            .navigationDestination(isPresented: $showHeart) { HeartPage() }
            .navigationDestination(isPresented: $showBand) { BandPage() }
            .navigationDestination(isPresented: $showWeight) { WeightView() }
            .safeAreaInset(edge: .bottom) {
                if editing {
                    BodyEditTray(liftDiet: $liftDiet, hidden: order.filter { $0.available && hidden.contains($0) }, onRestore: restore)
                        .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                } else {
                    UndoBar(item: $undo).padding(.bottom, 8)
                }
            }
            .onChange(of: undo?.id) { old, new in
                if old != nil && new == nil { habits.flushPendingWaterToHealth() }
            }
            .onChange(of: scenePhase) { _, p in
                if p != .active { habits.flushPendingWaterToHealth() }
                // 刚在健康里开了权限、或手表刚同步完，回来就重新读一次；过了零点饮食卡回原位
                if p == .active {
                    syncDiet()
                    Task { await loadBaseline(force: true) }
                }
            }
            .onAppear { syncDiet() }
            .onChange(of: path.isEmpty) { _, home in if home { syncDiet() } }
            .onChange(of: store.mealLog.count) { _, _ in if path.isEmpty { syncDiet() } }
            .onChange(of: habits.todayWaterML()) { old, new in
                if new > old { splash() }
            }
            .confirmationDialog("How long did you sleep last night?", isPresented: $askSleep, titleVisibility: .visible) {
                ForEach([4, 5, 6, 7, 8, 9], id: \.self) { h in
                    Button(AppLang.isChinese ? "\(h) 小时" : "\(h) hours") {
                        Haptic.success()
                        manualSleepRaw = "\(Day.today)|\(h * 60)"
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showMood) { MoodPickerSheet().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $showWater) {
                WaterQuickPickerSheet(
                    lastML: habits.lastWaterML,
                    onPick: { ml in
                        showWater = false
                        addWater(ml)
                    },
                    onCustom: {
                        showWater = false
                        waterText = ""
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { askWater = true }
                    }
                )
                .presentationDetents([.height(WaterQuickPickerSheet.height)])
            }
            .alert(AppLang.isChinese ? "自定义喝水量" : "Custom Water", isPresented: $askWater) {
                TextField(AppLang.isChinese ? "输入毫升数（如 350）" : "Milliliters (e.g. 350)", text: $waterText)
                    .keyboardType(.numberPad)
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
                Button(AppLang.isChinese ? "记录" : "Log") {
                    if let ml = Int(waterText.trimmingCharacters(in: .whitespaces)), ml > 0, ml <= 5000 { addWater(ml) }
                }
            }
            .task(id: health.connected) { await loadBaseline() }
            .task {
                await habits.refresh()
                await moodStore.refreshTodayFromHealthIfNeeded()
            }
            .trackPerfPage("身体")
        }
    }

    // MARK: 顶上

    private func scroll(_ r: Readiness) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    PageHeader(
                        kicker: AppLang.isChinese ? "今天" : "Today",
                        title: AppLang.isChinese ? "身体" : "Body",
                        onDone: editing ? endEditing : nil
                    )
                    .id("bodyTop")
                    arc(r)
                    cards(proxy)
                    editHint
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if !risen { risen = true }
                scrollForDemo(proxy)
            }
            .onChange(of: dietOpen) { _, open in
                // 记完饮食卡片提上去时，页面也回到顶上，不然看不到
                guard open, liftDiet, !editing, path.isEmpty, dietSynced, !DemoMode.active else { return }
                withAnimation(spring) { proxy.scrollTo("bodyTop", anchor: .top) }
            }
        }
        .background { CategoryGlow(tint: HomeChipColor.status, strength: 1.3) }
        .overlay(alignment: .top) {
            if collapsed { compactBar(r).transition(.opacity) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(editing ? .hidden : .visible, for: .tabBar)
    }

    private func arc(_ r: Readiness) -> some View {
        let still = Motion.reduce
        return ReadinessArc(readiness: r, factors: factors, needsHealth: !health.connected && !DemoMode.active) {
            Task { _ = await health.connect() }
        } onFillSleep: {
            askSleep = true
        } onBand: {
            showBand = true
        }
        .disabled(editing)
        .visualEffect { content, geo in
            // 往上滑时慢慢淡出缩小，接到标题旁的小圈
            let gone = min(1, max(0, (40 - geo.frame(in: .scrollView).minY) / 170))
            return content
                .scaleEffect(still ? 1 : 1 - 0.3 * gone, anchor: .top)
                .opacity(1 - gone)
        }
        .onGeometryChange(for: Bool.self) { geo in
            geo.frame(in: .scrollView).maxY < 96
        } action: { gone in
            withAnimation(.easeOut(duration: 0.2)) { collapsed = gone }
        }
        .padding(.bottom, 12)
    }

    private func compactBar(_ r: Readiness) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: AppLang.isChinese ? "身体" : "Body")
                .font(.system(size: 22, weight: .bold))
            if let score = r.score {
                MiniReadinessRing(score: score)
            }
            Spacer()
            if editing { DonePill { endEditing() } }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background {
            // 下沿化开，不留一条硬边
            PageBackground(showGlow: false)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .padding(.bottom, -20)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bodyCompactBar")
    }

    // MARK: 卡片

    private func cards(_ proxy: ScrollViewProxy) -> some View {
        let shown = BodyLayout.visible(order: order, hidden: hidden, lifted: lifted)
        return BodyFlow(spacing: 12) {
            ForEach(shown) { c in
                let i = shown.firstIndex(of: c) ?? 0
                card(c, proxy: proxy)
                    .disabled(editing)
                    .overlay { if editing { dragLayer(c) } }
                    .overlay(alignment: .topLeading) { if editing { minus(c) } }
                    .modifier(CardJiggle(on: editing && dragging != c, seed: i, degrees: c.isHalf ? 1.6 : 0.6))
                    .opacity(dragging == c ? 0.45 : 1)
                    .modifier(CardRise(index: i, shown: risen))
                    .simultaneousGesture(hold, including: editing || c == .habits ? .subviews : .all)
                    .id(c)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .bodyHalfWidth(c.isHalf)
            }
        }
        .environment(\.chipOnPage, true)
        .environment(\.chipOnBody, true)
        .environment(\.chipGrown, risen)
        .overlayPreferenceValue(WaterDropKey.self) { ends in
            GeometryReader { g in
                if dropID != nil, let from = ends[.from], let to = ends[.to] {
                    WaterDropFlight(from: g[from], to: g[to]).id(dropID)
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ c: BodyCard, proxy: ScrollViewProxy) -> some View {
        switch c {
        case .todo:
            HomeTodoCard(
                phase: store.todays.isEmpty ? .before : .after,
                onOpenDiet: { open { path.append(.diet) } },
                onScrollToHabits: {
                    withAnimation(Motion.reduce ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.86)) {
                        proxy.scrollTo(BodyCard.habits, anchor: .top)
                    }
                },
                onShowUndo: { item, isWater in
                    // 喝水已在 addWater 前写过上一杯；别的（如补剂）顶掉上一条撤销时才在这里写
                    if !isWater && undo != nil { habits.flushPendingWaterToHealth() }
                    undo = item
                    if isWater { flyDrop() }
                },
                onWaterHold: { holdTaken = true }
            )
        case .diet:
            BodyDietCard(
                expanded: dietOpen,
                onOpen: {
                    open {
                        DietView.pendingAutoOpenAdd = false
                        path.append(.diet)
                    }
                },
                onAdd: {
                    open {
                        DietView.pendingAutoOpenAdd = true
                        path.append(.diet)
                    }
                }
            )
        case .water:
            WaterTile(ml: habits.todayWaterML(), wave: wave, bump: waterBump) { open { showWater = true } }
        case .supp:
            SupplementHomeTile { open { path.append(.supplements) } }
        case .sleep:
            tile("sleepHomeTile") { openHealth(.sleep) } label: { SleepTile() }
        case .weight:
            tile("weightHomeTile") { showWeight = true } label: { WeightTile() }
        case .steps:
            tile("stepsHomeTile") { openHealth(.steps) } label: { StepsTile() }
        case .lab:
            tile("labHomeTile") { showLab = true } label: { LabTile() }
        case .more:
            MeGroup {
                Button { open { showHeart = true } } label: {
                    HStack {
                        HeartRow()
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
                    }
                    .meRow()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                MeDivider(inset: 52)
                bandRow
                MeDivider(inset: 52)
                moodRow
            }
        case .habits:
            HabitTrackerSection()
        }
    }

    private var bandRow: some View {
        Button { open { showBand = true } } label: {
            HStack(spacing: 12) {
                MeIcon(system: "applewatch.side.right")
                Text(verbatim: AppLang.isChinese ? "手环和手表" : "Bands & Watches").font(.system(size: 17))
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
            .meRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bodyBandRow")
    }

    private var moodRow: some View {
        let entry = moodStore.todayEntry(for: scheme)
        return Button { open { showMood = true } } label: {
            HStack(spacing: 12) {
                MoodFaceIcon(level: entry?.level, color: entry?.level.color ?? .secondary, size: 22)
                    .frame(width: 24)
                Text(verbatim: AppLang.isChinese ? "今天心情" : "Today's Mood").font(.system(size: 17))
                Spacer(minLength: 8)
                Text(verbatim: entry?.level.label ?? (AppLang.isChinese ? "还没记" : "Not logged"))
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
            .meRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bodyMoodRow")
    }

    private func tile<L: View>(_ id: String, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button { open(action) } label: { label() }
            .buttonStyle(PressScale())
            .accessibilityIdentifier(id)
    }

    /// 长按进入排列后松手，按钮还会收到一次点按，这里挡掉
    private func open(_ action: () -> Void) {
        guard !editing else { return }
        Haptic.tap()
        action()
    }

    // MARK: 排列和隐藏

    /// 长按不一定发现得了，底下再放一个看得见的入口
    private var editHint: some View {
        Button {
            editing ? endEditing() : beginEditing()
        } label: {
            Text(verbatim: editing
                ? (AppLang.isChinese ? "按住卡片拖动，点减号隐藏" : "Drag to reorder. Tap minus to hide.")
                : (AppLang.isChinese ? "排列和隐藏卡片" : "Rearrange Cards"))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(editing)
        .accessibilityIdentifier("bodyEditCards")
    }

    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            if holdTaken {
                holdTaken = false
                return
            }
            beginEditing()
        }
    }

    private func beginEditing() {
        guard !editing else { return }
        Haptic.tap(.medium)
        undo = nil
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { editing = true }
    }

    private func endEditing() {
        Haptic.success()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            editing = false
            dragging = nil
        }
    }

    private func minus(_ c: BodyCard) -> some View {
        Button {
            Haptic.tap()
            withAnimation(spring) { hiddenRaw = BodyLayout.encode(hidden.union([c])) }
        } label: {
            Image(systemName: "minus")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color(.systemGray)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .offset(x: -16, y: -16)
        .transition(.scale.combined(with: .opacity))
        .accessibilityLabel(Text(verbatim: AppLang.isChinese ? "隐藏\(c.title())" : "Hide \(c.title())"))
        .accessibilityIdentifier("bodyHide_\(c.rawValue)")
    }

    private func restore(_ c: BodyCard) {
        Haptic.tap()
        withAnimation(spring) { hiddenRaw = BodyLayout.encode(hidden.subtracting([c])) }
    }

    /// 排列时盖在卡片上：挡住里面的按钮，只管拖
    private func dragLayer(_ c: BodyCard) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return Color.clear
            .contentShape(shape)
            .contentShape(.dragPreview, shape)
            .draggable(beginDrag(c)) {
                HStack(spacing: 8) {
                    Image(systemName: c.symbol).foregroundStyle(c.tint)
                    Text(verbatim: c.title())
                }
                .font(.system(size: 17, weight: .semibold))
                .padding(.horizontal, 20)
                .frame(height: 64)
                .background(shape.fill(Color(.secondarySystemGroupedBackground)))
            }
            .dropDestination(for: CardDrag.self) { _, _ in
                withAnimation(spring) { dragging = nil }
                Haptic.success()
                return true
            } isTargeted: { on in
                guard on, let d = dragging, d != c else { return }
                moveCard(d, onto: c)
            }
            .accessibilityLabel(Text(verbatim: c.title()))
            .accessibilityAction(named: Text(verbatim: AppLang.isChinese ? "往前移" : "Move Earlier")) { step(c, -1) }
            .accessibilityAction(named: Text(verbatim: AppLang.isChinese ? "往后移" : "Move Later")) { step(c, 1) }
            .accessibilityIdentifier("bodyCard_\(c.rawValue)")
    }

    private func moveCard(_ card: BodyCard, onto target: BodyCard) {
        let wasLifted = lifted
        withAnimation(spring) {
            // 自己动手把饮食拖走，说明不想让它总在最上面
            if card == .diet, wasLifted { liftDiet = false }
            orderRaw = BodyLayout.encode(BodyLayout.move(card, onto: target, in: order, lifted: wasLifted))
        }
        Haptic.tap()
    }

    private func step(_ c: BodyCard, _ by: Int) {
        let shown = BodyLayout.visible(order: order, hidden: hidden, lifted: lifted)
        guard let i = shown.firstIndex(of: c), shown.indices.contains(i + by) else { return }
        moveCard(c, onto: shown[i + by])
    }

    // 开始拖的时候记下是哪张卡（draggable 的内容在按住拖起时才取值）
    private func beginDrag(_ c: BodyCard) -> CardDrag {
        DispatchQueue.main.async {
            dragging = c
            Haptic.tap(.medium)
            // 拖到空地方松手收不到通知，过一会儿自己恢复
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if dragging == c { withAnimation { dragging = nil } } }
        }
        return CardDrag(id: UUID())
    }

    // MARK: 记一笔以后的动效

    /// 今天记过饮食就展开；第一次进页面直接摆好，从饮食页记完回来才播动效
    private func syncDiet() {
        let has = !store.mealEntries(on: store.todayProvider()).isEmpty
        guard dietSynced else {
            dietSynced = true
            dietOpen = has
            return
        }
        guard has != dietOpen, !editing else { return }
        // 等返回的转场走完再动，不然看不见
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            withAnimation(spring) { dietOpen = has }
        }
    }

    private func flyDrop() {
        guard !Motion.reduce else { return }
        dropID = UUID()
        let id = dropID
        DispatchQueue.main.asyncAfter(deadline: .now() + WaterDropFlight.length + 0.05) { if dropID == id { dropID = nil } }
    }

    /// 水面涨一下；从「+ 一杯」来的要等水滴落进去
    private func splash() {
        guard risen, !Motion.reduce else { return }
        DispatchQueue.main.async {
            let delay = dropID == nil ? 0 : WaterDropFlight.length
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let now = Date()
                wave = now
                waterBump += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + WaterWave.length + 0.05) { if wave == now { wave = nil } }
            }
        }
    }

    private func openHealth(_ route: HomeRoute) {
        if health.connected || DemoMode.active {
            path.append(route)
        } else {
            Task { _ = await health.connect() }
        }
    }

    private func addWater(_ ml: Int) {
        if habits.addWater(ml: ml) { Haptic.success() } else { Haptic.tap() }
    }

    private func loadBaseline(force: Bool = false) async {
        guard !DemoMode.active, health.connected else { return }
        // 老用户当年连健康时可能没问过睡眠和静息心率，补问一次；问过的不会再弹
        _ = await health.ensureHeart()
        if !force, let at = baselineAt, Date().timeIntervalSince(at) < 600 { return }
        baselineAt = Date()
        baseline = await health.fetchRecoveryBaseline()
    }

    private func scrollForDemo(_ proxy: ScrollViewProxy) {
        guard DemoMode.active, let screen = DemoMode.screen else { return }
        let target: BodyCard
        switch screen {
        case "body-band":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { showBand = true }
            return
        case "body-weight":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { showWeight = true }
            return
        case "body-water":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { showWater = true }
            return
        case "body-edit":
            hiddenRaw = BodyCard.sleep.rawValue
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { beginEditing() }
            return
        case "body-scroll": target = .todo
        case "home-scroll", "home-chips", "home-datawall-color", "home-sleep-steps", "sleep-steps-flow": target = .diet
        case "home-habits", "home-pr3-habits": target = .habits
        default: return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { proxy.scrollTo(target, anchor: .top) }
    }
}

/// 页面顶上一点点本类颜色的光，往下就化到平时的底色
struct CategoryGlow: View {
    @Environment(\.colorScheme) private var scheme
    let tint: Color
    var strength = 1.0

    var body: some View {
        ZStack(alignment: .top) {
            PageBackground(showGlow: false)
            RadialGradient(
                colors: [tint.opacity((scheme == .dark ? 0.17 : 0.09) * strength), .clear],
                center: UnitPoint(x: 0.5, y: 0.38), startRadius: 0, endRadius: 330
            )
            .frame(height: 520)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 饮食：圆环 + 还能吃多少 +「记一餐」；记过以后展开当天吃的
private struct BodyDietCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var foodDB = FoodDatabase.shared
    @Environment(\.chipGrown) private var grown
    @Environment(\.colorScheme) private var scheme
    let expanded: Bool
    let onOpen: () -> Void
    let onAdd: () -> Void

    var body: some View {
        let zh = AppLang.isChinese
        let tint = HomeChipColor.nutrition
        let eaten = store.dietToday.kcal
        let goal = max(1, store.dietTarget(on: Day.today).kcal)
        let left = goal - eaten
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Button(action: onOpen) {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().stroke(tint.opacity(scheme == .dark ? 0.24 : 0.18), lineWidth: 8)
                                Circle()
                                    .trim(from: 0, to: grown ? min(1, eaten / goal) : 0)
                                    .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .animation(Motion.reduce ? nil : .spring(response: 0.8, dampingFraction: 0.95).delay(0.3), value: grown)
                                    .animation(Motion.reduce ? nil : .spring(response: 0.8, dampingFraction: 0.95), value: eaten)
                            }
                            .frame(width: 50, height: 50)
                            .padding(4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: zh ? "饮食" : "Diet")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(tint)
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(verbatim: DietFmt.kcalComma(abs(left)))
                                        .font(.system(size: 24, weight: .bold))
                                        .monospacedDigit()
                                        .contentTransition(.numericText())
                                    Text(verbatim: left >= 0 ? (zh ? "kcal 还能吃" : "kcal left") : (zh ? "kcal 吃多了" : "kcal over"))
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("dietHomeTile")

                    Button(action: onAdd) {
                        TintPillLabel(title: zh ? "记一餐" : "Log Meal", tint: tint)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("bodyLogMealButton")
                }
                if expanded {
                    foods.transition(.opacity)
                }
            }
        }
    }

    private var foods: some View {
        let builder = DietPickBuilder(store: store, db: foodDB)
        let meals = BodyDietMeal.group(store.mealEntries(on: store.todayProvider())) { builder.shortName($0) }
        return VStack(spacing: 12) {
            GlassDivider()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(meals) { m in
                        VStack(spacing: 2) {
                            Text(verbatim: m.meal.title).font(.system(size: 13)).foregroundStyle(.secondary)
                            Text(verbatim: DietFmt.kcalComma(m.kcal)).font(.system(size: 17, weight: .bold)).monospacedDigit()
                            Text(verbatim: "kcal").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 54)
                        ForEach(m.foods) { f in
                            FoodBubble(food: f, photo: store.foodPhotoFile(foodId: f.foodId, name: f.fullName))
                        }
                    }
                }
            }
            // 滑动时一直画到卡片边上，但不画出卡片
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityIdentifier("bodyDietFoods")
    }
}

/// 饮食卡里的一餐：最近记的那餐排最前，同一样合并成「鸡蛋 ×2」
struct BodyDietMeal: Identifiable, Equatable {
    struct Food: Identifiable, Equatable {
        let id: String
        let foodId: UUID?
        let fullName: String
        let name: String
        var count: Double
        var kcal: Double

        var label: String { count == 1 ? name : "\(name) ×\(DietCount.text(count))" }
    }

    let meal: DietMeal
    let foods: [Food]
    let kcal: Double
    var id: String { meal.rawValue }

    static func group(_ entries: [MealEntry], shortName: (String) -> String) -> [BodyDietMeal] {
        let byMeal = Dictionary(grouping: entries, by: \.meal)
        let latest = byMeal.mapValues { $0.map(\.createdAt).max() ?? .distantPast }
        return byMeal.keys
            .sorted { (latest[$0] ?? .distantPast, $0.rawValue) > (latest[$1] ?? .distantPast, $1.rawValue) }
            .map { meal in
                let items = (byMeal[meal] ?? []).sorted { $0.createdAt < $1.createdAt }
                var foods: [Food] = []
                for e in items {
                    let key = DietFoodKey.make(foodId: e.foodId, name: e.name)
                    let n = DietCount.parse(e.unitLabel)?.n ?? 1
                    if let i = foods.firstIndex(where: { $0.id == key }) {
                        foods[i].count += n
                        foods[i].kcal += e.total.kcal
                    } else {
                        foods.append(Food(id: key, foodId: e.foodId, fullName: e.name, name: shortName(e.name), count: n, kcal: e.total.kcal))
                    }
                }
                return BodyDietMeal(meal: meal, foods: foods, kcal: items.reduce(0) { $0 + $1.total.kcal })
            }
    }
}

private struct FoodBubble: View {
    let food: BodyDietMeal.Food
    let photo: String?
    @State private var on = DemoMode.active || Motion.reduce

    var body: some View {
        VStack(spacing: 1) {
            FoodThumb(name: food.fullName, photoFile: photo, size: 42, showsTile: false)
                .equatable()
                .scaleEffect(on ? 1 : 0.5)
            Text(verbatim: food.label).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(verbatim: DietFmt.kcalComma(food.kcal)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .frame(width: 92, height: 86)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(HomeChipColor.surface))
        .onAppear {
            guard !on else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6).delay(0.25)) { on = true }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 喝水：整张卡或加号都能记
private struct WaterTile: View {
    let ml: Double
    let wave: Date?
    let bump: Int
    let onAdd: () -> Void

    var body: some View {
        let goal = HabitStore.waterGoalML
        let tint = HomeChipColor.water
        Button(action: onAdd) {
            HomeChip(
                title: AppLang.isChinese ? "喝水" : "Water",
                icon: "drop.fill",
                tint: tint,
                trailingAccessory: AnyView(
                    TintPlusBadge(tint: tint)
                        .padding(.vertical, -4)
                        .anchorPreference(key: WaterDropKey.self, value: .center) { [.to: $0] }
                )
            ) {
                HomeChipValue(Health.formatIntWithCommas(Int(ml.rounded())), unit: "/ \(Int(goal)) ml")
                    .animation(Motion.reduce ? nil : .snappy, value: ml)
                Spacer(minLength: 0)
                TintBar(value: ml / goal, tint: tint, height: 5)
            }
            .overlay {
                if let wave {
                    WaterWave(tint: tint, start: wave)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
            }
            .phaseAnimator([1.0, 1.03, 1.0], trigger: bump) { view, scale in
                view.scaleEffect(scale)
            } animation: { _ in .spring(response: 0.25, dampingFraction: 0.7) }
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("waterHomeTile")
    }
}

/// 体检：上次几项不正常
private struct LabTile: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let zh = AppLang.isChinese
        let last = store.labReports.max { $0.date < $1.date }
        HomeChip(title: zh ? "体检" : "Checkup", icon: "doc.text.fill", tint: HomeChipColor.lab) {
            if let last {
                HomeChipValue("\(last.abnormalItems.count)", unit: zh ? "项要留意" : "to watch")
                HomeChipFooter(text: Day.label(last.date))
            } else {
                HomeChipValue("—").foregroundStyle(.tertiary)
                HomeChipFooter(text: zh ? "拍报告就能看懂" : "Snap a report")
            }
        }
    }
}
