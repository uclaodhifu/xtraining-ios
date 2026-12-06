import SwiftUI
import SafariServices

// MARK: - 法律与支持链接

enum LegalLinks {
    static var privacyURL: URL {
        URL(string: "https://xtraining-events.vercel.app/privacy.html")!
    }
    static var supportURL: URL {
        URL(string: "https://xtraining-events.vercel.app/support.html")!
    }
}

struct SafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - 昵称与健身房名称敏感词过滤（与服务端 _moderation.js 对齐）

enum NickFilter {
    private static let urlRegex = try? NSRegularExpression(
        pattern: #"(?:https?://|www\.|[a-z0-9-]+\.(?:com|cn|net|org|io|vip|xyz|top|cc|tv|me|app|gg|info|biz|shop|site|online|club|icu|work)\b|t\.me/|wa\.me/)"#,
        options: [.caseInsensitive]
    )
    private static let phoneRegex = try? NSRegularExpression(
        pattern: #"(?:\+?\d[\s\-._]*){7,}"#
    )
    private static let contactRegex = try? NSRegularExpression(
        pattern: #"(?:加[v微]|微[信x信号]|vx|wx|wechat|扣扣|qq号?|电报|telegram|tg群|代购|兼职|刷单|办证|贷款|博彩|赌博|菠菜|裸聊|约炮|色情|av女|成人视频|卖片|看片|招嫖|一夜情|迷药|枪支|冰毒|海洛因|大麻|毒品|代孕|发票代开)"#,
        options: [.caseInsensitive]
    )

    private static let cjkBadWords: [String] = [
        "操你", "草泥马", "艹你", "肏", "傻逼", "沙比", "煞笔", "傻b", "妈逼", "妈的", "他妈", "你妈死", "死全家",
        "尼玛", "操蛋", "滚蛋", "去死", "婊子", "贱人", "贱货", "骚货", "荡妇", "妓女", "鸡巴", "几把", "屌",
        "逼养", "阳痿", "口交", "肛交", "性交", "做爱", "强奸", "轮奸", "乱伦", "嫖娼", "卖淫", "自慰", "阴茎", "阴道",
        "奶子", "乳交", "裸照", "色情", "黄片", "毛片", "约炮", "一夜情", "法轮功", "纳粹", "希特勒", "恐怖袭击",
    ]
    private static let asciiBadWords: [String] = [
        "sb", "jb", "av",
        "fuck", "shit", "bitch", "cunt", "asshole", "bastard", "dick", "pussy", "whore", "slut",
        "porn", "hentai", "nude", "xxx", "sexchat", "onlyfans", "nigger", "faggot", "retard", "nazi", "hitler", "rape",
    ]

    static func containsBadContent(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return false }
        let range = NSRange(s.startIndex..., in: s)
        if urlRegex?.firstMatch(in: s, range: range) != nil { return true }
        if phoneRegex?.firstMatch(in: s, range: range) != nil { return true }
        if contactRegex?.firstMatch(in: s, range: range) != nil { return true }

        let lower = s.lowercased()
        let stripped = lower.unicodeScalars.filter { !CharacterSet.punctuationCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.symbols.contains($0) }
        let compact = String(String.UnicodeScalarView(stripped))

        for w in cjkBadWords {
            if lower.contains(w) || compact.contains(w) { return true }
        }
        for w in asciiBadWords {
            if w.count <= 3 {
                if let re = try? NSRegularExpression(pattern: "(^|[^a-z0-9])\(w)([^a-z0-9]|$)", options: [.caseInsensitive]),
                   re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil {
                    return true
                }
            } else if lower.contains(w) || compact.contains(w) {
                return true
            }
        }
        return false
    }

    static func isValidNickname(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 1, s.count <= 16 else { return false }
        return !containsBadContent(s)
    }

    static func isValidGymName(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 1, s.count <= 40 else { return false }
        return !containsBadContent(s)
    }
}

// MARK: - 社区规则同意状态与 Sheet（审核规则 1.2）

enum UGCConsent {
    static let key = "xt.ugcAgreed"
    static var agreed: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

struct CommunityGuidelinesSheet: View {
    var onAgree: () -> Void
    var onCancel: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var showPrivacy = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "shield.checkered")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Brand.pink)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Brand.pink.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("社区规则").font(.title2.bold())
                        Text("打卡地球公开内容说明").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)

                Text("打卡地球上的昵称、照片和健身房信息对所有人可见。禁止色情、暴力、骚扰、广告、侵犯他人肖像或版权的内容。违规内容会被删除，账号会被停用。你可以随时举报或屏蔽其他用户。")
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                Button { showPrivacy = true } label: {
                    Label("查看隐私政策", systemImage: "hand.raised.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.pink)
                }
                .buttonStyle(.plain)

                Spacer()

                VStack(spacing: 10) {
                    Button {
                        Haptic.success()
                        UGCConsent.agreed = true
                        dismiss()
                        onAgree()
                    } label: {
                        Text("同意并继续")
                            .font(.headline)
                            .foregroundStyle(Brand.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.gradient))
                    }
                    .buttonStyle(PressScale())

                    Button {
                        dismiss()
                        onCancel()
                    } label: {
                        Text("取消")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("社区规则")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showPrivacy) { SafariSheet(url: LegalLinks.privacyURL) }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 举报 Sheet

struct UGCReportTarget: Identifiable, Equatable {
    let id = UUID()
    let targetType: String   // "user" | "photo" | "gym"
    let targetId: String
    let label: String
}

enum ReportReason: String, CaseIterable, Identifiable {
    case porn = "色情低俗"
    case harassment = "骚扰辱骂"
    case spam = "广告"
    case copyright = "侵权"
    case other = "其他"
    var id: String { rawValue }
}

struct ReportSheet: View {
    let target: UGCReportTarget
    var onSubmitted: (String) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var selected: ReportReason = .porn
    @State private var sending = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section("举报对象") {
                    Text(target.label).font(.subheadline).foregroundStyle(.secondary)
                }
                Section("请选择举报原因") {
                    ForEach(ReportReason.allCases) { r in
                        Button {
                            Haptic.tap()
                            selected = r
                        } label: {
                            HStack {
                                Text(r.rawValue).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selected == r ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected == r ? Brand.pink : Color(.tertiaryLabel))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if failed {
                    Section {
                        Text("提交失败，请检查网络后再试一次。").font(.footnote).foregroundStyle(.red)
                    }
                }
                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if sending { ProgressView() } else { Text("提交举报").bold() }
                            Spacer()
                        }
                    }
                    .disabled(sending)
                }
            }
            .navigationTitle("举报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submit() async {
        sending = true; failed = false
        defer { sending = false }
        let ok = await GymAPI.report(uid: GymStore.shared.uid, targetType: target.targetType, targetId: target.targetId, reason: selected.rawValue)
        if ok {
            Haptic.success()
            dismiss()
            onSubmitted("已收到，我们会在 24 小时内处理")
        } else {
            failed = true
        }
    }
}

// MARK: - 已屏蔽的用户列表

struct BlockedUsersView: View {
    @ObservedObject private var gs = GymStore.shared

    private var rows: [(uid: String, nick: String)] {
        gs.blockedUIDs.sorted().map { uid in
            (uid, gs.blockedNames[uid] ?? "已屏蔽用户")
        }
    }

    var body: some View {
        List {
            if rows.isEmpty {
                Text("没有已屏蔽的用户")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(rows, id: \.uid) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.nick).font(.body.bold())
                            Text(String(row.uid.prefix(12))).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("解除屏蔽") {
                            Haptic.tap()
                            gs.unblockUser(row.uid)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.pink)
                    }
                }
            }
        }
        .navigationTitle("已屏蔽的用户")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 「我 → 隐私与数据」分组

struct PrivacyDataSection: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var gs = GymStore.shared
    @State private var safariURL: URL? = nil
    @State private var confirmDeleteGlobe = false
    @State private var confirmEraseLocal = false
    @State private var busy = false
    @State private var alertMsg: String? = nil

    var body: some View {
        MeGroup(header: "隐私与数据", footer: "健康数据仅用于本机展示，不会同步到 iCloud，也不会上传到服务器。") {
            Button { safariURL = LegalLinks.privacyURL } label: {
                HStack {
                    Label("隐私政策", systemImage: "hand.raised.fill").foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
                }
                .meRow().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            MeDivider()
            Button { safariURL = LegalLinks.supportURL } label: {
                HStack {
                    Label("技术支持", systemImage: "questionmark.circle").foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
                }
                .meRow().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            MeDivider()
            MeNav { BlockedUsersView() } label: {
                HStack {
                    Label("已屏蔽的用户", systemImage: "person.slash")
                    Spacer()
                    if !gs.blockedUIDs.isEmpty {
                        Text("\(gs.blockedUIDs.count)").foregroundStyle(.secondary)
                    }
                }
            }
            MeDivider()
            Button(role: .destructive) { confirmDeleteGlobe = true } label: {
                HStack {
                    Label("删除我在打卡地球上的数据", systemImage: "globe.badge.chevron.backward")
                        .foregroundStyle(.red)
                    Spacer()
                    if busy { ProgressView() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .disabled(busy)
            .meRow()
            MeDivider()
            Button(role: .destructive) { confirmEraseLocal = true } label: {
                Label("清空本机所有数据", systemImage: "trash.fill")
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .meRow()
        }
        .sheet(item: Binding(get: { safariURL.map { IdentURL(url: $0) } }, set: { if $0 == nil { safariURL = nil } })) { item in
            SafariSheet(url: item.url)
        }
        .alert("删除我在打卡地球上的数据？", isPresented: $confirmDeleteGlobe) {
            Button("删除", role: .destructive) { Task { await deleteGlobeData() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("服务器会删除你的昵称、头像、打卡记录和上传的照片（含待审核），之后地球和健身房页上将不再显示你。本机训练记录不受影响。")
        }
        .alert("清空本机所有数据？", isPresented: $confirmEraseLocal) {
            Button("清空", role: .destructive) { eraseAllLocal() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清空这台手机上的所有训练记录、体重、饮食、头像、设置，以及 iCloud 中的同步数据，且无法撤销。")
        }
        .alert(alertMsg ?? "", isPresented: Binding(get: { alertMsg != nil }, set: { if !$0 { alertMsg = nil } })) {
            Button("好") { alertMsg = nil }
        }
    }

    private func deleteGlobeData() async {
        busy = true
        defer { busy = false }
        let ok = await GymAPI.deleteMe(uid: gs.uid)
        if ok {
            gs.resetIdentityAfterDelete()
            Haptic.success()
            alertMsg = "已删除你在打卡地球上的数据"
            await gs.refresh()
        } else {
            alertMsg = "删除失败，请检查网络后再试一次"
        }
    }

    private func eraseAllLocal() {
        store.eraseAllLocalData()
        gs.resetIdentityAfterDelete()
        Haptic.success()
        alertMsg = "已清空本机所有数据"
    }
}

private struct IdentURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
