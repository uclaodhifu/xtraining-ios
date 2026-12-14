import Foundation
import HealthKit

// MARK: - watchOS 10+ 伴侣端有氧训练管理器（HKWorkoutSession + HKLiveWorkoutBuilder + 镜像到 iPhone）

@MainActor
final class WatchWorkoutManager: NSObject, ObservableObject {
    static let shared = WatchWorkoutManager()

    @Published var isRunning: Bool = false
    @Published var isPaused: Bool = false
    @Published var sport: CardioSportKind = .outdoorRun
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var heartRateBPM: Int? = nil
    @Published var distanceMeters: Double = 0
    @Published var activeEnergyKcal: Double = 0
    @Published var errorMessage: String? = nil

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession? = nil
    private var builder: HKLiveWorkoutBuilder? = nil
    private var startedAt: Date? = nil
    private var pausedAt: Date? = nil
    private var accumulatedPause: TimeInterval = 0
    private var uiTimerTask: Task<Void, Never>? = nil
    private var lastMirrorSentAt: Date = .distantPast

    func start(sport: CardioSportKind) {
        let cfg = HKWorkoutConfiguration()
        switch sport {
        case .outdoorRun:
            cfg.activityType = .running
            cfg.locationType = .outdoor
        case .indoorRun:
            cfg.activityType = .running
            cfg.locationType = .indoor
        case .outdoorWalk:
            cfg.activityType = .walking
            cfg.locationType = .outdoor
        case .indoorWalk:
            cfg.activityType = .walking
            cfg.locationType = .indoor
        case .indoorCycle:
            cfg.activityType = .cycling
            cfg.locationType = .indoor
        case .outdoorCycle:
            cfg.activityType = .cycling
            cfg.locationType = .outdoor
        case .stairStepper:
            cfg.activityType = .stairClimbing
            cfg.locationType = .indoor
        case .elliptical:
            cfg.activityType = .elliptical
            cfg.locationType = .indoor
        case .rowing:
            cfg.activityType = .rowing
            cfg.locationType = .indoor
        case .jumpRope:
            cfg.activityType = .jumpRope
            cfg.locationType = .indoor
        case .swimming:
            cfg.activityType = .swimming
            cfg.locationType = .indoor
        case .hiit:
            cfg.activityType = .highIntensityIntervalTraining
            cfg.locationType = .indoor
        case .other:
            cfg.activityType = .other
            cfg.locationType = .indoor
        }
        start(configuration: cfg)
    }

    func start(configuration: HKWorkoutConfiguration) {
        self.sport = Self.sportKind(from: configuration.activityType)
        Task {
            await requestPermissionsIfNeeded()
            do {
                let s = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
                let b = s.associatedWorkoutBuilder()
                b.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
                s.delegate = self
                b.delegate = self

                session = s
                builder = b
                startedAt = Date()
                pausedAt = nil
                accumulatedPause = 0
                elapsedSeconds = 0
                heartRateBPM = nil
                distanceMeters = 0
                activeEnergyKcal = 0
                errorMessage = nil
                isRunning = true
                isPaused = false

                // watchOS 10+: 启动镜像把实时心率/距离/卡路里发给 iPhone
                try? await s.startMirroringToCompanionDevice()

                let now = Date()
                s.startActivity(with: now)
                try await b.beginCollection(at: now)
                startUITimer()
                sendMirrorPacket(command: nil)
            } catch {
                errorMessage = error.localizedDescription
                isRunning = false
            }
        }
    }

    func togglePause() {
        guard let session else { return }
        if isPaused {
            session.resume()
            if let pausedAt {
                accumulatedPause += Date().timeIntervalSince(pausedAt)
            }
            pausedAt = nil
            isPaused = false
        } else {
            session.pause()
            pausedAt = Date()
            isPaused = true
        }
        sendMirrorPacket(command: nil)
    }

    func end() {
        uiTimerTask?.cancel()
        uiTimerTask = nil
        let s = session
        let b = builder
        session = nil
        builder = nil
        isRunning = false
        isPaused = false

        s?.end()
        let endDate = Date()
        Task {
            if let b {
                try? await b.endCollection(at: endDate)
                _ = try? await b.finishWorkout()
            }
        }
    }

    private func requestPermissionsIfNeeded() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.distanceCycling),
        ]
        let read: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.distanceCycling),
        ]
        _ = try? await healthStore.requestAuthorization(toShare: share, read: read)
    }

    private func startUITimer() {
        uiTimerTask?.cancel()
        uiTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.isRunning else { break }
                if !self.isPaused, let startedAt = self.startedAt {
                    self.elapsedSeconds = max(0, Date().timeIntervalSince(startedAt) - self.accumulatedPause)
                }
                if Date().timeIntervalSince(self.lastMirrorSentAt) >= 1.0 {
                    self.lastMirrorSentAt = Date()
                    self.sendMirrorPacket(command: nil)
                }
            }
        }
    }

    private func sendMirrorPacket(command: String?) {
        guard let session else { return }
        let pkt = CardioLivePacket(
            elapsedSeconds: elapsedSeconds,
            heartRateBPM: heartRateBPM,
            distanceMeters: distanceMeters,
            activeEnergyKcal: activeEnergyKcal,
            isPaused: isPaused,
            sportRaw: sport.rawValue,
            goalMinutes: nil,
            command: command
        )
        guard let data = try? JSONEncoder().encode(pkt) else { return }
        Task {
            try? await session.sendToRemoteWorkoutSession(data: data)
        }
    }

    private static func sportKind(from type: HKWorkoutActivityType) -> CardioSportKind {
        switch type {
        case .running: return .outdoorRun
        case .walking: return .outdoorWalk
        case .cycling: return .indoorCycle
        case .stairClimbing: return .stairStepper
        case .elliptical: return .elliptical
        case .rowing: return .rowing
        case .jumpRope: return .jumpRope
        case .swimming: return .swimming
        case .highIntensityIntervalTraining: return .hiit
        case .other: return .other
        default: return .outdoorRun
        }
    }
}

extension WatchWorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in
            switch toState {
            case .paused:
                self.isPaused = true
                if self.pausedAt == nil { self.pausedAt = date }
            case .running:
                if let p = self.pausedAt {
                    self.accumulatedPause += date.timeIntervalSince(p)
                    self.pausedAt = nil
                }
                self.isPaused = false
            case .ended, .stopped:
                self.isRunning = false
                self.isPaused = false
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            self.errorMessage = error.localizedDescription
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let commands = data.compactMap { (try? JSONDecoder().decode(CardioLivePacket.self, from: $0))?.command }
        guard let cmd = commands.last else { return }
        Task { @MainActor in
            switch cmd {
            case "pause":
                if !self.isPaused { self.togglePause() }
            case "resume":
                if self.isPaused { self.togglePause() }
            case "end":
                self.end()
            default:
                break
            }
        }
    }
}

extension WatchWorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        var newHR: Int? = nil
        var newKcal: Double? = nil
        var newDist: Double? = nil

        let hrType = HKQuantityType(.heartRate)
        if collectedTypes.contains(hrType),
           let q = workoutBuilder.statistics(for: hrType)?.mostRecentQuantity() {
            let bpm = Int(q.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
            if bpm > 0 { newHR = bpm }
        }

        let kcalType = HKQuantityType(.activeEnergyBurned)
        if collectedTypes.contains(kcalType),
           let q = workoutBuilder.statistics(for: kcalType)?.sumQuantity() {
            newKcal = q.doubleValue(for: .kilocalorie())
        }

        let distRun = HKQuantityType(.distanceWalkingRunning)
        let distCyc = HKQuantityType(.distanceCycling)
        if collectedTypes.contains(distRun),
           let q = workoutBuilder.statistics(for: distRun)?.sumQuantity() {
            newDist = q.doubleValue(for: .meter())
        } else if collectedTypes.contains(distCyc),
                  let q = workoutBuilder.statistics(for: distCyc)?.sumQuantity() {
            newDist = q.doubleValue(for: .meter())
        }

        Task { @MainActor in
            if let newHR { self.heartRateBPM = newHR }
            if let newKcal { self.activeEnergyKcal = newKcal }
            if let newDist { self.distanceMeters = newDist }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
