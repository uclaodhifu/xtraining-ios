import SwiftUI
import Charts

// 体重（始终固定按 kg 输入与展示，不随训练重量 kg/lb 切换）
struct WeightView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var openSwipeID: String? = nil
    @State private var undo: UndoItem? = nil

    private static let tint = HomeChipColor.body

    static func parseInputKg(_ raw: String) -> Double? {
        guard let v = Double(raw.replacingOccurrences(of: ",", with: ".")), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }

    /// 历史里每条右边的灰字：和上一条比
    static func deltaText(_ kg: Double, previous: Double?) -> String? {
        guard let previous else { return nil }
        let d = ((kg - previous) * 10).rounded() / 10
        guard d != 0 else { return "0" }
        return (d > 0 ? "+" : "−") + fmtNum(abs(d))
    }

    var body: some View {
        let rows = store.weights.sorted { $0.date < $1.date }
        let last = rows.last
        let base = WeightTile.baseline30d(rows)
        let days = last.flatMap { l in base.map { Day.between($0.date, l.date) } } ?? 0
        let line = HeroCopy.weight(last: last?.kg, base: base?.kg, days: days)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let last {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: WeightTile.formattedKg(last.kg))
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(verbatim: "kg").font(.system(size: 20, weight: .semibold))
                    }
                    .foregroundStyle(Self.tint)
                    .padding(.horizontal, 8)
                    .accessibilityElement(children: .combine)
                }
                HeroText(title: line.title, detail: line.detail)
                if rows.count > 1 { chart(Array(rows.suffix(60))) }
                if !rows.isEmpty { history(rows) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .categoryPage(Self.tint)
        .navigationTitle("Body Weight")
        .navigationBarTitleDisplayMode(.large)
        .fullSwipeBack()
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                UndoBar(item: $undo)
                Button {
                    Haptic.tap()
                    adding = true
                } label: {
                    Text(verbatim: AppLang.isChinese ? "记体重" : "Log Weight")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HomeChipColor.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Capsule().fill(Self.tint))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .padding(.horizontal, 16)
                .accessibilityIdentifier("weightLogButton")
            }
            .frame(maxWidth: 720)
            .padding(.bottom, 8)
        }
        .sheet(isPresented: $adding) { WeightLogSheet().presentationDetents([.height(300)]) }
        .trackPerfPage("体重")
    }

    private func chart(_ rows: [WeightRow]) -> some View {
        let vals = rows.map(\.kg)
        let lo = (vals.min() ?? 0) - 1
        let hi = (vals.max() ?? 0) + 1
        return GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent Trend")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Self.tint)
                Chart {
                    ForEach(rows) { r in
                        AreaMark(x: .value("Date", Day.date(r.date)), yStart: .value("kg", lo), yEnd: .value("kg", r.kg))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [Self.tint.opacity(0.28), Self.tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Date", Day.date(r.date)), y: .value("kg", r.kg))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            .foregroundStyle(Self.tint)
                    }
                    if let last = rows.last {
                        PointMark(x: .value("Date", Day.date(last.date)), y: .value("kg", last.kg))
                            .foregroundStyle(Self.tint)
                            .symbolSize(110)
                    }
                }
                .chartYScale(domain: lo...hi)
                .frame(height: 180)
            }
        }
    }

    private func history(_ rows: [WeightRow]) -> some View {
        let list = Array(rows.enumerated().reversed())
        return GlassCard(cornerRadius: 28, padding: 0) {
            LazyVStack(spacing: 0) {
                ForEach(list, id: \.element.date) { i, r in
                    if i != rows.count - 1 { GlassDivider(inset: 16) }
                    HStack(spacing: 12) {
                        Text(Day.label(r.date)).font(.system(size: 16, weight: .medium))
                        Spacer()
                        if let d = Self.deltaText(r.kg, previous: i > 0 ? rows[i - 1].kg : nil) {
                            Text(verbatim: d).font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                        Text(verbatim: "\(WeightTile.formattedKg(r.kg)) kg").font(.system(size: 16, weight: .semibold))
                    }
                    .monospacedDigit()
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .contentShape(Rectangle())
                    .swipeToDelete(id: r.date, openID: $openSwipeID, actionLabel: String(localized: "Delete")) { delete(r) }
                }
            }
        }
    }

    private func delete(_ r: WeightRow) {
        openSwipeID = nil
        Haptic.tap()
        let animation: Animation = Motion.reduce ? .easeOut(duration: 0.16) : .snappy
        withAnimation(animation) { store.weights.removeAll { $0.date == r.date } }
        undo = UndoItem(message: AppLang.isChinese ? "已删除 \(Day.label(r.date))的体重" : "Deleted \(Day.label(r.date))") {
            withAnimation(animation) { store.logWeight(r.kg, on: r.date) }
        }
    }
}

/// 记一次体重：日期 + 数字
private struct WeightLogSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var day = Day.nowDate

    var body: some View {
        let kg = WeightView.parseInputKg(input)
        VStack(spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NumField(
                    value: $input,
                    decimal: true,
                    label: String(localized: "Body Weight"),
                    placeholder: store.latestWeightKg.map { WeightTile.formattedKg($0) } ?? "70",
                    font: .systemFont(ofSize: 48, weight: .bold),
                    color: .label,
                    align: .right
                )
                .frame(height: 60)
                Text(verbatim: "kg").font(.system(size: 20, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            DatePicker("Date", selection: $day, in: ...max(Date(), Day.nowDate), displayedComponents: .date)
                .font(.system(size: 17))
            Button {
                guard let kg else { return }
                withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) { store.logWeight(kg, on: Day.str(day)) }
                Haptic.success()
                dismiss()
            } label: {
                Text("Save")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(kg == nil ? Color.secondary : HomeChipColor.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Capsule().fill(kg == nil ? Color(.tertiarySystemFill) : HomeChipColor.body))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .disabled(kg == nil)
            .accessibilityIdentifier("weightSaveButton")
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(PageBackground(showGlow: false))
        .tint(HomeChipColor.body)
        .presentationDragIndicator(.visible)
    }
}
