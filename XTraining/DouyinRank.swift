import SwiftUI

// MARK: 抖音热门博主视频排行（榜单名称、数量、内容、封面均由 douyin-rank.json 配置，免发版更新）

struct DouyinBoardConfig: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var subtitle: String?
    var showTrend: Bool?
    var includeAll: Bool?

    static func defaults(weekLabel: String = "") -> [DouyinBoardConfig] {
        [
            DouyinBoardConfig(
                id: "weekly",
                title: "周榜",
                subtitle: weekLabel.isEmpty ? "本周健身热门视频" : "\(weekLabel) · 健身热门",
                showTrend: true,
                includeAll: false
            ),
            DouyinBoardConfig(
                id: "all",
                title: "总榜",
                subtitle: "历史高赞高藏总榜",
                showTrend: false,
                includeAll: true
            ),
        ]
    }
}

struct DouyinVideo: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var creator: String
    var creatorTag: String?
    var category: String
    var boards: [String]?   // 归属哪些自定义榜单 id；未填时按 weekly 兼容
    var weekly: Bool?
    var url: String?
    var videoId: String?    // 抖音视频数字 ID（可直达抖音 App 视频播放页）
    var cover: String?      // 可选封面图 URL（没填时自动显示分类渐变封面卡）
    var creatorAvatar: String? // 可选博主头像 URL（缓存到 events.linshan.cloud/avatars/）
    var creatorLink: String?
    var likes: Int
    var collects: Int
    var comments: Int
    var hot: Int
    var trend: Int?         // 名次变化：>0 上升，<0 下降，0 持平
    var isNew: Bool?        // 新上榜
    var published: String?
    var duration: String?

    func belongs(to board: DouyinBoardConfig) -> Bool {
        if board.includeAll == true { return true }
        if let bs = boards { return bs.contains(board.id) }
        if board.id == "weekly" { return weekly ?? true }
        return board.id == "all"
    }
}

struct DouyinRankPayload: Codable {
    var updated: String?
    var weekLabel: String?
    var boards: [DouyinBoardConfig]?
    var items: [DouyinVideo]
}

enum DouyinSort: String, CaseIterable, Identifiable {
    case hot, likes, collects
    var id: String { rawValue }
    var title: String {
        switch self {
        case .hot: return "热度"
        case .likes: return "点赞"
        case .collects: return "收藏"
        }
    }
    var icon: String {
        switch self {
        case .hot: return "flame.fill"
        case .likes: return "heart.fill"
        case .collects: return "star.fill"
        }
    }
}

enum DouyinRankLogic {
    static func resolvedBoards(from payload: DouyinRankPayload) -> [DouyinBoardConfig] {
        if let bs = payload.boards, !bs.isEmpty { return bs }
        return DouyinBoardConfig.defaults(weekLabel: payload.weekLabel ?? "")
    }

    static func ranked(items: [DouyinVideo], board: DouyinBoardConfig, sort: DouyinSort, category: String? = nil) -> [DouyinVideo] {
        let filtered = items.filter { v in
            v.belongs(to: board) && (category == nil || v.category == category)
        }
        return filtered.sorted { a, b in
            let va = metric(a, sort), vb = metric(b, sort)
            if va != vb { return va > vb }
            if a.hot != b.hot { return a.hot > b.hot }
            return a.likes > b.likes
        }
    }

    static func metric(_ v: DouyinVideo, _ sort: DouyinSort) -> Int {
        switch sort {
        case .hot: return v.hot
        case .likes: return v.likes
        case .collects: return v.collects
        }
    }

    static func categories(in items: [DouyinVideo], board: DouyinBoardConfig) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for v in items where v.belongs(to: board) {
            if !v.category.isEmpty, seen.insert(v.category).inserted {
                out.append(v.category)
            }
        }
        return out
    }

    static func formatCount(_ n: Int) -> String {
        if n >= 100_000_000 {
            let v = Double(n) / 100_000_000.0
            let s = String(format: "%.1f", v)
            return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + "亿"
        }
        if n >= 10_000 {
            let v = Double(n) / 10_000.0
            let s = String(format: "%.1f", v)
            return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + "万"
        }
        return "\(n)"
    }
}

// MARK: 多线路国内直连（优先国内可用 CDN 镜像，自动记住最快线路并同步用于封面图）

enum EventsCDN {
    static let bases: [String] = [
        "https://events.linshan.cloud",
        "https://fastly.jsdelivr.net/gh/uclaodhifu/xtraining-events@main/public",
        "https://testingcf.jsdelivr.net/gh/uclaodhifu/xtraining-events@main/public",
        "https://cdn.jsdelivr.net/gh/uclaodhifu/xtraining-events@main/public",
        "https://xtraining-events.vercel.app",
    ]
    static var activeBase: String = bases[0]

    static func fetch(_ path: String) async -> Data? {
        let p = path.hasPrefix("/") ? path : "/\(path)"
        let ordered = [activeBase] + bases.filter { $0 != activeBase }
        for base in ordered {
            guard let u = URL(string: base + p) else { continue }
            var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty {
                activeBase = base
                return data
            }
        }
        return nil
    }

    static func rewriteCoverURL(_ raw: String?) -> URL? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), s.hasPrefix("http") else { return nil }
        for prefix in ["https://xtraining-events.vercel.app", "https://events.linshan.cloud"] {
            if let r = s.range(of: prefix) {
                return URL(string: activeBase + s[r.upperBound...])
            }
        }
        return URL(string: s)
    }
}

// MARK: 联网拉取与本地缓存（数据源：xtraining-events）

final class DouyinRankFeed: ObservableObject {
    static let shared = DouyinRankFeed()
    private static let cacheKey = "xt.douyinRankCache"

    @Published private(set) var boards: [DouyinBoardConfig] = DouyinBoardConfig.defaults()
    @Published private(set) var items: [DouyinVideo] = []
    @Published private(set) var updated: String = ""
    @Published private(set) var weekLabel: String = ""

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.cacheKey),
           let p = try? JSONDecoder().decode(DouyinRankPayload.self, from: d), !p.items.isEmpty {
            apply(p)
        } else if let p = try? JSONDecoder().decode(DouyinRankPayload.self, from: Data(defaultDouyinRankJSON.utf8)) {
            apply(p)
        }
    }

    private func apply(_ p: DouyinRankPayload) {
        boards = DouyinRankLogic.resolvedBoards(from: p)
        items = p.items
        updated = p.updated ?? ""
        weekLabel = p.weekLabel ?? ""
    }

    func refresh() async {
        guard FeatureFlags.hotTab else { return }
        guard let data = await EventsCDN.fetch("/douyin-rank.json"),
              let p = try? JSONDecoder().decode(DouyinRankPayload.self, from: data), !p.items.isEmpty else { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
        await MainActor.run {
            self.apply(p)
        }
    }
}

// MARK: 抖音视频直达解析（优先用 snssdk1128://aweme/detail/<id> 直接进视频播放页）

enum DouyinLinkResolver {
    static func extractVideoID(from urlString: String) -> String? {
        let patterns = [
            #"/(?:video|note|share/video)/(\d{15,22})"#,
            #"[?&](?:modal_id|item_ids|aweme_id)=(\d{15,22})"#
        ]
        for p in patterns {
            if let r = try? NSRegularExpression(pattern: p),
               let m = r.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
               let g = Range(m.range(at: 1), in: urlString) {
                return String(urlString[g])
            }
        }
        return nil
    }

    // 跟随 v.douyin.com 短链重定向拿到真实 URL 里的视频 ID（只读 Location，不下载网页）
    static func resolveVideoID(from rawURL: String) async -> String? {
        if let id = extractVideoID(from: rawURL) { return id }
        guard let url = URL(string: rawURL), rawURL.contains("douyin.com") else { return nil }
        final class RedirectCatcher: NSObject, URLSessionTaskDelegate {
            var foundID: String?
            func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
                if let next = request.url?.absoluteString, let id = DouyinLinkResolver.extractVideoID(from: next) {
                    foundID = id
                    completionHandler(nil)
                    return
                }
                completionHandler(request)
            }
        }
        let catcher = RedirectCatcher()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.5
        config.timeoutIntervalForResource = 2.5
        let session = URLSession(configuration: config, delegate: catcher, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        if let (_, resp) = try? await session.data(for: req),
           let finalStr = resp.url?.absoluteString,
           let id = extractVideoID(from: finalStr) {
            return id
        }
        return catcher.foundID
    }
}

@MainActor
private func openDouyinVideo(_ v: DouyinVideo, _ openURL: OpenURLAction) async {
    let rawURL = v.url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var vid = v.videoId?.trimmingCharacters(in: .whitespacesAndNewlines)
    if (vid == nil || vid!.isEmpty), rawURL.hasPrefix("http") {
        vid = await DouyinLinkResolver.resolveVideoID(from: rawURL)
    }
    if let vid, !vid.isEmpty {
        if let app = URL(string: "snssdk1128://aweme/detail/\(vid)"), UIApplication.shared.canOpenURL(app) {
            openURL(app)
            return
        }
        if let web = URL(string: "https://www.douyin.com/video/\(vid)") {
            openURL(web)
            return
        }
    }
    if rawURL.hasPrefix("http"), let u = URL(string: rawURL) {
        openURL(u)
        return
    }
    let query = "\(v.creator) \(v.title)"
    let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    if let app = URL(string: "snssdk1128://search?keyword=\(q)"), UIApplication.shared.canOpenURL(app) {
        openURL(app)
    } else if let web = URL(string: "https://www.douyin.com/search/\(q)") {
        openURL(web)
    }
}

// MARK: 底部独立「热门」页面

struct DouyinRankPage: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CreatorStrip()
                DouyinRankView()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("热门视频")
        }
    }
}

// MARK: 榜单主视图

struct DouyinRankView: View {
    @ObservedObject private var feed = DouyinRankFeed.shared
    @ObservedObject private var cs = CreatorStore.shared
    @Environment(\.openURL) private var openURL

    @State private var boardID: String = "weekly"
    @State private var sort: DouyinSort = .hot
    @State private var category: String? = nil

    private var activeBoard: DouyinBoardConfig {
        feed.boards.first { $0.id == boardID } ?? feed.boards.first ?? DouyinBoardConfig.defaults()[0]
    }

    private var categories: [String] {
        DouyinRankLogic.categories(in: feed.items, board: activeBoard)
    }

    private var ranked: [DouyinVideo] {
        DouyinRankLogic.ranked(items: feed.items, board: activeBoard, sort: sort, category: category)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                headerControls
                if categories.count > 1 {
                    categoryBar
                }
                if ranked.isEmpty {
                    emptyView
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(ranked.enumerated()), id: \.element.id) { idx, video in
                            DouyinRankRow(
                                rank: idx + 1,
                                video: video,
                                showTrend: activeBoard.showTrend ?? false,
                                sort: sort,
                                isFollowed: cs.list.contains { $0.name == video.creator },
                                creatorAvatar: cs.list.first { $0.name == video.creator }?.avatar,
                                onPlay: {
                                    Haptic.tap()
                                    Task { await openDouyinVideo(video, openURL) }
                                },
                                onOpenCreator: {
                                    Haptic.tap()
                                    openCreator(video.creatorLink ?? video.creator, openURL)
                                },
                                onFollowCreator: {
                                    follow(video)
                                }
                            )
                        }
                    }
                }
                footerNote
                Color.clear.frame(height: 30)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await feed.refresh() }
        .task {
            if !feed.boards.contains(where: { $0.id == boardID }), let first = feed.boards.first {
                boardID = first.id
            }
            await feed.refresh()
        }
        .onChange(of: boardID) { _, _ in
            if let c = category, !categories.contains(c) { category = nil }
        }
    }

    private var headerControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 自定义榜单切换条（支持任意数量与名称）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(feed.boards) { b in
                        let on = activeBoard.id == b.id
                        Button {
                            Haptic.tap()
                            withAnimation(.snappy) { boardID = b.id }
                        } label: {
                            Text(b.title)
                                .font(.subheadline.bold())
                                .padding(.horizontal, 13)
                                .padding(.vertical, 6)
                                .foregroundStyle(on ? Brand.ink : .primary)
                                .background(
                                    Capsule().fill(on ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color.clear))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color(.tertiarySystemFill), in: Capsule())
            }

            HStack(spacing: 6) {
                Image(systemName: "flame.fill").font(.caption2).foregroundStyle(Brand.pink)
                Text(activeBoard.subtitle ?? activeBoard.title)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                // 排序：热度 / 点赞 / 收藏
                HStack(spacing: 4) {
                    ForEach(DouyinSort.allCases) { s in
                        let on = sort == s
                        Button {
                            Haptic.tap()
                            withAnimation(.snappy) { sort = s }
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: s.icon).font(.system(size: 9.5, weight: .bold))
                                Text(s.title).font(.caption2.bold())
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .foregroundStyle(on ? Brand.pink : .secondary)
                            .background(
                                Capsule().fill(on ? Brand.pink.opacity(0.14) : Color(.tertiarySystemFill))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                catChip(title: "全部", active: category == nil) {
                    withAnimation(.snappy) { category = nil }
                }
                ForEach(categories, id: \.self) { c in
                    catChip(title: c, active: category == c) {
                        withAnimation(.snappy) { category = category == c ? nil : c }
                    }
                }
            }
        }
    }

    private func catChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Text(title)
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(active ? Brand.ink : .secondary)
                .background(
                    Capsule().fill(active ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color(.tertiarySystemFill)))
                )
        }
        .buttonStyle(.plain)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 38)).foregroundStyle(Brand.gradient)
            Text("暂无上榜视频").font(.headline)
            Text("下拉刷新试试，或在 xtraining-events/data/douyin-rank.json 里更新榜单")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
    }

    @ViewBuilder
    private var footerNote: some View {
        if !feed.updated.isEmpty {
            Text("榜单更新于 \(feed.updated) · 共 \(ranked.count) 条 · 下拉刷新")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
    }

    private func follow(_ v: DouyinVideo) {
        guard !cs.list.contains(where: { $0.name == v.creator }) else { return }
        Haptic.success()
        let newCreator = Creator(name: v.creator, note: v.creatorTag ?? v.category, link: v.creatorLink ?? v.creator)
        withAnimation(.snappy) {
            cs.list.append(newCreator)
        }
        if let url = EventsCDN.rewriteCoverURL(v.creatorAvatar) {
            let cid = newCreator.id
            Task {
                if let (data, resp) = try? await URLSession.shared.data(from: url),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   UIImage(data: data) != nil {
                    await MainActor.run {
                        if let i = cs.list.firstIndex(where: { $0.id == cid }), cs.list[i].avatar == nil {
                            cs.list[i].avatar = data
                        }
                    }
                }
            }
        }
    }
}

// MARK: 单条排行卡片

private struct DouyinRankRow: View {
    let rank: Int
    let video: DouyinVideo
    let showTrend: Bool
    let sort: DouyinSort
    let isFollowed: Bool
    let creatorAvatar: Data?
    let onPlay: () -> Void
    let onOpenCreator: () -> Void
    let onFollowCreator: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            rankColumn
            DouyinCoverView(video: video)
            VStack(alignment: .leading, spacing: 6) {
                Text(video.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                creatorRow
                metricsRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(rank <= 3 ? rankColor.opacity(0.28) : Color.primary.opacity(0.06), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .contextMenu {
            Button("在抖音观看", systemImage: "play.rectangle.fill", action: onPlay)
            Button("打开博主主页", systemImage: "person.crop.circle", action: onOpenCreator)
            if !isFollowed {
                Button("关注 \(video.creator)", systemImage: "person.badge.plus", action: onFollowCreator)
            }
        }
    }

    private var rankColor: Color {
        switch rank {
        case 1: return Color(hex: 0xffb300)
        case 2: return Color(hex: 0x9aa4b2)
        case 3: return Color(hex: 0xd07a3e)
        default: return .secondary
        }
    }

    private var rankColumn: some View {
        VStack(spacing: 5) {
            ZStack {
                if rank <= 3 {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(rankColor.gradient)
                        .frame(width: 26, height: 26)
                    Text("\(rank)")
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                } else {
                    Text("\(rank)")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .monospacedDigit()
                }
            }
            if showTrend {
                trendBadge
            }
        }
        .frame(width: 28)
    }

    @ViewBuilder
    private var trendBadge: some View {
        if video.isNew == true {
            Text("NEW")
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Brand.pink, in: Capsule())
        } else if let t = video.trend {
            if t > 0 {
                HStack(spacing: 1) {
                    Image(systemName: "arrow.up").font(.system(size: 8, weight: .bold))
                    Text("\(t)").font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
                }
                .foregroundStyle(.green)
            } else if t < 0 {
                HStack(spacing: 1) {
                    Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold))
                    Text("\(-t)").font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
                }
                .foregroundStyle(.red)
            } else {
                Text("—")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var creatorRow: some View {
        HStack(spacing: 5) {
            Button(action: onOpenCreator) {
                HStack(spacing: 5) {
                    DouyinCreatorAvatar(name: video.creator, localData: creatorAvatar, remoteURL: video.creatorAvatar, size: 20)
                    Text(video.creator)
                        .font(.caption.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            Text(video.category)
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color(.tertiarySystemFill), in: Capsule())

            Spacer(minLength: 2)

            if !isFollowed {
                Button(action: onFollowCreator) {
                    Text("＋关注")
                        .font(.caption2.bold())
                        .foregroundStyle(Brand.pink)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Brand.pink.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var metricsRow: some View {
        HStack(spacing: 10) {
            metricItem(icon: "flame.fill", value: video.hot, active: sort == .hot)
            metricItem(icon: "heart.fill", value: video.likes, active: sort == .likes)
            metricItem(icon: "star.fill", value: video.collects, active: sort == .collects)
            metricItem(icon: "bubble.right.fill", value: video.comments, active: false)
            Spacer(minLength: 0)
        }
    }

    private func metricItem(icon: String, value: Int, active: Bool) -> some View {
        HStack(spacing: 2.5) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
            Text(DouyinRankLogic.formatCount(value))
                .font(.caption2.weight(active ? .bold : .medium))
                .monospacedDigit()
        }
        .foregroundStyle(active ? Brand.pink : .secondary)
    }
}

// MARK: 博主头像（优先本地头像 → 云端缓存头像 → 首字母渐变圆）

private struct DouyinCreatorAvatar: View {
    let name: String
    let localData: Data?
    let remoteURL: String?
    var size: CGFloat = 20

    var body: some View {
        if let d = localData, let ui = UIImage(data: d) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else if let url = EventsCDN.rewriteCoverURL(remoteURL) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    fallback
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            fallback
        }
    }

    private var fallback: some View {
        Text(String(name.prefix(1)))
            .font(.system(size: size * 0.52, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Brand.gradient, in: Circle())
    }
}

// MARK: 竖屏视频封面（有 cover URL 时加载图片，否则显示按分类配色的渐变封面卡）

private struct DouyinCoverView: View {
    let video: DouyinVideo

    private var palette: [Color] {
        switch video.category {
        case "增肌教学": return [Color(hex: 0xff6b35), Color(hex: 0xd62976)]
        case "减脂跟练": return [Color(hex: 0x00c6a7), Color(hex: 0x0a84ff)]
        case "健美备赛": return [Color(hex: 0x2c2c2e), Color(hex: 0xb8860b)]
        case "力量科普": return [Color(hex: 0x5e5ce6), Color(hex: 0x0a84ff)]
        default: return [Color(hex: 0x3a3a3c), Color(hex: 0x1c1c1e)]
        }
    }

    private var symbol: String {
        switch video.category {
        case "增肌教学": return "dumbbell.fill"
        case "减脂跟练": return "flame.fill"
        case "健美备赛": return "trophy.fill"
        case "力量科普": return "bolt.fill"
        default: return "figure.strengthtraining.traditional"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            if let url = EventsCDN.rewriteCoverURL(video.cover) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        fallbackPoster
                    }
                }
            } else {
                fallbackPoster
            }

            Image(systemName: "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(.ultraThinMaterial.opacity(0.85), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.7))

            if let d = video.duration, !d.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(d)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: Capsule())
                    }
                }
                .padding(4)
            }
        }
        .frame(width: 60, height: 80)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
    }

    private var fallbackPoster: some View {
        ZStack {
            LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white.opacity(0.18))
                .offset(x: 10, y: -14)
        }
    }
}

// MARK: 内置兜底数据（离线或首次打开还没拉到 Vercel 时直接显示）

let defaultDouyinRankJSON = #"""
{
 "updated": "2026-12-01",
 "weekLabel": "2026年第49周",
 "boards": [
  {
   "id": "weekly",
   "title": "周榜",
   "subtitle": "2026年第49周 · 健身热门",
   "showTrend": true
  },
  {
   "id": "all",
   "title": "总榜",
   "subtitle": "历史高赞高藏总榜",
   "showTrend": false,
   "includeAll": true
  },
  {
   "id": "prep",
   "title": "备赛专场",
   "subtitle": "自然健美 · 备赛造型精选",
   "showTrend": false
  }
 ],
 "items": [
  {
   "id": "dy-lgh-hiit",
   "title": "20分钟居家无跳跃燃脂跟练，不伤膝盖也能暴汗",
   "creator": "刘畊宏",
   "creatorTag": "跟练 · 燃脂",
   "category": "减脂跟练",
   "boards": ["weekly"],
   "weekly": true,
   "creatorLink": "刘畊宏",
   "likes": 243000,
   "collects": 61800,
   "comments": 7250,
   "hot": 388350,
   "trend": -1,
   "isNew": false,
   "published": "2026-11-28",
   "duration": "04:12"
  },
  {
   "id": "dy-zoey-posture",
   "title": "改善圆肩驼背！每天8分钟开肩瘦背跟练，体态立刻变挺拔",
   "creator": "周六野Zoey",
   "creatorTag": "女生塑形 · 体态",
   "category": "减脂跟练",
   "boards": ["weekly"],
   "weekly": true,
   "creatorLink": "周六野Zoey",
   "likes": 168900,
   "collects": 94300,
   "comments": 2890,
   "hot": 366170,
   "trend": 1,
   "isNew": false,
   "published": "2026-11-27",
   "duration": "08:05"
  },
  {
   "id": "dy-ksw-lat",
   "title": "背肌练不厚？高位下拉这3个发力细节立刻拉满背阔肌",
   "creator": "凯圣王",
   "creatorTag": "健身科普 · 增肌",
   "category": "增肌教学",
   "boards": ["weekly"],
   "weekly": true,
   "creatorLink": "凯圣王",
   "likes": 186400,
   "collects": 74200,
   "comments": 4120,
   "hot": 347160,
   "trend": 2,
   "isNew": false,
   "published": "2026-11-29",
   "duration": "02:34"
  },
  {
   "id": "dy-ywwjy-bench",
   "title": "卧推总卡重量？用生物力学拆解起桥、沉肩与触胸点",
   "creator": "仰望尾迹云",
   "creatorTag": "训练科普 · 增肌",
   "category": "力量科普",
   "boards": ["weekly"],
   "weekly": true,
   "creatorLink": "仰望尾迹云",
   "likes": 152800,
   "collects": 89500,
   "comments": 3680,
   "hot": 342840,
   "trend": 4,
   "isNew": false,
   "published": "2026-11-30",
   "duration": "03:45"
  },
  {
   "id": "dy-lxj-squat",
   "title": "吕小军亲授：深蹲脚踝受限怎么办？3步找到你的黄金站距",
   "creator": "吕小军",
   "creatorTag": "举重 · 力量",
   "category": "力量科普",
   "boards": ["weekly"],
   "weekly": true,
   "creatorLink": "吕小军",
   "likes": 139200,
   "collects": 58400,
   "comments": 2410,
   "hot": 263230,
   "isNew": true,
   "published": "2026-12-01",
   "duration": "02:18"
  },
  {
   "id": "dy-ksw-delt",
   "title": "侧平举总是斜方肌酸？换这个手腕角度让中束炸裂充血",
   "creator": "凯圣王",
   "creatorTag": "健身科普 · 增肌",
   "category": "增肌教学",
   "boards": ["weekly"],
   "weekly": true,
   "creatorLink": "凯圣王",
   "likes": 114600,
   "collects": 52100,
   "comments": 1820,
   "hot": 224260,
   "trend": 0,
   "isNew": false,
   "published": "2026-11-26",
   "duration": "01:56"
  },
  {
   "id": "dy-ywwjy-restpause",
   "title": "休息暂停法真比传统组更增肌？2026最新元分析硬核解读",
   "creator": "仰望尾迹云",
   "creatorTag": "训练科普 · 增肌",
   "category": "力量科普",
   "boards": ["weekly", "prep"],
   "weekly": true,
   "creatorLink": "仰望尾迹云",
   "likes": 92400,
   "collects": 47800,
   "comments": 2150,
   "hot": 194450,
   "isNew": true,
   "published": "2026-12-01",
   "duration": "04:08"
  },
  {
   "id": "dy-qjc-peakweek",
   "title": "备赛最后一周充碳脱水怎么安排？职业赛场20年实战复盘",
   "creator": "钱吉成",
   "creatorTag": "健美 · 备赛",
   "category": "健美备赛",
   "boards": ["weekly", "prep"],
   "weekly": true,
   "creatorLink": "钱吉成",
   "likes": 76500,
   "collects": 39200,
   "comments": 1940,
   "hot": 160720,
   "trend": 3,
   "isNew": false,
   "published": "2026-11-29",
   "duration": "03:20"
  },
  {
   "id": "dy-qjc-posing",
   "title": "古典健体台上造型怎么摆才显宽？裁判视角逐帧拆解",
   "creator": "钱吉成",
   "creatorTag": "健美 · 备赛",
   "category": "健美备赛",
   "boards": ["weekly", "prep"],
   "weekly": true,
   "creatorLink": "钱吉成",
   "likes": 64200,
   "collects": 28600,
   "comments": 1360,
   "hot": 125480,
   "trend": -2,
   "isNew": false,
   "published": "2026-11-25",
   "duration": "02:49"
  },
  {
   "id": "dy-zoey-core",
   "title": "马甲线养成计划：10分钟深层核心燃脂，零基础也能跟完",
   "creator": "周六野Zoey",
   "creatorTag": "女生塑形 · 体态",
   "category": "减脂跟练",
   "boards": [],
   "weekly": false,
   "creatorLink": "周六野Zoey",
   "likes": 412000,
   "collects": 216000,
   "comments": 9520,
   "hot": 872560,
   "trend": 0,
   "isNew": false,
   "published": "2026-09-14",
   "duration": "10:15"
  },
  {
   "id": "dy-lxj-deadlift",
   "title": "硬拉腰疼的真正元凶：髋铰链与核心腹压一次讲透",
   "creator": "吕小军",
   "creatorTag": "举重 · 力量",
   "category": "力量科普",
   "boards": [],
   "weekly": false,
   "creatorLink": "吕小军",
   "likes": 318000,
   "collects": 142000,
   "comments": 6840,
   "hot": 622520,
   "trend": 0,
   "isNew": false,
   "published": "2026-10-18",
   "duration": "03:12"
  },
  {
   "id": "dy-ksw-chest",
   "title": "上胸练不饱满？上斜哑铃卧推角度与轨迹保姆级教程",
   "creator": "凯圣王",
   "creatorTag": "健身科普 · 增肌",
   "category": "增肌教学",
   "boards": ["prep"],
   "weekly": false,
   "creatorLink": "凯圣王",
   "likes": 289000,
   "collects": 135400,
   "comments": 5320,
   "hot": 575760,
   "trend": 0,
   "isNew": false,
   "published": "2026-10-05",
   "duration": "02:42"
  }
 ]
}
"""#
