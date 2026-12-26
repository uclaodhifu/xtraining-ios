import SwiftUI

// MARK: - 首页「身体数据」可选卡片定义与顺序持久化规则
enum HomeTileKind: String, CaseIterable, Identifiable {
    case weight
    case volume
    case pr
    case streak
    case sleep
    case steps
    case diet
    case supplements

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: return String(localized: "Body Weight")
        case .volume: return String(localized: "Weekly Sets")
        case .pr: return String(localized: "Personal Record")
        case .streak: return String(localized: "Streak")
        case .sleep: return String(localized: "Sleep")
        case .steps: return String(localized: "Steps")
        case .diet: return AppLang.isChinese ? "饮食" : String(localized: "Diet")
        case .supplements: return AppLang.isChinese ? "补剂" : String(localized: "Supplements")
        }
    }

    var icon: String {
        switch self {
        case .weight: return "scalemass"
        case .volume: return "bolt"
        case .pr: return "star"
        case .streak: return "flame"
        case .sleep: return "bed.double"
        case .steps: return "figure.walk"
        case .diet: return "fork.knife"
        case .supplements: return "pill"
        }
    }

    static func available(healthLab: Bool = FeatureFlags.healthLab, diet: Bool = FeatureFlags.diet) -> [HomeTileKind] {
        allCases.filter { kind in
            if kind == .supplements { return healthLab }
            if kind == .diet { return diet }
            return true
        }
    }
}

enum DataWallConfig {
    static let defaults: [String] = ["weight", "volume", "pr", "streak"]
    static let minCount = 2
    static let maxCount = 8

    /// 清洗并校验读取到的卡片 id 数组：忽略未知 id、当开关关闭时过滤补剂/饮食、保证数量在 2...8
    static func sanitize(_ raw: [String]?, healthLab: Bool = FeatureFlags.healthLab, diet: Bool = FeatureFlags.diet) -> [String] {
        guard let raw else { return defaults }
        let allowed = Set(HomeTileKind.available(healthLab: healthLab, diet: diet).map(\.rawValue))
        var seen = Set<String>()
        var out: [String] = []
        for id in raw where allowed.contains(id) {
            if seen.insert(id).inserted {
                out.append(id)
                if out.count == maxCount { break }
            }
        }
        if out.count < minCount {
            for fallback in defaults where allowed.contains(fallback) && !seen.contains(fallback) {
                seen.insert(fallback)
                out.append(fallback)
                if out.count >= minCount { break }
            }
        }
        return out
    }

    static func canDisable(id: String, in activeIds: [String]) -> Bool {
        guard activeIds.contains(id) else { return true }
        return activeIds.count > minCount
    }

    static func canEnable(id: String, in activeIds: [String]) -> Bool {
        if activeIds.contains(id) { return true }
        return activeIds.count < maxCount
    }

    static func toggle(id: String, in activeIds: [String], healthLab: Bool = FeatureFlags.healthLab, diet: Bool = FeatureFlags.diet) -> [String] {
        let current = sanitize(activeIds, healthLab: healthLab, diet: diet)
        let allowed = Set(HomeTileKind.available(healthLab: healthLab, diet: diet).map(\.rawValue))
        guard allowed.contains(id) else { return current }
        if current.contains(id) {
            guard canDisable(id: id, in: current) else { return current }
            return current.filter { $0 != id }
        } else {
            guard canEnable(id: id, in: current) else { return current }
            return current + [id]
        }
    }
}

// MARK: - 首页「身体数据」卡片编辑面板（开关 + 右侧手柄拖动排序）
struct DataWallEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var allOrder: [HomeTileKind] = []
    @State private var enabledIds: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(allOrder) { kind in
                        let isOn = enabledIds.contains(kind.rawValue)
                        let disableSwitch = (isOn && enabledIds.count <= DataWallConfig.minCount)
                            || (!isOn && enabledIds.count >= DataWallConfig.maxCount)
                        HStack(spacing: 12) {
                            Image(systemName: kind.icon)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 24)
                            Text(kind.title)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { enabledIds.contains(kind.rawValue) },
                                    set: { newVal in
                                        setTile(kind.rawValue, enabled: newVal)
                                    }
                                )
                            )
                            .labelsHidden()
                            .tint(Theme.accent)
                            .disabled(disableSwitch)
                            .accessibilityIdentifier("dataWallToggle_\(kind.rawValue)")
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { from, to in
                        allOrder.move(fromOffsets: from, toOffset: to)
                        commitToStore()
                    }
                } footer: {
                    Text("Choose at least 2 cards. Drag handles on the right to reorder.")
                        .font(.system(size: 13))
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(String(localized: "Edit Body Stats"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("dataWallEditorDoneButton")
                }
            }
            .onAppear {
                loadFromStore()
            }
        }
        .toggleStyle(GreenSwitch())
    }

    private func loadFromStore() {
        let available = HomeTileKind.available()
        let active = store.visibleHomeTiles
        enabledIds = Set(active)
        var ordered: [HomeTileKind] = active.compactMap { HomeTileKind(rawValue: $0) }.filter { available.contains($0) }
        for k in available where !ordered.contains(k) {
            ordered.append(k)
        }
        allOrder = ordered
    }

    private func setTile(_ id: String, enabled: Bool) {
        if enabled {
            guard enabledIds.count < DataWallConfig.maxCount else { return }
            enabledIds.insert(id)
        } else {
            guard enabledIds.count > DataWallConfig.minCount else { return }
            enabledIds.remove(id)
        }
        Haptic.tap()
        commitToStore()
    }

    private func commitToStore() {
        let next = allOrder.map(\.rawValue).filter { enabledIds.contains($0) }
        store.setHomeTiles(next)
    }
}
