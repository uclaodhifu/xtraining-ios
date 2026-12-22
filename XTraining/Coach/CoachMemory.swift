import Foundation

// MARK: - 大队长记得（本机存储，不同步 iCloud、不上传服务器，只在对话时按开关带给模型）

enum CoachMemoryKind: String, Codable, CaseIterable, Identifiable {
    case goal
    case body
    case diet
    case schedule
    case preference

    var id: String { rawValue }

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .goal: return isChinese ? "目标" : String(localized: "Goal")
        case .body: return isChinese ? "身体 / 伤病" : String(localized: "Body / Injury")
        case .diet: return isChinese ? "饮食" : String(localized: "Diet")
        case .schedule: return isChinese ? "作息 / 安排" : String(localized: "Schedule")
        case .preference: return isChinese ? "习惯偏好" : String(localized: "Preference")
        }
    }
}

struct CoachMemoryItem: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var kind: CoachMemoryKind
    var createdAt: Date
    var lastUsedAt: Date

    init(
        id: UUID = UUID(),
        text: String,
        kind: CoachMemoryKind = .preference,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.text = text
        self.kind = kind
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt ?? createdAt
    }
}

struct CoachMemoryOp: Codable, Equatable {
    var op: String               // add / update / remove
    var id: String? = nil        // update / remove 可传 UUID 字符串或文本匹配
    var kind: CoachMemoryKind? = nil
    var text: String? = nil
}

/// 单次对话自动写入记忆后的变更记录（供回答下方展示「记住了：… · 撤销」与一键撤销）
struct CoachMemoryChange: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var op: String
    var itemID: UUID
    var text: String
    var previousItem: CoachMemoryItem? = nil
    var undone: Bool = false
}

@MainActor
final class CoachMemoryStore: ObservableObject {
    static let shared = CoachMemoryStore()

    static let injuryMigratedKey = "xt.coach.memory.injuryMigrated"

    @Published private(set) var items: [CoachMemoryItem] = []

    private let fileURL: URL
    private let defaults: UserDefaults

    init(fileURL: URL? = nil, defaults: UserDefaults = .standard) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        self.defaults = defaults
        load()
    }

    static func defaultFileURL() -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("coach-memory.json")
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            items = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([CoachMemoryItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
    }

    private func save() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // 明确排除 iCloud 备份，严格遵守只存本机、不同步、不上传
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// 迁移 #81 的伤病备注（CoachContext.injuryKey）：首次启动转成一条 body 记忆，原键保留不删，只迁移一次
    @discardableResult
    func migrateInjuryIfNeeded() -> Bool {
        guard !defaults.bool(forKey: Self.injuryMigratedKey) else { return false }
        defaults.set(true, forKey: Self.injuryMigratedKey)
        let raw = (defaults.string(forKey: CoachContext.injuryKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return false }
        let normalized = raw.lowercased()
        if items.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalized }) {
            return false
        }
        _ = add(text: String(raw.prefix(300)), kind: .body)
        return true
    }

    @discardableResult
    func add(text: String, kind: CoachMemoryKind, now: Date = Date()) -> CoachMemoryItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = trimmed.lowercased()
        if let idx = items.firstIndex(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }) {
            items[idx].lastUsedAt = now
            save()
            return items[idx]
        }
        let item = CoachMemoryItem(text: trimmed, kind: kind, createdAt: now, lastUsedAt: now)
        items.insert(item, at: 0)
        save()
        return item
    }

    @discardableResult
    func update(id: UUID, text: String, kind: CoachMemoryKind? = nil, now: Date = Date()) -> CoachMemoryItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = items.firstIndex(where: { $0.id == id }) else { return nil }
        items[idx].text = trimmed
        if let kind { items[idx].kind = kind }
        items[idx].lastUsedAt = now
        save()
        return items[idx]
    }

    @discardableResult
    func remove(id: UUID) -> CoachMemoryItem? {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = items.remove(at: idx)
        save()
        return removed
    }

    func removeForUndo(id: UUID) -> (item: CoachMemoryItem, index: Int)? {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = items.remove(at: idx)
        save()
        return (removed, idx)
    }

    func restore(_ item: CoachMemoryItem, at index: Int) {
        guard !items.contains(where: { $0.id == item.id }) else { return }
        let at = min(index, items.count)
        items.insert(item, at: at)
        save()
    }

    func replaceAllForDemo(_ demoItems: [CoachMemoryItem]) {
        items = demoItems
    }

    /// 执行模型输出的 xt-memory 操作列表，并返回可撤销的变更记录
    @discardableResult
    func apply(ops: [CoachMemoryOp], now: Date = Date()) -> [CoachMemoryChange] {
        var changes: [CoachMemoryChange] = []
        for op in ops {
            let verb = op.op.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch verb {
            case "add":
                guard let rawText = op.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawText.isEmpty else { continue }
                let existed = items.first(where: {
                    $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == rawText.lowercased()
                })
                if let item = add(text: rawText, kind: op.kind ?? .preference, now: now), existed == nil {
                    changes.append(CoachMemoryChange(
                        op: "add",
                        itemID: item.id,
                        text: item.text,
                        previousItem: nil,
                        undone: false
                    ))
                }

            case "update":
                guard let newText = op.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !newText.isEmpty else { continue }
                if let target = locateItem(idOrHint: op.id, fallbackText: nil) {
                    let prev = target
                    if let updated = update(id: target.id, text: newText, kind: op.kind, now: now) {
                        changes.append(CoachMemoryChange(
                            op: "update",
                            itemID: updated.id,
                            text: updated.text,
                            previousItem: prev,
                            undone: false
                        ))
                    }
                }

            case "remove", "delete":
                if let target = locateItem(idOrHint: op.id, fallbackText: op.text) {
                    if let removed = remove(id: target.id) {
                        changes.append(CoachMemoryChange(
                            op: "remove",
                            itemID: removed.id,
                            text: removed.text,
                            previousItem: removed,
                            undone: false
                        ))
                    }
                }

            default:
                continue
            }
        }
        return changes
    }

    /// 撤销某次模型自动记忆操作
    @discardableResult
    func undo(_ change: CoachMemoryChange) -> Bool {
        guard !change.undone else { return false }
        switch change.op {
        case "add":
            _ = remove(id: change.itemID)
            return true
        case "update":
            guard let prev = change.previousItem else { return false }
            if let idx = items.firstIndex(where: { $0.id == prev.id }) {
                items[idx] = prev
            } else {
                items.insert(prev, at: 0)
            }
            save()
            return true
        case "remove", "delete":
            guard let prev = change.previousItem else { return false }
            if !items.contains(where: { $0.id == prev.id }) {
                items.insert(prev, at: 0)
                save()
            }
            return true
        default:
            return false
        }
    }

    /// 根据模型 xt-used 里的短名更新对应记忆的 lastUsedAt
    @discardableResult
    func markUsed(names: [String], now: Date = Date()) -> [CoachMemoryItem] {
        var matched: [CoachMemoryItem] = []
        var changed = false
        for raw in names {
            let needle = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !needle.isEmpty else { continue }
            if let idx = items.firstIndex(where: {
                let hay = $0.text.lowercased()
                return hay == needle || hay.contains(needle) || needle.contains(hay)
            }) {
                items[idx].lastUsedAt = now
                changed = true
                if !matched.contains(where: { $0.id == items[idx].id }) {
                    matched.append(items[idx])
                }
            }
        }
        if changed { save() }
        return matched
    }

    /// 按 lastUsedAt 降序取最多 30 条带进快照提示词
    func topForPrompt(limit: Int = 30) -> [CoachMemoryItem] {
        let sorted = items.sorted {
            if $0.lastUsedAt != $1.lastUsedAt { return $0.lastUsedAt > $1.lastUsedAt }
            return $0.createdAt > $1.createdAt
        }
        return Array(sorted.prefix(max(0, limit)))
    }

    func findItem(matchingDisplayName name: String) -> CoachMemoryItem? {
        let needle = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        return items.first(where: {
            let hay = $0.text.lowercased()
            return hay == needle || hay.contains(needle) || needle.contains(hay)
        })
    }

    private func locateItem(idOrHint: String?, fallbackText: String?) -> CoachMemoryItem? {
        if let rawId = idOrHint?.trimmingCharacters(in: .whitespacesAndNewlines), !rawId.isEmpty {
            if let uuid = UUID(uuidString: rawId),
               let hit = items.first(where: { $0.id == uuid }) {
                return hit
            }
            let lower = rawId.lowercased()
            if let hit = items.first(where: { $0.text.lowercased().contains(lower) || lower.contains($0.text.lowercased()) }) {
                return hit
            }
        }
        if let fb = fallbackText?.trimmingCharacters(in: .whitespacesAndNewlines), !fb.isEmpty {
            let lower = fb.lowercased()
            return items.first(where: { $0.text.lowercased().contains(lower) || lower.contains($0.text.lowercased()) })
        }
        return nil
    }
}
