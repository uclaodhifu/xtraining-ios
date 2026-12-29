import AVFoundation
import PhotosUI
import SwiftUI

// 「拍这一组」：拍（或从相册选）→ 圈住杠铃片 → 看次数、节奏和掉速。全程在手机上算。

enum BarTrack {
    /// 米/秒和行程要拿真视频逐帧核对过才显示；没核对前只给次数、用时和相对快慢
    static let showsSpeed = false
}

struct BarTrackFlow: View {
    let exercise: String
    let setLabel: String
    var weightText: String? = nil
    var previous: BarSet? = nil
    let onDone: (BarSet) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = BarCamera()
    @State private var video: URL? = nil
    @State private var result: BarSet? = nil
    @State private var picked: PhotosPickerItem? = nil
    @State private var loading = false
    @State private var failure: String? = nil

    var body: some View {
        Group {
            if let result {
                BarSetResultView(exercise: exercise, setLabel: setLabel, weightText: weightText, bar: result, previous: previous, onBack: { self.result = nil }) {
                    Haptic.success()
                    onDone(result)
                    dismiss()
                }
            } else if let video {
                BarAlignView(video: video, onRetake: { self.video = nil }) { result = $0 }
            } else {
                capture
            }
        }
        .onDisappear { camera.stop() }
    }

    // MARK: 1. 拍
    private var capture: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            BarCameraPreview(session: camera.session).ignoresSafeArea()
            if !camera.recording { FrameCorners().padding(.horizontal, 40).padding(.top, 90).padding(.bottom, 290) }
        }
        .overlay(alignment: .topLeading) {
            if !camera.recording {
                DarkCapsule(title: String(localized: "Cancel")) { dismiss() }
                    .padding(16)
                    .accessibilityIdentifier("barCancel")
            }
        }
        .overlay(alignment: .top) {
            if let at = camera.startedAt {
                Text(timerInterval: at...at.addingTimeInterval(90), countsDown: false)
                    .font(.system(size: 20, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .padding(16)
            }
        }
        .overlay(alignment: .bottom) { capturePanel }
        .task { await camera.start() }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            loading = true
            Task {
                let movie = try? await item.loadTransferable(type: PickedMovie.self)
                loading = false
                if let movie { video = movie.url } else { failure = BarTrackError.unreadable.localizedDescription }
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        }
    }

    @ViewBuilder
    private var capturePanel: some View {
        if camera.recording {
            Button {
                Haptic.tap(.medium)
                camera.finish()
            } label: {
                PrimaryPillLabel(title: String(localized: "Set Done, Stop"))
            }
            .buttonStyle(PressScale())
            .padding(20)
            .accessibilityIdentifier("barStop")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Set the phone down, facing the plate")
                        .font(.system(size: 20, weight: .bold))
                    Text("About 3 m away, waist height. Keep the whole set in frame.")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if camera.denied {
                    Button("Allow Camera in Settings") {
                        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                }
                HStack(spacing: 10) {
                    Button {
                        Haptic.tap(.medium)
                        camera.record { url in
                            if let url { video = url } else { failure = BarTrackError.unreadable.localizedDescription }
                        }
                    } label: {
                        PrimaryPillLabel(title: String(localized: "Record Set \(setLabel)"), enabled: camera.ready)
                    }
                    .buttonStyle(PressScale())
                    .disabled(!camera.ready)
                    .accessibilityIdentifier("barRecord")
                    PhotosPicker(selection: $picked, matching: .videos) {
                        Group {
                            if loading { ProgressView() } else { Text("Album").font(.system(size: 17, weight: .semibold)) }
                        }
                        .foregroundStyle(.primary)
                        .frame(width: 88, height: 54)
                        .background(Capsule().fill(Color(.tertiarySystemFill)))
                    }
                    .disabled(loading)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous).fill(Color(.systemGroupedBackground)).ignoresSafeArea())
        }
    }
}

private struct DarkCapsule: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(verbatim: title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(Capsule().fill(.black.opacity(0.55)))
        }
        .buttonStyle(PressScale())
    }
}

private struct FrameCorners: View {
    var body: some View {
        GeometryReader { g in
            Path { p in
                let w = g.size.width, h = g.size.height, l: CGFloat = 36
                p.move(to: CGPoint(x: 0, y: l)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: l, y: 0))
                p.move(to: CGPoint(x: w - l, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: l))
                p.move(to: CGPoint(x: w, y: h - l)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - l, y: h))
                p.move(to: CGPoint(x: l, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - l))
            }
            .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 2. 圈住片子

struct BarAlignView: View {
    let video: URL
    let onRetake: () -> Void
    let onResult: (BarSet) -> Void

    @State private var image: UIImage? = nil
    @State private var total: Double = 0
    @State private var start: Double = 0
    @State private var center = CGPoint(x: 0.5, y: 0.4)    // 画面里的位置，0–1
    @State private var diameter: Double = 0.34             // 占画面宽度
    @State private var dragFrom: CGPoint? = nil
    @State private var size = "450"
    @State private var other = ""
    @State private var progress: Double? = nil
    @State private var failure: String? = nil
    @State private var job: Task<Void, Never>? = nil

    private var plateMM: Int? {
        if size == "450" { return 450 }
        guard let v = Int(other.trimmingCharacters(in: .whitespaces)), (150...500).contains(v) else { return nil }
        return v
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                let r = fitted(in: g.size)
                ZStack(alignment: .topLeading) {
                    Color.black
                    if let image {
                        Image(uiImage: image).resizable()
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                        circle(in: r)
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if progress == nil { DarkCapsule(title: AppLang.isChinese ? "重拍" : "Retake", action: onRetake).padding(16) }
                }
                .clipped()
            }
            panel
        }
        .background(Color.black.ignoresSafeArea())
        .task { await load() }
        .task(id: start) {
            // 拖动时别每一格都抽帧
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            if let cg = await VideoAnchorTracker.frame(url: video, at: start) { image = UIImage(cgImage: cg) }
        }
        .onDisappear { job?.cancel() }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        }
    }

    private func load() async {
        guard let info = try? await VideoAnchorTracker.geometry(url: video) else {
            failure = BarTrackError.unreadable.localizedDescription
            return
        }
        total = info.duration
    }

    private func fitted(in s: CGSize) -> CGRect {
        guard let image, image.size.width > 0, image.size.height > 0 else { return CGRect(origin: .zero, size: s) }
        let k = min(s.width / image.size.width, s.height / image.size.height)
        let w = image.size.width * k, h = image.size.height * k
        return CGRect(x: (s.width - w) / 2, y: (s.height - h) / 2, width: w, height: h)
    }

    private func circle(in r: CGRect) -> some View {
        let c = CGPoint(x: r.minX + center.x * r.width, y: r.minY + center.y * r.height)
        let d = CGFloat(diameter) * r.width
        let k = CGFloat(0.7071) * d / 2
        return ZStack(alignment: .topLeading) {
            Color.clear
            Circle()
                .fill(Color.white.opacity(0.001))
                .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 3))
                .overlay(Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(.white))
                .frame(width: d, height: d)
                .position(c)
                .gesture(
                    DragGesture(coordinateSpace: .named("bar"))
                        .onChanged { v in
                            let from = dragFrom ?? center
                            dragFrom = from
                            center = CGPoint(
                                x: min(1, max(0, from.x + v.translation.width / r.width)),
                                y: min(1, max(0, from.y + v.translation.height / r.height))
                            )
                        }
                        .onEnded { _ in dragFrom = nil }
                )
            Circle()
                .fill(.white)
                .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 3))
                .frame(width: 26, height: 26)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
                .position(x: c.x + k, y: c.y + k)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("bar"))
                        .onChanged { v in
                            let radius = hypot(v.location.x - c.x, v.location.y - c.y)
                            diameter = min(0.95, max(0.06, Double(radius * 2 / r.width)))
                        }
                )
        }
        .coordinateSpace(name: "bar")
        .disabled(progress != nil)
        .accessibilityLabel(Text("Circle the plate's outer edge"))
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let progress {
                Text("Analyzing on your phone…").font(.system(size: 20, weight: .bold))
                ProgressView(value: progress).tint(Theme.accent)
                Text(verbatim: "\(Int(progress * 100))%")
                    .font(.system(size: 15)).monospacedDigit().foregroundStyle(.secondary)
                Button("Cancel") {
                    job?.cancel()
                    self.progress = nil
                }
                .font(.system(size: 17, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Circle the plate's outer edge").font(.system(size: 20, weight: .bold))
                    Text("Drag to move, pull the white dot to resize. Start just before the first rep.")
                        .font(.system(size: 15)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if total > 2 {
                    HStack(spacing: 12) {
                        Text(verbatim: AppLang.isChinese ? "开头" : "Start").font(.system(size: 15))
                        Slider(value: $start, in: 0...max(0.1, total - 1.5)).tint(Theme.accent)
                        Text(verbatim: String(format: AppLang.isChinese ? "%.1f 秒" : "%.1fs", start))
                            .font(.system(size: 15)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 60, alignment: .trailing)
                    }
                }
                HStack(spacing: 10) {
                    GraySegments(options: [("450", AppLang.isChinese ? "450 mm 标准片" : "450 mm plate"), ("other", AppLang.isChinese ? "其他尺寸" : "Other")], selection: $size)
                    if size == "other" {
                        TextField(String("mm"), text: $other)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 80, height: 42)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                    }
                }
                Button(action: analyze) {
                    PrimaryPillLabel(title: String(localized: "Analyze"), enabled: image != nil && plateMM != nil)
                }
                .buttonStyle(PressScale())
                .disabled(image == nil || plateMM == nil)
                .accessibilityIdentifier("barAnalyze")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous).fill(Color(.systemGroupedBackground)).ignoresSafeArea())
    }

    private func analyze() {
        guard let mm = plateMM else { return }
        Haptic.tap(.medium)
        progress = 0
        let (url, from, c, d) = (video, start, center, diameter)
        job = Task { @MainActor in
            do {
                let out = try await Task.detached(priority: .userInitiated) {
                    try await BarPathTracker.track(url: url, from: from, center: c, diameter: d, plateMM: mm) { p in
                        Task { @MainActor in if progress != nil { progress = p } }
                    }
                }.cancellable()
                let bar = try BarTrackMath.analyze(out.samples, plateMM: mm)
                try? BarTrackStore.save(id: bar.id, video: url, clip: out.clip)
                progress = nil
                onResult(bar)
            } catch is CancellationError {
                progress = nil
            } catch {
                progress = nil
                failure = (error as? BarTrackError)?.localizedDescription ?? BarTrackError.unreadable.localizedDescription
            }
        }
    }
}

private extension Task where Failure == Error {
    /// 外面的任务取消时，把里面的分析也停掉
    func cancellable() async throws -> Success {
        try await withTaskCancellationHandler { try await value } onCancel: { cancel() }
    }
}

// MARK: - 3. 结果

struct BarSetResultView: View {
    let exercise: String
    let setLabel: String
    var weightText: String? = nil
    let bar: BarSet
    var previous: BarSet? = nil
    var onBack: (() -> Void)? = nil
    var onRefilm: (() -> Void)? = nil
    let onDone: () -> Void

    @State private var clip: BarTrackStore.Clip? = nil
    @State private var player = AVPlayer()
    @State private var now: Double = 0
    @State private var playing = false
    @State private var observer: Any? = nil

    var body: some View {
        let zh = AppLang.isChinese
        VStack(spacing: 0) {
            HStack {
                if let onBack {
                    GlassCircleButton(systemName: "chevron.left") { Haptic.tap(); onBack() }
                        .accessibilityLabel(Text(verbatim: zh ? "返回" : "Back"))
                } else {
                    Color.clear.frame(width: 40, height: 40)
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(verbatim: [DataVocab.exercise(exercise), weightText].compactMap { $0 }.joined(separator: " "))
                        .font(.system(size: 17, weight: .semibold))
                    Text(verbatim: zh ? "第 \(setLabel) 组 · \(bar.reps.count) 次" : "Set \(setLabel) · \(bar.reps.count) reps")
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button { onDone() } label: {
                    Text("Done").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityIdentifier("barDone")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            ScrollView {
                VStack(spacing: 12) {
                    if let clip { replay(clip) }
                    summary(zh)
                    tempo(zh)
                    if let onRefilm {
                        Button { Haptic.tap(); onRefilm() } label: {
                            Text("Film Again")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(PressScale())
                    }
                    Text(verbatim: zh
                         ? "速度按画面里片子的大小换算，只和这一组自己比。全程在手机上算，视频不上传。"
                         : "Speed is scaled from the plate and only compared within this set. Computed on your phone; the video never leaves it.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .background(PageBackground())
        .onAppear(perform: open)
        .onDisappear {
            player.pause()
            if let observer { player.removeTimeObserver(observer) }
            observer = nil
        }
    }

    private func open() {
        guard clip == nil, let c = BarTrackStore.load(bar.id) else { return }
        clip = c
        player.replaceCurrentItem(with: AVPlayerItem(url: BarTrackStore.videoURL(bar.id)))
        player.isMuted = true
        player.seek(to: CMTime(seconds: c.startAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { t in
            MainActor.assumeIsolated {
                now = t.seconds - c.startAt
                if let end = c.samples.last?.t, now >= end, playing { player.pause(); playing = false }
            }
        }
    }

    private func toggle(_ c: BarTrackStore.Clip) {
        Haptic.tap()
        if playing {
            player.pause()
        } else {
            if let end = c.samples.last?.t, now >= end - 0.1 {
                player.seek(to: CMTime(seconds: c.startAt, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
        }
        playing.toggle()
    }

    private func replay(_ c: BarTrackStore.Clip) -> some View {
        PlainPlayer(player: player)
            .overlay {
                Canvas { ctx, s in
                    func path(_ list: [BarSample]) -> Path {
                        Path { p in
                            p.addLines(list.map { b in
                                let q = c.point(b)
                                return CGPoint(x: q.x * s.width, y: q.y * s.height)
                            })
                        }
                    }
                    let past = c.samples.filter { $0.t <= now }
                    ctx.stroke(path(past), with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    // 正在做的这次用粉色描粗
                    if let rep = bar.reps.last(where: { $0.start <= now }) {
                        ctx.stroke(path(past.filter { $0.t >= rep.start && $0.t <= rep.end }), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    }
                    if let last = past.last {
                        let q = c.point(last)
                        let r = CGRect(x: q.x * s.width - 7, y: q.y * s.height - 7, width: 14, height: 14)
                        ctx.fill(Path(ellipseIn: r.insetBy(dx: -2, dy: -2)), with: .color(.white))
                        ctx.fill(Path(ellipseIn: r), with: .color(Theme.accent))
                    }
                }
            }
            .aspectRatio(c.aspect, contentMode: .fit)
            .frame(maxHeight: 420)
            .overlay(alignment: .bottomLeading) {
                Button { toggle(c) } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(.black.opacity(0.55)))
                }
                .buttonStyle(PressScale())
                .accessibilityLabel(Text(verbatim: playing ? (AppLang.isChinese ? "暂停" : "Pause") : (AppLang.isChinese ? "播放" : "Play")))
                .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .frame(maxWidth: .infinity)
    }

    private func summary(_ zh: Bool) -> some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: bar.headline()).font(.system(size: 20, weight: .bold))
                    Text(verbatim: zh ? "每次上升的快慢，最快的一次算 100%" : "Lifting speed per rep, fastest = 100%")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
                HStack(alignment: .bottom, spacing: bar.reps.count > 10 ? 4 : 8) {
                    ForEach(Array(bar.reps.enumerated()), id: \.offset) { i, rep in
                        let f = bar.fastest > 0 ? rep.v / bar.fastest : 0
                        let slow = bar.isSlow(i)
                        VStack(spacing: 4) {
                            Text(verbatim: BarTrack.showsSpeed ? String(format: "%.2f", rep.v) : "\(Int((f * 100).rounded()))")
                                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(slow ? Theme.accent : Color.primary)
                                .lineLimit(1).minimumScaleFactor(0.6)
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(slow ? Theme.accent : Color.primary.opacity(0.18))
                                .frame(maxWidth: 44)
                                .frame(height: max(8, 110 * f))
                            Text(verbatim: "\(i + 1)").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: zh ? "第 \(i + 1) 次，\(Int((f * 100).rounded()))%\(slow ? "，慢了" : "")" : "Rep \(i + 1), \(Int((f * 100).rounded()))%\(slow ? ", slow" : "")"))
                    }
                }
                if let loss = bar.lossPercent {
                    GlassDivider()
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: zh ? "最后一次比最快的慢" : "Last rep vs fastest").font(.system(size: 15)).foregroundStyle(.secondary)
                        Spacer()
                        Text(verbatim: "\(loss)%").font(.system(size: 22, weight: .bold)).monospacedDigit()
                    }
                    if let p = previous, let old = p.lossPercent {
                        HStack {
                            Text(verbatim: zh ? "上次同重量" : "Last time, same weight")
                            Spacer()
                            Text(verbatim: zh ? "\(p.reps.count) 次，慢 \(old)%" : "\(p.reps.count) reps, \(old)% slower").monospacedDigit()
                        }
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func tempo(_ zh: Bool) -> some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: zh ? "节奏" : "Tempo")
                ForEach(Array(bar.reps.enumerated()), id: \.offset) { i, rep in
                    if i > 0 { GlassDivider() }
                    HStack {
                        Text(verbatim: zh ? "第 \(i + 1) 次" : "Rep \(i + 1)").font(.system(size: 15, weight: .medium))
                        Spacer()
                        if let d = rep.down {
                            Text(verbatim: String(format: zh ? "下 %.1f 秒" : "down %.1fs", d)).foregroundStyle(.secondary)
                        }
                        Text(verbatim: String(format: zh ? "上 %.1f 秒" : "up %.1fs", rep.up)).frame(width: 84, alignment: .trailing)
                    }
                    .font(.system(size: 15))
                    .monospacedDigit()
                }
            }
        }
    }
}

private struct PlainPlayer: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> V {
        let v = V()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }
    func updateUIView(_ v: V, context: Context) {}
}
