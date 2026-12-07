import SwiftUI
import Charts
import CoreGraphics

/// 结果页「你的关节实际受力」卡：示意图（主关节 + 肢体 + 力方向橙箭头 + 黄色垂线力臂）+ 比例/力臂两格 + 三曲线对比 + 一句话结论
struct BodyLeverageCard: View {
    let result: ResistanceAnalysisResult
    let bodyLeverage: BodyLeverage
    let startImage: CGImage?
    let videoURL: URL?
    let converter: VideoCoordinateConverter?

    @Environment(\.colorScheme) private var colorScheme
    @State private var phase: Int = 1 // 0 = 开始, 1 = 结束
    @State private var endImage: CGImage?

    private let jointBlue = Color(hex: 0x4dabf7)
    private let armYellow = Color(hex: 0xffd43b)
    private let strengthGreen = Color(hex: 0x2f9e44)

    var body: some View {
        let activeImage = (phase == 1 ? (endImage ?? startImage) : startImage)
        let activeSnap = (phase == 1 ? bodyLeverage.keyEnd : bodyLeverage.keyStart)
        let limbTitle = bodyLeverage.isLowerBody ? String(localized: "Thigh : Shin") : String(localized: "Upper Arm : Forearm")
        let limbValue = String(format: "1 : %.2f", bodyLeverage.limbRatio)
        let isDeviated = bodyLeverage.limbRatioLabel.contains("偏")
            || bodyLeverage.limbRatioLabel.localizedCaseInsensitiveContains("short")
            || bodyLeverage.limbRatioLabel.localizedCaseInsensitiveContains("long")

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Actual Joint Load")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("Based on your body")
                    .font(.caption2.weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(strengthGreen)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(strengthGreen.opacity(0.14)))
                Spacer()
            }

            Text("The farther the machine force from your \(bodyLeverage.joint), the harder your \(bodyLeverage.joint) works")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let img = activeImage, let conv = converter {
                VStack(spacing: 8) {
                    GeometryReader { geo in
                        let size = geo.size
                        ZStack(alignment: .topLeading) {
                            Image(decorative: img, scale: 1)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: size.width, height: size.height)
                            Color.black.opacity(0.28)
                            schematic(snap: activeSnap, converter: conv, size: size)
                        }
                        .frame(width: size.width, height: size.height)
                        .clipped()
                    }
                    .frame(height: 200)
                    .background(Color(hex: 0x1d2025))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Picker("Position", selection: $phase) {
                        Text("Start").tag(0)
                        Text("End").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
            }

            // 两格：肢体比例 + 关节力臂
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(limbTitle).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(limbValue)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(bodyLeverage.limbRatioLabel)
                        .font(.caption2.bold())
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(isDeviated ? resistanceAccent : strengthGreen)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(bodyLeverage.joint) moment arm").font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("End \(Int(bodyLeverage.armEndPct.rounded()))%")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("Start 100%")
                        .font(.caption2)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
            }

            threeLineChart

            Text(bodyLeverage.conclusion)
                .font(.footnote.bold())
                .foregroundStyle(colorScheme == .dark ? Color.orange : Color(hex: 0xa34700))
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.orange.opacity(0.12))
                )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .task(id: result.endTime) {
            if let url = videoURL, let t = result.endTime {
                endImage = await VideoAnchorTracker.frame(url: url, at: t, maxSide: 960)
            }
        }
    }

    // MARK: 关节力臂示意图

    private func schematic(snap: BodyPoseSnapshot, converter conv: VideoCoordinateConverter, size: CGSize) -> some View {
        let toView: (CGPoint) -> CGPoint = { eng in
            conv.visionToView(conv.engineToVision(eng), viewSize: size)
        }
        let jEng = snap.joint.cgPoint
        let dEng = snap.distal.cgPoint
        let dirEng = snap.forceDir.cgPoint
        let dirLen = max(1e-6, hypot(Double(dirEng.x), Double(dirEng.y)))
        let ux = Double(dirEng.x) / dirLen
        let uy = Double(dirEng.y) / dirLen

        // 垂足：从关节向力线（过 dEng 沿 u）作垂线
        let rx = Double(jEng.x - dEng.x)
        let ry = Double(jEng.y - dEng.y)
        let proj = rx * ux + ry * uy
        let footEng = CGPoint(x: dEng.x + CGFloat(proj * ux), y: dEng.y + CGFloat(proj * uy))

        let arrowEndEng = CGPoint(x: dEng.x + CGFloat(0.12 * ux), y: dEng.y + CGFloat(0.12 * uy))
        let extAEng = CGPoint(x: dEng.x - CGFloat(0.25 * ux), y: dEng.y - CGFloat(0.25 * uy))
        let extBEng = CGPoint(x: dEng.x + CGFloat(0.25 * ux), y: dEng.y + CGFloat(0.25 * uy))

        let jV = toView(jEng)
        let dV = toView(dEng)
        let footV = toView(footEng)
        let arrowV = toView(arrowEndEng)
        let extAV = toView(extAEng)
        let extBV = toView(extBEng)

        return ZStack(alignment: .topLeading) {
            // 肢体连线
            if let prox = snap.proximal {
                let pV = toView(prox.cgPoint)
                seg(pV, jV).stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            if let mid = snap.mid {
                let mV = toView(mid.cgPoint)
                seg(jV, mV).stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                seg(mV, dV).stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            } else {
                seg(jV, dV).stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            }

            // 机器力方向虚线延长
            seg(extAV, extBV)
                .stroke(resistanceAccent.opacity(0.55), style: StrokeStyle(lineWidth: 1.8, dash: [5, 4]))

            // 机器力橙色箭头
            seg(dV, arrowV)
                .stroke(resistanceAccent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

            // 关节力臂（黄线：从主关节垂直到力线）
            seg(jV, footV)
                .stroke(armYellow, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

            // 主关节蓝点
            Circle()
                .fill(jointBlue)
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .frame(width: 14, height: 14)
                .position(jV)

            // 受力点橙点
            Circle()
                .fill(resistanceAccent)
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .frame(width: 11, height: 11)
                .position(dV)

            Text(bodyLeverage.joint)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(.black.opacity(0.62)))
                .position(x: jV.x, y: max(12, jV.y - 18))
        }
    }

    private func seg(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in p.move(to: a); p.addLine(to: b) }
    }

    // MARK: 三线图

    private var threeLineChart: some View {
        let roms = ResistancePhysicsEngine.romNodes
        let machine = result.points
        let torque = bodyLeverage.jointTorquePct
        let strength = bodyLeverage.personalStrengthPct ?? result.points.compactMap(\.muscleForcePct)

        let machineLabel = String(localized: "Machine")
        let jointLabel = String(localized: "\(bodyLeverage.joint) load")
        let strengthLabel = String(localized: "Your strength")

        return VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(machine) { p in
                    LineMark(
                        x: .value("Progress", p.romPercent),
                        y: .value("Ratio", p.resistancePct),
                        series: .value("Curve", machineLabel)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color(.systemGray))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(Array(zip(roms, torque).enumerated()), id: \.offset) { _, pair in
                    LineMark(
                        x: .value("Progress", pair.0),
                        y: .value("Ratio", pair.1),
                        series: .value("Curve", jointLabel)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(resistanceAccent)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                }
                if strength.count == roms.count {
                    ForEach(Array(zip(roms, strength).enumerated()), id: \.offset) { _, pair in
                        LineMark(
                            x: .value("Progress", pair.0),
                            y: .value("Ratio", pair.1),
                            series: .value("Curve", strengthLabel)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(strengthGreen)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    }
                }
            }
            .chartXScale(domain: 0...100)
            .chartYScale(domain: 0...108)
            .chartYAxis(.hidden)
            .frame(height: 165)

            HStack(spacing: 12) {
                legend(Color(.systemGray), dashed: true, text: machineLabel)
                legend(resistanceAccent, dashed: false, text: jointLabel)
                if strength.count == roms.count {
                    legend(strengthGreen, dashed: false, text: strengthLabel)
                }
            }
            .font(.caption2)
        }
    }

    private func legend(_ c: Color, dashed: Bool, text: String) -> some View {
        HStack(spacing: 4) {
            Path { p in p.move(to: CGPoint(x: 0, y: 2)); p.addLine(to: CGPoint(x: 14, y: 2)) }
                .stroke(c, style: StrokeStyle(lineWidth: dashed ? 2 : 3, dash: dashed ? [3, 2] : []))
                .frame(width: 14, height: 4)
            Text(text).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}
