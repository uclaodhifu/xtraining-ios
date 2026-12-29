import AVFoundation
import PhotosUI
import SwiftUI

/// 把选好的视频截成 10 秒以内、去掉声音、压到 720p；再取一帧当封面。全程在手机上做
enum CustomVideoClip {
    static func seconds(of url: URL) async -> Double {
        guard let d = try? await AVURLAsset(url: url).load(.duration) else { return 0 }
        return d.seconds.isFinite ? d.seconds : 0
    }

    /// 起点夹在「总长 − 10 秒」以内
    static func range(start: Double, total: Double, limit: Double = CustomExerciseStore.maxVideoSeconds) -> (start: Double, length: Double) {
        let length = min(limit, max(0, total))
        return (min(max(0, start), max(0, total - length)), length)
    }

    static func export(_ url: URL, start: Double) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let total = try await asset.load(.duration).seconds
        guard let video = try await asset.loadTracks(withMediaType: .video).first, total > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let r = range(start: start, total: total)
        let span = CMTimeRange(start: CMTime(seconds: r.start, preferredTimescale: 600), duration: CMTime(seconds: r.length, preferredTimescale: 600))
        // 只搬画面，不要声音
        let comp = AVMutableComposition()
        guard let track = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileWriteUnknown) }
        try track.insertTimeRange(span, of: video, at: .zero)
        track.preferredTransform = try await video.load(.preferredTransform)
        guard let session = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1280x720) else { throw CocoaError(.fileWriteUnknown) }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        session.outputURL = out
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = false
        await session.export()
        guard session.status == .completed else { throw session.error ?? CocoaError(.fileWriteUnknown) }
        return out
    }

    static func frame(_ url: URL, at seconds: Double) async -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 900, height: 900)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        guard let img = try? await gen.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image else { return nil }
        return UIImage(cgImage: img)
    }
}

/// 新建 / 修改自己的动作：10 秒以内的视频、名字、部位、器械、要领
struct CustomExerciseEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    private let original: CustomExercise?
    private let onDone: (CustomExercise?) -> Void

    @State private var name: String
    @State private var part: String
    @State private var equip: String
    @State private var cues: String
    @State private var source: URL? = nil          // 刚选的原视频，还没截
    @State private var total: Double = 0
    @State private var start: Double = 0
    @State private var cover: UIImage?
    @State private var photo: PhotosPickerItem? = nil
    @State private var movie: PhotosPickerItem? = nil
    @State private var camera = false
    @State private var busy = false
    @State private var failure: String? = nil
    @State private var confirmDelete = false

    init(editing: CustomExercise? = nil, suggestedName: String = "", suggestedPart: String? = nil, onDone: @escaping (CustomExercise?) -> Void) {
        original = editing
        self.onDone = onDone
        let first = suggestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        _name = State(initialValue: editing?.name ?? first)
        _part = State(initialValue: editing?.part ?? suggestedPart ?? Parts.of(first) ?? "")
        _equip = State(initialValue: editing?.equip ?? "")
        _cues = State(initialValue: editing?.cues.joined(separator: "\n") ?? "")
        _cover = State(initialValue: editing.flatMap { CustomExerciseStore.poster(for: $0.name) })
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 和动作库或自己另一个动作重名就不能存，不然两份记录会混在一起
    private var duplicate: Bool {
        guard !trimmed.isEmpty, trimmed.lowercased() != original?.name.lowercased() else { return false }
        if CustomExerciseStore.find(trimmed) != nil { return true }
        return ExerciseLib.all.contains { $0.name.lowercased() == trimmed.lowercased() || $0.enName.lowercased() == trimmed.lowercased() }
    }

    private var canSave: Bool { !trimmed.isEmpty && Parts.strength.contains(part) && !duplicate && !busy }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    videoCard
                    card {
                        HStack {
                            Text("Name").foregroundStyle(.secondary)
                            TextField("e.g. Paused Squat", text: $name)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 17, weight: .semibold))
                                .submitLabel(.done)
                                .accessibilityIdentifier("customExerciseName")
                        }
                        .font(.system(size: 17))
                        if duplicate {
                            Text("This name is already in the library").font(.system(size: 13)).foregroundStyle(Color(.systemRed))
                        }
                    }
                    card {
                        title("Muscle Group")
                        FlowChips(options: Parts.strength.map { ($0, Parts.display($0)) }, selection: $part)
                    }
                    card {
                        title("Equipment", trailing: "Optional")
                        FlowChips(options: EquipKind.allCases.map { ($0.stored, $0.title) }, selection: $equip, canClear: true)
                    }
                    card {
                        title("Cues", trailing: "Optional")
                        TextField("One per line, e.g. pause 3 seconds at the bottom", text: $cues, axis: .vertical)
                            .font(.system(size: 15))
                            .lineLimit(2...6)
                    }
                    if original != nil {
                        Button("Delete This Exercise", role: .destructive) { confirmDelete = true }
                            .font(.system(size: 15))
                            .padding(.top, 8)
                    }
                }
                .padding(16)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground())
            .navigationTitle(original == nil ? Text("New Exercise") : Text("Edit Exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button { Task { await save() } } label: {
                    PrimaryPillLabel(title: busy ? String(localized: "Saving…") : String(localized: "Save"), enabled: canSave)
                }
                .buttonStyle(PressScale())
                .disabled(!canSave)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.bar)
                .accessibilityIdentifier("customExerciseSave")
            }
            .onChange(of: movie) { _, item in
                guard let item else { return }
                Task {
                    if let m = try? await item.loadTransferable(type: PickedMovie.self) { await use(m.url) }
                    else { failure = String(localized: "Unable to read this video. Try another clip.") }
                    movie = nil
                }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                        cover = img.preparingThumbnail(of: Self.fit(img.size, 900)) ?? img
                    }
                    photo = nil
                }
            }
            .fullScreenCover(isPresented: $camera) {
                // 录到 10 秒自动停
                VideoCamera { url in
                    camera = false
                    if let url { Task { await use(url) } }
                }
                .ignoresSafeArea()
            }
            .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK") {} }
            .confirmationDialog("Delete this exercise and its video? Your past logs stay.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let id = original?.id { CustomExerciseStore.delete(id) }
                    onDone(nil)
                    dismiss()
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private static func fit(_ s: CGSize, _ side: CGFloat) -> CGSize {
        let k = min(1, side / max(1, max(s.width, s.height)))
        return CGSize(width: s.width * k, height: s.height * k)
    }

    private var savedVideo: URL? { original.flatMap { CustomExerciseStore.videoURL(for: $0.name) } }

    private var videoCard: some View {
        card {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.tertiarySystemFill))
                if source == nil, let savedVideo {
                    LoopPlayer(url: savedVideo, fill: true)
                } else if let cover {
                    Color.clear.overlay { Image(uiImage: cover).resizable().scaledToFill() }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "video").font(.system(size: 28)).foregroundStyle(.secondary)
                        Text("Add a video of the movement").font(.system(size: 15)).foregroundStyle(.secondary)
                    }
                }
            }
            .aspectRatio(16.0 / 10, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            if source != nil, total > CustomExerciseStore.maxVideoSeconds + 0.1 {
                VStack(alignment: .leading, spacing: 4) {
                    Slider(value: $start, in: 0...(total - CustomExerciseStore.maxVideoSeconds)) { moving in
                        if !moving { Task { await refreshCover() } }
                    }
                    .tint(Theme.accent)
                    .accessibilityLabel("Clip Start")
                    let r = CustomVideoClip.range(start: start, total: total)
                    Text("Keeping \(RecCurve.clock(Int(r.start))) to \(RecCurve.clock(Int(r.start + r.length)))")
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button { camera = true } label: { small("Record", "video.fill") }
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                PhotosPicker(selection: $movie, matching: .videos) { small("Album", "photo.on.rectangle") }
                PhotosPicker(selection: $photo, matching: .images) { small("Cover", "photo") }
            }
            .buttonStyle(.plain)

            Text("Up to 10 seconds, no sound, stays on your phone")
                .font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }

    private func small(_ t: LocalizedStringKey, _ icon: String) -> some View {
        Label(t, systemImage: icon)
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity).frame(height: 40)
            .background(Capsule().fill(Color(.tertiarySystemFill)))
            .contentShape(Capsule())
    }

    private func title(_ t: LocalizedStringKey, trailing: LocalizedStringKey? = nil) -> some View {
        HStack {
            Text(t).font(.system(size: 17, weight: .semibold))
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 15)).foregroundStyle(.secondary) }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func use(_ url: URL) async {
        let s = await CustomVideoClip.seconds(of: url)
        guard s > 0 else { failure = String(localized: "Unable to read this video. Try another clip."); return }
        source = url
        total = s
        start = 0
        await refreshCover()
    }

    private func refreshCover() async {
        guard let source else { return }
        let r = CustomVideoClip.range(start: start, total: total)
        cover = await CustomVideoClip.frame(source, at: r.start + r.length * 0.35) ?? cover
    }

    private func save() async {
        guard canSave else { return }
        busy = true
        defer { busy = false }
        do {
            var clip: URL? = nil
            if let source { clip = try await CustomVideoClip.export(source, start: start) }
            var x = original ?? CustomExercise(name: trimmed, part: part)
            x.name = trimmed
            x.part = part
            x.equip = equip
            x.cues = cues.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            try CustomExerciseStore.save(x, video: clip, cover: cover)
            Parts.setCustom(x.name, x.part)
            Haptic.success()
            onDone(CustomExerciseStore.find(x.name) ?? x)
            dismiss()
        } catch {
            failure = String(localized: "Couldn't save the video. Try another clip.")
        }
    }
}

/// 自动换行的小胶囊，单选
private struct FlowChips: View {
    let options: [(String, String)]
    @Binding var selection: String
    var canClear = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(options, id: \.0) { id, title in
                let on = selection == id
                Button {
                    Haptic.tap()
                    selection = on && canClear ? "" : id
                } label: {
                    Text(verbatim: title)
                        .font(.system(size: 15, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Capsule().fill(on ? Color.primary : Color(.tertiarySystemFill)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
