import SwiftUI

// 底部页面：训练 / 身体 / 动作库 / 进步，头像在各页右上角（iOS 26 以上是液态玻璃底栏，往下滑会自动收起）
struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var colorScheme
    @State private var tab: Int = RootView.initialTab()
    @State private var demoLog: Workout? = nil
    @State private var demoFocus: Workout? = nil
    @State private var demoGlobe = false
    @State private var demoResistance = false
    @State private var demoCoach = false
    @State private var demoProfile: MePage? = nil
    @State private var demoSupplementsModal: IdentDemoMode? = nil
    @State private var demoHealthLab: IdentHealthDemoMode? = nil
    @State private var demoSleepDetail = false
    @State private var demoStepsDetail = false
    @State private var demoBodyAge = false
    @State private var demoMusicLog = false
    @State private var demoMusicHub = false
    @State private var demoMusicPlaylistDetail = false
    @State private var demoCardioSetup = false
    @State private var demoCardioCountdown = false
    @State private var demoCardioLive = false
    @State private var demoCardioIsland = false
    @State private var demoTrainIsland = false
    @State private var demoLockMusicRest = false
    @State private var demoLockMusicSet = false
    @State private var demoDietScan = false
    @State private var demoDietLibrary = false
    @State private var demoCycle = false
    @State private var demoLayout = false
    @State private var demoBar = false
    @State private var demoSummary: Workout? = nil
    @State private var demoOpened = false
    @State private var wasInBackground = false

    // 每个页面固定一个 tag，关掉的页面（赛事 / 热门）直接不放进底栏
    enum Tag { static let home = 0, races = 1, hot = 2, progress = 3, body = 4, library = 5 }

    private static func initialTab() -> Int {
        guard let screen = DemoMode.screen else { return Tag.home }
        switch screen {
        case "races": return FeatureFlags.racesTab ? Tag.races : Tag.home
        case "progress", "me-calendar": return Tag.progress
        case "body", "body-band", "body-weight", "body-water", "body-edit", "body-scroll", "diet-flow", "home-scroll", "home-chips", "home-datawall-color", "home-sleep-steps", "sleep-steps-flow", "home-habits", "home-pr3-habits":
            return Tag.body
        case "exlib", "exlib-detail", "exlib-new", "exlib-own", "exlib-mine", "exlib-replace": return Tag.library
        default: return Tag.home
        }
    }

    var body: some View {
        let tv = TabView(selection: $tab) {
            TabPage { HomeView(onSelectProgressTab: { tab = Tag.progress }) }.equatable()
                .tint(Theme.accent)
                .tabItem { Label { Text(verbatim: AppLang.isChinese ? "训练" : "Train") } icon: { Image(systemName: "figure.strengthtraining.traditional") } }.tag(Tag.home)
            if FeatureFlags.racesTab {
                TabPage { RacesView() }.equatable()
                    .tint(Theme.accent)
                    .tabItem { Label("Races", systemImage: "trophy.fill") }.tag(Tag.races)
            }
            if FeatureFlags.hotTab {
                TabPage { DouyinRankPage() }.equatable()
                    .tint(Theme.accent)
                    .tabItem { Label("Trending", systemImage: "flame.fill") }.tag(Tag.hot)
            }
            TabPage { BodyPage() }.equatable()
                .tint(Theme.accent)
                .tabItem { Label { Text(verbatim: AppLang.isChinese ? "身体" : "Body") } icon: { Image(systemName: "heart.fill") } }.tag(Tag.body)
            TabPage { ExerciseLibView(standalone: true) }.equatable()
                .tint(Theme.accent)
                .tabItem { Label { Text(verbatim: AppLang.isChinese ? "动作库" : "Exercises") } icon: { Image(systemName: "square.grid.2x2.fill") } }.tag(Tag.library)
            TabPage { ProgressPage() }.equatable()
                .tint(Theme.accent)
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(Tag.progress)
        }
        .tint(FeatureFlags.newPalette ? Theme.tabSelectedFill(colorScheme) : Theme.accent)
        .onAppear {
            Self.applyLegacyTabBarCapsuleStyleIfNeeded(dark: colorScheme == .dark)
        }
        .task {
            // 开屏动画结束后再做（AppDelegate 启动时已做过一次，这里是兜底）
            await LaunchGate.shared.waitUntilSplashDone()
            if FeatureFlags.cardioWatch {
                CardioController.shared.installMirroringHandler()
            }
            CardioController.shared.cleanupOrphanWorkoutSessionIfNeeded()
        }
        .onChange(of: colorScheme) { _, next in
            Self.applyLegacyTabBarCapsuleStyleIfNeeded(dark: next == .dark)
        }
        .onReceive(Health.shared.$connected) { connected in
            // 连上 Apple 健康后首页「身体数据」自动加一次睡眠小卡（放在根视图，不在首页渲染路径里改数据）
            guard !DemoMode.active else { return }
            store.autoAddSleepTileIfNeeded(healthConnected: connected)
        }
        .sensoryFeedback(.selection, trigger: tab)
        .onChange(of: tab) { _, t in logTab(t) }
        .onChange(of: phase) { _, p in
            logPhase(p)
            if p == .background {
                wasInBackground = true
                HeartLive.shared.handleAppDidEnterBackground()
            } else if p == .active {
                HeartLive.shared.handleAppDidBecomeActive()
            }
            if p != .active {
                store.flushSaves()
            }
        }
        .onAppear { openDemoOverlayIfNeeded() }
        .sheet(item: $demoLog) { w in EntryView(workout: w) }
        .fullScreenCover(item: $demoFocus) { w in EntryView(workout: w) }
        .fullScreenCover(isPresented: $demoGlobe) { GlobeScreen() }
        .sheet(isPresented: $demoResistance) {
            ResistanceCurveFlow(
                names: store.allExerciseNames,
                demoResult: DemoData.sampleResistanceResult(),
                demoMachineName: DataVocab.exercise("挂片上斜推胸")
            )
        }
        .sheet(item: $demoProfile) { p in MeView(startPage: p == .root ? nil : p) }
        .sheet(isPresented: $demoCoach) {
            CoachView()
        }
        .fullScreenCover(item: $demoSupplementsModal) { item in
            NavigationStack {
                SupplementsCabinetView(initialDemoModal: item.modal)
            }
        }
        .fullScreenCover(item: $demoHealthLab) { item in
            NavigationStack {
                HealthLabRootView(initialTab: item.tab, initialModal: item.modal)
            }
        }
        .fullScreenCover(isPresented: $demoSleepDetail) {
            NavigationStack {
                SleepDetailView()
            }
        }
        .fullScreenCover(isPresented: $demoStepsDetail) {
            NavigationStack {
                StepsDetailView()
            }
        }
        .fullScreenCover(isPresented: $demoBodyAge) {
            NavigationStack {
                BodyAgeDetailView(report: BodyAgeEngine.demoReport())
            }
        }
        .fullScreenCover(isPresented: $demoMusicLog) {
            WorkoutMusicDetailSheet(
                session: WorkoutMusicStore.demoSession(workoutID: "demo-music-log"),
                workoutSubtitle: AppLang.isChinese ? "今天 · 71 分钟 · 8 组 · 3,240 kg" : "Today · 71m · 8 sets · 3,240 kg"
            )
        }
        .fullScreenCover(isPresented: $demoMusicHub) {
            NavigationStack {
                MusicPlaylistsView()
            }
        }
        .fullScreenCover(isPresented: $demoMusicPlaylistDetail) {
            NavigationStack {
                MusicPlaylistDetailView(
                    playlist: TrainingMusicPlayer.shared.playlists.first
                        ?? TrainingPlaylist(
                            id: 101,
                            name: AppLang.isChinese ? "冲 PR" : "PR Boost",
                            trackCount: 18,
                            durationSeconds: 58 * 60
                        )
                )
            }
        }
        .fullScreenCover(isPresented: $demoCardioSetup) {
            CardioWorkoutListView()
        }
        .fullScreenCover(isPresented: $demoCardioCountdown) {
            CardioWorkoutListView(demoCountdown: true)
        }
        .fullScreenCover(isPresented: $demoCardioLive) {
            CardioLiveView()
        }
        .fullScreenCover(isPresented: $demoCardioIsland) {
            LiveActivityShowcaseView(kind: .cardio)
        }
        .fullScreenCover(isPresented: $demoTrainIsland) {
            LiveActivityShowcaseView(kind: .rest)
        }
        .fullScreenCover(isPresented: $demoLockMusicRest) {
            LiveActivityShowcaseView(kind: .lockMusicRest)
        }
        .fullScreenCover(isPresented: $demoLockMusicSet) {
            LiveActivityShowcaseView(kind: .lockMusicSet)
        }
        .sheet(isPresented: $demoDietScan) {
            DietScanResultSheet(
                payload: DietDemoSupport.sampleScanPayload(),
                onRetake: { demoDietScan = false },
                onSave: { food, grams, meal, saveToLibrary in
                    if saveToLibrary { store.upsertFood(food) }
                    store.addMealEntry(
                        MealEntry(
                            day: Day.today,
                            meal: meal,
                            name: food.name,
                            grams: grams,
                            total: food.per.scaled(grams: grams),
                            foodId: saveToLibrary ? food.id : nil,
                            source: food.source,
                            createdAt: Date()
                        )
                    )
                    Haptic.success()
                }
            )
            .presentationDetents([.large])
        }
        .fullScreenCover(isPresented: $demoDietLibrary) {
            NavigationStack {
                DietView(initialTab: DemoMode.screen?.hasPrefix("diet-v4-") == true ? 0 : 1)
            }
        }
        .sheet(isPresented: $demoCycle) {
            CycleEditor()
        }
        .fullScreenCover(item: $demoSummary) { w in
            WorkoutSummaryView(
                summary: HomeView.summaryForWorkout(w, history: store.workouts),
                mood: .constant(w.mood), note: .constant(w.note), readOnly: true,
                onBack: { demoSummary = nil }, onConfirm: { demoSummary = nil }
            )
        }
        .fullScreenCover(isPresented: $demoBar) {
            BarSetResultView(exercise: "深蹲", setLabel: "3", weightText: "132.5 kg", bar: DemoData.barSet, previous: DemoData.barSet) { demoBar = false }
        }
        .sheet(isPresented: $demoLayout) {
            HomeLayoutEditor()
        }
        // 每次打开/回到 App 都拉一下最新比赛清单与 Apple 健康步数/睡眠（从后台回来时强制刷新）
        .task(id: phase) {
            if phase == .active {
                // 冷启动时等开屏动画结束再联网 / 读 HealthKit，避免和 X 放大动画抢主线程
                await LaunchGate.shared.waitUntilSplashDone()
                let fromBg = wasInBackground
                wasInBackground = false
                if FeatureFlags.racesTab {
                    await RaceFeed.shared.refresh(follow: store.follow, force: fromBg)
                }
                await Health.shared.loadToday(force: fromBg)
                // 进步页花瓣统计在后台先算好，第一次点「进步」就不用在主线程现算（以前首次进入会卡一下）
                await PetalCache.shared.refresh(workouts: store.workouts, rev: store.rev)
            }
        }
        if #available(iOS 26.0, *) {
            tv.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            tv
        }
    }

    private func openDemoOverlayIfNeeded() {
        guard DemoMode.active, !demoOpened, let screen = DemoMode.screen else { return }
        demoOpened = true
        switch screen {
        case "focus":
            demoFocus = DemoData.tableLogWorkout()
        case "focus-mine":
            demoFocus = DemoData.focusMineWorkout()
        case "focus-ink":
            demoFocus = DemoData.focusInkWorkout()
        case "summary-ink":
            demoSummary = DemoData.focusInkWorkout()
        case "bar-result":
            demoBar = true
        case "focus-rest":
            demoFocus = DemoData.tableLogWorkout()
            // 记录页打开后再开始休息，圆环停在 1:28 左右
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                RestTimer.shared.seedDemo(
                    remaining: 88, preset: 180, exercise: "深蹲", setIndex: 2, setTotal: 4,
                    nextWeight: "130 kg", nextReps: 6, nextSetLabel: "3", nextIndex: 3, nextTotal: 4
                )
            }
        case "log":
            RestTimer.shared.seedDemo(
                remaining: 72,
                preset: 90,
                exercise: "深蹲",
                setIndex: 3,
                setTotal: 4,
                nextWeight: "130 kg",
                nextReps: 6,
                nextSetLabel: "3",
                nextIndex: 3,
                nextTotal: 4
            )
            demoLog = DemoData.tableLogWorkout()
        case "ex-unit-log":
            RestTimer.shared.seedDemo(remaining: 84, preset: 120)
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "log-autorest":
            RestTimer.shared.seedDemo(
                remaining: 88,
                preset: 90,
                exercise: "卧推",
                setIndex: 2,
                setTotal: 4,
                nextWeight: "97.5 kg",
                nextReps: 8,
                nextSetLabel: "3",
                nextIndex: 3,
                nextTotal: 4
            )
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "log-pr1-switch":
            RestTimer.shared.seedDemo(
                remaining: 65,
                preset: 90,
                exercise: "深蹲",
                setIndex: 4,
                setTotal: 4,
                nextWeight: "97.5 kg",
                nextReps: 8,
                nextExercise: "罗马尼亚硬拉",
                nextSetLabel: "1",
                nextIndex: 1,
                nextTotal: 3
            )
            demoLog = DemoData.pr1SwitchExerciseWorkout()
        case "log-pr1-alldone":
            RestTimer.shared.seedDemo(
                remaining: 54,
                preset: 90,
                exercise: "上斜卧推",
                setIndex: 2,
                setTotal: 2,
                allSetsDone: true
            )
            demoLog = DemoData.pr1AllDoneWorkout()
        case "log-pr1-swipe-undo":
            RestTimer.shared.seedDemo(
                remaining: 65,
                preset: 90,
                exercise: "深蹲",
                setIndex: 2,
                setTotal: 4,
                nextWeight: "130 kg",
                nextReps: 6,
                nextSetLabel: "3",
                nextIndex: 3,
                nextTotal: 4
            )
            demoLog = DemoData.pr1SwipeUndoWorkout()
        case "log-pr1-plate":
            store.plateCfg["坐姿推胸"] = PlateCfg(pegs: 2, kg: 20, base: 10)
            RestTimer.shared.seedDemo(
                remaining: 75,
                preset: 90,
                exercise: "坐姿推胸",
                setIndex: 1,
                setTotal: 2,
                nextWeight: "70 kg",
                nextReps: 8,
                nextSetLabel: "2",
                nextIndex: 2,
                nextTotal: 2
            )
            demoLog = DemoData.pr1PlateWorkout()
        case "log-pr2-timed":
            RestTimer.shared.stop()
            demoLog = DemoData.pr2TimedWorkout()
        case "log-pr2-summary":
            RestTimer.shared.stop()
            demoLog = DemoData.pr2SummaryWorkout()
        case "log-machine-recognize", "log-machine-saved":
            RestTimer.shared.stop()
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "log-empty", "log-pr4-picker", "log-pr4-picker-selected":
            var w = Workout()
            w.id = (screen == "log-pr4-picker" || screen == "log-pr4-picker-selected") ? "demo-pr4-picker" : "demo-empty-log"
            w.date = DemoMode.fixedToday
            w.parts = ["胸"]
            w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
            if screen == "log-pr4-picker" || screen == "log-pr4-picker-selected" {
                w.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "90", r: "8")])]
            }
            demoLog = w
        case "me": demoProfile = .root
        case "me-rest": demoProfile = .training
        case "me-unit", "ex-unit-me": demoProfile = .look
        case "privacy": demoProfile = .help
        case "globe":
            demoGlobe = true
        case "resistance":
            demoResistance = true
        case "coach":
            if FeatureFlags.coachChat {
                DemoData.seedCoachDemoChat()
                demoCoach = true
            }
        case "supplements":
            demoSupplementsModal = IdentDemoMode(modal: nil)
        case "diet-v4-supplement":
            demoSupplementsModal = IdentDemoMode(modal: "dietToast")
        case "supplement-scan":
            demoSupplementsModal = IdentDemoMode(modal: "scan")
        case "supplement-dose":
            demoSupplementsModal = IdentDemoMode(modal: "dose")
        case "health-overview":
            demoHealthLab = IdentHealthDemoMode(tab: 0, modal: nil)
        case "health-indicators":
            demoHealthLab = IdentHealthDemoMode(tab: 1, modal: nil)
        case "health-precheck":
            demoHealthLab = IdentHealthDemoMode(tab: 0, modal: "precheck")
        case "health-phenoage":
            demoHealthLab = IdentHealthDemoMode(tab: 0, modal: "phenoage")
        case "sleep-detail":
            demoSleepDetail = true
        case "steps-detail":
            demoStepsDetail = true
        case "body-age":
            demoBodyAge = true
        case "music-log":
            TrainingMusicPlayer.shared.seedDemoIfNeeded()
            demoMusicLog = true
        case "music-hub":
            TrainingMusicPlayer.shared.seedDemoIfNeeded()
            demoMusicHub = true
        case "music-playlist-detail":
            TrainingMusicPlayer.shared.seedDemoIfNeeded()
            demoMusicPlaylistDetail = true
        case "cardio-setup":
            CardioController.shared.isWatchConnected = true
            CardioController.shared.setCardioMode(.goal)
            CardioController.shared.setGoal(30, for: .outdoorRun)
            demoCardioSetup = true
        case "cardio-countdown":
            CardioController.shared.isWatchConnected = true
            demoCardioCountdown = true
        case "cardio-live":
            CardioController.shared.seedDemoLiveMetrics()
            demoCardioLive = true
        case "cardio-live-interval":
            CardioController.shared.seedDemoLiveMetrics(
                mode: .intervals,
                goalMinutes: 18,
                elapsedSeconds: 6 * 60 + 22.4,
                bpm: 158,
                distanceMeters: 1280,
                kcal: 84,
                intervalConfig: CardioIntervalConfig(fastMinutes: 1, slowMinutes: 2, rounds: 6)
            )
            demoCardioLive = true
        case "cardio-island":
            demoCardioIsland = true
        case "train-island":
            demoTrainIsland = true
        case "lock-music-rest":
            demoLockMusicRest = true
        case "lock-music-set":
            demoLockMusicSet = true
        case "diet-scan":
            if FeatureFlags.diet {
                demoDietScan = true
            }
        case "diet-search", "diet-barcode", "diet-photo", "diet-photo-filled", "diet-goal",
             "diet-library", "diet-v4-today", "diet-v4-add", "diet-v4-portion", "diet-v4-goal":
            if FeatureFlags.diet {
                demoDietLibrary = true
            }
        case "tpl-plan":
            demoCycle = true
        case "home-layout":
            demoLayout = true
        default:
            break
        }
    }
    private func logTab(_ t: Int) {
        let names = ["Home", "Races", "Trending", "Progress", "Body", "Library"]
        BugLog.add("Tab " + names[max(0, min(t, names.count - 1))])
    }
    private func logPhase(_ p: ScenePhase) {
        let s: String
        switch p {
        case .active: s = "App active"
        case .background: s = "App background"
        default: s = "App inactive"
        }
        BugLog.add(s)
    }

    /// iOS 17–25 下把底栏选中项做成白天纯黑实心胶囊/夜间纯白实心胶囊；iOS 26+ 保留原生液态玻璃可拖动底栏
    private static func applyLegacyTabBarCapsuleStyleIfNeeded(dark: Bool) {
        guard FeatureFlags.newPalette else { return }
        if #available(iOS 26.0, *) { return }
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        let selectedInk: UIColor = dark ? .black : .white
        let normalInk: UIColor = dark ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.42, alpha: 1)
        let layouts = [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance]
        for layout in layouts {
            layout.selected.iconColor = selectedInk
            layout.selected.titleTextAttributes = [.foregroundColor: selectedInk]
            layout.normal.iconColor = normalInk
            layout.normal.titleTextAttributes = [.foregroundColor: normalInk]
        }
        let pillColor: UIColor = dark ? .white : .black
        let pillSize = CGSize(width: 78, height: 44)
        let renderer = UIGraphicsImageRenderer(size: pillSize)
        let pill = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: pillSize).insetBy(dx: 3, dy: 2)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2)
            pillColor.setFill()
            path.fill()
        }
        appearance.selectionIndicatorImage = pill
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}

struct IdentDemoMode: Identifiable {
    let id = UUID()
    let modal: String?
}

struct IdentHealthDemoMode: Identifiable {
    let id = UUID()
    let tab: Int
    let modal: String?
}


/// 底栏切页时 RootView 的 body 会因为 `tab` 变化重新计算；页面带闭包参数（如 HomeView 的 onSelectProgressTab）
/// SwiftUI 无法判断是否相等，会把 5 个页面的 body 全部重算一遍。包一层「永远相等」的容器，
/// 页面只在自己的 @State / @ObservedObject 变化时更新，切 Tab 不再整页重算。
struct TabPage<Content: View>: View, Equatable {
    let content: () -> Content
    init(@ViewBuilder _ content: @escaping () -> Content) { self.content = content }
    static func == (lhs: TabPage, rhs: TabPage) -> Bool { true }
    var body: some View { content() }
}
