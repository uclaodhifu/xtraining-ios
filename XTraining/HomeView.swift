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

private struct HomeScrollTopKey: PreferenceKey {
    static var defaultValue: CGFloat = 100
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var colorScheme
    var onSelectProgressTab: (() -> Void)? = nil

    @AppStorage("brandTitle") private var brandTitle = ""
    @State private var editTitle = false
    @State private var celebrate = false
    @State private var picked: [String]? = nil
    @State private var editing: Workout? = nil
    @State private var hasDraft = EntryDraft.load() != nil
    @State private var showPlanPicker = false
    @State private var showCycle = false
    @State private var showPrep = false
    @State private var showGlobe = false
    @ObservedObject private var prep = PrepStore.shared
    @ObservedObject private var gs = GymStore.shared
    @State private var showWeight = false
    @State private var isScrolled = false

    private var cycleOn: Bool { store.cycle.on && !store.cycle.start.isEmpty }
    private var cycleIndex: Int { store.cycle.index() }
    private var cycleStep: [String] { cycleOn && cycleIndex < store.cycle.steps.count ? store.cycle.steps[cycleIndex] : [] }
    private var chosen: Binding<[String]> {
        Binding(get: { picked ?? (cycleOn ? cycleStep : defaultSuggestedParts) }, set: { picked = $0 })
    }

    private var defaultSuggestedParts: [String] {
        let todaysParts = Array(Set(store.todays.flatMap(\.parts)))
        if !todaysParts.isEmpty {
            return Parts.all.filter { todaysParts.contains($0) }
        }
        let rest = Parts.strength.map { p in (p, store.lastTrained(p).map { Day.between($0, Day.today) } ?? 99) }
        if let top = rest.max(by: { $0.1 < $1.1 }), !store.workouts.isEmpty {
            return [top.0]
        }
        return []
    }

    var body: some View {
        NavigationStack {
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
            .overlay { if celebrate && !Motion.reduce { Confetti() } }
            .sheet(isPresented: $editTitle) { TitleEditor() }
            .sheet(item: $editing, onDismiss: { hasDraft = EntryDraft.load() != nil }) { w in EntryView(workout: w) }
            .sheet(isPresented: $showPlanPicker) {
                HomePlanSheet(
                    chosen: chosen,
                    cycleOn: cycleOn,
                    onOpenCycle: { showPlanPicker = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { showCycle = true } },
                    onOpenPrep: { showPlanPicker = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { showPrep = true } },
                    onFinishToday: {
                        showPlanPicker = false
                        Haptic.success()
                        withAnimation(.spring) { store.setDone(true) }
                        if !DemoMode.active {
                            SupplementNotifier.notifyPostWorkoutIfNeeded(store: store)
                        }
                        celebrate = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { celebrate = false }
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showCycle) { CycleEditor() }
            .sheet(isPresented: $showPrep) { PrepView() }
            .sheet(isPresented: $showWeight) { WeightView() }
            .fullScreenCover(isPresented: $showGlobe) { GlobeScreen() }
            .task { await gs.refresh() }
        }
    }

    @ViewBuilder
    private func homeScrollView(proxy: ScrollViewProxy, safeTop: CGFloat) -> some View {
        let scroll = ScrollView {
            VStack(spacing: 20) {
                header
                    .id("homeTop")
                    .background(
                        GeometryReader { g in
                            Color.clear.preference(
                                key: HomeScrollTopKey.self,
                                value: g.frame(in: .global).minY
                            )
                        }
                    )
                heroCard
                if !store.todays.isEmpty {
                    TodayTrainingCard { w in editing = w }
                }
                if FeatureFlags.coachChat {
                    CoachHomeCard()
                }
                RaceAlert()
                DataWall(
                    onWeight: { showWeight = true },
                    onProgress: onSelectProgressTab,
                    initialShowEditor: DemoMode.screen == "datawall-edit"
                )
                .id("bodyStatsSection")
                GlobeHomeCard()
                HomeLog { w in editing = w }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .onPreferenceChange(HomeScrollTopKey.self) { minY in
            let next = minY < safeTop - 4
            if next != isScrolled {
                withAnimation(.easeOut(duration: 0.16)) {
                    isScrolled = next
                }
            }
        }
        .onAppear {
            hasDraft = EntryDraft.load() != nil
            if DemoMode.screen == "home-scroll" || DemoMode.screen == "datawall-edit" {
                isScrolled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                    proxy.scrollTo("bodyStatsSection", anchor: .top)
                }
            }
        }
        if #available(iOS 26.0, *) {
            scroll.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            scroll
        }
    }

    // MARK: - 顶部：左 XTRAINING 字标，右 好友头像组（玻璃胶囊）+ 玻璃圆形「＋」
    private var header: some View {
        HStack(spacing: 10) {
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

            friendAvatarsCapsule

            GlassCircleButton(systemName: "plus", size: 40, iconSize: 17, weight: .semibold) {
                Haptic.tap(.medium)
                editing = newWorkout(chosen.wrappedValue)
            }
            .accessibilityLabel("Log Workout")
        }
        .padding(.top, 6)
    }

    private var recentCheckinInitials: [(text: String, fill: Color)] {
        let people = (gs.world?.gyms ?? [])
            .flatMap(\.recent)
            .filter { !gs.isBlocked($0.uid) && !$0.nick.trimmingCharacters(in: .whitespaces).isEmpty }
        var seen = Set<String>()
        var out: [(String, Color)] = []
        let palette: [Color] = [Color(hex: 0x6E6E77), Color(hex: 0x6366F1), Color(hex: 0x3A3A40)]
        for p in people {
            guard seen.insert(p.uid).inserted else { continue }
            let ch = String(p.nick.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
            out.append((ch, palette[out.count % palette.count]))
            if out.count == 2 { break }
        }
        if out.isEmpty {
            let myInitial = String((store.nickname.isEmpty ? "X" : store.nickname).prefix(1)).uppercased()
            out = [(myInitial, Color(hex: 0x6E6E77))]
        }
        return out
    }

    private var friendAvatarsCapsule: some View {
        let badges = recentCheckinInitials
        return GlassCapsuleButton(height: 40, horizontalPadding: 8) {
            Haptic.tap()
            showGlobe = true
        } label: {
            HStack(spacing: -6) {
                ForEach(Array(badges.enumerated()), id: \.offset) { idx, b in
                    ZStack {
                        Circle()
                            .fill(b.fill)
                        Text(verbatim: b.text)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 1))
                    .zIndex(Double(badges.count - idx))
                }
            }
        }
        .accessibilityLabel("Gym Globe")
    }

    // MARK: - 渐变 X 品牌大卡（内嵌「继续/开始训练」白色胶囊按钮 + 底部圆角 22 玻璃统计条）
    private var heroCard: some View {
        let ws = store.todays
        let exCount = ws.reduce(0) { $0 + $1.exercises.count }
        let setCount = ws.reduce(0) { $0 + $1.setCount }
        let streakCount = store.streak

        return VStack(alignment: .leading, spacing: 16) {
            Button {
                Haptic.tap()
                showPlanPicker = true
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(heroTag)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.top, 20)

            heroStartButton
                .padding(.horizontal, 20)

            // 内嵌在大卡底部 8pt 处的圆角 22 液态玻璃条
            Button {
                Haptic.tap()
                showPlanPicker = true
            } label: {
                HStack(spacing: 0) {
                    heroStatItem(value: "\(exCount)", label: String(localized: "Exercises"))
                    heroStatItem(value: "\(setCount)", label: String(localized: "Sets"))
                    heroStatItem(value: "\(streakCount)", label: String(localized: "Day Streak"))
                }
                .padding(.vertical, 14)
                .background {
                    let barShape = RoundedRectangle(cornerRadius: 22, style: .continuous)
                    barShape
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay(
                            barShape.strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.26), .white.opacity(0.08)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.5
                            )
                        )
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Color(hex: 0x121216)
                BrandXGraphic()
                    .fill(Theme.heroXGradient)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                Haptic.tap()
                showPlanPicker = true
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
    }

    private var heroStartButton: some View {
        let trained = !store.todays.isEmpty
        let isRestOnly = store.restDays.contains(Day.today) && !trained && picked == nil
        let title: String = {
            if hasDraft || trained {
                return String(localized: "Continue Workout")
            }
            if isRestOnly || chosen.wrappedValue.isEmpty {
                return String(localized: "Start Workout")
            }
            return String(localized: "Start · \(DataVocab.partsJoined(chosen.wrappedValue))")
        }()
        return Button {
            Haptic.tap(.medium)
            if store.restDays.contains(Day.today) && !trained {
                store.setRest(false)
            }
            editing = hasDraft
                ? newWorkout(chosen.wrappedValue)
                : (store.todays.max { $0.createdAt < $1.createdAt } ?? newWorkout(chosen.wrappedValue))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, 20)
            .frame(height: 48)
            .background(Capsule().fill(Color.white))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        }
        .buttonStyle(PressScale())
    }

    private func heroStatItem(value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var heroTag: String {
        let today = Day.today
        if store.restDays.contains(today) && store.todays.isEmpty {
            return String(localized: "Today's Plan")
        }
        if store.doneDays.contains(today) && !store.todays.isEmpty {
            return String(localized: "Workout Done")
        }
        return AppLang.isChinese ? "今天练什么" : String(localized: "Today's Plan")
    }

    private var heroMainTitle: String {
        let today = Day.today
        if store.restDays.contains(today) && store.todays.isEmpty {
            return String(localized: "Rest Day")
        }
        let ws = store.todays
        if !ws.isEmpty {
            let set = Set(ws.flatMap(\.parts))
            let ordered = Parts.all.filter { set.contains($0) }
            if !ordered.isEmpty {
                return DataVocab.partsJoined(ordered, separator: " + ")
            }
        }
        let c = chosen.wrappedValue
        if !c.isEmpty {
            return DataVocab.partsJoined(c, separator: " + ")
        }
        return AppLang.isChinese ? "选个部位开练" : String(localized: "Pick Muscles")
    }

    private func heroSubtitle(todaySets: Int) -> String {
        let today = Day.today
        if store.restDays.contains(today) && store.todays.isEmpty {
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
        if let d = EntryDraft.load(), !store.workouts.contains(where: { $0.id == d.id }) { return d }
        var w = Workout(); w.parts = parts; return w
    }
}

// MARK: - 点击首页大卡弹出的训练部位 / 分化周期 / 备赛 / 休息日快捷面板
struct HomePlanSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var prep = PrepStore.shared
    @Binding var chosen: [String]
    let cycleOn: Bool
    let onOpenCycle: () -> Void
    let onOpenPrep: () -> Void
    let onFinishToday: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Today's Plan")
                                .font(.system(size: 17, weight: .semibold))
                            PartChips(parts: Parts.all, selected: $chosen)
                        }
                    }

                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(spacing: 0) {
                            Button(action: onOpenCycle) {
                                HStack {
                                    Label(cycleOn ? String(localized: "Cycle") : String(localized: "+ Cycle"), systemImage: "repeat")
                                        .font(.system(size: 17))
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .foregroundStyle(.primary)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)

                            GlassDivider().padding(.vertical, 10)

                            Button(action: onOpenPrep) {
                                HStack {
                                    Label(
                                        prep.daysLeft.map { $0 >= 0 ? String(localized: "Prep \($0)d") : String(localized: "Prep") }
                                            ?? (prep.active ? String(localized: "Prep") : String(localized: "+ Prep")),
                                        systemImage: "trophy"
                                    )
                                    .font(.system(size: 17))
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .foregroundStyle(.primary)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)

                            GlassDivider().padding(.vertical, 10)

                            let isRest = store.restDays.contains(Day.today)
                            Button {
                                Haptic.tap()
                                store.setRest(!isRest)
                                dismiss()
                            } label: {
                                HStack {
                                    Label(isRest ? String(localized: "Train Anyway") : String(localized: "Rest Today"), systemImage: "moon.zzz")
                                        .font(.system(size: 17))
                                    Spacer()
                                }
                                .foregroundStyle(.primary)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)

                            if !store.todays.isEmpty && !store.doneDays.contains(Day.today) {
                                GlassDivider().padding(.vertical, 10)
                                Button(action: onFinishToday) {
                                    HStack {
                                        Label("Workout Done", systemImage: "checkmark.circle")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                        Spacer()
                                    }
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(PageBackground(showGlow: false))
            .navigationTitle("Today's Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.foregroundStyle(Theme.accent)
                }
            }
        }
    }
}

// 每个部位多久没练：小圆点 + 文字，自动换行（字号 ≥12）
struct FlowRow: View {
    let items: [(String, String)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(items, id: \.0) { p, t in
                HStack(spacing: 5) {
                    Circle().fill(Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                    Text("\(DataVocab.part(p)) \(t)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }
}

// 按下去弹簧缩放
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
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
