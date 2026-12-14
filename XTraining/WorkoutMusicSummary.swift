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

    static func computeLatest(_ sessions: [String: WorkoutMusicSession]) -> WorkoutMusicSession? {
        sessions.values
            .filter { !$0.tracks.isEmpty }
            .sorted { a, b in
                if a.date != b.date { return a.date > b.date }
                let aEnd = a.tracks.map(\.endedAt).max() ?? .distantPast
                let bEnd = b.tracks.map(\.endedAt).max() ?? .distantPast
                if aEnd != bEnd { return aEnd > bEnd }
                return a.workoutID > b.workoutID
            }
            .first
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

// MARK: - 首页「最爱听」并排小卡（底色 = 专辑图主色 16% 叠底色）

struct HomeFavoriteMusicCard: View {
    @Environment(\.colorScheme) private var scheme
    let session: WorkoutMusicSession
    let onTap: () -> Void

    var body: some View {
        let fav = session.favoriteTrack
        // 主色在录歌时已算好存进 artworkTintHex，body 里不再解码图片
        let hex = fav?.artworkTintHex ?? 0xD63BA8
        let baseColor = scheme == .dark ? Theme.darkCardBase : Color.white
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        Button {
            Haptic.tap()
            onTap()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                TrackArtworkView(artworkData: fav?.artworkData, tintHex: hex, size: 48, radius: 12)
                VStack(alignment: .leading, spacing: 3) {
                    Text(fav?.title ?? (AppLang.isChinese ? "本次音乐" : "Workout Music"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(AppLang.isChinese ? "这次最爱听" : "Top Track")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let exposure = session.headphoneExposure {
                        let loud = exposure.averageDB >= 80
                        HStack(spacing: 4) {
                            if loud {
                                Image(systemName: "ear.trianglebadge.exclamationmark")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(AppLang.isChinese ? "耳机 \(exposure.averageInt) dB" : "Audio \(exposure.averageInt) dB")
                                .font(.system(size: 11, weight: loud ? .semibold : .medium))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .foregroundStyle(
                            loud
                                ? (scheme == .dark ? Color(hex: 0xFFD60A) : Color(hex: 0xD97706))
                                : Color.secondary
                        )
                        .padding(.top, 1)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
            .background {
                ZStack {
                    shape.fill(baseColor)
                    shape.fill(Color(hex: hex).opacity(0.16))
                }
            }
            .overlay(
                shape.strokeBorder(Color(hex: hex).opacity(scheme == .dark ? 0.24 : 0.16), lineWidth: 0.5)
            )
            .contentShape(shape)
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeFavoriteMusicCard")
    }
}

// MARK: - 首页「最爱听」空状态小卡（尚无音乐记录时与打卡地球并排展示，不整块消失）

struct HomeEmptyMusicCard: View {
    @Environment(\.colorScheme) private var scheme
    let onTap: () -> Void

    var body: some View {
        let baseColor = scheme == .dark ? Theme.darkCardBase : Color.white
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        Button {
            Haptic.tap()
            onTap()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(hex: 0xFA2D48).opacity(scheme == .dark ? 0.22 : 0.14))
                    .frame(width: 48, height: 48)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xFA2D48))
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(AppLang.isChinese ? "最爱听" : "Top Track")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(AppLang.isChinese ? "训练时用 Apple Music 放歌，这里会出现你最爱听的" : "Play Apple Music during workouts to see your top track")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
            .background {
                ZStack {
                    shape.fill(baseColor)
                    shape.fill(Color(hex: 0xFA2D48).opacity(scheme == .dark ? 0.10 : 0.06))
                }
            }
            .overlay(
                shape.strokeBorder(
                    Color(hex: 0xFA2D48).opacity(scheme == .dark ? 0.22 : 0.16),
                    lineWidth: 0.7
                )
            )
            .shadow(color: scheme == .dark ? .clear : Color.black.opacity(0.05), radius: 10, y: 4)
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

// MARK: - 本次音乐详情页（PR3 入口，PR6 补齐完整 Apple Music 歌单保存）

struct WorkoutMusicDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let session: WorkoutMusicSession
    var workoutSubtitle: String? = nil

    @State private var savingPlaylist = false
    @State private var playlistMessage: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.workoutTitle)
                            .font(.system(size: 32, weight: .heavy))
                            .foregroundStyle(.primary)
                        Text(workoutSubtitle ?? "\(Day.label(session.date)) · \(AppLang.isChinese ? "本次训练音乐记录" : "Workout Music Log")")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }

                    if let exposure = session.headphoneExposure {
                        headphoneExposureCard(exposure)
                    }

                    if let fav = session.favoriteTrack {
                        favoriteCard(fav)
                    }

                    HStack {
                        Text(AppLang.isChinese ? "本次音乐 · \(session.tracks.count) 首" : "Session Music · \(session.tracks.count)")
                            .font(.system(size: 18, weight: .bold))
                        Spacer()
                        Text(AppLang.isChinese ? "全部" : "All")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }

                    tracksListCard

                    Button {
                        guard !savingPlaylist else { return }
                        Haptic.tap()
                        savingPlaylist = true
                        Task {
                            defer { savingPlaylist = false }
                            do {
                                let name = try await AppleMusicPlaylistSaver.save(session: session)
                                Haptic.success()
                                playlistMessage = AppLang.isChinese ? "已保存歌单「\(name)」到 Apple Music" : "Saved \"\(name)\" to Apple Music"
                            } catch {
                                playlistMessage = error.localizedDescription
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if savingPlaylist {
                                ProgressView()
                                    .tint(scheme == .dark ? .black : .white)
                            }
                            Text(AppLang.isChinese ? "存成 Apple Music 歌单" : "Save as Apple Music Playlist")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(
                            Capsule()
                                .fill(scheme == .dark ? Color.white : Color.black)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("saveAppleMusicPlaylistButton")

                    if let playlistMessage {
                        Text(playlistMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(16)
            }
            .background(PageBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }

    private func headphoneExposureCard(_ exposure: HeadphoneExposureSummary) -> some View {
        let dark = (scheme == .dark)
        let isZh = AppLang.isChinese
        let avgColor = HeadphoneExposureSummary.levelColor(for: exposure.averageDB, dark: dark)
        let maxColor = HeadphoneExposureSummary.levelColor(for: exposure.maxDB, dark: dark)
        let overColor: Color = exposure.over80MinutesInt > 0
            ? (dark ? Color(hex: 0xFFD60A) : Color(hex: 0xD97706))
            : Color(hex: 0x30D158)

        return GlassCard(cornerRadius: 22, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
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
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill((dark ? Color(hex: 0xFFD60A) : Color(hex: 0xF59E0B)).opacity(dark ? 0.16 : 0.12))
                    )
                }
            }
        }
        .accessibilityIdentifier("headphoneExposureCard")
    }

    private func favoriteCard(_ fav: WorkoutTrackPlay) -> some View {
        let hex: UInt32 = fav.artworkTintHex
        let accent = Color(hex: hex)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                    Text(AppLang.isChinese ? "本次训练最爱听" : "Top Track of Workout")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
                if session.totalPRCount > 0 {
                    Text(AppLang.isChinese ? "伴随 \(session.totalPRCount) 个 PR" : "\(session.totalPRCount) PR")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xFFD60A))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(hex: 0xFFD60A).opacity(0.18)))
                }
            }
            HStack(spacing: 14) {
                TrackArtworkView(artworkData: fav.artworkData, tintHex: hex, size: 68, radius: 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text(fav.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(fav.artist)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5)
            HStack(spacing: 20) {
                metricBlock(
                    value: AppLang.isChinese ? "\(fav.playCount) 遍" : "\(fav.playCount)×",
                    label: AppLang.isChinese ? "循环次数" : "Loops"
                )
                metricBlock(
                    value: AppLang.isChinese ? "\(fav.durationMinutes) 分钟" : "\(fav.durationMinutes) min",
                    label: AppLang.isChinese ? "播放时长" : "Duration"
                )
                if let firstSet = fav.matchedSets.first {
                    metricBlock(
                        value: firstSet,
                        label: AppLang.isChinese ? "陪你练的组" : "Matched Sets"
                    )
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(Color(hex: 0x16121C))
                shape.fill(
                    LinearGradient(
                        colors: [accent.opacity(0.32), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
    }

    private func metricBlock(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private var tracksListCard: some View {
        GlassCard(cornerRadius: 24, padding: 14) {
            VStack(spacing: 0) {
                ForEach(Array(session.tracks.enumerated()), id: \.element.id) { idx, track in
                    if idx > 0 { GlassDivider().padding(.vertical, 10) }
                    HStack(spacing: 12) {
                        TrackArtworkView(artworkData: track.artworkData, tintHex: track.artworkTintHex, size: 42, radius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 15, weight: .semibold))
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            if let s = track.matchedSets.first {
                                Text(s)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if track.accompaniedPR {
                                Text(AppLang.isChinese ? "破纪录" : "PR")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                }
            }
        }
    }
}
