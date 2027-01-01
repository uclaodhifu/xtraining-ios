import SwiftUI

// 首页模块：可以开关、拖动排序（「今天练什么」大卡固定在最上面，不在这里）
enum HomeModule: String, CaseIterable, Identifiable {
    case week, today, coach, todo, musicGlobe, race, body, habits, friends, log
    var id: String { rawValue }

    static let defaultOrder: [HomeModule] = [.week, .today, .coach, .todo, .musicGlobe, .race, .body, .habits, .friends, .log]

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .week: return isChinese ? "这周计划" : "This Week"
        case .todo: return isChinese ? "今天还差" : "Left Today"
        case .musicGlobe: return FeatureFlags.homeTopWeatherMood ? (isChinese ? "最爱听" : "Top Track") : (isChinese ? "打卡地球" : "Gym Globe")
        case .today: return isChinese ? "今日训练" : "Today's Training"
        case .coach: return isChinese ? "大队长" : "Coach"
        case .race: return isChinese ? "赛事提醒" : "Race Alerts"
        case .body: return isChinese ? "身体数据" : "Body Stats"
        case .habits: return isChinese ? "习惯打卡" : "Habits"
        case .friends: return isChinese ? "好友" : "Friends"
        case .log: return isChinese ? "训练记录" : "Training Log"
        }
    }

    func note(isChinese: Bool = AppLang.isChinese) -> String? {
        switch self {
        case .today: return isChinese ? "训练页，今天练过才出现" : "Train page, after you train today"
        case .race: return isChinese ? "关注的比赛快开始时出现" : "Shows when a followed race is near"
        case .week, .coach: return isChinese ? "训练页" : "Train page"
        case .todo, .body, .habits: return isChinese ? "身体页" : "Body page"
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .week: return "calendar"
        case .todo: return "checklist"
        case .musicGlobe: return FeatureFlags.homeTopWeatherMood ? "music.note" : "globe.asia.australia"
        case .today: return "checkmark.circle"
        case .coach: return "bubble.left"
        case .race: return "trophy"
        case .body: return "chart.bar"
        case .habits: return "drop"
        case .friends: return "person.2"
        case .log: return "book.closed"
        }
    }

    enum Page { case train, body, elsewhere }

    /// 这块放在哪个标签页；音乐、好友、训练记录在头像页和进步页里固定显示，不能关
    var page: Page {
        switch self {
        case .week, .today, .coach, .race: return .train
        case .todo, .body, .habits: return .body
        case .musicGlobe, .friends, .log: return .elsewhere
        }
    }

    // 这个版本里有没有这个模块（功能开关关掉的不显示，也不出现在编辑页）
    var available: Bool {
        switch self {
        case .coach: return FeatureFlags.coachChat
        case .race: return FeatureFlags.racesTab
        case .habits, .todo: return FeatureFlags.habitTracker
        default: return true
        }
    }
}

enum FriendsCardStyle: String, CaseIterable {
    case list      // 今天谁在练（名字 + 部位 + 健身房）
    case avatars   // 只显示头像
}

enum HomeLayout {
    static let orderKey = "home.layout.order.v2"   // 四个标签改版后重新记，旧设置是给老首页的
    static let hiddenKey = "home.layout.hidden.v2"
    static let friendsStyleKey = "home.friends.style"
    static let friendsCountKey = "home.friends.count"
    static let friendsCountOptions = [2, 3, 5]

    // 存的顺序 → 完整顺序：认不出的丢掉、重复的去掉；
    // 老用户存过顺序且含 musicGlobe 但缺 week/todo 时，把缺的插到 musicGlobe 前面；其余缺失模块补在最后。
    static func order(from raw: String) -> [HomeModule] {
        var seen = Set<HomeModule>()
        var out: [HomeModule] = []
        for s in raw.split(separator: ",") {
            if let m = HomeModule(rawValue: String(s)), seen.insert(m).inserted { out.append(m) }
        }
        if let mgIdx = out.firstIndex(of: .musicGlobe) {
            let legacyNew: [HomeModule] = [.week, .todo].filter { !seen.contains($0) }
            if !legacyNew.isEmpty {
                out.insert(contentsOf: legacyNew, at: mgIdx)
                for m in legacyNew { seen.insert(m) }
            }
        }
        for m in HomeModule.defaultOrder where !seen.contains(m) {
            out.append(m)
        }
        return out
    }

    static func hidden(from raw: String) -> Set<HomeModule> {
        Set(raw.split(separator: ",").compactMap { HomeModule(rawValue: String($0)) })
    }

    static func encode(_ ms: [HomeModule]) -> String { ms.map(\.rawValue).joined(separator: ",") }
    static func encode(_ ms: Set<HomeModule>) -> String { encode(HomeModule.defaultOrder.filter { ms.contains($0) }) }

    // 首页实际要画的模块（按顺序，去掉隐藏的和这个版本没有的）
    static func visible(orderRaw: String, hiddenRaw: String) -> [HomeModule] {
        let h = hidden(from: hiddenRaw)
        return order(from: orderRaw).filter { $0.available && !h.contains($0) }
    }

    static func friendsCount(_ raw: Int) -> Int {
        friendsCountOptions.contains(raw) ? raw : 2
    }
}

// 编辑首页：开关 + 拖动排序 + 好友卡显示内容
struct HomeLayoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(HomeLayout.orderKey) private var orderRaw = ""
    @AppStorage(HomeLayout.hiddenKey) private var hiddenRaw = ""
    @AppStorage(HomeLayout.friendsStyleKey) private var friendsStyle = FriendsCardStyle.list.rawValue
    @AppStorage(HomeLayout.friendsCountKey) private var friendsCount = 2
    @State private var order: [HomeModule] = []
    @State private var hidden: Set<HomeModule> = []

    private var zh: Bool { AppLang.isChinese }

    var body: some View {
        NavigationStack {
            List {
                Section(zh ? "固定在顶部" : "Pinned") {
                    HStack(spacing: 12) {
                        icon("figure.strengthtraining.traditional")
                        Text(zh ? "今天练什么" : "Today's Plan")
                        Spacer()
                        Text(zh ? "始终显示" : "Always").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }

                Section {
                    ForEach(order.filter { $0.available && $0.page == .train }) { m in
                        HStack(spacing: 12) {
                            icon(m.symbol)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title())
                                if let n = m.note() {
                                    Text(n).font(.system(size: 13)).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { !hidden.contains(m) },
                                set: { on in
                                    Haptic.tap()
                                    if on { hidden.remove(m) } else { hidden.insert(m) }
                                    save()
                                }
                            ))
                            .labelsHidden()
                        }
                    }
                    .onMove { from, to in
                        var shown = order.filter { $0.available && $0.page == .train }
                        shown.move(fromOffsets: from, toOffset: to)
                        // 这个版本没有的模块留在原来的相对位置（放到最后）
                        order = shown + order.filter { !$0.available || $0.page != .train }
                        save()
                    }
                } header: {
                    Text(zh ? "模块 · 按住右边拖动排序" : "Modules · Drag to Reorder")
                } footer: {
                    Text(zh ? "身体页的卡片直接在身体页长按排列、隐藏。" : "To rearrange Body cards, touch and hold one on the Body page.")
                }

                Section(zh ? "好友卡显示内容" : "Friends Card") {
                    Picker(zh ? "显示内容" : "Show", selection: $friendsStyle) {
                        Text(zh ? "今天谁在练" : "Who's Training").tag(FriendsCardStyle.list.rawValue)
                        Text(zh ? "只显示头像" : "Avatars Only").tag(FriendsCardStyle.avatars.rawValue)
                    }
                    Picker(zh ? "显示人数" : "People", selection: $friendsCount) {
                        ForEach(HomeLayout.friendsCountOptions, id: \.self) { n in
                            Text(zh ? "\(n) 人" : "\(n)").tag(n)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(zh ? "训练页" : "Train Page").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "恢复默认" : "Reset") {
                        withAnimation {
                            order = HomeModule.defaultOrder
                            hidden = []
                            friendsStyle = FriendsCardStyle.list.rawValue
                            friendsCount = 2
                            save()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.bold() }
            }
            .onAppear {
                order = HomeLayout.order(from: orderRaw)
                hidden = HomeLayout.hidden(from: hiddenRaw)
            }
        }
        .toggleStyle(GreenSwitch())
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    private func save() {
        orderRaw = HomeLayout.encode(order)
        hiddenRaw = HomeLayout.encode(hidden)
    }
}
