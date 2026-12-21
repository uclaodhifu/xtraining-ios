import MediaPlayer
import SwiftUI
import UIKit

// MARK: - 共用：X Training 训练歌单封面（黑底品牌渐变 X + 左下角部位与日期）

struct XTrainingPlaylistArtwork: View {
    let title: String
    let dateText: String
    var size: CGFloat = 140
    var cornerRadius: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            Color(hex: 0x111114)

            // 品牌斜切 X 光影（低饱和度环境光 + 利落 X 字形）
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Theme.accent.opacity(0.48), Color(hex: 0xFF7A1A).opacity(0.22), .clear],
                                center: .center,
                                startRadius: 4,
                                endRadius: w * 0.72
                            )
                        )
                        .frame(width: w * 1.15, height: h * 1.15)
                        .offset(x: w * 0.18, y: -h * 0.16)

                    Text("X")
                        .font(.system(size: w * 0.78, weight: .black, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: 0xFF8A2B), Theme.accent, Color(hex: 0x9B3BF2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .opacity(0.86)
                        .offset(x: w * 0.24, y: -h * 0.12)
                }
            }
            .clipped()

            // 底部暗角保护文字对比度
            LinearGradient(
                colors: [.clear, Color.black.opacity(0.72)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: max(13, size * 0.105), weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("X TRAINING · \(dateText)")
                    .font(.system(size: max(10, size * 0.068), weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
            }
            .padding(max(10, size * 0.085))
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}

// MARK: - 共用：Apple Music 歌单页顶部渐变背景（约 60% 处过渡到系统背景色）

struct AppleMusicHeaderGradient: View {
    @Environment(\.colorScheme) private var scheme
    let tintHex: UInt32
    var height: CGFloat = 460

    var body: some View {
        let base = Color(hex: tintHex)
        let pageBg = scheme == .dark ? Color.black : Color(hex: 0xF4F3F7)
        LinearGradient(
            stops: [
                .init(color: base.opacity(scheme == .dark ? 0.56 : 0.34), location: 0.0),
                .init(color: base.opacity(scheme == .dark ? 0.28 : 0.14), location: 0.38),
                .init(color: pageBg.opacity(0.92), location: 0.62),
                .init(color: pageBg, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .ignoresSafeArea(edges: .top)
    }
}

// MARK: - 共用：Apple Music 歌单页「▶ 播放」「⤨ 随机播放」双胶囊按钮

struct AppleMusicPlaylistActionButtons: View {
    @Environment(\.colorScheme) private var scheme
    let onPlay: () -> Void
    let onShuffle: () -> Void

    private var isZh: Bool { AppLang.isChinese }
    private var pillFill: Color {
        scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06)
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Haptic.tap()
                onPlay()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text(isZh ? "播放" : "Play")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(pillFill, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("musicPlaylistPlayButton")

            Button {
                Haptic.tap()
                onShuffle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 14, weight: .bold))
                    Text(isZh ? "随机播放" : "Shuffle")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(pillFill, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("musicPlaylistShuffleButton")
        }
    }
}

// MARK: - 共用：正在播放的三柱波形小指示器

struct AppleMusicPlayingIndicator: View {
    let isPlaying: Bool

    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.accent)
            .symbolEffect(.variableColor.iterative, isActive: isPlaying && !Motion.calm)
    }
}

// MARK: - 共用：页面底部玻璃胶囊迷你播放条（训练音乐页 / 歌单详情页 / 训练音乐记录页共用，没播时隐藏）

struct MusicMiniPlayerBar: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var music = TrainingMusicPlayer.shared

    var body: some View {
        if let np = music.nowPlaying {
            HStack(spacing: 12) {
                Group {
                    if let img = np.artwork {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        let base = Color(hex: np.tintHex)
                        LinearGradient(
                            colors: [base, base.opacity(0.68)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay(
                            Image(systemName: "music.note")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                        )
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(np.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(np.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    Button {
                        Haptic.tap()
                        music.skip(-1)
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 40)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(AppLang.isChinese ? "上一首" : "Previous Track")

                    Button {
                        Haptic.tap()
                        music.togglePlay()
                    } label: {
                        Image(systemName: np.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 40)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("musicMiniPlayerToggle")

                    Button {
                        Haptic.tap()
                        music.skip(1)
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 40)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(AppLang.isChinese ? "下一首" : "Next Track")
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(height: 56)
            .glassSurface(in: Capsule())
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.42 : 0.10), radius: 16, y: 6)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("musicMiniPlayerBar")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - PR-3：歌单详情页（Apple Music 歌单页样式）

struct MusicPlaylistDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var music = TrainingMusicPlayer.shared
    let playlist: TrainingPlaylist

    @State private var tracks: [TrainingPlaylistTrack] = []
    @State private var headerTintHex: UInt32

    private var isZh: Bool { AppLang.isChinese }

    init(playlist: TrainingPlaylist) {
        self.playlist = playlist
        _headerTintHex = State(initialValue: playlist.tintHex)
    }

    var body: some View {
        ZStack(alignment: .top) {
            PageBackground(showGlow: false)
            AppleMusicHeaderGradient(tintHex: headerTintHex)

            ScrollView {
                VStack(spacing: 0) {
                    topNavBar
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    heroSection
                        .padding(.horizontal, 16)
                        .padding(.top, 12)

                    AppleMusicPlaylistActionButtons(
                        onPlay: { music.play(playlist, startAt: 0, shuffled: false) },
                        onShuffle: { music.playShuffled(playlist) }
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 20)

                    trackListSection
                        .padding(.top, 24)
                        .padding(.bottom, 32)
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom) {
            MusicMiniPlayerBar()
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .fullSwipeBack()
        .task {
            loadTracks()
        }
    }

    private var topNavBar: some View {
        HStack {
            GlassCircleButton(systemName: "chevron.left", size: 40) { dismiss() }
                .accessibilityLabel(String(localized: "Go Back"))
            Spacer()
            Menu {
                Button {
                    if let url = URL(string: "music://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label(isZh ? "在 Apple Music 中打开" : "Open in Apple Music", systemImage: "music.note")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .glassSurface(in: Circle())
            }
            .accessibilityLabel(isZh ? "更多" : "More")
        }
    }

    private var heroSection: some View {
        VStack(spacing: 12) {
            coverView
                .frame(width: 190, height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.black.opacity(scheme == .dark ? 0.50 : 0.22), radius: 22, y: 12)

            VStack(spacing: 4) {
                Text(playlist.name)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(playlist.isXTraining
                     ? (isZh ? "X Training 歌单" : "X Training Playlist")
                     : (isZh ? "我的歌单" : "My Playlist"))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.accent)

                Text(TrainingPlaylistCatalog.subtitle(trackCount: max(playlist.trackCount, tracks.count), duration: playlist.durationSeconds))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var coverView: some View {
        if let image = music.artworks[playlist.id] {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else if playlist.isXTraining {
            XTrainingPlaylistArtwork(title: playlist.name, dateText: "PLAYLIST", size: 190, cornerRadius: 12)
        } else {
            let base = Color(hex: playlist.tintHex)
            LinearGradient(
                colors: [base, base.opacity(0.75), Color(hex: 0x9B3BF2)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(
                Image(systemName: "music.note.list")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            )
        }
    }

    private var trackListSection: some View {
        VStack(spacing: 0) {
            if tracks.isEmpty {
                Text(isZh ? "歌单里还没有歌曲" : "No songs in this playlist")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 32)
            } else {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                    let isCurrent = isTrackPlaying(track)
                    Button {
                        music.play(playlist, startAt: idx, shuffled: false)
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(artworkData: track.artworkData, tintHex: track.tintHex, size: 46, radius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    if isCurrent {
                                        AppleMusicPlayingIndicator(isPlaying: music.nowPlaying?.isPlaying == true)
                                    }
                                    Text(track.title)
                                        .font(.system(size: 16, weight: isCurrent ? .semibold : .regular))
                                        .foregroundStyle(isCurrent ? Theme.accent : .primary)
                                        .lineLimit(1)
                                }
                                Text(track.artist)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Menu {
                                Button {
                                    music.play(playlist, startAt: idx, shuffled: false)
                                } label: {
                                    Label(isZh ? "从这首播放" : "Play from Here", systemImage: "play.fill")
                                }
                                Button {
                                    if let url = URL(string: "music://") {
                                        UIApplication.shared.open(url)
                                    }
                                } label: {
                                    Label(isZh ? "在 Apple Music 中打开" : "Open in Apple Music", systemImage: "music.note")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 32, height: 40)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < tracks.count - 1 {
                        Rectangle()
                            .fill(Color.primary.opacity(scheme == .dark ? 0.12 : 0.08))
                            .frame(height: 0.5)
                            .padding(.leading, 74)
                            .padding(.trailing, 16)
                    }
                }
            }
        }
    }

    private func isTrackPlaying(_ track: TrainingPlaylistTrack) -> Bool {
        guard let np = music.nowPlaying else { return false }
        if !track.id.isEmpty && np.trackID == track.id { return true }
        return np.title.caseInsensitiveCompare(track.title) == .orderedSame
            && np.artist.caseInsensitiveCompare(track.artist) == .orderedSame
    }

    private func loadTracks() {
        tracks = music.displayTracks(of: playlist)
        if let coverData = music.artworks[playlist.id]?.jpegData(compressionQuality: 0.5),
           let avg = DominantColorExtractor.averageHex(from: coverData) {
            headerTintHex = avg
        } else if let firstHex = tracks.first?.tintHex {
            headerTintHex = firstHex
        }
    }
}
