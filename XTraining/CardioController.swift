import Foundation
import HealthKit
import SwiftUI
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
    /// 2. 选中部位包含「有氧」（即使同时选了腿/胸等，或今天已练过力量）且今天还没有已完成的有氧记录 → 打开有氧列表页
    /// 3. 其他情况 → 打开常规记录页
    static func homeHeroAction(
        cardioWatchEnabled: Bool,
        isCardioActive: Bool,
        chosenParts: [String],
        todaysWorkouts: [Workout]
    ) -> CardioEntryAction {
        guard cardioWatchEnabled else { return .openEntryView }
        if isCardioActive { return .openLive }
        let hasCompletedCardioToday = todaysWorkouts.contains { w in
            w.cardioMin > 0 || w.exercises.contains(where: \.isCardio)
        }
        if chosenParts.contains("有氧") && !hasCompletedCardioToday {
            return .openCardioList
        }
        return .openEntryView
    }

    /// 首页固定「有氧」胶囊按钮路由：随时可进，计时中直接回计时页
    static func cardioQuickButtonAction(
        cardioWatchEnabled: Bool,
        isCardioActive: Bool
    ) -> CardioEntryAction {
        guard cardioWatchEnabled else { return .openEntryView }
        return isCardioActive ? .openLive : .openCardioList
    }

    /// 记录页（EntryView）点「有氧」部位或添加有氧类动作时路由
    static func entryCardioAction(
        cardioWatchEnabled: Bool,
        isCardioActive: Bool,
        exerciseName: String? = nil,
        addedPart: String? = nil
    ) -> CardioEntryAction {
        guard cardioWatchEnabled else { return .openEntryView }
        let isCardio = (addedPart == "有氧") || (exerciseName.map { Parts.of($0) == "有氧" } ?? false)
        guard isCardio else { return .openEntryView }
        return isCardioActive ? .openLive : .openCardioList
    }
}

// MARK: - iPhone 有氧训练主控制器（Apple Watch 镜像 / 小米手环 BLE 心率广播 / 手机计时）

@MainActor
final class CardioController: NSObject, ObservableObject {
    static let shared = CardioController()
    static let lastSportKey = "xt.cardioLastSport"
    static let preferredDeviceKey = "xt.cardioPreferredDevice"
    static let goalKeyPrefix = "xt.cardioGoal."

    @Published var isWatchConnected: Bool = false
    @Published var isActive: Bool = false
    @Published var isPaused: Bool = false
    @Published var sport: CardioSportKind = .outdoorRun
    @Published var deviceMode: CardioDeviceMode = .phoneOnly
    @Published var goalMinutes: Int? = nil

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

    private let defaults: UserDefaults
    private var startedAt: Date? = nil
    private var pausedAt: Date? = nil
    private var accumulatedPause: TimeInterval = 0
    private var lastHRAt: Date? = nil
    private var hrSamples: [Int] = []
    private var watchMirrorConnected: Bool = false
    private var watchSavedWorkout: Bool = false

    private var tickTask: Task<Void, Never>? = nil
    private var watchTimeoutTask: Task<Void, Never>? = nil
    private var phoneMetricsTask: Task<Void, Never>? = nil
    private var mirroredSession: HKWorkoutSession? = nil
    private var ble: HRBLE? = nil
    private var installedMirrorHandler = false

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

    func setGoal(_ minutes: Int?, for sport: CardioSportKind) {
        if let minutes, minutes > 0 {
            sportGoals[sport] = minutes
            defaults.set(minutes, forKey: Self.goalKeyPrefix + sport.rawValue)
        } else {
            sportGoals.removeValue(forKey: sport)
            defaults.removeObject(forKey: Self.goalKeyPrefix + sport.rawValue)
        }
    }

    private func loadPreferences() {
        if let raw = defaults.string(forKey: Self.lastSportKey), let s = CardioSportKind(rawValue: raw) {
            lastUsedSport = s
        }
        if let raw = defaults.string(forKey: Self.preferredDeviceKey), let m = CardioDeviceMode(rawValue: raw) {
            savedDevicePreference = m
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

    // MARK: - 安装 iOS 17+ Apple Watch 镜像回调

    func installMirroringHandler() {
        guard !installedMirrorHandler else { return }
        installedMirrorHandler = true
        guard HKHealthStore.isHealthDataAvailable() else { return }
        Health.shared.hk.workoutSessionMirroringStartHandler = { [weak self] mirrored in
            Task { @MainActor in
                self?.attachMirroredSession(mirrored)
            }
        }
    }

    private func attachMirroredSession(_ session: HKWorkoutSession) {
        watchTimeoutTask?.cancel()
        watchTimeoutTask = nil
        mirroredSession = session
        session.delegate = self
        watchMirrorConnected = true
        watchSavedWorkout = true
        if !isActive {
            startedAt = Date()
            accumulatedPause = 0
            isActive = true
            isPaused = false
            deviceMode = .appleWatch
            startTicker()
        }
        statusBanner = nil
        BugLog.add("Cardio: attached mirrored Apple Watch workout session")
    }

    // MARK: - 启动有氧会话（从 0 开始计时）

    func startSession(
        sport: CardioSportKind,
        deviceMode: CardioDeviceMode? = nil,
        goalMinutes: Int? = nil,
        at now: Date = Date()
    ) async {
        let resolvedMode = deviceMode ?? effectiveDeviceMode
        let resolvedGoal = goalMinutes ?? sportGoals[sport]
        resetSessionState()

        self.sport = sport
        self.deviceMode = resolvedMode
        self.goalMinutes = resolvedGoal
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

        if FeatureFlags.workoutMusic {
            activeMusicWorkoutID = "cardio-\(UUID().uuidString)"
            WorkoutMusicRecorder.shared.start(
                workoutID: activeMusicWorkoutID,
                title: sport.title(isChinese: AppLang.isChinese),
                date: Day.today
            )
        }

        _ = await ensureCardioHealthPermissions()
        startTicker()

        switch resolvedMode {
        case .appleWatch:
            await launchWatchWorkoutOrFallback(sport: sport)
        case .xiaomiBand:
            startXiaomiBandBLE()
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
        let isZh = AppLang.isChinese
        guard HKHealthStore.isHealthDataAvailable() else {
            fallbackToPhone(reason: isZh ? "当前设备不支持 Apple Watch 联动，已切换为手机计时" : "Apple Watch unavailable — switched to phone timer")
            return
        }
        if WCSession.isSupported() {
            refreshWatchConnectionState(session: WCSession.default)
        }
        if !isWatchConnected {
            fallbackToPhone(reason: isZh ? "未检测到已配对且安装 X Training 的 Apple Watch，已自动切换为手机计时" : "No paired Apple Watch with X Training found — switched to phone timer")
            return
        }

        statusBanner = isZh ? "正在唤起 Apple Watch…" : "Launching Apple Watch…"
        let cfg = sport.makeHKConfiguration()
        do {
            try await startWatchAppAsync(configuration: cfg)
            watchTimeoutTask?.cancel()
            watchTimeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard let self, !Task.isCancelled, self.isActive, self.deviceMode == .appleWatch, !self.watchMirrorConnected else { return }
                self.fallbackToPhone(
                    reason: isZh
                        ? "手表暂未响应，已自动切换为手机计时（手表端仍可独立记录）"
                        : "Watch did not respond — switched to phone timer"
                )
            }
        } catch {
            BugLog.add("Cardio startWatchApp error: \(error.localizedDescription)")
            fallbackToPhone(
                reason: isZh
                    ? "无法唤起 Apple Watch，已自动退回手机计时"
                    : "Could not start Apple Watch — switched to phone timer"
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

    private func fallbackToPhone(reason: String) {
        watchTimeoutTask?.cancel()
        watchTimeoutTask = nil
        deviceMode = .phoneOnly
        watchMirrorConnected = false
        watchSavedWorkout = false
        statusBanner = reason
        startPhoneMetricsPolling()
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

    private func receiveHeartRate(_ bpm: Int) {
        guard bpm > 30, bpm < 235 else { return }
        currentBPM = bpm
        lastHRAt = Date()
        hrDisconnectWarning = false
        hrSamples.append(bpm)
        averageBPM = Int((Double(hrSamples.reduce(0, +)) / Double(hrSamples.count)).rounded())
        HRLog.add(bpm)
    }

    // MARK: - 定时刷新 & 10 秒心率断连监测 & 手机端步数/距离同步

    private func startTicker() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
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

        if (deviceMode == .appleWatch && watchMirrorConnected) || deviceMode == .xiaomiBand {
            if let last = lastHRAt {
                hrDisconnectWarning = CardioMetricsFormatter.isHRDisconnected(lastHRDate: last, now: now, threshold: 10)
            } else if let startedAt, now.timeIntervalSince(startedAt) > 12 {
                hrDisconnectWarning = true
            }
        } else {
            hrDisconnectWarning = false
        }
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
            Task { try? await session.sendToRemoteWorkoutSession(data: data) }
        }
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
        let localDist = distanceMeters
        let localKcal = activeEnergyKcal
        let avgHR: Int? = hrSamples.isEmpty ? currentBPM : Int((Double(hrSamples.reduce(0, +)) / Double(hrSamples.count)).rounded())

        sendMirrorCommand("end")
        mirroredSession?.end()
        mirroredSession = nil
        ble?.stop()
        ble = nil
        tickTask?.cancel(); tickTask = nil
        watchTimeoutTask?.cancel(); watchTimeoutTask = nil
        phoneMetricsTask?.cancel(); phoneMetricsTask = nil
        HRLog.flush()

        isActive = false
        isPaused = false

        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if DemoMode.active || isUnitTest { return }

        let external = await fetchOverlappingExternalWorkouts(start: start, end: end)
        let bundleID = Bundle.main.bundleIdentifier ?? "com.kaigreen.xtraining"
        let decision = CardioWorkoutDedup.decide(
            deviceMode: savedMode,
            watchSavedWorkout: didWatchSave,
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

        // 有氧计时结束时也采集本段耳机音频分贝并写入音乐记录
        if FeatureFlags.workoutMusic {
            let exposure = await Health.shared.fetchHeadphoneExposure(start: start, end: end)
            if WorkoutMusicRecorder.shared.activeSession != nil {
                WorkoutMusicRecorder.shared.finishAndSave(
                    workoutTitle: savedSport.title(isChinese: AppLang.isChinese),
                    startDate: start,
                    endDate: end,
                    headphoneExposure: exposure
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
        tickTask?.cancel(); tickTask = nil
        watchTimeoutTask?.cancel(); watchTimeoutTask = nil
        phoneMetricsTask?.cancel(); phoneMetricsTask = nil
        ble?.stop(); ble = nil
        mirroredSession = nil
        elapsedSeconds = 0
        currentBPM = nil
        averageBPM = nil
        sessionSteps = 0
        distanceMeters = 0
        activeEnergyKcal = 0
        statusBanner = nil
        hrDisconnectWarning = false
        bleStatusText = ""
        pausedAt = nil
        accumulatedPause = 0
        lastHRAt = nil
        hrSamples = []
        watchMirrorConnected = false
        watchSavedWorkout = false
    }

    func seedDemoLiveMetrics() {
        sport = .outdoorRun
        deviceMode = .appleWatch
        goalMinutes = nil
        elapsedSeconds = 12 * 60 + 34
        currentBPM = 142
        averageBPM = 136
        sessionSteps = 2140
        distanceMeters = 1860
        activeEnergyKcal = 148
        isActive = true
        isPaused = false
        statusBanner = nil
        hrDisconnectWarning = false
        isWatchConnected = true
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
            case .running:
                self.isPaused = false
            case .ended, .stopped:
                self.watchMirrorConnected = false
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
