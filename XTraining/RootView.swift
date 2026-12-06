import SwiftUI

// 底部页面：首页 / 赛事 / (热门) / 进步 / 我（iOS 26 以上是液态玻璃底栏，往下滑会自动收起）
struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var tab: Int = RootView.initialTab()
    @State private var demoLog: Workout? = nil
    @State private var demoGlobe = false
    @State private var demoResistance = false
    @State private var demoOpened = false

    private static func initialTab() -> Int {
        guard let screen = DemoMode.screen else { return 0 }
        let progressTag = FeatureFlags.hotTab ? 3 : 2
        let meTag = FeatureFlags.hotTab ? 4 : 3
        switch screen {
        case "races": return 1
        case "progress": return progressTag
        case "me", "privacy": return meTag
        default: return 0
        }
    }

    var body: some View {
        let tv = TabView(selection: $tab) {
            if FeatureFlags.hotTab {
                HomeView()
                    .tabItem { Label("首页", systemImage: "house.fill") }.tag(0)
                RacesView()
                    .tabItem { Label("赛事", systemImage: "trophy.fill") }.tag(1)
                DouyinRankPage()
                    .tabItem { Label("热门", systemImage: "flame.fill") }.tag(2)
                ProgressPage()
                    .tabItem { Label("进步", systemImage: "chart.line.uptrend.xyaxis") }.tag(3)
                MeView()
                    .tabItem { Label("我", systemImage: "person.crop.circle") }.tag(4)
            } else {
                HomeView()
                    .tabItem { Label("首页", systemImage: "house.fill") }.tag(0)
                RacesView()
                    .tabItem { Label("赛事", systemImage: "trophy.fill") }.tag(1)
                ProgressPage()
                    .tabItem { Label("进步", systemImage: "chart.line.uptrend.xyaxis") }.tag(2)
                MeView()
                    .tabItem { Label("我", systemImage: "person.crop.circle") }.tag(3)
            }
        }
        .sensoryFeedback(.selection, trigger: tab)
        .onChange(of: tab) { _, t in logTab(t) }
        .onChange(of: phase) { _, p in logPhase(p) }
        .onAppear { openDemoOverlayIfNeeded() }
        .sheet(item: $demoLog) { w in EntryView(workout: w) }
        .fullScreenCover(isPresented: $demoGlobe) { GlobeScreen() }
        .sheet(isPresented: $demoResistance) {
            ResistanceCurveFlow(
                names: store.allExerciseNames,
                demoResult: DemoData.sampleResistanceResult(),
                demoMachineName: "挂片上斜推胸"
            )
        }
        // 每次打开/回到 App 都拉一下最新比赛清单
        .task(id: phase) {
            if phase == .active { await RaceFeed.shared.refresh(follow: store.follow) }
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
        case "log":
            demoLog = DemoData.activeLogWorkout(from: store.workouts)
        case "globe":
            demoGlobe = true
        case "resistance":
            demoResistance = true
        default:
            break
        }
    }
    private func logTab(_ t: Int) {
        let names: [String] = FeatureFlags.hotTab ? ["首页", "赛事", "热门", "进步", "我"] : ["首页", "赛事", "进步", "我"]
        BugLog.add("页面 " + names[max(0, min(t, names.count - 1))])
    }
    private func logPhase(_ p: ScenePhase) {
        let s: String
        switch p {
        case .active: s = "回到 App"
        case .background: s = "切到后台"
        default: s = "App 不在前台"
        }
        BugLog.add(s)
    }
}
