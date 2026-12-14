import Foundation
import MediaPlayer
import MusicKit
import SwiftUI
import UIKit

// MARK: - PR6 Apple Music 训练音乐自动记录（每 15 秒采样、去重、组别与 PR 关联、存成 Apple Music 歌单）

struct AppleMusicNowPlayingSnapshot: Equatable {
    let trackID: String
    let title: String
    let artist: String
    let artworkData: Data?
}

@MainActor
final class WorkoutMusicRecorder: ObservableObject {
    static let shared = WorkoutMusicRecorder()
    static let pollIntervalSeconds: UInt64 = 15
    static let enabledKey = "xt.workoutMusicEnabled"

    @Published private(set) var activeSession: WorkoutMusicSession? = nil
    private var lastSampledTrackID: String? = nil
    private var pollTask: Task<Void, Never>? = nil
    private var loggedNoTrackThisWorkout = false
    private var sessionStartedAt: Date? = nil

    static func isRecordingEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    /// 可注入的正在播放读取器（默认读系统 Apple Music 播放器，单测可注入 mock）
    var nowPlayingProvider: () -> AppleMusicNowPlayingSnapshot? = {
        WorkoutMusicRecorder.readSystemAppleMusic()
    }

    func start(workoutID: String, title: String, date: String) {
        guard FeatureFlags.workoutMusic, Self.isRecordingEnabled() else {
            stopPollingOnly()
            activeSession = nil
            return
        }
        stopPollingOnly()
        loggedNoTrackThisWorkout = false
        sessionStartedAt = Date()
        if let existing = WorkoutMusicStore.shared.sessionsByWorkout[workoutID] {
            activeSession = existing
        } else {
            activeSession = WorkoutMusicSession(
                workoutID: workoutID,
                workoutTitle: title,
                date: date,
                tracks: []
            )
        }
        lastSampledTrackID = nil

        guard !DemoMode.active else { return }
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isUnitTest {
            Task { @MainActor in
                await Health.shared.ensureHeadphoneAudioPermission()
            }
        }
        pollTask = Task { [weak self] in
            guard let self else { return }
            var status = MusicAuthorization.currentStatus
            if status == .notDetermined {
                status = await MusicAuthorization.request()
            }
            guard !Task.isCancelled else { return }
            guard status == .authorized else {
                self.logMissingTrackOnce("music: permission \(status), skip polling")
                return
            }
            while !Task.isCancelled {
                self.sampleOnce(activeSetLabel: nil, isPR: false, at: Date())
                try? await Task.sleep(nanoseconds: Self.pollIntervalSeconds * 1_000_000_000)
            }
        }
    }

    func markSetActivity(exerciseName: String, setCount: Int, isPR: Bool, at now: Date = Date()) {
        guard FeatureFlags.workoutMusic, Self.isRecordingEnabled(), activeSession != nil else { return }
        let label = exerciseName.isEmpty
            ? nil
            : (AppLang.isChinese ? "\(DataVocab.exercise(exerciseName)) 第 \(max(1, setCount)) 组" : "\(DataVocab.exercise(exerciseName)) Set \(max(1, setCount))")
        sampleOnce(activeSetLabel: label, isPR: isPR, at: now)
    }

    func sampleOnce(activeSetLabel: String?, isPR: Bool, at now: Date = Date()) {
        guard let snap = nowPlayingProvider() else {
            lastSampledTrackID = nil
            logMissingTrackOnce("music: no Apple Music track playing (auth=\(MusicAuthorization.currentStatus))")
            return
        }
        ingest(snapshot: snap, activeSetLabel: activeSetLabel, isPR: isPR, at: now)
    }

    private func logMissingTrackOnce(_ msg: String) {
        guard !loggedNoTrackThisWorkout, !DemoMode.active else { return }
        loggedNoTrackThisWorkout = true
        BugLog.add(msg)
    }

    /// 纯采样归并逻辑（单测覆盖）：同曲连续播放合并延长时长，切歌后切回累加 playCount，关联组与 PR
    func ingest(snapshot: AppleMusicNowPlayingSnapshot, activeSetLabel: String?, isPR: Bool, at now: Date) {
        guard var session = activeSession else { return }
        let cleanTitle = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }

        let isSameContinuous = (lastSampledTrackID == snapshot.trackID)
        if let idx = session.tracks.firstIndex(where: { $0.trackID == snapshot.trackID }) {
            session.tracks[idx].endedAt = max(session.tracks[idx].endedAt, now)
            if !isSameContinuous {
                session.tracks[idx].playCount += 1
            }
            if let activeSetLabel, !activeSetLabel.isEmpty, !session.tracks[idx].matchedSets.contains(activeSetLabel) {
                session.tracks[idx].matchedSets.append(activeSetLabel)
            }
            if isPR {
                session.tracks[idx].accompaniedPR = true
            }
            if session.tracks[idx].artworkData == nil, let art = snapshot.artworkData {
                session.tracks[idx].artworkData = art
                if let hex = DominantColorExtractor.averageHex(from: art) {
                    session.tracks[idx].artworkTintHex = hex
                }
            }
        } else {
            let tintHex = DominantColorExtractor.averageHex(from: snapshot.artworkData)
                ?? Self.fallbackTintHex(for: snapshot.trackID)
            let cleanArtist = snapshot.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            let track = WorkoutTrackPlay(
                trackID: snapshot.trackID,
                title: cleanTitle,
                artist: cleanArtist.isEmpty ? "Apple Music" : cleanArtist,
                startedAt: now,
                endedAt: now.addingTimeInterval(Double(Self.pollIntervalSeconds)),
                playCount: 1,
                matchedSets: activeSetLabel.map { [$0] } ?? [],
                accompaniedPR: isPR,
                artworkTintHex: tintHex,
                artworkData: snapshot.artworkData
            )
            session.tracks.append(track)
        }

        lastSampledTrackID = snapshot.trackID
        activeSession = session
    }

    func finishAndSave(
        workoutTitle: String? = nil,
        startDate: Date? = nil,
        endDate: Date = Date(),
        headphoneExposure: HeadphoneExposureSummary? = nil,
        overrideWorkoutID: String? = nil
    ) {
        stopPollingOnly()
        let effectiveStart = startDate ?? sessionStartedAt ?? endDate.addingTimeInterval(-1800)
        sessionStartedAt = nil
        guard var session = activeSession else { return }
        let targetID = (overrideWorkoutID?.isEmpty == false ? overrideWorkoutID! : session.workoutID)
        let targetTitle = (workoutTitle?.isEmpty == false ? workoutTitle! : session.workoutTitle)
        var mergedTracks = session.tracks
        var mergedExposure = headphoneExposure ?? session.headphoneExposure
        if targetID != session.workoutID,
           let existing = WorkoutMusicStore.shared.sessionsByWorkout[targetID] {
            var combined = existing.tracks
            for track in mergedTracks {
                if let idx = combined.firstIndex(where: { $0.trackID == track.trackID }) {
                    combined[idx].endedAt = max(combined[idx].endedAt, track.endedAt)
                    combined[idx].playCount += track.playCount
                    for label in track.matchedSets where !combined[idx].matchedSets.contains(label) {
                        combined[idx].matchedSets.append(label)
                    }
                    if track.accompaniedPR { combined[idx].accompaniedPR = true }
                    if combined[idx].artworkData == nil { combined[idx].artworkData = track.artworkData }
                } else {
                    combined.append(track)
                }
            }
            mergedTracks = combined
            if mergedExposure == nil {
                mergedExposure = existing.headphoneExposure
            }
        }
        session = WorkoutMusicSession(
            workoutID: targetID,
            workoutTitle: targetTitle,
            date: session.date,
            tracks: mergedTracks,
            headphoneExposure: mergedExposure
        )

        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if (!session.tracks.isEmpty || session.headphoneExposure != nil) && !DemoMode.active {
            WorkoutMusicStore.shared.save(session)
        }

        let snapshotSession = session
        activeSession = nil
        lastSampledTrackID = nil

        // 异步读取训练起止时间段内的耳机音频分贝并补写到本次音乐记录（不阻塞保存）
        if headphoneExposure == nil && !DemoMode.active && !isUnitTest && (!snapshotSession.tracks.isEmpty) {
            Task { @MainActor in
                if let exposure = await Health.shared.fetchHeadphoneExposure(start: effectiveStart, end: endDate) {
                    var updated = WorkoutMusicStore.shared.sessionsByWorkout[snapshotSession.workoutID] ?? snapshotSession
                    updated.headphoneExposure = exposure
                    WorkoutMusicStore.shared.save(updated)
                }
            }
        }
    }

    func stopPollingOnly() {
        pollTask?.cancel()
        pollTask = nil
    }

    private static func readSystemAppleMusic() -> AppleMusicNowPlayingSnapshot? {
        guard MusicAuthorization.currentStatus == .authorized else { return nil }
        let player = MPMusicPlayerController.systemMusicPlayer
        guard player.playbackState == .playing, let item = player.nowPlayingItem else { return nil }
        let title = item.title ?? ""
        guard !title.isEmpty else { return nil }
        let artist = item.artist ?? "Apple Music"
        let id = item.playbackStoreID.isEmpty ? "\(title)|\(artist)" : item.playbackStoreID
        let artData: Data? = item.artwork?.image(at: CGSize(width: 140, height: 140))?.jpegData(compressionQuality: 0.72)
        return AppleMusicNowPlayingSnapshot(trackID: id, title: title, artist: artist, artworkData: artData)
    }

    private static func fallbackTintHex(for key: String) -> UInt32 {
        let palette: [UInt32] = [0xD63BA8, 0xF97316, 0x0EA5E9, 0x6366F1, 0x22C55E, 0xEAB308]
        let hash = abs(key.hashValue)
        return palette[hash % palette.count]
    }
}

// MARK: - 存成 Apple Music 歌单（MusicKit）

enum AppleMusicPlaylistError: LocalizedError {
    case permissionDenied
    case noMatchingSongs
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return AppLang.isChinese ? "请在系统设置中允许 X Training 访问 Apple Music 媒体资料库。" : "Please allow X Training to access Apple Music in Settings."
        case .noMatchingSongs:
            return AppLang.isChinese ? "未能在 Apple Music 曲库中匹配到本次歌曲。" : "No matching tracks found in Apple Music catalog."
        case .saveFailed(let msg):
            return AppLang.isChinese ? "创建歌单失败：\(msg)" : "Couldn't create playlist: \(msg)"
        }
    }
}

enum AppleMusicPlaylistSaver {
    static func save(session: WorkoutMusicSession) async throws -> String {
        let status = await MusicAuthorization.request()
        guard status == .authorized else {
            throw AppleMusicPlaylistError.permissionDenied
        }

        var matchedSongs: [Song] = []
        for track in session.tracks {
            let term = track.artist.isEmpty ? track.title : "\(track.title) \(track.artist)"
            var req = MusicCatalogSearchRequest(term: term, types: [Song.self])
            req.limit = 1
            if let resp = try? await req.response(), let song = resp.songs.first {
                matchedSongs.append(song)
            }
        }

        guard !matchedSongs.isEmpty else {
            throw AppleMusicPlaylistError.noMatchingSongs
        }

        let name = AppLang.isChinese
            ? "X Training · \(session.workoutTitle) (\(Day.shortDate(session.date)))"
            : "X Training · \(session.workoutTitle) (\(Day.shortDate(session.date)))"
        do {
            _ = try await MusicLibrary.shared.createPlaylist(
                name: name,
                description: AppLang.isChinese ? "由 X Training 训练记录自动生成" : "Created from X Training workout",
                items: matchedSongs
            )
            return name
        } catch {
            throw AppleMusicPlaylistError.saveFailed(error.localizedDescription)
        }
    }
}
