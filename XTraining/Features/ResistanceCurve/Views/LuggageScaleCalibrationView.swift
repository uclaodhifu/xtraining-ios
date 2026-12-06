import SwiftUI
import Charts

/// 行李秤实测校准页：填 3~5 个 ROM% 位置的公斤读数，实时对比视频曲线与实测绿线并应用校准
struct LuggageScaleCalibrationView: View {
    @ObservedObject var model: ResistanceFlowModel
    @Environment(\.dismiss) private var dismiss

    @State private var rows: [ScaleReading] = [
        ScaleReading(romPercent: 0, loadKg: 10),
        ScaleReading(romPercent: 50, loadKg: 10),
        ScaleReading(romPercent: 100, loadKg: 10),
    ]

    private var validRows: [ScaleReading] {
        rows.filter { $0.loadKg > 0 }.sorted { $0.romPercent < $1.romPercent }
    }

    private var videoPoints: [ResistancePoint] {
        model.result?.points ?? []
    }

    private var calibratedPreview: [ResistancePoint] {
        guard let raw = model.result?.rawNodes, raw.count == ResistancePhysicsEngine.nodeCount, validRows.count >= 2 else {
            return videoPoints
        }
        let cal = ResistanceCalibration.applyScaleCalibration(videoCurve: raw, readings: validRows)
        let norm = ResistancePhysicsEngine.normalize(cal)
        return zip(ResistancePhysicsEngine.romNodes, norm).map {
            ResistancePoint(romPercent: $0, resistancePct: $1, muscleForcePct: nil)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Hook a luggage scale to the handle, pull along the motion path, and read the load at start, mid, and end.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    chartCard

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Scale Readings (3–5 points)").font(.headline)
                            Spacer()
                            if rows.count < 5 {
                                Button {
                                    rows.append(ScaleReading(romPercent: 25, loadKg: 10))
                                } label: {
                                    Label("Add Point", systemImage: "plus.circle.fill")
                                        .font(.caption.bold())
                                        .foregroundStyle(resistanceAccent)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ForEach($rows) { $row in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Position \(Int(row.romPercent.rounded()))%")
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    HStack(spacing: 4) {
                                        TextField("Load", value: loadDisplayBinding(for: $row), format: .number)
                                            .keyboardType(.decimalPad)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 76)
                                        Text(WU.s).font(.caption).foregroundStyle(.secondary)
                                    }
                                    if rows.count > 3 {
                                        Button {
                                            rows.removeAll { $0.id == row.id }
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                Slider(value: $row.romPercent, in: 0...100, step: 5)
                                    .tint(Color(hex: 0x2f9e44))
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))

                    Button {
                        model.applyScaleCalibration(validRows)
                        dismiss()
                    } label: {
                        Text("Apply Scale Calibration")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(validRows.count >= 2 ? Color(hex: 0x2f9e44) : Color(.systemGray4))
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(validRows.count < 2)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Luggage Scale Calibration")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if let existing = model.result?.scaleReadings, existing.count >= 2 {
                    rows = existing
                } else if !model.scaleReadings.isEmpty {
                    rows = model.scaleReadings
                }
            }
        }
    }

    private func loadDisplayBinding(for row: Binding<ScaleReading>) -> Binding<Double> {
        Binding(
            get: { row.wrappedValue.loadKg > 0 ? WU.display(row.wrappedValue.loadKg) : 0 },
            set: { row.wrappedValue.loadKg = $0 > 0 ? WU.toKg($0) : 0 }
        )
    }

    private var chartCard: some View {
        let maxKg = max(validRows.map(\.loadKg).max() ?? 1, 1e-6)
        let videoLabel = String(localized: "Video est.")
        let calibratedLabel = String(localized: "Calibrated")
        let measuredLabel = String(localized: "Measured")
        return VStack(alignment: .leading, spacing: 8) {
            Text("Video Curve vs. Measured Curve").font(.headline)
            Chart {
                ForEach(videoPoints) { p in
                    LineMark(
                        x: .value("Progress", p.romPercent),
                        y: .value("Resistance", p.resistancePct),
                        series: .value("Curve", videoLabel)
                    )
                    .foregroundStyle(Color(.systemGray))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(calibratedPreview) { p in
                    LineMark(
                        x: .value("Progress", p.romPercent),
                        y: .value("Resistance", p.resistancePct),
                        series: .value("Curve", calibratedLabel)
                    )
                    .foregroundStyle(resistanceAccent)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                }
                ForEach(validRows) { r in
                    let pct = r.loadKg / maxKg * 100
                    LineMark(
                        x: .value("Progress", r.romPercent),
                        y: .value("Resistance", pct),
                        series: .value("Curve", measuredLabel)
                    )
                    .foregroundStyle(Color(hex: 0x2f9e44))
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    PointMark(
                        x: .value("Progress", r.romPercent),
                        y: .value("Resistance", pct)
                    )
                    .foregroundStyle(Color(hex: 0x2f9e44))
                    .symbolSize(50)
                }
            }
            .chartYScale(domain: 0...108)
            .chartXScale(domain: 0...100)
            .frame(height: 170)

            HStack(spacing: 14) {
                legendDot(Color(.systemGray), videoLabel)
                legendDot(Color(hex: 0x2f9e44), measuredLabel)
                legendDot(resistanceAccent, calibratedLabel)
            }
            .font(.caption)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func legendDot(_ c: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}
