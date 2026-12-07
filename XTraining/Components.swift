import SwiftUI

// 卡片：iOS 26 以上用液态玻璃，以下用毛玻璃
struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let base = content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        if #available(iOS 26.0, *) {
            base.glassEffect(.regular, in: shape)
        } else {
            base
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.06), radius: 12, y: 6)
        }
    }
}

// 系统开了“减弱动态效果”或低电量模式时，动画收敛一点，也更省电
enum Motion {
    static var calm: Bool { UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled }
    static var reduce: Bool { UIAccessibility.isReduceMotionEnabled }
}

// 出现时从下面浮上来，按顺序一个个出现
struct Rise: ViewModifier {
    let index: Int
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || Motion.reduce ? 0 : 18)
            .blur(radius: shown || Motion.reduce ? 0 : 6)
            .scaleEffect(shown || Motion.reduce ? 1 : 0.97, anchor: .top)
            .onAppear {
                if Motion.reduce { withAnimation(.easeOut(duration: 0.2)) { shown = true }; return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
    func rise(_ i: Int) -> some View { modifier(Rise(index: i)) }
}

// 部位按钮（可多选）
struct PartChips: View {
    let parts: [String]
    @Binding var selected: [String]
    var body: some View {
        let cols = AppLang.isChinese ? min(parts.count, 6) : min(parts.count, 4)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
            ForEach(parts, id: \.self) { p in
                let on = selected.contains(p)
                Button {
                    if on { selected.removeAll { $0 == p } } else { selected = parts.filter { $0 == p || selected.contains($0) } }
                } label: {
                    Text(Parts.display(p)).font(.subheadline.bold())
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .background(on ? Parts.color(p) : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .scaleEffect(on ? 1.04 : 1)
                }
                .buttonStyle(.plain)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: on)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// 6 部位分段栏：中文保持系统等宽分段，英文按内容自适应宽度避免 Shoulders 截断
struct PartSegmentPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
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
        if AppLang.isChinese {
            Picker("Muscle Group", selection: $selection.animation(.snappy)) {
                ForEach(Parts.strength, id: \.self) { Text(Parts.display($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .overlay(alignment: .bottom) { if showTodayDots { TodayPartDots() } }
        } else {
            let done = doneToday
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(Parts.strength, id: \.self) { p in
                        segmentButton(p, done: done.contains(p), expand: true)
                    }
                }
                .padding(3)
                .background(Capsule().fill(Color(.tertiarySystemFill)))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(Parts.strength, id: \.self) { p in
                            segmentButton(p, done: done.contains(p), expand: false)
                        }
                    }
                    .padding(3)
                }
                .background(Capsule().fill(Color(.tertiarySystemFill)))
                .clipShape(Capsule())
            }
        }
    }

    @ViewBuilder
    private func segmentButton(_ p: String, done: Bool, expand: Bool) -> some View {
        let active = selection == p
        Button {
            withAnimation(.snappy(duration: 0.25)) { selection = p }
        } label: {
            VStack(spacing: 2) {
                Text(Parts.display(p))
                    .font(.footnote.weight(active ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if showTodayDots {
                    Circle()
                        .fill(Color(hex: 0xff3b30))
                        .frame(width: 4, height: 4)
                        .opacity(done ? 1 : 0)
                }
            }
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, showTodayDots ? 4 : 6)
            .frame(maxWidth: expand ? .infinity : nil)
            .background {
                if active {
                    Capsule()
                        .fill(scheme == .dark ? Color(.secondarySystemFill) : Color(.systemBackground))
                        .shadow(color: .black.opacity(scheme == .dark ? 0.22 : 0.08), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "partSegPill", in: pillNS)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// 大按钮：渐变 + 一道光慢慢扫过，按下去会缩一下
struct BigButton: View {
    let title: String
    var gradient = true
    let action: () -> Void
    @State private var sweep = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(gradient ? Brand.ink : Color.primary)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                    if gradient {
                        shape.fill(Brand.gradient)
                            .overlay {
                                GeometryReader { g in
                                    LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: g.size.width * 0.35)
                                        .rotationEffect(.degrees(18))
                                        .offset(x: sweep ? g.size.width * 1.2 : -g.size.width * 0.5)
                                }
                                .clipShape(shape)
                                .allowsHitTesting(false)
                            }
                            .shadow(color: Brand.pink.opacity(0.3), radius: 10, y: 5)
                    } else {
                        shape.fill(Color(.tertiarySystemFill))
                    }
                }
        }
        .buttonStyle(PressScale())
        .onAppear {
            guard gradient, !Motion.calm else { return }
            withAnimation(.easeInOut(duration: 2.2).delay(0.6).repeatForever(autoreverses: false)) { sweep = true }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 24, weight: .heavy, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// 一次训练的卡片（首页列表用）
struct WorkoutCard: View {
    let w: Workout
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach(w.parts, id: \.self) { p in
                    Circle().fill(Parts.color(p)).frame(width: 8, height: 8)
                }
                Text(w.displayTitle).font(.headline)
                Spacer()
                Text(Day.label(w.date)).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(w.exercises.prefix(6)) { x in
                HStack(alignment: .firstTextBaseline) {
                    Text(x.displayName).font(.subheadline)
                    Spacer()
                    Text(setsText(x)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if w.exercises.count > 6 { Text("+\(w.exercises.count - 6) more exercises").font(.caption).foregroundStyle(.secondary) }
            if !w.note.isEmpty { Text(w.note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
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
    var groups: [(String, Int)] = []
    for s in x.sets {
        let wDisp = WU.displayString(fromStoredKg: s.w)
        let t: String
        if wDisp.isEmpty {
            t = s.r.isEmpty ? "—" : String(localized: "\(s.r) reps")
        } else if s.r.isEmpty {
            t = "\(wDisp)\(WU.s)"
        } else {
            t = "\(wDisp)\(WU.s) × \(s.r)"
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

// 震动
enum Haptic {
    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        let g = UIImpactFeedbackGenerator(style: style); g.prepare(); g.impactOccurred()
    }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

// 重量单位：公斤 / 磅（我 → 单位）。内部一律存 kg，显示和输入时换算（1 lb = 0.45359237 kg，lb 显示保留 0.5 精度）
enum WU {
    static let key = "xt.unit"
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

    static var lb: Bool { unit == "lb" }
    static var s: String { lb ? "lb" : "kg" }
    static var plates: [Double] { lb ? [45, 35, 25, 10, 5, 2.5] : [20, 15, 10, 5, 2.5] }
    static var platesKg: [Double] { [20, 15, 10, 5, 2.5] }

    /// 显示单位值 → 内部存储值（kg）
    static func toKg(_ value: Double, fromLb: Bool = lb) -> Double {
        fromLb ? value * kgPerLb : value
    }

    /// 内部存储值（kg）→ 目标显示单位精确值
    static func fromKg(_ kg: Double, toLb: Bool = lb) -> Double {
        toLb ? kg / kgPerLb : kg
    }

    /// 内部 kg → 显示用数值（lb 保留 0.5 精度；kg 保留原精度/0.5 对齐）
    static func display(_ kg: Double, inLb: Bool = lb) -> Double {
        if inLb {
            return ((kg / kgPerLb) * 2).rounded() / 2
        }
        return (kg * 100).rounded() / 100
    }

    /// 内部 kg → 格式化显示数字（不含单位）
    static func displayText(_ kg: Double, inLb: Bool = lb) -> String {
        fmtNum(display(kg, inLb: inLb))
    }

    /// 内部 kg 差值 → 格式化显示差值（不含符号和单位）
    static func deltaText(_ deltaKg: Double, inLb: Bool = lb) -> String {
        fmtNum(display(abs(deltaKg), inLb: inLb))
    }

    /// 内部容量（kg）→ 显示单位容量
    static func displayVolume(_ kgVol: Double, inLb: Bool = lb) -> Double {
        inLb ? ((kgVol / kgPerLb) * 2).rounded() / 2 : (kgVol * 10).rounded() / 10
    }

    /// 内部 kg 存储字符串（最多 2 位小数，去掉多余 0；例如 135 lb → "61.23"）
    static func storeKgString(_ kg: Double) -> String {
        let r = (kg * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        let s = String(format: "%.2f", r)
        return s.hasSuffix("0") ? String(s.dropLast()) : s
    }

    /// 内部存储字符串（kg）→ 显示字符串（当前单位，保留空串）
    static func displayString(fromStoredKg raw: String, inLb: Bool = lb) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let kg = Double(t) else { return raw }
        return displayText(kg, inLb: inLb)
    }

    /// 用户输入字符串（当前单位）→ 内部存储字符串（kg）
    static func storedKgString(fromInput raw: String, fromLb: Bool = lb) -> String {
        let cleaned = raw.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        guard let v = Double(cleaned) else { return cleaned }
        return storeKgString(toKg(v, fromLb: fromLb))
    }

    // 兼容旧换算辅助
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
