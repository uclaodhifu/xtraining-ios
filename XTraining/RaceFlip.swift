import SwiftUI
import EventKit
import EventKitUI
import UserNotifications

// 赛事页新样式：最上面一张黑色翻页钟卡片（倒计时 月/周/天），下面是其余比赛的小卡片

struct RaceFlipCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @ObservedObject private var feed = RaceFeed.shared
    let e: Race
    var compact = false          // 下面列表里点开的：小一号，按钮一样有
    @State private var addCal = false

    private var left: Int { e.date.map { max(0, Day.between(Day.today, $0)) } ?? 0 }

    var body: some View {
        let followed = store.follow.contains(e.id)
        let live = e.isLive, ended = e.isEnded
        let n = left
        let m = n / 30, w = (n % 30) / 7, d = (n % 30) % 7
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(e.poster.2).font(.system(size: 12, weight: .heavy)).tracking(1)
                    .foregroundStyle(Color(hex: 0xff5b5b))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0xe03131).opacity(0.18)))
                Text(e.displayLevel + (followed ? " · " + String(localized: "Following") : "")).font(.caption).foregroundStyle(.white.opacity(0.6))
                Spacer()
                if live { LivePill() } else if ended { EndedPill() }
            }
            Text(e.displayName).font(.system(size: compact ? 16 : 19, weight: .heavy)).foregroundStyle(ended ? Color(hex: 0x8e8e93) : .white)
                .lineLimit(2).padding(.top, 8)
            Text(dateLine).font(.footnote).foregroundStyle(.white.opacity(ended ? 0.45 : 0.7)).padding(.top, 4)
            if !e.displayDivs.isEmpty { Text(e.displayDivs).font(.footnote).foregroundStyle(.white.opacity(ended ? 0.45 : 0.85)).lineLimit(1).padding(.top, 4) }
            if !ended { Text(e.timeText).font(.caption).foregroundStyle(.white.opacity(0.5)).padding(.top, 3) }

            if live {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        LiveDot(size: 14)
                        Text("Live Now").font(.system(size: compact ? 24 : 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    }
                    if let note = e.liveNote { Text(note).font(.footnote).foregroundStyle(Color(hex: 0xff8a80)).lineLimit(1) }
                }
                .frame(maxWidth: .infinity).padding(.top, 16).padding(.bottom, 4)
                if let u = e.liveURL, URL(string: u) != nil {
                    Button { Haptic.tap(.medium); Race.openRaceURL(u, race: e, openURL) } label: {
                        Label("Watch Live", systemImage: "play.fill").font(.system(size: 16, weight: .heavy))
                            .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 46)
                            .background(Capsule().fill(Color(hex: 0xff3b30)))
                    }
                    .buttonStyle(PressScale()).padding(.top, 12)
                }
            } else if ended {
                VStack(spacing: 6) {
                    Label("Event Ended", systemImage: "flag.checkered").font(.system(size: compact ? 22 : 28, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(hex: 0x8e8e93))
                    if let note = e.liveNote {
                        Text(note).font(.caption).foregroundStyle(Color(hex: 0x8e8e93))
                    } else if !e.isPast {
                        Text("Moves to Past tomorrow").font(.caption).foregroundStyle(Color(hex: 0x636366))
                    }
                }
                .frame(maxWidth: .infinity).padding(.top, 16).padding(.bottom, 4)
            } else if n == 0 {
                Text(e.isPast ? String(localized: "Ended") : String(localized: "Starts Today"))
                    .font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                HStack(spacing: compact ? 10 : 14) {
                    FlipDigits(value: m, label: String(localized: "MO"), small: compact)
                    FlipDigits(value: w, label: String(localized: "WK"), small: compact)
                    FlipDigits(value: d, label: String(localized: "DAY"), small: compact)
                }
                .padding(.horizontal, compact ? 30 : 14).padding(.top, compact ? 10 : 14)
            }
            Group {
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.vertical, compact ? 10 : 12)
            HStack(spacing: 0) {
                if ended {
                    if let u = e.replayURL, URL(string: u) != nil {
                        action(String(localized: "Replay"), "play.fill") { Race.openRaceURL(u, race: e, openURL) }
                    }
                    if let u = e.pageURL, URL(string: u) != nil {
                        action(String(localized: "Official Site"), "link") { Race.openRaceURL(u, race: e, openURL) }
                    }
                } else {
                    action(followed ? String(localized: "Following") : String(localized: "Follow"), followed ? "bell.fill" : "bell", on: followed) {
                        store.toggleFollow(e); Haptic.tap(.medium)
                    }
                    action(String(localized: "Calendar"), "calendar.badge.plus") { addCal = true }
                    if let u = e.pageURL, URL(string: u) != nil {
                        action(String(localized: "Official Site"), "link") { Race.openRaceURL(u, race: e, openURL) }
                    }
                    if AppLang.isChinese {
                        if !e.isWorld && !live {
                            action("抖音观看", "play.rectangle.fill") { douyin() }
                        }
                    } else if !live, let yt = Race.youtubeSearchURL(for: e) {
                        action("YouTube", "play.rectangle.fill") { openURL(yt) }
                    }
                }
            }
            }
        }
        .padding(compact ? 12 : 16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x29292b), Color(hex: 0x1a1a1c)], startPoint: .top, endPoint: .bottom))
                .overlay {
                    // 直播中：顶上一层红光
                    if live {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(RadialGradient(colors: [Color(hex: 0xff3b30).opacity(0.2), .clear], center: .top, startRadius: 0, endRadius: 260))
                    }
                }
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(live ? Color(hex: 0xff3b30).opacity(0.55) : .white.opacity(0.08)))
        .shadow(color: live ? Color(hex: 0xff3b30).opacity(0.22) : .black.opacity(0.25), radius: 14, y: 8)
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $addCal) { CalendarAdd(e: e).ignoresSafeArea() }
    }

    private var dateLine: String {
        var s = e.date.map { Day.label($0) } ?? String(localized: "Date TBD")
        if let end = e.end, end != e.date { s += " – " + Day.label(end) }
        var loc: [String] = []
        if !e.displayCountry.isEmpty { loc.append(e.displayCountry) }
        if !e.displayCity.isEmpty && e.displayCity != e.displayCountry { loc.append(e.displayCity) }
        let place = loc.joined(separator: " · ")
        return place.isEmpty ? s : s + " · " + place
    }

    private func action(_ t: String, _ icon: String, on: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background { if on { Circle().fill(Brand.gradient) } else { Circle().fill(.white.opacity(0.1)) } }
                Text(t).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressScale())
    }

    private func douyin() { Race.openDouyin(e, openURL) }
}

// 翻页钟数字：中间一道缝，上半截亮一点，数字变化时翻动
struct FlipDigits: View {
    let value: Int
    let label: String
    var small = false
    var body: some View {
        VStack(spacing: 6) {
            Text(String(format: "%02d", min(value, 99)))
                .font(.system(size: small ? 24 : 36, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: value)
                .frame(maxWidth: .infinity, minHeight: small ? 38 : 56)
                .background {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: 0x0e0e10))
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.white.opacity(0.07), .clear], startPoint: .top, endPoint: .bottom)
                            Color.clear
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
                }
                .overlay { Rectangle().fill(.black).frame(height: 2) }
            Text(label).font(.system(size: 12, weight: .heavy)).tracking(3).foregroundStyle(.white.opacity(0.5))
        }
    }
}

// 其余比赛：一行小卡片，左边是还有几天
struct RaceMiniRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var feed = RaceFeed.shared
    let e: Race
    var body: some View {
        let n = e.date.map { Day.between(Day.today, $0) } ?? 0
        let live = e.isLive, ended = e.isEnded
        HStack(spacing: 12) {
            Group {
                if live {
                    VStack(spacing: 1) {
                        Text(verbatim: "LIVE").font(.system(size: 15, weight: .black, design: .rounded))
                        Text("Live").font(.system(size: 12, weight: .heavy))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 48)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0xff3b30)))
                } else {
                    VStack(spacing: 0) {
                        Text(ended ? String(localized: "Ended") : e.date == nil ? "—" : n <= 0 ? String(localized: "Today") : "\(n)")
                            .font(.system(size: ended || n <= 0 ? 13 : 20, weight: .black, design: .rounded)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(ended ? Color.secondary : Color.primary)
                        Text(ended ? "ENDED" : n <= 0 ? "TODAY" : "DAYS").font(.system(size: 12, weight: .heavy)).tracking(1.5).foregroundStyle(.secondary)
                    }
                    .frame(width: 52, height: 48)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(e.displayName).font(.subheadline.bold()).lineLimit(1).foregroundStyle(ended ? Color.secondary : Color.primary)
                    if store.follow.contains(e.id) { Image(systemName: "bell.fill").font(.caption).foregroundStyle(Brand.pink) }
                }
                Text([e.date.map { Day.label($0) }, e.displayCity.isEmpty ? nil : e.displayCity].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if live {
                Text("● Live").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0xff3b30)))
            } else {
                Text(e.displayLevel).font(.system(size: 12, weight: .heavy)).foregroundStyle(ended ? Color(hex: 0x8e8e93) : Color(hex: 0xe03131))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill((ended ? Color(hex: 0x8e8e93) : Color(hex: 0xe03131)).opacity(0.12)))
                    .lineLimit(1)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        .contentShape(Rectangle())
    }
}

// 加到系统日历：用系统自带的新建日程页面（不用申请日历权限）
struct CalendarAdd: UIViewControllerRepresentable {
    let e: Race
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let vc = EKEventEditViewController()
        vc.eventStore = store
        let ev = EKEvent(eventStore: store)
        ev.title = e.displayName
        ev.location = [e.displayCountry, e.displayCity].filter { !$0.isEmpty }.joined(separator: " ")
        let start = e.startAt ?? Date()
        ev.startDate = start
        if let end = e.end, end != e.date {
            ev.endDate = (Calendar.current.date(byAdding: .day, value: 1, to: Day.date(end)) ?? start)
            ev.isAllDay = true
        } else {
            ev.endDate = start.addingTimeInterval(8 * 3600)
        }
        ev.notes = [e.displayDivs, e.displayDesc].filter { !$0.isEmpty }.joined(separator: "\n")
        if let u = e.url { ev.url = URL(string: u) }
        ev.addAlarm(EKAlarm(relativeOffset: -86400))
        vc.event = ev
        vc.editViewDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(dismiss) }
    final class Coord: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction
        init(_ d: DismissAction) { dismiss = d }
        func eventEditViewController(_ c: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { dismiss() }
    }
}

// 下面列表里点开的：之前的白卡片 + 赛事方配色海报，倒计时放在海报上，按钮和之前一样
struct RaceOpenCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @ObservedObject private var feed = RaceFeed.shared
    let e: Race
    @State private var addCal = false
    @State private var denied = false

    private var left: Int { e.date.map { max(0, Day.between(Day.today, $0)) } ?? 0 }

    var body: some View {
        let followed = store.follow.contains(e.id)
        let p = e.poster
        let n = left
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [p.0, p.1], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(p.2).font(.system(size: 76, weight: .black)).italic()
                    .foregroundStyle(.white.opacity(0.12)).lineLimit(1).minimumScaleFactor(0.3)
                    .offset(x: -4, y: -10)
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.2 + " · " + e.displayLevel).font(.system(size: 12, weight: .heavy)).tracking(1).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.2)))
                    Spacer(minLength: 8)
                    if e.isLive {
                        HStack(spacing: 8) {
                            LiveDot(size: 12)
                            Text("Live Now").font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                    } else if e.isEnded {
                        Label("Event Ended", systemImage: "flag.checkered").font(.system(size: 26, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white).frame(maxWidth: .infinity)
                    } else if n == 0 {
                        Text("Starts Today").font(.system(size: 28, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white).frame(maxWidth: .infinity)
                    } else {
                        HStack(spacing: 10) {
                            digit(n / 30, String(localized: "MO")); digit((n % 30) / 7, String(localized: "WK")); digit((n % 30) % 7, String(localized: "DAY"))
                        }
                    }
                }
                .padding(12)
            }
            .frame(height: 124)
            .saturation(e.isEnded ? 0 : 1)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if e.isLive { LivePill().padding(10) } else if e.isEnded { EndedPill().padding(10) }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(e.displayName).font(.headline).lineLimit(2).foregroundStyle(e.isEnded ? Color.secondary : Color.primary)
                Text([e.displayCity, e.displayLevel].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                if !e.displayDivs.isEmpty { Text(e.displayDivs).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if e.isLive, let note = e.liveNote {
                    Text(note).font(.caption.bold()).foregroundStyle(Color(hex: 0xff3b30))
                } else if !e.isEnded {
                    Text(e.timeText).font(.caption.bold()).foregroundStyle(Brand.pink)
                }
            }
            .padding(.horizontal, 4)

            if e.isLive, let u = e.liveURL, URL(string: u) != nil {
                Button { Haptic.tap(.medium); Race.openRaceURL(u, race: e, openURL) } label: {
                    Label("Watch Live", systemImage: "play.fill").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(.white).background(Capsule().fill(Color(hex: 0xff3b30)))
                }
                .buttonStyle(.plain)
            }
            if e.isEnded {
                HStack(spacing: 8) {
                    if let u = e.replayURL, URL(string: u) != nil {
                        small(String(localized: "Replay"), "play.fill") { Race.openRaceURL(u, race: e, openURL) }
                    }
                    if let u = e.pageURL, URL(string: u) != nil {
                        small(String(localized: "Official Site"), "link") { Race.openRaceURL(u, race: e, openURL) }
                    }
                }
            } else {
            HStack(spacing: 8) {
                Button {
                    store.toggleFollow(e); Haptic.tap(.medium)
                    if !followed { checkPermission() }
                } label: {
                    Label(followed ? String(localized: "Following") : String(localized: "Follow"), systemImage: followed ? "bell.fill" : "bell")
                        .symbolEffect(.bounce, value: followed)
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(followed ? Brand.ink : Color.primary)
                        .background { if followed { Capsule().fill(Brand.gradient) } else { Capsule().fill(Color(.tertiarySystemFill)) } }
                }
                .buttonStyle(.plain)
                if AppLang.isChinese {
                    if e.isWorld {
                        if let u = e.url, let url = URL(string: u) {
                            Button { openURL(url) } label: {
                                Label("Official Site", systemImage: "globe").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                                    .foregroundStyle(.white).background(Capsule().fill(Color.blue))
                            }
                            .buttonStyle(.plain)
                        }
                    } else if !e.isLive {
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
                    } else if !e.isLive, let yt = Race.youtubeSearchURL(for: e) {
                        Button { openURL(yt) } label: {
                            Label("YouTube", systemImage: "play.rectangle.fill").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(.white).background(Capsule().fill(Color(hex: 0xff0000)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 8) {
                small(String(localized: "Add to Calendar"), "calendar.badge.plus") { addCal = true }
                if AppLang.isChinese {
                    if !e.isWorld, let u = e.pageURL, URL(string: u) != nil {
                        small(String(localized: "Official Site"), "link") { Race.openRaceURL(u, race: e, openURL) }
                    }
                } else if e.isWorld, !e.isLive, let yt = Race.youtubeSearchURL(for: e) {
                    small("YouTube", "play.rectangle.fill") { openURL(yt) }
                } else if !e.isWorld, let u = e.url, let url = URL(string: u) {
                    small(String(localized: "Official Site"), "link") { openURL(url) }
                }
            }
            }
        }
        .card()
        .sheet(isPresented: $addCal) { CalendarAdd(e: e).ignoresSafeArea() }
        .alert("Notifications Disabled", isPresented: $denied) {
            Button("Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
            Button("Not Now", role: .cancel) {}
        } message: { Text("Enable notifications for X Training to get timely reminders for followed races.") }
    }

    private func digit(_ v: Int, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(String(format: "%02d", min(v, 99)))
                .font(.system(size: 26, weight: .black, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.28)))
                .overlay { Rectangle().fill(.black.opacity(0.35)).frame(height: 2) }
            Text(label).font(.system(size: 12, weight: .heavy)).tracking(3).foregroundStyle(.white.opacity(0.85))
        }
    }

    private func small(_ t: String, _ icon: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Label(t, systemImage: icon).font(.caption.bold()).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(Capsule().fill(Color(.quaternarySystemFill)))
        }
        .buttonStyle(.plain)
    }

    private func checkPermission() {
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            let s = await UNUserNotificationCenter.current().notificationSettings()
            if s.authorizationStatus == .denied { denied = true }
        }
    }

    private func douyin() { Race.openDouyin(e, openURL) }
}


// 直播 / 已结束 小标签
struct LiveDot: View {
    var size: CGFloat = 8
    @State private var on = false
    var body: some View {
        Circle().fill(Color(hex: 0xff3b30)).frame(width: size, height: size)
            .background(Circle().fill(Color(hex: 0xff3b30).opacity(0.3)).scaleEffect(on ? 2.2 : 1).opacity(on ? 0 : 1))
            .onAppear { withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { on = true } }
    }
}

struct LivePill: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(.white).frame(width: 7, height: 7).opacity(on ? 0.35 : 1)
            Text("Live").font(.system(size: 12, weight: .heavy))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(Color(hex: 0xff3b30)))
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { on = true } }
    }
}

struct EndedPill: View {
    var text: String = String(localized: "Ended")
    var body: some View {
        Text(text).font(.system(size: 12, weight: .heavy)).foregroundStyle(Color(hex: 0xbbbbbb))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Color(hex: 0x3a3a3c)))
    }
}
