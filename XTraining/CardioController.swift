import Foundation
import HealthKit
import SwiftUI
import WatchConnectivity

// MARK: - CardioSportKind -> HealthKit 映射

extension CardioSportKind {
    var hkActivityType: HKWorkoutActivityType {
        switch self {
        case .outdoorRun: return .running
        case .indoorCycle: return .cycling
        case .stairStepper: return .stairClimbing
        case .elliptical: return .elliptical
        }
    }

    var hkLocationType: HKWorkoutSessionLocationType {
        isIndoor ? .indoor : .outdoor
    }

    func makeHKConfiguration() -> HKWorkoutConfiguration {
        let cfg = HKWorkoutConfiguration()
        cfg.activityType = hkActivityType
        cfg.locationType = hkLocationType
        return cfg
    }
}

// MARK: - iPhone 有氧训练主控制器（Apple Watch 镜像 / 小米手环 BLE 心率广播 / 手机计时）

@MainActor
final class CardioController: NSObject, ObservableObject {
    static let shared = CardioController()

    @Published var isWatchConnected: Bool = false
    @Published var isActive: Bool = false
    @Published var isPaused: Bool = false
    @Published var sport: CardioSportKind = .outdoorRun
    @Published var deviceMode: CardioDeviceMode = .appleWatch
    @Published var goalMinutes: Int = 30

    @Published var elapsedSeconds: TimeInterval = 0
    @Published var currentBPM: Int? = nil
    @Published var distanceMeters: Double = 0
    @Published var activeEnergyKcal: Double = 0
    @Published var statusBanner: String? = nil
    @Published var hrDisconnectWarning: Bool = false
    @Published var bleStatusText: String = ""
    @Published var lastSavedSummary: String? = nil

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

    override init() {
        super.init()
        if DemoMode.active {
            isWatchConnected = true
        }
        setupWatchConnectivity()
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
            // 手表主动发起时同步进入实时界面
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

    // MARK: - 启动有氧会话

    func startSession(sport: CardioSportKind, deviceMode: CardioDeviceMode, goalMinutes: Int) async {
        resetSessionState()
        self.sport = sport
        self.deviceMode = deviceMode
        self.goalMinutes = max(5, goalMinutes)
        self.startedAt = Date()
        self.isActive = true
        self.isPaused = false

        if DemoMode.active {
            seedDemoLiveMetrics()
            return
        }

        // 确保 HealthKit 有氧读写权限（权限被拒也不崩溃，照常手机计时）
        _ = await ensureCardioHealthPermissions()
        startTicker()

        switch deviceMode {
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
            // 等待最多 10 秒建立镜像，超时则明确提示并自动退回手机计时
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
        HRLog.add(bpm)
    }

    // MARK: - 定时刷新 & 10 秒心率断连监测 & 手机端步数/距离同步

    private func startTicker() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isActive else { break }
                self.onSecondTick()
            }
        }
    }

    private func onSecondTick() {
        let now = Date()
        if !isPaused, let startedAt {
            if !(deviceMode == .appleWatch && watchMirrorConnected) {
                elapsedSeconds = max(0, now.timeIntervalSince(startedAt) - accumulatedPause)
            }
            // 手机/手环模式若没有实时卡路里，用 MET 公式平滑估算
            if deviceMode != .appleWatch || !watchMirrorConnected {
                let hours = elapsedSeconds / 3600.0
                let estKcal = max(activeEnergyKcal, sport.estimatedMET * 70.0 * hours)
                activeEnergyKcal = estKcal
            }
        }

        // 心率断连 10 秒提示（Apple Watch 与小米手环模式生效；连接后或超过 12 秒无心率触发）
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
        let distType: HKQuantityType = (sport == .indoorCycle) ? HKQuantityType(.distanceCycling) : HKQuantityType(.distanceWalkingRunning)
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
    }

    // MARK: - 暂停 / 继续 / 结束并保存

    func togglePause() {
        guard isActive else { return }
        Haptic.tap(.medium)
        if isPaused {
            isPaused = false
            if let pausedAt {
                accumulatedPause += Date().timeIntervalSince(pausedAt)
            }
            pausedAt = nil
            mirroredSession?.resume()
            sendMirrorCommand("resume")
        } else {
            isPaused = true
            pausedAt = Date()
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
        let finalElapsed = max(elapsedSeconds, isPaused ? elapsedSeconds : end.timeIntervalSince(start) - accumulatedPause)
        let savedSport = sport
        let savedMode = deviceMode
        let didWatchSave = watchSavedWorkout
        let localDist = distanceMeters
        let localKcal = activeEnergyKcal
        let avgHR: Int? = hrSamples.isEmpty ? currentBPM : Int((Double(hrSamples.reduce(0, +)) / Double(hrSamples.count)).rounded())

        // 停止镜像与蓝牙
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

        if DemoMode.active { return }

        // 读取同时段外部 HealthKit workout（如小米运动健康 / Apple Watch 已同步记录），执行合并与去重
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

        // 若需要写回 HealthKit（手机计时或小米手环未在健康里重复写入），写且仅写一条 HKWorkout
        if decision.shouldWriteToHealthKit && finalElapsed >= 30 {
            await saveSingleWorkoutToHealthKit(
                sport: savedSport,
                start: start,
                end: end,
                distanceMeters: decision.mergedDistanceMeters,
                energyKcal: decision.mergedEnergyKcal
            )
        }

        // 写入 App Store（今日训练 + 进步页强度条 + 历史）
        let mins = max(1, Int((finalElapsed / 60.0).rounded()))
        var w = Workout()
        w.date = Day.today
        w.parts = ["有氧"]
        w.title = savedSport.title(isChinese: AppLang.isChinese)
        w.exercises = [Exercise(name: savedSport.exerciseName, sets: [SetRow(min: "\(mins)")])]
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
        w.note = noteParts.joined(separator: " · ")
        w.createdAt = start.timeIntervalSince1970 * 1000
        w.editedAt = end.timeIntervalSince1970
        store.upsert(w)
        lastSavedSummary = w.note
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
                let t: HKQuantityType = (sport == .indoorCycle) ? HKQuantityType(.distanceCycling) : HKQuantityType(.distanceWalkingRunning)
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
        goalMinutes = 30
        elapsedSeconds = 12 * 60 + 34
        currentBPM = 142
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
