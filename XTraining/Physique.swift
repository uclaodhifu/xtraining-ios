import SwiftUI
import PhotosUI

// 备赛体态照：按日期存在本机（App 文档目录），不上传；选两张左右或拖动对比
struct BodyPhoto: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Day.today
    var pose = "正面"
    var note = ""
}

@MainActor
final class PhotoStore: ObservableObject {
    static let shared = PhotoStore()
    static let poses = ["正面", "侧面", "背面", "规定动作"]
    static func poseName(_ raw: String) -> String {
        switch raw {
        case "正面": return String(localized: "Front")
        case "侧面": return String(localized: "Side")
        case "背面": return String(localized: "Rear")
        case "规定动作": return String(localized: "Mandatory")
        default: return raw
        }
    }
    @Published var list: [BodyPhoto] = UserDefaults.standard.data(forKey: "xt.bodyPhotos")
        .flatMap { try? JSONDecoder().decode([BodyPhoto].self, from: $0) } ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "xt.bodyPhotos") }
    }
    private var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("physique", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    func url(_ p: BodyPhoto) -> URL { dir.appendingPathComponent(p.id.uuidString + ".jpg") }
    func image(_ p: BodyPhoto) -> UIImage? { UIImage(contentsOfFile: url(p).path) }

    func add(_ data: Data, date: String, pose: String) {
        guard let ui = UIImage(data: data) else { return }
        // 长边缩到 1600，省空间
        let k = min(1, 1600 / max(ui.size.width, ui.size.height))
        let size = CGSize(width: ui.size.width * k, height: ui.size.height * k)
        let small = UIGraphicsImageRenderer(size: size).image { _ in ui.draw(in: CGRect(origin: .zero, size: size)) }
        let p = BodyPhoto(date: date, pose: pose)
        try? small.jpegData(compressionQuality: 0.85)?.write(to: url(p))
        list.append(p)
    }
    func delete(_ p: BodyPhoto) {
        try? FileManager.default.removeItem(at: url(p))
        list.removeAll { $0.id == p.id }
    }
}

// 抖音风格配色：黑底 + 青色 + 洋红
enum TT {
    static let cyan = Color(hex: 0x25F4EE)
    static let red = Color(hex: 0xFE2C55)
    static let bg = Color(hex: 0x000000)
    static let card = Color(hex: 0x161823)
}
// 字后面一层青、一层红错位，像抖音的“故障”效果
struct Glitch: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(content.foregroundStyle(TT.cyan).offset(x: -1.5, y: -1))
            .background(content.foregroundStyle(TT.red).offset(x: 1.5, y: 1))
    }
}

struct PhysiqueView: View {
    @ObservedObject private var st = PhotoStore.shared
    @ObservedObject private var ps = PrepStore.shared
    @State private var picks: [PhotosPickerItem] = []
    @State private var addDate = Date()
    @State private var addPose = "正面"
    @State private var pose = "全部"
    @State private var selected: [UUID] = []
    @State private var comparing = false
    @State private var viewing: BodyPhoto? = nil

    private var shown: [BodyPhoto] {
        st.list.filter { pose == "全部" || $0.pose == pose }.sorted { $0.date > $1.date }
    }
    private var groups: [(String, [BodyPhoto])] {
        Dictionary(grouping: shown, by: \.date).sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // 加照片
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        DatePicker("Photo Date", selection: $addDate, in: ...Date(), displayedComponents: .date)
                    }
                    Picker("Pose", selection: $addPose) { ForEach(PhotoStore.poses, id: \.self) { Text(PhotoStore.poseName($0)).tag($0) } }
                        .pickerStyle(.segmented)
                    PhotosPicker(selection: $picks, maxSelectionCount: 6, matching: .images) {
                        Label("Add from Photos", systemImage: "photo.badge.plus").font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 12).fill(TT.red))
                    }
                    Text("Photos stay on this device and are never uploaded.").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TT.card))

                // 筛选
                Picker("Pose", selection: $pose) {
                    Text("All").tag("全部")
                    ForEach(PhotoStore.poses, id: \.self) { Text(PhotoStore.poseName($0)).tag($0) }
                }
                .pickerStyle(.segmented)

                if st.list.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "figure.arms.open").font(.largeTitle).foregroundStyle(.white).modifier(Glitch())
                        Text("Take photos weekly at the same time and lighting to clearly track your prep progress.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(TT.card))
                } else {
                    Text(selected.count == 2 ? String(localized: "2 photos selected — tap Compare below") : String(localized: "Tap 2 photos to compare")).font(.caption).foregroundStyle(.secondary)
                }

                ForEach(groups, id: \.0) { d, ps in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(Day.label(d)).font(.headline.weight(.heavy)).modifier(Glitch())
                            if let c = contestLeft(d) { Text(c).font(.caption.bold()).foregroundStyle(TT.cyan) }
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(ps) { p in thumb(p) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 90)
        }
        .background(TT.bg)
        .tint(TT.red)
        .preferredColorScheme(.dark)
        .navigationTitle("Physique Compare")
        .safeAreaInset(edge: .bottom) {
            if selected.count == 2 {
                Button { comparing = true } label: {
                    Label("Compare Selected", systemImage: "rectangle.split.2x1").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52).foregroundStyle(.white)
                        .background(RoundedRectangle(cornerRadius: 14).fill(TT.red))
                        .shadow(color: TT.red.opacity(0.5), radius: 12, y: 4)
                }
                .padding(.horizontal, 16).padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selected.count)
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for it in items {
                    if let d = try? await it.loadTransferable(type: Data.self) { st.add(d, date: Day.str(addDate), pose: addPose) }
                }
                picks = []
                Haptic.success()
            }
        }
        .fullScreenCover(isPresented: $comparing) {
            let two = selected.compactMap { id in st.list.first { $0.id == id } }.sorted { $0.date < $1.date }
            if two.count == 2 { PhotoCompare(a: two[0], b: two[1]) }
        }
        .fullScreenCover(item: $viewing) { p in PhotoViewer(p: p) }
    }

    private func contestLeft(_ d: String) -> String? {
        guard !ps.plan.contest.isEmpty else { return nil }
        let n = Day.between(d, ps.plan.contest)
        return n > 0 ? String(localized: "\(n)d out") : n == 0 ? String(localized: "Show Day") : nil
    }

    private func thumb(_ p: BodyPhoto) -> some View {
        let on = selected.contains(p.id)
        return Button {
            Haptic.tap()
            if on { selected.removeAll { $0 == p.id } }
            else { selected.append(p.id); if selected.count > 2 { selected.removeFirst() } }
        } label: {
            Color.clear.aspectRatio(3 / 4, contentMode: .fit)
                .overlay {
                    if let ui = st.image(p) { Image(uiImage: ui).resizable().scaledToFill() } else { Color.gray.opacity(0.2) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text(PhotoStore.poseName(p.pose)).font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3).background(Capsule().fill(.black.opacity(0.45))).padding(6)
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(on ? TT.red : .white).shadow(radius: 2).padding(6)
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? TT.red : .clear, lineWidth: 3))
                .shadow(color: on ? TT.cyan.opacity(0.6) : .clear, radius: 6, x: -2, y: -2)
        }
        .buttonStyle(PressScale())
        .contextMenu {
            Button("View Full Size") { viewing = p }
            Menu("Change Pose") { ForEach(PhotoStore.poses, id: \.self) { o in Button(PhotoStore.poseName(o)) { if let i = st.list.firstIndex(where: { $0.id == p.id }) { st.list[i].pose = o } } } }
            Button("Delete", role: .destructive) { selected.removeAll { $0 == p.id }; st.delete(p) }
        }
    }
}

// 两张对比：拖动中间的线左右看，或者并排看
struct PhotoCompare: View {
    @Environment(\.dismiss) private var dismiss
    let a: BodyPhoto, b: BodyPhoto
    @State private var split: CGFloat = 0.5
    @State private var sideBySide = false

    var body: some View {
        let ia = PhotoStore.shared.image(a), ib = PhotoStore.shared.image(b)
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Mode", selection: $sideBySide) {
                    Text("Slider").tag(false)
                    Text("Side by Side").tag(true)
                }
                .pickerStyle(.segmented).padding(.horizontal)
                if sideBySide {
                    HStack(spacing: 6) {
                        pane(ia, a)
                        pane(ib, b)
                    }
                    .padding(.horizontal, 8)
                } else {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            img(ib).frame(width: g.size.width, height: g.size.height)
                            img(ia).frame(width: g.size.width, height: g.size.height)
                                .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * split) }
                            Rectangle().fill(.white).frame(width: 3).shadow(radius: 3)
                                .offset(x: g.size.width * split - 1.5)
                            Image(systemName: "arrow.left.and.right.circle.fill").font(.system(size: 40))
                                .foregroundStyle(.white, TT.red).shadow(color: TT.cyan, radius: 0, x: -2, y: -2)
                                .offset(x: g.size.width * split - 20)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(alignment: .topLeading) { tag(a) }
                        .overlay(alignment: .topTrailing) { tag(b) }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                            split = min(1, max(0, v.location.x / g.size.width))
                        })
                    }
                    .padding(.horizontal, 12)
                }
                Text("\(Day.between(a.date, b.date)) days apart").font(.title2.weight(.heavy)).foregroundStyle(.white)
                    .modifier(Glitch())
                    .padding(.bottom, 8)
            }
            .background(TT.bg)
            .preferredColorScheme(.dark)
            .tint(TT.red)
            .navigationTitle("Physique Compare").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func img(_ ui: UIImage?) -> some View {
        Group { if let ui { Image(uiImage: ui).resizable().scaledToFill() } else { Color.gray.opacity(0.2) } }
            .clipped()
    }
    private func pane(_ ui: UIImage?, _ p: BodyPhoto) -> some View {
        Color.clear.overlay { img(ui) }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topLeading) { tag(p) }
    }
    private func tag(_ p: BodyPhoto) -> some View {
        Text("\(slashDate(p.date)) \(PhotoStore.poseName(p.pose))").font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(.black.opacity(0.5))).padding(10)
    }
}

struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let p: BodyPhoto
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let ui = PhotoStore.shared.image(p) { Image(uiImage: ui).resizable().scaledToFit() }
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.8)) }
                .padding()
        }
    }
}
