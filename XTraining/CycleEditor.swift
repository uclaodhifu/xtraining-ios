import SwiftUI

// 训练计划：按星期（周一到周日）或按循环天数；每天可以配好动作模板，首页一键开始
struct CycleEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var c = Cycle()
    @State private var weekly = false
    @State private var weekDays: [CycleDay] = []
    @State private var loopDays: [CycleDay] = []
    @State private var today = 0          // 按循环时：今天是第几天
    @State private var loaded = false

    static var presets: [(String, [[String]])] { [
        (String(localized: "Push / Pull / Legs"), [["胸", "肩", "手臂"], ["背", "手臂"], ["腿"], []]),
        (String(localized: "5-Day Split"), [["胸"], ["背"], ["腿"], ["肩"], ["手臂"], [], []]),
        (String(localized: "Upper / Lower"), [["胸", "背", "肩"], ["腿"], [], ["胸", "背", "手臂"], ["腿"], []]),
        (String(localized: "3-Day Split"), [["胸", "手臂"], ["背", "肩"], ["腿"], []]),
    ] }

    private var zh: Bool { AppLang.isChinese }
    private var todayWeekday: Int { Cycle.weekdayIndex(Day.today) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Enable Training Cycle", isOn: $c.on)
                } footer: {
                    Text(zh ? "开启后，首页「今天练什么」按计划自动换成当天的部位；配了动作的日子，点开始直接带入动作和组数。"
                            : "When enabled, Home picks today's muscles from your plan. Days with exercises start with them pre-filled.")
                }

                Section {
                    Picker("", selection: $weekly.animation(.snappy)) {
                        Text(zh ? "按星期" : "Weekly").tag(true)
                        Text(zh ? "按循环天数" : "Rotation").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    ForEach(Array(currentDays.enumerated()), id: \.element.id) { i, d in
                        NavigationLink {
                            CycleDayDetail(
                                title: label(i),
                                day: binding(for: d.id),
                                otherDays: currentDays.enumerated().filter { $0.element.id != d.id }.map { (label($0.offset), $0.element.id) },
                                isToday: weekly ? nil : Binding(get: { today == i }, set: { if $0 { today = i } }),
                                onCopy: { target in copy(from: d.id, to: target) },
                                onDelete: deleteAction(for: d.id)
                            )
                        } label: {
                            row(i, d)
                        }
                    }
                    if !weekly {
                        Button { withAnimation { loopDays.append(CycleDay(parts: [])) } } label: { Label("Add Day", systemImage: "plus") }
                    }
                } footer: { Text("Leave all muscles unselected for a Rest Day.") }

                Section(zh ? "快速套用" : "Quick Start") {
                    ForEach(Self.presets, id: \.0) { name, steps in
                        Button(name) { apply(steps) }
                    }
                }
            }
            .navigationTitle(zh ? "训练计划" : "Training Plan").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.cycle = Self.build(base: c, weekly: weekly, days: currentDays, todayIndex: today)
                        Haptic.success(); dismiss()
                    }.bold()
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                let cy = store.cycle
                c = cy
                weekly = cy.isWeekly
                let days = cy.steps.indices.map { CycleDay(parts: cy.steps[$0], plan: planAt(cy, $0)) }
                if cy.isWeekly {
                    weekDays = Self.fit(days, to: 7)
                    loopDays = Self.fit(days, to: 7)
                } else {
                    loopDays = days.isEmpty ? [CycleDay(parts: [])] : days
                    weekDays = Self.fit(days, to: 7)
                }
                today = cy.start.isEmpty ? 0 : cy.index()
            }
        }
        .toggleStyle(GreenSwitch())
    }

    private func deleteAction(for id: UUID) -> (() -> Void)? {
        guard !weekly, loopDays.count > 1 else { return nil }
        return { remove(id) }
    }

    private func planAt(_ cy: Cycle, _ i: Int) -> [PrepEx] {
        guard let p = cy.plans, i < p.count else { return [] }
        return p[i]
    }

    private var currentDays: [CycleDay] { weekly ? weekDays : loopDays }

    private func label(_ i: Int) -> String {
        weekly ? Cycle.weekdayName(i) : (zh ? "第\(i + 1)天" : "Day \(i + 1)")
    }

    @ViewBuilder private func row(_ i: Int, _ d: CycleDay) -> some View {
        let isToday = weekly ? i == todayWeekday : i == today
        let names = d.plan.filter { !$0.name.isEmpty }.map { DataVocab.exercise($0.name) }
        HStack(spacing: 12) {
            Text(label(i))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isToday ? Theme.accent : Color.primary)
                .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(Cycle.name(d.parts)).font(.system(size: 16, weight: .semibold))
                    if isToday {
                        Text(zh ? "今天" : "Today")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.accent))
                    }
                }
                if !d.parts.isEmpty {
                    Text(names.isEmpty
                         ? (zh ? "还没配动作 · 只按部位推荐" : "No exercises yet")
                         : Self.summary(names, zh: zh))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }

    static func summary(_ names: [String], zh: Bool) -> String {
        let head = names.prefix(3).joined(separator: " · ")
        if names.count <= 3 { return head }
        return zh ? "\(head) 等 \(names.count) 个" : "\(head) +\(names.count - 3)"
    }

    private func binding(for id: UUID) -> Binding<CycleDay> {
        Binding(
            get: { currentDays.first { $0.id == id } ?? CycleDay(parts: []) },
            set: { v in
                if weekly { if let i = weekDays.firstIndex(where: { $0.id == id }) { weekDays[i] = v } }
                else { if let i = loopDays.firstIndex(where: { $0.id == id }) { loopDays[i] = v } }
            }
        )
    }

    private func copy(from src: UUID, to dst: UUID) {
        guard let s = currentDays.first(where: { $0.id == src }) else { return }
        let fresh = s.plan.map { x -> PrepEx in var y = x; y.id = UUID(); return y }
        let b = binding(for: dst)
        var d = b.wrappedValue
        d.parts = s.parts
        d.plan = fresh
        b.wrappedValue = d
        Haptic.success()
    }

    private func apply(_ steps: [[String]]) {
        withAnimation {
            let days = steps.map { CycleDay(parts: $0) }
            if weekly { weekDays = Self.fit(days, to: 7) } else { loopDays = days; today = 0 }
            c.on = true
        }
    }

    private func remove(_ id: UUID) {
        withAnimation {
            loopDays.removeAll { $0.id == id }
            today = min(today, loopDays.count - 1)
        }
    }

    // 补齐/截断到 n 天（多出来的天 = 休息日）
    static func fit(_ days: [CycleDay], to n: Int) -> [CycleDay] {
        var out = Array(days.prefix(n)).map { CycleDay(parts: $0.parts, plan: $0.plan) }
        while out.count < n { out.append(CycleDay(parts: [])) }
        return out
    }

    // 编辑页里的天 → 存进 Store 的 Cycle
    static func build(base: Cycle, weekly: Bool, days: [CycleDay], todayIndex: Int) -> Cycle {
        var c = base
        let ds = weekly ? fit(days, to: 7) : (days.isEmpty ? [CycleDay(parts: [])] : days)
        c.steps = ds.map(\.parts)
        c.plans = ds.map { $0.plan.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty } }
        c.weekly = weekly ? true : nil
        c.start = weekly ? Day.today : Cycle.startFor(min(max(todayIndex, 0), ds.count - 1))
        c.normalizePlans()
        return c
    }
}

struct CycleDay: Identifiable {
    var id = UUID()
    var parts: [String]
    var plan: [PrepEx] = []
}

// 某一天：部位 + 动作模板
struct CycleDayDetail: View {
    let title: String
    @Binding var day: CycleDay
    let otherDays: [(String, UUID)]
    var isToday: Binding<Bool>? = nil
    let onCopy: (UUID) -> Void
    var onDelete: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var editing: PrepDay? = nil

    private var zh: Bool { AppLang.isChinese }
    private var sets: Int { day.plan.filter { !$0.cardio }.reduce(0) { $0 + $1.setRows.count } }

    var body: some View {
        Form {
            Section {
                PartChips(parts: Parts.all, selected: $day.parts)
                if let isToday { Toggle("Set as Today", isOn: isToday) }
            } header: {
                Text(day.plan.isEmpty ? Cycle.name(day.parts)
                     : (zh ? "\(Cycle.name(day.parts)) · \(day.plan.count) 个动作 · \(sets) 组"
                           : "\(Cycle.name(day.parts)) · \(day.plan.count) exercises · \(sets) sets"))
            }

            Section {
                ForEach(day.plan) { x in
                    HStack {
                        Text(DataVocab.exercise(x.name)).font(.system(size: 16, weight: .semibold))
                        Spacer()
                        Text(Cycle.planDetail(x)).font(.system(size: 15)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .onDelete { day.plan.remove(atOffsets: $0) }
                .onMove { day.plan.move(fromOffsets: $0, toOffset: $1) }
                Button {
                    editing = PrepDay(name: title, exercises: day.plan)
                } label: {
                    Label(day.plan.isEmpty ? (zh ? "添加动作" : "Add Exercises") : (zh ? "编辑动作和组数" : "Edit Exercises & Sets"),
                          systemImage: day.plan.isEmpty ? "plus" : "square.and.pencil")
                }
            } header: {
                Text(zh ? "动作" : "Exercises")
            } footer: {
                Text(zh ? "首页点开始时，这些动作和组数直接带进训练；模板里填了重量的也会带上。"
                        : "Starting from Home pre-fills these exercises and sets, including any weights you set here.")
            }

            if !day.plan.isEmpty, !otherDays.isEmpty {
                Section {
                    Menu {
                        ForEach(otherDays, id: \.1) { name, id in
                            Button(name) { onCopy(id) }
                        }
                    } label: {
                        Label(zh ? "复制到其他天…" : "Copy to Another Day…", systemImage: "doc.on.doc")
                    }
                }
            }

            if let onDelete {
                Section {
                    Button(zh ? "删除这一天" : "Delete This Day", role: .destructive) { onDelete(); dismiss() }
                }
            }
        }
        .navigationTitle(title)
        .toolbar { if !day.plan.isEmpty { EditButton() } }
        .sheet(item: $editing) { d in
            PrepDayEditor(day: d) { saved in
                day.plan = saved.exercises.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
                // 动作推得出部位、这一天还没选部位时，顺手补上
                if day.parts.isEmpty {
                    var ps: [String] = []
                    for x in day.plan { if let p = Parts.of(x.name), p != "有氧", !ps.contains(p) { ps.append(p) } }
                    day.parts = Parts.all.filter { ps.contains($0) }
                }
            }
        }
    }
}
