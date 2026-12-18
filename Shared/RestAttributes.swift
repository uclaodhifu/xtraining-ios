import ActivityKit
import Foundation

// 组间休息的实时活动（锁屏 + 灵动岛），App 和小组件共用
struct RestAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
        var exercise: String
        var bpm: Int? = nil           // 实时心率（有耳机/手表/手环时）
        var line: Int? = nil          // 恢复线
        var setIndex: Int? = nil      // 当前第几组（可选，兼容旧数据解码）
        var setTotal: Int? = nil      // 总组数（可选，兼容旧数据解码）
        var nextWeight: String? = nil // 下一组重量（如 "80 kg"）
        var nextReps: Int? = nil      // 下一组目标次数（如 8）
        var isChinese: Bool? = nil    // 语言标记

        var nextSetText: String? {
            let trimmed = nextWeight?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty, let r = nextReps, r > 0 {
                return "\(trimmed) × \(r)"
            }
            if !trimmed.isEmpty {
                return trimmed
            }
            if let r = nextReps, r > 0 {
                return (isChinese ?? true) ? "\(r) 次" : "\(r) reps"
            }
            return nil
        }
    }
}
