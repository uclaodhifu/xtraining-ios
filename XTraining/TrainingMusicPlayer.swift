import Foundation
import MediaPlayer
import MusicKit
import SwiftUI
import UIKit

// MARK: - 训练音乐：读「音乐」App 资料库里的歌单、用系统播放器播放、给锁屏训练音乐卡提供正在播放的歌
// 用系统播放器（systemMusicPlayer）而不是 App 内播放器：训练时 WorkoutMusicRecorder 读的就是系统播放器，
// 这样从这里点开的歌单也能被记录、存歌单；读资料库只要「媒体与 Apple Music」权限，不依赖 MusicKit 开发者令牌。

struct TrainingPlaylist: Identifiable, Hashable {
    let id: UInt64
    let name: String
    let trackCount: Int
    let durationSeconds: TimeInterval
    var isXTraining: Bool { TrainingPlaylistCatalog.isXTrainingName(name) }
    var tintHex: UInt32 { TrainingPlaylistCatalog.fallbackTint(for: name) }
}

enum TrainingPlaylistCatalog {
    /// 首屏只放几个，点「全部」展开
    static let previewLimit = 6

    /// 训练里存的歌单名都以「X Training · 」开头（见 AppleMusicPlaylistSaver.playlistName）
    static func isXTrainingName(_ name: String) -> Bool {
        name.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("x training")
    }

    /// 自己的歌单在前（保持资料库原顺序），训练里存的歌单排在后面；空歌单不显示
    static func ordered(_ list: [TrainingPlaylist]) -> [TrainingPlaylist] {
        let nonEmpty = list.filter { $0.trackCount > 0 }
        return nonEmpty.filter { !$0.isXTraining } + nonEmpty.filter(\.isXTraining)
    }

    static func filtered(_ list: [TrainingPlaylist], query: String) -> [TrainingPlaylist] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return list }
        return list.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    static func visible(_ list: [TrainingPlaylist], showAll: Bool) -> [TrainingPlaylist] {
        showAll ? list : Array(list.prefix(previewLimit))
    }

    /// 歌单总时长拆成「小时、分钟」（四舍五入到分钟，不满 1 分钟按 1 分钟）
    static func durationParts(_ seconds: TimeInterval) -> (hours: Int, minutes: Int) {
        guard seconds > 0 else { return (0, 0) }
        let totalMinutes = max(1, Int((seconds / 60).rounded()))
        return (totalMinutes / 60, totalMinutes % 60)
    }

    /// 「32 首 · 1 小时 48 分」/「18 首 · 58 分钟」
    static func subtitle(trackCount: Int, duration: TimeInterval) -> String {
        let songs = String(localized: "\(trackCount) songs")
        let parts = durationParts(duration)
        let time: String
        if parts.hours > 0 {
            time = String(localized: "\(parts.hours) hr \(parts.minutes) min")
        } else if parts.minutes > 0 {
            time = String(localized: "\(parts.minutes) min")
        } else {
            return songs
        }
        return "\(songs) · \(time)"
    }

    /// 没封面时的渐变色：按歌单名稳定取色（不用 hashValue，它每次启动都会变）
    static func fallbackTint(for name: String) -> UInt32 {
        let palette: [UInt32] = [0xFF7A1A, 0xE5337A, 0x14B8A6, 0x7C5CF0, 0x0EA5E9, 0xF43F5E]
        var h: UInt32 = 2166136261
        for b in name.utf8 {
            h ^= UInt32(b)
            h = h &* 16777619
        }
        return palette[Int(h % UInt32(palette.count))]
    }
}

/// 「上次听它破了 PR」：以前训练记录里这首歌陪伴过 PR 就算
enum TrainingMusicPR {
    static func hadPR(trackID: String, title: String, artist: String, in sessions: [WorkoutMusicSession]) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for session in sessions {
            for track in session.tracks where track.accompaniedPR {
                if !trackID.isEmpty, track.trackID == trackID { return true }
                if !t.isEmpty,
                   track.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == t,
                   track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == a {
                    return true
                }
            }
        }
        return false
    }
}

struct LiveMusicFingerprint: Equatable {
    let trackID: String
    let title: String
    let artist: String
    let isPlaying: Bool
    let artworkFile: String?
}

struct TrainingNowPlaying: Equatable {
    let trackID: String
    let title: String
    let artist: String
    let artwork: UIImage?
    var artworkFile: String? = nil
    var isPlaying: Bool
    let tintHex: UInt32
    let hadPR: Bool
    var elapsed: TimeInterval
    let duration: TimeInterval
    var sampledAt: Date

    var fingerprint: LiveMusicFingerprint {
        LiveMusicFingerprint(trackID: trackID, title: title, artist: artist, isPlaying: isPlaying, artworkFile: artworkFile)
    }

    static func == (l: TrainingNowPlaying, r: TrainingNowPlaying) -> Bool {
        l.trackID == r.trackID && l.isPlaying == r.isPlaying && l.title == r.title
            && l.artworkFile == r.artworkFile
            && Int(l.elapsed) == Int(r.elapsed) && l.hadPR == r.hadPR
    }

    func liveState() -> RestMusicState {
        RestMusicState(
            title: title,
            artist: artist,
            isPlaying: isPlaying,
            tintHex: tintHex,
            hadPR: hadPR,
            elapsed: elapsed,
            duration: duration,
            sampledAt: sampledAt,
            artworkFile: artworkFile
        )
    }
}

@MainActor
final class TrainingMusicPlayer: ObservableObject {
    static let shared = TrainingMusicPlayer()

    @Published private(set) var authStatus: MusicAuthorization.Status = .notDetermined
    @Published private(set) var playlists: [TrainingPlaylist] = []
    @Published private(set) var artworks: [UInt64: UIImage] = [:]
    @Published private(set) var nowPlaying: TrainingNowPlaying? = nil
    @Published private(set) var currentPlaylistName: String? = nil
    @Published private(set) var loaded = false

    private var mediaPlaylists: [UInt64: MPMediaPlaylist] = [:]
    private var observing = false
    private var observers: [NSObjectProtocol] = []
    private var prCache: [String: Bool] = [:]
    private var pollTask: Task<Void, Never>?
    private var lastPushedFingerprint: LiveMusicFingerprint?

    /// 兜底轮询专用判定：只在正在放的歌或播放状态发生变化时才更新 Live Activity，避免无谓消耗系统配额
    static func shouldRefreshLiveActivity(previous: LiveMusicFingerprint?, current: LiveMusicFingerprint?) -> Bool {
        previous != current
    }

    private var isUnitTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private var player: MPMusicPlayerController { MPMusicPlayerController.systemMusicPlayer }

    /// 已授权时开始监听系统播放器（切歌 / 暂停），并刷新正在播放
    func activate() {
        guard !isUnitTest, !DemoMode.active else { return }
        authStatus = MusicAuthorization.currentStatus
        guard authStatus == .authorized else { return }
        if !observing {
            observing = true
            player.beginGeneratingPlaybackNotifications()
            let center = NotificationCenter.default
            for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                         .MPMusicPlayerControllerPlaybackStateDidChange] {
                observers.append(center.addObserver(forName: name, object: player, queue: .main) { _ in
                    Task { @MainActor in TrainingMusicPlayer.shared.playbackChanged() }
                })
            }
        }
        refreshNowPlaying()
    }

    func requestAccess() async {
        guard !isUnitTest else { return }
        var status = MusicAuthorization.currentStatus
        if status == .notDetermined {
            status = await MusicAuthorization.request()
        }
        authStatus = status
        if status == .authorized {
            activate()
            loadPlaylists()
        } else {
            loaded = true
        }
    }

    func loadPlaylists() {
        guard !isUnitTest, MusicAuthorization.currentStatus == .authorized else {
            loaded = true
            return
        }
        let collections = MPMediaQuery.playlists().collections as? [MPMediaPlaylist] ?? []
        var list: [TrainingPlaylist] = []
        var map: [UInt64: MPMediaPlaylist] = [:]
        var arts: [UInt64: UIImage] = [:]
        for pl in collections {
            let id = pl.persistentID
            let name = (pl.value(forProperty: MPMediaPlaylistPropertyName) as? String) ?? ""
            let items = pl.items
            let duration = items.reduce(0) { $0 + $1.playbackDuration }
            list.append(TrainingPlaylist(id: id, name: name.isEmpty ? String(localized: "Playlist") : name,
                                         trackCount: items.count, durationSeconds: duration))
            map[id] = pl
            if let art = (pl.representativeItem ?? items.first)?.artwork?.image(at: CGSize(width: 360, height: 360)) {
                arts[id] = art
            }
        }
        mediaPlaylists = map
        artworks = arts
        playlists = TrainingPlaylistCatalog.ordered(list)
        loaded = true
    }

    func play(_ playlist: TrainingPlaylist) {
        guard let pl = mediaPlaylists[playlist.id] else { return }
        player.setQueue(with: pl)
        player.play()
        currentPlaylistName = playlist.name
        Haptic.tap()
        scheduleRefresh()
    }

    func togglePlay() {
        guard !isUnitTest else { return }
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
        if var np = nowPlaying {
            np.isPlaying.toggle()
            np.elapsed = player.currentPlaybackTime
            np.sampledAt = Date()
            nowPlaying = np
        }
        RestTimer.shared.refreshLiveActivity()
        scheduleRefresh()
    }

    /// direction > 0 下一首；< 0 上一首（已经放了 3 秒以上先回到开头，和「音乐」App 一样）
    func skip(_ direction: Int) {
        guard !isUnitTest else { return }
        if direction >= 0 {
            player.skipToNextItem()
        } else if player.currentPlaybackTime > 3 {
            player.skipToBeginning()
        } else {
            player.skipToPreviousItem()
        }
        scheduleRefresh()
    }

    /// 锁屏卡用：没有歌就返回 nil（卡片只显示休息倒计时）
    func liveState() -> RestMusicState? {
        guard FeatureFlags.workoutMusic else { return nil }
        return nowPlaying?.liveState()
    }

    /// 训练进行中每 10 秒兜底对比一次正在放的歌，只有变了才推 Live Activity
    func startWorkoutPolling() {
        guard !isUnitTest, !DemoMode.active, pollTask == nil else { return }
        lastPushedFingerprint = nowPlaying?.fingerprint
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self, !Task.isCancelled else { return }
                guard RestTimer.shared.hasActiveWorkoutCard else {
                    self.pollTask = nil
                    return
                }
                self.pollIfTrackChanged()
            }
        }
    }

    func stopWorkoutPolling() {
        pollTask?.cancel()
        pollTask = nil
        lastPushedFingerprint = nil
    }

    func pollIfTrackChanged() {
        refreshNowPlaying()
        let current = nowPlaying?.fingerprint
        guard Self.shouldRefreshLiveActivity(previous: lastPushedFingerprint, current: current) else { return }
        lastPushedFingerprint = current
        RestTimer.shared.refreshLiveActivity()
    }

    private func scheduleRefresh() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            self.playbackChanged()
        }
    }

    private func playbackChanged() {
        refreshNowPlaying()
        lastPushedFingerprint = nowPlaying?.fingerprint
        RestTimer.shared.refreshLiveActivity()
    }

    func refreshNowPlaying() {
        guard !isUnitTest, MusicAuthorization.currentStatus == .authorized else { return }
        guard let item = player.nowPlayingItem, let title = item.title, !title.isEmpty else {
            nowPlaying = nil
            return
        }
        let artist = item.artist ?? "Apple Music"
        let id = item.playbackStoreID.isEmpty ? "\(title)|\(artist)" : item.playbackStoreID
        let art = item.artwork?.image(at: CGSize(width: 180, height: 180))
        let artworkFile: String? = {
            if let old = nowPlaying, old.trackID == id, let existing = old.artworkFile,
               RestArtworkStore.loadArtwork(fileName: existing) != nil {
                return existing
            }
            guard let art else { return nil }
            return RestArtworkStore.saveArtwork(art, trackID: id)
        }()
        let tint: UInt32 = {
            if let old = nowPlaying, old.trackID == id { return old.tintHex }
            return DominantColorExtractor.averageHex(from: art?.jpegData(compressionQuality: 0.6))
                ?? TrainingPlaylistCatalog.fallbackTint(for: id)
        }()
        let hadPR: Bool = {
            if let cached = prCache[id] { return cached }
            let v = TrainingMusicPR.hadPR(trackID: id, title: title, artist: artist,
                                          in: Array(WorkoutMusicStore.shared.sessionsByWorkout.values))
            prCache[id] = v
            return v
        }()
        let np = TrainingNowPlaying(
            trackID: id,
            title: title,
            artist: artist,
            artwork: art,
            artworkFile: artworkFile,
            isPlaying: player.playbackState == .playing,
            tintHex: tint,
            hadPR: hadPR,
            elapsed: player.currentPlaybackTime.isFinite ? player.currentPlaybackTime : 0,
            duration: item.playbackDuration,
            sampledAt: Date()
        )
        if np != nowPlaying { nowPlaying = np }
    }
}
