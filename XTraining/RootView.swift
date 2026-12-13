import SwiftUI

// 底部页面：首页 / 赛事 / (热门) / 进步 / 我（iOS 26 以上是液态玻璃底栏，往下滑会自动收起）
struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var privacyConsent = PrivacyConsentStore.shared
    @State private var tab: Int = RootView.initialTab()
    @State private var demoLog: Workout? = nil
    @State private var demoGlobe = false
    @State private var demoResistance = false
    @State private var demoCoach = false
    @State private var demoSupplementsModal: IdentDemoMode? = nil
    @State private var demoHealthLab: IdentHealthDemoMode? = nil
    @State private var demoSleepDetail = false
    @State private var demoStepsDetail = false
    @State private var demoDietScan = false
    @State private var demoDietLibrary = false
    @State private var demoOpened = false
    @State private var wasInBackground = false

    private static var showRacesTab: Bool { FeatureFlags.races }
    private static var progressTag: Int { (showRacesTab ? 1 : 0) + (FeatureFlags.hotTab ? 1 : 0) + 1 }
    private static var meTag: Int { progressTag + 1 }

    private static func initialTab() -> Int {
        guard let screen = DemoMode.screen else { return 0 }
        switch screen {
        case "races": return showRacesTab ? 1 : 0
        case "progress": return progressTag
        case "me", "privacy", "me-unit", "ex-unit-me", "me-calendar", "me-rest", "china-me", "china-me-bottom": return meTag
        default: return 0
        }
    }

    var body: some View {
        let showRaces = Self.showRacesTab
        let pTag = Self.progressTag
        let mTag = Self.meTag
        let tv = TabView(selection: $tab) {
            HomeView(onSelectProgressTab: { tab = pTag })
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            if showRaces {
                RacesView()
                    .tabItem { Label("Races", systemImage: "trophy.fill") }.tag(1)
            }
            if FeatureFlags.hotTab {
                DouyinRankPage()
                    .tabItem { Label("Trending", systemImage: "flame.fill") }.tag(showRaces ? 2 : 1)
            }
            ProgressPage()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(pTag)
            MeView()
                .tabItem { Label("Me", systemImage: "person.crop.circle") }.tag(mTag)
        }
        .sensoryFeedback(.selection, trigger: tab)
        .onChange(of: tab) { _, t in logTab(t) }
        .onChange(of: phase) { _, p in
            logPhase(p)
            if p == .background {
                wasInBackground = true
            }
            if p != .active {
                store.flushSaves()
            }
        }
        .onAppear { openDemoOverlayIfNeeded() }
        .sheet(item: $demoLog) { w in EntryView(workout: w) }
        .fullScreenCover(isPresented: $demoGlobe) { GlobeScreen() }
        .sheet(isPresented: $demoResistance) {
            ResistanceCurveFlow(
                names: store.allExerciseNames,
                demoResult: DemoData.sampleResistanceResult(),
                demoMachineName: DataVocab.exercise("挂片上斜推胸")
            )
        }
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
        // 每次打开/回到 App 都拉一下最新比赛清单与 Apple 健康步数/睡眠（从后台回来时强制刷新；未同意隐私政策前不发任何请求）
        .task(id: "\(phase)-\(privacyConsent.isGranted)") {
            if phase == .active, PrivacyConsent.granted {
                let fromBg = wasInBackground
                wasInBackground = false
                if FeatureFlags.races && Net.allowed {
                    await RaceFeed.shared.refresh(follow: store.follow)
                }
                await Health.shared.loadToday(force: fromBg)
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
        case "log", "ex-unit-log":
            RestTimer.shared.seedDemo(remaining: 84, preset: 120)
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "log-autorest":
            RestTimer.shared.seedDemo(remaining: 88, preset: 90, exercise: "卧推")
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "log-machine-recognize", "log-machine-saved":
            RestTimer.shared.stop()
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "log-empty":
            var w = Workout()
            w.id = "demo-empty-log"
            w.date = DemoMode.fixedToday
            w.parts = ["胸"]
            w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
            demoLog = w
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
        case "diet-scan":
            if FeatureFlags.diet {
                demoDietScan = true
            }
        case "diet-search", "diet-barcode", "diet-photo", "diet-photo-filled", "diet-goal",
             "diet-v4-today", "diet-v4-add", "diet-v4-portion", "diet-v4-goal":
            if FeatureFlags.diet {
                demoDietLibrary = true
            }
        default:
            break
        }
    }
    private func logTab(_ t: Int) {
        var names: [String] = ["Home"]
        if Self.showRacesTab { names.append("Races") }
        if FeatureFlags.hotTab { names.append("Trending") }
        names.append(contentsOf: ["Progress", "Me"])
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
