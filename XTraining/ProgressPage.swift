import SwiftUI
import Charts
import HealthKit

// 进步页：按部位左右滑动看
// 进步页上哪张图的长按弹框开着（同一时间只开一个，点空白处收起）
final class ChartPopup: ObservableObject {
    static let shared = ChartPopup()
    @Published var owner: String? = nil
}

struct ProgressPage: View {
    /// 从大队长里弹出来看时不显示头像大标题，用系统标题
    var embedded = false
    @EnvironmentObject var store: Store
    @ObservedObject private var popup = ChartPopup.shared
    @ObservedObject private var health = Health.shared
    @State private var part = "胸"
    @State private var selectedPetalPart: String? = nil
    @State private var showBodyAge = false
    @State private var editingWorkout: Workout? = nil
    @State private var showCalendar = false
    @State private var showRecords = false
    @State private var showStreak = false
    @State private var showCompare = false
    @State private var trendRHR: [Double] = []
    @State private var trendHRV: [Double] = []
    @State private var trendSpO2: [Double] = []
    @State private var latestVO2: Double? = nil
    @State private var trendsLoadedAt: Date? = nil
    /// 花瓣统计要遍历全部训练算 e1RM：放在 PetalCache 里后台算（开屏后就预热），body 里绝不现算
    @ObservedObject private var petalCache = PetalCache.shared

    var body: some View {
        NavigationStack {
            if FeatureFlags.progressRedesign {
                redesignedBody
            } else {
                legacyBody
            }
        }
    }

    private var redesignedBody: some View {
        let report = computeBodyAgeReport()
        let trends = buildHealthTrends()
        let petalKey = PetalCache.key(rev: store.rev)
        let petalLoading = !DemoMode.active && petalCache.summary == nil
        let petalSummary: MonthlyPetalSummary = DemoMode.active
            ? PetalProgressCalculator.demoSummary()
            : (petalCache.summary ?? PetalProgressCalculator.placeholder)
        let monthTitle = Self.formattedMonthTitle(Day.today)

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !embedded {
                    PageHeader(kicker: monthTitle, title: AppLang.isChinese ? "进步" : "Progress")
                }
                if !petalLoading {
                    ProgressHeadline(summary: petalSummary)
                }

                MonthlyPetalCard(
                    summary: petalSummary,
                    monthLabel: monthTitle,
                    onSelectPart: { p in selectedPetalPart = p },
                    isLoading: petalLoading,
                    plain: true
                )

                MonthlyWorkoutsSection(onCalendar: { showCalendar = true }) { w in
                    editingWorkout = w
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    Button { Haptic.tap(); showRecords = true } label: { PRTile() }.buttonStyle(PressScale())
                    Button { Haptic.tap(); selectedPetalPart = Parts.strength.first } label: { VolumeTile() }.buttonStyle(PressScale())
                }
                .environment(\.chipOnPage, true)

                MeGroup {
                    MeButton(AppLang.isChinese ? "坚持了多久" : "Streak", "flame") { showStreak = true }.buttonStyle(.plain)
                    MeDivider(inset: 52)
                    MeButton(String(localized: "Phase Comparison"), "scope") { showCompare = true }.buttonStyle(.plain)
                }

                HealthTrendsRow(
                    bodyAgeReport: report,
                    trends: trends,
                    onTapBodyAge: { showBodyAge = true }
                )

                MuscleMapCard()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(PageBackground())
        .navigationTitle("Progress")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(embedded ? .automatic : .hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showCalendar) { TrainingCalendarPage() }
        .navigationDestination(isPresented: $showRecords) { PRListView() }
        .navigationDestination(isPresented: $showStreak) { StreakDetailView() }
        .navigationDestination(isPresented: $showCompare) { AnchorView() }
        .onAppear {
            if DemoMode.screen == "me-calendar" { showCalendar = true }
        }
        .navigationDestination(isPresented: $showBodyAge) {
            BodyAgeDetailView(report: report)
        }
        .navigationDestination(item: $selectedPetalPart) { p in
            PartProgressDetailView(part: p)
        }
        .sheet(item: $editingWorkout) { w in
            WorkoutEditor(workout: w)
        }
        .task {
            await loadHealthTrendsIfNeeded()
        }
        .task(id: petalKey) {
            guard !DemoMode.active else { return }
            await petalCache.refresh(workouts: store.workouts, rev: store.rev)
        }
        .trackPerfPage("进步")
    }

    private var legacyBody: some View {
        VStack(spacing: 0) {
            PartSegmentPicker(selection: $part)
                .padding(.horizontal, 16).padding(.bottom, 8)
            TabView(selection: $part) {
                ForEach(Parts.strength, id: \.self) { p in
                    Group {
                        if p == part {
                            PartProgress(part: p)
                        } else {
                            Color.clear
                        }
                    }
                    .tag(p)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .overlay {
                if popup.owner != nil {
                    Color.black.opacity(0.001).contentShape(Rectangle())
                        .onTapGesture { popup.owner = nil }
                        .gesture(DragGesture(minimumDistance: 8).onEnded { _ in popup.owner = nil })
                }
            }
        }
        .background(PageBackground())
        .navigationTitle("Progress")
        .trackPerfPage("进步")
    }

    private static func formattedMonthTitle(_ dayStr: String) -> String {
        let parts = dayStr.split(separator: "-")
        guard parts.count >= 2, let y = Int(parts[0]), let m = Int(parts[1]) else { return String(dayStr.prefix(7)) }
        if AppLang.isChinese { return "\(y) 年 \(m) 月" }
        let d = Day.date(dayStr)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM yyyy"
        return f.string(from: d)
    }

    private func computeBodyAgeReport() -> BodyAgeReport {
        if DemoMode.active {
            return BodyAgeEngine.demoReport()
        }
        let age = store.labReports.last?.age ?? 32
        let abnormal = store.labReports.last?.abnormalItems ?? []
        let hint = abnormal.first.map { $0.name }
        let proteinGoal = store.dietTarget(on: Day.today).protein
        let proteinGap = max(0, Int((proteinGoal - store.dietToday.protein).rounded()))
        return BodyAgeEngine.compute(
            input: BodyAgeInput(
                chronologicalAge: age,
                vo2Max: latestVO2,
                restingHR: trendRHR.last,
                hrvMS: trendHRV.last,
                sleepMinutes: health.lastNight.map { $0.asleep / 60.0 },
                weeklySets: store.sets7,
                dailySteps: health.todaySteps,
                bodyFatPercent: nil,
                abnormalLabCount: abnormal.count,
                abnormalLabHint: hint,
                proteinGapGrams: proteinGap
            ),
            updatedDay: BodyAgeEngine.mondayKey(for: Date())
        )
    }

    private func buildHealthTrends() -> [HealthTrendItem] {
        if DemoMode.active {
            return [
                HealthTrendItem(id: "rhr", icon: "heart.fill", iconColor: Color(hex: 0xFF375F), value: "58", unit: AppLang.isChinese ? "静息 bpm" : "RHR bpm", values7d: [62, 61, 60, 59, 60, 59, 58], lowThreshold: 58.5, highThreshold: 68, footer: AppLang.isChinese ? "今日" : "Today"),
                HealthTrendItem(id: "hrv", icon: "waveform.path.ecg", iconColor: Color(hex: 0x30D158), value: "36", unit: "HRV ms", values7d: [38, 49, 34, 48, 42, 46, 56], lowThreshold: 38, highThreshold: 52, footer: AppLang.isChinese ? "今日" : "Today"),
                HealthTrendItem(id: "sleep", icon: "moon.fill", iconColor: HomeChipColor.sleep, value: "7:33", unit: AppLang.isChinese ? "睡眠" : "Sleep", values7d: [7.1, 7.6, 7.2, 7.8, 7.4, 7.5, 7.55], lowThreshold: 7.0, highThreshold: 8.5, footer: AppLang.isChinese ? "昨晚" : "Last night"),
                HealthTrendItem(id: "spo2", icon: "lungs.fill", iconColor: Color(hex: 0x38BDF8), value: "98%", unit: AppLang.isChinese ? "血氧" : "SpO₂", values7d: [98, 99, 98, 98, 99, 98, 98], lowThreshold: 95, highThreshold: 100, footer: AppLang.isChinese ? "今日" : "Today"),
                HealthTrendItem(id: "weight", icon: "scalemass.fill", iconColor: TileColor.weight, value: "75.0", unit: AppLang.isChinese ? "体重 kg" : "Weight kg", values7d: [75.4, 75.3, 75.2, 75.2, 75.1, 75.1, 75.0], lowThreshold: 72, highThreshold: 78, footer: AppLang.isChinese ? "今日" : "Today"),
            ]
        }
        var list: [HealthTrendItem] = []
        if !trendRHR.isEmpty {
            list.append(HealthTrendItem(id: "rhr", icon: "heart.fill", iconColor: Color(hex: 0xFF375F), value: "\(Int((trendRHR.last ?? 0).rounded()))", unit: AppLang.isChinese ? "静息 bpm" : "RHR bpm", values7d: trendRHR, lowThreshold: 52, highThreshold: 72, footer: AppLang.isChinese ? "近 7 天" : "7d"))
        }
        if !trendHRV.isEmpty {
            list.append(HealthTrendItem(id: "hrv", icon: "waveform.path.ecg", iconColor: Color(hex: 0x30D158), value: "\(Int((trendHRV.last ?? 0).rounded()))", unit: "HRV ms", values7d: trendHRV, lowThreshold: 35, highThreshold: 65, footer: AppLang.isChinese ? "近 7 天" : "7d"))
        }
        let sleepHrs = health.recentNights.suffix(7).map { $0.asleep / 3600.0 }.filter { $0 > 0 }
        if let night = health.lastNight, night.asleep > 0 {
            let (h, m) = SleepTile.durationParts(night.asleep)
            list.append(HealthTrendItem(id: "sleep", icon: "moon.fill", iconColor: HomeChipColor.sleep, value: String(format: "%d:%02d", h, m), unit: AppLang.isChinese ? "睡眠" : "Sleep", values7d: sleepHrs.isEmpty ? [night.asleep / 3600.0] : sleepHrs, lowThreshold: 7.0, highThreshold: 9.0, footer: AppLang.isChinese ? "昨晚" : "Last night"))
        }
        if !trendSpO2.isEmpty {
            let pcts = trendSpO2.map { $0 <= 1.0 ? $0 * 100.0 : $0 }
            list.append(HealthTrendItem(id: "spo2", icon: "lungs.fill", iconColor: Color(hex: 0x38BDF8), value: "\(Int((pcts.last ?? 98).rounded()))%", unit: AppLang.isChinese ? "血氧" : "SpO₂", values7d: pcts, lowThreshold: 95, highThreshold: 100, footer: AppLang.isChinese ? "近 7 天" : "7d"))
        }
        let wRows = store.weights.sorted { $0.date < $1.date }.suffix(7).map(\.kg)
        if let lastW = wRows.last {
            list.append(HealthTrendItem(id: "weight", icon: "scalemass.fill", iconColor: TileColor.weight, value: WeightTile.formattedKg(lastW), unit: AppLang.isChinese ? "体重 kg" : "Weight kg", values7d: Array(wRows), lowThreshold: lastW - 2.0, highThreshold: lastW + 2.0, footer: AppLang.isChinese ? "最近" : "Latest"))
        }
        return list
    }

    private func loadHealthTrendsIfNeeded() async {
        guard !DemoMode.active, health.connected else { return }
        // 每次切到「进步」都会触发：10 分钟内不重复查 HealthKit、不重复赋值重绘
        if let last = trendsLoadedAt, Date().timeIntervalSince(last) < 600 { return }
        trendsLoadedAt = Date()
        async let rhr = health.fetchQuantitySeries(identifier: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), days: 7)
        async let hrv = health.fetchQuantitySeries(identifier: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), days: 7)
        async let spo2 = health.fetchQuantitySeries(identifier: .oxygenSaturation, unit: .percent(), days: 7)
        async let vo2 = health.fetchQuantitySeries(identifier: .vo2Max, unit: HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute())), days: 30)
        let (r, h, s, v) = await (rhr, hrv, spo2, vo2)
        let nr = r.map(\.1), nh = h.map(\.1), ns = s.map(\.1), nv = v.last?.1
        if trendRHR != nr { trendRHR = nr }
        if trendHRV != nh { trendHRV = nh }
        if trendSpO2 != ns { trendSpO2 = ns }
        if latestVO2 != nv { latestVO2 = nv }
    }
}

/// 花瓣上面的一句结论：哪个部位进步最快，哪个可以多练一点
struct ProgressHeadline: View {
    let summary: MonthlyPetalSummary

    /// 返回（黑字，灰字）；数据不够时只有一句
    static func lines(for summary: MonthlyPetalSummary, isChinese zh: Bool = AppLang.isChinese) -> (String, String?) {
        let trained = summary.parts.filter { $0.status != .untrained }
        let measured = trained.filter { if case .measured = $0.status { return true } else { return false } }
        guard let best = measured.max(by: { $0.status.fraction < $1.status.fraction }), best.status.fraction > 0 else {
            return (trained.isEmpty
                ? (zh ? "这个月还没练，先练一次。" : "No workouts yet this month.")
                : (zh ? "这个月刚开始，再练几次就能看出进步。" : "Early days. A few more workouts will show progress."), nil)
        }
        func name(_ p: String) -> String { zh ? p : Parts.englishName(p) }
        let first = zh ? "这个月\(name(best.part))进步最快，" : "\(name(best.part)) is improving fastest."
        // 没练的部位最该练；都练了就挑进步最少的
        let rest = summary.parts.filter { $0.part != best.part }
        guard let weak = rest.first(where: { $0.status == .untrained && $0.part != "腹肌" })
            ?? measured.filter({ $0.part != best.part }).min(by: { $0.status.fraction < $1.status.fraction }),
              weak.status.fraction < best.status.fraction else {
            return (zh ? "这个月\(name(best.part))进步最快。" : first, nil)
        }
        return (first, zh ? "\(name(weak.part))可以多练一点。" : "Give \(name(weak.part)) a bit more work.")
    }

    var body: some View {
        let l = Self.lines(for: summary)
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: l.0)
            if let second = l.1 { Text(verbatim: second).foregroundStyle(.secondary) }
        }
        .font(.system(size: 26, weight: .bold))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progressHeadline")
    }
}

/// 进步 → 日历：每月训练日历、最近强度、按部位翻的训练记录
struct TrainingCalendarPage: View {
    @EnvironmentObject var store: Store
    @State private var viewing: Workout? = nil

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                MeGroup { ActivityCard() }
                if !store.workouts.isEmpty { MeRecentIntensityGroup() }
                HomeLog { w in viewing = w }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(PageBackground())
        .navigationTitle(Text(verbatim: AppLang.isChinese ? "训练日历" : "Calendar"))
        .navigationBarTitleDisplayMode(.inline)
        .fullSwipeBack()
        .sheet(item: $viewing) { w in WorkoutEditor(workout: w) }
        .trackPerfPage("训练日历")
    }
}

/// 点击花瓣后进入该部位二级页（保留原有的按动作对比与渐进超负荷）
struct PartProgressDetailView: View {
    let part: String
    @State private var showCoach = false

    var body: some View {
        PartProgress(part: part)
            .background(PageBackground())
            .navigationTitle(DataVocab.part(part))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if FeatureFlags.coachChat {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button {
                                Haptic.tap()
                                showCoach = true
                            } label: {
                                Label(
                                    AppLang.isChinese ? "问大队长" : String(localized: "Ask Coach"),
                                    systemImage: "sparkles"
                                )
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .sheet(isPresented: $showCoach) {
                let pName = DataVocab.part(part)
                CoachView(
                    initialPrompt: AppLang.isChinese ? "帮我看看\(pName)最近的进步情况" : "Review my recent \(pName) progress",
                    viewingContext: AppLang.isChinese ? "\(pName)进步页" : "\(pName) Progress"
                )
            }
            .fullSwipeBack()
            .trackPerfPage("部位进度")
    }
}

struct PartProgress: View {
    @EnvironmentObject var store: Store
    let part: String
    @State private var picked: String? = nil
    @State private var showAll = false
    @State private var editing: Workout? = nil

    private var sessions: [Workout] { store.workouts.filter { $0.parts.contains(part) }.sorted { $0.date < $1.date } }
    private var month: String { String(Day.today.prefix(7)) }

    var body: some View {
        let ss = sessions          // 只排一次序，下面几块都用它（以前每块各算一遍，滑动卡）
        let nm = names(ss)
        return ScrollView {
            LazyVStack(spacing: 14) {
                if ss.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: 32, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("No \(Parts.display(part)) workouts yet").font(.headline)
                        Text("Log a few workouts to see your progress analysis here").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 50).card()
                    MuscleMapCard()
                } else {
                    ProgressSections(part: part, ss: ss, names: nm, sets: SetsChart(part: part, rows: setRows(ss)))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .sheet(item: $editing) { w in WorkoutEditor(workout: w) }
    }

    // 每次训练的日期框，左右滑，点开看那次练了什么
    @ViewBuilder private func sessionStrip(_ list: [Workout]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(list) { w in
                            let on = picked == w.id
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { picked = on ? nil : w.id }
                                Haptic.tap()
                            } label: {
                                VStack(spacing: 3) {
                                    Text(slashDate(w.date)).font(.headline).monospacedDigit()
                                    Text(weekdayCN(w.date)).font(.system(size: 12)).opacity(0.7)
                                }
                                .foregroundStyle(on ? Color.white : (w.date == Day.today ? Parts.color(part) : Color.primary))
                                .frame(minWidth: 60, minHeight: 56).padding(.horizontal, 4)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(on ? AnyShapeStyle(Parts.color(part).gradient) : AnyShapeStyle(.regularMaterial)))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                                .scaleEffect(on ? 1.06 : 1)
                            }
                            .buttonStyle(.plain)
                            .id(w.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onAppear { if let last = list.last { proxy.scrollTo(last.id, anchor: .trailing) } }
            }
            if let id = picked, let w = list.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(Day.label(w.date)) · \(Day.ago(w.date))").font(.headline)
                        Spacer()
                        Button("Edit") { editing = w }.font(.subheadline)
                    }
                    ForEach(w.exercises(of: part)) { x in
                        HStack(alignment: .firstTextBaseline) {
                            Text(x.displayName).font(.subheadline)
                            Spacer()
                            SetsInkLine(x: x, text: setsText(x)).font(.caption.bold()).foregroundStyle(Parts.color(part)).lineLimit(1)
                        }
                    }
                    let others = w.exercises.filter { (Parts.of($0.name) ?? w.parts.first ?? "") != part }
                    if !others.isEmpty {
                        let sep = AppLang.isChinese ? "、" : ", "
                        Text("Also trained: \(others.map(\.displayName).joined(separator: sep))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .card()
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
    }

    // 这个部位练过的所有动作
    private func names(_ ss: [Workout]) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for w in ss.reversed() { for x in w.exercises(of: part) where seen.insert(x.name).inserted { out.append(x.name) } }
        return out
    }
    private var charts: [String] {
        if let c = store.liftCharts[part], !c.isEmpty { return c }
        let def = part == "肩" ? "飞鸟" : part == "腿" ? "深蹲" : "__first"
        return [def]
    }

    private func tiles(_ ss: [Workout]) -> some View {
        let m = ss.filter { $0.date.hasPrefix(month) }
        let sets = m.reduce(0) { $0 + $1.exercises(of: part).reduce(0) { $0 + $1.sets.count } }
        let last = ss.last.map { Day.ago($0.date) } ?? "—"
        return HStack {
            StatTile(value: "\(m.count)", label: String(localized: "Monthly Sessions"))
            StatTile(value: "\(sets)", label: String(localized: "Monthly Sets"))
            StatTile(value: last, label: String(localized: "Last"))
        }
        .card()
    }

    // 每月平均每次练几组（固定最近 8 个月，没练的是 0）
    private func setRows(_ ss: [Workout]) -> [Pt] {
        var byMonth: [String: (Int, Int)] = [:]
        for w in ss {
            let k = String(w.date.prefix(7))
            let n = w.exercises(of: part).reduce(0) { $0 + $1.sets.count }
            let v = byMonth[k] ?? (0, 0)
            byMonth[k] = (v.0 + n, v.1 + 1)
        }
        let start = Day.date(String(Day.today.prefix(7)) + "-01")
        return (0..<8).reversed().map { back in
            let d = Calendar.current.date(byAdding: .month, value: -back, to: start) ?? start
            let k = String(Day.str(d).prefix(7))
            let v = byMonth[k] ?? (0, 0)
            return Pt(id: k, v: v.1 == 0 ? 0 : Double(v.0) / Double(v.1))
        }
    }

    // 每个动作：第一次 → 最近一次的最佳重量
    private func exerciseList(_ sessions: [Workout], _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Exercise Progress").font(.title3.bold())
            ForEach(showAll ? names : Array(names.prefix(3)), id: \.self) { n in
                let hist = sessions.compactMap { w in w.exercises(of: part).first { $0.name == n }.map { (w.date, $0.best) } }.filter { $0.1 > 0 }
                if let first = hist.first, let last = hist.last {
                    let pct = first.1 > 0 ? (last.1 - first.1) / first.1 * 100 : 0
                    let pr = hist.map { $0.1 }.max() ?? 0
                    let exLb = WU.lb(for: n)
                    let exUnit = WU.symbol(for: n)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(DataVocab.exercise(n)).font(.subheadline.bold())
                            Text("\(hist.count) sessions · Best \(WU.displayText(pr, inLb: exLb))\(exUnit)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(WU.displayText(first.1, inLb: exLb)) → \(WU.displayText(last.1, inLb: exLb))\(exUnit)").font(.caption).monospacedDigit()
                        Text(pct >= 0 ? "+\(Int(pct.rounded()))%" : "\(Int(pct.rounded()))%")
                            .font(.caption.bold())
                            .foregroundStyle(pct > 0 ? Color.green : pct < 0 ? Color.orange : Color.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                    Divider()
                }
            }
            if names.count > 3 {
                Button {
                    withAnimation(.snappy) { showAll.toggle() }
                } label: {
                    HStack {
                        Text(showAll ? String(localized: "Show Less") : String(localized: "View All \(names.count) Exercises"))
                        Spacer()
                        Image(systemName: "chevron.right").rotationEffect(.degrees(showAll ? 90 : 0))
                    }
                    .font(.subheadline)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .card()
    }
}

func weekdayCN(_ d: String) -> String {
    Day.weekday(d)
}
func slashDate(_ d: String) -> String {
    Day.shortDate(d)
}
func monthCN(_ d: String) -> String {
    guard let date = Day.fmt.date(from: d) else { return "" }
    return date.formatted(.dateTime.month(.abbreviated))
}

func monthLabel(_ ym: String) -> String {
    guard let date = Day.fmt.date(from: ym + "-01") else { return ym }
    return date.formatted(.dateTime.month(.abbreviated))
}

// 目标重量图：给动作自己定一个目标重量，每次训练的最重一组都跟它比
struct LiftChart: View {
    @EnvironmentObject var store: Store
    let part: String
    let index: Int
    let name: String
    let options: [String]
    let sessions: [Workout]
    @AppStorage("xt.targets") private var targetsData = Data()   // { 动作名: 目标kg }
    @State private var sel: Int? = nil
    @State private var editing = false
    @State private var input = ""

    private var resolved: String {
        if name == "__first" { return options.first ?? "" }
        return options.first { $0 == name } ?? options.first { $0.contains(name) } ?? name
    }
    private var targets: [String: Double] { (try? JSONDecoder().decode([String: Double].self, from: targetsData)) ?? [:] }
    private func setTarget(_ v: Double?) {
        var t = targets; t[resolved] = v
        targetsData = (try? JSONEncoder().encode(t)) ?? targetsData
    }

    var body: some View {
        let ex = resolved
        let exLb = WU.lb(for: ex)
        let exUnit = WU.symbol(for: ex)
        let pts: [(date: String, best: Double)] = sessions.compactMap { w in
            let ws = w.exercises.filter { $0.name == ex }.flatMap(\.sets).map(\.weight).filter { $0 > 0 }
            return ws.max().map { (w.date, $0) }
        }
        let shown = Array(pts.suffix(8))
        let target = targets[ex]
        let accent = Theme.accent, good = TrendColor.up
        let hit = target.map { t in shown.filter { WU.display($0.best, inLb: exLb) >= WU.display(t, inLb: exLb) }.count } ?? 0
        let bestEver = pts.map(\.best).max() ?? 0
        let exDisplay = DataVocab.exercise(ex)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Target Weight").font(.title3.bold())
                Spacer()
                Menu {
                    ForEach(options, id: \.self) { n in Button(DataVocab.exercise(n)) { set(n) } }
                    if index > 0 { Divider(); Button("Remove Chart", role: .destructive) { remove() } }
                } label: {
                    HStack(spacing: 4) { Text(ex.isEmpty ? String(localized: "Select Exercise") : exDisplay); Image(systemName: "chevron.down") }.font(.subheadline.bold())
                }
            }
            if let latest = shown.last {
                let cur = sel.flatMap { $0 < shown.count ? shown[$0] : nil } ?? latest
                Text(verdict(cur.best, target, sel == nil ? String(localized: "Latest") : slashDate(cur.date), inLb: exLb)).font(.subheadline.bold())
                Divider()
                HStack(alignment: .top, spacing: 28) {
                    Button { input = target.map { WU.displayText($0, inLb: exLb) } ?? ""; editing = true } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 3) { Text("Target").font(.caption); Image(systemName: "pencil").font(.system(size: 12)) }.foregroundStyle(.secondary)
                            if let target { kg(target, inLb: exLb).foregroundStyle(.primary) } else { Text("Tap to Set").font(.title3.bold()).foregroundStyle(Theme.accent).padding(.vertical, 4) }
                        }
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(sel != nil ? slashDate(cur.date) : (latest.date == Day.today ? String(localized: "Today") : String(localized: "Latest"))).font(.caption).foregroundStyle(accent)
                        kg(cur.best, inLb: exLb).foregroundStyle(target.map { WU.display(cur.best, inLb: exLb) >= WU.display($0, inLb: exLb) } == true ? good : accent)
                    }
                    Spacer()
                }
                let pad = 8 - shown.count
                let hi = sel ?? (shown.count - 1)
                Chart {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, p in
                        let ok = target.map { WU.display(p.best, inLb: exLb) >= WU.display($0, inLb: exLb) } == true
                        let base = ok ? good : accent
                        let disp = WU.display(p.best, inLb: exLb)
                        BarMark(x: .value("Session", "\(i + pad)"), y: .value("Heaviest", disp), width: .ratio(0.45))
                            .foregroundStyle(i == hi ? base : base.opacity(sel == nil ? 0.5 : 0.25))
                            .cornerRadius(6)
                            .annotation(position: .top) {
                                Text(WU.displayText(p.best, inLb: exLb)).font(.system(size: 12, weight: i == hi ? .semibold : .regular)).foregroundStyle(i == hi ? base : .secondary)
                            }
                    }
                    if let target {
                        let dispTarget = WU.display(target, inLb: exLb)
                        RuleMark(y: .value("Target", dispTarget))
                            .foregroundStyle(Color.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                            .annotation(position: .top, alignment: .leading) { Text("Target \(WU.displayText(target, inLb: exLb))").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary) }
                    }
                }
                .chartXScale(domain: (0..<8).map { "\($0)" })
                .chartXAxis {
                    AxisMarks { v in
                        AxisValueLabel {
                            if let s = v.as(String.self), let k = Int(s), k - pad >= 0, k - pad < shown.count {
                                Text(slashDate(shown[k - pad].date)).font(.system(size: 12)).foregroundStyle(k - pad == hi ? accent : Color.secondary)
                            }
                        }
                    }
                }
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...(max(WU.display(bestEver, inLb: exLb), target.map { WU.display($0, inLb: exLb) } ?? 0) * 1.15 + 1))
                .chartOverlay { proxy in
                    GeometryReader { g in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { loc in
                                guard let f = proxy.plotFrame, let s: String = proxy.value(atX: loc.x - g[f].origin.x), let k = Int(s) else { return }
                                let i = k - pad
                                var t = Transaction(); t.disablesAnimations = true
                                withTransaction(t) { sel = (i < 0 || i >= shown.count || sel == i) ? nil : i }
                                Haptic.tap()
                            }
                    }
                }
                .transaction { $0.animation = nil }
                .frame(height: 190)
                Divider()
                HStack {
                    StatTile(value: target == nil ? "—" : "\(hit)/\(shown.count)", label: String(localized: "Hit Rate"))
                    StatTile(value: WU.displayText(bestEver, inLb: exLb) + exUnit, label: String(localized: "Best Ever"))
                    StatTile(value: target.map { t in
                        let gap = WU.display(t, inLb: exLb) - WU.display(latest.best, inLb: exLb)
                        return gap <= 0 ? String(localized: "Reached") : String(localized: "\(fmtNum(gap))\(exUnit) to go")
                    } ?? "—", label: String(localized: "To Target"))
                }
            } else {
                Text("No weight records for \"\(exDisplay)\" yet").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 20)
            }
        }
        .card()
        .alert(String(localized: "Target Weight for \(exDisplay)"), isPresented: $editing) {
            TextField(exLb ? String(localized: "e.g. 135") : String(localized: "e.g. 60"), text: $input).keyboardType(.decimalPad)
            Button("Save") { if let v = Double(input.replacingOccurrences(of: ",", with: ".")), v > 0 { setTarget((WU.toKg(v, fromLb: exLb) * 100).rounded() / 100) } }
            if target != nil { Button("Clear Target", role: .destructive) { setTarget(nil) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your heaviest set each session is compared against this weight.") }
    }

    private func kg(_ v: Double, inLb: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(WU.displayText(v, inLb: inLb)).font(.system(size: 30, weight: .bold, design: .rounded))
            Text(inLb ? "lb" : "kg").font(.subheadline.bold())
        }
    }
    private func verdict(_ v: Double, _ target: Double?, _ who: String, inLb: Bool) -> String {
        let u = inLb ? "lb" : "kg"
        guard let target else { return String(localized: "\(who) \(WU.displayText(v, inLb: inLb))\(u) · Set a target weight to track every session") }
        let dv = WU.display(v, inLb: inLb), dt = WU.display(target, inLb: inLb)
        if dv >= dt {
            return dv > dt
                ? String(localized: "\(who) beat target by \(fmtNum(dv - dt))\(u) — time to raise it")
                : String(localized: "\(who) hit target")
        }
        return String(localized: "\(who) is \(fmtNum(dt - dv))\(u) shy of target")
    }
    private func current() -> [String] {
        if let c = store.liftCharts[part], !c.isEmpty { return c }
        return [part == "肩" ? "飞鸟" : part == "腿" ? "深蹲" : "__first"]
    }
    private func set(_ n: String) {
        var c = current(); if index < c.count { c[index] = n }; store.liftCharts[part] = c
        sel = nil
    }
    private func remove() {
        var c = current(); if index < c.count { c.remove(at: index) }; store.liftCharts[part] = c
    }
}

// 平均组数柱状图：单独一个小视图，点柱子只重画这张图，颜色立刻变（不带动画，跟手）
struct SetsChart: View {
    let part: String
    let rows: [Pt]
    @State private var sel: String? = nil
    var body: some View {
        let blue = Theme.accent
        VStack(alignment: .leading, spacing: 8) {
            Text("Average Sets").font(.title3.bold())
            Text("Avg sets per \(Parts.display(part)) session by month").font(.caption).foregroundStyle(.secondary)
            Chart(rows) { r in
                let on = r.id == (sel ?? rows.last?.id)
                BarMark(x: .value("Month", monthLabel(r.id)), y: .value("Sets", r.v), width: .ratio(0.45))
                    .foregroundStyle(on ? blue : (sel == nil ? blue.opacity(0.45) : Color.gray.opacity(0.35)))
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        Text(r.v > 0 ? fmtNum(r.v) : "").font(.system(size: 12, weight: on && sel != nil ? .semibold : .regular))
                            .foregroundStyle(on && sel != nil ? blue : .secondary)
                    }
            }
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        // 点哪根就立刻亮哪根（不带动画；再点一次取消）
                        .onTapGesture { loc in
                            guard let f = proxy.plotFrame,
                                  let lab: String = proxy.value(atX: loc.x - g[f].origin.x),
                                  let r = rows.first(where: { monthLabel($0.id) == lab }) else { return }
                            var t = Transaction(); t.disablesAnimations = true
                            withTransaction(t) { sel = sel == r.id ? nil : r.id }
                            Haptic.tap()
                        }
                }
            }
            .transaction { $0.animation = nil }
            .frame(height: 170)
        }
        .card()
    }
}

struct Pt: Identifiable {
    let id: String
    let v: Double
}
