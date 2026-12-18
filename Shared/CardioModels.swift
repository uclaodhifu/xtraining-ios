import Foundation

// MARK: - 有氧运动与设备模式（iOS 主 App 与 watchOS 伴侣 App 共享纯数据模型）

enum CardioMode: String, CaseIterable, Codable, Identifiable, Equatable {
    case open
    case goal
    case intervals

    var id: String { rawValue }

    func title(isChinese: Bool) -> String {
        switch self {
        case .open: return isChinese ? "自由" : "Open"
        case .goal: return isChinese ? "目标" : "Goal"
        case .intervals: return isChinese ? "间歇" : "Intervals"
        }
    }
}

struct CardioIntervalPhase: Equatable {
    let round: Int
    let totalRounds: Int
    let isFast: Bool
    let segmentIndex: Int
    let segmentDurationSeconds: TimeInterval
    let segmentElapsedSeconds: TimeInterval
    let segmentRemainingSeconds: TimeInterval
    let isCompleted: Bool

    var segmentProgress: Double {
        guard segmentDurationSeconds > 0 else { return isCompleted ? 1 : 0 }
        if isCompleted { return 1 }
        return min(1, max(0, segmentElapsedSeconds / segmentDurationSeconds))
    }

    func label(isChinese: Bool) -> String {
        if isCompleted {
            return isChinese ? "间歇已完成" : "Intervals Complete"
        }
        let phaseText = isFast ? (isChinese ? "快跑" : "Fast") : (isChinese ? "慢跑" : "Recover")
        return isChinese ? "第 \(round)/\(totalRounds) 轮 · \(phaseText)" : "Round \(round)/\(totalRounds) · \(phaseText)"
    }
}

struct CardioIntervalConfig: Codable, Equatable, Hashable {
    var fastMinutes: Int = 1
    var slowMinutes: Int = 2
    var rounds: Int = 6

    init(fastMinutes: Int = 1, slowMinutes: Int = 2, rounds: Int = 6) {
        self.fastMinutes = max(1, min(30, fastMinutes))
        self.slowMinutes = max(1, min(30, slowMinutes))
        self.rounds = max(1, min(30, rounds))
    }

    var totalMinutes: Int {
        max(1, (fastMinutes + slowMinutes) * rounds)
    }

    var totalSeconds: TimeInterval {
        TimeInterval(totalMinutes * 60)
    }

    func summaryText(isChinese: Bool) -> String {
        if isChinese {
            return "快 \(fastMinutes) 分 + 慢 \(slowMinutes) 分 × \(rounds) 轮"
        }
        return "\(fastMinutes)m fast + \(slowMinutes)m slow × \(rounds)"
    }

    func phase(at elapsedSeconds: TimeInterval) -> CardioIntervalPhase {
        let elapsed = max(0, elapsedSeconds)
        let fastSec = TimeInterval(fastMinutes * 60)
        let slowSec = TimeInterval(slowMinutes * 60)
        let cycleSec = fastSec + slowSec
        let totalSec = cycleSec * TimeInterval(rounds)

        if elapsed >= totalSec {
            return CardioIntervalPhase(
                round: rounds,
                totalRounds: rounds,
                isFast: false,
                segmentIndex: rounds * 2,
                segmentDurationSeconds: slowSec,
                segmentElapsedSeconds: slowSec,
                segmentRemainingSeconds: 0,
                isCompleted: true
            )
        }

        let roundIdx = min(rounds - 1, Int(elapsed / cycleSec))
        let inCycle = elapsed - TimeInterval(roundIdx) * cycleSec
        if inCycle < fastSec {
            return CardioIntervalPhase(
                round: roundIdx + 1,
                totalRounds: rounds,
                isFast: true,
                segmentIndex: roundIdx * 2,
                segmentDurationSeconds: fastSec,
                segmentElapsedSeconds: inCycle,
                segmentRemainingSeconds: max(0, fastSec - inCycle),
                isCompleted: false
            )
        } else {
            let inSlow = inCycle - fastSec
            return CardioIntervalPhase(
                round: roundIdx + 1,
                totalRounds: rounds,
                isFast: false,
                segmentIndex: roundIdx * 2 + 1,
                segmentDurationSeconds: slowSec,
                segmentElapsedSeconds: inSlow,
                segmentRemainingSeconds: max(0, slowSec - inSlow),
                isCompleted: false
            )
        }
    }
}

struct CardioRingMetrics: Equatable {
    let outerProgress: Double
    let innerProgress: Double?
    let percentInt: Int?
    let remainingSeconds: TimeInterval?
    let tickCount: Int
    let goalReached: Bool

    static func compute(
        elapsedSeconds: TimeInterval,
        goalMinutes: Int?,
        intervalConfig: CardioIntervalConfig?
    ) -> CardioRingMetrics {
        let elapsed = max(0, elapsedSeconds)
        if let cfg = intervalConfig {
            let totalSec = max(60, cfg.totalSeconds)
            let raw = elapsed / totalSec
            let clamped = min(1.0, max(0.0, raw))
            let phase = cfg.phase(at: elapsed)
            let rem = max(0, totalSec - elapsed)
            let ticks = max(1, cfg.totalMinutes >= 10 ? cfg.totalMinutes / 5 : cfg.rounds)
            return CardioRingMetrics(
                outerProgress: clamped,
                innerProgress: phase.segmentProgress,
                percentInt: min(100, Int((clamped * 100.0).rounded(.down))),
                remainingSeconds: rem,
                tickCount: ticks,
                goalReached: elapsed >= totalSec
            )
        }
        if let goal = goalMinutes, goal > 0 {
            let totalSec = Double(goal * 60)
            let raw = elapsed / totalSec
            let clamped = min(1.0, max(0.0, raw))
            let rem = max(0, totalSec - elapsed)
            let ticks = max(1, goal / 5)
            return CardioRingMetrics(
                outerProgress: clamped,
                innerProgress: nil,
                percentInt: min(100, Int((clamped * 100.0).rounded(.down))),
                remainingSeconds: rem,
                tickCount: ticks,
                goalReached: elapsed >= totalSec
            )
        }
        // 自由模式：每 5 分钟走一圈，不显示百分比和剩余时间
        let lapSeconds: TimeInterval = 300
        let lapProgress = elapsed.truncatingRemainder(dividingBy: lapSeconds) / lapSeconds
        return CardioRingMetrics(
            outerProgress: lapProgress,
            innerProgress: nil,
            percentInt: nil,
            remainingSeconds: nil,
            tickCount: 5,
            goalReached: false
        )
    }
}

enum CardioSportKind: String, CaseIterable, Codable, Identifiable {
    // 兼容旧版 4 个 rawValue 不变
    case outdoorRun = "outdoorRun"
    case indoorRun = "indoorRun"
    case outdoorWalk = "outdoorWalk"
    case indoorWalk = "indoorWalk"
    case indoorCycle = "indoorCycle"
    case outdoorCycle = "outdoorCycle"
    case stairStepper = "stairStepper"
    case elliptical = "elliptical"
    case rowing = "rowing"
    case jumpRope = "jumpRope"
    case swimming = "swimming"
    case hiit = "hiit"
    case other = "other"

    var id: String { rawValue }

    func title(isChinese: Bool) -> String {
        switch self {
        case .outdoorRun: return isChinese ? "户外跑步" : "Outdoor Run"
        case .indoorRun: return isChinese ? "室内跑步" : "Indoor Run"
        case .outdoorWalk: return isChinese ? "户外步行" : "Outdoor Walk"
        case .indoorWalk: return isChinese ? "室内步行" : "Indoor Walk"
        case .indoorCycle: return isChinese ? "动感单车" : "Indoor Cycle"
        case .outdoorCycle: return isChinese ? "户外骑行" : "Outdoor Cycle"
        case .stairStepper: return isChinese ? "爬楼机" : "Stair Stepper"
        case .elliptical: return isChinese ? "椭圆机" : "Elliptical"
        case .rowing: return isChinese ? "划船机" : "Rowing"
        case .jumpRope: return isChinese ? "跳绳" : "Jump Rope"
        case .swimming: return isChinese ? "游泳" : "Swimming"
        case .hiit: return "HIIT"
        case .other: return isChinese ? "其他" : "Other"
        }
    }

    func subtitle(isChinese: Bool) -> String {
        if usesGPS {
            return isChinese ? "GPS · 配速" : "GPS · Pace"
        }
        return isChinese ? "室内" : "Indoor"
    }

    /// 全部采用 iOS 17+ / watchOS 10+ 原生 SF Symbols
    var symbolName: String {
        switch self {
        case .outdoorRun: return "figure.run"
        case .indoorRun: return "figure.run.circle"
        case .outdoorWalk: return "figure.walk"
        case .indoorWalk: return "figure.walk.circle"
        case .indoorCycle: return "figure.indoor.cycle"
        case .outdoorCycle: return "figure.outdoor.cycle"
        case .stairStepper: return "figure.stairs"
        case .elliptical: return "figure.elliptical"
        case .rowing: return "figure.rower"
        case .jumpRope: return "figure.jumprope"
        case .swimming: return "figure.pool.swim"
        case .hiit: return "figure.highintensity.intervaltraining"
        case .other: return "figure.mixed.cardio"
        }
    }

    var usesGPS: Bool {
        switch self {
        case .outdoorRun, .outdoorWalk, .outdoorCycle:
            return true
        default:
            return false
        }
    }

    var isIndoor: Bool {
        !usesGPS
    }

    /// 写入 XTraining Store 训练记录时使用的动作名称（与 Parts.library["有氧"] 一致）
    var exerciseName: String {
        switch self {
        case .outdoorRun, .indoorRun: return "跑步"
        case .outdoorWalk, .indoorWalk: return "快走"
        case .indoorCycle, .outdoorCycle: return "单车"
        case .stairStepper: return "爬楼机"
        case .elliptical: return "椭圆机"
        case .rowing: return "划船机"
        case .jumpRope: return "跳绳"
        case .swimming: return "游泳"
        case .hiit, .other: return "有氧"
        }
    }

    /// 手机无手表估算消耗的参考 MET 值
    var estimatedMET: Double {
        switch self {
        case .outdoorRun: return 8.8
        case .indoorRun: return 8.2
        case .outdoorWalk: return 3.8
        case .indoorWalk: return 3.5
        case .indoorCycle: return 7.5
        case .outdoorCycle: return 8.0
        case .stairStepper: return 8.0
        case .elliptical: return 6.5
        case .rowing: return 7.8
        case .jumpRope: return 10.5
        case .swimming: return 8.5
        case .hiit: return 9.5
        case .other: return 6.0
        }
    }
}

enum CardioDeviceMode: String, CaseIterable, Codable, Identifiable {
    case appleWatch
    case xiaomiBand
    case airpods
    case phoneOnly

    var id: String { rawValue }

    func title(isChinese: Bool) -> String {
        switch self {
        case .appleWatch: return "Apple Watch"
        case .xiaomiBand: return isChinese ? "小米手环" : "Mi Band"
        case .airpods: return "AirPods"
        case .phoneOnly: return isChinese ? "只用手机" : "Phone Only"
        }
    }

    func subtitle(isChinese: Bool) -> String {
        switch self {
        case .appleWatch: return isChinese ? "自动开始" : "Auto-start"
        case .xiaomiBand: return isChinese ? "心率广播" : "HR Broadcast"
        case .airpods: return isChinese ? "耳机心率（AirPods Pro 3）" : "Earbud HR (AirPods Pro 3)"
        case .phoneOnly: return isChinese ? "计时" : "Timer"
        }
    }

    func pillLabel(isWatchConnected: Bool, isChinese: Bool) -> String {
        switch self {
        case .appleWatch:
            if isWatchConnected {
                return isChinese ? "Apple Watch 已连接" : "Watch Connected"
            }
            return isChinese ? "Apple Watch" : "Apple Watch"
        case .xiaomiBand:
            return isChinese ? "小米手环" : "Mi Band"
        case .airpods:
            return "AirPods"
        case .phoneOnly:
            return isChinese ? "只用手机" : "Phone Only"
        }
    }

    var pillSymbol: String {
        switch self {
        case .appleWatch: return "applewatch"
        case .xiaomiBand: return "dot.radiowaves.left.and.right"
        case .airpods: return "airpodspro"
        case .phoneOnly: return "iphone"
        }
    }

    func startButtonTitle(isChinese: Bool) -> String {
        switch self {
        case .appleWatch: return isChinese ? "在手表上开始" : "Start on Watch"
        case .xiaomiBand: return isChinese ? "开始蓝牙心率计时" : "Start with Band HR"
        case .airpods: return isChinese ? "开始 AirPods 心率计时" : "Start with AirPods HR"
        case .phoneOnly: return isChinese ? "开始手机计时" : "Start Phone Timer"
        }
    }

    func liveStatusLabel(isChinese: Bool) -> String {
        switch self {
        case .appleWatch: return isChinese ? "手表记录中" : "Recording on Watch"
        case .xiaomiBand: return isChinese ? "小米手环心率广播" : "Mi Band HR Broadcast"
        case .airpods: return isChinese ? "AirPods 心率" : "AirPods HR"
        case .phoneOnly: return isChinese ? "手机计时中" : "Phone Timer"
        }
    }
}

enum CardioDeviceResolver {
    /// 自动选择设备：若用户手动切换过则记住上次选择；否则优先 Apple Watch → 小米手环 → 只用手机
    static func resolve(
        isWatchConnected: Bool,
        isBandPaired: Bool,
        savedPreferenceRaw: String?
    ) -> CardioDeviceMode {
        if let raw = savedPreferenceRaw, let pref = CardioDeviceMode(rawValue: raw) {
            return pref
        }
        if isWatchConnected { return .appleWatch }
        if isBandPaired { return .xiaomiBand }
        return .phoneOnly
    }
}

// MARK: - 心率五区间（Z1-Z5）

enum CardioHRZone: Int, CaseIterable, Codable, Equatable {
    case zone1 = 1
    case zone2 = 2
    case zone3 = 3
    case zone4 = 4
    case zone5 = 5

    static func zone(forBPM bpm: Int, maxHR: Int = 190) -> CardioHRZone {
        let safeMax = max(120, maxHR)
        let ratio = Double(bpm) / Double(safeMax)
        if ratio < 0.60 { return .zone1 }
        if ratio < 0.70 { return .zone2 }
        if ratio < 0.80 { return .zone3 }
        if ratio < 0.90 { return .zone4 }
        return .zone5
    }

    func label(isChinese: Bool) -> String {
        isChinese ? "区间 \(rawValue)" : "Zone \(rawValue)"
    }

    var colorHex: UInt32 {
        switch self {
        case .zone1: return 0x38BDF8
        case .zone2: return 0x30D158
        case .zone3: return 0xFFD60A
        case .zone4: return 0xFF9F0A
        case .zone5: return 0xFF3B30
        }
    }
}

// MARK: - 手表与手机镜像数据包（watchOS 10+ / iOS 17+ HKWorkoutSession mirroring）

struct CardioLivePacket: Codable, Equatable {
    var elapsedSeconds: TimeInterval
    var heartRateBPM: Int?
    var distanceMeters: Double
    var activeEnergyKcal: Double
    var isPaused: Bool
    var sportRaw: String
    var goalMinutes: Int?
    /// 控制指令："pause" / "resume" / "end" / nil（遥测帧）
    var command: String? = nil
}

// MARK: - 格式化与断连检测纯函数

enum CardioMetricsFormatter {
    static func elapsedMMSS(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func elapsedTenths(_ seconds: TimeInterval) -> String {
        let safe = max(0, seconds)
        if safe >= 3600 {
            return elapsedMMSS(safe)
        }
        let totalTenths = Int((safe * 10.0).rounded(.down))
        let mins = totalTenths / 600
        let secs = (totalTenths % 600) / 10
        let tenths = totalTenths % 10
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }

    static func remainingMMSS(_ remainingSeconds: TimeInterval) -> String {
        let total = max(0, Int(remainingSeconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func elapsedWatch(_ seconds: TimeInterval) -> String {
        let safe = max(0, seconds)
        let totalCentis = Int((safe * 100.0).rounded(.down))
        let mins = totalCentis / 6000
        let secs = (totalCentis % 6000) / 100
        let centis = totalCentis % 100
        return String(format: "%02d:%02d.%02d", mins, secs, centis)
    }

    static func paceString(distanceMeters: Double, elapsedSeconds: TimeInterval) -> String {
        guard distanceMeters >= 30, elapsedSeconds >= 10 else { return "--'--\"" }
        let secPerKm = elapsedSeconds / (distanceMeters / 1000.0)
        guard secPerKm.isFinite, secPerKm > 60, secPerKm < 3600 else { return "--'--\"" }
        let totalSec = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"", totalSec / 60, totalSec % 60)
    }

    static func remainingGoalString(elapsedSeconds: TimeInterval, goalMinutes: Int, isChinese: Bool) -> String {
        let goalSec = max(60, goalMinutes * 60)
        let diff = goalSec - Int(elapsedSeconds.rounded(.down))
        if diff <= 0 {
            return isChinese ? "分钟目标 · 已达成" : "min goal · Reached"
        }
        let m = diff / 60
        let s = diff % 60
        let rem = String(format: "%02d:%02d", m, s)
        return isChinese ? "分钟目标 · 还差 \(rem)" : "min goal · \(rem) left"
    }

    /// 心率断连判断：距离上一次有效心率超过 threshold 秒（默认 10 秒）返回 true
    static func isHRDisconnected(lastHRDate: Date?, now: Date, threshold: TimeInterval = 10) -> Bool {
        guard let lastHRDate else { return true }
        return now.timeIntervalSince(lastHRDate) > threshold
    }
}

// MARK: - HealthKit 写入去重与小米运动健康合并纯逻辑

struct ExternalHKWorkoutSummary: Equatable {
    let startDate: Date
    let endDate: Date
    let sourceBundleID: String
    let distanceMeters: Double
    let activeEnergyKcal: Double
    let avgHeartRateBPM: Int?
}

struct CardioSaveDecision: Equatable {
    let shouldWriteToHealthKit: Bool
    let mergedDistanceMeters: Double
    let mergedEnergyKcal: Double
    let mergedAvgHeartRateBPM: Int?
    let matchedExternalSource: String?
}

enum CardioWorkoutDedup {
    /// 判断是否应写入新的 HKWorkout，并在检测到同时段 Apple Watch / 小米运动健康记录时自动合并指标与去重
    static func decide(
        deviceMode: CardioDeviceMode,
        watchSavedWorkout: Bool,
        phoneBuilderSavedWorkout: Bool = false,
        sessionStart: Date,
        sessionEnd: Date,
        localDistanceMeters: Double,
        localEnergyKcal: Double,
        localAvgHR: Int?,
        externalWorkouts: [ExternalHKWorkoutSummary],
        appBundleID: String
    ) -> CardioSaveDecision {
        // 1. Apple Watch 伴侣 App 已通过 HKLiveWorkoutBuilder 写入 HealthKit，手机端严禁重复写入
        if deviceMode == .appleWatch && watchSavedWorkout {
            return CardioSaveDecision(
                shouldWriteToHealthKit: false,
                mergedDistanceMeters: localDistanceMeters,
                mergedEnergyKcal: localEnergyKcal,
                mergedAvgHeartRateBPM: localAvgHR,
                matchedExternalSource: "Apple Watch"
            )
        }

        // 1b. AirPods 模式：手机端 HKLiveWorkoutBuilder 已带心率写入 HealthKit，不能再写第二条
        if deviceMode == .airpods && phoneBuilderSavedWorkout {
            return CardioSaveDecision(
                shouldWriteToHealthKit: false,
                mergedDistanceMeters: localDistanceMeters,
                mergedEnergyKcal: localEnergyKcal,
                mergedAvgHeartRateBPM: localAvgHR,
                matchedExternalSource: "AirPods"
            )
        }

        // 2. 查找同时段外部同步记录（如小米运动健康 / Zepp / Apple Watch 后台同步）
        let windowPad: TimeInterval = 300 // ±5 分钟容差
        let sessionDuration = max(1, sessionEnd.timeIntervalSince(sessionStart))

        var bestMatch: ExternalHKWorkoutSummary? = nil
        var bestOverlap: TimeInterval = 0

        for ext in externalWorkouts where ext.sourceBundleID != appBundleID {
            let extStart = ext.startDate.addingTimeInterval(-windowPad)
            let extEnd = ext.endDate.addingTimeInterval(windowPad)
            let overlapStart = max(sessionStart, extStart)
            let overlapEnd = min(sessionEnd, extEnd)
            let overlap = overlapEnd.timeIntervalSince(overlapStart)
            let rawOverlap = min(sessionEnd, ext.endDate).timeIntervalSince(max(sessionStart, ext.startDate))
            if overlap > 0, (rawOverlap >= 60 || rawOverlap / sessionDuration >= 0.30 || overlap / sessionDuration >= 0.50) {
                if overlap > bestOverlap {
                    bestOverlap = overlap
                    bestMatch = ext
                }
            }
        }

        if let match = bestMatch {
            return CardioSaveDecision(
                shouldWriteToHealthKit: false,
                mergedDistanceMeters: max(localDistanceMeters, match.distanceMeters),
                mergedEnergyKcal: max(localEnergyKcal, match.activeEnergyKcal),
                mergedAvgHeartRateBPM: localAvgHR ?? match.avgHeartRateBPM,
                matchedExternalSource: match.sourceBundleID
            )
        }

        // 3. 没有外部重叠记录：由手机端写入且仅写入一条 HKWorkout
        return CardioSaveDecision(
            shouldWriteToHealthKit: true,
            mergedDistanceMeters: localDistanceMeters,
            mergedEnergyKcal: localEnergyKcal,
            mergedAvgHeartRateBPM: localAvgHR,
            matchedExternalSource: nil
        )
    }
}
