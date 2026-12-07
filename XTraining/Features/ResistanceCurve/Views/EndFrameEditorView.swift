import SwiftUI
import CoreGraphics

/// 手动修改结束位置页：拖时间轴到动作最远那一刻（橙线标出自动顶点并吸附），挂片杠杆模式下点挂片中心，立即重算阻力
struct EndFrameEditorView: View {
    @ObservedObject var model: ResistanceFlowModel
    @Environment(\.dismiss) private var dismiss

    @State private var currentTime: Double = 0
    @State private var frameImage: CGImage?
    @State private var selectedWeightEngine: CGPoint?
    @State private var frameTask: Task<Void, Never>?
    @State private var lastLoadAt: Date = .distantPast

    private let pivotColor = Color(hex: 0x4dabf7)
    private let snapThreshold: Double = 0.15

    private var duration: Double {
        let fromModel = model.videoDuration
        let fromFrames = model.lastInput?.frames.last?.time ?? 0
        return max(0.1, max(fromModel, fromFrames))
    }

    private var isLever: Bool {
        model.lastInput?.modality == .plateLoadedLever
    }

    private var autoPeakTimes: [Double] {
        model.result?.autoPeakTimes ?? []
    }

    private var activeConverter: VideoCoordinateConverter? {
        if let c = model.converter { return c }
        if let img = frameImage ?? model.firstFrame {
            return VideoCoordinateConverter(uprightSize: CGSize(width: img.width, height: img.height),
                                            gravityRoll: model.gravityRoll)
        }
        return nil
    }

    private var previewManualEnd: ManualEnd? {
        if isLever {
            guard let w = selectedWeightEngine else { return nil }
            return ManualEnd(time: currentTime, weights: [w])
        }
        return ManualEnd(time: currentTime)
    }

    private var previewResult: ResistanceAnalysisResult? {
        guard let input = model.lastInput, let manual = previewManualEnd else { return nil }
        return try? ResistancePhysicsEngine.reanalyze(input, manualEnd: manual)
    }

    private var canApply: Bool {
        guard model.lastInput != nil else { return false }
        return isLever ? selectedWeightEngine != nil : true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("① Scrub to the farthest point of the rep")
                        .font(.subheadline.bold())

                    frameCanvas

                    timelineSection

                    if isLever {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("② Tap the plate center")
                                .font(.subheadline.bold())
                            Text(selectedWeightEngine == nil ? String(localized: "Tap the plate in the frame above to place the orange circle") : String(localized: "Tap the frame again to fine-tune the plate position"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Uses the detected wrist position automatically — no tap needed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    previewBanner

                    Button {
                        if let manual = previewManualEnd {
                            model.applyManualEnd(manual)
                            dismiss()
                        }
                    } label: {
                        Text("Recalculate with This Position")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(canApply ? resistanceAccent : Color(.systemGray4))
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canApply)

                    Text("Recalculates resistance only — no need to re-record or re-tap the pivot")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Edit End Position")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                let initialTime = min(duration, max(0, model.result?.endTime ?? 0))
                currentTime = initialTime
                frameImage = model.firstFrame
                if isLever, let endWeight = model.result?.keyFrames?.last?.weights.first {
                    selectedWeightEngine = endWeight.cgPoint
                }
                loadFrame(at: initialTime, immediate: true)
            }
            .onDisappear {
                frameTask?.cancel()
            }
        }
    }

    // MARK: 画面与叠加层

    private var frameCanvas: some View {
        let img = frameImage ?? model.firstFrame
        return GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                if let img {
                    Image(decorative: img, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size.width, height: size.height)
                }
                Color.black.opacity(0.22)
                if let conv = activeConverter {
                    overlay(converter: conv, size: size)
                }
                Text(formatVideoTime(currentTime))
                    .font(.caption.bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.black.opacity(0.62)))
                    .padding(10)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { loc in
                guard isLever, let conv = activeConverter,
                      let visionPt = conv.viewToVision(loc, viewSize: size) else { return }
                selectedWeightEngine = conv.visionToEngine(visionPt)
            }
        }
        .frame(height: canvasHeight(for: img))
        .background(Color(hex: 0x1d2025))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func canvasHeight(for img: CGImage?) -> CGFloat {
        guard let img, img.width > 0 else { return 280 }
        return min(340, max(220, 320 * CGFloat(img.height) / CGFloat(img.width)))
    }

    @ViewBuilder
    private func overlay(converter conv: VideoCoordinateConverter, size: CGSize) -> some View {
        let toView: (CGPoint) -> CGPoint = { eng in
            conv.visionToView(conv.engineToVision(eng), viewSize: size)
        }

        if isLever, let pivot = model.lastInput?.pivot {
            let pView = toView(pivot)
            let startW = model.lastInput?.initialWeights.first
                ?? model.result?.keyFrames?.first?.weights.first?.cgPoint
            ZStack(alignment: .topLeading) {
                if let s = startW {
                    let sView = toView(s)
                    segment(pView, sView)
                        .stroke(.white.opacity(0.45), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [6, 5]))
                    Circle()
                        .stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .frame(width: 24, height: 24)
                        .position(sView)
                    tag(String(localized: "Start"), .white.opacity(0.9))
                        .position(x: sView.x, y: min(size.height - 14, sView.y + 20))
                }
                if let w = selectedWeightEngine {
                    let wView = toView(w)
                    segment(pView, wView)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    Circle()
                        .stroke(resistanceAccent, lineWidth: 3)
                        .background(Circle().fill(resistanceAccent.opacity(0.28)))
                        .frame(width: 28, height: 28)
                        .position(wView)
                    Circle()
                        .fill(resistanceAccent)
                        .frame(width: 8, height: 8)
                        .position(wView)
                    tag(String(localized: "End"), resistanceAccent)
                        .position(x: wView.x, y: max(14, wView.y - 22))
                }
                Circle()
                    .fill(pivotColor)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .position(pView)
            }
        } else if let input = model.lastInput {
            let nearest = nearestTrackedFrame(in: input.frames, to: currentTime)
            let startKey = model.result?.keyFrames?.first
            ZStack(alignment: .topLeading) {
                if let j = startKey?.joint?.cgPoint, let h = startKey?.hand?.cgPoint {
                    let jV = toView(j), hV = toView(h)
                    segment(jV, hV)
                        .stroke(.white.opacity(0.42), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [6, 5]))
                    tag(String(localized: "Start"), .white.opacity(0.85))
                        .position(x: hV.x, y: min(size.height - 14, hV.y + 18))
                }
                if let j = nearest?.joint, let h = nearest?.hand {
                    let jV = toView(j), hV = toView(h)
                    segment(jV, hV)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    Circle()
                        .fill(pivotColor)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 12, height: 12)
                        .position(jV)
                    Circle()
                        .fill(resistanceAccent)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 14, height: 14)
                        .position(hV)
                    tag(String(localized: "End"), resistanceAccent)
                        .position(x: hV.x, y: max(14, hV.y - 20))
                }
            }
        }
    }

    // MARK: 时间轴 + 橙色顶点刻度

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                GeometryReader { g in
                    let usableW = max(1, g.size.width - 28)
                    ForEach(Array(autoPeakTimes.enumerated()), id: \.offset) { _, peakT in
                        let frac = min(1, max(0, peakT / duration))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(resistanceAccent)
                            .frame(width: 3, height: 16)
                            .position(x: 14 + usableW * CGFloat(frac), y: g.size.height / 2)
                    }
                }
                .allowsHitTesting(false)

                Slider(
                    value: $currentTime,
                    in: 0...duration,
                    onEditingChanged: { editing in
                        if !editing {
                            let snapped = snapToNearestPeak(currentTime)
                            if snapped != currentTime {
                                currentTime = snapped
                            }
                            loadFrame(at: currentTime, immediate: true)
                        }
                    }
                )
                .tint(resistanceAccent)
                .onChange(of: currentTime) { _, newValue in
                    loadFrame(at: newValue, immediate: false)
                }
            }
            .frame(height: 32)

            HStack {
                Text("Orange ticks = auto-detected rep peaks")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer()
                Text("\(formatVideoTime(currentTime)) / \(formatVideoTime(duration))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 实时预览

    @ViewBuilder
    private var previewBanner: some View {
        if let prev = previewResult {
            let rot = Int((prev.rotationDeg ?? 0).rounded())
            let angText = endAngleText(prev.endAngleDeg, modality: prev.modality)
            HStack(spacing: 8) {
                Image(systemName: "angle")
                    .foregroundStyle(resistanceAccent)
                Text("New end: \(angText), rotated \(rot)°")
                    .font(.subheadline.bold())
                    .monospacedDigit()
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
        }
    }

    // MARK: 辅助

    private func snapToNearestPeak(_ t: Double) -> Double {
        guard let nearest = autoPeakTimes.min(by: { abs($0 - t) < abs($1 - t) }),
              abs(nearest - t) <= snapThreshold else {
            return t
        }
        return nearest
    }

    private func loadFrame(at seconds: Double, immediate: Bool) {
        guard let url = model.videoURL else { return }
        let now = Date()
        if !immediate && now.timeIntervalSince(lastLoadAt) < 0.1 {
            return
        }
        lastLoadAt = now
        frameTask?.cancel()
        frameTask = Task {
            let img = await VideoAnchorTracker.frame(url: url, at: seconds, maxSide: 960)
            guard !Task.isCancelled else { return }
            if let img {
                await MainActor.run { self.frameImage = img }
            }
        }
    }

    private func nearestTrackedFrame(in frames: [TrackedFrame], to time: Double) -> TrackedFrame? {
        frames.min { abs($0.time - time) < abs($1.time - time) }
    }

    private func endAngleText(_ deg: Double?, modality: EquipmentModality) -> String {
        guard let d = deg else { return "—" }
        if modality == .cablePulley { return String(localized: "Cable angle \(Int(d.rounded()))°") }
        let v = Int(abs(d).rounded())
        if v <= 3 { return String(localized: "nearly horizontal") }
        return d < 0 ? String(localized: "angled down \(v)°") : String(localized: "angled up \(v)°")
    }

    private func segment(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in p.move(to: a); p.addLine(to: b) }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(.black.opacity(0.62)))
    }
}

func formatVideoTime(_ seconds: Double) -> String {
    let clamped = max(0, seconds)
    let mins = Int(clamped) / 60
    let rem = clamped - Double(mins * 60)
    return String(format: "%d:%04.1f", mins, rem)
}
