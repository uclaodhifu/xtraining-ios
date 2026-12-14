import SwiftUI
import UserNotifications

// MARK: 比赛
struct Podium: Codable, Hashable { var d: String; var t: [String] }

struct Race: Codable, Identifiable, Hashable {
    let id: String
    var date: String?
    var end: String?
    var name: String
    var en: String?
    var city: String?
    var country: String?
    var org: String
    var level: String
    var divs: String?
    var desc: String?
    var dy: String?
    var dyHome: String?     // 赛事方抖音主页（events.json 里可以按场写）
    var url: String?
    var region: String?
    var time: String?
    var est: Bool?
    var tz: Double?
    var lt: String?
    var res: [Podium]?      // 已结束比赛的各组前三名
    var resNote: String?

    var isWorld: Bool { region == "world" }
    var displayName: String {
        if AppLang.isChinese { return name }
        if let en = en?.trimmingCharacters(in: .whitespacesAndNewlines), !en.isEmpty { return en }
        if org == "奥赛" || name.contains("奥林匹亚") {
            let yr = name.prefix(4).allSatisfy(\.isNumber) ? String(name.prefix(4)) + " " : ""
            return yr + "Olympia"
        }
        if let c = city, !c.isEmpty {
            let enCity = DataVocab.city(c)
            if enCity != c { return "\(name) · \(enCity)" }
        }
        return name
    }
    var displayCity: String { city.map { DataVocab.city($0) } ?? "" }
    var displayCountry: String { country.map { DataVocab.country($0) } ?? "" }
    var displayLevel: String { DataVocab.raceLevel(level) }
    var displayDivs: String { divs.map { DataVocab.raceDivisions($0) } ?? "" }
    var displayOrg: String {
        if AppLang.isChinese { return org }
        switch org {
        case "寰际": return "Huanji"
        case "环球": return "Global"
        case "奥赛": return "Olympia"
        case "阿诺德": return "Arnold"
        default: return org
        }
    }
    var displayDesc: String {
        if AppLang.isChinese { return desc ?? "" }
        let loc = displayCity.isEmpty ? displayCountry : displayCity
        var parts: [String] = [loc.isEmpty ? displayLevel : "\(displayLevel) in \(loc)"]
        if !displayDivs.isEmpty { parts.append(displayDivs) }
        return parts.joined(separator: " · ")
    }
    var displayResNote: String? {
        guard let n = resNote, !n.isEmpty else { return nil }
        if AppLang.isChinese { return n }
        if n.contains("大师组") { return "Official site only published Masters 40+ results." }
        if n.contains("还没整理完") { return "Other divisions pending on the official site." }
        return n.allSatisfy(\.isASCII) ? n : nil
    }
    // 赛事方抖音主页：先看这场自己写的，再按主办方找
    static let orgDouyin: [String: String] = [
        "寰际": "https://v.douyin.com/scMabjewGuw/",
    ]
    static let orgDouyinUID: [String: String] = [
        "寰际": "1275896809130923",
    ]
    var douyinHome: String? { dyHome ?? Race.orgDouyin[org] ?? Race.orgDouyin.first { name.contains($0.key) }?.value }
    var douyinUID: String? {
        if dyHome != nil { return nil }
        return Race.orgDouyinUID[org] ?? Race.orgDouyinUID.first { name.contains($0.key) }?.value
    }
    var douyinSearchName: String {
        if let d = dy?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty { return d }
        if !org.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return org }
        return name
    }
    // 「赛事主页」：国内赛（中文界面）优先赛事方抖音主页，其余用官网
    var pageURL: String? { (isWorld || !AppLang.isChinese) ? url : (douyinHome ?? url) }
    // YouTube 搜索链接（英文界面替代抖音观看）
    static func youtubeSearchURL(for e: Race) -> URL? {
        let q = (e.displayName + " bodybuilding")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?
            .replacingOccurrences(of: "%20", with: "+") ?? ""
        return URL(string: "https://www.youtube.com/results?search_query=\(q)")
    }
    // 抖音观看：统一走 DouyinLink（优先跳抖音 App 用户主页 / 直播间 / 搜索，未装抖音才开网页）
    static func openDouyin(_ e: Race, _ open: OpenURLAction? = nil) {
        let _ = open
        DouyinLink.open(raw: e.douyinHome, uid: e.douyinUID, name: e.douyinSearchName)
    }
    // 打开赛事链接（直播 / 回放 / 主页）：若是抖音链接一律走 DouyinLink，其它官网链接走系统浏览器
    static func openRaceURL(_ raw: String?, race e: Race, _ open: OpenURLAction) {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
        if DouyinLink.isDouyinURL(s) {
            let uid = (s == e.douyinHome) ? e.douyinUID : nil
            DouyinLink.open(raw: s, uid: uid, name: e.douyinSearchName)
        } else if let u = URL(string: s) {
            open(u)
        }
    }
    // 开赛时刻：国内按北京时间；国外按当地时间 + 时区
    var startAt: Date? {
        guard let d = date else { return nil }
        let p = d.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents(); c.year = p[0]; c.month = p[1]; c.day = p[2]
        var cal = Calendar(identifier: .gregorian)
        if let lt, let tz {
            let hm = lt.split(separator: ":").compactMap { Int($0) }
            c.hour = hm.first ?? 10; c.minute = hm.count > 1 ? hm[1] : 0
            cal.timeZone = TimeZone(secondsFromGMT: Int(tz * 3600)) ?? .gmt
        } else {
            let hm = (time ?? "09:00").split(separator: ":").compactMap { Int($0) }
            c.hour = hm.first ?? 9; c.minute = hm.count > 1 ? hm[1] : 0
            cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        }
        return cal.date(from: c)
    }
    var hasTime: Bool { time != nil || lt != nil }
    var timeText: String {
        guard let t = startAt else { return String(localized: "Date TBD") }
        if AppLang.isChinese {
            let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN")
            f.timeZone = TimeZone(identifier: "Asia/Shanghai"); f.dateFormat = "M/d HH:mm"
            var s = "北京 " + f.string(from: t)
            if let lt { s += " · 当地 \(lt)" }
            if est == true { s += " 预计" }
            return s
        }
        var s = t.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        if let lt { s += " · " + String(localized: "Local \(lt)") }
        if est == true { s += " " + String(localized: "(Est.)") }
        return s
    }
    var poster: (Color, Color, String) {
        if isWorld, let c = country, let l = Race.land[c] { return l }
        return Race.posters[org] ?? (Color(hex: 0x2c2c2e), Color(hex: 0xc41e3a), "PRO")
    }
    static let posters: [String: (Color, Color, String)] = [
        "寰际": (Color(hex: 0xff9f0a), Color(hex: 0xd70015), "HUANJI"),
        "环球": (Color(hex: 0x0a84ff), Color(hex: 0x30d0ff), "GLOBAL"),
        "MEGA": (Color(hex: 0xbf5af2), Color(hex: 0xff2d92), "MEGA"),
        "奥赛": (Color(hex: 0x1c1c1e), Color(hex: 0xa2845e), "OLYMPIA"),
        "阿诺德": (Color(hex: 0x8e0000), Color(hex: 0xff6b00), "ARNOLD"),
        "IFBB": (Color(hex: 0x2c2c2e), Color(hex: 0xc41e3a), "IFBB PRO"),
    ]
    // 按国家配色（只用颜色，不用官方图片）
    static let land: [String: (Color, Color, String)] = [
        "美国": (Color(hex: 0x0a3161), Color(hex: 0xb31942), "USA"), "科威特": (Color(hex: 0x007a3d), Color(hex: 0xce1126), "KUWAIT"),
        "罗马尼亚": (Color(hex: 0x002b7f), Color(hex: 0xfcd116), "ROMANIA"), "巴西": (Color(hex: 0x009c3b), Color(hex: 0xffdf00), "BRASIL"),
        "西班牙": (Color(hex: 0xaa151b), Color(hex: 0xf1bf00), "ESPAÑA"), "葡萄牙": (Color(hex: 0x006600), Color(hex: 0xff0000), "PORTUGAL"),
        "印度": (Color(hex: 0xff9933), Color(hex: 0x138808), "INDIA"), "阿根廷": (Color(hex: 0x74acdf), Color(hex: 0x3a6ea5), "ARGENTINA"),
        "南非": (Color(hex: 0x007749), Color(hex: 0xffb81c), "SOUTH AFRICA"), "奥地利": (Color(hex: 0xc8102e), Color(hex: 0x7a0019), "AUSTRIA"),
        "新西兰": (Color(hex: 0x00247d), Color(hex: 0xcc142b), "NEW ZEALAND"), "沙特阿拉伯": (Color(hex: 0x006c35), Color(hex: 0x0b3d1f), "SAUDI"),
        "泰国": (Color(hex: 0x2d2a4a), Color(hex: 0xa51931), "THAILAND"), "中国台湾": (Color(hex: 0x0a84ff), Color(hex: 0x5e5ce6), "TAIWAN"),
    ]
    // 比赛清单：优先用联网拉到的最新版，拉不到就用上次缓存，再不行用 App 自带的
    static var all: [Race] { RaceFeed.shared.list }
    // 还没结束的比赛，按日期排
    static func upcoming(_ region: String? = nil) -> [Race] {
        all.filter { e in (e.date == nil || (e.end ?? e.date!) >= Day.today) && (region == nil || (e.region ?? "cn") == region) }
            .sorted { ($0.date ?? "9") < ($1.date ?? "9") }
    }
    var isPast: Bool { guard let d = date else { return false }; return (end ?? d) < Day.today }
    // 后台手动设的直播状态（api.linshan.cloud/api/live）
    var liveInfo: RaceLive? { RaceFeed.shared.live[id] }
    var isLive: Bool { !isPast && liveInfo?.s == "live" }
    var isEnded: Bool { isPast || liveInfo?.s == "ended" }
    var liveNote: String? { liveInfo?.note.flatMap { $0.isEmpty ? nil : $0 } }
    // 直播间 / 回放链接：后台填的优先，没填就用赛事方主页
    var liveURL: String? {
        if let u = liveInfo?.url, !u.isEmpty {
            if !AppLang.isChinese && u.contains("douyin.com") { return url }
            return u
        }
        return (isWorld || !AppLang.isChinese) ? url : douyinHome
    }
    var replayURL: String? { liveInfo?.url.flatMap { $0.isEmpty ? nil : $0 } }
    // 已经比完的，最近的排前面
    static func past() -> [Race] {
        all.filter(\.isPast).sorted { ($0.date ?? "") > ($1.date ?? "") }
    }
}

struct RaceLive: Codable, Hashable { var s: String; var url: String?; var note: String? }

// MARK: 比赛清单联网更新
final class RaceFeed: ObservableObject {
    static let shared = RaceFeed()
    static let url = URL(string: "https://xtraining-events.vercel.app/events.json")!
    private static let cacheKey = "xt.eventsCache"
    @Published private(set) var list: [Race]
    @Published private(set) var updated: String = ""
    @Published private(set) var live: [String: RaceLive] = [:]
    private static let liveURLs = ["https://api.linshan.cloud/api/live", "https://xt-bugs.vercel.app/api/live"]
    private struct LiveFeed: Codable { var live: [String: RaceLive] }
    private struct Feed: Codable { var updated: String?; var events: [Race] }

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.cacheKey),
           let f = try? JSONDecoder().decode(Feed.self, from: d), !f.events.isEmpty {
            list = f.events; updated = f.updated ?? ""
        } else {
            list = (try? JSONDecoder().decode([Race].self, from: Data(eventsJSON.utf8))) ?? []
        }
    }

    // 拉后台设的直播状态（国内先连 api.linshan.cloud）
    func refreshLive() async {
        for u in Self.liveURLs {
            guard let url = URL(string: u) else { continue }
            let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let f = try? JSONDecoder().decode(LiveFeed.self, from: data) {
                await MainActor.run { if self.live != f.live { self.live = f.live } }
                return
            }
        }
    }

    // 拉最新清单；追了的比赛改了时间就重新排提醒，取消了的比赛就撤掉提醒
    /// 上次成功拉取的时间；切 Tab / 赛事页 4 个分栏每次出现都会调 refresh，5 分钟内直接跳过（下拉刷新和回前台强制）
    private var lastRefreshAt: Date?
    private var refreshing = false
    static let refreshThrottleSeconds: TimeInterval = 300

    func refresh(follow: [String], force: Bool = false) async {
        if DemoMode.active { return }
        if !force, let last = lastRefreshAt, Date().timeIntervalSince(last) < Self.refreshThrottleSeconds { return }
        if refreshing { return }
        refreshing = true
        defer { refreshing = false }
        await refreshLive()
        guard let data = await EventsCDN.fetch("/events.json"),
              let f = try? JSONDecoder().decode(Feed.self, from: data), !f.events.isEmpty else { return }
        lastRefreshAt = Date()
        // 内容没变：不写 UserDefaults、不重排提醒、不发布，避免整页重绘
        if f.events == list && (f.updated ?? "") == updated { return }
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
        let old = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let new = Dictionary(f.events.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in follow {
            switch (old[id], new[id]) {
            case let (o?, n?) where o.startAt != n.startAt || o.hasTime != n.hasTime || o.name != n.name:
                Reminders.cancel(o); Reminders.schedule(n)
            case let (o?, nil):
                Reminders.cancel(o)
            case let (_, n?):
                Reminders.schedule(n)   // 没变也重排一次，新加的提醒（比如前一天）能补上
            default: break
            }
        }
        await MainActor.run {
            if self.list != f.events { self.list = f.events }
            if self.updated != (f.updated ?? "") { self.updated = f.updated ?? "" }
        }
    }
}

// MARK: 提醒（前一天 + 开赛前 30 分钟 + 开赛时）
enum Reminders {
    static func schedule(_ e: Race, confirm: Bool = false) {
        guard let t = e.startAt else { return }
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            var items: [(String, Date, String)] = e.hasTime
                ? [("0", t.addingTimeInterval(-1800), String(localized: "Starts in 30 min")), ("1", t, String(localized: "Starting now"))]
                : [("1", t, String(localized: "Race today"))]
            // 前一天晚上 8 点再提醒一次
            if let eve = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: t.addingTimeInterval(-86400)) {
                items.insert(("d", eve, String(localized: "Race tomorrow")), at: 0)
            }
            let future = items.filter { $0.1 > Date() }
            let cityText = e.displayCity
            for (k, when, body) in future {
                let n = UNMutableNotificationContent()
                n.title = e.displayName
                n.body = cityText.isEmpty ? body : "\(body) · \(cityText)"
                n.sound = .default
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
                c.add(UNNotificationRequest(identifier: "race-\(e.id)-\(k)", content: n,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
            // 点“追赛”时马上来一条确认通知，告诉你会在什么时候提醒
            if confirm, !future.isEmpty {
                let sep = AppLang.isChinese ? "、" : ", "
                let times = future.map { $0.1.formatted(.dateTime.month(.abbreviated).day().hour().minute()) }.joined(separator: sep)
                let n = UNMutableNotificationContent()
                n.title = String(localized: "Following: \(e.displayName)")
                n.body = String(localized: "Reminders scheduled for \(times)")
                n.sound = .default
                c.add(UNNotificationRequest(identifier: "race-\(e.id)-ok", content: n,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
            }
        }
    }
    static func cancel(_ e: Race) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["race-\(e.id)-d", "race-\(e.id)-0", "race-\(e.id)-1"])
    }
}

// MARK: 赛事页：国内 / 全球职业赛 / 我追的 / 已结束，左右滑动切换
struct RacesView: View {
    @State private var tab = AppLang.isChinese ? 0 : 1
    private var tabs: [String] {
        [String(localized: "China"), String(localized: "Global"), String(localized: "My Races"), String(localized: "Past")]
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                CreatorStrip()
                Picker("", selection: $tab.animation(.snappy)) {
                    ForEach(tabs.indices, id: \.self) { Text(tabs[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.bottom, 8)
                TabView(selection: $tab) {
                    RaceList(region: "cn").tag(0)
                    RaceList(region: "world").tag(1)
                    RaceList(onlyFollowed: true).tag(2)
                    RaceList(past: true).tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Races")
            .trackPerfPage("赛事")
            .task {
                // 停在赛事页时每分钟看一次直播状态
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await RaceFeed.shared.refreshLive()
                }
            }
        }
    }
}

struct RaceList: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var feed = RaceFeed.shared
    var region: String? = nil
    var onlyFollowed = false
    var past = false
    @State private var open: String? = nil

    private var list: [Race] {
        if past { return Race.past() }
        return Race.upcoming(onlyFollowed ? nil : region).filter { !onlyFollowed || store.follow.contains($0.id) }
    }

    var body: some View {
        let items = list
        let dates = uniqueDates(items)
        ScrollViewReader { proxy in
            ScrollView {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "trophy").font(.system(size: 40)).foregroundStyle(Brand.gradient)
                            .symbolEffect(.bounce, value: onlyFollowed)
                        Text(onlyFollowed ? String(localized: "No followed races") : past ? String(localized: "No past races yet") : String(localized: "No upcoming races")).font(.headline)
                        if onlyFollowed {
                            Text("Tap Follow in China or Global to get reminders the day before and 30 min before start.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 60).padding(.horizontal, 30)
                } else if !past {
                    // 新样式：最上面一张翻页钟大卡（点下面的比赛就换上来），下面是其余比赛
                    // 最上面固定是追的最近一场（没追就是最近一场）；点下面的比赛就地展开成大卡片，再点收起
                    // 追了才在最上面放大卡；没追就不放，全部是下面的小行
                    let top = items.first { store.follow.contains($0.id) && $0.isLive } ?? items.first { store.follow.contains($0.id) && !$0.isEnded } ?? items.first { store.follow.contains($0.id) }
                    let remaining = items
                        .filter { $0.id != top?.id }
                        .sorted { ($0.isLive ? 0 : $0.isEnded ? 2 : 1) < ($1.isLive ? 0 : $1.isEnded ? 2 : 1) }
                    VStack(alignment: .leading, spacing: 10) {
                        if let top { RaceFlipCard(e: top) }
                        if !remaining.isEmpty {
                            Text("Up Next").font(.subheadline.bold()).foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 4)
                        }
                        ForEach(remaining) { e in
                            Group {
                                if open == e.id {
                                    RaceOpenCard(e: e).transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                                } else {
                                    RaceMiniRow(e: e).transition(.opacity)
                                }
                            }
                            .onTapGesture {
                                Haptic.tap()
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { open = open == e.id ? nil : e.id }
                            }
                            .contextMenu {
                                Button(store.follow.contains(e.id) ? String(localized: "Unfollow") : String(localized: "Follow"), systemImage: "bell") { store.toggleFollow(e) }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 4)
                    .frame(maxWidth: 720).frame(maxWidth: .infinity)
                    if !feed.updated.isEmpty {
                        Text("Schedule updated \(feed.updated) · Pull to refresh").font(.caption).foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity).padding(.top, 14)
                    }
                    Color.clear.frame(height: 30)
                } else {
                    // 顶部一排比赛日期，点了跳过去
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(dates, id: \.self) { d in
                                Button { withAnimation { proxy.scrollTo(d, anchor: .top) } } label: {
                                    VStack(spacing: 2) {
                                        Text(weekday(d)).font(.caption).foregroundStyle(.secondary)
                                        Text(md(d)).font(.subheadline.bold())
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.bottom, 6)
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groups(items), id: \.0) { k, rs in
                            HStack {
                                Text(head(k)).font(.headline)
                                Spacer()
                                Text(left(k)).font(.caption.bold()).foregroundStyle(Brand.pink)
                            }
                            .padding(.top, 8)
                            .id(k)
                            ForEach(rs) { e in
                                RaceCard(e: e, open: open == e.id) {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { open = open == e.id ? nil : e.id }
                                }
                                .scrollTransition { c, phase in
                                    c.opacity(phase.isIdentity ? 1 : 0.5).scaleEffect(phase.isIdentity ? 1 : 0.94)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: 720).frame(maxWidth: .infinity)
                    if !feed.updated.isEmpty {
                        Text("Schedule updated \(feed.updated) · Pull to refresh").font(.caption).foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity).padding(.top, 14)
                    }
                    Color.clear.frame(height: 30)
                }
            }
            .refreshable { await feed.refresh(follow: store.follow, force: true) }
            .task { await feed.refresh(follow: store.follow) }
        }
    }

    private func uniqueDates(_ items: [Race]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for e in items { if let d = e.date, seen.insert(d).inserted { out.append(d) } }
        return out
    }
    private func groups(_ items: [Race]) -> [(String, [Race])] {
        var out: [(String, [Race])] = []
        for e in items {
            let k = e.date ?? "tbd"
            if let i = out.firstIndex(where: { $0.0 == k }) { out[i].1.append(e) } else { out.append((k, [e])) }
        }
        return out
    }
    private func weekday(_ d: String) -> String {
        Day.weekday(d)
    }
    private func md(_ d: String) -> String {
        Day.shortDate(d)
    }
    private func head(_ k: String) -> String {
        if k == "tbd" { return String(localized: "Date TBD") }
        let n = Day.between(Day.today, k)
        let prefix = n == 0 ? String(localized: "Today") + " · " : n == 1 ? String(localized: "Tomorrow") + " · " : ""
        return prefix + "\(weekday(k)) \(Day.label(k))"
    }
    private func left(_ k: String) -> String {
        if k == "tbd" { return "" }
        let n = Day.between(Day.today, k)
        if past { return String(localized: "\(-n)d ago") }
        return n <= 0 ? String(localized: "Ongoing") : String(localized: "In \(n)d")
    }
}

struct RaceCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    let e: Race
    let open: Bool
    let onTap: () -> Void
    @State private var denied = false

    // 通知被关掉时提示去设置里打开，不然追了也收不到
    private func checkPermission() {
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            let s = await UNUserNotificationCenter.current().notificationSettings()
            if s.authorizationStatus == .denied { denied = true }
        }
    }

    var body: some View {
        let followed = store.follow.contains(e.id)
        VStack(alignment: .leading, spacing: 10) {
            RacePoster(e: e)
                .saturation(e.isPast ? 0.25 : 1)
                .overlay(alignment: .topTrailing) {
                    if e.isPast, let d = e.end ?? e.date {
                        let n = Day.between(d, Day.today)
                        EndedPill(text: n <= 1 ? String(localized: "Ended · Yesterday") : String(localized: "Ended · \(n)d ago")).padding(10)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(e.displayName).font(.headline).lineLimit(2).foregroundStyle(e.isPast ? Color.secondary : Color.primary)
                Text([e.displayCity, e.displayLevel].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                if !e.displayDivs.isEmpty { Text(e.displayDivs).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Text(e.timeText).font(.caption.bold()).foregroundStyle(Brand.pink)
            }
            if open, !e.displayDesc.isEmpty {
                Text(e.displayDesc).font(.subheadline).foregroundStyle(.secondary)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if e.isPast { PodiumView(e: e, open: open) }
            HStack(spacing: 8) {
                if !e.isPast {
                Button {
                    store.toggleFollow(e)
                    Haptic.tap(.medium)
                    if !followed { checkPermission() }
                } label: {
                    Label(followed ? String(localized: "Following") : String(localized: "Follow"), systemImage: followed ? "bell.fill" : "bell")
                        .symbolEffect(.bounce, value: followed)
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(followed ? Brand.ink : Color.primary)
                        .background {
                            if followed { Capsule().fill(Brand.gradient) } else { Capsule().fill(Color(.tertiarySystemFill)) }
                        }
                }
                .buttonStyle(.plain)
                }
                if AppLang.isChinese {
                    if e.isWorld {
                        if let u = e.url, let url = URL(string: u) {
                            Button { openURL(url) } label: {
                                Label("Official Site", systemImage: "globe").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                                    .foregroundStyle(.white).background(Capsule().fill(Color.blue))
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Button { douyin() } label: {
                            Label(String("抖音看"), systemImage: "play.rectangle.fill").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(.white).background(Capsule().fill(Color.black))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    if e.isWorld, let u = e.url, let url = URL(string: u) {
                        Button { openURL(url) } label: {
                            Label("Official Site", systemImage: "globe").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(.white).background(Capsule().fill(Color.blue))
                        }
                        .buttonStyle(.plain)
                    } else if let yt = Race.youtubeSearchURL(for: e) {
                        Button { openURL(yt) } label: {
                            Label("YouTube", systemImage: "play.rectangle.fill").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(.white).background(Capsule().fill(Color(hex: 0xff0000)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .alert("Notifications Disabled", isPresented: $denied) {
            Button("Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
            Button("Not Now", role: .cancel) {}
        } message: { Text("Enable notifications for X Training to get timely reminders for followed races.") }
    }

    private func douyin() { Race.openDouyin(e, openURL) }
}

// 首页顶部：36 小时内开赛的提醒条
struct RaceAlert: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var feed = RaceFeed.shared
    var body: some View {
        let soon = Race.upcoming().filter { e in
            guard store.follow.contains(e.id), let t = e.startAt else { return false }
            let h = t.timeIntervalSinceNow / 3600
            return h > -6 && h < 36
        }
        if let e = soon.first {
            HStack(spacing: 10) {
                Image(systemName: "bell.badge.fill").foregroundStyle(Brand.gradient)
                    .symbolEffect(.bounce, options: .repeat(3), value: e.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.displayName).font(.subheadline.bold())
                    Text(e.timeText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .card()
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}


// 已结束比赛：各组前三名
struct PodiumView: View {
    let e: Race
    let open: Bool
    private let medals = ["1.", "2.", "3."]
    var body: some View {
        let res = e.res ?? []
        VStack(alignment: .leading, spacing: 8) {
            if res.isEmpty {
                Label(e.displayResNote ?? String(localized: "Results pending"), systemImage: "hourglass").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(open ? res : Array(res.prefix(2)), id: \.d) { p in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(DataVocab.raceDivisions(p.d)).font(.caption.bold()).foregroundStyle(Brand.pink)
                        ForEach(Array(p.t.prefix(3).enumerated()), id: \.offset) { i, n in
                            HStack(spacing: 6) {
                                Text(medals[i]).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
                                Text(n).font(i == 0 ? .subheadline.bold() : .subheadline).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if !open && res.count > 2 {
                    Text("Tap to view all \(res.count) divisions").font(.caption).foregroundStyle(.secondary)
                }
                if let n = e.displayResNote { Text(n).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}
