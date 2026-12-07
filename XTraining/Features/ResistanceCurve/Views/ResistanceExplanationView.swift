import SwiftUI
import CoreGraphics

/// 在录的第一帧上画出阻力的来历：转轴 / 关节、挂片 / 手、重力方向、力臂；可切换起点 / 中段 / 终点
struct ResistanceOverlayView: View {
    let result: ResistanceAnalysisResult
    let image: CGImage
    let converter: VideoCoordinateConverter
    @State private var index = 2

    private let armColor = Color(hex: 0xffd43b)
    private let gravityColor = Color(hex: 0xff6b6b)
    private let pathColor = Color(hex: 0xffa94d)
    private let pivotColor = Color(hex: 0x4dabf7)

    var body: some View {
        let keys = result.keyFrames ?? []
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: size.width, height: size.height)
                    Color.black.opacity(0.35)
                    if keys.indices.contains(index) {
                        drawing(keys: keys, current: index, size: size)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 20).onEnded { v in
                    if v.translation.width < -30 { index = min(keys.count - 1, index + 1) }
                    if v.translation.width > 30 { index = max(0, index - 1) }
                })
            }
            .frame(height: overlayHeight)
            .background(Color(hex: 0x1d2025))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Picker("Position", selection: $index) {
                ForEach(keys.indices, id: \.self) { i in Text(displayLabel(keys[i].label)).tag(i) }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                legend(pivotColor, "●", result.modality == .plateLoadedLever ? String(localized: "Pivot") : String(localized: "Joint"))
                legend(armColor, "━", result.modality == .cablePulley ? String(localized: "Cable") : String(localized: "Moment Arm"))
                if result.modality != .cablePulley { legend(gravityColor, "↓", String(localized: "Gravity")) }
                legend(pathColor, "┅", String(localized: "Path"))
            }
            .font(.caption2)
        }
        .animation(.easeInOut(duration: 0.25), value: index)
    }

    private func displayLabel(_ raw: String) -> String {
        switch raw {
        case "起点": return String(localized: "Start")
        case "中段": return String(localized: "Mid")
        case "终点": return String(localized: "End")
        default: return raw
        }
    }

    private var overlayHeight: CGFloat {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard w > 0 else { return 300 }
        return min(420, max(220, 330 * h / w))
    }

    private func legend(_ c: Color, _ mark: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Text(mark).foregroundStyle(c).bold()
            Text(text).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }

    private func v(_ p: PlanePoint, _ size: CGSize) -> CGPoint {
        converter.visionToView(converter.engineToVision(p.cgPoint), viewSize: size)
    }

    // MARK: 画图

    @ViewBuilder
    private func drawing(keys: [ResistanceKeyFrame], current: Int, size: CGSize) -> some View {
        let k = keys[current]
        let start = keys[0]
        switch result.modality {
        case .plateLoadedLever:
            if let pv = result.pivotPoint {
                lever(pivot: v(pv, size), key: k, start: current == 0 ? nil : start, size: size)
            }
        case .cablePulley:
            if let j = k.joint, let h = k.hand, let c = result.pulleyPoint {
                cable(joint: v(j, size), hand: v(h, size), pulley: v(c, size), key: k,
                      startHand: current == 0 ? nil : start.hand.map { v($0, size) })
            }
        case .freeWeight:
            if let j = k.joint, let h = k.hand {
                limb(joint: v(j, size), hand: v(h, size), key: k,
                     startHand: current == 0 ? nil : start.hand.map { v($0, size) }, size: size)
            }
        case .selectorizedCam, .plateLinkage:
            EmptyView()
        }
    }

    /// 挂片杠杆：起点虚影 + 当前杠杆 + 重力箭头 + 水平力臂
    private func lever(pivot p: CGPoint, key k: ResistanceKeyFrame, start: ResistanceKeyFrame?, size: CGSize) -> some View {
        let ws = k.weights.map { v($0, size) }
        let ghost = start?.weights.map { v($0, size) } ?? []
        let far = ws.max { abs($0.x - p.x) < abs($1.x - p.x) } ?? p
        let armY = max(16, p.y - 26)
        let phaseLabel = displayLabel(k.label)
        return ZStack(alignment: .topLeading) {
            // 开始的杠杆（淡色虚影）
            ForEach(ghost.indices, id: \.self) { i in
                line(p, ghost[i]).stroke(.white.opacity(0.32), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                Circle().stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .frame(width: 30, height: 30).position(ghost[i])
            }
            if let g = ghost.first {
                label(String(localized: "Start"), .white.opacity(0.85)).position(x: g.x, y: min(size.height - 14, g.y + 24))
            }
            // 动作轨迹：开始挂片 → 当前挂片的圆弧
            if let g = ghost.first, let w = ws.first { arc(center: p, from: g, to: w).stroke(pathColor, style: StrokeStyle(lineWidth: 2.5, dash: [6, 5])) }
            // 当前杠杆（实线）
            ForEach(ws.indices, id: \.self) { i in
                line(p, ws[i]).stroke(Color(white: 0.88), style: StrokeStyle(lineWidth: 9, lineCap: .round))
            }
            ForEach(ws.indices, id: \.self) { i in
                arrow(from: CGPoint(x: ws[i].x, y: ws[i].y + 14), length: 46).stroke(gravityColor, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
            // 力臂：转轴到最远挂片的水平距离
            line(CGPoint(x: p.x, y: armY), CGPoint(x: far.x, y: armY)).stroke(armColor, lineWidth: 4)
            line(CGPoint(x: far.x, y: armY), far).stroke(armColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            line(CGPoint(x: p.x, y: armY - 8), CGPoint(x: p.x, y: min(size.height - 4, p.y + 120))).stroke(armColor.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            label(String(localized: "\(phaseLabel) arm \(Int(k.armPercent.rounded()))%"), armColor).position(x: (p.x + far.x) / 2, y: max(10, armY - 13))
            if let a = k.angleDeg { label(angleText(a), .white).position(x: p.x + (far.x >= p.x ? 34 : -34), y: p.y + 22) }
            dot(p, pivotColor, 10)
            label(String(localized: "Pivot"), .white).position(x: p.x + (far.x >= p.x ? -26 : 26), y: p.y)
            ForEach(ws.indices, id: \.self) { i in dot(ws[i], resistanceAccent, 9) }
            if let w = ws.first {
                label(phaseLabel, resistanceAccent).position(x: w.x, y: max(14, w.y - 22))
            }
        }
    }

    /// 绳索：手臂 + 绳子 + 夹角
    private func cable(joint j: CGPoint, hand h: CGPoint, pulley c: CGPoint, key k: ResistanceKeyFrame, startHand: CGPoint?) -> some View {
        ZStack(alignment: .topLeading) {
            if let s = startHand {
                line(j, s).stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                arc(center: j, from: s, to: h).stroke(pathColor, style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
            }
            line(h, c).stroke(armColor, style: StrokeStyle(lineWidth: 2.5, dash: [7, 4]))
            line(j, h).stroke(Color(white: 0.9), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            dot(c, Color(white: 0.7), 8)
            label(String(localized: "Pulley"), .white).position(x: c.x, y: c.y - 16)
            dot(j, pivotColor, 9)
            dot(h, resistanceAccent, 9)
            let angleStr = k.angleDeg.map { "\(Int($0.rounded()))°" } ?? "—"
            label(String(localized: "Angle \(angleStr) · Arm \(Int(k.armPercent.rounded()))%"), armColor)
                .position(x: h.x, y: h.y + 22)
        }
    }

    /// 自由重量：手臂 + 重力 + 关节到手的水平距离
    private func limb(joint j: CGPoint, hand h: CGPoint, key k: ResistanceKeyFrame, startHand: CGPoint?, size: CGSize) -> some View {
        let armY = min(size.height - 14, max(j.y, h.y) + 30)
        return ZStack(alignment: .topLeading) {
            if let s = startHand {
                line(j, s).stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                arc(center: j, from: s, to: h).stroke(pathColor, style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
            }
            line(j, h).stroke(Color(white: 0.9), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            arrow(from: CGPoint(x: h.x, y: h.y + 12), length: 42).stroke(gravityColor, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            line(CGPoint(x: j.x, y: armY), CGPoint(x: h.x, y: armY)).stroke(armColor, lineWidth: 4)
            line(j, CGPoint(x: j.x, y: armY)).stroke(armColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            label(String(localized: "Arm \(Int(k.armPercent.rounded()))%"), armColor).position(x: (j.x + h.x) / 2, y: min(size.height - 8, armY + 13))
            dot(j, pivotColor, 9)
            dot(h, resistanceAccent, 9)
            if let a = k.angleDeg { label(angleText(a), .white).position(x: j.x, y: j.y - 18) }
        }
    }

    private func angleText(_ a: Double) -> String {
        let v = Int(abs(a).rounded())
        return v <= 3 ? String(localized: "Level") : (a < 0 ? String(localized: "Down \(v)°") : String(localized: "Up \(v)°"))
    }

    // MARK: 小零件

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in p.move(to: a); p.addLine(to: b) }
    }

    private func arrow(from a: CGPoint, length: CGFloat) -> Path {
        Path { p in
            let b = CGPoint(x: a.x, y: a.y + length)
            p.move(to: a); p.addLine(to: b)
            p.move(to: CGPoint(x: b.x - 6, y: b.y - 8)); p.addLine(to: b); p.addLine(to: CGPoint(x: b.x + 6, y: b.y - 8))
        }
    }

    /// 以 center 为圆心，从 a 转到 b 的短弧（半径取 b 到圆心的距离）
    private func arc(center c: CGPoint, from a: CGPoint, to b: CGPoint) -> Path {
        let r = hypot(b.x - c.x, b.y - c.y)
        let a0 = atan2(a.y - c.y, a.x - c.x), a1 = atan2(b.y - c.y, b.x - c.x)
        var d = a1 - a0
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        return Path { p in
            p.addArc(center: c, radius: r, startAngle: .radians(Double(a0)), endAngle: .radians(Double(a0 + d)), clockwise: d < 0)
        }
    }

    private func dot(_ p: CGPoint, _ c: Color, _ r: CGFloat) -> some View {
        Circle().fill(c).frame(width: r * 2, height: r * 2)
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .position(p)
    }

    private func label(_ s: String, _ c: Color) -> some View {
        Text(s).font(.caption.bold()).foregroundStyle(c)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(.black.opacity(0.45)))
            .fixedSize()
    }
}

/// “为什么是这个阻力”：三句解释 + 起点 / 中段 / 终点力臂对比条
struct ResistanceWhyCard: View {
    let result: ResistanceAnalysisResult

    var body: some View {
        let lines = result.explanation ?? []
        let keys = result.keyFrames ?? []
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            ForEach(lines.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)").font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .frame(width: 22, height: 22).background(Circle().fill(resistanceAccent))
                    Text(lines[i]).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
            if keys.count == 3 {
                VStack(spacing: 7) {
                    ForEach(keys) { k in
                        HStack(spacing: 8) {
                            Text(displayKeyLabel(k.label))
                                .font(.caption)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(width: 40, alignment: .leading)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(.tertiarySystemFill))
                                    Capsule().fill(Color(hex: 0xfab005)).frame(width: max(6, g.size.width * CGFloat(k.armPercent / 100)))
                                }
                            }
                            .frame(height: 8)
                            Text("\(Int(k.armPercent.rounded()))%").font(.caption.bold()).frame(width: 38, alignment: .trailing)
                        }
                    }
                }
                .padding(.top, 2)
                Text(result.modality == .selectorizedCam ? String(localized: "Larger cam radius = higher resistance. These three bars show how the curve forms.") : String(localized: "Longer moment arm = higher resistance. These three bars show how the curve forms."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func displayKeyLabel(_ raw: String) -> String {
        switch raw {
        case "起点": return String(localized: "Start")
        case "中段": return String(localized: "Mid")
        case "终点": return String(localized: "End")
        default: return raw
        }
    }

    private var title: String {
        switch result.curvePattern {
        case .ascending: return String(localized: "Why does it get heavier?")
        case .descending: return String(localized: "Why does it get lighter?")
        case .bellShaped: return String(localized: "Why is it heaviest in the middle?")
        case .flat: return String(localized: "Why does it feel even throughout?")
        case .complex: return String(localized: "Why does resistance fluctuate?")
        }
    }
}

/// 其他器械的解释方式（小图示）
struct ResistanceOtherTypesCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How other equipment works").font(.subheadline.bold())
            row("point.topleft.down.to.point.bottomright.curvepath", String(localized: "Cable"), String(localized: "Draws the cable line and arm; closest to 90° feels heaviest."))
            row("dumbbell.fill", String(localized: "Dumbbell"), String(localized: "Draws the joint and wrist; greater horizontal distance feels heavier."))
            row("square.stack.3d.up.fill", String(localized: "Selectorized Cam"), String(localized: "Cam radius changes resistance; shown by typical model curve."))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func row(_ icon: String, _ name: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(.tertiarySystemFill)))
                .foregroundStyle(.secondary)
            (Text(name).bold() + Text(AppLang.isChinese ? "：" : ": ") + Text(text)).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
    }
}
