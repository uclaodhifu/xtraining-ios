import SwiftUI
import Combine

// iCloud 同步：训练、体重、饮食、设置存一份到 iCloud（同一个 Apple ID 的 iPhone / iPad 之间自动同步）
// 用的是 iCloud 键值存储，数据压缩后放一个格子里；体态照片、头像、手写笔迹只留在本机
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()
    @Published var lastSync: Date? = nil
    @Published var note = ""
    var on: Bool {
        get { UserDefaults.standard.object(forKey: "xt.icloud") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "xt.icloud"); objectWillChange.send(); if newValue { pull(); push() } }
    }

    private let kv = NSUbiquitousKeyValueStore.default
    private let ud = UserDefaults.standard
    private weak var store: Store?
    private var bag: AnyCancellable?
    private var lastHash = 0

    struct Blob: Codable {
        var t: Double
        var workouts: [Workout]
        var weights: [WeightRow]
        var food: [String: [String: Meal]]
        var restDays: [String]
        var doneDays: [String]
        var cycle: Cycle
        var liftCharts: [String: [String]]
        var follow: [String]
        var nickname: String
        var plateCfg: [String: PlateCfg]
        var machineInfo: [String: MachineInfo]? = nil
        var deleted: [String]
        var supplements: [Supplement]? = nil
        var intakeLogs: [IntakeLog]? = nil
        var foods: [FoodItem]? = nil
        var mealLog: [MealEntry]? = nil
        var dietGoal: DietGoal? = nil
    }

    // 删掉的训练记个编号，免得别的设备又同步回来
    private var deleted: Set<String> {
        get { Set(ud.stringArray(forKey: "xt.deletedIDs") ?? []) }
        set { ud.set(Array(newValue), forKey: "xt.deletedIDs") }
    }
    func noteDelete(_ ids: [String]) { deleted.formUnion(ids) }
    func forgive(_ ids: [String]) { deleted.subtract(ids) }

    func start(_ s: Store) {
        guard store == nil else { return }
        store = s
        if let t = ud.object(forKey: "xt.syncAt") as? Double { lastSync = Date(timeIntervalSince1970: t) }
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: kv, queue: .main) { _ in
            Task { @MainActor in CloudSync.shared.pull() }
        }
        kv.synchronize()
        pull()
        // 本机改了，停 2 秒再传上去
        bag = s.objectWillChange.debounce(for: .seconds(2), scheduler: RunLoop.main).sink { _ in
            Task { @MainActor in CloudSync.shared.push() }
        }
    }

    private func blob(_ s: Store, t: Double) -> Blob {
        // 食物照片只存本机、不进 CloudSync，推送时剥离 photoFile
        let syncFoods: [FoodItem]? = s.foods.isEmpty ? nil : s.foods.map { item in
            var copy = item
            copy.photoFile = nil
            return copy
        }
        // 器械照片只存本机、不进 CloudSync，推送时剥离 photo，仅同步名称/品牌/型号
        let syncMachineInfo: [String: MachineInfo]? = s.machineInfo.isEmpty ? nil : s.machineInfo.mapValues { info in
            var copy = info
            copy.photo = nil
            return copy
        }
        return Blob(t: t, workouts: s.workouts, weights: s.weights, food: s.food, restDays: s.restDays, doneDays: s.doneDays,
             cycle: s.cycle, liftCharts: s.liftCharts, follow: s.follow, nickname: s.nickname, plateCfg: s.plateCfg,
             machineInfo: syncMachineInfo,
             deleted: Array(deleted).sorted(),
             supplements: s.supplements.isEmpty ? nil : s.supplements,
             intakeLogs: s.intakeLogs.isEmpty ? nil : s.intakeLogs,
             foods: syncFoods,
             mealLog: s.mealLog.isEmpty ? nil : s.mealLog,
             dietGoal: s.dietGoal)
    }
    private func hash(_ b: Blob) -> Int {
        var c = b; c.t = 0
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        return (try? enc.encode(c))?.hashValue ?? 0
    }

    func push() {
        guard on, let s = store else { return }
        let t = Date().timeIntervalSince1970
        let b = blob(s, t: t)
        let h = hash(b)
        guard h != lastHash else { return }
        guard let raw = try? JSONEncoder().encode(b), let z = try? (raw as NSData).compressed(using: .zlib) as Data else { return }
        guard z.count < 1_000_000 else { note = String(localized: "Too much data for iCloud storage. Please export a backup first."); return }
        kv.set(z, forKey: "xt.sync")
        kv.set(t, forKey: "xt.syncT")
        kv.synchronize()
        lastHash = h
        ud.set(t, forKey: "xt.syncLocalT")
        mark()
    }

    func pull() {
        guard on, let s = store, let z = kv.data(forKey: "xt.sync"),
              let raw = try? (z as NSData).decompressed(using: .zlib) as Data,
              let r = try? JSONDecoder().decode(Blob.self, from: raw) else { return }
        let localT = ud.double(forKey: "xt.syncLocalT")
        guard r.t > localT else { return }
        // 训练按编号合并（两边新加的都留下），删掉的去掉；其他按新的那份
        let gone = deleted.union(r.deleted)
        deleted = gone
        var byID = Dictionary(s.workouts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // 同一次训练两边都有：用后保存的那份（一样新就留本机的，免得刚写的笔迹被旧的盖掉）
        for w in r.workouts { if let mine = byID[w.id], mine.editedAt >= w.editedAt { continue }; byID[w.id] = w }
        let merged = byID.values.filter { !gone.contains($0.id) }.sorted { ($0.date, $0.createdAt, $0.id) < ($1.date, $1.createdAt, $1.id) }   // 加上编号，顺序每次都一样（不然每次同步都当成有变化，页面一直刷新）
        // 按内容比（每次读出来的内部编号都不一样，不能直接比），内容一样就不动，免得整页重画
        let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
        if (try? enc.encode(merged)) != (try? enc.encode(s.workouts)) { s.workouts = merged }
        if r.weights != s.weights { s.weights = r.weights }
        if r.food != s.food { s.food = r.food }
        if r.restDays != s.restDays { s.restDays = r.restDays }
        if r.doneDays != s.doneDays { s.doneDays = r.doneDays }
        if r.liftCharts != s.liftCharts { s.liftCharts = r.liftCharts }
        if r.follow != s.follow { s.follow = r.follow }
        if !r.nickname.isEmpty && r.nickname != s.nickname { s.nickname = r.nickname }
        if r.plateCfg != s.plateCfg { s.plateCfg = r.plateCfg }
        if let mi = r.machineInfo {
            let localPhotos = s.machineInfo.compactMapValues(\.photo)
            let mergedMachineInfo = mi.reduce(into: [String: MachineInfo]()) { acc, pair in
                var copy = pair.value
                copy.photo = localPhotos[pair.key]
                acc[pair.key] = copy
            }
            if mergedMachineInfo != s.machineInfo { s.machineInfo = mergedMachineInfo }
        }
        if let supps = r.supplements, supps != s.supplements { s.supplements = supps }
        if let logs = r.intakeLogs, logs != s.intakeLogs { s.intakeLogs = logs }
        if let fs = r.foods {
            // 同步时保留本机已关联的食物照片路径，本机无文件的条目 photoFile 为 nil（自动显示首字圆圈）
            let localPhotos = Dictionary(uniqueKeysWithValues: s.foods.compactMap { f in
                f.photoFile.map { (f.id, $0) }
            })
            let mergedFoods = fs.map { item -> FoodItem in
                var copy = item
                copy.photoFile = localPhotos[item.id]
                return copy
            }
            if mergedFoods != s.foods { s.foods = mergedFoods }
        }
        if let ml = r.mealLog, ml != s.mealLog { s.mealLog = ml }
        if let dg = r.dietGoal, dg != s.dietGoal { s.dietGoal = dg }
        if let a = try? JSONEncoder().encode(r.cycle), let b = try? JSONEncoder().encode(s.cycle), a != b { s.cycle = r.cycle }
        lastHash = hash(r)
        ud.set(r.t, forKey: "xt.syncLocalT")
        mark()
    }

    func syncNow() { kv.synchronize(); pull(); lastHash = 0; push(); mark() }

    private func mark() {
        lastSync = Date(); note = ""
        ud.set(lastSync!.timeIntervalSince1970, forKey: "xt.syncAt")
    }
}

struct CloudSection: View {
    @ObservedObject private var sync = CloudSync.shared
    var body: some View {
        MeGroup(footer: String(localized: "Workouts, body weight, meals, and settings sync across iPhone and iPad signed in to the same Apple ID. Physique photos, avatar, and handwriting stay on this device. Make sure iCloud is enabled in iPhone Settings.")) {
            Toggle(isOn: Binding(get: { sync.on }, set: { sync.on = $0 })) {
                Label("iCloud Sync", systemImage: "icloud")
            }
            .meRow()
            if sync.on {
                MeDivider()
                HStack {
                    Text(sync.lastSync.map { String(localized: "Last synced \($0.formatted(date: .abbreviated, time: .shortened))") } ?? String(localized: "Not synced yet"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Sync Now") { Haptic.tap(); sync.syncNow() }.font(.footnote.bold())
                }
                .meRow()
                if !sync.note.isEmpty { Text(sync.note).font(.footnote).foregroundStyle(.orange).meRow(vertical: 6) }
            }
        }
    }
}
