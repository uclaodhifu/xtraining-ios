import MusicKit
import SwiftUI
import UIKit

// MARK: - 训练音乐数据模型（PR3 首页最爱听卡 + PR6 Apple Music 完整录歌与歌单共用）

struct WorkoutTrackPlay: Identifiable, Codable, Equatable {
    var id: String { "\(trackID)-\(Int(startedAt.timeIntervalSince1970))" }
    let trackID: String
    let title: String
    let artist: String
    let startedAt: Date
    var endedAt: Date
    var playCount: Int = 1
    var matchedSets: [String] = []
    var accompaniedPR: Bool = false
    var artworkTintHex: UInt32 = 0xD83B8A
    var artworkData: Data? = nil

    var durationMinutes: Int {
        max(1, Int((endedAt.timeIntervalSince(startedAt) / 60.0).rounded()))
    }
}

struct HeadphoneExposureSummary: Codable, Equatable {
    let averageDB: Double
    let maxDB: Double
    let over80Minutes: Double
    let hasHighVolumeEvent: Bool

    var averageInt: Int { Int(averageDB.rounded()) }
    var maxInt: Int { Int(maxDB.rounded()) }
    var over80MinutesInt: Int { Int(over80Minutes.rounded()) }

    /// 分贝配色：<80 绿、80–90 黄、>90 红
    static func levelColor(for dB: Double, dark: Bool) -> Color {
        if dB < 80 {
            return Color(hex: 0x30D158)
        } else if dB <= 90 {
            return dark ? Color(hex: 0xFFD60A) : Color(hex: 0xD97706)
        } else {
            return Color(hex: 0xFF3B30)
        }
    }
}

struct WorkoutMusicSession: Identifiable, Codable, Equatable {
    var id: String { workoutID }
    let workoutID: String
    let workoutTitle: String
    let date: String
    var tracks: [WorkoutTrackPlay]
    var headphoneExposure: HeadphoneExposureSummary? = nil

    /// 本次最爱听：循环次数最多优先，其次总播放时长最长
    var favoriteTrack: WorkoutTrackPlay? {
        tracks.max { a, b in
            if a.playCount != b.playCount { return a.playCount < b.playCount }
            return a.endedAt.timeIntervalSince(a.startedAt) < b.endedAt.timeIntervalSince(b.startedAt)
        }
    }

    var totalPRCount: Int {
        tracks.filter(\.accompaniedPR).count
    }

    /// 本次训练音乐总播放分钟数
    var totalPlayMinutes: Int {
        let total = tracks.reduce(0) { $0 + max(1, $1.durationMinutes) }
        return max(1, total)
    }
}

enum DominantColorExtractor {
    /// 取图片平均主色（用于首页最爱听卡片淡底色）
    static func averageHex(from imageData: Data?) -> UInt32? {
        guard let imageData, let uiImage = UIImage(data: imageData), let cg = uiImage.cgImage else { return nil }
        let width = 16, height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        var rSum = 0, gSum = 0, bSum = 0, count = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Int(pixels[i + 3])
            if a < 40 { continue }
            rSum += Int(pixels[i])
            gSum += Int(pixels[i + 1])
            bSum += Int(pixels[i + 2])
            count += 1
        }
        guard count > 0 else { return nil }
        let r = UInt32(rSum / count)
        let g = UInt32(gSum / count)
        let b = UInt32(bSum / count)
        return (r << 16) | (g << 8) | b
    }
}

@MainActor
final class WorkoutMusicStore: ObservableObject {
    static let shared = WorkoutMusicStore()
    static let storageKey = "xt.workoutMusic.v1"

    @Published private(set) var sessionsByWorkout: [String: WorkoutMusicSession] = [:] {
        didSet { cachedLatest = Self.computeLatest(sessionsByWorkout) }
    }
    /// latestSession 只在数据变化时算一次（以前每次 body 都要 filter + sort 全部 session）
    private var cachedLatest: WorkoutMusicSession?
    private let ioQueue = DispatchQueue(label: "xt.workoutMusic.io", qos: .utility)

    /// 封面图单独存文件，不再塞进 UserDefaults（UserDefaults 一变，所有 @AppStorage 页面都会重算）
    nonisolated static var artworkDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("WorkoutMusic", isDirectory: true)
    }

    nonisolated static func artworkFileURL(workoutID: String, trackID: String) -> URL {
        let safe = "\(workoutID)-\(trackID)".replacingOccurrences(of: "/", with: "_")
        return artworkDirectory.appendingPathComponent(safe + ".img")
    }

    init() {
        load()
    }

    func session(for workoutID: String) -> WorkoutMusicSession? {
        if DemoMode.active {
            return Self.demoSession(workoutID: workoutID)
        }
        return sessionsByWorkout[workoutID]
    }

    var latestSession: WorkoutMusicSession? {
        if DemoMode.active {
            if DemoMode.screen == "home-topbar" || DemoMode.screen == "home-duo" || DemoMode.screen == "music-log" || DemoMode.screen == "home" {
                return Self.demoSession(workoutID: "demo-latest")
            }
            return nil
        }
        return cachedLatest
    }

    var sortedSessions: [WorkoutMusicSession] {
        if DemoMode.active {
            return Self.demoSessions()
        }
        return Self.sortSessions(sessionsByWorkout)
    }

    static func sortSessions(_ sessions: [String: WorkoutMusicSession]) -> [WorkoutMusicSession] {
        sessions.values
            .filter { !$0.tracks.isEmpty }
            .sorted { a, b in
                if a.date != b.date { return a.date > b.date }
                let aEnd = a.tracks.map(\.endedAt).max() ?? .distantPast
                let bEnd = b.tracks.map(\.endedAt).max() ?? .distantPast
                if aEnd != bEnd { return aEnd > bEnd }
                return a.workoutID > b.workoutID
            }
    }

    static func computeLatest(_ sessions: [String: WorkoutMusicSession]) -> WorkoutMusicSession? {
        sortSessions(sessions).first
    }

    func save(_ session: WorkoutMusicSession) {
        sessionsByWorkout[session.workoutID] = session
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              var decoded = try? JSONDecoder().decode([String: WorkoutMusicSession].self, from: data) else { return }
        var needsMigration = false
        for (wid, var session) in decoded {
            for i in session.tracks.indices {
                let url = Self.artworkFileURL(workoutID: wid, trackID: session.tracks[i].trackID)
                if session.tracks[i].artworkData != nil {
                    // 老数据：封面还在 UserDefaults 里，迁到文件
                    needsMigration = true
                } else if let art = try? Data(contentsOf: url) {
                    session.tracks[i].artworkData = art
                }
            }
            decoded[wid] = session
        }
        sessionsByWorkout = decoded
        if needsMigration { persist() }
    }

    /// 后台写盘：UserDefaults 只存曲目元数据（不含封面），封面写成独立文件
    private func persist() {
        let snapshot = sessionsByWorkout
        ioQueue.async {
            Self.write(snapshot)
        }
    }

    nonisolated static func write(_ sessions: [String: WorkoutMusicSession]) {
        let fm = FileManager.default
        try? fm.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        var stripped = sessions
        for (wid, var session) in sessions {
            for i in session.tracks.indices {
                if let art = session.tracks[i].artworkData {
                    let url = artworkFileURL(workoutID: wid, trackID: session.tracks[i].trackID)
                    if !fm.fileExists(atPath: url.path) {
                        try? art.write(to: url, options: .atomic)
                    }
                    session.tracks[i].artworkData = nil
                }
            }
            stripped[wid] = session
        }
        if let data = try? JSONEncoder().encode(stripped) {
            UserDefaults.standard.set(data, forKey: "xt.workoutMusic.v1")
        }
    }

    static func demoSession(workoutID: String) -> WorkoutMusicSession {
        let now = Day.nowDate
        return WorkoutMusicSession(
            workoutID: workoutID,
            workoutTitle: AppLang.isChinese ? "胸 + 肩" : "Chest + Shoulders",
            date: Day.today,
            tracks: [
                WorkoutTrackPlay(
                    trackID: "demo-1",
                    title: AppLang.isChinese ? "歌曲 A" : "Track A",
                    artist: AppLang.isChinese ? "歌手 A" : "Artist A",
                    startedAt: now.addingTimeInterval(-3600),
                    endedAt: now.addingTimeInterval(-2760),
                    playCount: 4,
                    matchedSets: [AppLang.isChinese ? "卧推 4 组" : "Bench 4 sets"],
                    accompaniedPR: true,
                    artworkTintHex: 0xD63BA8
                ),
                WorkoutTrackPlay(
                    trackID: "demo-2",
                    title: AppLang.isChinese ? "歌曲 B" : "Track B",
                    artist: AppLang.isChinese ? "歌手 B" : "Artist B",
                    startedAt: now.addingTimeInterval(-2700),
                    endedAt: now.addingTimeInterval(-2400),
                    playCount: 1,
                    matchedSets: [AppLang.isChinese ? "卧推 第 2–3 组" : "Bench Sets 2–3"],
                    accompaniedPR: false,
                    artworkTintHex: 0xF97316
                ),
                WorkoutTrackPlay(
                    trackID: "demo-3",
                    title: AppLang.isChinese ? "歌曲 C" : "Track C",
                    artist: AppLang.isChinese ? "歌手 C" : "Artist C",
                    startedAt: now.addingTimeInterval(-2300),
                    endedAt: now.addingTimeInterval(-2000),
                    playCount: 1,
                    matchedSets: [AppLang.isChinese ? "上斜史密斯 1–2 组" : "Incline Smith 1–2"],
                    accompaniedPR: true,
                    artworkTintHex: 0x0EA5E9
                ),
                WorkoutTrackPlay(
                    trackID: "demo-4",
                    title: AppLang.isChinese ? "歌曲 D" : "Track D",
                    artist: AppLang.isChinese ? "歌手 D" : "Artist D",
                    startedAt: now.addingTimeInterval(-1900),
                    endedAt: now.addingTimeInterval(-1500),
                    playCount: 1,
                    matchedSets: [AppLang.isChinese ? "夹胸 全部" : "Cable Fly All"],
                    accompaniedPR: false,
                    artworkTintHex: 0x6366F1
                ),
            ],
            headphoneExposure: HeadphoneExposureSummary(
                averageDB: 78,
                maxDB: 91,
                over80Minutes: 12,
                hasHighVolumeEvent: true
            )
        )
    }

    static func demoSessions() -> [WorkoutMusicSession] {
        let base = demoSession(workoutID: "demo-1")
        let s2 = WorkoutMusicSession(
            workoutID: "demo-2",
            workoutTitle: AppLang.isChinese ? "腿" : "Legs",
            date: Day.add(Day.today, -2),
            tracks: Array(base.tracks.prefix(3))
        )
        let s3 = WorkoutMusicSession(
            workoutID: "demo-3",
            workoutTitle: AppLang.isChinese ? "背 + 二头" : "Back + Biceps",
            date: Day.add(Day.today, -4),
            tracks: Array(base.tracks.prefix(4))
        )
        return [base, s2, s3]
    }
}

// MARK: - 专辑封面解码缓存（同一张封面只解码 + 缩小一次，body 里只读缓存）

enum ArtworkImageCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        return c
    }()

    static func key(for data: Data, pointSize: CGFloat) -> NSString {
        // 用长度 + 头尾各 64 字节做键：比对整块 Data 便宜得多，封面之间几乎不可能撞
        var hasher = Hasher()
        hasher.combine(data.count)
        hasher.combine(data.prefix(64))
        hasher.combine(data.suffix(64))
        hasher.combine(Int(pointSize))
        return NSString(string: String(hasher.finalize()))
    }

    static func image(for data: Data?, pointSize: CGFloat) -> UIImage? {
        guard let data, !data.isEmpty else { return nil }
        let k = key(for: data, pointSize: pointSize)
        if let hit = cache.object(forKey: k) { return hit }
        guard let full = UIImage(data: data) else { return nil }
        let px = pointSize * 3
        let thumb = full.preparingThumbnail(of: CGSize(width: px, height: px)) ?? full
        cache.setObject(thumb, forKey: k)
        return thumb
    }
}

// MARK: - 专辑封面视图（有真实封面用封面，无则用专辑主色圆角渐变块）

struct TrackArtworkView: View {
    let artworkData: Data?
    let tintHex: UInt32
    var size: CGFloat = 48
    var radius: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let ui = ArtworkImageCache.image(for: artworkData, pointSize: size) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color(hex: tintHex).opacity(0.95), Color(hex: tintHex).opacity(0.62)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}

// MARK: - 首页「最爱听」一行横卡（练到一半且有 nowPlaying 时显示播放控制；平时显示最爱听或空状态）

struct HomeMusicRowCard: View {
    @ObservedObject private var player = TrainingMusicPlayer.shared
    let session: WorkoutMusicSession?
    let isDuringWorkout: Bool
    let onTap: () -> Void

    var body: some View {
        let isZh = AppLang.isChinese
        let tint = HomeChipColor.music

        if isDuringWorkout, let np = player.nowPlaying {
            GlassCard(cornerRadius: 28, padding: 14) {
                HStack(spacing: 12) {
                    Button {
                        Haptic.tap()
                        onTap()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "music.note")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(tint)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(tint.opacity(0.14)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(np.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(np.artist.isEmpty ? (isZh ? "正在播放" : "Now Playing") : np.artist)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 2) {
                        Button {
                            Haptic.tap()
                            player.togglePlay()
                        } label: {
                            Image(systemName: np.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(tint)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale())
                        .accessibilityLabel(np.isPlaying ? (isZh ? "暂停" : "Pause") : (isZh ? "播放" : "Play"))

                        Button {
                            Haptic.tap()
                            player.skip(1)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale())
                        .accessibilityLabel(isZh ? "下一首" : "Next track")
                    }
                    .padding(.vertical, -6)
                    .padding(.trailing, -6)
                }
            }
            .accessibilityIdentifier("homeMusicNowPlayingRow")
        } else {
            let fav = session?.favoriteTrack
            let titleText = fav?.title ?? (isZh ? "训练时放首歌" : "Play some music")
            let subText: String = {
                if let fav {
                    return String(localized: "Played \(fav.playCount) times in workouts")
                }
                return isZh ? "用 Apple Music 放歌，这里会记下最爱听的" : "Play Apple Music while training to see your top track"
            }()

            Button {
                Haptic.tap()
                onTap()
            } label: {
                GlassCard(cornerRadius: 28, padding: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "music.note")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tint)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(tint.opacity(0.14)))

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(String(localized: "Top Track"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(tint)
                                if let fav, !fav.artist.isEmpty {
                                    Text("· \(fav.artist)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Text(titleText)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(subText)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier(fav != nil ? "homeFavoriteMusicCard" : "homeEmptyMusicCard")
        }
    }
}

// MARK: - 首页「最爱听」并排小卡（2026.12.21 home-chips-v3：训练周期小卡样式，音乐红图标+标题）

struct HomeFavoriteMusicCard: View {
    @Environment(\.colorScheme) private var scheme
    let session: WorkoutMusicSession
    let onTap: () -> Void

    var body: some View {
        let fav = session.favoriteTrack
        let loudExposure = session.headphoneExposure.flatMap { $0.averageDB >= 80 ? $0 : nil }

        Button {
            Haptic.tap()
            onTap()
        } label: {
            HomeChip(
                title: String(localized: "Top Track"),
                icon: "music.note",
                tint: HomeChipColor.music,
                minHeight: 104
            ) {
                Text(fav?.title ?? String(localized: "Workout Music"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let loudExposure {
                    // 耳机音量偏大时提醒（只改文字颜色，不加底色）
                    HStack(spacing: 4) {
                        Image(systemName: "ear.trianglebadge.exclamationmark")
                            .font(.system(size: 12, weight: .semibold))
                        Text(AppLang.isChinese ? "耳机 \(loudExposure.averageInt) dB" : "Audio \(loudExposure.averageInt) dB")
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .foregroundStyle(scheme == .dark ? Color(hex: 0xFFD60A) : Color(hex: 0xD97706))
                } else if let fav {
                    HomeChipFooter(text: String(localized: "Played \(fav.playCount) times in workouts"))
                }
            }
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeFavoriteMusicCard")
    }
}

// MARK: - 首页「最爱听」空状态小卡（尚无音乐记录时与旁边小卡并排展示，不整块消失）

struct HomeEmptyMusicCard: View {
    let onTap: () -> Void

    var body: some View {
        Button {
            Haptic.tap()
            onTap()
        } label: {
            HomeChip(
                title: String(localized: "Top Track"),
                icon: "music.note",
                tint: HomeChipColor.music,
                minHeight: 104
            ) {
                Text(AppLang.isChinese ? "训练时放首歌" : "Play some music")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(AppLang.isChinese ? "用 Apple Music 放歌，这里会记下最爱听的" : "Play Apple Music while training to see your top track")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeEmptyMusicCard")
    }
}

struct WorkoutMusicEmptyGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var authStatus: MusicAuthorization.Status = MusicAuthorization.currentStatus
    private var isZh: Bool { AppLang.isChinese }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(hex: 0xFA2D48).opacity(0.16))
                        .frame(width: 56, height: 56)
                        .overlay(
                            Image(systemName: "music.note")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(Color(hex: 0xFA2D48))
                        )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isZh ? "训练音乐自动记录" : "Workout Music Tracking")
                            .font(.system(size: 19, weight: .bold))
                        Text(isZh ? "仅支持系统「音乐」App（Apple Music）" : "Works with Apple Music only")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }

                Text(
                    isZh
                        ? "开始训练后，用系统「音乐」App 播放歌曲，X Training 会自动记下每次训练循环最多的「最爱听」和每组对应的伴奏，破纪录那首歌还会特别标出。\n\n受 iOS 系统限制，QQ 音乐、网易云音乐、Spotify 等第三方 App 正在播放的歌曲系统不开放读取。"
                        : "Play music in Apple Music during a workout and X Training automatically records your top track, matched sets, and PR songs.\n\niOS restricts third-party apps like Spotify, QQ Music, or NetEase Music from being read."
                )
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                if authStatus == .notDetermined {
                    Button {
                        Task {
                            authStatus = await MusicAuthorization.request()
                        }
                    } label: {
                        Text(isZh ? "授权访问 Apple Music" : "Allow Apple Music Access")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Capsule().fill(Color(hex: 0xFA2D48)))
                    }
                    .buttonStyle(PressScale())
                } else if authStatus == .denied || authStatus == .restricted {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text(isZh ? "去系统设置打开 Apple Music 权限" : "Open Settings for Apple Music")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Capsule().fill(Color(hex: 0xFA2D48)))
                    }
                    .buttonStyle(PressScale())
                }

                Spacer()
            }
            .padding(20)
            .navigationTitle(isZh ? "训练音乐" : "Workout Music")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isZh ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - PR-4：本次训练音乐记录页（Apple Music 歌单样式，与歌单详情复用同一套版式）

struct WorkoutMusicDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var music = TrainingMusicPlayer.shared
    let session: WorkoutMusicSession
    var workoutSubtitle: String? = nil

    @State private var savingPlaylist = false
    @State private var savedPlaylist = false
    @State private var toastMessage: String? = nil
    @State private var toastTask: Task<Void, Never>? = nil

    private var isZh: Bool { AppLang.isChinese }

    private var headerTintHex: UInt32 {
        session.favoriteTrack?.artworkTintHex ?? session.tracks.first?.artworkTintHex ?? 0xD63BA8
    }

    private var formattedDotDate: String {
        Day.shortDate(session.date).replacingOccurrences(of: "/", with: ".")
    }

    private var metaLine: String {
        let countText = isZh ? "\(session.tracks.count) 首" : "\(session.tracks.count) songs"
        let durationText = isZh
            ? "训练中播放 \(session.totalPlayMinutes) 分钟"
            : "\(session.totalPlayMinutes) min in workout"
        return "\(Day.label(session.date)) · \(countText) · \(durationText)"
    }

    var body: some View {
        ZStack(alignment: .top) {
            PageBackground(showGlow: false)
            AppleMusicHeaderGradient(tintHex: headerTintHex)

            ScrollView {
                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 16)
                        .padding(.top, 12)

                    heroSection
                        .padding(.horizontal, 16)
                        .padding(.top, 12)

                    AppleMusicPlaylistActionButtons(
                        onPlay: {
                            music.playWorkoutTracks(session.tracks, playlistTitle: session.workoutTitle, startAt: 0, shuffled: false)
                        },
                        onShuffle: {
                            music.playWorkoutTracks(session.tracks, playlistTitle: session.workoutTitle, startAt: 0, shuffled: true)
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 20)

                    if let fav = session.favoriteTrack {
                        favoriteSummaryLine(fav)
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                    }

                    tracksListSection
                        .padding(.top, 16)

                    if let exposure = session.headphoneExposure {
                        headphoneExposureCard(exposure)
                            .padding(.horizontal, 16)
                            .padding(.top, 20)
                    }
                }
                .padding(.bottom, 32)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }

            if let toastMessage {
                Text(toastMessage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassSurface(in: Capsule())
                    .shadow(color: Color.black.opacity(scheme == .dark ? 0.45 : 0.12), radius: 14, y: 6)
                    .padding(.top, 64)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .safeAreaInset(edge: .bottom) {
            MusicMiniPlayerBar()
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if DemoMode.active {
                music.seedDemoIfNeeded()
            }
        }
        .onDisappear {
            toastTask?.cancel()
        }
    }

    // MARK: 顶栏（右上角 ＋ 存歌单 + 完成）

    private var topBar: some View {
        HStack {
            Spacer()
            HStack(spacing: 8) {
                Button {
                    savePlaylistToAppleMusic()
                } label: {
                    Group {
                        if savingPlaylist {
                            ProgressView()
                                .tint(Theme.accent)
                                .scaleEffect(0.85)
                        } else {
                            Image(systemName: savedPlaylist ? "checkmark" : "plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(savedPlaylist ? Color(.systemGreen) : Theme.accent)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .glassSurface(in: Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .disabled(savingPlaylist)
                .accessibilityIdentifier("saveAppleMusicPlaylistButton")
                .accessibilityLabel(isZh ? "存成 Apple Music 歌单" : "Save as Apple Music Playlist")

                Button {
                    Haptic.tap()
                    dismiss()
                } label: {
                    Text(isZh ? "完成" : "Done")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .glassSurface(in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
            }
        }
    }

    private var heroSection: some View {
        VStack(spacing: 12) {
            XTrainingPlaylistArtwork(
                title: session.workoutTitle,
                dateText: formattedDotDate,
                size: 190,
                cornerRadius: 12
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.50 : 0.22), radius: 22, y: 12)

            VStack(spacing: 4) {
                Text(session.workoutTitle)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(isZh ? "X Training 训练歌单" : "X Training Workout Playlist")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.accent)

                Text(metaLine)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 4)
        }
    }

    private func favoriteSummaryLine(_ fav: WorkoutTrackPlay) -> some View {
        let detail = isZh
            ? "，循环 \(fav.playCount) 遍、播放 \(fav.durationMinutes) 分钟"
            : " · \(fav.playCount) plays, \(fav.durationMinutes) min"
        return HStack(spacing: 4) {
            Image(systemName: "star.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.accent)
            (
                Text(isZh ? "本次最爱听：" : "Top track: ")
                    .foregroundColor(.secondary)
                + Text(fav.title)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                + Text(detail)
                    .foregroundColor(.secondary)
            )
            .font(.system(size: 13))
            .monospacedDigit()
            .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tracksListSection: some View {
        let favoriteID = session.favoriteTrack?.id
        return VStack(spacing: 0) {
            ForEach(Array(session.tracks.enumerated()), id: \.element.id) { idx, track in
                let isFavorite = (track.id == favoriteID)
                let isCurrent = isTrackPlaying(track)

                Button {
                    music.playWorkoutTracks(session.tracks, playlistTitle: session.workoutTitle, startAt: idx, shuffled: false)
                } label: {
                    HStack(spacing: 12) {
                        TrackArtworkView(artworkData: track.artworkData, tintHex: track.artworkTintHex, size: 46, radius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                if isCurrent {
                                    AppleMusicPlayingIndicator(isPlaying: music.nowPlaying?.isPlaying == true)
                                } else if isFavorite {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Theme.accent)
                                }
                                Text(track.title)
                                    .font(.system(size: 16, weight: isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? Theme.accent : .primary)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 6) {
                                Text(track.artist)
                                    .lineLimit(1)
                                if track.accompaniedPR {
                                    Text("·")
                                    Text(isZh ? "破纪录" : "PR")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(isZh ? "\(track.playCount) 遍" : "\(track.playCount)×")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)

                        Menu {
                            Button {
                                music.playWorkoutTracks(session.tracks, playlistTitle: session.workoutTitle, startAt: idx, shuffled: false)
                            } label: {
                                Label(isZh ? "从这首播放" : "Play from Here", systemImage: "play.fill")
                            }
                            Button {
                                savePlaylistToAppleMusic()
                            } label: {
                                Label(isZh ? "存成 Apple Music 歌单" : "Save as Apple Music Playlist", systemImage: "plus")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 40)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if idx < session.tracks.count - 1 {
                    Rectangle()
                        .fill(Color.primary.opacity(scheme == .dark ? 0.12 : 0.08))
                        .frame(height: 0.5)
                        .padding(.leading, 74)
                        .padding(.trailing, 16)
                }
            }
        }
    }

    private func isTrackPlaying(_ track: WorkoutTrackPlay) -> Bool {
        guard let np = music.nowPlaying else { return false }
        if !track.trackID.isEmpty && np.trackID == track.trackID { return true }
        return np.title.caseInsensitiveCompare(track.title) == .orderedSame
            && np.artist.caseInsensitiveCompare(track.artist) == .orderedSame
    }

    private func savePlaylistToAppleMusic() {
        guard !savingPlaylist else { return }
        Haptic.tap()
        savingPlaylist = true
        Task {
            defer { savingPlaylist = false }
            do {
                _ = try await AppleMusicPlaylistSaver.save(session: session)
                Haptic.success()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    savedPlaylist = true
                }
                showToast(isZh ? "已存到 Apple Music" : "Saved to Apple Music")
            } catch {
                showToast(error.localizedDescription)
            }
        }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            toastMessage = text
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                toastMessage = nil
            }
        }
    }

    private func headphoneExposureCard(_ exposure: HeadphoneExposureSummary) -> some View {
        let dark = (scheme == .dark)
        let avgColor = HeadphoneExposureSummary.levelColor(for: exposure.averageDB, dark: dark)
        let maxColor = HeadphoneExposureSummary.levelColor(for: exposure.maxDB, dark: dark)
        let overColor: Color = exposure.over80MinutesInt > 0
            ? (dark ? Color(hex: 0xFFD60A) : Color(hex: 0xD97706))
            : Color(hex: 0x30D158)

        return GlassCard(cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "headphones")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(isZh ? "耳机音量" : "Headphone Audio")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isZh ? "平均" : "Avg")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("\(exposure.averageInt) dB")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(avgColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(isZh ? "最高" : "Peak")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("\(exposure.maxInt) dB")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(maxColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(isZh ? "超 80 dB" : "≥80 dB")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(isZh ? "\(exposure.over80MinutesInt) 分钟" : "\(exposure.over80MinutesInt) min")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(overColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if exposure.hasHighVolumeEvent {
                    HStack(spacing: 8) {
                        Image(systemName: "ear.trianglebadge.exclamationmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(dark ? Color(hex: 0xFFD60A) : Color(hex: 0xD97706))
                        Text(isZh ? "这次训练耳机音量偏高，建议调低一点保护听力" : "Headphone volume was high during this workout — consider lowering it to protect your hearing")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .accessibilityIdentifier("headphoneExposureCard")
    }
}
