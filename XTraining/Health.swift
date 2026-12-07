import SwiftUI
import HealthKit

// 每天的运动（从 Apple 健康读）
struct DayAct {
    var minutes = 0.0
    var kcal = 0.0
    var steps = 0.0
    var count = 0
    var types: [String] = []
}

@MainActor
final class Health: ObservableObject {
    static let shared = Health()
    let hk = HKHealthStore()
    @Published var connected = UserDefaults.standard.bool(forKey: "xt.health")
    @Published var days: [String: DayAct] = [:]
    @Published var loading = false
    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.stepCount),
            HKQuantityType(.heartRate),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.timeInDaylight),
            HKQuantityType(.dietaryWater),
            HKCategoryType(.sleepAnalysis),
        ]
    }

    func connect() async -> Bool {
        guard available else { return false }
        let read = readTypes
        // 在 iPhone 上开始训练读耳机心率时，练完要把这次训练存进 Apple 健康
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        do {
            try await hk.requestAuthorization(toShare: share, read: read)
            connected = true
            UserDefaults.standard.set(true, forKey: "xt.health")
            UserDefaults.standard.set(true, forKey: "xt.health2")
            return true
        } catch { return false }
    }

    // 心率需要的权限：没问过就问一次（已经问过不会再弹）
    func ensureHeart() async -> Bool {
        guard available else { return false }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        let read = readTypes
        if let st = try? await hk.statusForAuthorizationRequest(toShare: share, read: read), st == .unnecessary {
            if !connected { connected = true; UserDefaults.standard.set(true, forKey: "xt.health") }
            return true
        }
        return await connect()
    }

    func load(month: Date) async {
        guard connected, available else { days = [:]; return }
        loading = true
        defer { loading = false }
        days = await fetch(month: month)
    }

    // 读某个月的数据，不改动页面上正在显示的月份（月份对比用）
    func fetch(month: Date) async -> [String: DayAct] {
        guard connected, available else { return [:] }
        let cal = Calendar.current
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let end = cal.date(byAdding: .month, value: 1, to: start) else { return [:] }
        var out: [String: DayAct] = [:]
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)
        let wq = HKSampleQueryDescriptor(predicates: [.workout(pred)], sortDescriptors: [SortDescriptor(\.startDate)])
        if let ws = try? await wq.result(for: hk) {
            for w in ws {
                let k = Day.str(w.startDate)
                var a = out[k] ?? DayAct()
                a.minutes += w.duration / 60
                a.kcal += w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
                a.types.append(Health.name(w.workoutActivityType))
                a.count += 1
                out[k] = a
            }
        }
        let sq = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: pred),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        if let coll = try? await sq.result(for: hk) {
            coll.enumerateStatistics(from: start, to: end) { s, _ in
                let n = s.sumQuantity()?.doubleValue(for: .count()) ?? 0
                if n > 0 { out[Day.str(s.startDate), default: DayAct()].steps = n }
            }
        }
        return out
    }

    // 某段时间里 Apple 健康的心率（手表、耳机、手环 App 写进去的都算）
    func heart(_ a: Date, _ b: Date) async -> [HRPoint] {
        guard connected, available else { return [] }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: a, end: b))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        let unit = HKUnit.count().unitDivided(by: .minute())
        let ss = (try? await q.result(for: hk)) ?? []
        return ss.map { HRPoint(t: $0.startDate.timeIntervalSince1970, v: Int($0.quantity.doubleValue(for: unit).rounded())) }
    }

    // 最近的心率是哪些设备测的：手表 / 耳机 / 手环
    func heartSources() async -> Set<String> {
        guard connected, available else { return [] }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-30 * 86400), end: nil))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 400)
        var out: Set<String> = []
        for s in (try? await q.result(for: hk)) ?? [] {
            let dev = (s.device?.name ?? "") + " " + (s.device?.model ?? "")
            if dev.contains("AirPods") || dev.contains("Beats") { out.insert("earbuds") }
            else if s.sourceRevision.productType?.contains("Watch") == true || dev.contains("Watch") { out.insert("watch") }
            else if s.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple") == false { out.insert("band") }
        }
        return out
    }

    // 每天的静息心率
    func resting(days: Int) async -> [(String, Double)] {
        guard connected, available else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date().addingTimeInterval(-Double(days) * 86400))
        let sq = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.restingHeartRate), predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .discreteAverage, anchorDate: start, intervalComponents: DateComponents(day: 1))
        var out: [(String, Double)] = []
        if let coll = try? await sq.result(for: hk) {
            coll.enumerateStatistics(from: start, to: Date()) { s, _ in
                if let v = s.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) { out.append((Day.str(s.startDate), v)) }
            }
        }
        return out
    }

    // 某段时间里 Apple 健康记的运动（起止时间）
    func workoutSpans(_ a: Date, _ b: Date) async -> [(Date, Date, String)] {
        guard connected, available else { return [] }
        let wq = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: a, end: b))], sortDescriptors: [SortDescriptor(\.startDate)])
        return ((try? await wq.result(for: hk)) ?? []).map { ($0.startDate, $0.endDate, Health.name($0.workoutActivityType)) }
    }

    // 近 7 天日照时间、饮水量、睡眠时长快照（PR 3 体检解读与 8 周改善计划本地使用，不上传）
    func fetchHealthLabSnapshot() async -> HealthKitSnapshot {
        if DemoMode.active && FeatureFlags.healthLab {
            return HealthKitSnapshot(avgDaylightMinutes7d: 12, avgWaterML7d: 1450, avgSleepHours7d: 6.8)
        }
        guard connected, available else { return HealthKitSnapshot() }
        let cal = Calendar.current
        let end = Day.nowDate
        let start = cal.startOfDay(for: end.addingTimeInterval(-7 * 86400))
        let pred = HKQuery.predicateForSamples(withStart: start, end: end)

        var snap = HealthKitSnapshot()

        // 1. 日照时间（分钟/天）
        let sunQ = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.timeInDaylight), predicate: pred),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        if let coll = try? await sunQ.result(for: hk) {
            var vals: [Double] = []
            coll.enumerateStatistics(from: start, to: end) { s, _ in
                if let m = s.sumQuantity()?.doubleValue(for: .minute()), m > 0 { vals.append(m) }
            }
            if !vals.isEmpty {
                snap.avgDaylightMinutes7d = vals.reduce(0, +) / 7.0
            }
        }

        // 2. 饮水量（mL/天）
        let waterQ = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.dietaryWater), predicate: pred),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        if let coll = try? await waterQ.result(for: hk) {
            var vals: [Double] = []
            coll.enumerateStatistics(from: start, to: end) { s, _ in
                if let ml = s.sumQuantity()?.doubleValue(for: .literUnit(with: .milli)), ml > 0 { vals.append(ml) }
            }
            if !vals.isEmpty {
                snap.avgWaterML7d = vals.reduce(0, +) / Double(vals.count)
            }
        }

        // 3. 睡眠时长（小时/天）
        let sleepQ = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: pred)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        if let samples = try? await sleepQ.result(for: hk), !samples.isEmpty {
            let asleepSet = HKCategoryValueSleepAnalysis.allAsleepValues
            var sec = 0.0
            for s in samples {
                if let val = HKCategoryValueSleepAnalysis(rawValue: s.value), asleepSet.contains(val) {
                    sec += max(0, s.endDate.timeIntervalSince(s.startDate))
                }
            }
            if sec > 0 {
                snap.avgSleepHours7d = (sec / 3600.0) / 7.0
            }
        }

        return snap
    }

    static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .traditionalStrengthTraining, .functionalStrengthTraining: return String(localized: "Strength")
        case .mixedCardio: return String(localized: "Mixed Cardio")
        case .highIntensityIntervalTraining: return "HIIT"
        case .walking: return String(localized: "Walk")
        case .running: return String(localized: "Run")
        case .cycling: return String(localized: "Cycling")
        case .yoga: return String(localized: "Yoga")
        case .swimming: return String(localized: "Swim")
        case .elliptical: return String(localized: "Elliptical")
        case .rowing: return String(localized: "Rowing")
        case .stairClimbing, .stairs: return String(localized: "Stairs")
        case .coreTraining: return String(localized: "Core")
        case .flexibility: return String(localized: "Stretch")
        case .hiking: return String(localized: "Hike")
        case .jumpRope: return String(localized: "Jump Rope")
        case .dance, .socialDance, .cardioDance: return String(localized: "Dance")
        case .basketball: return String(localized: "Basketball")
        case .badminton: return String(localized: "Badminton")
        default: return String(localized: "Activity")
        }
    }
}

// 「我」页面的运动记录：本月统计 + 日历
struct ActivityCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var health = Health.shared
    @State private var month = Date()
    @State private var denied = false
    @State private var picking = false
    @State private var comparing = false

    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; return c }()

    private var monthDays: [String] {
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let range = cal.range(of: .day, in: .month, for: start) else { return [] }
        return range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: start).map { Day.str($0) } }
    }
    private var lead: Int {
        guard let first = monthDays.first else { return 0 }
        return (cal.component(.weekday, from: Day.date(first)) + 5) % 7
    }

    var body: some View {
        let days = monthDays
        // 先按日期分好组：以前每个日历格子都把全部训练筛一遍，记录多了「我」页滑动会掉帧
        let byDay = Dictionary(grouping: store.workouts, by: \.date)
        let stats = summary(days, byDay)
        VStack(spacing: 14) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)) }
                Spacer()
                Button { picking = true } label: {
                    HStack(spacing: 4) {
                        Label(title, systemImage: "calendar").font(.system(size: 17, weight: .semibold))
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)) }
                    .disabled(Day.str(month).prefix(7) >= Day.today.prefix(7))
            }
            .buttonStyle(.plain)
            HStack {
                big("\(stats.days)", String(localized: "d"), String(localized: "Active Days"))
                big("\(stats.count)", AppLang.isChinese ? "次" : "", String(localized: "Workouts"))
                big("\(Int(stats.minutes))", String(localized: "min"), String(localized: "Duration"))
                if stats.kcal > 0 {
                    big("\(Int(stats.kcal))", String(localized: "kcal"), String(localized: "Calories Burned"))
                }
            }
            if !health.connected {
                AccentCapsuleButton(title: String(localized: "Connect Apple Health"), systemImage: "heart.fill", height: 44) {
                    Task { denied = !(await health.connect()); await health.load(month: month) }
                }
                Text(denied
                     ? String(localized: "Couldn't connect. Enable permissions in Settings → Health → Data Access & Devices → X Training.")
                     : String(localized: "Connect to automatically import workouts, calories, steps, and heart rate from Apple Health. Without it, only strength logs from this app are shown."))
                    .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            // 日历
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(weekdayHeaders, id: \.self) {
                        Text($0).font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                    ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 1) }
                    ForEach(days, id: \.self) { d in dayCell(d, byDay) }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.04)))
            GlassCapsuleButton(height: 40) { comparing = true } label: {
                Label("Month Comparison", systemImage: "arrow.left.arrow.right")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $picking) {
            MonthPicker(month: String(Day.str(month).prefix(7))) { m in
                withAnimation(.snappy) { month = Day.date(m + "-01") }
            }
            .presentationDetents([.height(320)])
        }
        .sheet(isPresented: $comparing) { MonthCompare(a: String(Day.str(month).prefix(7))) }
        .task(id: Day.str(month).prefix(7) + (health.connected ? "1" : "0")) { await health.load(month: month) }
    }

    private var weekdayHeaders: [String] {
        let syms = Calendar.current.shortWeekdaySymbols
        guard syms.count == 7 else { return syms }
        return Array(syms[1...]) + [syms[0]]
    }

    private var title: String {
        String(localized: "\(month.formatted(.dateTime.year().month(.abbreviated))) Activity")
    }
    private func shift(_ n: Int) {
        if let m = cal.date(byAdding: .month, value: n, to: month) { withAnimation(.snappy) { month = m } }
    }
    private func big(_ v: String, _ unit: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(v).font(.system(size: 26, weight: .semibold)).monospacedDigit().foregroundStyle(.primary)
                    .contentTransition(.numericText()).animation(.snappy, value: v)
                if !unit.isEmpty {
                    Text(unit).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func summary(_ days: [String], _ byDay: [String: [Workout]]) -> (days: Int, count: Int, minutes: Double, kcal: Double) {
        var d = 0, c = 0, m = 0.0, k = 0.0
        for day in days {
            let h = health.days[day]
            let app = byDay[day] ?? []
            let hc = h?.count ?? 0
            if hc > 0 || !app.isEmpty { d += 1 }
            c += hc > 0 ? hc : app.count
            m += h?.minutes ?? 0
            k += h?.kcal ?? 0
        }
        return (d, c, m, k)
    }

    @ViewBuilder private func dayCell(_ d: String, _ byDay: [String: [Workout]]) -> some View {
        let h = health.days[d]
        let app = byDay[d] ?? []
        let active = (h?.count ?? 0) > 0 || !app.isEmpty
        let isToday = d == Day.today
        VStack(spacing: 4) {
            Text("\(Int(d.suffix(2)) ?? 0)")
                .font(.system(size: 13, weight: (isToday || active) ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isToday ? Theme.accent : (active ? Color.primary : Color.secondary))
            Circle()
                .fill(active ? Theme.accent : Color.clear)
                .frame(width: 5, height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .center)
    }
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}
