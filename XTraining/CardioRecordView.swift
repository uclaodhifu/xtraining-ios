import SwiftUI

/// 打开一条训练记录时用哪个页面：纯有氧（只有有氧动作）用新版有氧详情，其他照旧用记录页
enum WorkoutEditorRoute: Equatable {
    case cardioDetail
    case entry

    static func route(for w: Workout) -> WorkoutEditorRoute {
        guard !w.exercises.isEmpty, w.exercises.allSatisfy(\.isCardio) else { return .entry }
        return .cardioDetail
    }

    /// 有氧记录对应的运动类型（先按标题，再按动作名）
    static func sport(for w: Workout) -> CardioSportKind {
        let zh = AppLang.isChinese
        let title = w.title.trimmingCharacters(in: .whitespaces)
        if let s = CardioSportKind.allCases.first(where: { $0.title(isChinese: true) == title || $0.title(isChinese: false) == title || $0.title(isChinese: zh) == title }) {
            return s
        }
        if let name = w.exercises.first?.name, let s = CardioSportKind.allCases.first(where: { $0.exerciseName == name }) {
            return s
        }
        return .other
    }

    /// 备注里自动写的那行（设备 · 距离 · 配速 · 均心率 · 千卡）拆成小标签
    static func metricChips(from note: String) -> [String] {
        guard let first = note.split(separator: "\n").first else { return [] }
        let line = String(first)
        // 合并进力量训练时备注是「运动名: 摘要」
        let body = line.range(of: ": ").map { String(line[$0.upperBound...]) } ?? line
        let parts = body.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.count >= 2 ? parts : []
    }
}

/// 打开记录：纯有氧 → 有氧详情；其他 → 记录页
struct WorkoutEditor: View {
    let workout: Workout
    var body: some View {
        switch WorkoutEditorRoute.route(for: workout) {
        case .cardioDetail: CardioRecordView(workout: workout)
        case .entry: EntryView(workout: workout)
        }
    }
}

/// 新版有氧记录详情（替代旧的「修改训练」页里的有氧样式）
struct CardioRecordView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var workout: Workout
    @State private var confirmDelete = false
    private let original: Workout
    private let green = Color(hex: 0x30D158)

    init(workout: Workout) {
        _workout = State(initialValue: workout)
        original = workout
    }

    private var zh: Bool { AppLang.isChinese }
    private var sport: CardioSportKind { WorkoutEditorRoute.sport(for: workout) }
    private var chips: [String] { WorkoutEditorRoute.metricChips(from: original.note) }
    private var totalMin: Int { Int(workout.cardioMin.rounded()) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: sport.symbolName)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(green)
                            .frame(width: 56, height: 56)
                            .background(green.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(workout.title.isEmpty ? sport.title(isChinese: zh) : workout.title)
                                .font(.title3.weight(.semibold))
                            Text(Day.date(workout.date), format: .dateTime.year().month().day().weekday())
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(totalMin)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                            Text(zh ? "分钟" : "min").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    if !chips.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(chips, id: \.self) { c in
                                    Text(c).font(.subheadline.weight(.medium)).monospacedDigit()
                                        .foregroundStyle(c.contains("bpm") ? Color.red : Color.primary)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                    }
                }

                Section(zh ? "时长" : "Duration") {
                    ForEach($workout.exercises) { $x in
                        Stepper(value: Binding(
                            get: { Int(Double(x.sets.first?.min ?? "") ?? 0) },
                            set: { v in
                                if x.sets.isEmpty { x.sets = [SetRow()] }
                                x.sets[0].min = "\(max(1, v))"
                            }
                        ), in: 1...600) {
                            HStack {
                                Text(x.displayName)
                                Spacer()
                                Text("\(Int(Double(x.sets.first?.min ?? "") ?? 0)) " + (zh ? "分钟" : "min"))
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    DatePicker(zh ? "日期" : "Date",
                               selection: Binding(get: { Day.date(workout.date) }, set: { workout.date = Day.str($0) }),
                               in: ...max(Date(), Day.nowDate), displayedComponents: .date)
                }

                Section(zh ? "备注" : "Note") {
                    TextField(zh ? "写点什么" : "Add a note", text: $workout.note, axis: .vertical)
                        .lineLimit(2...6)
                }

                Section {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Text(zh ? "删除这次训练" : "Delete Workout").frame(maxWidth: .infinity)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(zh ? "有氧记录" : "Cardio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "关闭" : "Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "保存" : "Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(workout == original)
                }
            }
            .confirmationDialog(zh ? "删除这次训练？" : "Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(zh ? "删除" : "Delete", role: .destructive) { store.delete(workout); dismiss() }
            }
        }
    }

    private func save() {
        workout.editedAt = Date().timeIntervalSince1970
        store.upsert(workout)
        dismiss()
    }
}
