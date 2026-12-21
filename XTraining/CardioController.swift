import Foundation
import HealthKit
import SwiftUI
import UserNotifications
import WatchConnectivity

// MARK: - CardioSportKind -> HealthKit 映射（支持 13 种有氧运动）

extension CardioSportKind {
    var hkActivityType: HKWorkoutActivityType {
        switch self {
        case .outdoorRun, .indoorRun: return .running
        case .outdoorWalk, .indoorWalk: return .walking
        case .indoorCycle, .outdoorCycle: return .cycling
        case .stairStepper: return .stairClimbing
        case .elliptical: return .elliptical
        case .rowing: return .rowing
        case .jumpRope: return .jumpRope
        case .swimming: return .swimming
        case .hiit: return .highIntensityIntervalTraining
        case .other: return .other
        }
    }

    var hkLocationType: HKWorkoutSessionLocationType {
        usesGPS ? .outdoor : .indoor
    }

    func makeHKConfiguration() -> HKWorkoutConfiguration {
        let cfg = HKWorkoutConfiguration()
        cfg.activityType = hkActivityType
        cfg.locationType = hkLocationType
        return cfg
    }
}

// MARK: - 有氧入口统一路由（首页大按钮 / 首页固定有氧胶囊 / 记录页加有氧 / 计时中防重入）

enum CardioEntryAction: Equatable {
    case openLive          // 正在计时：直接回 CardioLiveView，不开第二个
    case openCardioList    // 打开全屏 CardioWorkoutListView
    case openEntryView     // 打开常规力量记录页 EntryView
}

enum CardioEntryRouter {
    /// 首页大按钮路由：
    /// 1. 正在有氧计时 → 直接回到 CardioLiveView
    /// 2. 其他情况（包括选了「有氧」）→ 打开常规记录页，有氧直接手动填分钟
    ///    （12-18 用户：选有氧就被拉去计时页、没法自己填时间；计时只从首页「有氧」胶囊按钮进）
    static func homeHeroAction(
        cardioWatchEnabled: Bool,
        isCardioActive: Bool,
        chosenParts: [String],
        todaysWorkouts: [Workout]
    ) -> CardioEntryAction {
        guard cardioWatchEnabled else { return .openEntryView }
        return isCardioActive ? .openLive : .openEntryView
    }

    /// 首页固定「有氧」胶囊按钮路由：随时可进，计时中直接回计时页
    static func cardioQuickButtonAction(
        cardioWatchEnabled: Bool,
        isCardioActive: Bool
    ) -> CardioEntryAction {
        guard cardioWatchEnabled else { return .openEntryView }
        return isCardioActive ? .openLive : .openCardioList
    }

    /// 记录页（EntryView）点「有氧」部位或添加有氧类动作：一律留在记录页，直接加一行手动填分钟。
    /// 以前会跳到计时页，计时结束回来时用库里的旧记录覆盖了正在编辑的内容，导致一半记录丢失（12-18 修）。
    static func entryCardioAction(
        cardioWatchEnabled: Bool,
        isCardioActive: Bool,
        exerciseName: String? = nil,
        addedPart: String? = nil
    ) -> CardioEntryAction {
        .openEntryView
    }
}

// MARK: - HKWorkoutSession 轻量句柄协议（便于单元测试验证 end() 与孤儿清理）

protocol CardioWorkoutSessionHandle: AnyObject {
    var activityTypeRaw: UInt { get }
    func pause()
    func resume()
    func end()
    func sendData(_ data: Data) async throws
    func setDelegate(_ delegate: HKWorkoutSessionDelegate?)
}

extension HKWorkoutSession: CardioWorkoutSessionHandle {
    var activityTypeRaw: UInt {
        workoutConfiguration.activityType.rawValue
    }

    func sendData(_ data: Data) async throws {
        try await sendToRemoteWorkoutSession(data: data)
    }

    func setDelegate(_ delegate: HKWorkoutSessionDelegate?) {
        self.delegate = delegate
    }
}

// MARK: - iPhone 有氧训练主控制器（Apple Watch 镜像 / 小米手环 BLE 心率广播 / 手机计时）

@MainActor
final class CardioController: NSObject, ObservableObject {
    static let shared = CardioController()
    static let lastSportKey = "xt.cardioLastSport"
    static let preferredDeviceKey = "xt.cardioPreferredDevice"
    static let goalKeyPrefix = "xt.cardioGoal."
    static let modeKey = "xt.cardioMode"
    static let intervalConfigKey = "xt.cardioIntervalConfig"

    @Published var isWatchConnected: Bool = false
    @Published var isActive: Bool = false
    @Published var isPaused: Bool = false
    @Published var sport: CardioSportKind = .outdoorRun
    @Published var deviceMode: CardioDeviceMode = .phoneOnly
    @Published var goalMinutes: Int? = nil
    @Published var cardioMode: CardioMode = .goal
    @Published var intervalConfig: CardioIntervalConfig = CardioIntervalConfig()
    @Published var activeMode: CardioMode = .open
    @Published var activeIntervalConfig: CardioIntervalConfig? = nil
    @Published var intervalSegmentIndex: Int = 0
    @Published var goalReachedFired: Bool = false

    @Published var lastUsedSport: CardioSportKind = .outdoorRun
    @Published var savedDevicePreference: CardioDeviceMode? = nil
    @Published var sportGoals: [CardioSportKind: Int] = [:]

    @Published var elapsedSeconds: TimeInterval = 0
    @Published var currentBPM: Int? = nil
    @Published var averageBPM: Int? = nil
    @Published var sessionSteps: Int = 0
    @Published var distanceMeters: Double = 0
    @Published var activeEnergyKcal: Double = 0
    @Published var statusBanner: String? = nil
    @Published var hrDisconnectWarning: Bool = false
    @Published var bleStatusText: String = ""
    @Published var lastSavedSummary: String? = nil
    @Published var lastSavedWorkoutID: String? = nil

    private var activeMusicWorkoutID: String = ""

    /// 单测可观察的会话启动钩子
    var onStartSessionForTesting: ((CardioSportKind, CardioDeviceMode, Int?) -> Void)? = nil

    /// 单测可观察的目标达标通知钩子（到达 100% 触发一次）
    var onGoalReachedForTesting: ((Int, CardioSportKind) -> Void)? = nil

    /// 可注入的手表指令发送器（默认走 WCSession.default.sendMessage，不可达/失败自动回退 transferUserInfo）
    var watchCommandSender: ([String: Any]) -> Void = { payload in
        CardioController.defaultSendWatchCommand(payload)
    }

    private let defaults: UserDefaults
    private var startedAt: Date? = nil
    private var pausedAt: Date? = nil
    private var accumulatedPause: TimeInterval = 0
    private var lastHRAt: Date? = nil
    private var hrSamples: [Int] = []
    private(set) var watchMirrorConnected: Bool = false
    private var watchSavedWorkout: Bool = false
    private var watchLaunchAttempted: Bool = false
    private var didRunOrphanCleanup: Bool = false

    private var tickTask: Task<Void, Never>? = nil
    private var watchTimeoutTask: Task<Void, Never>? = nil
    private var phoneMetricsTask: Task<Void, Never>? = nil
    private var mirroredSession: (any CardioWorkoutSessionHandle)? = nil
    private var ble: HRBLE? = nil
    /// AirPods 模式：iPhone 上的 HKWorkoutSession + HKLiveWorkoutBuilder（iOS 26），AirPods Pro 3 心率通过它进来
    private var airpodsSession: AnyObject? = nil
    private(set) var installedMirrorHandler = false

    init(defaults: UserDefaults = .standard, activateWatchSession: Bool = true) {
        self.defaults = defaults
        super.init()
        loadPreferences()
        if DemoMode.active {
            isWatchConnected = true
        }
        if activateWatchSession {
            setupWatchConnectivity()
        }
        deviceMode = effectiveDeviceMode
    }

    // MARK: - 偏好与自动设备选择

    var isBandPaired: Bool {
        if let saved = defaults.string(forKey: "xt.hrBLEId"), !saved.isEmpty {
            return true
        }
        return HeartLive.shared.bleName != nil
    }

    var effectiveDeviceMode: CardioDeviceMode {
        CardioDeviceResolver.resolve(
            isWatchConnected: isWatchConnected,
            isBandPaired: isBandPaired,
            savedPreferenceRaw: savedDevicePreference?.rawValue
        )
    }

    func selectDeviceMode(_ mode: CardioDeviceMode) {
        savedDevicePreference = mode
        deviceMode = mode
        defaults.set(mode.rawValue, forKey: Self.preferredDeviceKey)
    }

    func goal(for sport: CardioSportKind) -> Int? {
        sportGoals[sport]
    }

    func resolvedGoal(for sport: CardioSportKind, in mode: CardioMode) -> Int? {
        switch mode {
        case .open:
            return nil
        case .goal:
            return sportGoals[sport] ?? 30
        case .intervals:
            return intervalConfig.totalMinutes
        }
    }

    func setGoal(_ minutes: Int?, for sport: CardioSportKind) {
        if let minutes, minutes > 0 {
            sportGoals[sport] = minutes
            defaults.set(minutes, forKey: Self.goalKeyPrefix + sport.rawValue)
        } else {
            sportGoals.removeValue(forKey: sport)
            defaults.removeObject(forKey: Self.goalKeyPrefix + sport.rawValue)
        }
    }

    func setCardioMode(_ mode: CardioMode) {
        cardioMode = mode
        defaults.set(mode.rawValue, forKey: Self.modeKey)
    }

    func setIntervalConfig(_ config: CardioIntervalConfig) {
        let clamped = CardioIntervalConfig(
            fastMinutes: config.fastMinutes,
            slowMinutes: config.slowMinutes,
            rounds: config.rounds
        )
        intervalConfig = clamped
        if let data = try? JSONEncoder().encode(clamped) {
            defaults.set(data, forKey: Self.intervalConfigKey)
        }
    }

    var currentIntervalPhase: CardioIntervalPhase? {
        activeIntervalConfig?.phase(at: elapsedSeconds)
    }

    var ringMetrics: CardioRingMetrics {
        CardioRingMetrics.compute(
            elapsedSeconds: elapsedSeconds,
            goalMinutes: goalMinutes,
            intervalConfig: activeIntervalConfig
        )
    }

    private func loadPreferences() {
        if let raw = defaults.string(forKey: Self.lastSportKey), let s = CardioSportKind(rawValue: raw) {
            lastUsedSport = s
        }
        if let raw = defaults.string(forKey: Self.preferredDeviceKey), let m = CardioDeviceMode(rawValue: raw) {
            savedDevicePreference = m
        }
        if let raw = defaults.string(forKey: Self.modeKey), let mode = CardioMode(rawValue: raw) {
            cardioMode = mode
        }
        if let data = defaults.data(forKey: Self.intervalConfigKey),
           let cfg = try? JSONDecoder().decode(CardioIntervalConfig.self, from: data) {
            intervalConfig = cfg
        }
        var loaded: [CardioSportKind: Int] = [:]
        for s in CardioSportKind.allCases {
            let v = defaults.integer(forKey: Self.goalKeyPrefix + s.rawValue)
            if v > 0 { loaded[s] = v }
        }
        sportGoals = loaded
    }

    // MARK: - WatchConnectivity 配对检测

    private func setupWatchConnectivity() {
        guard !DemoMode.active, WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
        refreshWatchConnectionState(session: s)
    }

    private func refreshWatchConnectionState(session: WCSession) {
        if DemoMode.active {
            isWatchConnected = true
            return
        }
        isWatchConnected = session.isPaired && session.isWatchAppInstalled
        if !isActive {
            deviceMode = effectiveDeviceMode
        }
    }

    // MARK: - WatchConnectivity 发送手表控制指令（sendMessage 优先，不可达/失败回退 transferUserInfo）

    private static func defaultSendWatchCommand(_ payload: [String: Any]) {
        guard !DemoMode.active, WCSession.isSupported() else { return }
        let s = WCSession.default
        if s.activationState != .activated {
            s.activate()
        }
        let cmd = payload["cmd"] as? String ?? "unknown"
        if s.isReachable {
            s.sendMessage(payload, replyHandler: nil) { err in
                BugLog.add("Cardio WC sendMessage(\(cmd)) failed: \(err.localizedDescription), fallback transferUserInfo")
                s.transferUserInfo(payload)
            }
        } else {
            s.transferUserInfo(payload)
        }
        BugLog.add("Cardio WC sent cmd=\(cmd) reachable=\(s.isReachable)")
    }

    func sendWatchEndCommand(discard: Bool, source: String) {
        let payload: [String: Any] = [
            "cmd": "end",
            "discard": discard,
            "source": source,
            "ts": Date().timeIntervalSince1970,
        ]
        watchCommandSender(payload)
        BugLog.add("Cardio: sent watch end command (discard=\(discard), source=\(source))")
    }

    // MARK: - 安装 iOS 17+ Apple Watch 镜像回调 & iOS 26 启动孤儿会话清理

    func installMirroringHandler() {
        guard !installedMirrorHandler else { return }
        installedMirrorHandler = true
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !DemoMode.active, !isUnitTest, HKHealthStore.isHealthDataAvailable() else { return }
        Health.shared.hk.workoutSessionMirroringStartHandler = { [weak self] mirrored in
            Task { @MainActor in
                self?.attachMirroredSession(mirrored)
            }
        }
        BugLog.add("Cardio: installed workoutSessionMirroringStartHandler")
    }

    /// 启动时清理 iOS 26 残留孤儿 HKWorkoutSession（防止杀掉 App 重开后控制中心仍一直显示体能训练图标）
    func cleanupOrphanWorkoutSessionIfNeeded() {
        guard !didRunOrphanCleanup else { return }
        didRunOrphanCleanup = true
        if !isActive { CardioLiveActivityManager.shared.endAll() }   // 上次被杀掉残留的有氧灵动岛
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !DemoMode.active, !isUnitTest, HKHealthStore.isHealthDataAvailable() else { return }
        if #available(iOS 26.0, *) {
            Health.shared.hk.recoverActiveWorkoutSession { [weak self] recovered, error in
                if let error {
                    BugLog.add("Cardio: recoverActiveWorkoutSession error: \(error.localizedDescription)")
                    return
                }
                guard let recovered else { return }
                Task { @MainActor in
                    let isHRCurrent = HeartLive.shared.isCurrentSession(recovered)
                    self?.handleRecoveredWorkoutSession(recovered, isHeartLiveCurrent: isHRCurrent)
                }
            }
        }
    }

    /// 处理启动恢复出的训练会话（供单测直接覆盖）：若非当前进行中的有氧/记录，则立刻 end() 并记录 BugLog
    func handleRecoveredWorkoutSession(_ session: any CardioWorkoutSessionHandle, isHeartLiveCurrent: Bool = false) {
        let isCurrentCardio = isActive && (mirroredSession.map { ObjectIdentifier($0) == ObjectIdentifier(session) } ?? false)
        let isCurrentRecord = isHeartLiveCurrent || (HeartLive.shared.inEntry && HeartLive.shared.sessionOn)
        guard !isCurrentCardio && !isCurrentRecord else { return }
        session.end()
        BugLog.add("Cardio: ended orphan workout session")
        BugLog.workoutSession(
            action: "end",
            type: "orphan(\(session.activityTypeRaw))",
            source: "AppLaunch.recoverActiveWorkoutSession"
        )
    }

    /// 接管 Apple Watch 镜像会话：仅当当前正在等待手表镜像时才接上；否则直接 end()，绝不自启新计时
    func attachMirroredSession(_ session: any CardioWorkoutSessionHandle) {
        let waitingForWatch = isActive && deviceMode == .appleWatch && !watchMirrorConnected
        guard waitingForWatch else {
            session.end()
            BugLog.workoutSession(
                action: "end",
                type: "mirrored-rejected(\(session.activityTypeRaw))",
                source: "CardioController.attachMirroredSession(isActive=\(isActive),mode=\(deviceMode.rawValue),connected=\(watchMirrorConnected))"
            )
            if !isActive || deviceMode != .appleWatch {
                sendWatchEndCommand(discard: true, source: "attachMirroredSession-rejected")
            }
            return
        }

        watchTimeoutTask?.cancel()
        watchTimeoutTask = nil
        mirroredSession = session
        session.setDelegate(self)
        watchMirrorConnected = true
        watchSavedWorkout = true
        statusBanner = nil
        BugLog.add("Cardio: attached mirrored Apple Watch workout session")
        BugLog.workoutSession(
            action: "start",
            type: "mirrored(\(sport.rawValue))",
            source: "CardioController.attachMirroredSession"
        )
    }

    // MARK: - 启动有氧会话（从 0 开始计时）

    func startSession(
        sport: CardioSportKind,
        deviceMode: CardioDeviceMode? = nil,
        goalMinutes: Int? = nil,
        mode: CardioMode? = nil,
        intervalConfig: CardioIntervalConfig? = nil,
        at now: Date = Date()
    ) async {
        let resolvedMode = deviceMode ?? effectiveDeviceMode
        let resolvedGoal: Int?
        let resolvedActiveMode: CardioMode
        let resolvedIntervals: CardioIntervalConfig?
        if let mode {
            resolvedActiveMode = mode
            switch mode {
            case .open:
                resolvedGoal = nil
                resolvedIntervals = nil
            case .goal:
                resolvedGoal = goalMinutes ?? sportGoals[sport] ?? 30
                resolvedIntervals = nil
            case .intervals:
                let cfg = intervalConfig ?? self.intervalConfig
                resolvedGoal = cfg.totalMinutes
                resolvedIntervals = cfg
            }
        } else {
            resolvedGoal = goalMinutes ?? sportGoals[sport]
            resolvedActiveMode = resolvedGoal == nil ? .open : .goal
            resolvedIntervals = nil
        }
        resetSessionState()

        self.sport = sport
        self.deviceMode = resolvedMode
        self.goalMinutes = resolvedGoal
        self.activeMode = resolvedActiveMode
        self.activeIntervalConfig = resolvedIntervals
        self.intervalSegmentIndex = 0
        self.lastUsedSport = sport
        defaults.set(sport.rawValue, forKey: Self.lastSportKey)

        self.startedAt = now
        self.elapsedSeconds = 0
        self.isActive = true
        self.isPaused = false

        onStartSessionForTesting?(sport, resolvedMode, resolvedGoal)

        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if DemoMode.active || isUnitTest {
            if DemoMode.active { startTicker() }
            return
        }

        // 若记录页的 iPhone 耳机心率会话正开着，先关闭它避免与有氧 HKWorkoutSession 冲突
        if HeartLive.shared.sessionOn {
            HeartLive.shared.stopSessionForCardio()
        }

        if FeatureFlags.workoutMusic {
            activeMusicWorkoutID = "cardio-\(UUID().uuidString)"
            WorkoutMusicRecorder.shared.start(
                workoutID: activeMusicWorkoutID,
                title: sport.title(isChinese: AppLang.isChinese),
                date: Day.today
            )
        }

        CardioLiveActivityManager.shared.start(sport: sport, state: liveActivityState)
        _ = await ensureCardioHealthPermissions()
        startTicker()

        switch resolvedMode {
        case .appleWatch:
            await launchWatchWorkoutOrFallback(sport: sport)
        case .xiaomiBand:
            startXiaomiBandBLE()
            startPhoneMetricsPolling()
        case .airpods:
            _ = await Health.shared.ensureHeart()   // 读心率 + 写心率/体能训练（builder 存盘要用）
            guard isActive else { return }
            startAirPodsHR(sport: sport)
            startPhoneMetricsPolling()
        case .phoneOnly:
            startPhoneMetricsPolling()
        }
    }

    private func ensureCardioHealthPermissions() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let readTypes: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.stepCount),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.distanceCycling),
            HKQuantityType(.headphoneAudioExposure),
            HKCategoryType(.headphoneAudioExposureEvent),
        ]
        let shareTypes: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.distanceCycling),
        ]
        do {
            try await Health.shared.hk.requestAuthorization(toShare: shareTypes, read: readTypes)
            return true
        } catch {
            BugLog.add("Cardio HealthKit auth failed: \(error.localizedDescription)")
            return false
        }
    }

    private func launchWatchWorkoutOrFallback(sport: CardioSportKind) async {
        installMirroringHandler()
        let isZh = AppLang.isChinese
        guard HKHealthStore.isHealthDataAvailable() else {
            fallbackToPhone(
                reason: isZh ? "当前设备不支持 Apple Watch 联动，已切换为手机计时" : "Apple Watch unavailable — switched to phone timer",
                notifyWatchEnd: false
            )
            return
        }
        if WCSession.isSupported() {
            refreshWatchConnectionState(session: WCSession.default)
        }
        if !isWatchConnected {
            fallbackToPhone(
                reason: isZh ? "未检测到已配对且安装 X Training 的 Apple Watch，已自动切换为手机计时" : "No paired Apple Watch with X Training found — switched to phone timer",
                notifyWatchEnd: false
            )
            return
        }

        statusBanner = isZh ? "正在唤起 Apple Watch…" : "Launching Apple Watch…"
        watchLaunchAttempted = true
        let cfg = sport.makeHKConfiguration()
        do {
            try await startWatchAppAsync(configuration: cfg)
            watchTimeoutTask?.cancel()
            watchTimeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard let self, !Task.isCancelled, self.isActive, self.deviceMode == .appleWatch, !self.watchMirrorConnected else { return }
                self.fallbackToPhone(
                    reason: isZh
                        ? "手表暂未响应，已自动切换为手机计时"
                        : "Watch did not respond — switched to phone timer",
                    notifyWatchEnd: true
                )
            }
        } catch {
            BugLog.add("Cardio startWatchApp error: \(error.localizedDescription)")
            fallbackToPhone(
                reason: isZh
                    ? "无法唤起 Apple Watch，已自动退回手机计时"
                    : "Could not start Apple Watch — switched to phone timer",
                notifyWatchEnd: true
            )
        }
    }

    private func startWatchAppAsync(configuration: HKWorkoutConfiguration) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            Health.shared.hk.startWatchApp(with: configuration) { ok, error in
                if let error {
                    cont.resume(throwing: error)
                } else if ok {
                    cont.resume(returning: ())
                } else {
                    cont.resume(throwing: NSError(domain: "XTraining.Cardio", code: -1, userInfo: [NSLocalizedDescriptionKey: "Watch launch rejected"]))
                }
            }
        }
    }

    func fallbackToPhone(reason: String, notifyWatchEnd: Bool = true) {
        watchTimeoutTask?.cancel()
        watchTimeoutTask = nil
        if let existing = mirroredSession {
            existing.end()
            BugLog.workoutSession(
                action: "end",
                type: "mirrored(\(sport.rawValue))",
                source: "CardioController.fallbackToPhone"
            )
            mirroredSession = nil
        }
        deviceMode = .phoneOnly
        watchMirrorConnected = false
        watchSavedWorkout = false
        statusBanner = reason
        if notifyWatchEnd {
            sendWatchEndCommand(discard: true, source: "fallbackToPhone")
        }
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !DemoMode.active && !isUnitTest {
            startPhoneMetricsPolling()
        }
    }

    // MARK: - 小米手环心率广播 BLE (0x180D / 0x2A37)

    private func startXiaomiBandBLE() {
        let isZh = AppLang.isChinese
        statusBanner = isZh ? "请在小米手环打开「心率广播」，正在连接蓝牙…" : "Enable HR Broadcast on your Mi Band — scanning…"
        let client = HRBLE()
        client.onBPM = { [weak self] v in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                self.receiveHeartRate(v)
                self.statusBanner = nil
            }
        }
        client.onStatus = { [weak self] status, name in
            Task { @MainActor in
                guard let self else { return }
                let label = name.map { "\($0) · \(status)" } ?? status
                self.bleStatusText = label
                if self.currentBPM == nil && self.isActive && self.deviceMode == .xiaomiBand {
                    self.statusBanner = label
                }
            }
        }
        ble = client
        client.start()
    }

    // MARK: - AirPods Pro 3 耳机心率（iOS 26 iPhone 端 HKWorkoutSession，大约每 5 秒一个读数）

    private func startAirPodsHR(sport: CardioSportKind) {
        let isZh = AppLang.isChinese
        guard #available(iOS 26.0, *) else {
            statusBanner = isZh ? "AirPods 心率需要 iOS 26 或更新，已改为手机计时" : "AirPods HR needs iOS 26+ — using phone timer"
            return
        }
        statusBanner = isZh ? "戴好 AirPods，正在等待耳机心率…" : "Wear your AirPods — waiting for heart rate…"
        let hr = HRSession(store: Health.shared.hk, configuration: sport.makeHKConfiguration())
        hr.onBPM = { [weak self] v in
            Task { @MainActor in
                guard let self, self.isActive, self.deviceMode == .airpods else { return }
                self.receiveHeartRate(v)
                self.statusBanner = nil
            }
        }
        hr.onStatus = { t in BugLog.add("Cardio AirPods HR: " + t) }
        do {
            try hr.start(source: "CardioController.airpods(\(sport.rawValue))")
            airpodsSession = hr
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(25))
                guard let self, self.isActive, self.deviceMode == .airpods, self.currentBPM == nil else { return }
                self.statusBanner = isZh
                    ? "还没收到心率：请戴好 AirPods Pro 3，并在「设置 → 你的 AirPods」里打开心率"
                    : "No heart rate yet — wear AirPods Pro 3 and turn on Heart Rate in Settings → your AirPods"
            }
        } catch {
            BugLog.add("Cardio AirPods HR start failed: \(error)")
            statusBanner = isZh ? "AirPods 心率启动失败，已改为手机计时" : "AirPods HR failed to start — using phone timer"
        }
    }

    /// 结束 AirPods 会话；save=true 时由 builder 带心率写入 Apple 健康，返回是否写入成功
    private func stopAirPodsHR(save: Bool, source: String) async -> Bool {
        guard let obj = airpodsSession else { return false }
        airpodsSession = nil
        guard #available(iOS 26.0, *), let hr = obj as? HRSession else { return false }
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            hr.stop(save: save, source: source) { ok in c.resume(returning: ok) }
        }
    }

    private func receiveHeartRate(_ bpm: Int) {
        guard bpm > 30, bpm < 235 else { return }
        currentBPM = bpm
        lastHRAt = Date()
        hrDisconnectWarning = false
        hrSamples.append(bpm)
        averageBPM = Int((Double(hrSamples.reduce(0, +)) / Double(hrSamples.count)).rounded())
        HRLog.add(bpm)
    }

    // MARK: - 灵动岛 / 锁屏实时活动

    var liveActivityState: CardioActivityAttributes.ContentState {
        CardioLiveActivityLogic.makeState(
            elapsed: elapsedSeconds,
            isPaused: isPaused,
            bpm: currentBPM,
            hrDisconnected: hrDisconnectWarning,
            distanceMeters: distanceMeters,
            kcal: activeEnergyKcal,
            goalMinutes: goalMinutes,
            now: Date()
        )
    }

    private func syncLiveActivity() {
        guard isActive else { return }
        CardioLiveActivityManager.shared.update(liveActivityState)
    }

    // MARK: - 定时刷新 & 10 秒心率断连监测 & 手机端步数/距离同步

    private func startTicker() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.isActive else { break }
                self.advanceTick(now: Date())
            }
        }
    }

    /// 每秒推进计时与断连检查（可由单元测试传入自定义时间戳验证暂停不增长）
    func advanceTick(now: Date) {
        guard isActive else { return }
        if !isPaused, let startedAt {
            if !(deviceMode == .appleWatch && watchMirrorConnected) {
                elapsedSeconds = max(0, now.timeIntervalSince(startedAt) - accumulatedPause)
            }
            if deviceMode != .appleWatch || !watchMirrorConnected {
                let hours = elapsedSeconds / 3600.0
                let estKcal = max(activeEnergyKcal, sport.estimatedMET * 70.0 * hours)
                activeEnergyKcal = estKcal
            }
        }

        if (deviceMode == .appleWatch && watchMirrorConnected) || deviceMode == .xiaomiBand || deviceMode == .airpods {
            if let last = lastHRAt {
                let threshold: TimeInterval = deviceMode == .airpods ? 20 : 10
                hrDisconnectWarning = CardioMetricsFormatter.isHRDisconnected(lastHRDate: last, now: now, threshold: threshold)
            } else if let startedAt, now.timeIntervalSince(startedAt) > 12 {
                hrDisconnectWarning = true
            }
        } else {
            hrDisconnectWarning = false
        }
        if let cfg = activeIntervalConfig, !isPaused {
            let phase = cfg.phase(at: elapsedSeconds)
            if phase.segmentIndex != intervalSegmentIndex {
                intervalSegmentIndex = phase.segmentIndex
                let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
                if !isUnitTest && !DemoMode.active {
                    if phase.isCompleted {
                        Haptic.success()
                    } else {
                        Haptic.tap(.medium)
                    }
                }
            }
        }
        if let goal = goalMinutes, goal > 0, !goalReachedFired, elapsedSeconds >= Double(goal * 60) {
            goalReachedFired = true
            notifyGoalReached(goalMinutes: goal, sport: sport)
        }
        syncLiveActivity()
    }

    private func notifyGoalReached(goalMinutes: Int, sport: CardioSportKind) {
        onGoalReachedForTesting?(goalMinutes, sport)
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isUnitTest && !DemoMode.active else { return }
        Haptic.success()
        let isZh = AppLang.isChinese
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = isZh ? "已完成 \(goalMinutes) 分钟目标" : "Completed \(goalMinutes) min goal"
        content.body = sport.title(isChinese: isZh)
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let req = UNNotificationRequest(identifier: "cardio-goal-reached", content: content, trigger: nil)
        center.add(req)
    }

    private func startPhoneMetricsPolling() {
        phoneMetricsTask?.cancel()
        phoneMetricsTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard let self, self.isActive, !self.isPaused, let start = self.startedAt else { continue }
                await self.pollHealthDistanceAndEnergy(since: start)
            }
        }
    }

    private func pollHealthDistanceAndEnergy(since start: Date) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let hk = Health.shared.hk
        let pred = HKQuery.predicateForSamples(withStart: start, end: Date())
        let isCycle = (sport == .indoorCycle || sport == .outdoorCycle)
        let distType: HKQuantityType = isCycle ? HKQuantityType(.distanceCycling) : HKQuantityType(.distanceWalkingRunning)
        let qDist = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: distType, predicate: pred), options: .cumulativeSum)
        if let stats = try? await qDist.result(for: hk),
           let meters = stats.sumQuantity()?.doubleValue(for: .meter()), meters > distanceMeters {
            distanceMeters = meters
        }
        let qKcal = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: pred), options: .cumulativeSum)
        if let stats = try? await qKcal.result(for: hk),
           let kcal = stats.sumQuantity()?.doubleValue(for: .kilocalorie()), kcal > activeEnergyKcal {
            activeEnergyKcal = kcal
        }
        let qSteps = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: pred), options: .cumulativeSum)
        if let stats = try? await qSteps.result(for: hk),
           let steps = stats.sumQuantity()?.doubleValue(for: .count()), Int(steps) > sessionSteps {
            sessionSteps = Int(steps.rounded())
        }
    }

    // MARK: - 暂停 / 继续 / 结束并保存

    func togglePause(at now: Date = Date()) {
        guard isActive else { return }
        Haptic.tap(.medium)
        if isPaused {
            isPaused = false
            if let pausedAt {
                accumulatedPause += max(0, now.timeIntervalSince(pausedAt))
            }
            pausedAt = nil
            mirroredSession?.resume()
            sendMirrorCommand("resume")
        } else {
            advanceTick(now: now)
            isPaused = true
            pausedAt = now
            mirroredSession?.pause()
            sendMirrorCommand("pause")
        }
        syncLiveActivity()
    }

    private func sendMirrorCommand(_ cmd: String) {
        guard let session = mirroredSession else { return }
        let pkt = CardioLivePacket(
            elapsedSeconds: elapsedSeconds,
            heartRateBPM: currentBPM,
            distanceMeters: distanceMeters,
            activeEnergyKcal: activeEnergyKcal,
            isPaused: isPaused,
            sportRaw: sport.rawValue,
            goalMinutes: goalMinutes,
            command: cmd
        )
        if let data = try? JSONEncoder().encode(pkt) {
            Task { try? await session.sendData(data) }
        }
    }

    /// 放弃/关闭本次有氧计时：同时通过镜像与 WatchConnectivity 通知手表结束并丢弃，绝不残留会话
    func discardSession(reason: String = "user-discard") {
        let shouldNotifyWatch = (deviceMode == .appleWatch) || watchLaunchAttempted || watchMirrorConnected
        let savedSport = sport

        sendMirrorCommand("end")
        if let session = mirroredSession {
            session.end()
            BugLog.workoutSession(
                action: "end",
                type: "mirrored(\(savedSport.rawValue))",
                source: "CardioController.discardSession(\(reason))"
            )
            mirroredSession = nil
        }
        if shouldNotifyWatch {
            sendWatchEndCommand(discard: true, source: "discardSession:\(reason)")
        }
        stopAirPodsSessionDiscarding(source: "CardioController.discardSession(\(reason))")
        ble?.stop()
        ble = nil
        tickTask?.cancel(); tickTask = nil
        watchTimeoutTask?.cancel(); watchTimeoutTask = nil
        phoneMetricsTask?.cancel(); phoneMetricsTask = nil
        if FeatureFlags.workoutMusic {
            WorkoutMusicRecorder.shared.stopPollingOnly()
        }
        HRLog.flush()
        CardioLiveActivityManager.shared.endAll()

        isActive = false
        isPaused = false
        watchMirrorConnected = false
        watchSavedWorkout = false
        watchLaunchAttempted = false
    }

    func finishAndSave(store: Store) async {
        let end = Date()
        let start = startedAt ?? end.addingTimeInterval(-max(60, elapsedSeconds))
        let finalElapsed = isPaused
            ? elapsedSeconds
            : max(elapsedSeconds, end.timeIntervalSince(start) - accumulatedPause)
        let savedSport = sport
        let savedMode = deviceMode
        let didWatchSave = watchSavedWorkout
        let shouldNotifyWatch = (savedMode == .appleWatch) || watchLaunchAttempted || didWatchSave
        let localDist = distanceMeters
        let localKcal = activeEnergyKcal
        let avgHR: Int? = hrSamples.isEmpty ? currentBPM : Int((Double(hrSamples.reduce(0, +)) / Double(hrSamples.count)).rounded())

        sendMirrorCommand("end")
        if let session = mirroredSession {
            session.end()
            BugLog.workoutSession(
                action: "end",
                type: "mirrored(\(savedSport.rawValue))",
                source: "CardioController.finishAndSave"
            )
            mirroredSession = nil
        }
        if shouldNotifyWatch {
            sendWatchEndCommand(discard: !didWatchSave, source: "finishAndSave")
        }
        ble?.stop()
        ble = nil
        tickTask?.cancel(); tickTask = nil
        watchTimeoutTask?.cancel(); watchTimeoutTask = nil
        phoneMetricsTask?.cancel(); phoneMetricsTask = nil
        HRLog.flush()
        CardioLiveActivityManager.shared.endAll()

        isActive = false
        isPaused = false
        watchMirrorConnected = false
        watchSavedWorkout = false
        watchLaunchAttempted = false

        // AirPods 模式：练够 30 秒就由手机端 builder 带心率写入 Apple 健康，下面不再重复写
        let airpodsSaved = await stopAirPodsHR(save: finalElapsed >= 30, source: "CardioController.finishAndSave")

        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if DemoMode.active || isUnitTest { return }

        let external = await fetchOverlappingExternalWorkouts(start: start, end: end)
        let bundleID = Bundle.main.bundleIdentifier ?? "com.kaigreen.xtraining"
        let decision = CardioWorkoutDedup.decide(
            deviceMode: savedMode,
            watchSavedWorkout: didWatchSave,
            phoneBuilderSavedWorkout: airpodsSaved,
            sessionStart: start,
            sessionEnd: end,
            localDistanceMeters: localDist,
            localEnergyKcal: localKcal,
            localAvgHR: avgHR,
            externalWorkouts: external,
            appBundleID: bundleID
        )

        if decision.shouldWriteToHealthKit && finalElapsed >= 30 {
            await saveSingleWorkoutToHealthKit(
                sport: savedSport,
                start: start,
                end: end,
                distanceMeters: decision.mergedDistanceMeters,
                energyKcal: decision.mergedEnergyKcal
            )
        }

        let mins = max(1, Int((finalElapsed / 60.0).rounded()))
        let cardioExercise = Exercise(name: savedSport.exerciseName, sets: [SetRow(min: "\(mins)")])
        var noteParts: [String] = []
        noteParts.append(savedMode.title(isChinese: AppLang.isChinese))
        if decision.mergedDistanceMeters >= 50 {
            let km = String(format: "%.2f km", decision.mergedDistanceMeters / 1000.0)
            noteParts.append(km)
            let pace = CardioMetricsFormatter.paceString(distanceMeters: decision.mergedDistanceMeters, elapsedSeconds: finalElapsed)
            if pace != "--'--\"" {
                noteParts.append(AppLang.isChinese ? "配速 \(pace)" : "Pace \(pace)")
            }
        }
        if let hr = decision.mergedAvgHeartRateBPM {
            noteParts.append(AppLang.isChinese ? "均心率 \(hr) bpm" : "Avg \(hr) bpm")
        }
        if decision.mergedEnergyKcal >= 1 {
            noteParts.append("\(Int(decision.mergedEnergyKcal.rounded())) kcal")
        }
        let summaryNote = noteParts.joined(separator: " · ")

        let mergedWorkout = Self.mergeCardioIntoTodayWorkouts(
            todays: store.todays,
            exercise: cardioExercise,
            sportTitle: savedSport.title(isChinese: AppLang.isChinese),
            summaryNote: summaryNote,
            start: start,
            end: end
        )
        store.upsert(mergedWorkout)
        lastSavedWorkoutID = mergedWorkout.id
        lastSavedSummary = summaryNote

        // 有氧计时结束时也采集本段耳机音频分贝并写入本次训练对应的音乐记录（对齐 mergedWorkout.id）
        if FeatureFlags.workoutMusic {
            let exposure = await Health.shared.fetchHeadphoneExposure(start: start, end: end)
            if WorkoutMusicRecorder.shared.activeSession != nil {
                WorkoutMusicRecorder.shared.finishAndSave(
                    workoutTitle: mergedWorkout.displayTitle,
                    startDate: start,
                    endDate: end,
                    headphoneExposure: exposure,
                    overrideWorkoutID: mergedWorkout.id
                )
            } else if let exposure, var existingMusic = WorkoutMusicStore.shared.sessionsByWorkout[mergedWorkout.id] {
                existingMusic.headphoneExposure = exposure
                WorkoutMusicStore.shared.save(existingMusic)
            }
        }
    }

    /// 纯合并逻辑：今天已有训练则把本次有氧追加进去（不覆盖力量记录），今天尚无训练则新建一条
    nonisolated static func mergeCardioIntoTodayWorkouts(
        todays: [Workout],
        exercise: Exercise,
        sportTitle: String,
        summaryNote: String,
        start: Date,
        end: Date,
        today: String = Day.today
    ) -> Workout {
        if var existing = todays.max(by: { $0.createdAt < $1.createdAt }) {
            if !existing.parts.contains("有氧") {
                existing.parts.append("有氧")
            }
            existing.exercises.append(exercise)
            if !summaryNote.isEmpty {
                let line = "\(sportTitle): \(summaryNote)"
                existing.note = existing.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? line
                    : "\(existing.note)\n\(line)"
            }
            existing.editedAt = end.timeIntervalSince1970
            return existing
        }

        var w = Workout()
        w.date = today
        w.parts = ["有氧"]
        w.title = sportTitle
        w.exercises = [exercise]
        w.note = summaryNote
        w.createdAt = start.timeIntervalSince1970 * 1000
        w.editedAt = end.timeIntervalSince1970
        return w
    }

    private func fetchOverlappingExternalWorkouts(start: Date, end: Date) async -> [ExternalHKWorkoutSummary] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let pred = HKQuery.predicateForSamples(
            withStart: start.addingTimeInterval(-600),
            end: end.addingTimeInterval(600)
        )
        let q = HKSampleQueryDescriptor(
            predicates: [.workout(pred)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let list = (try? await q.result(for: Health.shared.hk)) ?? []
        return list.map { w in
            let distRun = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
            let distCyc = w.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            let hr = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            return ExternalHKWorkoutSummary(
                startDate: w.startDate,
                endDate: w.endDate,
                sourceBundleID: w.sourceRevision.source.bundleIdentifier,
                distanceMeters: max(distRun, distCyc),
                activeEnergyKcal: kcal,
                avgHeartRateBPM: hr.map { Int($0.rounded()) }
            )
        }
    }

    private func saveSingleWorkoutToHealthKit(
        sport: CardioSportKind,
        start: Date,
        end: Date,
        distanceMeters: Double,
        energyKcal: Double
    ) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let hk = Health.shared.hk
        let builder = HKWorkoutBuilder(healthStore: hk, configuration: sport.makeHKConfiguration(), device: .local())
        do {
            try await builder.beginCollection(at: start)
            var samples: [HKSample] = []
            if energyKcal > 0 {
                let q = HKQuantity(unit: .kilocalorie(), doubleValue: energyKcal)
                samples.append(HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: q, start: start, end: end))
            }
            if distanceMeters > 0 {
                let isCycle = (sport == .indoorCycle || sport == .outdoorCycle)
                let t: HKQuantityType = isCycle ? HKQuantityType(.distanceCycling) : HKQuantityType(.distanceWalkingRunning)
                let q = HKQuantity(unit: .meter(), doubleValue: distanceMeters)
                samples.append(HKQuantitySample(type: t, quantity: q, start: start, end: end))
            }
            if !samples.isEmpty {
                try await builder.addSamples(samples)
            }
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            BugLog.add("Cardio: saved single HKWorkout (\(sport.rawValue), \(Int(end.timeIntervalSince(start)))s)")
        } catch {
            BugLog.add("Cardio: failed to save HKWorkout: \(error.localizedDescription)")
        }
    }

    private func resetSessionState() {
        CardioLiveActivityManager.shared.endAll()
        stopAirPodsSessionDiscarding(source: "CardioController.resetSessionState")
        tickTask?.cancel(); tickTask = nil
        watchTimeoutTask?.cancel(); watchTimeoutTask = nil
        phoneMetricsTask?.cancel(); phoneMetricsTask = nil
        ble?.stop(); ble = nil
        if let existing = mirroredSession {
            existing.end()
            BugLog.workoutSession(
                action: "end",
                type: "mirrored(\(sport.rawValue))",
                source: "CardioController.resetSessionState"
            )
            mirroredSession = nil
        }
        elapsedSeconds = 0
        currentBPM = nil
        averageBPM = nil
        sessionSteps = 0
        distanceMeters = 0
        activeEnergyKcal = 0
        activeIntervalConfig = nil
        intervalSegmentIndex = 0
        goalReachedFired = false
        statusBanner = nil
        hrDisconnectWarning = false
        bleStatusText = ""
        pausedAt = nil
        accumulatedPause = 0
        lastHRAt = nil
        hrSamples = []
        watchMirrorConnected = false
        watchSavedWorkout = false
        watchLaunchAttempted = false
    }

    private func stopAirPodsSessionDiscarding(source: String) {
        if #available(iOS 26.0, *), let hr = airpodsSession as? HRSession {
            hr.stop(save: false, source: source)
        }
        airpodsSession = nil
    }

    func seedDemoLiveMetrics(
        mode: CardioMode = .goal,
        goalMinutes: Int? = 30,
        elapsedSeconds: TimeInterval = 12 * 60 + 34.7,
        bpm: Int = 143,
        distanceMeters: Double = 2240,
        kcal: Double = 146,
        intervalConfig: CardioIntervalConfig? = nil
    ) {
        sport = .outdoorRun
        deviceMode = .appleWatch
        activeMode = mode
        self.activeIntervalConfig = intervalConfig
        self.goalMinutes = mode == .intervals ? (intervalConfig?.totalMinutes ?? 18) : (mode == .open ? nil : goalMinutes)
        self.elapsedSeconds = elapsedSeconds
        currentBPM = bpm
        averageBPM = max(100, bpm - 5)
        sessionSteps = 2140
        self.distanceMeters = distanceMeters
        activeEnergyKcal = kcal
        goalReachedFired = false
        isActive = true
        isPaused = false
        statusBanner = nil
        hrDisconnectWarning = false
        isWatchConnected = true
    }
}

// MARK: - 有氧历史记录摘要提取（开始页大卡 & 网格卡「上次 …」副标题）

enum CardioHistoryHelper {
    /// 从历史训练记录中提取某个有氧项目的最近一次摘要（如「上次 5.1 km · 28:40 · 配速 5'37"」或「上次 45 分钟」）
    static func lastSummary(
        for sport: CardioSportKind,
        workouts: [Workout],
        isChinese: Bool,
        isHero: Bool = false
    ) -> String? {
        let sorted = workouts.sorted {
            if $0.date != $1.date { return $0.date > $1.date }
            return $0.createdAt > $1.createdAt
        }
        let targetExName = sport.exerciseName
        let zhTitle = sport.title(isChinese: true)
        let enTitle = sport.title(isChinese: false)

        for w in sorted {
            let trimmedTitle = w.title.trimmingCharacters(in: .whitespaces)
            let titleSport = CardioSportKind.allCases.first {
                $0.title(isChinese: true) == trimmedTitle || $0.title(isChinese: false) == trimmedTitle
            }
            let matchedExercise = w.exercises.first { ex in
                guard ex.isCardio else { return false }
                if let titleSport {
                    return titleSport == sport
                }
                return ex.name == targetExName || ex.name == zhTitle || ex.name == enTitle
            }
            guard let ex = matchedExercise else { continue }
            let totalMins = ex.sets.reduce(0.0) { $0 + (Double($1.min) ?? 0) }
            let km = extractKM(from: w.note)
            let pace = extractPace(from: w.note)
            let prefix = isChinese ? "上次" : "Last"

            if isHero {
                var parts: [String] = []
                if let km {
                    parts.append(String(format: "%.1f km", km))
                }
                if totalMins > 0 {
                    let secs = Int((totalMins * 60).rounded())
                    parts.append(String(format: "%d:%02d", secs / 60, secs % 60))
                }
                if let pace {
                    parts.append(isChinese ? "配速 \(pace)" : "Pace \(pace)")
                }
                if !parts.isEmpty {
                    return "\(prefix) " + parts.joined(separator: " · ")
                }
            } else {
                if totalMins > 0 {
                    let m = Int(totalMins.rounded())
                    return isChinese ? "上次 \(m) 分钟" : "Last \(m) min"
                }
                if let km {
                    return String(format: "%@ %.1f km", prefix, km)
                }
            }
        }
        return nil
    }

    static func demoSummary(for sport: CardioSportKind, isChinese: Bool, isHero: Bool) -> String? {
        switch sport {
        case .outdoorRun:
            if isHero {
                return isChinese ? "上次 5.1 km · 28:40 · 配速 5'37\"" : "Last 5.1 km · 28:40 · Pace 5'37\""
            }
            return isChinese ? "上次 29 分钟" : "Last 29 min"
        case .outdoorWalk:
            return isChinese ? "上次 45 分钟" : "Last 45 min"
        case .indoorCycle:
            return isChinese ? "上次 35 分钟" : "Last 35 min"
        case .rowing:
            return isChinese ? "上次 20 分钟" : "Last 20 min"
        case .stairStepper:
            return isChinese ? "上次 25 分钟" : "Last 25 min"
        default:
            return nil
        }
    }

    private static func extractKM(from note: String) -> Double? {
        guard let range = note.range(of: #"(\d+(?:\.\d+)?)\s*(?:km|公里)"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let token = String(note[range])
        let num = token.filter { "0123456789.".contains($0) }
        return Double(num)
    }

    private static func extractPace(from note: String) -> String? {
        guard let range = note.range(of: #"\d{1,2}'\d{2}\""#, options: .regularExpression) else {
            return nil
        }
        return String(note[range])
    }
}

// MARK: - WCSessionDelegate

extension CardioController: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.refreshWatchConnectionState(session: session)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshWatchConnectionState(session: session)
        }
    }
}

// MARK: - HKWorkoutSessionDelegate（接收 Apple Watch 镜像遥测与状态同步）

extension CardioController: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            switch toState {
            case .paused:
                self.isPaused = true
                self.syncLiveActivity()
            case .running:
                self.isPaused = false
                self.syncLiveActivity()
            case .ended, .stopped:
                self.watchMirrorConnected = false
                BugLog.workoutSession(
                    action: "end",
                    type: "mirrored(\(self.sport.rawValue))",
                    source: "CardioController.didChangeTo(\(toState.rawValue))",
                    at: date
                )
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            BugLog.add("Cardio mirrored session error: \(error.localizedDescription)")
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let packets = data.compactMap { try? JSONDecoder().decode(CardioLivePacket.self, from: $0) }
        guard let latest = packets.last else { return }
        Task { @MainActor in
            self.elapsedSeconds = max(self.elapsedSeconds, latest.elapsedSeconds)
            if let bpm = latest.heartRateBPM {
                self.receiveHeartRate(bpm)
            }
            if latest.distanceMeters > 0 {
                self.distanceMeters = latest.distanceMeters
            }
            if latest.activeEnergyKcal > 0 {
                self.activeEnergyKcal = latest.activeEnergyKcal
            }
            self.isPaused = latest.isPaused
            if let s = CardioSportKind(rawValue: latest.sportRaw) {
                self.sport = s
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in
            self.watchMirrorConnected = false
            if self.isActive {
                self.hrDisconnectWarning = true
            }
        }
    }
}
