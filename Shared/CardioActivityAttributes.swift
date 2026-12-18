import ActivityKit
import Foundation

// 有氧训练的实时活动（锁屏 + 灵动岛），App 和小组件共用
struct CardioActivityAttributes: ActivityAttributes {
    var sportRaw: String
    var title: String       // 已按语言翻好的运动名，比如「户外跑步」
    var symbol: String      // SF Symbol
    var isChinese: Bool

    struct ContentState: Codable, Hashable {
        var timerStart: Date            // 计时起点 = 现在 - 已运动时长（扣掉暂停），小组件用它自己走秒
        var pausedElapsed: Double? = nil   // 暂停时停在多少秒；nil = 正在计时
        var bpm: Int? = nil             // 实时心率；没设备或断连时 nil
        var distanceMeters: Double = 0
        var kcal: Int = 0
        var goalMinutes: Int? = nil
        var paceText: String? = nil

        var isPaused: Bool { pausedElapsed != nil }
        var goalEnd: Date? { goalMinutes.map { timerStart.addingTimeInterval(Double($0) * 60) } }
    }
}

/// 有氧实时活动的纯逻辑（生成状态、决定要不要推送），方便单测
enum CardioLiveActivityLogic {
    static func makeState(
        elapsed: Double,
        isPaused: Bool,
        bpm: Int?,
        hrDisconnected: Bool,
        distanceMeters: Double,
        kcal: Double,
        goalMinutes: Int?,
        now: Date
    ) -> CardioActivityAttributes.ContentState {
        let e = max(0, elapsed)
        let dist = max(0, distanceMeters)
        let pace = paceString(distanceMeters: dist, elapsedSeconds: e)
        return .init(
            timerStart: now.addingTimeInterval(-e),
            pausedElapsed: isPaused ? e : nil,
            bpm: hrDisconnected ? nil : bpm,
            distanceMeters: dist,
            kcal: Int(max(0, kcal).rounded()),
            goalMinutes: (goalMinutes ?? 0) > 0 ? goalMinutes : nil,
            paceText: pace
        )
    }

    static func paceString(distanceMeters: Double, elapsedSeconds: Double) -> String? {
        guard distanceMeters >= 30, elapsedSeconds >= 10 else { return nil }
        let secPerKm = elapsedSeconds / (distanceMeters / 1000.0)
        guard secPerKm.isFinite, secPerKm > 60, secPerKm < 3600 else { return nil }
        let totalSec = Int(secPerKm.rounded())
        return String(format: "%d'%02d\"", totalSec / 60, totalSec % 60)
    }

    /// 要不要把新状态推给系统：暂停/继续、心率出现或消失立刻推；心率变了至少隔 4 秒；距离/千卡至少隔 15 秒；
    /// 计时起点只在偏差超过 2 秒时才算变化（每秒重算会有毫秒抖动）
    static func shouldPush(
        old: CardioActivityAttributes.ContentState?,
        new: CardioActivityAttributes.ContentState,
        lastPush: Date?,
        now: Date
    ) -> Bool {
        guard let old, let lastPush else { return true }
        let since = now.timeIntervalSince(lastPush)
        if old.isPaused != new.isPaused { return true }
        if (old.bpm == nil) != (new.bpm == nil) { return true }
        if old.goalMinutes != new.goalMinutes { return true }
        if !new.isPaused && abs(old.timerStart.timeIntervalSince(new.timerStart)) > 2 { return true }
        if old.bpm != new.bpm && since >= 4 { return true }
        let metricsChanged = Int(old.distanceMeters / 10) != Int(new.distanceMeters / 10) || old.kcal != new.kcal
        if metricsChanged && since >= 15 { return true }
        return false
    }

    /// 计时文字 m:ss 或 h:mm:ss（暂停时显示用）
    static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    static func km(_ meters: Double) -> String { String(format: "%.2f", meters / 1000) }
}
