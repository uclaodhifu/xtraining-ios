import MusicKit
import SwiftUI

// MARK: - 训练音乐 · 我的 Apple Music 歌单（music-playlists.png）
// 连上 Apple Music 账号后直接看到自己的歌单，点一下就开始放；训练里存的歌单也在这里（排在后面）

struct MusicPlaylistsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var music = TrainingMusicPlayer.shared
    @State private var showAll = false
    @State private var searching = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var filtered: [TrainingPlaylist] {
        TrainingPlaylistCatalog.filtered(music.playlists, query: query)
    }

    var body: some View {
        ZStack(alignment: .top) {
            PageBackground(showGlow: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    topBar
                    Text(String(localized: "Training Music"))
                        .font(.system(size: 34, weight: .bold))
                        .padding(.top, 4)
                    if searching { searchField }
                    connectionCard
                    if let np = music.nowPlaying { nowPlayingCard(np) }
                    playlistsSection
                        .padding(.top, 8)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullSwipeBack()
        .task {
            await music.requestAccess()
        }
    }

    // MARK: 顶部返回 / 搜索

    private var topBar: some View {
        HStack {
            GlassCircleButton(systemName: "chevron.left", size: 44) { dismiss() }
                .accessibilityLabel(String(localized: "Go Back"))
            Spacer()
            GlassCircleButton(systemName: searching ? "xmark" : "magnifyingglass", size: 44) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                    searching.toggle()
                    if !searching { query = "" }
                }
                searchFocused = searching
            }
            .accessibilityIdentifier("musicPlaylistsSearch")
        }
        .padding(.top, 8)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(String(localized: "Search playlists"), text: $query)
                .font(.system(size: 17))
                .focused($searchFocused)
                .submitLabel(.search)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassSurface(in: Capsule())
    }

    // MARK: Apple Music 连接状态

    private var connectionCard: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xFF5C7A), Color(hex: 0xF5213D)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 48, height: 48)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Music")
                        .font(.system(size: 17, weight: .semibold))
                    Text(connectionSubtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                connectionTrailing
            }
        }
    }

    private var connectionSubtitle: String {
        switch music.authStatus {
        case .authorized:
            return String(localized: "Connected to your account · \(music.playlists.count) playlists")
        case .denied, .restricted:
            return String(localized: "Access is off. Turn it on in Settings.")
        default:
            return String(localized: "Allow access to see your playlists")
        }
    }

    @ViewBuilder
    private var connectionTrailing: some View {
        switch music.authStatus {
        case .authorized:
            HStack(spacing: 5) {
                Circle().fill(Color(.systemGreen)).frame(width: 8, height: 8)
                Text(String(localized: "Connected"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(.systemGreen))
            }
        case .denied, .restricted:
            Button(String(localized: "Open Settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
        default:
            Button(String(localized: "Connect")) {
                Task { await music.requestAccess() }
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
    }

    // MARK: 正在播放

    private func nowPlayingCard(_ np: TrainingNowPlaying) -> some View {
        let tint = Color(hex: np.tintHex)
        return GlassCard(cornerRadius: 28, padding: 16,
                         surfaceFill: scheme == .dark
                            ? Color(hex: 0x1C1C1E).mix(tint, 0.16)
                            : Color.white.mix(tint, 0.12)) {
            HStack(spacing: 12) {
                cover(image: np.artwork, tintHex: np.tintHex, size: 56, radius: 12, isXTraining: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(np.title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                    Text(nowPlayingSubtitle(np))
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button { music.togglePlay() } label: {
                    Image(systemName: np.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        .frame(width: 48, height: 48)
                        .background(scheme == .dark ? Color.white : Color.black, in: Circle())
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("musicNowPlayingToggle")
                Button { music.skip(1) } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 48)
                }
                .buttonStyle(PressScale())
            }
        }
    }

    private func nowPlayingSubtitle(_ np: TrainingNowPlaying) -> String {
        let source = music.currentPlaylistName ?? np.artist
        return np.isPlaying
            ? String(localized: "Now Playing · \(source)")
            : String(localized: "Paused · \(source)")
    }

    // MARK: 我的歌单

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow(
                title: String(localized: "My Playlists"),
                actionTitle: filtered.count > TrainingPlaylistCatalog.previewLimit
                    ? (showAll ? String(localized: "Show Less") : String(localized: "All"))
                    : nil,
                action: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showAll.toggle() }
                }
            )
            let visible = TrainingPlaylistCatalog.visible(filtered, showAll: showAll || !query.isEmpty)
            if music.authStatus == .authorized && music.loaded && visible.isEmpty {
                Text(query.isEmpty
                     ? String(localized: "No playlists in Apple Music yet")
                     : String(localized: "No matching playlists"))
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
                          alignment: .leading, spacing: 20) {
                    ForEach(visible) { pl in
                        playlistTile(pl)
                    }
                }
            }
        }
    }

    private func playlistTile(_ pl: TrainingPlaylist) -> some View {
        Button { music.play(pl) } label: {
            VStack(alignment: .leading, spacing: 4) {
                cover(image: music.artworks[pl.id], tintHex: pl.tintHex, size: nil, radius: 20, isXTraining: pl.isXTraining)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.9), in: Circle())
                            .padding(12)
                    }
                    .padding(.bottom, 6)
                Text(pl.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(TrainingPlaylistCatalog.subtitle(trackCount: pl.trackCount, duration: pl.durationSeconds))
                    .font(.system(size: 15))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("musicPlaylist_\(pl.id)")
    }

    @ViewBuilder
    private func cover(image: UIImage?, tintHex: UInt32, size: CGFloat?, radius: CGFloat, isXTraining: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let image {
                Color.clear.overlay(
                    Image(uiImage: image).resizable().scaledToFill()
                )
            } else if isXTraining {
                // 训练里存的歌单：深色底 + X TRAINING 字标
                LinearGradient(colors: [Color(hex: 0x2A0F1C), Color(hex: 0x120A1F)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(alignment: .topLeading) {
                        Text("X TRAINING")
                            .font(.system(size: 15, weight: .heavy))
                            .tracking(1)
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(14)
                    }
            } else {
                let base = Color(hex: tintHex)
                LinearGradient(colors: [base, base.mix(Color(hex: 0x9B3BF2), 0.55)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}

private extension Color {
    /// 两色按比例混合（只用于卡片淡淡的专辑色底）
    func mix(_ other: Color, _ amount: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = CGFloat(min(1, max(0, amount)))
        return Color(red: Double(r1 + (r2 - r1) * t), green: Double(g1 + (g2 - g1) * t), blue: Double(b1 + (b2 - b1) * t))
    }
}
