import SwiftUI
import UIKit
import UserNotifications

// iPhone 平时锁竖屏，只有训练日志全屏时转横屏；iPad 随便转
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var lock: UIInterfaceOrientationMask = .portrait
    static weak var sharedStore: Store?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Haptic.prepareAll()
        InputMode.adoptAllInk()
        #if INTERNAL
        HitchMonitor.shared.start()
        #endif
        if FeatureFlags.healthLab {
            SupplementNotifier.registerCategories()
            Task.detached(priority: .utility) {
                _ = SupplementRules.shared
            }
        }
        if FeatureFlags.coachChat {
            CoachNotifier.registerBackgroundTask()
            CoachMemoryStore.shared.migrateInjuryIfNeeded()
        }
        if FeatureFlags.cardioWatch {
            CardioController.shared.installMirroringHandler()
        }
        CardioController.shared.cleanupOrphanWorkoutSessionIfNeeded()
        CustomExerciseStore.sweep()
        Self.installLiveActivityIntentHandlers()
        return true
    }

    @MainActor
    static func installLiveActivityIntentHandlers() {
        LiveActivityActionRouter.onCardioTogglePause = {
            CardioController.shared.togglePause()
        }
        LiveActivityActionRouter.onCardioEnd = {
            if let store = AppDelegate.sharedStore {
                await CardioController.shared.finishAndSave(store: store)
            } else {
                CardioController.shared.discardSession(reason: "live-activity-end")
            }
        }
        LiveActivityActionRouter.onRestAddSeconds = { seconds in
            RestTimer.shared.add(seconds)
        }
        LiveActivityActionRouter.onRestSkip = {
            RestTimer.shared.stop()
        }
        LiveActivityActionRouter.onFinishSet = {
            RestTimer.shared.finishCurrentSetFromLiveActivity()
        }
        LiveActivityActionRouter.onMusicTogglePlay = {
            TrainingMusicPlayer.shared.togglePlay()
        }
        LiveActivityActionRouter.onMusicSkip = { direction in
            TrainingMusicPlayer.shared.skip(direction)
        }
    }
    // App 开着的时候，休息结束也弹横幅、响提示音
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // 休息结束：App 开着时震动/提示音/语音由 RestAlert 自己出，这里只弹横幅，免得响两遍
        let id = notification.request.identifier
        if id == "rest-end" || id == "rest-hr" { return [.banner, .list] }
        return [.banner, .sound, .list]
    }
    // 通知快捷按钮（补剂柜「吃了 / 30 分钟后 / 今天跳过」无需打开界面即可后台记账）
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let actionId = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        await MainActor.run {
            SupplementNotifier.handleNotificationAction(
                actionIdentifier: actionId,
                userInfo: info,
                store: AppDelegate.sharedStore
            )
            if FeatureFlags.coachChat {
                CoachRouteBus.shared.openFromNotification(userInfo: info)
            }
        }
    }
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : AppDelegate.lock
    }
    func applicationWillResignActive(_ application: UIApplication) {
        AppDelegate.sharedStore?.flushSaves()
    }
    func applicationDidEnterBackground(_ application: UIApplication) {
        AppDelegate.sharedStore?.flushSaves()
        HeartLive.shared.handleAppDidEnterBackground()
        if FeatureFlags.coachChat {
            CoachNotifier.handleEnterBackground(store: AppDelegate.sharedStore)
        }
    }
    func applicationWillTerminate(_ application: UIApplication) {
        AppDelegate.sharedStore?.flushSaves()
        HeartLive.shared.stop(reason: "appTerminate")
    }
}

enum Orientation {
    static func set(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        AppDelegate.lock = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
    // 只放开允许的方向，不主动转，跟着手机重力感应转
    static func allow(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        AppDelegate.lock = mask
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?
            .windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

@main
struct XTrainingApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store: Store
    @ObservedObject private var gymStore = GymStore.shared
    @ObservedObject private var coachRoute = CoachRouteBus.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("theme") private var theme = "system"
    @AppStorage("skin") private var skin = "ins"
    @State private var demoCoachV2Screen: String? = nil

    init() {
        let s = Store()
        if DemoMode.active {
            DemoData.seed(store: s)
        }
        AppDelegate.sharedStore = s
        AppDelegate.installLiveActivityIntentHandlers()
        _store = StateObject(wrappedValue: s)
    }

    private var colorScheme: ColorScheme? {
        if let demo = DemoMode.colorSchemeOverride { return demo }
        return theme == "light" ? .light : theme == "dark" ? .dark : nil
    }

    var body: some Scene {
        WindowGroup {
            SplashHost()
                .environmentObject(store)
                .task {
                    if !DemoMode.active {
                        await LaunchGate.shared.waitUntilSplashDone()
                        CloudSync.shared.start(store)
                        if FeatureFlags.coachChat {
                            let snap = await CoachSnapshot.collect(store: store, current: nil)
                            _ = CoachThreadStore.shared.ensureTodayBrief(snapshot: snap)
                            CoachThreadStore.shared.resumePausedTasksIfNeeded(store: store)
                        }
                    } else if FeatureFlags.coachChat, let scr = DemoMode.screen,
                              scr == "coach-v2-morning" || scr == "coach-v2-chat" || scr == "coach-v2-memory"
                                || scr == "coach-web-chat" || scr == "coach-web-settings"
                                || scr == "coach-v3-data-progress" || scr == "coach-v3-data-query"
                                || scr == "coach-smart-chat" || scr == "coach-smart-settings" {
                        if scr == "coach-v2-memory" {
                            CoachV2DemoSeeder.seedMemoryItems()
                        }
                        demoCoachV2Screen = scr
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    guard FeatureFlags.coachChat, !DemoMode.active else { return }
                    if phase == .active {
                        Task {
                            let snap = await CoachSnapshot.collect(store: store, current: nil)
                            _ = CoachThreadStore.shared.ensureTodayBrief(snapshot: snap)
                            CoachThreadStore.shared.resumePausedTasksIfNeeded(store: store)
                        }
                    }
                }
                .sheet(item: $coachRoute.destination) { dest in
                    if FeatureFlags.coachChat {
                        switch dest {
                        case .chat(let approvalID, let autoReview):
                            CoachView(scrollToApprovalID: approvalID, autoWeeklyReview: autoReview)
                                .environmentObject(store)
                        }
                    }
                }
                .fullScreenCover(isPresented: Binding(
                    get: { demoCoachV2Screen != nil },
                    set: { if !$0 { demoCoachV2Screen = nil } }
                )) {
                    if demoCoachV2Screen == "coach-v2-morning" {
                        CoachView(demoVariant: "morning")
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-v2-chat" {
                        CoachView(demoVariant: "chat")
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-v2-memory" {
                        CoachMemoryAndNotifyView()
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-web-chat" {
                        CoachView(demoVariant: "web-chat")
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-web-settings" {
                        CoachSettingsView()
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-v3-data-progress" {
                        CoachView(demoVariant: "v3-progress")
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-v3-data-query" {
                        CoachView(demoVariant: "v3-query")
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-smart-chat" {
                        CoachView(demoVariant: "smart-chat")
                            .environmentObject(store)
                    } else if demoCoachV2Screen == "coach-smart-settings" {
                        CoachSettingsView()
                            .environmentObject(store)
                    }
                }
                .alert(gymStore.keyAuthError ?? "", isPresented: Binding(get: { !gymStore.inGlobeOverlay && gymStore.keyAuthError != nil }, set: { if !$0 { gymStore.keyAuthError = nil } })) {
                    Button("OK") { gymStore.keyAuthError = nil }
                }
                .preferredColorScheme(colorScheme)
                .modifier(DemoDynamicTypeModifier())
                .tint(Brand.pink)
                .toggleStyle(GreenSwitch())
                .fontDesign(.rounded)
                .id(skin)
        }
    }
}

private struct DemoDynamicTypeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if let dt = DemoMode.dynamicTypeSizeOverride {
            content.dynamicTypeSize(dt)
        } else {
            content
        }
    }
}
