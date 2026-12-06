import SwiftUI

// MARK: - 训练公开设置（我 → 训练公开设置）

struct TrainingShareView: View {
    @ObservedObject private var gs = GymStore.shared
    private let options: [(Int, String, String)] = [
        (0, "不公开", "地球上不显示你，也看不到练了什么"),
        (1, "只公开部位", "胸 / 肩 / 手臂 这些标签"),
        (2, "公开动作", "部位 + 今天计划的动作和完成进度"),
        (3, "公开动作和重量", "再加上每个动作的重量、次数、组数"),
    ]
    private var current: Int { gs.isPublic ? gs.shareLevel : 0 }
    var body: some View {
        List {
            Section {
                ForEach(options, id: \.0) { o in
                    Button {
                        Haptic.tap()
                        if o.0 == 0 { gs.isPublic = false }
                        else { if !gs.isPublic { gs.isPublic = true }; gs.shareLevel = o.0 }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(o.1).foregroundStyle(.primary)
                                Text(o.2).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: current == o.0 ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(current == o.0 ? Brand.pink : Color(.tertiaryLabel))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("在打卡地球上，别人点你的小人能看到")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("• 体重从不上传。")
                    Text("• 只公开打卡当天的训练，第二天自动隐藏。")
                    Text("• 改完马上生效，已经传上去的内容会按新设置隐藏。")
                    Text("• 选健身房时点「公开到地球 / 只自己看」可以单次关掉。")
                }
                .padding(.top, 4)
            }
        }
        .navigationTitle("训练公开设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 打卡地球：点小人弹出 TA 今天练了什么

struct PersonPick: Identifiable, Equatable {
    var person: GymPerson
    var gym: GymInfo
    var id: String { person.uid + gym.id }
}

struct TodayCard: View {
    var pick: PersonPick
    var me: String
    var onClose: () -> Void
    var onGym: () -> Void
    @State private var item: TodayItem? = nil
    @State private var loading = true
    @State private var reportTarget: UGCReportTarget? = nil
    @State private var alertMsg: String? = nil

    private var p: GymPerson { pick.person }
    private var char: LifterChar { p.uid == me ? .mine : .from(p.a) }
    private var isToday: Bool { Calendar.current.isDateInToday(Date(timeIntervalSince1970: p.t / 1000)) }
    private var when: String {
        let d = Date(timeIntervalSince1970: p.t / 1000), f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = isToday ? "今天 HH:mm" : "M月d日"
        return f.string(from: d) + " 打卡"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Lifter(kind: .wave, char: char, t: 0, size: 40, photo: AvatarCache.shared.face(p, me: me))
                    .frame(width: 48, height: 52)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.nick.isEmpty ? "健身人" : p.nick).font(.headline)
                    Text("\(pick.gym.name) · \(when)").font(.caption).foregroundStyle(Color(hex: 0xa5a8c2)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if p.uid != me {
                    Menu {
                        Button {
                            reportTarget = UGCReportTarget(targetType: "user", targetId: p.uid, label: p.nick.isEmpty ? "用户" : p.nick)
                        } label: { Label("举报", systemImage: "exclamationmark.bubble") }
                        Button(role: .destructive) {
                            GymStore.shared.blockUser(uid: p.uid, nick: p.nick)
                            onClose()
                        } label: { Label("屏蔽此用户", systemImage: "person.slash") }
                    } label: {
                        Image(systemName: "ellipsis").font(.subheadline.bold()).foregroundStyle(Color(hex: 0xa5a8c2)).padding(8)
                    }
                }
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.subheadline.bold()).foregroundStyle(Color(hex: 0xa5a8c2)).padding(8)
                }
            }
            if !p.parts.isEmpty {
                HStack(spacing: 6) {
                    ForEach(p.parts, id: \.self) { x in
                        Text(x).font(.caption.bold()).foregroundStyle(Color(hex: 0xff8fab))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: 0xff5c8a).opacity(0.2)))
                    }
                }
            }
            content
            Button(action: onGym) {
                Text("去健身房主页").font(.subheadline.bold()).foregroundStyle(Color(hex: 0xffd43b))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.08)))
            }
            .buttonStyle(PressScale())
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .task(id: pick.id) {
            loading = true; item = nil
            if isToday, let r = await GymAPI.today(uid: p.uid) { item = r }
            loading = false
        }
        .sheet(item: $reportTarget) { target in
            ReportSheet(target: target) { msg in alertMsg = msg }
        }
        .alert(alertMsg ?? "", isPresented: Binding(get: { alertMsg != nil }, set: { if !$0 { alertMsg = nil } })) {
            Button("好") { alertMsg = nil }
        }
    }

    @ViewBuilder private var content: some View {
        if loading {
            HStack { Spacer(); ProgressView().tint(.white); Spacer() }.padding(.vertical, 8)
        } else if let it = item, !it.ex.isEmpty {
            let done = it.ex.filter { $0.done > 0 }.count
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("今天 \(it.ex.count) 个动作").font(.caption).foregroundStyle(Color(hex: 0xc9cbe0))
                    Spacer()
                    Text("已完成 \(done) / \(it.ex.count)").font(.caption.bold()).foregroundStyle(Color(hex: 0xc9cbe0))
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.1))
                        Capsule().fill(LinearGradient(colors: [Color(hex: 0xff5c8a), Color(hex: 0xffd43b)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * CGFloat(done) / CGFloat(max(1, it.ex.count)))
                    }
                }
                .frame(height: 6)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(it.ex.enumerated()), id: \.offset) { _, x in
                            HStack(spacing: 8) {
                                Image(systemName: x.done > 0 ? "checkmark" : "circle")
                                    .font(.caption.bold()).foregroundStyle(x.done > 0 ? Color(hex: 0x51cf66) : Color(hex: 0x6c6f8a)).frame(width: 16)
                                Text(x.n).font(.subheadline.bold()).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(detail(x)).font(.caption).foregroundStyle(Color(hex: 0xa5a8c2)).lineLimit(1)
                            }
                            .padding(.vertical, 7)
                            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5) }
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
        } else {
            Text(isToday ? "TA 没有公开今天练的具体动作" : "TA 今天还没来练")
                .font(.footnote).foregroundStyle(Color(hex: 0xa5a8c2))
                .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
    }

    private func detail(_ x: TodayEx) -> String {
        if x.done == 0 { return "计划 \(x.plan) 组" }
        if let t = x.top, !t.isEmpty { return x.plan > 1 ? "\(t) · \(x.done) 组" : t }
        return "\(x.done) 组"
    }
}
