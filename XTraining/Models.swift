import SwiftUI

// MARK: - 部位、颜色、常用动作（和网页版一样）

enum Parts {
    static let all = ["胸", "肩", "背", "腿", "手臂", "腹肌", "有氧"]
    static let strength = ["胸", "肩", "背", "腿", "手臂", "腹肌"]
    static let library: [String: [String]] = [
        "胸": ["卧推", "上斜卧推", "哑铃卧推", "蝴蝶机夹胸", "双杠臂屈伸"],
        "肩": ["推举", "哑铃推举", "侧平举", "面拉", "反向飞鸟"],
        "背": ["引体向上", "高位下拉", "杠铃划船", "坐姿划船", "硬拉"],
        "腿": ["深蹲", "腿举", "罗马尼亚硬拉", "臀推", "腿弯举", "腿屈伸"],
        "手臂": ["二头弯举", "锤式弯举", "三头下压", "窄距卧推", "过头臂屈伸"],
        "腹肌": ["卷腹", "悬垂举腿", "平板支撑", "健腹轮", "绳索卷腹", "俄罗斯转体"],
        "有氧": ["跑步", "快走", "单车", "椭圆机", "划船机", "跳绳", "爬楼机", "游泳"],
    ]
    static func color(_ p: String) -> Color {
        let _ = p
        return Theme.accent
    }
    // 按名字猜部位（常用动作表 + 关键词）
    // 自己指定的部位（比如“哑铃飞鸟”算肩）：{ 动作名: 部位 }，优先于自动猜
    static var custom: [String: String] = (UserDefaults.standard.dictionary(forKey: "xt.partMap") as? [String: String]) ?? [:]
    static func setCustom(_ name: String, _ p: String?) {
        custom[name] = p
        UserDefaults.standard.set(custom, forKey: "xt.partMap")
    }
    static func of(_ name: String) -> String? {
        if let p = custom[name] { return p }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if let mappedZh = DataVocab.englishToChineseExercise[lower] {
            for p in all where library[p]?.contains(mappedZh) == true { return p }
        }
        for p in all where library[p]?.contains(trimmed) == true { return p }
        if let known = ExerciseLib.find(trimmed) { return known.part }
        let words: [(String, [String])] = [
            ("有氧", ["跑", "单车", "骑行", "椭圆", "爬坡", "爬楼", "游泳", "跳绳", "划船机", "有氧", "快走",
                     "run", "jog", "walk", "bike", "cycl", "elliptical", "stair", "swim", "jump rope", "cardio", "treadmill", "rowing machine"]),
            ("腹肌", ["腹", "卷腹", "举腿", "平板支撑", "健腹轮", "俄罗斯转体", "仰卧起坐", "核心",
                     "abs", "ab ", "crunch", "plank", "leg raise", "sit-up", "situp", "core", "russian twist"]),
            ("手臂", ["弯举", "二头", "三头", "臂屈伸", "下压", "手臂", "锤式",
                     "curl", "bicep", "tricep", "pushdown", "skullcrusher", "arm", "close-grip", "close grip", "preacher"]),
            ("肩", ["反向飞鸟", "后束", "肩", "推举", "侧平举", "前平举", "面拉", "耸肩",
                    "shoulder", "overhead press", "ohp", "military press", "lateral raise", "front raise", "face pull", "rear delt", "reverse fly", "shrug", "arnold"]),
            ("胸", ["胸", "卧推", "夹胸", "飞鸟", "俯卧撑", "双杠", "蝴蝶机", "平推",
                    "chest", "bench", "pec", "fly", "push-up", "pushup", "dip", "crossover", "incline press"]),
            ("背", ["背", "引体", "下拉", "划船", "硬拉", "山羊挺身", "直臂", "T杠", "大剪刀",
                    "back", "pull-up", "pullup", "chin-up", "pulldown", "lat ", "row", "deadlift", "t-bar", "pullover"]),
            ("腿", ["腿", "蹲", "臀", "箭步", "弓步", "提踵",
                    "leg", "squat", "rdl", "romanian", "hip thrust", "glute", "lunge", "calf", "calves", "quad", "hamstring"]),
        ]
        for (p, ws) in words where ws.contains(where: { trimmed.contains($0) || lower.contains($0) }) { return p }
        return nil
    }
    static func display(_ p: String) -> String { DataVocab.part(p) }
    static func englishName(_ p: String) -> String { DataVocab.partEnglish(p) }
    static var moods: [String] { (0..<5).map { DataVocab.mood($0) } }
}

// 跟着当前配色主题走（全局唯一强调色，除首页 X 大卡外不再使用多彩渐变背景）
enum Brand {
    static var pink: Color { Theme.accent }
    static var gradient: LinearGradient {
        LinearGradient(colors: [Theme.accent, Theme.accent], startPoint: .leading, endPoint: .trailing)
    }
    static var ink: Color { Skin.current.ink }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

// MARK: - 日期

enum Day {
    static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func str(_ d: Date = Date()) -> String { fmt.string(from: d) }
    static func date(_ s: String) -> Date { fmt.date(from: s) ?? Date() }
    static var today: String { DemoMode.active ? DemoMode.fixedToday : str() }
    static var nowDate: Date { DemoMode.active ? date(DemoMode.fixedToday) : Date() }
    static func add(_ s: String, _ n: Int) -> String {
        str(Calendar.current.date(byAdding: .day, value: n, to: date(s)) ?? Date())
    }
    static func between(_ a: String, _ b: String) -> Int {
        Calendar.current.dateComponents([.day], from: date(a), to: date(b)).day ?? 0
    }
    static func label(_ s: String) -> String {
        guard let d = fmt.date(from: s) else { return s }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }
    static func fullDate(_ s: String) -> String {
        guard let d = fmt.date(from: s) else { return s }
        return d.formatted(.dateTime.year().month(.abbreviated).day())
    }
    static func shortDate(_ s: String) -> String {
        guard let d = fmt.date(from: s) else { return s }
        return d.formatted(.dateTime.month(.defaultDigits).day(.defaultDigits))
    }
    static func weekday(_ s: String) -> String {
        guard let d = fmt.date(from: s) else { return "" }
        return d.formatted(.dateTime.weekday(.abbreviated))
    }
    static func ago(_ s: String) -> String {
        let n = between(s, today)
        if n == 0 { return String(localized: "Today") }
        if n == 1 { return String(localized: "Yesterday") }
        return String(localized: "\(n)d ago")
    }
}

// MARK: - 数据（字段名和网页版导出的备份一致，能直接导入）

// 网页版有时把数字存成字符串、有时存成数字，这里都接受
private func flex<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> String {
    if let s = try? c.decode(String.self, forKey: k) { return s }
    if let d = try? c.decode(Double.self, forKey: k) { return d == d.rounded() ? String(Int(d)) : String(d) }
    return ""
}

struct SetRow: Codable, Identifiable, Hashable {
    var id = UUID()
    var w = ""
    var r = ""
    var min = ""
    var p: [Int]? = nil   // 挂片：每根挂杆挂几片，比如 [2, 1] = 上 2 片、下 1 片
    var inkW: String? = nil   // 全部手写模式：重量/次数的笔迹文件编号（InkStore）
    var inkR: String? = nil
    var done: Bool? = nil     // 本组是否已打勾完成（旧数据为 nil）
    var tag: String? = nil    // 组标记："W"（热身）/ "D"（递减组）/ nil（普通组）
    var bar: BarSet? = nil    // 「拍这一组」的分析结果（视频只在本机）
    enum CodingKeys: String, CodingKey { case w, r, min, p, inkW, inkR, done, tag, bar }
    init(
        w: String = "",
        r: String = "",
        min: String = "",
        p: [Int]? = nil,
        done: Bool? = nil,
        tag: String? = nil
    ) {
        self.w = w
        self.r = r
        self.min = min
        self.p = p
        self.done = done
        self.tag = tag
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        w = dropJunk(flex(c, .w)); r = dropJunk(flex(c, .r)); min = dropJunk(flex(c, .min))
        p = try? c.decode([Int].self, forKey: .p)
        inkW = try? c.decode(String.self, forKey: .inkW)
        inkR = try? c.decode(String.self, forKey: .inkR)
        done = try? c.decode(Bool.self, forKey: .done)
        tag = try? c.decode(String.self, forKey: .tag)
        bar = try? c.decode(BarSet.self, forKey: .bar)
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(w, forKey: .w); try c.encode(r, forKey: .r)
        if !min.isEmpty { try c.encode(min, forKey: .min) }
        if let p { try c.encode(p, forKey: .p) }
        if let inkW { try c.encode(inkW, forKey: .inkW) }
        if let inkR { try c.encode(inkR, forKey: .inkR) }
        if let done { try c.encode(done, forKey: .done) }
        if let tag, !tag.isEmpty { try c.encode(tag, forKey: .tag) }
        if let bar { try c.encode(bar, forKey: .bar) }
    }
    var isDone: Bool { done == true }
    var normalizedTag: String? {
        guard let raw = tag?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() else { return nil }
        return (raw == "W" || raw == "D") ? raw : nil
    }
    /// 点组号列循环切换：普通组 → W（热身）→ D（递减组）→ 普通组
    mutating func cycleTag() {
        switch normalizedTag {
        case nil: tag = "W"
        case "W": tag = "D"
        default: tag = nil
        }
    }
    /// 表格「组」列显示文本：W/D 直接显示标记，普通组按非热身组顺序编号（1, 2, 3…）
    static func displayLabel(at index: Int, in sets: [SetRow]) -> String {
        guard index >= 0, index < sets.count else { return "\(index + 1)" }
        if let t = sets[index].normalizedTag { return t }
        var num = 0
        for i in 0...index where sets[i].normalizedTag != "W" {
            num += 1
        }
        return "\(max(1, num))"
    }
    var platesText: String? { p.map { $0.map(String.init).joined(separator: "/") } }
    var weight: Double { Double(w) ?? 0 }
    // 组内暂停（rest-pause）写成 10+5：算一组，次数按总数 15 算
    var reps: Double { SetRow.total(r) ?? 0 }
    var isRP: Bool { r.contains("+") }
    static func total(_ s: String) -> Double? {
        let parts = s.split(separator: "+", omittingEmptySubsequences: true).compactMap { Double($0) }
        return parts.isEmpty ? nil : parts.reduce(0, +)
    }
}

struct Exercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var sets: [SetRow]
    var inkName: String? = nil   // 全部手写模式：动作名的笔迹
    var setup: String? = nil     // 动作备注：器械设置（座椅高度等），不影响是不是同一个动作
    enum CodingKeys: String, CodingKey { case name, sets, inkName, setup }
    init(name: String, sets: [SetRow] = [SetRow()]) { self.name = name; self.sets = sets }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        sets = (try? c.decode([SetRow].self, forKey: .sets)) ?? []
        inkName = try? c.decode(String.self, forKey: .inkName)
        setup = try? c.decode(String.self, forKey: .setup)
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name); try c.encode(sets, forKey: .sets)
        if let inkName { try c.encode(inkName, forKey: .inkName) }
        if let setup, !setup.isEmpty { try c.encode(setup, forKey: .setup) }
    }
    var isCardio: Bool { Parts.of(name) == "有氧" }
    var displayName: String { DataVocab.exercise(name) }
    var isRP: Bool { sets.contains(where: \.isRP) }   // 有一组用了 10+5，名字后面标（组内暂停）
    var best: Double { sets.map(\.weight).max() ?? 0 }
}

struct Workout: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var date: String = Day.today
    var parts: [String] = []
    var title = ""
    var exercises: [Exercise] = []
    var note = ""
    var mood: Int? = nil
    var createdAt: Double = Date().timeIntervalSince1970 * 1000
    var editedAt: Double = 0     // 最后一次保存的时间（秒），iCloud 合并时用
    var gym: GymRef? = nil       // 本次训练地点（健身房）
    enum CodingKeys: String, CodingKey { case id, date, parts, title, exercises, note, mood, createdAt, editedAt, gym }
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = flex(c, .id); if id.isEmpty { id = UUID().uuidString }
        date = (try? c.decode(String.self, forKey: .date)) ?? Day.today
        parts = (try? c.decode([String].self, forKey: .parts)) ?? []
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        exercises = (try? c.decode([Exercise].self, forKey: .exercises)) ?? []
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        mood = try? c.decode(Int.self, forKey: .mood)
        createdAt = (try? c.decode(Double.self, forKey: .createdAt)) ?? 0
        editedAt = (try? c.decode(Double.self, forKey: .editedAt)) ?? 0
        gym = try? c.decode(GymRef.self, forKey: .gym)
    }
    // 有氧不算组数
    var setCount: Int { exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets.count } }
    var cardioMin: Double { exercises.filter(\.isCardio).flatMap(\.sets).reduce(0) { $0 + (Double($1.min) ?? 0) } }
    var displayTitle: String { !title.isEmpty ? title : parts.isEmpty ? String(localized: "Strength Workout") : DataVocab.partsJoined(parts) }
    var volume: Double {
        exercises
            .filter { !$0.isCardio && !$0.isTimed }
            .flatMap(\.sets)
            .reduce(0) { $0 + $1.weight * $1.reps }
    }
    // 某个部位的动作（动作名认不出部位时算到这次训练的第一个部位）
    func exercises(of part: String) -> [Exercise] {
        exercises.filter { (Parts.of($0.name) ?? parts.first ?? "") == part }
    }
}

struct WeightRow: Codable, Hashable, Identifiable {
    var date: String
    var kg: Double
    var id: String { date }
    enum CodingKeys: String, CodingKey { case date, kg }
    init(date: String, kg: Double) { self.date = date; self.kg = kg }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        date = (try? c.decode(String.self, forKey: .date)) ?? Day.today
        kg = Double(flex(c, .kg)) ?? 0
    }
}

struct Meal: Codable, Hashable {
    var t = ""
    var kcal = ""
}

struct Cycle: Codable, Hashable {
    var on = false
    var steps: [[String]] = [["胸"], ["背"], ["腿"], [], ["肩", "手臂"], []]
    var start = ""
    // 按星期排：steps 固定 7 天，下标 0 = 周一（旧数据没有这个字段 = 按循环天数）
    var weekly: Bool? = nil
    // 每天的动作模板，下标和 steps 对齐；没配动作的天为空数组（旧数据没有 = 全部没配）
    var plans: [[PrepEx]]? = nil

    var isWeekly: Bool { weekly == true }

    // 今天是这一圈的第几天（从 0 数）
    func index(on day: String = Day.today) -> Int {
        let n = steps.count
        guard n > 0 else { return 0 }
        if isWeekly { return Self.weekdayIndex(day) % n }
        let k = Day.between(start.isEmpty ? day : start, day) % n
        return (k + n) % n
    }
    // 周一 = 0 … 周日 = 6
    static func weekdayIndex(_ day: String) -> Int {
        let w = Calendar(identifier: .gregorian).component(.weekday, from: Day.date(day)) // 周日 = 1
        return (w + 5) % 7
    }
    static func weekdayName(_ i: Int, isChinese: Bool = AppLang.isChinese) -> String {
        let zh = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        let en = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let k = ((i % 7) + 7) % 7
        return isChinese ? zh[k] : en[k]
    }
    // 第 i 天的名字：按星期 = 周一，按循环 = 第1天
    func dayLabel(_ i: Int, isChinese: Bool = AppLang.isChinese) -> String {
        if isWeekly { return Self.weekdayName(i, isChinese: isChinese) }
        return isChinese ? "第\(i + 1)天" : "Day \(i + 1)"
    }
    // 第 i 天的动作模板（只算有名字的动作）
    func plan(at i: Int) -> [PrepEx] {
        guard let plans, i >= 0, i < plans.count else { return [] }
        return plans[i].filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    }
    // 第 i 天实际涉及的部位（合并 steps[i] 与模板动作自动识别的部位，按 Parts.all 顺序去重）
    func effectiveParts(at i: Int) -> [String] {
        guard i >= 0, i < steps.count else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for p in steps[i] where seen.insert(p).inserted { out.append(p) }
        for ex in plan(at: i) {
            if let p = Parts.of(ex.name), seen.insert(p).inserted { out.append(p) }
        }
        return Parts.all.filter { out.contains($0) }
    }
    // 首页横向列出的所有训练/模板日下标：今天按计划的那天排第一，过滤纯休息日（若全空则保留全部）
    func orderedSelectableDayIndices(scheduledToday: Int) -> [Int] {
        guard !steps.isEmpty else { return [] }
        let nonRest = steps.indices.filter { !steps[$0].isEmpty || !plan(at: $0).isEmpty }
        var ordered = nonRest.isEmpty ? Array(steps.indices) : nonRest
        if scheduledToday >= 0, scheduledToday < steps.count {
            if let pos = ordered.firstIndex(of: scheduledToday) {
                ordered.remove(at: pos)
                ordered.insert(scheduledToday, at: 0)
            } else {
                ordered.insert(scheduledToday, at: 0)
            }
        }
        return ordered
    }
    // 手动选部位时，自动寻找部位相同的模板日（仅在配置了动作模板的日子里匹配）；找不到返回 nil
    func matchingPlanDayIndex(for pickedParts: [String]) -> Int? {
        let target = Set(pickedParts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        guard !target.isEmpty else { return nil }
        let candidates = steps.indices.filter { !plan(at: $0).isEmpty }
        guard !candidates.isEmpty else { return nil }
        let wantsCardio = target.contains("有氧")

        func normalized(_ parts: [String]) -> Set<String> {
            let s = Set(parts)
            return wantsCardio ? s : s.subtracting(["有氧"])
        }

        // 1) 与计划该天 steps 完全一致
        if let exactStep = candidates.first(where: { normalized(steps[$0]) == target }) {
            return exactStep
        }
        // 2) 与该天模板动作推算出的部位完全一致
        if let exactEffective = candidates.first(where: { normalized(effectiveParts(at: $0)) == target }) {
            return exactEffective
        }
        // 3) steps 包含全部所选部位（优先额外部位最少）
        let stepSupersets = candidates.filter { target.isSubset(of: normalized(steps[$0])) }
        if let best = stepSupersets.min(by: { normalized(steps[$0]).count < normalized(steps[$1]).count }) {
            return best
        }
        // 4) effectiveParts 包含全部所选部位（优先额外部位最少）
        let effSupersets = candidates.filter { target.isSubset(of: normalized(effectiveParts(at: $0))) }
        if let best = effSupersets.min(by: { normalized(effectiveParts(at: $0)).count < normalized(effectiveParts(at: $1)).count }) {
            return best
        }
        return nil
    }
    // 改天数后把模板补齐/截断，保证和 steps 一样长
    mutating func normalizePlans() {
        var p = plans ?? []
        if p.count < steps.count { p += Array(repeating: [], count: steps.count - p.count) }
        if p.count > steps.count { p = Array(p.prefix(steps.count)) }
        plans = p.allSatisfy(\.isEmpty) ? nil : p
    }
    // 按模板生成一次训练：动作、组数、模板里填好的重量/次数带进来；部位按动作推算，推不出用这一天的部位
    static func workout(from plan: [PrepEx], parts: [String]) -> Workout {
        var w = Workout()
        w.exercises = plan.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }.map { x in
            Exercise(name: x.name, sets: x.cardio ? [SetRow(min: x.setRows.first?.min ?? "")] : x.setRows.map { SetRow(w: $0.w, r: $0.r, p: $0.p) })
        }
        var ps: [String] = []
        for x in w.exercises { if let p = Parts.of(x.name), !ps.contains(p) { ps.append(p) } }
        for p in parts where !ps.contains(p) { ps.append(p) }
        w.parts = Parts.all.filter { ps.contains($0) }
        return w
    }
    // 首页模板行右边的小字：4 × 8-12 / 20 分钟
    static func planDetail(_ x: PrepEx, isChinese: Bool = AppLang.isChinese) -> String {
        if x.cardio {
            let m = x.setRows.first?.min ?? ""
            if m.isEmpty { return isChinese ? "有氧" : "Cardio" }
            return isChinese ? "\(m) 分钟" : "\(m) min"
        }
        let n = x.setRows.count
        let reps = x.setRows.first(where: { !$0.r.isEmpty })?.r ?? x.reps
        return reps.isEmpty ? (isChinese ? "\(n) 组" : "\(n) sets") : "\(n) × \(reps)"
    }
    static func startFor(_ i: Int) -> String { Day.add(Day.today, -i) }
    static func name(_ s: [String]) -> String { s.isEmpty ? String(localized: "Rest Day") : DataVocab.partsJoined(s, separator: "+") }
}

// 网页版“导出备份”的文件格式
struct Backup: Codable {
    var entries: [Workout]?
    var weights: [WeightRow]?
    var ink: [String: String]? = nil   // 手写笔迹：编号 → 笔迹数据（base64），导回来照样显示原样笔迹
}

// 挂片器械的设置（按动作名存）：几根挂杆、每片多重、器械本身多重
struct PlateCfg: Codable, Hashable {
    var pegs = 2
    var kg = 20.0
    var base = 0.0
    func total(_ p: [Int]) -> Double { base + Double(p.reduce(0, +)) * kg }
    var labels: [String] {
        switch pegs {
        case 1: return [String(localized: "Plate")]
        case 2: return [String(localized: "Top"), String(localized: "Bottom")]
        case 3: return [String(localized: "Top"), String(localized: "Mid"), String(localized: "Bottom")]
        default: return (1...pegs).map { "\($0)" }
        }
    }
}

// 动作关联的健身器械信息（名称/品牌/型号跟 CloudSync 同步；photo 仅存本机文件名）
struct MachineInfo: Codable, Hashable {
    var name: String            // 用户确认的器械名，例「坐姿推胸机」
    var brand: String?          // 机身文字识别出的品牌，例 ROSEN
    var model: String?          // 型号文字，例 VERTICAL CHEST
    var photo: String?          // 本机文件名（大图）
    var confidence: Double?     // 识别把握，手动填写时为 nil
    var date: Date
}
