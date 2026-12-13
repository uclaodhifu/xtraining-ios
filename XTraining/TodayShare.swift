import SwiftUI

// MARK: - 训练公开设置（我 → 训练公开设置）

struct TrainingShareView: View {
    @ObservedObject private var gs = GymStore.shared
    private var options: [(Int, String, String)] {
        [
            (0, String(localized: "Private"), String(localized: "Hidden on Gym Globe; others won't see your workouts")),
            (1, String(localized: "Muscles Only"), String(localized: "Tags like Chest / Shoulders / Arms")),
            (2, String(localized: "Share Exercises"), String(localized: "Muscles plus today's exercises and progress")),
            (3, String(localized: "Exercises & Weights"), String(localized: "Also includes top weight, reps, and sets")),
        ]
    }
    private var current: Int { gs.isPublic ? gs.shareLevel : 0 }
    var body: some View {
        List {
            if FeatureFlags.gymGlobe {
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
                    Text("What others see when they tap your avatar on Gym Globe")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• Body weight is never uploaded.")
                        Text("• Only today's workout is shared and hides automatically the next day.")
                        Text("• Changes take effect immediately and update anything already shared.")
                        Text("• Tap \"Public on Globe / Only Me\" when picking a gym to toggle per workout.")
                    }
                    .padding(.top, 4)
                }
            } else {
                Section {
                    Text(AppLang.isChinese ? "你的训练记录仅保存在手机本地和你自己的 iCloud 中。" : "Your workouts are stored only on this device and in your personal iCloud.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Workout Sharing")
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
    @ObservedObject private var gs = GymStore.shared
    @State private var item: TodayItem? = nil
    @State private var loading = true
    @State private var reportTarget: UGCReportTarget? = nil
    @State private var alertMsg: String? = nil

    private var p: GymPerson { pick.person }
    private var isMe: Bool { gs.isMe(p.uid) || (!me.isEmpty && p.uid == me) }
    private var char: LifterChar { isMe ? .mine : .from(p.a) }
    private var isToday: Bool { Calendar.current.isDateInToday(Date(timeIntervalSince1970: p.t / 1000)) }
    private var when: String {
        let d = Date(timeIntervalSince1970: p.t / 1000)
        if isToday {
            let t = d.formatted(.dateTime.hour().minute())
            return String(localized: "Checked in today at \(t)")
        } else {
            let day = d.formatted(.dateTime.month(.abbreviated).day())
            return String(localized: "Checked in \(day)")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Lifter(kind: .wave, char: char, t: 0, size: 40, photo: AvatarCache.shared.face(p, isMe: isMe))
                    .frame(width: 48, height: 52)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.nick.isEmpty ? String(localized: "Lifter") : p.nick).font(.headline)
                    Text("\(pick.gym.name) · \(when)").font(.caption).foregroundStyle(Color(hex: 0xa5a8c2)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if !isMe {
                    Menu {
                        Button {
                            reportTarget = UGCReportTarget(targetType: "user", targetId: p.uid, label: p.nick.isEmpty ? String(localized: "User") : p.nick)
                        } label: { Label("Report", systemImage: "exclamationmark.bubble") }
                        Button(role: .destructive) {
                            GymStore.shared.blockUser(uid: p.uid, nick: p.nick)
                            onClose()
                        } label: { Label("Block User", systemImage: "person.slash") }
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
                        Text(Parts.display(x)).font(.caption.bold()).foregroundStyle(Color(hex: 0xff8fab))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: 0xff5c8a).opacity(0.2)))
                    }
                }
            }
            content
            Button(action: onGym) {
                Text("View Gym Page").font(.subheadline.bold()).foregroundStyle(Color(hex: 0xffd43b))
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
            if FeatureFlags.gymGlobe, isToday, let r = await GymAPI.today(uid: p.uid) { item = r }
            loading = false
        }
        .sheet(item: $reportTarget) { target in
            ReportSheet(target: target) { msg in alertMsg = msg }
        }
        .alert(alertMsg ?? "", isPresented: Binding(get: { alertMsg != nil }, set: { if !$0 { alertMsg = nil } })) {
            Button("OK") { alertMsg = nil }
        }
    }

    @ViewBuilder private var content: some View {
        if loading {
            HStack { Spacer(); ProgressView().tint(.white); Spacer() }.padding(.vertical, 8)
        } else if let it = item, !it.ex.isEmpty {
            let done = it.ex.filter { $0.done > 0 }.count
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(it.ex.count) exercises today").font(.caption).foregroundStyle(Color(hex: 0xc9cbe0))
                    Spacer()
                    Text("\(done) / \(it.ex.count) done").font(.caption.bold()).foregroundStyle(Color(hex: 0xc9cbe0))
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
                                Text(DataVocab.exercise(x.n)).font(.subheadline.bold()).lineLimit(1)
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
            Text(isToday ? String(localized: "Workout details are not public") : String(localized: "No workout logged today yet"))
                .font(.footnote).foregroundStyle(Color(hex: 0xa5a8c2))
                .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
    }

    private func formatTop(_ raw: String) -> String {
        if AppLang.isChinese { return raw }
        return raw
            .replacingOccurrences(of: " 分钟", with: " min")
            .replacingOccurrences(of: " 次", with: " reps")
    }

    private func detail(_ x: TodayEx) -> String {
        if x.done == 0 { return String(localized: "\(x.plan) sets planned") }
        if let raw = x.top, !raw.isEmpty {
            let t = formatTop(raw)
            return x.plan > 1 ? String(localized: "\(t) · \(x.done) sets") : t
        }
        return String(localized: "\(x.done) sets")
    }
}
