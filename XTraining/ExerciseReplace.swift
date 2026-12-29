import SwiftUI

// 自己写的动作换成动作库里的：全 App 都按动作名记东西，所以换名字要把每个存了动作名的地方一起改，能整个撤销。

enum ExerciseReplace {
    static func key(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// 动作库里没有的力量动作，或者自己新建的动作
    static func isMine(_ name: String) -> Bool {
        guard !key(name).isEmpty, Parts.of(name) != "有氧" else { return false }
        return CustomExerciseStore.find(name) != nil || ExerciseLib.official(name) == nil
    }

    /// 没有动画、也没有自己拍的视频
    static func lacksArt(_ name: String) -> Bool {
        isMine(name) && CustomExerciseStore.videoURL(for: name) == nil && ExerciseArtLib.item(for: name) == nil
    }

    struct Mine: Identifiable, Equatable {
        let name: String
        var sessions: Int
        var id: String { ExerciseReplace.key(name) }
    }

    /// 所有自己写的动作：练得多的排前面，只在模板里或刚建好没练过的排后面
    @MainActor
    static func mine(in store: Store) -> [Mine] {
        var order: [String] = []
        var found: [String: Mine] = [:]
        var known: [String: Bool] = [:]
        func add(_ name: String, sessions: Int) {
            let k = key(name)
            if known[k] == nil { known[k] = isMine(name) }
            guard known[k] == true else { return }
            if found[k] == nil {
                order.append(k)
                found[k] = Mine(name: name.trimmingCharacters(in: .whitespacesAndNewlines), sessions: 0)
            }
            found[k]?.sessions += sessions
        }
        for w in store.sorted {
            var seen = Set<String>()
            for x in w.exercises where seen.insert(key(x.name)).inserted { add(x.name, sessions: 1) }
        }
        for x in CustomExerciseStore.all { add(x.name, sessions: 0) }
        for x in (store.cycle.plans ?? []).joined() { add(x.name, sessions: 0) }
        for d in PrepStore.shared.plan.days { for x in d.exercises { add(x.name, sessions: 0) } }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return found.values.sorted { a, b in
            a.sessions != b.sessions ? a.sessions > b.sessions : (rank[a.id] ?? 0) < (rank[b.id] ?? 0)
        }
    }

    // MARK: 找最像的

    /// 汉字一个一个拆，英文按单词拆
    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var word = ""
        func flush() {
            if !word.isEmpty { out.append(word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word) }
            word = ""
        }
        for c in s.lowercased() {
            if c.unicodeScalars.first.map({ (0x4E00...0x9FFF).contains($0.value) }) == true {
                flush(); out.append(String(c))
            } else if c.isLetter || c.isNumber {
                word.append(c)
            } else {
                flush()
            }
        }
        flush()
        return out
    }

    /// 0…1：用字重合 + 相邻两个字重合。英文允许只写前几个字母（Ext = Extension）
    static func similarity(_ a: String, _ b: String) -> Double {
        func dice(_ x: Set<String>, _ y: Set<String>) -> Double {
            x.isEmpty || y.isEmpty ? 0 : 2 * Double(x.intersection(y).count) / Double(x.count + y.count)
        }
        let ta = tokens(a), tb = tokens(b)
        func hits(_ x: Set<String>, _ y: Set<String>) -> Int {
            func same(_ a: String, _ b: String) -> Bool {
                if a == b { return true }
                guard a.count >= 3, b.count >= 3 else { return false }
                return a.hasPrefix(b) || b.hasPrefix(a)
            }
            return x.filter { a in y.contains { same(a, $0) } }.count
        }
        let sa = Set(ta), sb = Set(tb)
        guard !sa.isEmpty, !sb.isEmpty else { return 0 }
        let one = Double(hits(sa, sb) + hits(sb, sa)) / Double(sa.count + sb.count)
        guard ta.count > 1, tb.count > 1 else { return one }
        func pairs(_ t: [String]) -> Set<String> {
            var out = Set<String>()
            for i in 1..<t.count { out.insert(t[i - 1] + " " + t[i]) }
            return out
        }
        let two: Double = dice(pairs(ta), pairs(tb))
        return one * 0.6 + two * 0.4
    }

    static func suggestions(for name: String, part: String?, library: [LibEx] = ExerciseLib.all, limit: Int = 5) -> [LibEx] {
        var scored: [(order: Int, ex: LibEx, score: Double)] = []
        for (i, x) in library.enumerated() where x.part != "有氧" {
            let names: [String] = [x.name, x.enName] + x.aliases
            var best: Double = 0
            for n in names { best = Swift.max(best, similarity(name, n)) }
            // 部位不一样的要很像才列（不然「夹胸器械」会因为「器械」两个字带出提踵）
            guard best >= (part == nil || x.part == part ? 0.3 : 0.6) else { continue }
            scored.append((order: i, ex: x, score: x.part == part ? best + 0.2 : best))
        }
        scored.sort { a, b in a.score != b.score ? a.score > b.score : a.order < b.order }
        return scored.prefix(limit).map { $0.ex }
    }

    // MARK: 改名（纯逻辑）

    /// 这次训练里的 from 换成 to；没有 from 就返回 nil。重量、次数、笔迹都不动，只有手写的旧名字去掉。
    /// 同一次里两个都练了就把组接在一起，不然后面那份统计时会漏
    static func rename(_ w: Workout, from: String, to: String, oldPart: String?, newPart: String?) -> Workout? {
        let k = key(from)
        guard w.exercises.contains(where: { key($0.name) == k }) else { return nil }
        var w = w
        var out: [Exercise] = []
        for x in w.exercises {
            guard key(x.name) == k || x.name == to else { out.append(x); continue }
            var y = x
            if x.name != to { y.name = to; y.inkName = nil }
            if let i = out.firstIndex(where: { $0.name == to }) {
                out[i].sets += y.sets
                if (out[i].setup ?? "").isEmpty { out[i].setup = y.setup }
            } else {
                out.append(y)
            }
        }
        w.exercises = out
        if let newPart, newPart != oldPart {
            if !w.parts.contains(newPart) { w.parts.append(newPart) }
            // 原来的部位没有别的动作了就去掉；还有认不出部位的动作时不敢去
            if let oldPart, !out.contains(where: { let p = Parts.of($0.name); return p == nil || p == oldPart }) {
                w.parts.removeAll { $0 == oldPart }
            }
            w.parts = Parts.all.filter(w.parts.contains)
        }
        return w
    }

    static func rename(_ day: [PrepEx], from: String, to: String) -> [PrepEx] {
        let k = key(from)
        guard day.contains(where: { key($0.name) == k }) else { return day }
        var out: [PrepEx] = []
        for x in day {
            guard key(x.name) == k || x.name == to else { out.append(x); continue }
            var y = x
            y.name = to
            if let i = out.firstIndex(where: { $0.name == to }) {
                if out[i].rows != nil || y.rows != nil { out[i].rows = out[i].setRows + y.setRows }
                out[i].sets += y.sets
            } else {
                out.append(y)
            }
        }
        return out
    }

    /// 名单里换名字，重复的只留第一个
    static func rename(_ names: [String], from: String, to: String) -> [String] {
        let k = key(from)
        guard names.contains(where: { key($0) == k }) else { return names }
        var seen = Set<String>()
        return names.map { key($0) == k ? to : $0 }.filter { seen.insert($0).inserted }
    }

    /// 按动作名存的表：搬到新名字下；新名字自己已经有就留它的
    static func rename<V>(_ dict: [String: V], from: String, to: String) -> [String: V] {
        let k = key(from)
        var out = dict
        for old in dict.keys.sorted() where key(old) == k && old != to {
            let v = out.removeValue(forKey: old)
            if out[to] == nil { out[to] = v }
        }
        return out
    }

    /// 撤销正在练的那次：只把名字换回来，换名之后又记的组留着；两个动作并成过一个就整份换回去
    static func restore(_ now: Workout, to old: Workout) -> Workout {
        guard now.exercises.count >= old.exercises.count else { return old }
        var w = now
        for x in old.exercises {
            guard let i = w.exercises.firstIndex(where: { $0.id == x.id }) else { continue }
            w.exercises[i].name = x.name
            w.exercises[i].inkName = x.inkName
        }
        w.parts = old.parts
        return w
    }

    // MARK: 换

    struct Result {
        let from: String
        let to: String
        let oldPart: String?
        let newPart: String?
        let undo: @MainActor () -> Void

        /// 正在练的那次也跟着改
        func apply(to w: Workout) -> Workout {
            ExerciseReplace.rename(w, from: from, to: to, oldPart: oldPart, newPart: newPart) ?? w
        }
        var message: String {
            AppLang.isChinese ? "已换成「\(DataVocab.exercise(to))」" : "Now \(DataVocab.exercise(to))"
        }
    }

    /// 只存在设置里的几样
    private static let settingKeys = ["xt.partMap", TimedExercise.key, WU.exerciseUnitsKey, "xt.targets", "xt.logOrder", "xt.cmpEx", "prPinned"]

    @MainActor
    static func run(store: Store, from: String, to: String) -> Result {
        let ud = UserDefaults.standard
        let from = from.trimmingCharacters(in: .whitespacesAndNewlines)
        CustomExerciseStore.sweep()   // 上一次换掉、已经撤销不了的视频

        // 先记下原样
        let settings = settingKeys.map { ($0, ud.object(forKey: $0)) }
        let plans = store.cycle.plans
        let days = PrepStore.shared.plan.days
        let charts = store.liftCharts
        let plates = store.plateCfg
        let machines = store.machineInfo
        let curves = CurveStore.shared.curves
        let anchors = AnchorStore.shared.anchors
        let draft = EntryDraft.load()
        let custom = CustomExerciseStore.find(from)
        let oldPart = Parts.of(from)
        let timed = TimedExercise.isTimed(from)
        let targetIsNew = !store.workouts.contains { $0.exercises.contains { $0.name == to } }

        // 设置：部位跟动作库走，单位、目标、排序、对比、置顶搬过去
        if let custom { CustomExerciseStore.detach(custom.id) }
        for k in Parts.custom.keys where key(k) == key(from) { Parts.setCustom(k, nil) }
        for k in TimedExercise.custom.keys where key(k) == key(from) { TimedExercise.clearCustom(for: k) }
        if targetIsNew, timed != TimedExercise.isTimed(to) { TimedExercise.setCustom(to, timed) }
        ud.set(rename(WU.exerciseUnits, from: from, to: to), forKey: WU.exerciseUnitsKey)
        renameJSON("xt.targets", [String: Double].self) { rename($0, from: from, to: to) }
        renameJSON("xt.logOrder", [String: [String]].self) { $0.mapValues { rename($0, from: from, to: to) } }
        if let s = ud.string(forKey: "xt.cmpEx"), !s.isEmpty {
            // 三个位置，空着的也要留住位置
            var seen = Set<String>()
            let slots = s.split(separator: "|", omittingEmptySubsequences: false).map { key(String($0)) == key(from) ? to : String($0) }
            ud.set(slots.map { $0.isEmpty || seen.insert($0).inserted ? $0 : "" }.joined(separator: "|"), forKey: "xt.cmpEx")
        }
        if let s = ud.string(forKey: "prPinned"), key(s) == key(from) { ud.set(to, forKey: "prPinned") }

        // 记录和模板
        let newPart = Parts.of(to)
        let now = Date().timeIntervalSince1970
        var before: [Workout] = []
        store.workouts = store.workouts.map { w in
            guard var x = rename(w, from: from, to: to, oldPart: oldPart, newPart: newPart) else { return w }
            before.append(w)
            x.editedAt = now   // iCloud 合并时用改过的这份
            return x
        }
        if let plans { store.cycle.plans = plans.map { rename($0, from: from, to: to) } }
        PrepStore.shared.plan.days = days.map { d in var d = d; d.exercises = rename(d.exercises, from: from, to: to); return d }
        store.liftCharts = charts.mapValues { rename($0, from: from, to: to) }
        store.plateCfg = rename(plates, from: from, to: to)
        store.machineInfo = rename(machines, from: from, to: to)
        CurveStore.shared.replaceAll(rename(curves, from: from, to: to).mapValues { c in
            var c = c
            if key(c.name) == key(from) { c.name = to }
            return c
        })
        AnchorStore.shared.anchors = anchors.map { a in var a = a; if key(a.name) == key(from) { a.name = to }; return a }
        if let draft, let x = rename(draft, from: from, to: to, oldPart: oldPart, newPart: newPart) { EntryDraft.save(x) }

        return Result(from: from, to: to, oldPart: oldPart, newPart: newPart) {
            for (k, v) in settings {
                if let v { ud.set(v, forKey: k) } else { ud.removeObject(forKey: k) }
            }
            Parts.custom = ud.dictionary(forKey: "xt.partMap") as? [String: String] ?? [:]
            TimedExercise.custom = ud.dictionary(forKey: TimedExercise.key) as? [String: Bool] ?? [:]
            if let custom { CustomExerciseStore.attach(custom) }
            let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let t = Date().timeIntervalSince1970
            store.workouts = store.workouts.map { w in
                guard var x = old[w.id] else { return w }
                x.editedAt = t
                return x
            }
            store.cycle.plans = plans
            PrepStore.shared.plan.days = days
            store.liftCharts = charts
            store.plateCfg = plates
            store.machineInfo = machines
            CurveStore.shared.replaceAll(curves)
            AnchorStore.shared.anchors = anchors
            if let draft, let cur = EntryDraft.load(), cur.id == draft.id { EntryDraft.save(draft) }
        }
    }

    private static func renameJSON<T: Codable>(_ key: String, _ type: T.Type, _ change: (T) -> T) {
        let ud = UserDefaults.standard
        guard let d = ud.data(forKey: key), let v = try? JSONDecoder().decode(T.self, from: d),
              let out = try? JSONEncoder().encode(change(v)) else { return }
        ud.set(out, forKey: key)
    }
}

// MARK: - 选一个动作库动作来换

struct ReplaceExerciseSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let from: String
    let onDone: (ExerciseReplace.Result) -> Void

    @State private var q = ""
    @State private var part = ""
    @State private var picked: LibEx? = nil
    @State private var loaded = false

    private var zh: Bool { AppLang.isChinese }

    private var sessions: Int {
        let k = ExerciseReplace.key(from)
        return store.workouts.filter { $0.exercises.contains { ExerciseReplace.key($0.name) == k } }.count
    }

    private var closest: [LibEx] {
        ExerciseReplace.suggestions(for: from, part: Parts.of(from))
    }

    private var listed: [LibEx] {
        let query = q.trimmingCharacters(in: .whitespaces)
        return ExerciseLib.all.filter { x in
            x.part != "有氧" && (query.isEmpty ? part.isEmpty || x.part == part : ExerciseLib.matches(x, query))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview
                    let near = closest
                    if q.isEmpty, !near.isEmpty {
                        card(String(localized: "Closest Matches"), near, prefix: "replaceNear_")
                    }
                    if q.isEmpty {
                        GraySegments(
                            options: [("", String(localized: "All"))] + Parts.strength.map { ($0, Parts.display($0)) },
                            selection: $part
                        )
                    }
                    if listed.isEmpty {
                        Text("No matching exercises").font(.system(size: 15)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else {
                        card(String(localized: "Exercise Library"), listed, prefix: "replacePick_")
                    }
                }
                .padding(16)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground())
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .safeAreaInset(edge: .bottom) { confirmBar }
            .navigationTitle(Text("Replace Exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                part = Parts.of(from) ?? ""
                if DemoMode.screen == "exlib-replace" { picked = closest.first }
            }
        }
    }

    /// 左边现在的，右边换成的
    private var preview: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                side(title: DataVocab.exercise(from)) { ExercisePoster(name: from, initialSize: 34) }
                Image(systemName: "arrow.right")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(height: 120)
                side(title: picked?.displayName ?? String(localized: "Pick one below"), dim: picked == nil) {
                    if let picked {
                        ExerciseLibPoster(ex: picked)
                    } else {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    }
                }
            }
            Text(verbatim: note)
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(16)
        .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var note: String {
        if CustomExerciseStore.videoURL(for: from) != nil {
            return zh ? "以前的记录一起改名，重量和次数不变。你拍的视频会删掉" : "Past workouts are renamed too, weights and reps stay. Your video will be removed"
        }
        if let picked, store.workouts.contains(where: { $0.exercises.contains { $0.name == picked.name } }) {
            return zh ? "会和「\(picked.displayName)」以前的记录合在一起" : "Joins your existing \(picked.displayName) history"
        }
        let n = sessions
        guard n > 0 else { return zh ? "模板里的名字也会一起改" : "Your templates are updated too" }
        return zh ? "\(n) 次训练记录一起改名，重量和次数不变" : "\(n) past \(n == 1 ? "workout" : "workouts") renamed too, weights and reps stay"
    }

    private func side(title: String, dim: Bool = false, @ViewBuilder _ art: () -> some View) -> some View {
        VStack(spacing: 8) {
            art()
            .frame(width: 120, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text(verbatim: title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(dim ? Color.secondary : Color.primary)
                .lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func card(_ title: String, _ items: [LibEx], prefix: String) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            CardTitle(title: title).padding(.bottom, 8)
            ForEach(items) { x in
                if x.id != items.first?.id { GlassDivider(inset: 68) }
                row(x, id: prefix + x.name)
            }
        }
        .padding(16)
        .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func row(_ x: LibEx, id: String) -> some View {
        let on = picked?.name == x.name
        return Button {
            Haptic.tap()
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) { picked = x }
        } label: {
            HStack(spacing: 12) {
                ExerciseLibPoster(ex: x)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: x.displayName).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(verbatim: x.displayEquip).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(on ? Theme.accent : Color.secondary.opacity(0.4))
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var confirmTitle: String {
        guard let picked else { return String(localized: "Pick an Exercise") }
        return zh ? "换成「\(picked.displayName)」" : "Replace with \(picked.displayName)"
    }

    private var confirmColor: Color {
        guard picked != nil else { return .secondary }
        return Skin.current == .x ? Color(.systemBackground) : .white
    }

    private var confirmBar: some View {
        Button {
            guard let picked else { return }
            let r = ExerciseReplace.run(store: store, from: from, to: picked.name)
            Haptic.success()
            dismiss()
            onDone(r)
        } label: {
            Text(verbatim: confirmTitle)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(confirmColor)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity).frame(height: 54)
                .background { Capsule().fill(picked == nil ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Theme.accent)) }
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .disabled(picked == nil)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityIdentifier("replaceConfirmButton")
    }
}

/// 动作库自己的图：就算有同名的自建动作，也显示动作库的
private struct ExerciseLibPoster: View {
    let ex: LibEx
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        if let item = ExerciseArtLib.byName[ex.name], let img = ExerciseArtLib.poster(item, dark: dark) {
            ExerciseArtLib.background(dark: dark).overlay { Image(uiImage: img).resizable().scaledToFill() }.clipped()
        } else {
            ExercisePoster(name: ex.name)
        }
    }
}

// MARK: - 自己写的动作

/// 动作库里点进来：列出所有自己写的动作，一个一个换
struct MyExercisesPage: View {
    @EnvironmentObject var store: Store
    @State private var replacing: Target? = nil
    @State private var undo: UndoItem? = nil
    @State private var tick = 0

    struct Target: Identifiable { let id: String }

    var body: some View {
        let _ = tick
        let items = ExerciseReplace.mine(in: store)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Swap in a library exercise to get the 3D demo. Past workouts come along.")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                if items.isEmpty {
                    Text("Everything is from the library now").font(.system(size: 15)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { x in
                            if x.id != items.first?.id { GlassDivider(inset: 68) }
                            row(x)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
            }
            .padding(16)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(PageBackground())
        .navigationTitle(Text("My Own Exercises"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { UndoBar(item: $undo).padding(.bottom, 8) }
        .sheet(item: $replacing) { t in
            ReplaceExerciseSheet(from: t.id) { r in
                tick += 1
                undo = UndoItem(message: r.message) { r.undo(); tick += 1 }
            }
        }
        .onAppear {
            if DemoMode.screen == "exlib-replace", replacing == nil, let first = items.first { replacing = Target(id: first.name) }
        }
        .trackPerfPage("我写的动作")
    }

    private func row(_ x: ExerciseReplace.Mine) -> some View {
        Button {
            Haptic.tap()
            replacing = Target(id: x.name)
        } label: {
            HStack(spacing: 12) {
                ExercisePoster(name: x.name, initialSize: 20)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: DataVocab.exercise(x.name)).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                    Text(verbatim: x.sessions == 0
                         ? String(localized: "Not trained yet")
                         : AppLang.isChinese ? "练过 \(x.sessions) 次" : "\(x.sessions) \(x.sessions == 1 ? "workout" : "workouts")")
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(verbatim: AppLang.isChinese ? "替换" : "Replace").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("myExercise_\(x.name)")
    }
}

/// 一行入口：动作库顶上、动作详情、记录页换动作里都用它
struct ReplaceEntryRow: View {
    let title: String
    let sub: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(.primary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                Text(verbatim: sub).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .padding(16)
        .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}
