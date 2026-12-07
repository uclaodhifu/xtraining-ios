import SwiftUI
import CoreGraphics

/// 第一帧上标点：支点 / 挂片（1~3 个，可填公斤）/ 滑轮。按住圆点能拖动微调，拖的时候出放大镜。
struct AnchorSelectionView: View {
    @ObservedObject var model: ResistanceFlowModel

    private enum Handle: Equatable { case pivot, weight(Int), pulley, fourBar(Int) }

    @State private var dragging: Handle?
    @State private var dragPoint: CGPoint?       // 界面坐标（放大镜位置）
    @State private var selectedWeight = 0

    private var displayLoadOptions: [Double] {
        WU.lb ? [0, 10, 25, 35, 45, 55] : [0, 5, 10, 15, 20, 25]
    }
    private let hitRadius: CGFloat = 30
    private let loupeSize: CGFloat = 110
    private let zoom: CGFloat = 2.5

    private var fourBarLabels: [String] {
        [
            String(localized: "① Handle Pivot"),
            String(localized: "② Plate Pivot"),
            String(localized: "③ Handle Joint"),
            String(localized: "④ Plate Joint"),
            String(localized: "⑤ Plate Center"),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geo in
                if let img = model.firstFrame {
                    canvas(img, size: geo.size)
                } else {
                    Text("Unable to load the first frame").foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            controls
        }
        .background(Color(hex: 0x15171a).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    // MARK: 顶部提示 + 进度

    private var steps: [String] {
        switch model.modality {
        case .plateLoadedLever: return ["Pivot", "Plate", "Analyze"]
        case .plateLinkage: return model.useFourBar ? ["①", "②", "③", "④", "⑤", "Analyze"] : ["Plate", "Analyze"]
        default: return ["Pulley", "Analyze"]
        }
    }

    private var stepIndex: Int {
        switch model.modality {
        case .plateLoadedLever: return model.pivot == nil ? 0 : (model.weights.isEmpty ? 1 : 2)
        case .plateLinkage:
            if model.useFourBar { return min(5, model.fourBarPoints.count) }
            return model.weights.isEmpty ? 0 : 1
        default: return model.pulley == nil ? 0 : 1
        }
    }

    private var hint: String {
        switch model.modality {
        case .plateLoadedLever:
            if model.pivot == nil { return AnchorRole.pivot.hint }
            if model.weights.isEmpty { return String(localized: "Tap each plate location (1–3 pegs)") }
            return model.weights.count < ResistanceFlowModel.maxWeights
                ? String(localized: "Tap more plates if any, or start analysis")
                : String(localized: "Plates marked — ready to analyze")
        case .plateLinkage:
            if model.useFourBar {
                let idx = model.fourBarPoints.count
                if idx < fourBarLabels.count { return String(localized: "Tap in order: \(fourBarLabels[idx])") }
                return String(localized: "All 5 points marked — ready to analyze")
            }
            return model.weights.isEmpty
                ? String(localized: "Tap the plate center — no pivot needed")
                : String(localized: "Plate marked — ready to analyze")
        default:
            return model.pulley == nil ? AnchorRole.pulley.hint : String(localized: "Pulley marked — ready to analyze")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("Step \(stepIndex + 1) of \(steps.count)").font(.headline).foregroundStyle(.white)
            Text(hint).font(.subheadline.bold()).foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(.white.opacity(0.16)))
                .padding(.horizontal, 16)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(resistanceAccent).frame(width: g.size.width * CGFloat(stepIndex + 1) / CGFloat(steps.count))
                }
            }
            .frame(width: 160, height: 4)
            .animation(.easeOut(duration: 0.2), value: stepIndex)
        }
        .padding(.top, 10).padding(.bottom, 12)
    }

    // MARK: 画面 + 标点

    private func canvas(_ img: CGImage, size: CGSize) -> some View {
        let conv = VideoCoordinateConverter(uprightSize: CGSize(width: img.width, height: img.height))
        let rect = conv.imageRect(in: size)
        return ZStack(alignment: .topLeading) {
            Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fit)
                .frame(width: size.width, height: size.height)
            // 挂片到支点的连线
            if model.modality == .plateLoadedLever, let p = model.pivot {
                ForEach(model.weights.indices, id: \.self) { i in
                    Path { path in
                        path.move(to: conv.visionToView(p, viewSize: size))
                        path.addLine(to: conv.visionToView(model.weights[i], viewSize: size))
                    }
                    .stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
            }
            if model.modality == .plateLinkage && model.useFourBar {
                if model.fourBarPoints.count >= 4 {
                    Path { path in
                        path.move(to: conv.visionToView(model.fourBarPoints[0], viewSize: size))
                        path.addLine(to: conv.visionToView(model.fourBarPoints[2], viewSize: size))
                        path.addLine(to: conv.visionToView(model.fourBarPoints[3], viewSize: size))
                        path.addLine(to: conv.visionToView(model.fourBarPoints[1], viewSize: size))
                    }
                    .stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(model.fourBarPoints.indices, id: \.self) { i in
                    let color: Color = i < 2 ? Color(hex: 0x4dabf7) : (i < 4 ? Color(hex: 0xffd43b) : resistanceAccent)
                    marker(conv.visionToView(model.fourBarPoints[i], viewSize: size), color: color, label: fourBarLabels[i])
                }
            } else {
                if let p = model.pivot { marker(conv.visionToView(p, viewSize: size), color: Color(hex: 0x4dabf7), label: AnchorRole.pivot.title) }
                if let p = model.pulley { marker(conv.visionToView(p, viewSize: size), color: Color(hex: 0x4dabf7), label: AnchorRole.pulley.title) }
                ForEach(model.weights.indices, id: \.self) { i in
                    marker(conv.visionToView(model.weights[i], viewSize: size), color: resistanceAccent, label: weightLabel(i),
                           selected: model.weights.count > 1 && i == selectedWeight)
                }
            }
            if let d = dragPoint, dragging != nil {
                loupe(img, at: d, rect: rect)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { v in
                    if dragging == nil {
                        dragging = hit(v.startLocation, conv: conv, size: size)
                        if case .weight(let i) = dragging { selectedWeight = i }
                    }
                    guard let h = dragging else { return }
                    let p = clamp(v.location, to: rect)
                    dragPoint = p
                    if let vp = conv.viewToVision(p, viewSize: size) { set(h, vp) }
                }
                .onEnded { v in
                    defer { dragging = nil; dragPoint = nil }
                    if dragging == nil, hypot(v.translation.width, v.translation.height) < 10,
                       let vp = conv.viewToVision(v.location, viewSize: size) {
                        place(vp)
                    }
                }
        )
    }

    private func weightLabel(_ i: Int) -> String {
        let kg = i < model.loads.count ? model.loads[i] : 0
        let base = model.weights.count > 1 ? String(localized: "Plate \(i + 1)") : String(localized: "Plate")
        return kg > 0 ? "\(base) · \(WU.displayText(kg))\(WU.s)" : base
    }

    private func marker(_ p: CGPoint, color: Color, label: String, selected: Bool = false) -> some View {
        ZStack {
            Circle().fill(color).frame(width: 20, height: 20)
                .overlay(Circle().stroke(.white, lineWidth: 3))
            if selected { Circle().stroke(.white, lineWidth: 2).frame(width: 34, height: 34) }
            Text(label).font(.caption.bold()).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(0.55)))
                .fixedSize()
                .offset(y: -24)
        }
        .position(p)
        .allowsHitTesting(false)
    }

    /// 放大镜：显示手指下方的画面放大 2.5 倍，放在手指上方，免得被手指挡住
    private func loupe(_ img: CGImage, at p: CGPoint, rect: CGRect) -> some View {
        let L = loupeSize
        let w = rect.width * zoom, h = rect.height * zoom
        let cx = L / 2 - (p.x - rect.minX) * zoom + w / 2
        let cy = L / 2 - (p.y - rect.minY) * zoom + h / 2
        let above = p.y - L / 2 - 50
        let y = above > L / 2 ? above : p.y + L / 2 + 50
        return ZStack {
            Color.black
            Image(decorative: img, scale: 1).resizable().frame(width: w, height: h).position(x: cx, y: cy)
            Path { path in
                path.move(to: CGPoint(x: L / 2, y: L / 2 - 14)); path.addLine(to: CGPoint(x: L / 2, y: L / 2 + 14))
                path.move(to: CGPoint(x: L / 2 - 14, y: L / 2)); path.addLine(to: CGPoint(x: L / 2 + 14, y: L / 2))
            }
            .stroke(.white, lineWidth: 1.5)
        }
        .frame(width: L, height: L)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white, lineWidth: 3))
        .shadow(radius: 6)
        .position(x: p.x, y: y)
        .allowsHitTesting(false)
    }

    // MARK: 点的增删改

    private func hit(_ p: CGPoint, conv: VideoCoordinateConverter, size: CGSize) -> Handle? {
        var best: (Handle, CGFloat)?
        func consider(_ h: Handle, _ v: CGPoint?) {
            guard let v else { return }
            let q = conv.visionToView(v, viewSize: size)
            let d = hypot(q.x - p.x, q.y - p.y)
            if d < hitRadius && (best == nil || d < best!.1) { best = (h, d) }
        }
        if model.modality == .plateLinkage && model.useFourBar {
            for i in model.fourBarPoints.indices { consider(.fourBar(i), model.fourBarPoints[i]) }
            return best?.0
        }
        consider(.pivot, model.pivot)
        consider(.pulley, model.pulley)
        for i in model.weights.indices { consider(.weight(i), model.weights[i]) }
        return best?.0
    }

    private func set(_ h: Handle, _ v: CGPoint) {
        switch h {
        case .pivot: model.pivot = v
        case .pulley: model.pulley = v
        case .weight(let i): if i < model.weights.count { model.weights[i] = v }
        case .fourBar(let i): if i < model.fourBarPoints.count { model.fourBarPoints[i] = v }
        }
    }

    private func place(_ v: CGPoint) {
        switch model.modality {
        case .plateLoadedLever:
            if model.pivot == nil {
                model.pivot = v
            } else if model.weights.count < ResistanceFlowModel.maxWeights {
                model.weights.append(v)
                model.loads.append(0)
                selectedWeight = model.weights.count - 1
            }
        case .plateLinkage:
            if model.useFourBar {
                if model.fourBarPoints.count < 5 {
                    model.fourBarPoints.append(v)
                    if model.fourBarPoints.count == 5 {
                        model.weights = [v]
                        model.loads = [0]
                    }
                }
            } else {
                model.weights = [v]
                if model.loads.isEmpty { model.loads = [0] }
                selectedWeight = 0
            }
        case .cablePulley:
            model.pulley = v
        default: break
        }
    }

    private func undo() {
        switch model.modality {
        case .plateLoadedLever:
            if !model.weights.isEmpty {
                model.weights.removeLast()
                if !model.loads.isEmpty { model.loads.removeLast() }
                selectedWeight = max(0, model.weights.count - 1)
            } else {
                model.pivot = nil
            }
        case .plateLinkage:
            if model.useFourBar {
                if !model.fourBarPoints.isEmpty { model.fourBarPoints.removeLast() }
            } else {
                model.weights = []
                model.loads = []
            }
        default:
            model.pulley = nil
        }
    }

    private func clamp(_ p: CGPoint, to r: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, r.minX + 0.5), r.maxX - 0.5), y: min(max(p.y, r.minY + 0.5), r.maxY - 0.5))
    }

    // MARK: 底部

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.modality == .plateLoadedLever || model.modality == .plateLinkage {
                VStack(spacing: 4) {
                    Button {
                        model.runAILinkageDetection()
                    } label: {
                        Text("✦ AI Linkage Detection")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                LinearGradient(
                                    colors: [Color(hex: 0xe8590c), Color(hex: 0xe64980), Color(hex: 0x7950f2)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    Text("Auto-detects pivots, links, and plates from your video (~10s)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            if model.modality == .plateLinkage {
                Toggle("I can see the linkage (more accurate)", isOn: $model.useFourBar)
                    .font(.footnote.bold())
                    .tint(resistanceAccent)
                    .foregroundStyle(.white)
            }
            if (model.modality == .plateLoadedLever || model.modality == .plateLinkage), !model.weights.isEmpty, selectedWeight < model.weights.count {
                HStack(spacing: 6) {
                    Text(model.weights.count > 1 ? String(localized: "Plate \(selectedWeight + 1) load") : String(localized: "Plate load"))
                        .font(.footnote).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(displayLoadOptions, id: \.self) { val in
                                let currentKg = selectedWeight < model.loads.count ? model.loads[selectedWeight] : 0
                                let currentDisp = currentKg > 0 ? WU.display(currentKg) : 0
                                let on = abs(currentDisp - val) < 0.01
                                Button {
                                    while model.loads.count < model.weights.count { model.loads.append(0) }
                                    model.loads[selectedWeight] = val == 0 ? 0 : WU.toKg(val)
                                } label: {
                                    Text(val == 0 ? String(localized: "Skip") : fmtNum(val)).font(.footnote.weight(on ? .bold : .regular))
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Capsule().fill(on ? resistanceAccent : .white.opacity(0.14)))
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                            }
                            Text(WU.s).font(.footnote).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                if model.weights.count > 1 {
                    Text("Tap a plate marker to switch; leave blank to assume equal weight").font(.caption).foregroundStyle(.white.opacity(0.6))
                }
            }
            Text("Hold and drag any dot to fine-tune with a magnifier").font(.caption).foregroundStyle(.white.opacity(0.6))
            if let e = model.error { Text(e).font(.footnote).foregroundStyle(Color(hex: 0xffa94d)) }
            HStack(spacing: 8) {
                Button { undo() } label: {
                    Text("Undo").font(.subheadline.bold())
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.16)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(model.pivot == nil && model.weights.isEmpty && model.pulley == nil && model.fourBarPoints.isEmpty)
                Button { model.run() } label: {
                    Text("Analyze").font(.headline)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(model.anchorsComplete ? resistanceAccent : .white.opacity(0.1)))
                        .foregroundStyle(.white.opacity(model.anchorsComplete ? 1 : 0.4))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                .disabled(!model.anchorsComplete)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.1)))
        .padding(.horizontal, 16).padding(.bottom, 12)
    }
}
