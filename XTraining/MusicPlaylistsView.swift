import MusicKit
import SwiftUI

// MARK: - 训练音乐整页（首页「最爱听」&「我」页入口：正在播放大卡 + 训练歌单横排 + 我的歌单网格 + 底部迷你播放条）

struct MusicPlaylistsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var music = TrainingMusicPlayer.shared
    @ObservedObject private var workoutMusicStore = WorkoutMusicStore.shared
    @State private var showAllPlaylists = false
    @State private var showAllWorkoutSessions = false
    @State private var searching = false
    @State private var query = ""
    @State private var isVisible = false
    @State private var selectedPlaylist: TrainingPlaylist? = nil
    @State private var selectedWorkoutSession: WorkoutMusicSession? = nil
    @FocusState private var searchFocused: Bool

    private var isZh: Bool { AppLang.isChinese }

    private var filteredPlaylists: [TrainingPlaylist] {
        TrainingPlaylistCatalog.filtered(music.playlists, query: query)
    }

    private var filteredWorkoutSessions: [WorkoutMusicSession] {
        let all = workoutMusicStore.sortedSessions
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.workoutTitle.localizedCaseInsensitiveContains(q) || $0.date.localizedCaseInsensitiveContains(q) }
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
                    if let np = music.nowPlaying {
                        nowPlayingCard(np)
                    }
                    if !filteredWorkoutSessions.isEmpty {
                        workoutSessionsSection
                            .padding(.top, 8)
                    }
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
        .safeAreaInset(edge: .bottom) {
            MusicMiniPlayerBar()
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .fullSwipeBack()
        .navigationDestination(item: $selectedPlaylist) { pl in
            MusicPlaylistDetailView(playlist: pl)
        }
        .sheet(item: $selectedWorkoutSession) { session in
            WorkoutMusicDetailSheet(session: session)
        }
        .sheet(isPresented: $showAllWorkoutSessions) {
            allWorkoutSessionsSheet
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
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

    // MARK: 正在播放大卡（封面 64pt + 进度条每秒刷新 + 上一首/暂停播放/下一首）

    private func nowPlayingCard(_ np: TrainingNowPlaying) -> some View {
        let tint = Color(hex: np.tintHex)
        return GlassCard(
            cornerRadius: 28,
            padding: 16,
            surfaceFill: scheme == .dark
                ? Color(hex: 0x1C1C1E).mix(tint, 0.16)
                : Color.white.mix(tint, 0.10)
        ) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    cover(image: np.artwork, tintHex: np.tintHex, size: 64, radius: 14, isXTraining: false)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(nowPlayingBadge(np))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                        Text(np.title)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(np.artist)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 进度条：只在页面可见且播放中时跑每秒 timer，不可见或暂停时零开销
                if isVisible && np.isPlaying {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        nowPlayingProgressBar(
                            elapsed: music.livePlaybackElapsed(at: ctx.date),
                            duration: max(0, np.duration)
                        )
                    }
                } else {
                    nowPlayingProgressBar(
                        elapsed: music.livePlaybackElapsed(at: np.sampledAt),
                        duration: max(0, np.duration)
                    )
                }

                // 居中三键控制：上一首 / 暂停播放 / 下一首
                HStack(spacing: 28) {
                    Button {
                        Haptic.tap()
                        music.skip(-1)
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(isZh ? "上一首" : "Previous Track")

                    Button {
                        Haptic.tap()
                        music.togglePlay()
                    } label: {
                        Image(systemName: np.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                            .frame(width: 52, height: 52)
                            .background(scheme == .dark ? Color.white : Color.black, in: Circle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("musicNowPlayingToggle")

                    Button {
                        Haptic.tap()
                        music.skip(1)
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(isZh ? "下一首" : "Next Track")
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func nowPlayingProgressBar(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        let fraction = duration > 0 ? min(1, max(0, elapsed / duration)) : 0
        let remaining = max(0, duration - elapsed)
        return VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(scheme == .dark ? 0.16 : 0.10))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(0, geo.size.width * fraction))
                }
            }
            .frame(height: 4)

            HStack {
                Text(TrainingMusicPlayer.formatTrackClock(elapsed))
                Spacer()
                Text("-\(TrainingMusicPlayer.formatTrackClock(remaining))")
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private func nowPlayingBadge(_ np: TrainingNowPlaying) -> String {
        if let pl = music.currentPlaylistName, !pl.isEmpty {
            if np.isPlaying {
                return isZh ? "正在播放 · 来自「\(pl)」" : "Now Playing · From \"\(pl)\""
            } else {
                return isZh ? "已暂停 · 来自「\(pl)」" : "Paused · From \"\(pl)\""
            }
        }
        return np.isPlaying ? (isZh ? "正在播放" : "Now Playing") : (isZh ? "已暂停" : "Paused")
    }

    // MARK: 训练歌单横排（每次训练自动记录的歌单，最新在前）

    private var workoutSessionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow(
                title: isZh ? "训练歌单" : "Workout Playlists",
                actionTitle: isZh ? "全部" : "All",
                action: {
                    Haptic.tap()
                    showAllWorkoutSessions = true
                }
            )
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(filteredWorkoutSessions.prefix(10)) { session in
                        Button {
                            Haptic.tap()
                            selectedWorkoutSession = session
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                XTrainingPlaylistArtwork(
                                    title: session.workoutTitle,
                                    dateText: Day.shortDate(session.date).replacingOccurrences(of: "/", with: "."),
                                    size: 140,
                                    cornerRadius: 16
                                )
                                Text(session.workoutTitle)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(workoutSessionMeta(session))
                                    .font(.system(size: 13))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 140, alignment: .leading)
                        }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("workoutMusicSession_\(session.workoutID)")
                    }
                }
            }
        }
    }

    private func workoutSessionMeta(_ session: WorkoutMusicSession) -> String {
        let countText = isZh ? "\(session.tracks.count) 首" : "\(session.tracks.count) songs"
        return "\(Day.label(session.date)) · \(countText)"
    }

    private var allWorkoutSessionsSheet: some View {
        NavigationStack {
            List(filteredWorkoutSessions) { session in
                Button {
                    showAllWorkoutSessions = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        selectedWorkoutSession = session
                    }
                } label: {
                    HStack(spacing: 12) {
                        XTrainingPlaylistArtwork(
                            title: session.workoutTitle,
                            dateText: Day.shortDate(session.date).replacingOccurrences(of: "/", with: "."),
                            size: 52,
                            cornerRadius: 10
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.workoutTitle)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(workoutSessionMeta(session))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .navigationTitle(isZh ? "全部训练歌单" : "All Workout Playlists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isZh ? "完成" : "Done") { showAllWorkoutSessions = false }
                }
            }
        }
    }

    // MARK: 我的歌单（点封面进歌单详情，点右下 ▶ 直接播放整张歌单）

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow(
                title: String(localized: "My Playlists"),
                actionTitle: filteredPlaylists.count > TrainingPlaylistCatalog.previewLimit
                    ? (showAllPlaylists ? String(localized: "Show Less") : String(localized: "All"))
                    : nil,
                action: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showAllPlaylists.toggle() }
                }
            )
            let visible = TrainingPlaylistCatalog.visible(filteredPlaylists, showAll: showAllPlaylists || !query.isEmpty)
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
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                Button {
                    Haptic.tap()
                    selectedPlaylist = pl
                } label: {
                    cover(image: music.artworks[pl.id], tintHex: pl.tintHex, size: nil, radius: 20, isXTraining: pl.isXTraining)
                        .aspectRatio(1, contentMode: .fit)
                }
                .buttonStyle(PressScale())

                Button {
                    music.play(pl)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.92), in: Circle())
                        .shadow(color: Color.black.opacity(0.18), radius: 6, y: 2)
                }
                .buttonStyle(PressScale())
                .padding(12)
                .accessibilityIdentifier("musicPlaylistPlay_\(pl.id)")
                .accessibilityLabel(isZh ? "播放 \(pl.name)" : "Play \(pl.name)")
            }
            .padding(.bottom, 6)

            Button {
                Haptic.tap()
                selectedPlaylist = pl
            } label: {
                VStack(alignment: .leading, spacing: 4) {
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
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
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
