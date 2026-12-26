import CoreGraphics
import Foundation

// 杠铃轨迹分析的纯计算：位置序列 → 次数、上升 / 下降时间、每次的平均速度和掉速。
// 只用平均速度（掐掉起止各 5% 的行程），不算峰值速度，也不从速度推最大重量。

/// 存在 SetRow 上的一组结果（体积很小，会跟着 iCloud 同步）；视频和轨迹只留在本机，用 id 找
struct BarSet: Codable, Hashable {
    struct Rep: Codable, Hashable {
        var up: Double          // 上升用时（秒）
        var down: Double?       // 下降用时（秒），没拍到就没有
        var v: Double           // 上升平均速度（米/秒，按片子直径换算）
        var start: Double       // 在视频里的起止时间，回放用
        var end: Double
    }

    var id: String = UUID().uuidString
    var reps: [Rep]
    var plateMM: Int = 450

    var fastest: Double { reps.map(\.v).max() ?? 0 }

    /// 速度损失：最后一次比最快一次慢了百分之几；少于 3 次不下结论
    var lossPercent: Int? {
        guard reps.count >= 3, fastest > 0, let last = reps.last else { return nil }
        return Int((max(0, 1 - last.v / fastest) * 100).rounded())
    }

    /// 比最快那次慢 20% 以上算「慢了」
    func isSlow(_ i: Int) -> Bool { reps.indices.contains(i) && fastest > 0 && reps[i].v < fastest * 0.8 }

    func headline(isChinese zh: Bool = AppLang.isChinese) -> String {
        guard let loss = lossPercent else { return zh ? "次数太少，看不出掉速" : "Too few reps to judge slowdown" }
        switch loss {
        case ..<10: return zh ? "速度没怎么掉，还有余力" : "Speed held up. More in the tank."
        case ..<20: return zh ? "掉了一点速，强度正常" : "Slowed a little. Solid effort."
        case ..<35: return zh ? "后面明显变慢了" : "Clearly slower by the end"
        default: return zh ? "掉速很多，这组很吃力" : "Big slowdown. That was a hard set."
        }
    }
}

/// 正在拍（或回看）的是哪一组
struct BarTarget: Identifiable, Equatable {
    var exID: UUID
    var setID: UUID
    var film: Bool
    var id: UUID { setID }
}

/// 某一刻杠铃片中心的位置，单位米，y 朝上
struct BarSample: Codable, Hashable {
    var t: Double
    var x: Double
    var y: Double
}

enum BarTrackError: Error, LocalizedError, Equatable {
    case lost, noReps, unreadable

    var errorDescription: String? {
        switch self {
        case .lost: return AppLang.isChinese ? "片子中途被挡住或出框了，这段算不准。换个角度再拍一次。" : "The plate was blocked or left the frame. Try another angle."
        case .noReps: return AppLang.isChinese ? "没看到完整的一次。看看圈有没有套准片子，再试一次。" : "No full rep found. Check that the circle sits on the plate."
        case .unreadable: return AppLang.isChinese ? "这段视频打不开，换一段试试。" : "Can't read this video. Try another one."
        }
    }
}

enum BarTrackMath {
    /// 能拍的动作：杠铃片走上下直线的几个
    static let supported: Set<String> = ["深蹲", "卧推", "硬拉", "罗马尼亚硬拉", "推举", "杠铃划船"]

    static func supports(_ name: String) -> Bool {
        let zh = DataVocab.englishToChineseExercise[name.lowercased()] ?? name
        return supported.contains(ExerciseLib.find(zh)?.name ?? zh)
    }

    /// 最近一次同重量、同动作拍过的那组
    static func previous(exercise: String, weightKg: Double, excluding id: String, in workouts: [Workout]) -> BarSet? {
        guard weightKg > 0 else { return nil }
        for w in workouts.filter({ $0.id != id }).sorted(by: { $0.date > $1.date }) {
            for ex in w.exercises where ex.name == exercise {
                if let hit = ex.sets.last(where: { $0.bar != nil && abs($0.weight - weightKg) < 0.01 }) { return hit.bar }
            }
        }
        return nil
    }

    /// 最小行程（米）：小于这个的上下晃动不算一次
    static let minRange = 0.12
    static let maxRange = 1.3

    /// 居中滑动平均，去掉追踪抖动。两头窗口跟着收窄，始终对称，不会把位置往一边带
    static func smooth(_ s: [BarSample], window: Double = 0.12) -> [BarSample] {
        guard s.count > 2 else { return s }
        return s.indices.map { i in
            let t = s[i].t
            let half = min(window / 2, t - s[0].t, s[s.count - 1].t - t) + 1e-6
            var lo = i, hi = i
            while lo > 0, t - s[lo - 1].t <= half { lo -= 1 }
            while hi + 1 < s.count, s[hi + 1].t - t <= half { hi += 1 }
            let part = s[lo...hi]
            let n = Double(part.count)
            return BarSample(t: t, x: part.reduce(0) { $0 + $1.x } / n, y: part.reduce(0) { $0 + $1.y } / n)
        }
    }

    /// 交替的最低点、最高点（带回差，小晃动不算）
    static func turningPoints(_ s: [BarSample], hysteresis h: Double) -> [(index: Int, high: Bool)] {
        guard s.count > 2 else { return [] }
        var out: [(Int, Bool)] = []
        var hi = 0, lo = 0
        var dir = 0        // 1 正在往上找最高点，-1 正在往下找最低点
        for i in s.indices {
            if s[i].y > s[hi].y { hi = i }
            if s[i].y < s[lo].y { lo = i }
            if dir >= 0, s[hi].y - s[i].y >= h {
                out.append((hi, true)); dir = -1; lo = i; hi = i
            } else if dir <= 0, s[i].y - s[lo].y >= h {
                out.append((lo, false)); dir = 1; hi = i; lo = i
            }
        }
        if dir == 1 { out.append((hi, true)) } else if dir == -1 { out.append((lo, false)) }
        return out
    }

    /// 从 a 到 b 这一段，走完 5%–95% 行程的起止时间
    static func crossing(_ s: [BarSample], from a: Int, to b: Int) -> (start: Double, end: Double)? {
        guard b > a else { return nil }
        let y0 = s[a].y, span = s[b].y - y0
        guard abs(span) > 1e-6 else { return nil }
        func progress(_ i: Int) -> Double { (s[i].y - y0) / span }
        func interpolate(_ i: Int, _ level: Double) -> Double {
            let p0 = progress(i - 1), p1 = progress(i)
            guard abs(p1 - p0) > 1e-9 else { return s[i].t }
            return s[i - 1].t + (s[i].t - s[i - 1].t) * min(1, max(0, (level - p0) / (p1 - p0)))
        }
        // 起点取最后一次离开 5%，这样停在底下的时间不会算进去
        guard let end = ((a + 1)...b).first(where: { progress($0) >= 0.95 }) else { return nil }
        guard let start = ((a + 1)...end).last(where: { progress($0 - 1) < 0.05 && progress($0) >= 0.05 }) else { return nil }
        let t0 = interpolate(start, 0.05), t1 = interpolate(end, 0.95)
        return t1 > t0 ? (t0, t1) : nil
    }

    static func analyze(_ raw: [BarSample], plateMM: Int = 450) throws -> BarSet {
        let s = smooth(raw)
        guard s.count > 10, let top = s.map(\.y).max(), let bottom = s.map(\.y).min(), top - bottom >= minRange else { throw BarTrackError.noReps }
        let turns = turningPoints(s, hysteresis: max(minRange * 0.7, (top - bottom) * 0.3))

        struct Lift { var low: Int; var high: Int; var before: Int?; var after: Int?; var range: Double }
        var lifts: [Lift] = []
        for i in turns.indices where i + 1 < turns.count && !turns[i].high && turns[i + 1].high {
            let low = turns[i].index, high = turns[i + 1].index
            let range = s[high].y - s[low].y
            guard range >= minRange, range <= maxRange else { continue }
            lifts.append(Lift(low: low, high: high, before: i > 0 ? turns[i - 1].index : nil, after: i + 2 < turns.count ? turns[i + 2].index : nil, range: range))
        }
        // 出杠、回架的小动作行程和正式次数差得多，去掉
        let mid = lifts.map(\.range).sorted()
        guard !mid.isEmpty else { throw BarTrackError.noReps }
        let median = mid[mid.count / 2]
        lifts = lifts.filter { $0.range >= median * 0.6 && $0.range <= median * 1.5 }

        // 从上往下开始的动作（深蹲、卧推）下降在前；从地上拉的（硬拉、划船）下降在后
        let downFirst = lifts.first?.before != nil
        let reps: [BarSet.Rep] = lifts.compactMap { l in
            guard let up = crossing(s, from: l.low, to: l.high) else { return nil }
            let down: Double? = {
                if downFirst { return l.before.flatMap { crossing(s, from: $0, to: l.low) }.map { $0.end - $0.start } }
                return l.after.flatMap { crossing(s, from: l.high, to: $0) }.map { $0.end - $0.start }
            }()
            let sec = up.end - up.start
            guard sec > 0.1 else { return nil }
            return BarSet.Rep(up: sec, down: down, v: l.range * 0.9 / sec, start: up.start, end: up.end)
        }
        guard !reps.isEmpty else { throw BarTrackError.noReps }
        return BarSet(reps: reps, plateMM: plateMM)
    }
}

/// 视频和轨迹：只存在这台手机上，最多留 20 段，旧的自动删
enum BarTrackStore {
    struct Clip: Codable {
        var samples: [BarSample]
        /// 每米对应画面宽、高的比例，和第一帧片子中心（画面左上角为原点，0–1），把轨迹画回视频上用
        var perMeterX: Double
        var perMeterY: Double
        var originX: Double
        var originY: Double
        var startAt: Double
        var aspect: Double          // 宽 ÷ 高

        func point(_ s: BarSample) -> CGPoint {
            CGPoint(x: originX + s.x * perMeterX, y: originY - s.y * perMeterY)
        }
    }

    static let keep = 20

    static var folder: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("BarTrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func videoURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).mov") }
    static func clipURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }

    static func save(id: String, video: URL, clip: Clip) throws {
        let dst = videoURL(id)
        try? FileManager.default.removeItem(at: dst)
        try FileManager.default.copyItem(at: video, to: dst)
        try JSONEncoder().encode(clip).write(to: clipURL(id), options: .atomic)
        prune()
    }

    static func load(_ id: String) -> Clip? {
        guard FileManager.default.fileExists(atPath: videoURL(id).path), let d = try? Data(contentsOf: clipURL(id)) else { return nil }
        return try? JSONDecoder().decode(Clip.self, from: d)
    }

    private static func prune() {
        let fm = FileManager.default
        let all = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let clips = all.filter { $0.pathExtension == "json" }.sorted { date($0) > date($1) }
        for old in clips.dropFirst(keep) {
            let id = old.deletingPathExtension().lastPathComponent
            try? fm.removeItem(at: old)
            try? fm.removeItem(at: videoURL(id))
        }
    }
}
