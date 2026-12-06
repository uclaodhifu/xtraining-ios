import SwiftUI
import Charts

// 体重记录
struct WeightView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var day = Day.nowDate

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("Date", selection: $day, in: ...max(Date(), Day.nowDate), displayedComponents: .date)
                    HStack {
                        NumField(value: $input, decimal: true, label: String(localized: "Body Weight"), placeholder: String(localized: "Body Weight"), font: .preferredFont(forTextStyle: .body), color: .label, align: .left)
                        Text(WU.s).foregroundStyle(.secondary)
                        Button("Log") {
                            if let v = Double(input.replacingOccurrences(of: ",", with: ".")), v > 0 {
                                store.logWeight(WU.toKg(v), on: Day.str(day)); input = ""; Haptic.success(); hideKeyboard()
                            }
                        }
                        .bold().disabled(Double(input.replacingOccurrences(of: ",", with: ".")) == nil)
                    }
                }
                if store.weights.count > 1 {
                    Section("Recent Trend") {
                        let rows = Array(store.weights.suffix(60))
                        let vals = rows.map { WU.display($0.kg) }
                        let pad = WU.lb ? 2.0 : 1.0
                        let lo = (vals.min() ?? 0) - pad
                        let hi = (vals.max() ?? 0) + pad
                        Chart(rows) { r in
                            let v = WU.display(r.kg)
                            LineMark(x: .value("Date", Day.date(r.date)), y: .value(WU.s, v))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Brand.gradient)
                            PointMark(x: .value("Date", Day.date(r.date)), y: .value(WU.s, v))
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
                            Text("\(WU.displayText(r.kg)) \(WU.s)").monospacedDigit().bold()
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
