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
        var daySetsDone: Int? = nil   // 今天已完成组数（music-lock.png「今天 7 / 22 组」）
        var daySetsTotal: Int? = nil  // 今天计划总组数
        var music: RestMusicState? = nil // 正在放的 Apple Music（锁屏卡下半部分），没在放就是 nil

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

        /// 下一组是第几组（刚做完第 setIndex 组；最后一组做完时停在总组数）
        var nextSetIndex: Int? {
            guard let idx = setIndex else { return nil }
            guard let total = setTotal, total > 0 else { return idx + 1 }
            return min(idx + 1, total)
        }

        /// 灵动岛收起态左边：「深蹲 3/4」
        var compactSetText: String? {
            guard let next = nextSetIndex, let total = setTotal, total > 0 else { return nil }
            return "\(next)/\(total)"
        }

        /// 锁屏卡标题：「深蹲 · 下一组第 3 组」
        var lockTitle: String {
            let zh = isChinese ?? true
            let name = exercise.isEmpty ? (zh ? "力量训练" : "Strength") : exercise
            guard let next = nextSetIndex else { return name }
            return zh ? "\(name) · 下一组第 \(next) 组" : "\(name) · Next: Set \(next)"
        }

        /// 「休息中 · 共 2:00」
        var restTotalText: String {
            let zh = isChinese ?? true
            let clock = Self.clock(end.timeIntervalSince(start))
            return zh ? "休息中 · 共 \(clock)" : "Resting · \(clock) total"
        }

        /// 「今天 7 / 22 组」
        var dayProgressText: String? {
            guard let done = daySetsDone, let total = daySetsTotal, total > 0 else { return nil }
            let zh = isChinese ?? true
            return zh ? "今天 \(min(done, total)) / \(total) 组" : "Today \(min(done, total)) / \(total) sets"
        }

        static func clock(_ seconds: TimeInterval) -> String {
            let total = max(0, Int(seconds.rounded()))
            return "\(total / 60):\(String(format: "%02d", total % 60))"
        }
    }
}

/// 锁屏训练音乐卡的歌曲信息。实时活动整包不能超过 4KB，所以不放封面图，封面用专辑主色渐变块。
struct RestMusicState: Codable, Hashable {
    var title: String
    var artist: String
    var isPlaying: Bool
    var tintHex: UInt32 = 0xD63BA8
    var hadPR: Bool = false               // 以前训练时放这首歌破过 PR（「上次听它破了 PR」）
    var elapsed: TimeInterval = 0         // 采样时已经播放的秒数
    var duration: TimeInterval = 0        // 整首歌长度
    var sampledAt: Date = Date(timeIntervalSince1970: 0)

    /// 播放中：这首歌按当前进度推出来的开始/结束时间，锁屏用 ProgressView(timerInterval:) 自己走
    var playbackInterval: ClosedRange<Date>? {
        guard isPlaying, duration > 1 else { return nil }
        let begin = sampledAt.addingTimeInterval(-max(0, elapsed))
        let finish = begin.addingTimeInterval(duration)
        guard finish > begin else { return nil }
        return begin...finish
    }

    /// 暂停时用的静态进度 0...1
    var staticProgress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, elapsed / duration))
    }

    var tintRGB: (r: Double, g: Double, b: Double) {
        (Double((tintHex >> 16) & 0xFF) / 255, Double((tintHex >> 8) & 0xFF) / 255, Double(tintHex & 0xFF) / 255)
    }
}
