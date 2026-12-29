import SwiftUI
import PhotosUI
import MapKit
import CoreLocation

// MARK: - 健身房主页：圆形大头像、打卡人数、最近在这练的人、大家传的照片
struct GymPage: View {
    var gymID: String
    @EnvironmentObject var store: Store
    @ObservedObject private var gs = GymStore.shared
    @State private var item: PhotosPickerItem? = nil
    @State private var uploading = false
    @State private var toast = ""
    @State private var big: String? = nil
    @State private var showPhotoPicker = false
    @State private var askConsentFor: PendingAction? = nil
    @State private var reportTarget: UGCReportTarget? = nil
    @State private var actionPerson: GymPerson? = nil
    @State private var loadTried = false

    private enum PendingAction { case checkin, photo }

    private var g: GymInfo? { gs.gym(gymID) }

    var body: some View {
        ScrollView {
            if let g {
                VStack(spacing: 14) {
                    VStack(spacing: 6) {
                        GymAvatar(url: g.cover, seed: g.id, size: 118, ring: true)
                        Text(g.name).font(.system(size: 24, weight: .heavy)).multilineTextAlignment(.center).padding(.top, 6)
                        let creatorLabel = (g.by.isEmpty || gs.isBlocked(g.uid)) ? "" : String(localized: "Added by @\(g.by)")
                        Text([DataVocab.city(g.city), creatorLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        stat("\(g.total)", String(localized: "Check-ins"))
                        stat("\(g.week)", String(localized: "This Week"))
                        stat(g.top.first.map { Parts.display($0) } ?? "—", String(localized: "Top Muscle"))
                    }
                    if AppLang.isChinese, let dy = g.dy?.trimmingCharacters(in: .whitespacesAndNewlines), !dy.isEmpty {
                        GymDouyinCard(g: g, dy: dy)
                    }
                    GymLocationBox(g: g)
                    card(String(localized: "Recent Lifters"), note: String(localized: "Public only")) {
                        let visiblePeople = g.recent.filter { !gs.isBlocked($0.uid) }
                        if visiblePeople.isEmpty {
                            Text("No public check-ins yet").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(visiblePeople, id: \.uid) { p in
                                        let isMe = gs.isMe(p.uid)
                                        VStack(spacing: 3) {
                                            PersonDot(nick: p.nick, uid: p.uid, size: 48)
                                            Text(isMe ? String(localized: "Me") : p.nick).font(.caption).lineLimit(1).frame(maxWidth: 56)
                                            Text(p.parts.isEmpty ? when(p.t) : DataVocab.partsJoined(p.parts, separator: "·")).font(.system(size: 12, weight: .bold)).foregroundStyle(Brand.pink).lineLimit(1)
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if !isMe { actionPerson = p }
                                        }
                                        .contextMenu {
                                            if !isMe {
                                                Button {
                                                    reportTarget = UGCReportTarget(targetType: "user", targetId: p.uid, label: p.nick.isEmpty ? String(localized: "User") : p.nick)
                                                } label: { Label("Report", systemImage: "exclamationmark.bubble") }
                                                Button(role: .destructive) {
                                                    gs.blockUser(uid: p.uid, nick: p.nick)
                                                    show(String(localized: "User blocked"))
                                                } label: { Label("Block User", systemImage: "person.slash") }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    card(String(localized: "Gym Photos"), note: String(localized: "Community · Reviewed")) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(g.photos, id: \.self) { u in
                                    GymAvatar(url: u, seed: g.id, size: 62)
                                        .onTapGesture { big = u }
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                reportTarget = UGCReportTarget(targetType: "photo", targetId: u, label: String(localized: "\(g.name) Photo"))
                                            } label: { Label("Report Photo", systemImage: "exclamationmark.bubble") }
                                        }
                                }
                                ForEach(Array((gs.myUploads[g.id] ?? []).enumerated()), id: \.offset) { _, d in
                                    GymAvatar(url: nil, seed: g.id, size: 62, local: d).overlay(alignment: .bottom) { pendingBadge }
                                }
                                ForEach(g.pending.filter { gs.isMe($0.uid) && (gs.myUploads[g.id] ?? []).isEmpty }, id: \.url) { p in
                                    GymAvatar(url: p.url, seed: g.id, size: 62).overlay(alignment: .bottom) { pendingBadge }
                                }
                                Button {
                                    if UGCConsent.agreed { showPhotoPicker = true } else { askConsentFor = .photo }
                                } label: {
                                    Circle().strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [4, 3])).foregroundStyle(Color(.tertiaryLabel))
                                        .frame(width: 62, height: 62)
                                        .overlay { if uploading { ProgressView() } else { VStack(spacing: 1) { Image(systemName: "plus"); Text("Add Photo").font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.7) }.foregroundStyle(.secondary) } }
                                }
                                .buttonStyle(.plain)
                                .disabled(uploading)
                            }
                            .padding(.vertical, 4)
                        }
                        Text("The first photo becomes the gym avatar. Later photos are reviewed before appearing.").font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        if UGCConsent.agreed { checkinHere(g) } else { askConsentFor = .checkin }
                    } label: {
                        Text("Check In Here Today").font(.headline).foregroundStyle(Brand.ink)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.gradient))
                    }
                    .buttonStyle(PressScale())
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            } else if gs.loading || (!loadTried && !DemoMode.active) {
                ProgressView().padding(.top, 120)
                    .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Couldn't open right now. Please try again later.")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    GlassCapsuleButton(String(localized: "Retry"), tint: Theme.accent, weight: .semibold, height: 38) {
                        Task {
                            loadTried = false
                            await gs.refresh(force: true)
                            loadTried = true
                        }
                    }
                }
                .padding(.top, 120)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .preferredColorScheme(nil)
        .task(id: gymID) {
            if gs.gym(gymID) == nil {
                await gs.refresh()
            }
            loadTried = true
        }
        .toolbar {
            if let g {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            reportTarget = UGCReportTarget(targetType: "gym", targetId: g.id, label: g.name)
                        } label: {
                            Label("Report", systemImage: "exclamationmark.bubble")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $item, matching: .images)
        .overlay(alignment: .top) {
            if !toast.isEmpty {
                Text(toast).font(.subheadline.bold()).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 8).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: Binding(get: { big.map(StrID.init) }, set: { big = $0?.id })) { s in
            NavigationStack {
                CachedAsyncImage(url: URL(string: GymAPI.img(s.id)), maxPointSize: 800) { img in
                    img.resizable().scaledToFit()
                } placeholder: {
                    ProgressView()
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.ignoresSafeArea())
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { big = nil } }
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button(role: .destructive) {
                                    let photoURL = s.id
                                    let gymName = g?.name ?? ""
                                    big = nil
                                    reportTarget = UGCReportTarget(targetType: "photo", targetId: photoURL, label: String(localized: "\(gymName) Photo"))
                                } label: {
                                    Label("Report Photo", systemImage: "exclamationmark.bubble")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $reportTarget) { target in
            ReportSheet(target: target) { msg in show(msg) }
        }
        .sheet(isPresented: Binding(get: { askConsentFor != nil }, set: { if !$0 { askConsentFor = nil } })) {
            CommunityGuidelinesSheet(onAgree: {
                let act = askConsentFor
                askConsentFor = nil
                switch act {
                case .checkin: if let g { checkinHere(g) }
                case .photo: showPhotoPicker = true
                case nil: break
                }
            }, onCancel: { askConsentFor = nil })
        }
        .confirmationDialog(actionPerson?.nick ?? "", isPresented: Binding(get: { actionPerson != nil }, set: { if !$0 { actionPerson = nil } }), titleVisibility: .visible) {
            if let p = actionPerson {
                Button("Report") {
                    actionPerson = nil
                    reportTarget = UGCReportTarget(targetType: "user", targetId: p.uid, label: p.nick.isEmpty ? String(localized: "User") : p.nick)
                }
                Button("Block User", role: .destructive) {
                    gs.blockUser(uid: p.uid, nick: p.nick)
                    actionPerson = nil
                    show(String(localized: "User blocked"))
                }
            }
            Button("Cancel", role: .cancel) { actionPerson = nil }
        }
        .onChange(of: item) { _, it in
            guard let it else { return }
            Task {
                uploading = true; defer { uploading = false; item = nil }
                guard let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) else { return }
                let ok = await gs.upload(photo: img, gym: gymID)
                show(ok ? String(localized: "Uploaded. It will appear after review.") : String(localized: "Upload failed. Check your connection and try again."))
                if ok { await gs.refresh(force: true) }
            }
        }
        .refreshable { await gs.refresh(force: true) }
    }

    private var pendingBadge: some View {
        Text("In Review").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 4).background(Capsule().fill(Color.orange)).offset(y: 4)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 19, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func card<C: View>(_ title: String, note: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            content()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func when(_ t: Double) -> String {
        let d = Date().timeIntervalSince1970 - t / 1000
        return d < 3600 ? String(localized: "Just now") : d < 86400 ? String(localized: "\(Int(d / 3600))h ago") : String(localized: "\(Int(d / 86400))d ago")
    }

    private func show(_ s: String) {
        withAnimation(.snappy) { toast = s }
        Task { try? await Task.sleep(for: .seconds(2.2)); withAnimation(.snappy) { toast = "" } }
    }

    // 今天练过就带上部位；还没练也能先打卡
    private func checkinHere(_ g: GymInfo) {
        let rawNick = store.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawNick.isEmpty && !NickFilter.isValidNickname(rawNick) {
            show(String(localized: "Nickname is not allowed. Please change it."))
            return
        }
        Haptic.success()
        if !gs.isPublic { gs.isPublic = true }
        let ws = store.todays
        let parts = Parts.all.filter { p in ws.contains { $0.parts.contains(p) } }
        if var w = ws.max(by: { $0.createdAt < $1.createdAt }) {
            w.gym = g.ref; store.upsert(w)
            gs.checkin(workoutID: w.id, gym: g.ref, parts: parts, date: Day.today)
        } else {
            gs.checkin(workoutID: "gym-" + Day.today, gym: g.ref, parts: [], date: Day.today)
        }
        show(String(localized: "Checked in ✓"))
    }
}

// 健身房关联的抖音主页（只有后台填了 dy 才显示）
struct GymDouyinCard: View {
    var g: GymInfo
    var dy: String

    static func formatFollowers(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1f 万", Double(count) / 10_000.0)
        }
        return "\(max(0, count))"
    }

    static func subtitle(dyn: String?, dyf: Int?) -> String {
        let raw = (dyn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let name = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        guard !name.isEmpty else { return "点开看看" }
        if let dyf, dyf > 0 {
            return "@\(name) · \(formatFollowers(dyf)) 粉丝"
        }
        return "@\(name)"
    }

    var body: some View {
        Button { openDouyin() } label: {
            HStack(spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: AppLang.isChinese ? "抖音主页" : "Douyin profile").font(.subheadline.bold()).foregroundStyle(.primary)
                    Text(Self.subtitle(dyn: g.dyn, dyf: g.dyf))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Text(verbatim: AppLang.isChinese ? "打开" : "Open")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Capsule().fill(Brand.pink))
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(Text(verbatim: AppLang.isChinese ? "抖音主页" : "Douyin profile"))
    }

    @ViewBuilder private var avatar: some View {
        let fallback = GymAvatar(url: g.cover, seed: g.id, size: 40)
        if let dya = g.dya?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dya.isEmpty,
           let u = URL(string: GymAPI.img(dya)) {
            CachedAsyncImage(url: u, maxPointSize: 60) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                fallback
            }
            .frame(width: 40, height: 40)
            .clipShape(Circle())
        } else {
            fallback
        }
    }

    private func openDouyin() {
        Haptic.tap()
        let fallbackName: String? = {
            let cleanDyn = (g.dyn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return cleanDyn.isEmpty ? g.name : cleanDyn
        }()
        DouyinLink.open(raw: dy, uid: g.dyuid, name: fallbackName)
    }
}

// 健身房位置：大家都能看，能导航（高德 / 苹果地图），位置不准可以纠正
struct GymLocationBox: View {
    var g: GymInfo
    @ObservedObject private var gs = GymStore.shared
    @State private var address = ""
    @State private var askNav = false
    @State private var fixing = false
    @State private var copied = false
    private var coord: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: g.lat, longitude: g.lon) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Gym Location").font(.subheadline.bold())
                Spacer()
                Button("Fix Location") { fixing = true }.font(.caption).foregroundStyle(.secondary)
            }
            GymMapPreview(coord: coord, cover: g.cover, seed: g.id)
                .frame(height: 170).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(address.isEmpty ? (g.city.isEmpty ? String(localized: "Looking up address...") : DataVocab.city(g.city)) : address).font(.subheadline)
                if let d = gs.distance(g.lat, g.lon) { Text("\(fmtDist(d)) away").font(.caption).foregroundStyle(.secondary) }
            }
            HStack(spacing: 8) {
                Button { askNav = true } label: {
                    Text("Directions").font(.subheadline.bold()).foregroundStyle(Brand.ink)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.gradient))
                }
                Button {
                    UIPasteboard.general.string = [g.name, address.isEmpty ? DataVocab.city(g.city) : address].filter { !$0.isEmpty }.joined(separator: " ")
                    Haptic.success(); copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                } label: {
                    Text(copied ? String(localized: "Copied ✓") : String(localized: "Copy Address")).font(.subheadline.bold()).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill)))
                }
            }
            .buttonStyle(PressScale())
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        .confirmationDialog("Open in Maps", isPresented: $askNav, titleVisibility: .visible) {
            if AppLang.isChinese {
                Button(String("高德地图")) { openAmap() }
                Button("Apple Maps") { openApple() }
            } else {
                Button("Apple Maps") { openApple() }
                Button("Google Maps") { openGoogleMaps() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $fixing) { GymFixSheet(g: g) }
        .task(id: g.id) {
            let l = CLLocation(latitude: g.lat, longitude: g.lon)
            if let p = try? await CLGeocoder().reverseGeocodeLocation(l).first {
                let parts = AppLang.isChinese
                    ? [p.administrativeArea, p.locality, p.subLocality, p.thoroughfare, p.subThoroughfare]
                    : [p.subThoroughfare, p.thoroughfare, p.locality, p.administrativeArea]
                address = parts.compactMap { $0 }
                    .reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
                    .joined(separator: AppLang.isChinese ? "" : ", ")
            }
        }
    }

    private func openAmap() {
        let name = g.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        // 坐标已经是国内地图坐标（dev=0 不再偏移）
        if let u = URL(string: "iosamap://path?sourceApplication=XTraining&dlat=\(g.lat)&dlon=\(g.lon)&dname=\(name)&dev=0&t=0"), UIApplication.shared.canOpenURL(u) {
            UIApplication.shared.open(u)
        } else if let w = URL(string: "https://uri.amap.com/marker?position=\(g.lon),\(g.lat)&name=\(name)&coordinate=gaode&callnative=1") {
            UIApplication.shared.open(w)
        }
    }
    private func openGoogleMaps() {
        let q = g.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let u = URL(string: "comgooglemaps://?q=\(g.lat),\(g.lon)(\(q))"), UIApplication.shared.canOpenURL(u) {
            UIApplication.shared.open(u)
        } else if let w = URL(string: "https://www.google.com/maps/search/?api=1&query=\(g.lat),\(g.lon)") {
            UIApplication.shared.open(w)
        }
    }
    private func openApple() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coord))
        item.name = g.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}

// 纠正位置：拖地图对准健身房门口。添加的人改了直接生效，其他人改了后台确认
struct GymFixSheet: View {
    var g: GymInfo
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var gs = GymStore.shared
    @State private var center: CLLocationCoordinate2D? = nil
    @State private var sending = false
    @State private var msg = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                GymMapPicker(center: $center, start: CLLocationCoordinate2D(latitude: g.lat, longitude: g.lon))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(msg.isEmpty ? String(localized: "Drag the map to place the pin at the entrance of \(g.name)") : msg).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .navigationTitle("Fix Gym Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending { ProgressView() } else {
                        Button("Submit") {
                            guard let c = center else { return }
                            Task {
                                sending = true; defer { sending = false }
                                var city = g.city
                                if let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude)).first { city = p.locality ?? p.administrativeArea ?? city }
                                if await GymAPI.fix(gym: g.id, uid: gs.uid, lat: c.latitude, lon: c.longitude, city: city) {
                                    Haptic.success(); await gs.refresh(); dismiss()
                                } else { msg = String(localized: "Submission failed. Check your connection and try again.") }
                            }
                        }.bold()
                    }
                }
            }
        }
    }
}
