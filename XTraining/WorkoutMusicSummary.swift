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
    var artworkTintHex: UInt = 0xD83B8A
    var artworkData: Data? = nil

    var durationMinutes: Int {
        max(1, Int((endedAt.timeIntervalSince(startedAt) / 60.0).rounded()))
    }
}

struct WorkoutMusicSession: Identifiable, Codable, Equatable {
    var id: String { workoutID }
    let workoutID: String
    let workoutTitle: String
    let date: String
    var tracks: [WorkoutTrackPlay]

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
    static func averageHex(from imageData: Data?) -> UInt? {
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
        let r = UInt(rSum / count)
        let g = UInt(gSum / count)
        let b = UInt(bSum / count)
        return (r << 16) | (g << 8) | b
    }
}

@MainActor
final class WorkoutMusicStore: ObservableObject {
    static let shared = WorkoutMusicStore()
    static let storageKey = "xt.workoutMusic.v1"

    @Published private(set) var sessionsByWorkout: [String: WorkoutMusicSession] = [:]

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
        return sessionsByWorkout.values
            .filter { !$0.tracks.isEmpty }
            .sorted { $0.date > $1.date }
            .first
    }

    func save(_ session: WorkoutMusicSession) {
        sessionsByWorkout[session.workoutID] = session
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([String: WorkoutMusicSession].self, from: data) else { return }
        sessionsByWorkout = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(sessionsByWorkout) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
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
            ]
        )
    }
}

// MARK: - 专辑封面视图（有真实封面用封面，无则用专辑主色圆角渐变块）

struct TrackArtworkView: View {
    let artworkData: Data?
    let tintHex: UInt
    var size: CGFloat = 48
    var radius: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let data = artworkData, let ui = UIImage(data: data) {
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
        let hex = DominantColorExtractor.averageHex(from: fav?.artworkData) ?? fav?.artworkTintHex ?? 0xD63BA8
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

// MARK: - 本次音乐详情页（PR3 入口，PR6 补齐完整 Apple Music 歌单保存）

struct WorkoutMusicDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let session: WorkoutMusicSession

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let fav = session.favoriteTrack {
                        let hex = DominantColorExtractor.averageHex(from: fav.artworkData) ?? fav.artworkTintHex
                        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                        VStack(alignment: .leading, spacing: 14) {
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
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppLang.isChinese ? "\(fav.playCount) 遍" : "\(fav.playCount)×")
                                        .font(.system(size: 18, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                    Text(AppLang.isChinese ? "循环次数" : "Loops")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppLang.isChinese ? "\(fav.durationMinutes) 分钟" : "\(fav.durationMinutes) min")
                                        .font(.system(size: 18, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                    Text(AppLang.isChinese ? "播放时长" : "Duration")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                if let firstSet = fav.matchedSets.first {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(firstSet)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(AppLang.isChinese ? "陪你练的组" : "Matched Sets")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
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
                                        colors: [Color(hex: hex).opacity(0.32), .clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            }
                        }
                    }

                    Text(AppLang.isChinese ? "本次音乐 · \(session.tracks.count) 首" : "Session Tracks · \(session.tracks.count)")
                        .font(.system(size: 18, weight: .bold))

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
                .padding(16)
            }
            .background(PageBackground())
            .navigationTitle(session.workoutTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }
}
