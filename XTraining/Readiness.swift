import Foundation

/// 身体页顶上的「状态」分：昨晚睡眠、静息心率、最近练得多不多，三项加权。
/// 没有手表或没连 Apple 健康时，缺哪项就按剩下的算；睡眠和心率都没有就不给分，只说一句话。
struct Readiness: Equatable {
    enum Level: Equatable { case ready, normal, easy, trained, unknown }

    let score: Int?
    let level: Level

    /// - sleepMin / sleepGoalMin：昨晚睡了多久、目标多久（分钟）
    /// - restingHR / baselineHR：最近一次静息心率、30 天平均
    /// - trainedDays：最近 7 天哪几天练过（0 = 今天，1 = 昨天…）
    static func compute(
        sleepMin: Double?,
        sleepGoalMin: Double,
        restingHR: Double?,
        baselineHR: Double?,
        trainedDays: Set<Int>
    ) -> Readiness {
        var parts: [(value: Double, weight: Double)] = []
        if let sleepMin, sleepMin > 0, sleepGoalMin > 0 {
            // 睡够目标是 100，睡一半是 40，中间按直线算
            let ratio = min(1, sleepMin / sleepGoalMin)
            parts.append((max(0, 100 - (1 - ratio) * 120), 0.45))
        }
        if let restingHR, let baselineHR, restingHR > 0, baselineHR > 0 {
            // 和平时一样是 85 分；每高 1 次扣 5 分，每低 1 次加 5 分
            parts.append((min(100, max(20, 85 - (restingHR - baselineHR) * 5)), 0.30))
        }
        let trainedToday = trainedDays.contains(0)
        guard !parts.isEmpty else {
            return Readiness(score: nil, level: trainedToday ? .trained : .unknown)
        }
        // 从昨天往回数连着练了几天：歇过一天是 95，连练越多分越低
        var streak = 0
        while trainedDays.contains(streak + 1) { streak += 1 }
        parts.append((Double(max(40, 95 - streak * 12)), 0.25))

        let total = parts.reduce(0) { $0 + $1.weight }
        let score = Int((parts.reduce(0) { $0 + $1.value * $1.weight } / total).rounded())
        let level: Level = trainedToday ? .trained : (score >= 80 ? .ready : (score >= 60 ? .normal : .easy))
        return Readiness(score: score, level: level)
    }

    /// 没有手表时自己填的昨晚睡眠，只当天有效。存成「日期|分钟」
    static let manualSleepKey = "xt.readiness.manualSleep"

    static func manualSleep(_ raw: String, today: String) -> Double? {
        let p = raw.split(separator: "|")
        guard p.count == 2, String(p[0]) == today, let m = Double(p[1]), m > 0 else { return nil }
        return m
    }

    func headline(isChinese zh: Bool = AppLang.isChinese) -> String {
        switch level {
        case .ready: return zh ? "恢复好了，可以加重" : "Recovered. Go heavier."
        case .normal: return zh ? "状态正常，按计划练" : "Feeling normal. Stick to the plan."
        case .easy: return zh ? "还没恢复好，今天轻一点" : "Not recovered yet. Go lighter."
        case .trained: return zh ? "今天练过了，好好休息" : "Trained today. Rest up."
        case .unknown: return zh ? "连上 Apple 健康就有状态分" : "Connect Apple Health for a score"
        }
    }
}
