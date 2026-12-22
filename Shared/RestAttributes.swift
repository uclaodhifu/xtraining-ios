import ActivityKit
import Foundation
import UIKit

// 组间休息的实时活动（锁屏 + 灵动岛），App 和小组件共用
struct RestAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
        var exercise: String
        var bpm: Int? = nil           // 实时心率（有耳机/手表/手环时）
        var line: Int? = nil          // 恢复线
        var setIndex: Int? = nil      // 已完成组数（可选，兼容旧数据解码）
        var setTotal: Int? = nil      // 总组数（可选，兼容旧数据解码）
        var nextWeight: String? = nil // 下一组 / 当前组重量（如 "80 kg"）
        var nextReps: Int? = nil      // 下一组 / 当前组目标次数（如 8）
        var isChinese: Bool? = nil    // 语言标记
        var daySetsDone: Int? = nil   // 今天已完成组数（music-lock.png「今天 7 / 22 组」）
        var daySetsTotal: Int? = nil  // 今天计划总组数
        var music: RestMusicState? = nil // 正在放的 Apple Music（锁屏卡下半部分），没在放就是 nil
        var phase: String? = nil      // nil 或 "rest" = 休息中，"set" = 做组中（可选，兼容旧数据解码）
        var setStartedAt: Date? = nil // 做组中：本组开始时间（用于正计时）
        var workoutStartedAt: Date? = nil // 本次训练开始时间（用于「训练 N 分钟」）
        var nextExercise: String? = nil   // 下一组属于另一个动作时的动作名（可选，兼容旧数据解码）
        var nextIndex: Int? = nil         // 下一组组号（1-based，可选，换动作或跳组时优先用它）
        var nextTotal: Int? = nil         // 下一组所在动作的总组数（可选，换动作时优先用它）

        /// 是否处于「做组中」（旧数据缺 phase 字段时默认休息中）
        var isInSet: Bool {
            phase == "set"
        }

        private var trimmedNextExercise: String? {
            let t = nextExercise?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }

        /// 当前正在显示的动作名：做组中切到下一动作时直接显示新动作名
        var displayExerciseName: String {
            if isInSet, let nextEx = trimmedNextExercise {
                return nextEx
            }
            return exercise
        }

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

        /// 灵动岛展开态 / 锁屏的下一组文案：休息中换动作时前面加新动作名
        var nextSetWithExerciseText: String? {
            let base = nextSetText
            if !isInSet, let nextEx = trimmedNextExercise {
                if let base { return "\(nextEx) \(base)" }
                return nextEx
            }
            return base
        }

        /// 下一组 / 当前进行中的组号（优先用 nextIndex；否则刚做完第 setIndex 组 + 1，不超过总组数）
        var nextSetIndex: Int? {
            if let nextIndex { return nextIndex }
            guard let idx = setIndex else { return nil }
            guard let total = nextTotal ?? setTotal, total > 0 else { return idx + 1 }
            return min(idx + 1, total)
        }

        /// 下一组所在动作的总组数（优先用 nextTotal）
        var effectiveSetTotal: Int? {
            nextTotal ?? setTotal
        }

        /// 灵动岛收起态左边：「深蹲 3/4」
        var compactSetText: String? {
            guard let next = nextSetIndex, let total = effectiveSetTotal, total > 0 else { return nil }
            return "\(next)/\(total)"
        }

        /// 锁屏卡标题：休息中「深蹲 · 下一组第 3 组」/ 做组中「深蹲 · 第 3 组进行中」（换动作时做组中直接显示新动作名）
        var lockTitle: String {
            let zh = isChinese ?? true
            let rawName = displayExerciseName
            let name = rawName.isEmpty ? (zh ? "力量训练" : "Strength") : rawName
            if isInSet {
                guard let current = nextSetIndex else {
                    return zh ? "\(name) · 进行中" : "\(name) · In progress"
                }
                return zh ? "\(name) · 第 \(current) 组进行中" : "\(name) · Set \(current) in progress"
            }
            guard let next = nextSetIndex else { return name }
            return zh ? "\(name) · 下一组第 \(next) 组" : "\(name) · Next: Set \(next)"
        }

        /// 锁屏卡副标题：休息中「目标 102.5 kg × 8」（换动作时「目标 上斜卧推 70 kg × 10」）/ 做组中「102.5 kg × 8」
        var lockSubtitle: String? {
            if isInSet { return nextSetText }
            guard let next = nextSetWithExerciseText else { return nil }
            let zh = isChinese ?? true
            return zh ? "目标 \(next)" : "Target \(next)"
        }

        /// 「休息中 · 共 2:00」
        var restTotalText: String {
            let zh = isChinese ?? true
            let clock = Self.clock(end.timeIntervalSince(start))
            return zh ? "休息中 · 共 \(clock)" : "Resting · \(clock) total"
        }

        /// 进度条左下文案：休息中「休息中 · 共 2:00」/ 做组中「本组用时 · 训练 38 分钟」
        func bottomLeftText(at now: Date = Date()) -> String {
            guard isInSet else { return restTotalText }
            let zh = isChinese ?? true
            if let ws = workoutStartedAt {
                let mins = max(1, Int(now.timeIntervalSince(ws) / 60))
                return zh ? "本组用时 · 训练 \(mins) 分钟" : "Set time · \(mins) min workout"
            }
            return zh ? "本组用时" : "Set time"
        }

        /// 做组中正计时区间（最多正计 3 小时，和僵尸卡超时一致）
        var setElapsedInterval: ClosedRange<Date> {
            let begin = setStartedAt ?? start
            return begin...begin.addingTimeInterval(3 * 3600)
        }

        /// 做组中进度条：本动作已做组数 / 总组数（兜底用当日进度）
        var setProgressFraction: Double {
            if isInSet, trimmedNextExercise != nil, let nextIdx = nextIndex, let total = nextTotal, total > 0 {
                return min(1, max(0, Double(max(0, nextIdx - 1)) / Double(total)))
            }
            if let done = setIndex, let total = setTotal, total > 0 {
                return min(1, max(0, Double(done) / Double(total)))
            }
            if let done = daySetsDone, let total = daySetsTotal, total > 0 {
                return min(1, max(0, Double(done) / Double(total)))
            }
            return 0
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

/// 锁屏训练音乐卡的歌曲信息。实时活动整包不能超过 4KB，所以只存 App Group 封面文件名，不放图片字节。
struct RestMusicState: Codable, Hashable {
    var title: String
    var artist: String
    var isPlaying: Bool
    var tintHex: UInt32 = 0xD63BA8
    var hadPR: Bool = false               // 以前训练时放这首歌破过 PR（「上次听它破了 PR」）
    var elapsed: TimeInterval = 0         // 采样时已经播放的秒数
    var duration: TimeInterval = 0        // 整首歌长度
    var sampledAt: Date = Date(timeIntervalSince1970: 0)
    var artworkFile: String? = nil        // App Group NowPlaying/ 下的缩略图文件名（可选，兼容旧数据）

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

// MARK: - App Group 专辑封面缩略图缓存（主 App 写 120×120 JPEG，Widget Extension 直接读取，只留最近 5 张）

enum RestArtworkStore {
    static let appGroupID = "group.com.kaigreen.xtraining"
    static let directoryName = "NowPlaying"
    static let maxCachedFiles = 5
    static let targetPixelSize: CGFloat = 120
    static let jpegQuality: CGFloat = 0.7

    /// 稳定 64-bit FNV-1a 哈希（跨进程、跨启动不变）
    static func stableHash(_ text: String) -> String {
        var h: UInt64 = 14695981039346656037
        for b in text.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        return String(format: "%016llx", h)
    }

    static func fileName(for trackID: String) -> String {
        "\(stableHash(trackID)).jpg"
    }

    static func directoryURL(baseURL: URL? = nil, createIfNeeded: Bool = false) -> URL? {
        let root = baseURL ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
        guard let root else { return nil }
        let dir = root.appendingPathComponent(directoryName, isDirectory: true)
        if createIfNeeded {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func fileURL(for fileName: String, baseURL: URL? = nil) -> URL? {
        let safeName = URL(fileURLWithPath: fileName).lastPathComponent
        guard !safeName.isEmpty, safeName != ".", safeName != ".." else { return nil }
        return directoryURL(baseURL: baseURL, createIfNeeded: false)?.appendingPathComponent(safeName)
    }

    /// 缩放到 120×120（aspect fill）、JPEG 0.7 写入 App Group，并只保留最近 5 张
    @discardableResult
    static func saveArtwork(
        _ image: UIImage,
        trackID: String,
        baseURL: URL? = nil,
        maxFiles: Int = maxCachedFiles,
        now: Date = Date()
    ) -> String? {
        guard !trackID.isEmpty, let dir = directoryURL(baseURL: baseURL, createIfNeeded: true) else { return nil }
        let resized = resizeSquare(image, pixelSize: targetPixelSize)
        guard let data = resized.jpegData(compressionQuality: jpegQuality) else { return nil }
        let name = fileName(for: trackID)
        let url = dir.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
            pruneOldFiles(in: dir, keep: maxFiles)
            return name
        } catch {
            return nil
        }
    }

    static func pruneOldFiles(in dir: URL, keep: Int = maxCachedFiles) {
        let limit = max(1, keep)
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let jpgs = urls.filter { $0.pathExtension.lowercased() == "jpg" }
        guard jpgs.count > limit else { return }
        let sorted = jpgs.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if da != db { return da > db }
            return a.lastPathComponent > b.lastPathComponent
        }
        for stale in sorted.dropFirst(limit) {
            try? fm.removeItem(at: stale)
        }
    }

    static func loadArtwork(fileName: String?, baseURL: URL? = nil) -> UIImage? {
        guard let fileName, !fileName.isEmpty,
              let url = fileURL(for: fileName, baseURL: baseURL),
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }

    private static func resizeSquare(_ image: UIImage, pixelSize: CGFloat) -> UIImage {
        let target = CGSize(width: pixelSize, height: pixelSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            let src = image.size
            guard src.width > 0, src.height > 0 else {
                image.draw(in: CGRect(origin: .zero, size: target))
                return
            }
            let scale = max(target.width / src.width, target.height / src.height)
            let w = src.width * scale
            let h = src.height * scale
            let rect = CGRect(x: (target.width - w) / 2, y: (target.height - h) / 2, width: w, height: h)
            image.draw(in: rect)
        }
    }
}
