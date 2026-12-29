import SwiftUI

// 「身体」标签：一眼看出今天能不能加重，下面是饮食和每天要记的几样
struct BodyPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var health = Health.shared
    @ObservedObject private var habits = HabitStore.shared
    @ObservedObject private var moodStore = MoodStore.shared
    @AppStorage(HomeLayout.orderKey) private var layoutOrderRaw = ""
    @AppStorage(HomeLayout.hiddenKey) private var layoutHiddenRaw = ""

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

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var sleepMin: Double? {
        if DemoMode.active { return 453 }
        return health.lastNight.map { $0.asleep / 60 }.flatMap { $0 > 0 ? $0 : nil }
            ?? Readiness.manualSleep(manualSleepRaw, today: Day.today)
    }

    private var restingHR: Double? { DemoMode.active ? 58 : baseline.latestRHR }

    private var readiness: Readiness {
        let today = Day.today
        let days = Set(store.workouts.lazy.filter { $0.setCount > 0 }.map { Day.between($0.date, today) }.filter { (0...7).contains($0) })
        return Readiness.compute(
            sleepMin: sleepMin,
            sleepGoalMin: Double(health.sleepGoalMin),
            restingHR: restingHR,
            baselineHR: DemoMode.active ? 59 : baseline.avg30RHR,
            trainedDays: DemoMode.active ? [2, 4] : days
        )
    }

    var body: some View {
        let modules = HomeLayout.visible(orderRaw: layoutOrderRaw, hiddenRaw: layoutHiddenRaw).filter { $0.page == .body }
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 12) {
                        PageHeader(kicker: AppLang.isChinese ? "今天" : "Today", title: AppLang.isChinese ? "身体" : "Body")
                        ReadinessArc(readiness: readiness, detail: detailLine, needsHealth: !health.connected && !DemoMode.active) {
                            Task { _ = await health.connect() }
                        } onFillSleep: {
                            askSleep = true
                        } onBand: {
                            showBand = true
                        }
                        .padding(.bottom, 12)
                        ForEach(modules) { m in
                            module(m, proxy: proxy)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .onAppear { scrollForDemo(proxy) }
            }
            .background { BodyGlow() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: HomeRoute.self) { HomeView.destinationView(for: $0) }
            .navigationDestination(isPresented: $showLab) { HealthLabRootView() }
            .navigationDestination(isPresented: $showHeart) { HeartPage() }
            .navigationDestination(isPresented: $showBand) { BandPage() }
            .safeAreaInset(edge: .bottom) { UndoBar(item: $undo).padding(.bottom, 8) }
            .onChange(of: undo?.id) { old, new in
                if old != nil && new == nil { habits.flushPendingWaterToHealth() }
            }
            .onChange(of: scenePhase) { _, p in
                if p != .active { habits.flushPendingWaterToHealth() }
                // 刚在健康里开了权限、或手表刚同步完，回来就重新读一次
                if p == .active { Task { await loadBaseline(force: true) } }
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
            .sheet(isPresented: $showWeight) { WeightView() }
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
                .presentationDetents([.height(340)])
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

    private var detailLine: String? {
        let zh = AppLang.isChinese
        var out: [String] = []
        if let sleepMin {
            let t = SleepTile.formatDuration(sleepMin * 60, isChinese: zh)
            out.append(zh ? "睡了 \(t)" : "Slept \(t)")
        }
        if let restingHR { out.append(zh ? "静息心率 \(Int(restingHR.rounded()))" : "resting HR \(Int(restingHR.rounded()))") }
        return out.isEmpty ? nil : out.joined(separator: zh ? "，" : ", ")
    }

    // MARK: 可以在「外观和单位」里开关、排序的几块
    @ViewBuilder
    private func module(_ m: HomeModule, proxy: ScrollViewProxy) -> some View {
        switch m {
        case .body:
            VStack(spacing: 12) {
                if FeatureFlags.diet {
                    BodyDietCard(
                        onOpen: {
                            DietView.pendingAutoOpenAdd = false
                            path.append(.diet)
                        },
                        onAdd: {
                            DietView.pendingAutoOpenAdd = true
                            path.append(.diet)
                        }
                    )
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    WaterTile(ml: habits.todayWaterML(), onAdd: { showWater = true })
                    SupplementHomeTile { path.append(.supplements) }
                    tile("sleepHomeTile") { openHealth(.sleep) } label: { SleepTile() }
                    tile("weightHomeTile") { showWeight = true } label: { WeightTile() }
                    tile("stepsHomeTile") { openHealth(.steps) } label: { StepsTile() }
                    if FeatureFlags.healthLab {
                        tile("labHomeTile") { showLab = true } label: { LabTile() }
                    }
                }
                .environment(\.chipOnPage, true)
                MeGroup {
                    Button { Haptic.tap(); showHeart = true } label: {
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
            }
            .id("bodyStatsSection")
        case .todo:
            HomeTodoCard(
                phase: store.todays.isEmpty ? .before : .after,
                onOpenDiet: { path.append(.diet) },
                onScrollToHabits: {
                    withAnimation(Motion.reduce ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.86)) {
                        proxy.scrollTo("habitTrackerSection", anchor: .top)
                    }
                },
                onShowUndo: { item, isWater in
                    // 喝水已在 addWater 前写过上一杯；别的（如补剂）顶掉上一条撤销时才在这里写
                    if !isWater && undo != nil { habits.flushPendingWaterToHealth() }
                    undo = item
                }
            )
        case .habits:
            HabitTrackerSection().id("habitTrackerSection")
        default:
            EmptyView()
        }
    }

    private var bandRow: some View {
        Button { Haptic.tap(); showBand = true } label: {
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
        return Button { Haptic.tap(); showMood = true } label: {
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
        Button {
            Haptic.tap()
            action()
        } label: {
            label()
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier(id)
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
        let target: String
        switch screen {
        case "body-band":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { showBand = true }
            return
        case "home-scroll", "home-chips", "home-datawall-color", "home-sleep-steps", "sleep-steps-flow": target = "bodyStatsSection"
        case "home-habits", "home-pr3-habits": target = "habitTrackerSection"
        default: return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { proxy.scrollTo(target, anchor: .top) }
    }
}

/// 身体页顶上的暖色光，只在最上面一屏
private struct BodyGlow: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .top) {
            PageBackground(showGlow: false)
            RadialGradient(
                colors: [Color(hex: 0xFF3B6B).opacity(dark ? 0.50 : 0.26), .clear],
                center: UnitPoint(x: 0.52, y: 0.32), startRadius: 0, endRadius: 270
            )
            .frame(height: 560)
            RadialGradient(
                colors: [Color(hex: 0xFF8A3D).opacity(dark ? 0.34 : 0.22), .clear],
                center: UnitPoint(x: 0.12, y: 0.0), startRadius: 0, endRadius: 230
            )
            .frame(height: 560)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// 状态弧线 + 大数字 + 一句结论
struct ReadinessArc: View {
    let readiness: Readiness
    let detail: String?
    var needsHealth = false
    var onConnect: () -> Void = {}
    var onFillSleep: () -> Void = {}
    var onBand: () -> Void = {}
    @State private var shown: Double = DemoMode.active || Motion.reduce ? 1 : 0

    /// 健康连着，但睡眠和心率都没读到（没戴表睡觉，或没给权限）
    private var noData: Bool { readiness.level == .unknown && !needsHealth }

    // 弧线从左下到右下，一共 124 度，圆心在下面
    private let span = 124.0

    var body: some View {
        let frac = Double(readiness.score ?? 0) / 100 * shown
        VStack(spacing: 4) {
            GeometryReader { g in
                let r = min(g.size.width * 0.42, 170)
                let c = CGPoint(x: g.size.width / 2, y: r + 18)
                ZStack {
                    arc(c, r, 1).stroke(Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    if readiness.score != nil {
                        arc(c, r, frac).stroke(Color.primary, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        Circle().fill(Color.primary).frame(width: 15, height: 15).position(point(c, r, frac))
                    }
                    ForEach(0..<5, id: \.self) { i in
                        Circle().fill(Color.primary.opacity(0.4)).frame(width: 4, height: 4)
                            .position(point(c, r + 16, Double(i) / 4))
                    }
                    VStack(spacing: -2) {
                        Text("Readiness")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(verbatim: readiness.score.map(String.init) ?? "–")
                            .font(.system(size: 80, weight: .semibold))
                            .monospacedDigit()
                    }
                    .position(x: g.size.width / 2, y: r * 0.62 + 34)
                }
            }
            .frame(height: 176)
            Text(verbatim: noData ? (AppLang.isChinese ? "没读到昨晚的睡眠和心率" : "No sleep or heart rate yet") : readiness.headline())
                .font(.system(size: 24, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            if let detail {
                Text(verbatim: detail)
                    .font(.system(size: 15))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if noData {
                Text("Wear your band or watch to bed for automatic scores, or enter your sleep.")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if readiness.score == nil, !needsHealth {
                Button("Enter Last Night's Sleep") { Haptic.tap(); onFillSleep() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("bodyFillSleep")
                Button("Set Up Xiaomi Band") { Haptic.tap(); onBand() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("bodySetUpBand")
            }
            if needsHealth {
                Button("Connect Apple Health") { Haptic.tap(); onConnect() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: readiness.score == nil ? .contain : .combine)
        .accessibilityIdentifier("bodyReadiness")
        .onAppear {
            guard shown == 0 else { return }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.9)) { shown = 1 }
        }
    }

    private func degrees(_ f: Double) -> Double { -90 - span / 2 + span * f }

    private func arc(_ c: CGPoint, _ r: CGFloat, _ f: Double) -> Path {
        Path { p in
            p.addArc(center: c, radius: r, startAngle: .degrees(degrees(0)), endAngle: .degrees(degrees(f)), clockwise: false)
        }
    }

    private func point(_ c: CGPoint, _ r: CGFloat, _ f: Double) -> CGPoint {
        let a = degrees(f) * .pi / 180
        return CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
    }
}

/// 饮食：圆环 + 还能吃多少 + 粉色「记一餐」
private struct BodyDietCard: View {
    @EnvironmentObject var store: Store
    let onOpen: () -> Void
    let onAdd: () -> Void

    var body: some View {
        let zh = AppLang.isChinese
        let eaten = store.dietToday.kcal
        let goal = max(1, store.dietTarget(on: Day.today).kcal)
        let left = goal - eaten
        GlassCard(cornerRadius: 28, padding: 16) {
            HStack(spacing: 14) {
                Button {
                    Haptic.tap()
                    onOpen()
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 8)
                            Circle()
                                .trim(from: 0, to: min(1, eaten / goal))
                                .stroke(HomeChipColor.nutrition, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 50, height: 50)
                        .padding(4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: zh ? "饮食" : "Diet").font(.system(size: 15, weight: .semibold))
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(verbatim: DietFmt.kcalComma(abs(left)))
                                    .font(.system(size: 24, weight: .bold))
                                    .monospacedDigit()
                                Text(verbatim: left >= 0 ? (zh ? "kcal 还能吃" : "kcal left") : (zh ? "kcal 吃多了" : "kcal over"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dietHomeTile")

                Button {
                    Haptic.tap()
                    onAdd()
                } label: {
                    Text(verbatim: zh ? "记一餐" : "Log Meal")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("bodyLogMealButton")
            }
        }
    }
}

/// 喝水：整张卡或加号都能记
private struct WaterTile: View {
    let ml: Double
    let onAdd: () -> Void

    var body: some View {
        let goal = HabitStore.waterGoalML
        Button {
            Haptic.tap()
            onAdd()
        } label: {
            HomeChip(
                title: AppLang.isChinese ? "喝水" : "Water",
                icon: "drop.fill",
                tint: HomeChipColor.sleep,
                trailingAccessory: AnyView(PlusBadge())
            ) {
                HomeChipValue(Health.formatIntWithCommas(Int(ml.rounded())), unit: "/ \(Int(goal)) ml")
                Spacer(minLength: 0)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(HomeChipColor.sleep)
                            .frame(width: g.size.width * min(1, ml / goal))
                    }
                }
                .frame(height: 5)
            }
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("waterHomeTile")
    }
}

private struct PlusBadge: View {
    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.primary)
            .frame(width: 28, height: 28)
            .background(Circle().fill(HomeChipColor.surface))
            .padding(.vertical, -4)
    }
}

/// 体检：上次几项不正常
private struct LabTile: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let zh = AppLang.isChinese
        let last = store.labReports.max { $0.date < $1.date }
        HomeChip(title: zh ? "体检" : "Checkup", icon: "doc.text.fill", tint: HomeChipColor.record) {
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
