import SwiftUI
import CoreGraphics

/// 「AI 连杆识别」结果确认页：
/// 1) 顶部提示条（录屏 / 手晃提示）与识别失败兜底卡片
/// 2) 开始帧 / 拉到底帧左右对比（同一份结果：开始/结束各自画在该帧真实位置）
/// 3) 大号开始帧（可双指放大 + 「看一下 AI 怎么找的」位移箭头开关 + 半透明涂色 + 拖动圆点修正）
/// 4) 杆列表（色块 + 名称 + 把握%）+ 判断结论 + 「我来改」/「对，开始分析」
struct AILinkageResultView: View {
    @ObservedObject var model: ResistanceFlowModel

    @State private var handlePivot: CGPoint?
    @State private var platePivot: CGPoint?
    @State private var handleJoint: CGPoint?
    @State private var plateJoint: CGPoint?
    @State private var plateCenter: CGPoint?
    @State private var plateEnd: CGPoint?

    @State private var showFlowArrows = false
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var draggingHandle: DragHandle?

    private enum DragHandle: Equatable {
        case handlePivot, platePivot, handleJoint, plateJoint, plateCenter
    }

    private let handleBlue = Color(hex: 0x4dabf7)
    private let couplerYellow = Color(hex: 0xffd43b)
    private let plateGreen = Color(hex: 0x2f9e44)
    private let otherPurple = Color(hex: 0x9775fa)

    var body: some View {
        ScrollView {
            if let res = model.aiResult {
                VStack(alignment: .leading, spacing: 14) {
                    // 0. 录屏 / 手晃等友好提示
                    if !res.warningMessages.isEmpty {
                        warningCard(res.warningMessages)
                    }

                    if res.links.isEmpty || res.kind == .unrecognized {
                        unrecognizedCard(res)
                    } else {
                        // 1. 开始 vs 拉到底左右对比（与下面大图同一份结果）
                        if let sImg = res.startImage ?? model.firstFrame {
                            comparisonCard(res, startImg: sImg, endImg: res.endImage ?? sImg)
                        }

                        // 2. 大号开始帧（可双指放大 + 位移箭头开关 + 拖动圆点修正）
                        if let sImg = res.startImage ?? model.firstFrame {
                            annotatedStartCard(res, image: sImg)
                        }

                        // 3. 找到 N 根会动的杆 + 列表 + 判断
                        summaryCard(res)

                        // 4. 底部操作按钮
                        HStack(spacing: 10) {
                            Button {
                                model.editAILinkageManually(updatedResult(from: res))
                            } label: {
                                Text("Edit Manually")
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill)))
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                model.acceptAILinkage(updatedResult(from: res))
                            } label: {
                                Text("Looks Good, Analyze")
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(resistanceAccent))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(Color(.systemGroupedBackground))
        .onAppear {
            if let res = model.aiResult {
                handlePivot = res.handlePivotVision
                platePivot = res.platePivotVision
                handleJoint = res.handleJointVision
                plateJoint = res.plateJointVision
                plateCenter = res.plateCenterVision
                plateEnd = res.plateEndVision
            }
        }
    }

    // MARK: 0. 提示卡片 & 未识别兜底

    private func warningCard(_ messages: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(messages, id: \.self) { msg in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(resistanceAccent)
                        .padding(.top, 2)
                    Text(msg)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(resistanceAccent.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(resistanceAccent.opacity(0.35), lineWidth: 1)
                )
        )
    }

    private func unrecognizedCard(_ res: AILinkageResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let sImg = res.startImage ?? model.firstFrame {
                Image(decorative: sImg, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: 220)
                    .background(Color(hex: 0x1d2025))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(spacing: 8) {
                Image(systemName: "sparkles.slash")
                    .foregroundStyle(resistanceAccent)
                Text("Not Recognized")
                    .font(.headline)
            }

            Text(res.unrecognizedMessage ?? LinkageDetector.defaultUnrecognizedMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    model.back()
                } label: {
                    Text("Pick Another Video")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill)))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Button {
                    model.editAILinkageManually(updatedResult(from: res))
                } label: {
                    Text("Tap Plate Manually")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(resistanceAccent))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: 1. 开始 vs 拉到底对比卡（同一份结果：开始/结束按真实位置画）

    private func comparisonCard(_ res: AILinkageResult, startImg: CGImage, endImg: CGImage) -> some View {
        let primaryLink = res.links.first(where: { $0.role == .plateArm }) ?? res.links.first
        let activePivot = platePivot ?? handlePivot ?? primaryLink?.pivotVision
        let startEndPt = plateCenter ?? primaryLink?.startLineEndVision
        let endEndPt = plateEnd ?? primaryLink?.endLineEndVision

        return VStack(alignment: .leading, spacing: 8) {
            Text("Start vs. End Comparison")
                .font(.headline)
            HStack(spacing: 8) {
                compareFrame(
                    title: String(localized: "Start (plate low)"),
                    image: startImg,
                    pivot: activePivot,
                    plate: startEndPt,
                    hasPlate: plateCenter != nil,
                    isEnd: false
                )
                compareFrame(
                    title: String(localized: "End (plate lifted)"),
                    image: endImg,
                    pivot: activePivot,
                    plate: endEndPt,
                    hasPlate: plateEnd != nil,
                    isEnd: true
                )
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func compareFrame(title: String, image: CGImage, pivot: CGPoint?, plate: CGPoint?, hasPlate: Bool, isEnd: Bool) -> some View {
        let conv = VideoCoordinateConverter(uprightSize: CGSize(width: image.width, height: image.height))
        return VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size.width, height: size.height)
                    Color.black.opacity(0.24)

                    if let pv = pivot, let pl = plate {
                        let pV = conv.visionToView(pv, viewSize: size)
                        let wV = conv.visionToView(pl, viewSize: size)
                        Path { p in p.move(to: pV); p.addLine(to: wV) }
                            .stroke(isEnd ? resistanceAccent : handleBlue, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    }
                    if let pv = pivot {
                        let pV = conv.visionToView(pv, viewSize: size)
                        Circle().stroke(handleBlue, lineWidth: 2.5)
                            .frame(width: 22, height: 22).position(pV)
                        pillTag(String(localized: "Fixed → Pivot"), handleBlue)
                            .position(x: min(max(52, pV.x), size.width - 52), y: max(12, pV.y - 18))
                    }
                    if hasPlate, let pl = plate {
                        let wV = conv.visionToView(pl, viewSize: size)
                        Circle().stroke(resistanceAccent, lineWidth: 2.5)
                            .frame(width: 24, height: 24).position(wV)
                        pillTag(isEnd ? String(localized: "Plate lifted") : String(localized: "Plate"), resistanceAccent)
                            .position(x: min(max(44, wV.x), size.width - 44), y: min(size.height - 12, wV.y + 18))
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipped()
            }
            .frame(height: 155)
            .background(Color(hex: 0x1d2025))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 2. 大号开始帧（半透明涂色 + 位移箭头开关 + 标注 + 可双指放大 + 拖动圆点）

    private func annotatedStartCard(_ res: AILinkageResult, image: CGImage) -> some View {
        let conv = VideoCoordinateConverter(uprightSize: CGSize(width: image.width, height: image.height))
        let hConf = res.links.first(where: { $0.role == .handleArm })?.confidence ?? 70
        let pConf = res.links.first(where: { $0.role == .plateArm })?.confidence ?? 70
        let cConf = res.links.first(where: { $0.role == .coupler })?.confidence ?? 60

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Found \(res.links.count) moving links").font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer()
                Text("Pinch to zoom · Drag dots to adjust")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            HStack {
                Text("Same color = moving as one rigid link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer()
                Toggle("Show AI vectors", isOn: $showFlowArrows)
                    .toggleStyle(.switch)
                    .labelsHidden()
                Text("Show AI vectors")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size.width, height: size.height)
                    Color.black.opacity(0.28)

                    // 半透明涂色点云（同一份 res.links，彻底对齐）
                    ForEach(res.links) { link in
                        let col = roleColor(link.role)
                        ForEach(Array(link.samplePointsVision.enumerated()), id: \.offset) { _, pt in
                            Circle()
                                .fill(col.opacity(0.32))
                                .frame(width: 12, height: 12)
                                .position(conv.visionToView(pt, viewSize: size))
                        }
                    }

                    // 「看一下 AI 怎么找的」：叠加开始→结束同色小箭头
                    if showFlowArrows {
                        ForEach(res.links) { link in
                            let col = roleColor(link.role)
                            Path { path in
                                for fv in link.flowVectorsVision {
                                    let p0 = conv.visionToView(fv.start, viewSize: size)
                                    let p1 = conv.visionToView(fv.end, viewSize: size)
                                    let dx = p1.x - p0.x, dy = p1.y - p0.y
                                    let len = hypot(dx, dy)
                                    guard len > 3 else { continue }
                                    path.move(to: p0)
                                    path.addLine(to: p1)
                                    // 箭头两翼
                                    let ux = dx / len, uy = dy / len
                                    let head: CGFloat = min(7, len * 0.35)
                                    let left = CGPoint(x: p1.x - head * (ux * 0.8 + uy * 0.5),
                                                       y: p1.y - head * (uy * 0.8 - ux * 0.5))
                                    let right = CGPoint(x: p1.x - head * (ux * 0.8 - uy * 0.5),
                                                        y: p1.y - head * (uy * 0.8 + ux * 0.5))
                                    path.move(to: p1); path.addLine(to: left)
                                    path.move(to: p1); path.addLine(to: right)
                                }
                            }
                            .stroke(col, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        }
                    }

                    // 连杆黄线（③→④）
                    if let j1 = handleJoint, let j2 = plateJoint {
                        let v1 = conv.visionToView(j1, viewSize: size)
                        let v2 = conv.visionToView(j2, viewSize: size)
                        Path { p in p.move(to: v1); p.addLine(to: v2) }
                            .stroke(couplerYellow, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        let mid = CGPoint(x: (v1.x + v2.x) / 2, y: (v1.y + v2.y) / 2)
                        pillTag(cConf < 75 ? String(localized: "③④ Coupler? (\(cConf)%)") : String(localized: "③④ Coupler (\(cConf)%)"), couplerYellow)
                            .position(x: mid.x, y: max(14, mid.y - 16))
                    }

                    // 手柄杆转轴 ①
                    if let hp = handlePivot {
                        let v = conv.visionToView(hp, viewSize: size)
                        pivotCircle(v, color: handleBlue)
                        pillTag(hConf < 75 ? String(localized: "① Handle Pivot? (\(hConf)%)") : String(localized: "① Handle Pivot (\(hConf)%)"), handleBlue)
                            .position(x: min(max(72, v.x), size.width - 72), y: max(14, v.y - 22))
                    }

                    // 挂片杆转轴 ②
                    if let pp = platePivot {
                        let v = conv.visionToView(pp, viewSize: size)
                        pivotCircle(v, color: plateGreen)
                        pillTag(pConf < 75 ? String(localized: "② Plate Pivot? (\(pConf)%)") : String(localized: "② Plate Pivot (\(pConf)%)"), plateGreen)
                            .position(x: min(max(72, v.x), size.width - 72), y: max(14, v.y - 22))
                    }

                    // 接头小圆
                    if let j1 = handleJoint {
                        jointDot(conv.visionToView(j1, viewSize: size))
                    }
                    if let j2 = plateJoint {
                        jointDot(conv.visionToView(j2, viewSize: size))
                    }

                    // 挂片橙圈
                    if let pc = plateCenter {
                        let v = conv.visionToView(pc, viewSize: size)
                        Circle()
                            .stroke(resistanceAccent, lineWidth: 3)
                            .background(Circle().fill(resistanceAccent.opacity(0.24)))
                            .frame(width: 28, height: 28)
                            .position(v)
                        pillTag(String(localized: "Plate"), resistanceAccent)
                            .position(x: v.x, y: min(size.height - 14, v.y + 22))
                    }
                }
                .frame(width: size.width, height: size.height)
                .scaleEffect(zoomScale)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    MagnificationGesture()
                        .onChanged { val in
                            zoomScale = min(3.0, max(1.0, lastZoomScale * val))
                        }
                        .onEnded { _ in
                            lastZoomScale = zoomScale
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        zoomScale = 1.0
                        lastZoomScale = 1.0
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { v in
                            if draggingHandle == nil {
                                draggingHandle = nearestHandle(at: v.startLocation, conv: conv, size: size)
                            }
                            guard let h = draggingHandle,
                                  let vp = conv.viewToVision(v.location, viewSize: size) else { return }
                            switch h {
                            case .handlePivot: handlePivot = vp
                            case .platePivot: platePivot = vp
                            case .handleJoint: handleJoint = vp
                            case .plateJoint: plateJoint = vp
                            case .plateCenter:
                                plateCenter = vp
                                // 同步更新对比图里挂片在结束帧的位置
                                if let pl = res.links.first(where: { $0.role == .plateArm }) ?? res.links.first {
                                    let pv = platePivot ?? pl.pivotVision
                                    let rot = LinkageDetector.rotatePoint(vp, around: pv, by: pl.thetaRad)
                                    plateEnd = CGPoint(x: min(0.98, max(0.02, rot.x)), y: min(0.98, max(0.02, rot.y)))
                                }
                            }
                        }
                        .onEnded { _ in draggingHandle = nil }
                )
            }
            .frame(height: 260)
            .background(Color(hex: 0x1d2025))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    // MARK: 3. 杆列表 + 一句话判断

    private func summaryCard(_ res: AILinkageResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(res.links) { link in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(roleColor(link.role))
                        .frame(width: 14, height: 14)
                    Text(link.role.title)
                        .font(.subheadline.bold())
                    Text(link.isFixedPivot ? String(localized: "Fixed pivot") : String(localized: "Moving link"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(link.confidence)% conf.")
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        .foregroundStyle(link.confidence >= 50 ? .primary : resistanceAccent)
                }
            }

            Divider()

            Text(judgmentText(res))
                .font(.footnote.bold())
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func judgmentText(_ res: AILinkageResult) -> String {
        switch res.kind {
        case .singlePivot:
            return String(localized: "Detected: Single pivot — using moment-arm analysis. Drag dots to refine.")
        case .fourBar:
            if res.chosenAlgorithm == .fourBar {
                return String(localized: "Detected: Four-bar linkage — using four-bar model. Drag dots to refine.")
            }
            return String(localized: "Detected: Four-bar linkage (low confidence) — using plate lift ÷ hand travel. Drag dots to refine.")
        case .complex:
            return String(localized: "Detected: Complex linkage (6-bar, etc.) — using plate lift ÷ hand travel.")
        case .unrecognized:
            return res.unrecognizedMessage ?? LinkageDetector.defaultUnrecognizedMessage
        }
    }

    // MARK: 辅助

    private func roleColor(_ role: LinkageRole) -> Color {
        switch role {
        case .handleArm: return handleBlue
        case .coupler: return couplerYellow
        case .plateArm: return plateGreen
        case .other: return otherPurple
        }
    }

    private func pivotCircle(_ pt: CGPoint, color: Color) -> some View {
        Circle()
            .fill(color)
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .frame(width: 18, height: 18)
            .position(pt)
    }

    private func jointDot(_ pt: CGPoint) -> some View {
        Circle()
            .fill(couplerYellow)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .frame(width: 12, height: 12)
            .position(pt)
    }

    private func pillTag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(.black.opacity(0.72)))
            .fixedSize()
    }

    private func nearestHandle(at loc: CGPoint, conv: VideoCoordinateConverter, size: CGSize) -> DragHandle? {
        let candidates: [(DragHandle, CGPoint?)] = [
            (.handlePivot, handlePivot),
            (.platePivot, platePivot),
            (.handleJoint, handleJoint),
            (.plateJoint, plateJoint),
            (.plateCenter, plateCenter),
        ]
        var best: (DragHandle, CGFloat)?
        for (h, vp) in candidates {
            guard let vp else { continue }
            let p = conv.visionToView(vp, viewSize: size)
            let d = hypot(p.x - loc.x, p.y - loc.y)
            if d < 32 && (best == nil || d < best!.1) { best = (h, d) }
        }
        return best?.0
    }

    private func updatedResult(from res: AILinkageResult) -> AILinkageResult {
        var copy = res
        copy.handlePivotVision = handlePivot
        copy.platePivotVision = platePivot
        copy.handleJointVision = handleJoint
        copy.plateJointVision = plateJoint
        copy.plateCenterVision = plateCenter
        copy.plateEndVision = plateEnd
        return copy
    }
}
