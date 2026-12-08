import SwiftUI
import Charts

// 体重记录（始终固定按 kg 输入与展示，不随训练重量 kg/lb 切换）
struct WeightView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var day = Day.nowDate

    static func parseInputKg(_ raw: String) -> Double? {
        guard let v = Double(raw.replacingOccurrences(of: ",", with: ".")), v > 0 else { return nil }
        return (v * 100).rounded() / 100
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("Date", selection: $day, in: ...max(Date(), Day.nowDate), displayedComponents: .date)
                    HStack {
                        NumField(value: $input, decimal: true, label: String(localized: "Body Weight"), placeholder: String(localized: "Body Weight"), font: .preferredFont(forTextStyle: .body), color: .label, align: .left)
                        Text(verbatim: "kg").foregroundStyle(.secondary)
                        Button("Log") {
                            if let kg = Self.parseInputKg(input) {
                                store.logWeight(kg, on: Day.str(day)); input = ""; Haptic.success(); hideKeyboard()
                            }
                        }
                        .bold().disabled(Self.parseInputKg(input) == nil)
                    }
                }
                if store.weights.count > 1 {
                    Section("Recent Trend") {
                        let rows = Array(store.weights.suffix(60))
                        let vals = rows.map { WU.display($0.kg, inLb: false) }
                        let pad = 1.0
                        let lo = (vals.min() ?? 0) - pad
                        let hi = (vals.max() ?? 0) + pad
                        Chart(rows) { r in
                            let v = WU.display(r.kg, inLb: false)
                            LineMark(x: .value("Date", Day.date(r.date)), y: .value("kg", v))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Brand.gradient)
                            PointMark(x: .value("Date", Day.date(r.date)), y: .value("kg", v))
                                .foregroundStyle(Brand.pink).symbolSize(20)
                        }
                        .chartYScale(domain: lo...hi)
                        .frame(height: 180)
                        .padding(.vertical, 8)
                    }
                }
                Section("History") {
                    if store.weights.isEmpty { Text("No records yet").foregroundStyle(.secondary) }
                    ForEach(Array(store.weights.reversed())) { r in
                        HStack {
                            Text(Day.label(r.date))
                            Spacer()
                            Text(verbatim: "\(WU.displayText(r.kg, inLb: false)) kg").monospacedDigit().bold()
                        }
                    }
                    .onDelete { idx in
                        let rev = Array(store.weights.reversed())
                        let ids = Set(idx.map { rev[$0].date })
                        store.weights.removeAll { ids.contains($0.date) }
                    }
                }
            }
            .navigationTitle("Body Weight").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
