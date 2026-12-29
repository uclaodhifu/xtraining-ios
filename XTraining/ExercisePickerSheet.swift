import SwiftUI

struct PickerExerciseItem: Equatable, Identifiable {
    let name: String
    let displayName: String
    let part: String?
    let equipText: String?
    let libEx: LibEx?
    var id: String { name }
}

/// 动作库多选器的纯逻辑（筛选、自定义动作检索、按点选顺序多选、防重复、新建入口）
enum ExercisePickerLogic {
    static func candidates(
        library: [LibEx] = ExerciseLib.all,
        customNames: [String],
        partFilter: String?,
        equip: EquipKind? = nil,
        query: String,
        isChinese: Bool = AppLang.isChinese
    ) -> [PickerExerciseItem] {
        var seenExact = Set<String>()
        var all: [PickerExerciseItem] = []

        for ex in library {
            let zhKey = ex.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let enKey = ex.enName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard seenExact.insert(zhKey).inserted else { continue }
            if !enKey.isEmpty { seenExact.insert(enKey) }
            all.append(PickerExerciseItem(
                name: ex.name,
                displayName: isChinese ? ex.name : ex.enName,
                part: ex.part,
                equipText: isChinese ? ex.equip : ex.enEquip,
                libEx: ex
            ))
        }

        for raw in customNames {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let exactKey = trimmed.lowercased()
            // 只有中文名或英文名与动作库完全相同时才算重复；缩略图照旧复用 ExerciseLib.find 的匹配结果
            guard !trimmed.isEmpty, seenExact.insert(exactKey).inserted else { continue }
            let matchedThumbLib = ExerciseLib.find(trimmed)
            all.append(PickerExerciseItem(
                name: trimmed,
                displayName: DataVocab.exercise(trimmed),
                part: matchedThumbLib?.name == trimmed ? matchedThumbLib?.part : (Parts.of(trimmed) ?? matchedThumbLib?.part),
                equipText: matchedThumbLib?.name == trimmed ? matchedThumbLib?.displayEquip : nil,
                libEx: matchedThumbLib
            ))
        }

        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.filter { item in
            if let partFilter, !partFilter.isEmpty {
                if item.part != partFilter { return false }
            }
            if let equip {
                guard let raw = item.libEx?.equip, EquipKind.kinds(of: raw).contains(equip) else { return false }
            }
            if q.isEmpty { return true }
            if item.name.lowercased().contains(q) { return true }
            if item.displayName.lowercased().contains(q) { return true }
            if let en = item.libEx?.enName.lowercased(), en.contains(q) { return true }
            if DataVocab.exerciseEnglish(item.name).lowercased().contains(q) { return true }
            if item.libEx?.aliases.contains(where: { $0.lowercased().contains(q) }) == true { return true }
            if let eq = item.equipText?.lowercased(), eq.contains(q) { return true }
            return false
        }
    }

    static func toggleSelection(_ name: String, in selected: inout [String], existing: Set<String>) {
        guard !existing.contains(name) else { return }
        if let idx = selected.firstIndex(of: name) {
            selected.remove(at: idx)
        } else {
            selected.append(name)
        }
    }

    static func canCreateCustom(query: String, candidates: [PickerExerciseItem], existing: Set<String>) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        let exactMatch = candidates.contains {
            $0.name.lowercased() == lower || $0.displayName.lowercased() == lower
        }
        if exactMatch || existing.contains(where: { $0.lowercased() == lower }) {
            return nil
        }
        return trimmed
    }
}

/// 动作库多选器（`3-add.jpg` 右侧）：搜索、部位筛选、两列缩略图、按点选顺序加入、搜不到新建
struct ExercisePickerSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let existingNames: Set<String>
    var initialPart: String? = nil
    var initialPicked: [String] = []
    let onAddExercises: ([String]) -> Void

    @State private var query: String = ""
    @State private var selectedPart: String? = nil
    @State private var pickedOrder: [String] = []
    @State private var creating = false
    @AppStorage(EquipKind.key) private var equip = ""

    var body: some View {
        let isZh = AppLang.isChinese
        let items = ExercisePickerLogic.candidates(
            customNames: CustomExerciseStore.all.reversed().map(\.name) + store.allExerciseNames,
            partFilter: selectedPart,
            equip: EquipKind(rawValue: equip),
            query: query,
            isChinese: isZh
        )
        let customCreate = ExercisePickerLogic.canCreateCustom(
            query: query,
            candidates: items,
            existing: existingNames
        )

        NavigationStack {
            VStack(spacing: 0) {
                searchAndFilterHeader(isZh: isZh)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let createName = customCreate {
                            Button {
                                Haptic.tap(.medium)
                                creating = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Text(
                                        isZh
                                            ? "用「\(createName)」新建一个"
                                            : String(localized: "Create \"\(createName)\"")
                                    )
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    Spacer()
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(scheme == .dark ? Theme.darkCardBase : Color.white)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(PressScale())
                            .accessibilityIdentifier("pickerCreateCustomButton")
                        }

                        if items.isEmpty && customCreate == nil {
                            Text(String(localized: "No matching exercises"))
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        } else {
                            let cols = [
                                GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12),
                            ]
                            LazyVGrid(columns: cols, spacing: 12) {
                                ForEach(items) { item in
                                    pickerCard(item, isZh: isZh)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)

                bottomConfirmBar(isZh: isZh)
            }
            .background(PageBackground())
            .navigationTitle(String(localized: "Exercise Library"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
            }
            .sheet(isPresented: $creating) {
                CustomExerciseEditor(suggestedName: customCreate ?? query, suggestedPart: selectedPart) { saved in
                    guard let saved else { return }
                    query = ""
                    if !pickedOrder.contains(saved.name) { pickedOrder.append(saved.name) }
                }
            }
            .onAppear {
                if selectedPart == nil, let initialPart, Parts.all.contains(initialPart) {
                    selectedPart = initialPart
                }
                if pickedOrder.isEmpty && !initialPicked.isEmpty {
                    pickedOrder = initialPicked.filter { !existingNames.contains($0) }
                }
            }
        }
    }

    private func searchAndFilterHeader(isZh: Bool) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Search exercises"), text: $query)
                    .font(.system(size: 16))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("exercisePickerSearchField")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(-10)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
            )
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: String(localized: "All"), active: selectedPart == nil) {
                        selectedPart = nil
                    }
                    ForEach(Parts.all, id: \.self) { p in
                        filterChip(title: DataVocab.part(p), active: selectedPart == p) {
                            selectedPart = (selectedPart == p) ? nil : p
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    equipTab("", String(localized: "All Equipment"))
                    ForEach(EquipKind.allCases) { equipTab($0.rawValue, $0.title) }
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func equipTab(_ id: String, _ title: String) -> some View {
        Button { Haptic.tap(); withAnimation(.snappy) { equip = id } } label: {
            Text(verbatim: title)
                .font(.system(size: 14, weight: equip == id ? .semibold : .regular))
                .foregroundStyle(equip == id ? Color.primary : Color.secondary)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                action()
            }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: active ? .semibold : .medium))
                .foregroundStyle(
                    active
                        ? (Skin.current == .x ? Color(.systemBackground) : Color.white)
                        : Color.secondary
                )
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(
                    Capsule().fill(active ? Theme.accent : Color(.tertiarySystemFill))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }

    private func pickerCard(_ item: PickerExerciseItem, isZh: Bool) -> some View {
        let alreadyAdded = existingNames.contains(item.name)
        let orderIndex = pickedOrder.firstIndex(of: item.name)
        let isSelected = (orderIndex != nil)
        let dark = (scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return Button {
            guard !alreadyAdded else { return }
            Haptic.tap()
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.28, dampingFraction: 0.8)) {
                ExercisePickerLogic.toggleSelection(item.name, in: &pickedOrder, existing: existingNames)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        ExercisePoster(name: item.name, initialSize: 24)
                            .frame(maxWidth: .infinity)
                            .frame(height: 120)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if alreadyAdded {
                        Text(String(localized: "Added"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color(.secondarySystemBackground).opacity(0.92)))
                            .padding(6)
                    } else if let idx = orderIndex {
                        Text("\(idx + 1)")
                            .font(.system(size: 12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : Color.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Theme.accent))
                            .padding(6)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(alreadyAdded ? Color.secondary : Color.primary)
                        .lineLimit(1)
                    let sub = [item.part.map { DataVocab.part($0) }, item.equipText].compactMap { $0 }.joined(separator: " · ")
                    Text(sub.isEmpty ? (isZh ? "自定义" : "Custom") : sub)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(dark ? Theme.darkCardBase : Color.white)
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? Theme.accent : Color.primary.opacity(dark ? 0.10 : 0.06),
                    lineWidth: isSelected ? 2 : 0.5
                )
            )
            .opacity(alreadyAdded ? 0.65 : 1)
            .contentShape(shape)
        }
        .buttonStyle(PressScale())
        .disabled(alreadyAdded)
        .accessibilityIdentifier("pickerExercise_\(item.name)")
    }

    private func bottomConfirmBar(isZh: Bool) -> some View {
        let count = pickedOrder.count
        let title = count > 0
            ? (isZh ? "加到今天的训练 · \(count) 个" : String(localized: "Add to Workout · \(count)"))
            : String(localized: "Add to Workout")

        return Button {
            guard !pickedOrder.isEmpty else { return }
            Haptic.tap(.medium)
            onAddExercises(pickedOrder)
            dismiss()
        } label: {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(
                    count > 0
                        ? (Skin.current == .x ? Color(.systemBackground) : Color.white)
                        : Color.secondary
                )
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    Capsule().fill(count > 0 ? Theme.accent : Color(.tertiarySystemFill))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .disabled(count == 0)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .accessibilityIdentifier("exercisePickerConfirmButton")
    }
}
