import SwiftUI

// 卡片：实色表面（白天 secondarySystemGroupedBackground / 夜间 0.11 + 0.5pt 描边，无阴影），统一圆角 28
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .solidCardSurface(in: shape)
    }
}

// 系统开了“减弱动态效果”或低电量模式时，动画收敛一点，也更省电
enum Motion {
    static var calm: Bool { UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled }
    static var reduce: Bool { UIAccessibility.isReduceMotionEnabled }
}

// 轻量弹簧过渡（无装饰性模糊漂移）
struct Rise: ViewModifier {
    let index: Int
    func body(content: Content) -> some View {
        let _ = index
        content
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
    func rise(_ i: Int) -> some View { modifier(Rise(index: i)) }
}

// 部位按钮（可多选）：实色胶囊，选中项统一使用 Theme.accent + 白字，未选中 tertiarySystemFill（字号 ≥15，间距 8 的倍数）
struct PartChips: View {
    let parts: [String]
    @Binding var selected: [String]

    var body: some View {
        let cols = min(max(parts.count, 1), 4)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
            ForEach(parts, id: \.self) { p in
                let on = selected.contains(p)
                Button {
                    if on {
                        selected.removeAll { $0 == p }
                    } else {
                        selected = parts.filter { $0 == p || selected.contains($0) }
                    }
                } label: {
                    Text(Parts.display(p))
                        .font(.system(size: 15, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(
                            on
                                ? (Skin.current == .x ? Color(.systemBackground) : Color.white)
                                : Color.secondary
                        )
                        .background {
                            Capsule()
                                .fill(on ? Theme.accent : Color(.tertiarySystemFill))
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: on)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// 6 部位分段栏：实色胶囊分段，英文自适应宽度避免 Shoulders 截断
struct PartSegmentPicker: View {
    @EnvironmentObject var store: Store
    @Binding var selection: String
    var showTodayDots: Bool = false
    @Namespace private var pillNS

    private var doneToday: Set<String> {
        guard showTodayDots else { return [] }
        var d = Set<String>()
        for w in store.workouts where w.date == Day.today {
            d.formUnion(w.parts)
            for x in w.exercises where !x.sets.isEmpty { if let p = Parts.of(x.name) { d.insert(p) } }
        }
        return d
    }

    var body: some View {
        let done = doneToday
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Parts.strength, id: \.self) { p in
                    segmentButton(p, done: done.contains(p), expand: true)
                }
            }
            .padding(4)
            .background(Capsule().fill(Color(.tertiarySystemFill)))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Parts.strength, id: \.self) { p in
                        segmentButton(p, done: done.contains(p), expand: false)
                    }
                }
                .padding(4)
            }
            .background(Capsule().fill(Color(.tertiarySystemFill)))
            .clipShape(Capsule())
        }
    }

    @ViewBuilder
    private func segmentButton(_ p: String, done: Bool, expand: Bool) -> some View {
        let active = selection == p
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { selection = p }
        } label: {
            VStack(spacing: 2) {
                Text(Parts.display(p))
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if showTodayDots {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 4, height: 4)
                        .opacity(done ? 1 : 0)
                }
            }
            .foregroundStyle(active ? (Skin.current == .x ? Color(.systemBackground) : .white) : Color.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, showTodayDots ? 5 : 7)
            .frame(maxWidth: expand ? .infinity : nil)
            .background {
                if active {
                    Capsule()
                        .fill(Theme.accent)
                        .matchedGeometryEffect(id: "partSegPill", in: pillNS)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// 大按钮：主操作用强调色胶囊，次操作用玻璃胶囊
struct BigButton: View {
    let title: String
    var gradient = true
    let action: () -> Void
    var body: some View {
        if gradient {
            AccentCapsuleButton(title: title, height: 54, action: action)
        } else {
            GlassCapsuleButton(height: 50, action: action) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// 一次训练的卡片
struct WorkoutCard: View {
    let w: Workout
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(w.displayTitle).font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(Day.label(w.date)).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            ForEach(w.exercises.prefix(6)) { x in
                HStack(alignment: .firstTextBaseline) {
                    Text(x.displayName).font(.system(size: 15))
                    Spacer()
                    SetsInkLine(x: x, text: setsText(x)).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if w.exercises.count > 6 {
                Text("+\(w.exercises.count - 6) more exercises").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            if !w.note.isEmpty {
                Text(w.note).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .card()
    }
}

// “80kg × 5 ×2 · 70kg × 8”
func setsText(_ x: Exercise) -> String {
    if x.isCardio {
        let m = x.sets.reduce(0) { $0 + (Double($1.min) ?? 0) }
        return m > 0 ? String(localized: "\(fmtNum(m)) min") : DataVocab.part("有氧")
    }
    let exLb = WU.lb(for: x.name)
    if x.isTimed {
        var groups: [(String, Int)] = []
        for s in x.sets {
            let t = TimedExercise.setLabel(s, inLb: exLb)
            if let last = groups.last, last.0 == t { groups[groups.count - 1].1 += 1 } else { groups.append((t, 1)) }
        }
        return groups.map { $0.1 > 1 ? String(localized: "\($0.0) ×\($0.1) sets") : $0.0 }.joined(separator: " · ")
    }
    let exUnit = WU.symbol(for: x.name)
    var groups: [(String, Int)] = []
    for s in x.sets {
        let wDisp = WU.displayString(fromStoredKg: s.w, inLb: exLb)
        let t: String
        if wDisp.isEmpty {
            t = s.r.isEmpty ? "—" : String(localized: "\(s.r) reps")
        } else if s.r.isEmpty {
            t = "\(wDisp)\(exUnit)"
        } else {
            t = "\(wDisp)\(exUnit) × \(s.r)"
        }
        if let last = groups.last, last.0 == t { groups[groups.count - 1].1 += 1 } else { groups.append((t, 1)) }
    }
    return groups.map { $0.1 > 1 ? String(localized: "\($0.0) ×\($0.1) sets") : $0.0 }.joined(separator: " · ")
}

func fmtNum(_ d: Double) -> String {
    if d == d.rounded() { return String(Int(d)) }
    let r1 = (d * 10).rounded() / 10
    if abs(d - r1) < 0.005 { return r1 == r1.rounded() ? String(Int(r1)) : String(format: "%.1f", r1) }
    return String(format: "%.2f", d)
}

// 震动（静态缓存生成器并在启动时预热，避免每次点击重新创建 UIImpactFeedbackGenerator）
enum Haptic {
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGen = UIImpactFeedbackGenerator(style: .heavy)
    private static let softGen = UIImpactFeedbackGenerator(style: .soft)
    private static let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private static let notifyGen = UINotificationFeedbackGenerator()

    static func prepareAll() {
        let work = {
            lightGen.prepare()
            mediumGen.prepare()
            notifyGen.prepare()
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private static func generator(for style: UIImpactFeedbackGenerator.FeedbackStyle) -> UIImpactFeedbackGenerator {
        switch style {
        case .light: return lightGen
        case .medium: return mediumGen
        case .heavy: return heavyGen
        case .soft: return softGen
        case .rigid: return rigidGen
        @unknown default: return lightGen
        }
    }

    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        let work = {
            let g = generator(for: style)
            g.impactOccurred()
            g.prepare()
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    static func success() {
        let work = {
            notifyGen.notificationOccurred(.success)
            notifyGen.prepare()
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}

// 重量单位：公斤 / 磅（我 → 单位）。内部一律存 kg，显示和输入时换算（1 lb = 0.45359237 kg，lb 显示保留 0.5 精度）
enum WU {
    static let key = "xt.unit"
    static let perExerciseKey = "xt.unitPerExercise"
    static let exerciseUnitsKey = "xt.exerciseUnits"
    static let storageV2Key = "xt.unitStorageKgV2"
    static let kgPerLb = 0.45359237
    static let perKg = 1.0 / kgPerLb

    static func defaultUnit(isChinese: Bool = AppLang.isChinese, regionCode: String? = Locale.current.region?.identifier) -> String {
        if isChinese { return "kg" }
        let r = (regionCode ?? "").uppercased()
        return (r == "US" || r == "LR" || r == "MM") ? "lb" : "kg"
    }

    static var unit: String {
        if let saved = UserDefaults.standard.string(forKey: key), saved == "kg" || saved == "lb" {
            return saved
        }
        return defaultUnit()
    }

    static func setUnit(_ value: String) {
        UserDefaults.standard.set(value == "lb" ? "lb" : "kg", forKey: key)
    }

    static var perExerciseEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: perExerciseKey) }
        set { UserDefaults.standard.set(newValue, forKey: perExerciseKey) }
    }

    static var exerciseUnits: [String: String] {
        guard let raw = UserDefaults.standard.dictionary(forKey: exerciseUnitsKey) as? [String: String] else {
            return [:]
        }
        return raw.filter { $0.value == "kg" || $0.value == "lb" }
    }

    static func lb(for exercise: String) -> Bool {
        guard perExerciseEnabled else { return lb }
        if let v = exerciseUnits[exercise] {
            return v == "lb"
        }
        return lb
    }

    static func unitString(for exercise: String) -> String {
        lb(for: exercise) ? "lb" : "kg"
    }

    static func symbol(for exercise: String) -> String {
        unitString(for: exercise)
    }

    static func isCustomUnit(for exercise: String) -> Bool {
        perExerciseEnabled && lb(for: exercise) != lb
    }

    static func setUnit(_ u: String, for exercise: String) {
        let name = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, u == "kg" || u == "lb" else { return }
        var dict = exerciseUnits
        dict[name] = u
        UserDefaults.standard.set(dict, forKey: exerciseUnitsKey)
    }

    static func clearUnit(for exercise: String) {
        var dict = exerciseUnits
        guard dict.removeValue(forKey: exercise) != nil else { return }
        UserDefaults.standard.set(dict, forKey: exerciseUnitsKey)
    }

    static func renameExercise(from oldName: String, to newName: String) {
        let oldTrim = oldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTrim = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oldTrim.isEmpty, !newTrim.isEmpty, oldTrim != newTrim else { return }
        var dict = exerciseUnits
        guard let val = dict.removeValue(forKey: oldTrim) else { return }
        if dict[newTrim] == nil {
            dict[newTrim] = val
        }
        UserDefaults.standard.set(dict, forKey: exerciseUnitsKey)
    }

    static var customizedExercises: [String] {
        exerciseUnits.keys.sorted()
    }

    static var lb: Bool { unit == "lb" }
    static var s: String { lb ? "lb" : "kg" }
    static var plates: [Double] { plateWeights(lb: lb) }
    static func plateWeights(lb: Bool) -> [Double] { lb ? [45, 35, 25, 10, 5, 2.5] : [20, 15, 10, 5, 2.5] }
    static var platesKg: [Double] { [20, 15, 10, 5, 2.5] }

    static func toKg(_ value: Double, fromLb: Bool = lb) -> Double {
        fromLb ? value * kgPerLb : value
    }

    static func fromKg(_ kg: Double, toLb: Bool = lb) -> Double {
        toLb ? kg / kgPerLb : kg
    }

    static func display(_ kg: Double, inLb: Bool = lb) -> Double {
        if inLb {
            return ((kg / kgPerLb) * 2).rounded() / 2
        }
        return (kg * 100).rounded() / 100
    }

    static func displayText(_ kg: Double, inLb: Bool = lb) -> String {
        fmtNum(display(kg, inLb: inLb))
    }

    static func deltaText(_ deltaKg: Double, inLb: Bool = lb) -> String {
        fmtNum(display(abs(deltaKg), inLb: inLb))
    }

    static func displayVolume(_ kgVol: Double, inLb: Bool = lb) -> Double {
        inLb ? ((kgVol / kgPerLb) * 2).rounded() / 2 : (kgVol * 10).rounded() / 10
    }

    static func storeKgString(_ kg: Double) -> String {
        let r = (kg * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        let s = String(format: "%.2f", r)
        return s.hasSuffix("0") ? String(s.dropLast()) : s
    }

    static func displayString(fromStoredKg raw: String, inLb: Bool = lb) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let kg = Double(t) else { return raw }
        return displayText(kg, inLb: inLb)
    }

    static func storedKgString(fromInput raw: String, fromLb: Bool = lb) -> String {
        let cleaned = raw.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        guard let v = Double(cleaned) else { return cleaned }
        return storeKgString(toKg(v, fromLb: fromLb))
    }

    static func conv(_ v: Double, toLb: Bool) -> Double {
        toLb ? display(v, inLb: true) : (toKg(v, fromLb: true) * 100).rounded() / 100
    }
    static func conv(_ s: String, toLb: Bool) -> String {
        guard let v = Double(s), v > 0 else { return s }
        return toLb ? displayText(v, inLb: true) : storeKgString(toKg(v, fromLb: true))
    }
    static func plate(_ v: Double, toLb: Bool) -> Double {
        let kg: [Double] = [20, 15, 10, 5, 2.5], lb: [Double] = [45, 35, 25, 10, 5, 2.5]
        if toLb, let i = kg.firstIndex(of: v) { return lb[i] }
        if !toLb, let i = lb.firstIndex(of: v) { return i < kg.count ? kg[i] : 2.5 }
        return conv(v, toLb: toLb)
    }
}
