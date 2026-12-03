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
                    Text("行李秤勾住手柄，顺着动作方向拉，在开始、中段、结束停一下读数")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    chartCard

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("实测读数（3~5 个点）").font(.headline)
                            Spacer()
                            if rows.count < 5 {
                                Button {
                                    rows.append(ScaleReading(romPercent: 25, loadKg: 10))
                                } label: {
                                    Label("加一点", systemImage: "plus.circle.fill")
                                        .font(.caption.bold())
                                        .foregroundStyle(resistanceAccent)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ForEach($rows) { $row in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("位置 \(Int(row.romPercent.rounded()))%")
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    HStack(spacing: 4) {
                                        TextField("公斤", value: $row.loadKg, format: .number)
                                            .keyboardType(.decimalPad)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 76)
                                        Text("kg").font(.caption).foregroundStyle(.secondary)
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
                        Text("应用行李秤校准")
                            .font(.headline)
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
            .navigationTitle("用行李秤校准")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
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

    private var chartCard: some View {
        let maxKg = max(validRows.map(\.loadKg).max() ?? 1, 1e-6)
        return VStack(alignment: .leading, spacing: 8) {
            Text("视频曲线 vs 实测曲线").font(.headline)
            Chart {
                ForEach(videoPoints) { p in
                    LineMark(
                        x: .value("进度", p.romPercent),
                        y: .value("阻力", p.resistancePct),
                        series: .value("曲线", "视频估算")
                    )
                    .foregroundStyle(Color(.systemGray))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(calibratedPreview) { p in
                    LineMark(
                        x: .value("进度", p.romPercent),
                        y: .value("阻力", p.resistancePct),
                        series: .value("曲线", "校准后")
                    )
                    .foregroundStyle(resistanceAccent)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                }
                ForEach(validRows) { r in
                    let pct = r.loadKg / maxKg * 100
                    LineMark(
                        x: .value("进度", r.romPercent),
                        y: .value("阻力", pct),
                        series: .value("曲线", "实测曲线")
                    )
                    .foregroundStyle(Color(hex: 0x2f9e44))
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    PointMark(
                        x: .value("进度", r.romPercent),
                        y: .value("阻力", pct)
                    )
                    .foregroundStyle(Color(hex: 0x2f9e44))
                    .symbolSize(50)
                }
            }
            .chartYScale(domain: 0...108)
            .chartXScale(domain: 0...100)
            .frame(height: 170)

            HStack(spacing: 14) {
                legendDot(Color(.systemGray), "视频估算")
                legendDot(Color(hex: 0x2f9e44), "实测曲线")
                legendDot(resistanceAccent, "校准后")
            }
            .font(.caption)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func legendDot(_ c: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary)
        }
    }
}
