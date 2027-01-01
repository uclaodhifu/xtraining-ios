import SwiftUI

// MARK: - PR4 首页习惯追踪（9 项三列小卡，编辑排序，喝水菜单/长按速记 + HealthKit 写回）

enum HabitKind: String, CaseIterable, Identifiable, Codable {
    case steps
    case sleep
    case water
    case activeEnergy
    case exerciseMin
    case restingHR
    case protein
    case vo2Max
    case bedtime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .steps: return AppLang.isChinese ? "步数" : "Steps"
        case .sleep: return AppLang.isChinese ? "睡眠" : "Sleep"
        case .water: return AppLang.isChinese ? "喝水" : "Water"
        case .activeEnergy: return AppLang.isChinese ? "活动" : "Active"
        case .exerciseMin: return AppLang.isChinese ? "锻炼" : "Exercise"
        case .restingHR: return AppLang.isChinese ? "静息心率" : "Resting HR"
        case .protein: return AppLang.isChinese ? "蛋白质" : "Protein"
        case .vo2Max: return AppLang.isChinese ? "最大摄氧量" : "VO₂ Max"
        case .bedtime: return AppLang.isChinese ? "入睡时间" : "Bedtime"
        }
    }

    var symbol: String {
        switch self {
        case .steps: return "figure.walk"
        case .sleep: return "moon.fill"
        case .water: return "drop.fill"
        case .activeEnergy: return "flame.fill"
        case .exerciseMin: return "dumbbell.fill"
        case .restingHR: return "heart.fill"
        case .protein: return "bolt.heart.fill"
        case .vo2Max: return "waveform.path.ecg"
        case .bedtime: return "bed.double.fill"
        }
    }

    var accentHex: UInt32 {
        switch self {
        case .steps: return 0xF59E0B
        case .sleep: return 0x8B5CF6
        case .water: return 0x38BDF8
        case .activeEnergy: return 0xF43F5E
        case .exerciseMin: return 0x22C55E
        case .restingHR: return 0xEF4444
        case .protein: return 0xEAB308
        case .vo2Max: return 0xD946EF
        case .bedtime: return 0x7C3AED
        }
    }

    var accentColor: Color { Color(hex: accentHex) }

    /// 没戴手表测不到的项目，无数据时自动隐藏
    var requiresWatchMetric: Bool {
        switch self {
        case .restingHR, .vo2Max, .bedtime: return true
        default: return false
        }
    }
}

struct WaterPreset: Identifiable, Equatable {
    let ml: Int
    let title: String
    let subtitle: String
    let symbol: String
    var id: Int { ml }

    static var defaults: [WaterPreset] {
        [
            WaterPreset(ml: 250, title: "250 ml", subtitle: AppLang.isChinese ? "一杯" : "1 Cup", symbol: "cup.and.saucer.fill"),
            WaterPreset(ml: 500, title: "500 ml", subtitle: AppLang.isChinese ? "一瓶" : "1 Bottle", symbol: "waterbottle.fill"),
            WaterPreset(ml: 1500, title: "1.5 L", subtitle: AppLang.isChinese ? "大瓶装" : "Large Bottle", symbol: "waterbottle.fill"),
        ]
    }
}

struct HabitCardState: Equatable {
    let kind: HabitKind
    let primaryValue: String
    let targetSuffix: String
    let statusText: String
    let progress: Double       // 0...1
    let completed: Bool
    let sparkValues: [Double]
}

@MainActor
final class HabitStore: ObservableObject {
    static let shared = HabitStore()
    static let orderKey = "xt.habits.order.v1"
    static let hiddenKey = "xt.habits.hidden.v1"
    static let waterByDayKey = "xt.habits.waterByDay.v1"
    static let lastWaterMLKey = "xt.habits.lastWaterML.v1"
    static let waterGoalML: Double = 2000
    static let activeGoalKcal: Double = 600
    static let exerciseGoalMin: Double = 60

    @Published var order: [HabitKind]
    @Published var hidden: Set<HabitKind>
    @Published var healthSnapshot = HabitHealthSnapshot()
    @Published private(set) var localWaterByDay: [String: Double]
    @Published var lastWaterML: Int

    private let defaults: UserDefaults
    private var pendingWaterHealthML: Double = 0
    /// 单测注入钩子：拦截 HealthKit 喝水写回调用
    var onWriteWaterToHealth: ((Double) async -> Void)? = nil

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.stringArray(forKey: Self.orderKey) {
            let parsed = raw.compactMap(HabitKind.init(rawValue:))
            let missing = HabitKind.allCases.filter { !parsed.contains($0) }
            self.order = parsed + missing
        } else {
            self.order = HabitKind.allCases
        }
        if let rawHidden = defaults.stringArray(forKey: Self.hiddenKey) {
            self.hidden = Set(rawHidden.compactMap(HabitKind.init(rawValue:)))
        } else {
            self.hidden = []
        }
        if let data = defaults.data(forKey: Self.waterByDayKey),
           let map = try? JSONDecoder().decode([String: Double].self, from: data) {
            self.localWaterByDay = map
        } else {
            self.localWaterByDay = [:]
        }
        let savedLast = defaults.integer(forKey: Self.lastWaterMLKey)
        self.lastWaterML = savedLast > 0 ? savedLast : 500
    }

    func todayWaterML(day: String = Day.today) -> Double {
        if DemoMode.active {
            return localWaterByDay[day] ?? 1250
        }
        let local = localWaterByDay[day] ?? 0
        return max(local, healthSnapshot.waterML)
    }

    @discardableResult
    func addWater(ml: Int, day: String = Day.today, deferHealthWrite: Bool = false) -> Bool {
        guard ml > 0 else { return false }
        let prev = todayWaterML(day: day)
        let next = prev + Double(ml)
        localWaterByDay[day] = next
        lastWaterML = ml
        persistWater()
        defaults.set(ml, forKey: Self.lastWaterMLKey)

        let justCompleted = prev < Self.waterGoalML && next >= Self.waterGoalML
        if deferHealthWrite {
            pendingWaterHealthML += Double(ml)
        } else if !DemoMode.active {
            let writer = onWriteWaterToHealth ?? { amount in
                await Health.shared.saveDietaryWater(ml: amount)
            }
            Task { await writer(Double(ml)) }
        }
        return justCompleted
    }

    /// 带撤销语义的连续喝水：先把上一杯未撤销的待写入水量落盘到 Apple 健康，再记入新的一杯（延迟写入）
    @discardableResult
    func logWaterWithPendingFlush(ml: Int, day: String = Day.today) -> Bool {
        flushPendingWaterToHealth()
        return addWater(ml: ml, day: day, deferHealthWrite: true)
    }

    func removeWater(ml: Int, day: String = Day.today) {
        guard ml > 0 else { return }
        let prev = todayWaterML(day: day)
        let next = max(0, prev - Double(ml))
        localWaterByDay[day] = next
        persistWater()
        if pendingWaterHealthML > 0 {
            pendingWaterHealthML = max(0, pendingWaterHealthML - Double(ml))
        }
    }

    func flushPendingWaterToHealth() {
        let amount = pendingWaterHealthML
        guard amount > 0 else { return }
        pendingWaterHealthML = 0
        guard !DemoMode.active else { return }
        let writer = onWriteWaterToHealth ?? { ml in
            await Health.shared.saveDietaryWater(ml: ml)
        }
        Task { await writer(amount) }
    }

    func setVisible(_ kind: HabitKind, visible: Bool) {
        if visible { hidden.remove(kind) }
        else { hidden.insert(kind) }
        defaults.set(hidden.map(\.rawValue), forKey: Self.hiddenKey)
    }

    func move(from source: IndexSet, to destination: Int) {
        order.move(fromOffsets: source, toOffset: destination)
        defaults.set(order.map(\.rawValue), forKey: Self.orderKey)
    }

    func resetLayout() {
        order = HabitKind.allCases
        hidden = []
        defaults.removeObject(forKey: Self.orderKey)
        defaults.removeObject(forKey: Self.hiddenKey)
    }

    func refresh() async {
        guard !DemoMode.active else { return }
        healthSnapshot = await Health.shared.fetchHabitHealthSnapshot()
    }

    func visibleKinds(health: Health) -> [HabitKind] {
        order.filter { kind in
            guard !hidden.contains(kind) else { return false }
            if DemoMode.active { return true }
            if kind.requiresWatchMetric {
                switch kind {
                case .restingHR: return healthSnapshot.restingHR != nil
                case .vo2Max: return healthSnapshot.vo2Max != nil
                case .bedtime: return health.lastNight?.start != nil
                default: return true
                }
            }
            return true
        }
    }

    func cardState(for kind: HabitKind, store: Store, health: Health) -> HabitCardState {
        if DemoMode.active {
            return demoState(for: kind)
        }
        switch kind {
        case .steps:
            let val = health.todaySteps ?? 0
            let goal = Double(max(1, health.stepGoal))
            let done = val >= goal
            let left = max(0, Int((goal - val).rounded()))
            let goalStr = goal >= 1000 ? "\(fmtNum(goal / 1000))k" : "\(Int(goal))"
            return HabitCardState(
                kind: kind,
                primaryValue: Health.formatIntWithCommas(Int(val.rounded())),
                targetSuffix: "/\(goalStr)",
                statusText: done
                    ? (AppLang.isChinese ? "已达标" : "Done")
                    : (AppLang.isChinese ? "还差 \(Health.formatIntWithCommas(left))" : "\(left) left"),
                progress: min(1, val / goal),
                completed: done,
                sparkValues: [0.3, 0.5, 0.7, 0.45, 0.85, 0.62, min(1, val / goal)]
            )

        case .sleep:
            let sec = health.lastNight?.asleep ?? 0
            let goalSec = Double(max(60, health.sleepGoalMin)) * 60.0
            let (h, m) = SleepTile.durationParts(sec)
            let done = sec >= goalSec * 0.92 && sec > 0
            let valText = sec > 0 ? String(format: "%d:%02d", h, m) : "—"
            return HabitCardState(
                kind: kind,
                primaryValue: valText,
                targetSuffix: AppLang.isChinese ? "小时" : "h",
                statusText: sec == 0
                    ? (AppLang.isChinese ? "无记录" : "No data")
                    : (done ? (AppLang.isChinese ? "正常" : "Good") : (AppLang.isChinese ? "偏少" : "Low")),
                progress: min(1, sec / goalSec),
                completed: done,
                sparkValues: health.recentNights.suffix(5).map { min(1, $0.asleep / goalSec) }
            )

        case .water:
            let ml = todayWaterML()
            let done = ml >= Self.waterGoalML
            let cupsLeft = max(1, Int(ceil((Self.waterGoalML - ml) / 250.0)))
            return HabitCardState(
                kind: kind,
                primaryValue: "\(Int(ml.rounded()))",
                targetSuffix: "/\(Int(Self.waterGoalML))ml",
                statusText: done
                    ? (AppLang.isChinese ? "已达标" : "Done")
                    : (AppLang.isChinese ? "还差 \(cupsLeft) 杯" : "\(cupsLeft) cups left"),
                progress: min(1, ml / Self.waterGoalML),
                completed: done,
                sparkValues: []
            )

        case .activeEnergy:
            let kcal = healthSnapshot.activeKcal
            let done = kcal >= Self.activeGoalKcal
            return HabitCardState(
                kind: kind,
                primaryValue: "\(Int(kcal.rounded()))",
                targetSuffix: AppLang.isChinese ? "/\(Int(Self.activeGoalKcal))千卡" : "/\(Int(Self.activeGoalKcal))kcal",
                statusText: done
                    ? (AppLang.isChinese ? "已达标" : "Done")
                    : (AppLang.isChinese ? "差一点" : "In progress"),
                progress: min(1, kcal / Self.activeGoalKcal),
                completed: done,
                sparkValues: healthSnapshot.recentActiveKcal
            )

        case .exerciseMin:
            let mins = healthSnapshot.exerciseMin
            let done = mins >= Self.exerciseGoalMin
            return HabitCardState(
                kind: kind,
                primaryValue: "\(Int(mins.rounded()))",
                targetSuffix: AppLang.isChinese ? "/\(Int(Self.exerciseGoalMin))分钟" : "/\(Int(Self.exerciseGoalMin))m",
                statusText: done
                    ? (AppLang.isChinese ? "已达标" : "Done")
                    : (AppLang.isChinese ? "进行中" : "Active"),
                progress: min(1, mins / Self.exerciseGoalMin),
                completed: done,
                sparkValues: healthSnapshot.recentExerciseMin
            )

        case .restingHR:
            let rhr = healthSnapshot.restingHR ?? 0
            let done = rhr > 0 && rhr <= 65
            return HabitCardState(
                kind: kind,
                primaryValue: rhr > 0 ? "\(Int(rhr.rounded()))" : "—",
                targetSuffix: "bpm",
                statusText: rhr == 0
                    ? (AppLang.isChinese ? "无数据" : "No data")
                    : (done ? (AppLang.isChinese ? "良好" : "Good") : (AppLang.isChinese ? "偏高" : "Elevated")),
                progress: done ? 1 : 0.6,
                completed: done,
                sparkValues: healthSnapshot.recentRHR
            )

        case .protein:
            let appProtein = store.dietToday.protein
            let grams = appProtein > 0 ? appProtein : healthSnapshot.dietaryProteinG
            let goal = max(60, store.dietTarget(on: Day.today).protein)
            let done = grams >= goal
            let left = max(0, Int((goal - grams).rounded()))
            return HabitCardState(
                kind: kind,
                primaryValue: "\(Int(grams.rounded()))",
                targetSuffix: "/\(Int(goal.rounded()))g",
                statusText: done
                    ? (AppLang.isChinese ? "已达标" : "Done")
                    : (AppLang.isChinese ? "还差 \(left)g" : "\(left)g left"),
                progress: min(1, grams / goal),
                completed: done,
                sparkValues: []
            )

        case .vo2Max:
            let vo2 = healthSnapshot.vo2Max ?? 0
            let done = vo2 >= 40
            return HabitCardState(
                kind: kind,
                primaryValue: vo2 > 0 ? String(format: "%.1f", vo2) : "—",
                targetSuffix: "",
                statusText: vo2 == 0
                    ? (AppLang.isChinese ? "无数据" : "No data")
                    : (done ? (AppLang.isChinese ? "良好" : "Good") : (AppLang.isChinese ? "一般" : "Fair")),
                progress: min(1, vo2 / 50.0),
                completed: done,
                sparkValues: healthSnapshot.recentVO2
            )

        case .bedtime:
            let start = health.lastNight?.start
            let late = Health.isLateBedtime(actualStart: start, plannedBedMin: health.sleepBedMin)
            let done = start != nil && !late
            let text = start.map { Health.formatMinutesOfDay(Health.minutesOfDay(from: $0)) } ?? "—"
            return HabitCardState(
                kind: kind,
                primaryValue: text,
                targetSuffix: "",
                statusText: start == nil
                    ? (AppLang.isChinese ? "无数据" : "No data")
                    : (done ? (AppLang.isChinese ? "规律" : "Regular") : (AppLang.isChinese ? "偏晚" : "Late")),
                progress: done ? 1 : 0.5,
                completed: done,
                sparkValues: [0.6, 0.75, 0.65, 0.8, 0.7, 0.85, done ? 0.9 : 0.45]
            )
        }
    }

    private func demoState(for kind: HabitKind) -> HabitCardState {
        let waterML = todayWaterML()
        let waterDone = waterML >= Self.waterGoalML
        switch kind {
        case .steps:
            return HabitCardState(kind: kind, primaryValue: "6,240", targetSuffix: "/8k", statusText: AppLang.isChinese ? "还差 1,760" : "1,760 left", progress: 0.78, completed: false, sparkValues: [0.2, 0.35, 0.55, 0.42, 0.75, 0.92, 0.65, 0.82])
        case .sleep:
            return HabitCardState(kind: kind, primaryValue: "7:33", targetSuffix: AppLang.isChinese ? "小时" : "h", statusText: AppLang.isChinese ? "正常" : "Good", progress: 0.94, completed: true, sparkValues: [0.5, 0.9, 0.8, 0.95])
        case .water:
            let cupsLeft = max(1, Int(ceil((Self.waterGoalML - waterML) / 250.0)))
            return HabitCardState(kind: kind, primaryValue: "\(Int(waterML.rounded()))", targetSuffix: "/2000ml", statusText: waterDone ? (AppLang.isChinese ? "已达标" : "Done") : (AppLang.isChinese ? "还差 \(cupsLeft) 杯" : "\(cupsLeft) cups"), progress: min(1, waterML / Self.waterGoalML), completed: waterDone, sparkValues: [])
        case .activeEnergy:
            return HabitCardState(kind: kind, primaryValue: "420", targetSuffix: AppLang.isChinese ? "/600千卡" : "/600kcal", statusText: AppLang.isChinese ? "差一点" : "Almost", progress: 0.70, completed: false, sparkValues: [0.4, 0.55, 0.72, 0.68, 0.88, 0.78, 0.70])
        case .exerciseMin:
            return HabitCardState(kind: kind, primaryValue: "64", targetSuffix: AppLang.isChinese ? "/60分钟" : "/60m", statusText: AppLang.isChinese ? "已达标" : "Done", progress: 1.0, completed: true, sparkValues: [0.25, 0.25, 0.65, 0.65, 0.92, 1.0])
        case .restingHR:
            return HabitCardState(kind: kind, primaryValue: "58", targetSuffix: "bpm", statusText: AppLang.isChinese ? "下降中" : "Falling", progress: 1.0, completed: true, sparkValues: [63, 62, 61, 60, 59, 58])
        case .protein:
            return HabitCardState(kind: kind, primaryValue: "96", targetSuffix: "/140g", statusText: AppLang.isChinese ? "还差 44g" : "44g left", progress: 96.0 / 140.0, completed: false, sparkValues: [])
        case .vo2Max:
            return HabitCardState(kind: kind, primaryValue: "42.1", targetSuffix: "", statusText: AppLang.isChinese ? "良好" : "Good", progress: 0.86, completed: true, sparkValues: [0.4, 0.55, 0.72, 0.82, 0.9])
        case .bedtime:
            return HabitCardState(kind: kind, primaryValue: "23:40", targetSuffix: "", statusText: AppLang.isChinese ? "规律" : "Regular", progress: 0.95, completed: true, sparkValues: [0.6, 0.7, 0.85, 0.65, 0.8, 0.75, 0.9])
        }
    }

    private func persistWater() {
        if let data = try? JSONEncoder().encode(localWaterByDay) {
            defaults.set(data, forKey: Self.waterByDayKey)
        }
    }
}

// MARK: - 首页「习惯追踪」三列小卡区域

struct HabitTrackerSection: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var health = Health.shared
    @ObservedObject private var habits = HabitStore.shared
    @Environment(\.colorScheme) private var scheme

    @State private var showEditor = false
    @State private var showWaterMenu = false
    @State private var showCustomWaterAlert = false
    @State private var customWaterText = ""

    var body: some View {
        let kinds = habits.visibleKinds(health: health)
        let states = kinds.map { habits.cardState(for: $0, store: store, health: health) }
        let doneCount = states.filter(\.completed).count
        let totalCount = states.count
        let allDone = totalCount > 0 && doneCount == totalCount

        HomeChipGroup(
            title: AppLang.isChinese ? "习惯追踪" : "Habits",
            actionTitle: String(localized: "Edit"),
            action: { showEditor = true },
            actionIdentifier: "habitTrackerEditAction"
        ) {
            if totalCount > 0 {
                HStack(spacing: 8) {
                    if allDone {
                        HStack(spacing: 4) {
                            Image(systemName: "medal.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(hex: 0x22C55E))
                            Text(AppLang.isChinese ? "今天全勤" : "All Done")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(hex: 0x22C55E))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(hex: 0x22C55E).opacity(scheme == .dark ? 0.22 : 0.14)))
                    } else {
                        HStack(spacing: 6) {
                            Capsule()
                                .fill(Color.primary.opacity(0.10))
                                .frame(width: 34, height: 5)
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(Color(hex: 0x22C55E))
                                        .frame(width: max(4, 34 * CGFloat(doneCount) / CGFloat(max(1, totalCount))), height: 5)
                                }
                            Text(AppLang.isChinese ? "\(doneCount)/\(totalCount) 完成" : "\(doneCount)/\(totalCount)")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(scheme == .dark ? 0.12 : 0.06)))
                    }
                    Spacer()
                }
            }

            let cols = [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
            ]

            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(states, id: \.kind) { st in
                    HabitMiniCard(
                        state: st,
                        onWaterTap: st.kind == .water ? { showWaterMenu = true } : nil,
                        onWaterLongPress: st.kind == .water ? {
                            let hit = habits.addWater(ml: habits.lastWaterML)
                            if hit { Haptic.success() } else { Haptic.tap() }
                        } : nil
                    )
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            HabitEditorSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showWaterMenu) {
            WaterQuickPickerSheet(
                lastML: habits.lastWaterML,
                onPick: { ml in
                    showWaterMenu = false
                    let hit = habits.addWater(ml: ml)
                    if hit { Haptic.success() } else { Haptic.tap() }
                },
                onCustom: {
                    showWaterMenu = false
                    customWaterText = ""
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        showCustomWaterAlert = true
                    }
                }
            )
            .presentationDetents([.height(WaterQuickPickerSheet.height)])
        }
        .alert(AppLang.isChinese ? "自定义喝水量" : "Custom Water", isPresented: $showCustomWaterAlert) {
            TextField(AppLang.isChinese ? "输入毫升数（如 350）" : "Milliliters (e.g. 350)", text: $customWaterText)
                .keyboardType(.numberPad)
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            Button(AppLang.isChinese ? "记录" : "Log") {
                if let ml = Int(customWaterText.trimmingCharacters(in: .whitespaces)), ml > 0, ml <= 5000 {
                    let hit = habits.addWater(ml: ml)
                    if hit { Haptic.success() } else { Haptic.tap() }
                }
            }
        }
        .task {
            await habits.refresh()
        }
    }
}

private struct HabitMiniCard: View {
    @Environment(\.colorScheme) private var scheme
    let state: HabitCardState
    let onWaterTap: (() -> Void)?
    let onWaterLongPress: (() -> Void)?

    var body: some View {
        let accent = state.kind.accentColor

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: state.kind.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Text(state.kind.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if state.kind == .water, let onWaterTap, let onWaterLongPress {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(accent))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptic.tap()
                            onWaterTap()
                        }
                        .onLongPressGesture(minimumDuration: 0.35) {
                            onWaterLongPress()
                        }
                        .padding(-10)
                        .accessibilityIdentifier("habitWaterPlusButton")
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(state.primaryValue)
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if !state.targetSuffix.isEmpty {
                    Text(state.targetSuffix)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
            }

            Spacer(minLength: 2)

            habitMiniChart(accent: accent)
                .frame(height: 22)

            HStack(spacing: 4) {
                if !state.completed {
                    Circle()
                        .fill(accent)
                        .frame(width: 5, height: 5)
                }
                Text(state.statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(state.completed ? accent : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                if state.completed {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(accent))
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .homeChipSurface(tint: accent)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: state.completed)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: state.progress)
    }

    @ViewBuilder
    private func habitMiniChart(accent: Color) -> some View {
        switch state.kind {
        case .water, .protein:
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: 6)
                    Capsule()
                        .fill(accent)
                        .frame(width: max(6, g.size.width * CGFloat(state.progress)), height: 6)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
        case .sleep:
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { i in
                    let active = Double(i + 1) / 4.0 <= state.progress + 0.1
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(active ? accent.opacity(i == 1 ? 1.0 : 0.72) : accent.opacity(0.22))
                        .frame(height: 8)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        case .restingHR, .exerciseMin:
            MiniSparkline(values: state.sparkValues.isEmpty ? [0.4, 0.6, 0.8] : state.sparkValues, color: accent)
                .frame(maxWidth: .infinity, alignment: .leading)
        default:
            let vals = state.sparkValues.isEmpty ? [0.3, 0.5, 0.7, 0.6, 0.8] : state.sparkValues
            let maxV = max(vals.max() ?? 1, 0.01)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(vals.enumerated()), id: \.offset) { idx, v in
                    let isLast = idx == vals.count - 1
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(isLast ? accent : accent.opacity(0.38))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(4, 20 * CGFloat(v / maxV)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

// MARK: - 喝水容量快捷菜单（照 habit-water.png）

struct WaterQuickPickerSheet: View {
    let lastML: Int
    let onPick: (Int) -> Void
    let onCustom: () -> Void
    @ObservedObject private var habits = HabitStore.shared
    /// 打开时喝了多少；关掉弹窗那一下外面已经记进去了，不能再加一遍
    @State private var base: Double? = nil
    @State private var adding = 0

    static let height: CGFloat = 410
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let zh = AppLang.isChinese
        let goal = HabitStore.waterGoalML
        let ml = (base ?? habits.todayWaterML()) + Double(adding)
        let left = Int((goal - ml).rounded())
        VStack(spacing: 20) {
            HStack(spacing: 24) {
                WaterDropGauge(level: ml / goal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: zh ? "喝水" : "Water")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(HomeChipColor.water)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: Health.formatIntWithCommas(Int(ml.rounded())))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(verbatim: "/ \(Int(goal)) ml")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    Text(verbatim: left > 0
                        ? (zh ? "还差 \(Int((Double(left) / 250).rounded(.up))) 杯" : "\(Int((Double(left) / 250).rounded(.up))) cups to go")
                        : (zh ? "今天喝够了" : "Goal met"))
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(WaterPreset.defaults) { p in
                    option(p.title, p.ml == lastML ? (zh ? "\(p.subtitle)，上次选的" : "\(p.subtitle), last used") : p.subtitle, symbol: "plus") { pick(p.ml) }
                }
                option(zh ? "自定义" : "Custom", zh ? "输入毫升数" : "Enter milliliters", symbol: "pencil", action: onCustom)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 32)
        .frame(maxWidth: 720, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(PageBackground(showGlow: false))
        .onAppear { base = habits.todayWaterML() }
        .presentationDragIndicator(.visible)
    }

    /// 先看到水位涨上去，再关掉弹窗记下来
    private func pick(_ ml: Int) {
        guard adding == 0 else { return }
        guard !Motion.reduce, !DemoMode.active else {
            onPick(ml)
            return
        }
        Haptic.tap()
        withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { adding = ml }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { onPick(ml) }
    }

    private func option(_ title: String, _ note: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title).font(.system(size: 20, weight: .bold)).foregroundStyle(Color.primary)
                    Text(verbatim: note).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                WaterOptionBadge(symbol: symbol)
            }
            .padding(16)
            .frame(height: 92)
            .solidCardSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }
}

private struct WaterOptionBadge: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(HomeChipColor.water)
            .frame(width: 36, height: 36)
            .background(Circle().fill(HomeChipColor.water.opacity(scheme == .dark ? 0.22 : 0.14)))
    }
}

/// 水滴形的水位
private struct WaterDropGauge: View {
    @Environment(\.colorScheme) private var scheme
    let level: Double

    var body: some View {
        let v = min(1, max(0, level))
        WaterDropShape()
            .fill(HomeChipColor.water.opacity(scheme == .dark ? 0.24 : 0.17))
            .overlay(alignment: .bottom) {
                Rectangle().fill(HomeChipColor.water).frame(height: 126 * v)
            }
            .clipShape(WaterDropShape())
            .frame(width: 104, height: 126)
            .accessibilityHidden(true)
    }
}

private struct WaterDropShape: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var d = Path()
        d.move(to: p(0.5, 0))
        d.addCurve(to: p(0.97, 0.65), control1: p(0.72, 0.24), control2: p(0.97, 0.44))
        d.addCurve(to: p(0.5, 1), control1: p(0.97, 0.85), control2: p(0.76, 1))
        d.addCurve(to: p(0.03, 0.65), control1: p(0.24, 1), control2: p(0.03, 0.85))
        d.addCurve(to: p(0.5, 0), control1: p(0.03, 0.44), control2: p(0.28, 0.24))
        d.closeSubpath()
        return d
    }
}

// MARK: - 习惯编辑页（开关 + 拖动排序）

struct HabitEditorSheet: View {
    @ObservedObject private var habits = HabitStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(habits.order) { kind in
                        HStack(spacing: 12) {
                            Image(systemName: kind.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(kind.accentColor)
                                .frame(width: 28)
                            Text(kind.title)
                                .font(.system(size: 16, weight: .medium))
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { !habits.hidden.contains(kind) },
                                set: { habits.setVisible(kind, visible: $0) }
                            ))
                            .labelsHidden()
                        }
                    }
                    .onMove { habits.move(from: $0, to: $1) }
                } footer: {
                    Text(AppLang.isChinese ? "拖动右侧手柄可调整顺序；未佩戴手表测不到的项目会自动隐藏。" : "Drag handles to reorder. Metrics that require a watch auto-hide when unavailable.")
                }

                Section {
                    Button(AppLang.isChinese ? "恢复默认顺序" : "Reset Order") {
                        habits.resetLayout()
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(AppLang.isChinese ? "编辑习惯追踪" : "Edit Habits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "完成" : "Done") { dismiss() }.bold()
                }
            }
        }
        .toggleStyle(GreenSwitch())
    }
}
