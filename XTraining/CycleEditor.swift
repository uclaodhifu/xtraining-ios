import SwiftUI

// 周期计划：几天一圈，每天练什么
struct CycleEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var c = Cycle()
    @State private var days: [CycleDay] = []
    @State private var today = 0

    static var presets: [(String, [[String]])] { [
        (String(localized: "Push / Pull / Legs"), [["胸", "肩", "手臂"], ["背", "手臂"], ["腿"], []]),
        (String(localized: "5-Day Split"), [["胸"], ["背"], ["腿"], ["肩"], ["手臂"], [], []]),
        (String(localized: "Upper / Lower"), [["胸", "背", "肩"], ["腿"], [], ["胸", "背", "手臂"], ["腿"], []]),
        (String(localized: "3-Day Split"), [["胸", "手臂"], ["背", "肩"], ["腿"], []]),
    ] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Enable Training Cycle", isOn: $c.on)
                } footer: { Text("When enabled, Home automatically selects today's muscles based on your cycle.") }
                Section("Templates") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(Self.presets, id: \.0) { name, steps in
                                Button(name) { withAnimation { days = steps.map { CycleDay(parts: $0) }; c.on = true; today = 0 } }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            }
                        }
                    }
                }
                ForEach($days) { $d in
                    let i = days.firstIndex { $0.id == d.id } ?? 0
                    Section {
                        PartChips(parts: Parts.all, selected: $d.parts)
                        Toggle("Set as Today", isOn: Binding(get: { today == i }, set: { if $0 { today = i } }))
                    } header: {
                        HStack {
                            Text("Day \(i + 1) · \(Cycle.name(d.parts))")
                            Spacer()
                            if days.count > 1 {
                                Button { remove(d.id) } label: { Image(systemName: "minus.circle") }
                            }
                        }
                    }
                }
                Section {
                    Button { withAnimation { days.append(CycleDay(parts: [])) } } label: { Label("Add Day", systemImage: "plus") }
                } footer: { Text("Leave all muscles unselected for a Rest Day.") }
            }
            .navigationTitle("Training Cycle").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        c.steps = days.map { $0.parts }
                        c.start = Cycle.startFor(today)
                        store.cycle = c
                        Haptic.success(); dismiss()
                    }.bold()
                }
            }
            .onAppear {
                c = store.cycle
                days = store.cycle.steps.map { CycleDay(parts: $0) }
                today = store.cycle.start.isEmpty ? 0 : store.cycle.index()
            }
        }
    }

    private func remove(_ id: UUID) {
        withAnimation {
            days.removeAll { $0.id == id }
            today = min(today, days.count - 1)
        }
    }
}

struct CycleDay: Identifiable {
    let id = UUID()
    var parts: [String]
}
