import SwiftUI
import Charts

/// 结果页：结论卡 + 双曲线图（实线 = 器械阻力，虚线 = 肌肉发力能力，可拖动查看）+ 生物力学建议
struct ResistanceResultView: View {
    @ObservedObject var model: ResistanceFlowModel
    var names: [String] = []
    @Environment(\.colorScheme) private var colorScheme
    @State private var showEndEditor = false
    @State private var showScaleSheet = false

    var body: some View {
        ScrollView {
            if let r = model.result {
                VStack(alignment: .leading, spacing: 12) {
                    if let algo = r.algorithmLabel {
                        HStack(spacing: 6) {
                            Image(systemName: "cpu")
                                .font(.caption2)
                                .foregroundStyle(resistanceAccent)
                            Text(algo)
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
                    }

                    if let note = r.trackingQualityNote {
                        unreadableCard(r, note: note)
                        if let img = model.firstFrame, r.modality != .selectorizedCam, r.modality != .plateLinkage, (r.keyFrames ?? []).count == 3 {
                            ResistanceOverlayView(result: r, image: img,
                                                  converter: VideoCoordinateConverter(uprightSize: CGSize(width: img.width, height: img.height),
                                                                                      gravityRoll: model.gravityRoll))
                                .padding(12).background(card)
                        }
                    } else {
                        fitSection(r)
                        if let speed = r.speedWarning {
                            speedWarningCard(speed)
                        }
                        conclusion(r)
                        if let body = r.bodyLeverage, r.modality != .selectorizedCam {
                            BodyLeverageCard(
                                result: r,
                                bodyLeverage: body,
                                startImage: model.firstFrame,
                                videoURL: model.videoURL,
                                converter: model.converter ?? model.firstFrame.map {
                                    VideoCoordinateConverter(uprightSize: CGSize(width: $0.width, height: $0.height),
                                                             gravityRoll: model.gravityRoll)
                                }
                            )
                        }
                        if r.modality != .selectorizedCam,
                           let url = model.videoURL,
                           let endT = r.endTime,
                           model.lastInput != nil {
                            EndFrameConfirmCard(
                                result: r,
                                videoURL: url,
                                endTime: endT,
                                fallbackImage: model.firstFrame,
                                converter: model.converter ?? model.firstFrame.map {
                                    VideoCoordinateConverter(uprightSize: CGSize(width: $0.width, height: $0.height),
                                                             gravityRoll: model.gravityRoll)
                                },
                                onEdit: { showEndEditor = true }
                            )
                        }
                        if r.modality == .plateLinkage, let img = model.firstFrame {
                            LinkageStepOverlayCard(
                                result: r,
                                image: img,
                                converter: model.converter ?? VideoCoordinateConverter(uprightSize: CGSize(width: img.width, height: img.height),
                                                                                       gravityRoll: model.gravityRoll),
                                onPivotDrag: { model.applyPivotOverride($0) }
                            )
                        } else if let img = model.firstFrame, r.modality != .selectorizedCam, (r.keyFrames ?? []).count == 3 {
                            ResistanceOverlayView(result: r, image: img,
                                                  converter: VideoCoordinateConverter(uprightSize: CGSize(width: img.width, height: img.height),
                                                                                      gravityRoll: model.gravityRoll))
                                .padding(12).background(card)
                        }
                        if !(r.explanation ?? []).isEmpty { ResistanceWhyCard(result: r) }
                        ResistanceCurveChart(result: r, muscleTitle: model.effectiveMuscle?.title)
                            .padding(14).background(card)
                        advice(r)
                        if r.modality != .selectorizedCam && model.lastInput != nil {
                            Button {
                                showScaleSheet = true
                            } label: {
                                Label(r.scaleReadings == nil ? String(localized: "Calibrate with Luggage Scale") : String(localized: "Edit Scale Calibration"), systemImage: "scalemass.fill")
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                                    .foregroundStyle(Color(hex: 0x2f9e44))
                            }
                            .buttonStyle(.plain)
                        }
                        ResistanceOtherTypesCard()
                        saveSection
                    }
                }
                .padding(16)
            }
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showEndEditor) {
            EndFrameEditorView(model: model)
        }
        .sheet(isPresented: $showScaleSheet) {
            LuggageScaleCalibrationView(model: model)
        }
    }

    private func speedWarningCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            warning(text)
            Button {
                model.step = .entry
            } label: {
                Text("Record Again")
                    .font(.caption.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(resistanceAccent))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(card)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground))
    }

    // MARK: 看不清保护屏

    private func unreadableCard(_ r: ResistanceAnalysisResult, note: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                Text("Movement wasn't clear")
                    .font(.system(size: 23, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            HStack(spacing: 8) {
                stat(String(localized: "Start Angle"), angleShort(r.startAngleDeg, modality: r.modality))
                stat(String(localized: "End Angle"), angleShort(r.endAngleDeg, modality: r.modality))
                if let rot = r.rotationDeg {
                    stat(String(localized: "Detected Rotation"), "\(Int(rot.rounded()))°")
                }
            }
            warning(note)
            HStack(spacing: 10) {
                if !r.modality.requiredAnchors.isEmpty {
                    Button {
                        model.step = .anchors
                    } label: {
                        Text("Re-mark Plate")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(.tertiarySystemFill)))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    model.step = .entry
                } label: {
                    Text("Record Again")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(resistanceAccent))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16).background(card)
    }

    // MARK: 合不合适

    @ViewBuilder
    private func fitSection(_ r: ResistanceAnalysisResult) -> some View {
        if let fit = ResistanceFitEvaluator.evaluate(r, muscleTitle: model.effectiveMuscle?.title) {
            ResistanceFitCard(fit: fit, machineName: model.name)
        } else if r.lengthenedMatch == nil {
            Button {
                model.step = .entry
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.subheadline.bold())
                        .foregroundStyle(resistanceAccent)
                    Text("Select a target muscle to see how well this machine fits you")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(card)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 结论

    private func conclusion(_ r: ResistanceAnalysisResult) -> some View {
        let startPct = r.startResistancePct ?? r.points.first?.resistancePct ?? 0
        let endPct = r.endResistancePct ?? r.points.last?.resistancePct ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(r.curvePattern.title)
                    .font(.system(size: 26, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(badge(r.curvePattern))
                    .font(.caption.weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(resistanceAccent)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(resistanceAccent.opacity(0.14)))
            }
            Text(deltaSubtitle(start: startPct, end: endPct, fallback: r.curvePattern.shortText))
                .font(.subheadline).foregroundStyle(.secondary)

            // 第一排：开始阻力 → 结束阻力
            HStack(spacing: 8) {
                endpointTile(title: String(localized: "Start Resistance"), value: "\(Int(startPct.rounded()))%",
                             sub: r.modality == .plateLinkage
                                ? String(localized: "Lift \(Int(startPct.rounded())) per step")
                                : angleCaption(r.startAngleDeg, modality: r.modality),
                             accent: false)
                Image(systemName: "arrow.right")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                endpointTile(title: String(localized: "End Resistance"), value: "\(Int(endPct.rounded()))%",
                             sub: r.modality == .plateLinkage
                                ? String(localized: "Lift \(Int(endPct.rounded())) per step")
                                : angleCaption(r.endAngleDeg, modality: r.modality),
                             accent: true)
            }

            // 第二排：转了多少 / 做了 / 最吃力
            HStack(spacing: 8) {
                if let rot = r.rotationDeg {
                    stat(String(localized: "Rotation"), "\(Int(rot.rounded()))°")
                } else {
                    stat(String(localized: "Mode"), r.modality.title)
                }
                if let n = r.reps {
                    stat(String(localized: "Reps"), String(localized: "\(n) reps"))
                } else {
                    stat(String(localized: "Drop-off"), "-\(Int(r.dropoffPercent.rounded()))%")
                }
                stat(String(localized: "Peak Load"), peakLabel(r.peakRomPercent))
            }

            if r.modality == .plateLinkage {
                if let k = r.kinematics, k != .singlePivot {
                    Text("This is a \(k.title) machine — calculated by plate lift ÷ hand travel")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("This is a multi-link machine with no fixed pivot, so it's calculated from hand and plate motion rather than a single moment arm.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let emptyNote = r.emptyBarNote {
                Text(emptyNote)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16).background(card)
    }

    private func deltaSubtitle(start: Double, end: Double, fallback: String) -> String {
        let s = Int(start.rounded()), e = Int(end.rounded())
        let diff = e - s
        if abs(diff) <= 3 { return String(localized: "Nearly the same at start and end") }
        return diff > 0
            ? String(localized: "\(diff)% heavier at the end than the start")
            : String(localized: "\(-diff)% lighter at the end than the start")
    }

    private func endpointTile(title: String, value: String, sub: String, accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(value)
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(accent ? resistanceAccent : .primary)
            if !sub.isEmpty {
                Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    private func angleCaption(_ deg: Double?, modality: EquipmentModality) -> String {
        guard let d = deg else { return modality == .selectorizedCam ? String(localized: "Typical model") : "" }
        if modality == .cablePulley { return String(localized: "Cable angle \(Int(d.rounded()))°") }
        let v = Int(abs(d).rounded())
        if v <= 3 { return modality == .plateLoadedLever ? String(localized: "Lever level") : String(localized: "Arm level") }
        return d < 0 ? String(localized: "Down \(v)°") : String(localized: "Up \(v)°")
    }

    private func angleShort(_ deg: Double?, modality: EquipmentModality) -> String {
        guard let d = deg else { return "—" }
        if modality == .cablePulley { return "\(Int(d.rounded()))°" }
        let v = Int(abs(d).rounded())
        if v <= 3 { return String(localized: "Level") }
        return d < 0 ? String(localized: "Down \(v)°") : String(localized: "Up \(v)°")
    }

    private func peakLabel(_ rom: Int) -> String {
        if rom <= 30 { return String(localized: "Start") }
        if rom >= 70 { return String(localized: "End") }
        return String(localized: "Mid")
    }

    private func badge(_ p: CurvePattern) -> String {
        switch p {
        case .descending: return String(localized: "Start-heavy")
        case .ascending: return String(localized: "End-heavy")
        case .bellShaped: return String(localized: "Mid-heavy")
        case .flat: return String(localized: "Even")
        case .complex: return String(localized: "Variable")
        }
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(v).font(.system(size: 19, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    // MARK: 建议

    private func advice(_ r: ResistanceAnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Training Tips").font(.headline)
            if let m = r.lengthenedMatch {
                let c: Color = m >= 80 ? Color(hex: 0x2f9e44) : m >= 60 ? Color(hex: 0xf59f00) : Color(hex: 0xe03131)
                HStack {
                    Text("Lengthened Match").font(.subheadline)
                    Spacer()
                    Text("\(Int(m.rounded())) pts").font(.subheadline.bold()).foregroundStyle(c)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.tertiarySystemFill))
                        Capsule().fill(c).frame(width: g.size.width * CGFloat(m / 100))
                    }
                }
                .frame(height: 6)
            }
            if let w = r.peakWarning { warning(w) }
            if let w = r.camWarning { warning(w) }
            Text(r.coachingSummary).font(.subheadline).foregroundStyle(.primary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            if let s = r.trackingStability {
                Text("Tracking stability \(Int((s * 100).rounded()))%").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(16).background(card)
    }

    private func warning(_ s: String) -> some View {
        Text(s).font(.footnote)
            .foregroundStyle(colorScheme == .dark ? Color.orange : Color(hex: 0x946c00))
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.14)))
    }

    // MARK: 保存

    private var saveSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Save This Machine").font(.headline)
            TextField("Exercise name, e.g. Chest Press", text: $model.name)
                .textFieldStyle(.roundedBorder)
            if !names.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(names.prefix(12), id: \.self) { n in
                            let disp = DataVocab.exercise(n)
                            Button(disp) { model.selectName(display: disp, original: n) }
                                .font(.footnote).padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            TextField("Seat setting (optional)", text: $model.seat).textFieldStyle(.roundedBorder)
            Button { model.save() } label: {
                Text(model.saved ? String(localized: "Saved ✓") : String(localized: "Save")).font(.headline)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(model.saved ? Color(hex: 0x2f9e44) : Color.primary))
                    .foregroundStyle(Color(.systemBackground))
            }
            .buttonStyle(.plain)
            .disabled(model.name.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("Once saved, the Progress tab will use this curve for lengthened / mid / shortened analysis.").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(16).background(card)
    }
}

/// 双曲线图：器械阻力（实线 + 渐变）+ 肌肉发力能力（虚线），手指拖动看每个位置
struct ResistanceCurveChart: View {
    let result: ResistanceAnalysisResult
    var muscleTitle: String?
    @State private var selected: Double?

    private var machineSeries: String { String(localized: "Machine Resistance") }
    private var muscleSeries: String { String(localized: "Muscle Strength") }
    private var measuredSeries: String { String(localized: "Measured") }

    var body: some View {
        let pts = result.points
        let hasMuscle = pts.contains { $0.muscleForcePct != nil }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Resistance Profile").font(.headline)
                Spacer()
                Text("Drag to inspect").font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(pts) { p in
                    AreaMark(x: .value("ROM", p.romPercent), y: .value("Resistance", p.resistancePct))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [resistanceAccent.opacity(0.28), resistanceAccent.opacity(0)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("ROM", p.romPercent), y: .value("Resistance", p.resistancePct),
                             series: .value("Curve", machineSeries))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(resistanceAccent)
                        .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round))
                }
                if hasMuscle {
                    ForEach(pts) { p in
                        if let m = p.muscleForcePct {
                            LineMark(x: .value("ROM", p.romPercent), y: .value("Resistance", m),
                                     series: .value("Curve", muscleSeries))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Color(.systemGray))
                                .lineStyle(StrokeStyle(lineWidth: 2.2, dash: [6, 5]))
                        }
                    }
                }
                if let readings = result.scaleReadings, readings.count >= 2 {
                    let maxKg = max(readings.map(\.loadKg).max() ?? 1, 1e-6)
                    ForEach(readings) { sr in
                        let y = sr.loadKg / maxKg * 100
                        LineMark(x: .value("ROM", sr.romPercent), y: .value("Resistance", y),
                                 series: .value("Curve", measuredSeries))
                            .foregroundStyle(Color(hex: 0x2f9e44))
                            .lineStyle(StrokeStyle(lineWidth: 2.2))
                        PointMark(x: .value("ROM", sr.romPercent), y: .value("Resistance", y))
                            .foregroundStyle(Color(hex: 0x2f9e44))
                            .symbolSize(48)
                    }
                }
                if let s = selected, let p = point(at: s) {
                    RuleMark(x: .value("ROM", p.romPercent))
                        .foregroundStyle(Color(.systemGray3))
                        .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            Text(tooltip(p)).font(.caption.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(white: 0.12)))
                        }
                    PointMark(x: .value("ROM", p.romPercent), y: .value("Resistance", p.resistancePct))
                        .foregroundStyle(resistanceAccent).symbolSize(70)
                    if let m = p.muscleForcePct {
                        PointMark(x: .value("ROM", p.romPercent), y: .value("Resistance", m))
                            .foregroundStyle(Color(.systemGray)).symbolSize(45)
                    }
                }
            }
            .chartXScale(domain: 0...100)
            .chartYScale(domain: 0...110)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: [0, 50, 100]) { v in
                    AxisGridLine()
                    AxisValueLabel {
                        if let x = v.as(Double.self) {
                            Text(x == 0 ? String(localized: "0% Stretched") : x == 100 ? String(localized: "100% Shortened") : "50%").font(.caption2)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { v in
                                    guard let frame = proxy.plotFrame else { return }
                                    let x = v.location.x - g[frame].origin.x
                                    if let rom: Double = proxy.value(atX: x) {
                                        selected = min(100, max(0, (rom / 5).rounded() * 5))
                                    }
                                }
                                .onEnded { _ in }
                        )
                }
            }
            .frame(height: 200)
            .padding(.top, 18)
            HStack(spacing: 14) {
                legend(color: resistanceAccent, dashed: false, text: machineSeries)
                if hasMuscle {
                    legend(
                        color: Color(.systemGray),
                        dashed: true,
                        text: muscleTitle.map { String(localized: "\($0) strength") } ?? String(localized: "Muscle strength")
                    )
                }
            }
        }
    }

    private func point(at rom: Double) -> ResistancePoint? {
        result.points.min { abs($0.romPercent - rom) < abs($1.romPercent - rom) }
    }

    private func tooltip(_ p: ResistancePoint) -> String {
        if let m = p.muscleForcePct {
            return String(localized: "\(Int(p.romPercent))% · Load \(Int(p.resistancePct.rounded())) · Muscle \(Int(m.rounded()))")
        }
        return String(localized: "\(Int(p.romPercent))% · Load \(Int(p.resistancePct.rounded()))")
    }

    private func legend(color: Color, dashed: Bool, text: String) -> some View {
        HStack(spacing: 5) {
            Path { p in p.move(to: CGPoint(x: 0, y: 2)); p.addLine(to: CGPoint(x: 18, y: 2)) }
                .stroke(color, style: StrokeStyle(lineWidth: dashed ? 2 : 3, dash: dashed ? [4, 3] : []))
                .frame(width: 18, height: 4)
            Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

/// 结果页顶部「你和这台机器合不合适」卡：分数圆环 + 结论 + 三条理由 + 怎么调
struct ResistanceFitCard: View {
    let fit: ResistanceFit
    var machineName: String = ""
    @Environment(\.colorScheme) private var colorScheme
    @State private var ringProgress: Double = 0

    private var levelColor: Color {
        switch fit.level {
        case .good: return Color(hex: 0x2f9e44)
        case .ok: return Color(hex: 0xf59f00)
        case .poor: return colorScheme == .dark ? Color(hex: 0xff6b6b) : Color(hex: 0xe03131)
        }
    }

    private var tipTextColor: Color {
        switch fit.level {
        case .good: return Color(hex: 0x2f9e44)
        case .ok: return colorScheme == .dark ? Color(hex: 0xf59f00) : Color(hex: 0xa34700)
        case .poor: return colorScheme == .dark ? Color(hex: 0xff6b6b) : Color(hex: 0xe03131)
        }
    }

    private func markColor(_ mark: ResistanceFit.Mark) -> Color {
        switch mark {
        case .pass: return Color(hex: 0x2f9e44)
        case .warn: return Color(hex: 0xf59f00)
        case .fail: return colorScheme == .dark ? Color(hex: 0xff6b6b) : Color(hex: 0xe03131)
        }
    }

    private func markSymbol(_ mark: ResistanceFit.Mark) -> String {
        switch mark {
        case .pass: return "checkmark"
        case .warn: return "exclamationmark"
        case .fail: return "xmark"
        }
    }

    private var cardHeading: String {
        let trimmed = machineName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return String(localized: "You & This Machine")
        }
        return String(localized: "You & \(DataVocab.exercise(trimmed))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color(.tertiarySystemFill), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(levelColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(fit.score)")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 84, height: 84)
                .onAppear {
                    ringProgress = 0
                    withAnimation(.easeOut(duration: 0.6)) {
                        ringProgress = Double(fit.score) / 100
                    }
                }
                .onChange(of: fit.score) { _, newValue in
                    withAnimation(.easeOut(duration: 0.6)) {
                        ringProgress = Double(newValue) / 100
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(cardHeading)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        let personal = fit.isPersonal || fit.basisLabel == "按你的身材"
                        Text(fit.basisLabel)
                            .font(.caption2.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(personal ? Color(hex: 0x2f9e44) : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(personal ? Color(hex: 0x2f9e44).opacity(0.14) : Color(.tertiarySystemFill)))
                    }
                    Text(fit.headline)
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundStyle(levelColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(fit.subline)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(fit.reasons.enumerated()), id: \.offset) { _, reason in
                    HStack(alignment: .top, spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(markColor(reason.mark))
                            Image(systemName: markSymbol(reason.mark))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 24, height: 24)

                        (Text(reason.title).bold() + Text(AppLang.isChinese ? "：" : ": ") + Text(reason.detail))
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            (Text("How to adjust: ").bold() + Text(fit.tip))
                .font(.footnote)
                .foregroundStyle(tipTextColor)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(levelColor.opacity(0.14))
                )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}

/// 结果页「结束位置对吗？」卡：展示自动/手动找到的结束帧 + 开始/结束叠画 + 一键手动改
struct EndFrameConfirmCard: View {
    let result: ResistanceAnalysisResult
    let videoURL: URL
    let endTime: Double
    let fallbackImage: CGImage?
    let converter: VideoCoordinateConverter?
    let onEdit: () -> Void

    @State private var endImage: CGImage?
    private let pivotColor = Color(hex: 0x4dabf7)

    private var isManual: Bool { result.endIsManual == true }
    private var isLever: Bool { result.modality == .plateLoadedLever }

    private var subtitle: String {
        let rot = Int((result.rotationDeg ?? 0).rounded())
        let anglePhrase: String = {
            guard let d = result.endAngleDeg else { return "" }
            if result.modality == .cablePulley {
                return String(localized: "cable angle \(Int(d.rounded()))°")
            }
            let v = Int(abs(d).rounded())
            if v <= 3 {
                return isLever ? String(localized: "lever nearly horizontal") : String(localized: "arm nearly horizontal")
            }
            if d < 0 {
                return isLever ? String(localized: "lever angled down \(v)°") : String(localized: "arm angled down \(v)°")
            }
            return isLever ? String(localized: "lever angled up \(v)°") : String(localized: "arm angled up \(v)°")
        }()
        if anglePhrase.isEmpty {
            return isManual
                ? String(localized: "Your chosen farthest point: rotated \(rot)° total")
                : String(localized: "Auto-detected farthest point: rotated \(rot)° total")
        }
        return isManual
            ? String(localized: "Your chosen farthest point: \(anglePhrase), rotated \(rot)° total")
            : String(localized: "Auto-detected farthest point: \(anglePhrase), rotated \(rot)° total")
    }

    var body: some View {
        let img = endImage ?? fallbackImage
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text("Is the end position right?")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer()
                Text(isManual ? String(localized: "Edited") : String(localized: "Auto"))
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(isManual ? Color(hex: 0x2f9e44) : resistanceAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill((isManual ? Color(hex: 0x2f9e44) : resistanceAccent).opacity(0.14))
                    )
            }

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    if let img {
                        Image(decorative: img, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: size.width, height: size.height)
                    }
                    Color.black.opacity(0.24)
                    if let conv = converter {
                        overlay(converter: conv, size: size)
                    }
                    Text(formatVideoTime(endTime))
                        .font(.caption2.bold())
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(0.62)))
                        .padding(8)
                }
                .frame(width: size.width, height: size.height)
                .clipped()
            }
            .frame(height: 200)
            .background(Color(hex: 0x1d2025))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Button(action: onEdit) {
                Text("No, Let Me Edit")
                    .font(.subheadline.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    )
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            Text(isLever ? String(localized: "No need to edit if the dot is on the plate at the farthest point") : String(localized: "No need to edit if the dot is on your hand at the farthest point"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .task(id: endTime) {
            if let loaded = await VideoAnchorTracker.frame(url: videoURL, at: endTime, maxSide: 960) {
                endImage = loaded
            }
        }
    }

    @ViewBuilder
    private func overlay(converter conv: VideoCoordinateConverter, size: CGSize) -> some View {
        let toView: (PlanePoint) -> CGPoint = { pt in
            conv.visionToView(conv.engineToVision(pt.cgPoint), viewSize: size)
        }
        let keys = result.keyFrames ?? []
        if isLever, let pv = result.pivotPoint, keys.count >= 3 {
            let pV = toView(pv)
            let startV = keys[0].weights.first.map(toView)
            let endV = keys[2].weights.first.map(toView)
            ZStack(alignment: .topLeading) {
                if let s = startV {
                    line(pV, s)
                        .stroke(.white.opacity(0.45), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [6, 5]))
                    Circle()
                        .stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .frame(width: 22, height: 22)
                        .position(s)
                    badge(String(localized: "Start"), .white.opacity(0.9))
                        .position(x: s.x, y: min(size.height - 12, s.y + 18))
                }
                if let e = endV {
                    line(pV, e)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    Circle()
                        .fill(resistanceAccent)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 14, height: 14)
                        .position(e)
                    badge(String(localized: "End"), resistanceAccent)
                        .position(x: e.x, y: max(12, e.y - 18))
                }
                Circle()
                    .fill(pivotColor)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .position(pV)
            }
        } else if keys.count >= 3 {
            let startJ = keys[0].joint.map(toView)
            let startH = keys[0].hand.map(toView)
            let endJ = keys[2].joint.map(toView)
            let endH = keys[2].hand.map(toView)
            ZStack(alignment: .topLeading) {
                if let sj = startJ, let sh = startH {
                    line(sj, sh)
                        .stroke(.white.opacity(0.42), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [6, 5]))
                    badge(String(localized: "Start"), .white.opacity(0.85))
                        .position(x: sh.x, y: min(size.height - 12, sh.y + 16))
                }
                if let ej = endJ, let eh = endH {
                    line(ej, eh)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    Circle()
                        .fill(pivotColor)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 11, height: 11)
                        .position(ej)
                    Circle()
                        .fill(resistanceAccent)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 13, height: 13)
                        .position(eh)
                    badge(String(localized: "End"), resistanceAccent)
                        .position(x: eh.x, y: max(12, eh.y - 16))
                }
            }
        }
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in p.move(to: a); p.addLine(to: b) }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(.black.opacity(0.62)))
    }
}

/// 多连杆结果页「手每走一步，片升多少」卡：左图画手路线 4 格（+ 可拖动修正的拟合转轴蓝点），右图画 4 根橙色竖条
struct LinkageStepOverlayCard: View {
    let result: ResistanceAnalysisResult
    let image: CGImage
    let converter: VideoCoordinateConverter
    var onPivotDrag: (CGPoint) -> Void = { _ in }

    @State private var draggedPivot: CGPoint? = nil
    private let handBlue = Color(hex: 0x4dabf7)

    var body: some View {
        let pathPts = result.linkagePath ?? []
        let rises = result.linkageStepRises ?? [0, 0, 0, 0]
        let maxRise = max(rises.max() ?? 1, 1e-6)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Plate Lift per Step").font(.headline)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                if let k = result.kinematics {
                    Text(k.title)
                        .font(.caption.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(resistanceAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(resistanceAccent.opacity(0.14)))
                }
            }

            HStack(spacing: 10) {
                GeometryReader { geo in
                    let size = geo.size
                    let toView: (PlanePoint) -> CGPoint = { pt in
                        converter.visionToView(converter.engineToVision(pt.cgPoint), viewSize: size)
                    }
                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: size.width, height: size.height)
                        Color.black.opacity(0.28)

                        // 手的路线（蓝线，等分 4 格打点）
                        if pathPts.count >= 2 {
                            Path { p in
                                let first = toView(pathPts[0])
                                p.move(to: first)
                                for pt in pathPts.dropFirst() {
                                    p.addLine(to: toView(pt))
                                }
                            }
                            .stroke(handBlue, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))

                            ForEach(Array(pathPts.enumerated()), id: \.offset) { idx, pt in
                                Circle()
                                    .fill(idx == pathPts.count - 1 ? resistanceAccent : handBlue)
                                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                    .frame(width: 9, height: 9)
                                    .position(toView(pt))
                            }
                        }

                        // 自动找到的转轴蓝点（可拖动修正）
                        if let guess = result.guessedPivot {
                            let pt = draggedPivot ?? guess.cgCenter
                            let pv = converter.visionToView(converter.engineToVision(pt), viewSize: size)
                            ZStack {
                                Circle()
                                    .fill(handBlue.opacity(0.32))
                                    .frame(width: 28, height: 28)
                                Circle()
                                    .fill(handBlue)
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                                    .frame(width: 14, height: 14)
                                Text("Possible pivot")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(.black.opacity(0.65)))
                                    .offset(y: -22)
                            }
                            .position(pv)
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { v in
                                        if let vp = converter.viewToVision(v.location, viewSize: size) {
                                            draggedPivot = converter.visionToEngine(vp)
                                        }
                                    }
                                    .onEnded { _ in
                                        if let dp = draggedPivot {
                                            onPivotDrag(dp)
                                        }
                                    }
                            )
                        }

                        Text("Start → End")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(.black.opacity(0.62)))
                            .padding(8)
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                }
                .frame(height: 190)
                .background(Color(hex: 0x1d2025))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                // 右侧：4 根橙色竖条，格间留 4pt 空隙，越长越重
                VStack(alignment: .center, spacing: 6) {
                    Text("Plate Lift")
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(Array(rises.prefix(4).enumerated()), id: \.offset) { idx, val in
                            let h = max(12, CGFloat(val / maxRise) * 120)
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(resistanceAccent)
                                    .frame(width: 18, height: h)
                                Text("\(idx + 1)")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(height: 144, alignment: .bottom)
                    Text("Taller = heavier")
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}
