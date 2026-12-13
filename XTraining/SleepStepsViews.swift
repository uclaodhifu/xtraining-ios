import SwiftUI
import Charts

// MARK: - 首页「睡眠」小卡（读 Apple 健康，只有大数字+单位带颜色，近 7 晚小柱子）
struct SleepTile: View {
    @ObservedObject private var health = Health.shared

    static func durationParts(_ seconds: TimeInterval) -> (hours: Int, minutes: Int) {
        let totalMin = max(0, Int((seconds / 60.0).rounded()))
        return (totalMin / 60, totalMin % 60)
    }

    static func formatDuration(_ seconds: TimeInterval, isChinese: Bool = AppLang.isChinese) -> String {
        let (h, m) = durationParts(seconds)
        if isChinese {
            return m == 0 ? "\(h)小时" : "\(h)小时\(m)分"
        }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    static func timeRangeText(_ night: SleepNight) -> String? {
        guard let s = night.start, let e = night.end else { return nil }
        let cal = Calendar.current
        let sm = Health.minutesOfDay(from: s, calendar: cal)
        let em = Health.minutesOfDay(from: e, calendar: cal)
        return "\(Health.formatMinutesOfDay(sm)) – \(Health.formatMinutesOfDay(em))"
    }

    var body: some View {
        let hitSleepGoal = health.lastNight.map { $0.asleep >= Double(health.sleepGoalMin) * 60.0 } ?? false
        Tile(
            title: String(localized: "Sleep"),
            icon: "moon.fill",
            tint: TileColor.sleep,
            surfaceKind: .sleep,
            statusText: (health.connected && health.lastNight != nil) ? (hitSleepGoal ? (AppLang.isChinese ? "达标" : "Met") : (AppLang.isChinese ? "偏少" : "Low")) : nil,
            statusColor: TileColor.sleep
        ) {
            if !health.connected {
                Text("—")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(AppLang.isChinese ? "连接 Apple 健康" : String(localized: "Connect Apple Health"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let night = health.lastNight, night.asleep > 0 {
                let (h, m) = Self.durationParts(night.asleep)
                let goalSec = Double(health.sleepGoalMin) * 60.0
                let hitGoal = night.asleep >= goalSec

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(h)")
                        .font(.system(size: 30, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(AppLang.isChinese ? "小时" : "h")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TileColor.sleep)
                    Text("\(m)")
                        .font(.system(size: 30, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(AppLang.isChinese ? "分" : "m")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TileColor.sleep)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.68)

                let rangeStr = Self.timeRangeText(night)
                let goalStr = Health.formatSleepGoal(health.sleepGoalMin)
                Text(
                    AppLang.isChinese
                        ? (rangeStr.map { "昨晚 \($0) · 目标 \(goalStr)" } ?? "目标 \(goalStr)")
                        : (rangeStr.map { "\($0) · Goal \(goalStr)" } ?? "Goal \(goalStr)")
                )
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

                Spacer(minLength: 2)

                // 近 7 晚小柱子（最后一根达标实色、未达标 60% 透明，其余 30% 透明）
                let nights = Array(health.recentNights.suffix(7))
                let maxSec = max(goalSec, nights.map(\.asleep).max() ?? 3600, 3600)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(Array(nights.enumerated()), id: \.offset) { idx, n in
                        let isLast = idx == nights.count - 1
                        let ratio = n.asleep > 0 ? max(0.22, min(1.0, n.asleep / maxSec)) : 0.16
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(
                                n.asleep <= 0
                                    ? Color.primary.opacity(0.10)
                                    : (isLast
                                        ? (hitGoal ? TileColor.sleep : TileColor.sleep.opacity(0.60))
                                        : TileColor.sleep.opacity(0.30))
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: max(4, 16 * ratio))
                    }
                }
                .frame(height: 16, alignment: .bottom)
            } else {
                Text("—")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(AppLang.isChinese ? "Apple 健康里还没有数据" : "No data in Apple Health")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityIdentifier("sleepHomeTile")
    }
}

// MARK: - 首页「步数」小卡（读 Apple 健康，只有大数字+单位带颜色，六格进度条）
struct StepsTile: View {
    @ObservedObject private var health = Health.shared

    var body: some View {
        let hitStepGoal = (health.todaySteps ?? 0) >= Double(health.stepGoal)
        Tile(
            title: String(localized: "Steps"),
            icon: "figure.walk",
            tint: TileColor.steps,
            surfaceKind: .steps,
            statusText: (health.connected && health.todaySteps != nil) ? (hitStepGoal ? (AppLang.isChinese ? "达标" : "Met") : (AppLang.isChinese ? "进行中" : "Active")) : nil,
            statusColor: TileColor.steps
        ) {
            if !health.connected {
                Text("—")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(AppLang.isChinese ? "连接 Apple 健康" : String(localized: "Connect Apple Health"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let steps = health.todaySteps {
                let intSteps = max(0, Int(steps.rounded()))
                let pct = Health.stepPercent(steps: steps, goal: health.stepGoal)
                let goalText = Health.formatStepGoal(health.stepGoal)
                let filledSegs = min(6, max(0, Int(((steps / Double(max(1, health.stepGoal))) * 6.0).rounded())))

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Health.formatIntWithCommas(intSteps))
                        .font(.system(size: 30, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                    Text(AppLang.isChinese ? "步" : "steps")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TileColor.steps)
                        .lineLimit(1)
                }

                Text(AppLang.isChinese ? "目标 \(goalText) · 已走 \(pct)%" : "Goal \(goalText) · \(pct)%")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 2)

                // 六格进度条（同补剂卡样式）
                HStack(spacing: 4) {
                    ForEach(0..<6, id: \.self) { i in
                        Capsule()
                            .fill(i < filledSegs ? TileColor.steps : Color.primary.opacity(0.12))
                            .frame(height: 4)
                    }
                }
            } else {
                Text("—")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(AppLang.isChinese ? "Apple 健康里还没有数据" : "No data in Apple Health")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityIdentifier("stepsHomeTile")
    }
}

// MARK: - 睡眠详情页（近 7 天 / 30 天可左右滑、目标时长与计划作息设置、每晚明细）
struct SleepDetailView: View {
    @ObservedObject private var health = Health.shared
    @State private var rangeTab = 0          // 0 = 近 7 天, 1 = 近 30 天
    @State private var nights7: [SleepNight]
    @State private var nights30: [SleepNight]
    @State private var loaded7: Bool
    @State private var loaded30: Bool

    init() {
        let h = Health.shared
        if let c30 = h.cachedSleep(days: 30) {
            _nights30 = State(initialValue: c30)
            _nights7 = State(initialValue: Array(c30.suffix(7)))
            _loaded7 = State(initialValue: true)
            _loaded30 = State(initialValue: true)
        } else if let c7 = h.cachedSleep(days: 7) {
            _nights7 = State(initialValue: c7)
            _nights30 = State(initialValue: [])
            _loaded7 = State(initialValue: true)
            _loaded30 = State(initialValue: false)
        } else {
            _nights7 = State(initialValue: [])
            _nights30 = State(initialValue: [])
            _loaded7 = State(initialValue: false)
            _loaded30 = State(initialValue: false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $rangeTab.animation(.snappy)) {
                Text(AppLang.isChinese ? "近 7 天" : "7 Days").tag(0)
                Text(AppLang.isChinese ? "近 30 天" : "30 Days").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            TabView(selection: $rangeTab) {
                sleepPage(nights: nights7, is30d: false, isLoaded: loaded7, isActive: rangeTab == 0).tag(0)
                sleepPage(nights: nights30, is30d: true, isLoaded: loaded30, isActive: rangeTab == 1).tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(PageBackground())
        .navigationTitle(String(localized: "Sleep"))
        .navigationBarTitleDisplayMode(.large)
        .fullSwipeBack(enabled: rangeTab == 0)
        .trackPerfPage("睡眠详情")
        .task {
            if loaded30 { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let list30 = await health.sleep(days: 30)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                nights30 = list30
                nights7 = Array(list30.suffix(7))
                loaded7 = true
                loaded30 = true
            }
        }
    }

    private func sleepPage(nights: [SleepNight], is30d: Bool, isLoaded: Bool, isActive: Bool) -> some View {
        let valid = nights.filter { $0.asleep > 0 }
        let avgSec = valid.isEmpty ? 0 : valid.reduce(0.0) { $0 + $1.asleep } / Double(valid.count)
        let goalHours = Double(health.sleepGoalMin) / 60.0

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 顶部平均时长 + 柱状图（固定高度占位，数据回来不跳动）
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(AppLang.isChinese ? (is30d ? "近 30 晚平均" : "近 7 晚平均") : (is30d ? "30-Night Avg" : "7-Night Avg"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            if !isLoaded {
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text("7")
                                        .font(.system(size: 34, weight: .bold))
                                    Text(AppLang.isChinese ? "小时" : "h")
                                        .font(.system(size: 17, weight: .bold))
                                    Text("20")
                                        .font(.system(size: 34, weight: .bold))
                                    Text(AppLang.isChinese ? "分" : "m")
                                        .font(.system(size: 17, weight: .bold))
                                }
                                .foregroundStyle(.tertiary)
                                .redacted(reason: .placeholder)
                            } else if avgSec > 0 {
                                let (h, m) = SleepTile.durationParts(avgSec)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text("\(h)")
                                        .font(.system(size: 34, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(TileColor.sleep)
                                    Text(AppLang.isChinese ? "小时" : "h")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(TileColor.sleep)
                                    Text("\(m)")
                                        .font(.system(size: 34, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(TileColor.sleep)
                                    Text(AppLang.isChinese ? "分" : "m")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(TileColor.sleep)
                                }
                            } else {
                                Text("—")
                                    .font(.system(size: 34, weight: .bold))
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        if !isLoaded || !isActive {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                                .frame(height: 190)
                                .redacted(reason: .placeholder)
                        } else if !nights.isEmpty {
                            let maxH = max(goalHours + 1.0, (nights.map { $0.asleep / 3600.0 }.max() ?? 8.0) + 0.8)
                            let xValues: [String] = is30d
                                ? [0, 7, 14, 21, max(0, nights.count - 1)].map { "\($0)" }
                                : Array(0..<nights.count).map { "\($0)" }
                            Chart {
                                ForEach(Array(nights.enumerated()), id: \.offset) { i, n in
                                    let hrs = n.asleep / 3600.0
                                    let hit = hrs >= goalHours
                                    BarMark(
                                        x: .value("Day", "\(i)"),
                                        y: .value("Hours", hrs),
                                        width: .ratio(is30d ? 0.62 : 0.48)
                                    )
                                    .foregroundStyle(hit ? TileColor.sleep : TileColor.sleep.opacity(0.45))
                                    .cornerRadius(4)
                                }
                                RuleMark(y: .value("Goal", goalHours))
                                    .foregroundStyle(Color.secondary.opacity(0.75))
                                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                    .annotation(position: .top, alignment: .trailing) {
                                        Text(AppLang.isChinese ? "目标 \(Health.formatSleepGoal(health.sleepGoalMin))" : "Goal \(Health.formatSleepGoal(health.sleepGoalMin, isChinese: false))")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                            }
                            .chartYScale(domain: 0...maxH)
                            .chartXAxis {
                                AxisMarks(values: xValues) { val in
                                    AxisValueLabel {
                                        if let s = val.as(String.self), let idx = Int(s), idx >= 0, idx < nights.count {
                                            Text(Day.shortDate(nights[idx].day))
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .chartYAxis {
                                AxisMarks(position: .leading) { val in
                                    AxisValueLabel {
                                        if let h = val.as(Double.self) {
                                            Text("\(Int(h))h")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .transaction { $0.animation = nil }
                            .frame(height: 190)
                        } else {
                            Text(AppLang.isChinese ? "Apple 健康里还没有数据" : "No data in Apple Health")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 190)
                        }
                    }
                }

                // 睡眠目标区
                sleepGoalCard

                // 每晚入睡–醒来列表
                if !isLoaded {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(AppLang.isChinese ? "每晚记录" : "Nightly Log")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(.bottom, 12)
                            ForEach(0..<4, id: \.self) { idx in
                                if idx > 0 { GlassDivider().padding(.vertical, 10) }
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("12月8日")
                                            .font(.system(size: 15, weight: .medium))
                                        Text("23:30 – 07:10")
                                            .font(.system(size: 13))
                                    }
                                    Spacer()
                                    Text("7小时40分")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                                .redacted(reason: .placeholder)
                            }
                        }
                    }
                } else if !valid.isEmpty {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(AppLang.isChinese ? "每晚记录" : "Nightly Log")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(.bottom, 12)
                            ForEach(Array(valid.reversed().enumerated()), id: \.element.day) { idx, n in
                                if idx > 0 { GlassDivider().padding(.vertical, 10) }
                                let late = Health.isLateBedtime(actualStart: n.start, plannedBedMin: health.sleepBedMin)
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(Day.label(n.day))
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(.primary)
                                        if let s = n.start, let e = n.end {
                                            let bedStr = Health.formatMinutesOfDay(Health.minutesOfDay(from: s))
                                            let wakeStr = Health.formatMinutesOfDay(Health.minutesOfDay(from: e))
                                            HStack(spacing: 4) {
                                                Text(bedStr)
                                                    .foregroundStyle(late ? Theme.accent : .secondary)
                                                    .fontWeight(late ? .semibold : .regular)
                                                Text("– \(wakeStr)")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .font(.system(size: 13))
                                            .monospacedDigit()
                                        }
                                    }
                                    Spacer()
                                    Text(SleepTile.formatDuration(n.asleep))
                                        .font(.system(size: 16, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(n.asleep >= Double(health.sleepGoalMin) * 60 ? TileColor.sleep : .primary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }

    private var sleepGoalCard: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(AppLang.isChinese ? "睡眠目标" : "Sleep Goal")
                    .font(.system(size: 17, weight: .semibold))
                    .padding(.bottom, 12)

                HStack {
                    Text(AppLang.isChinese ? "目标时长" : "Target Duration")
                        .font(.system(size: 15))
                    Spacer()
                    Text(Health.formatSleepGoal(health.sleepGoalMin))
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(TileColor.sleep)
                    Stepper(
                        "",
                        value: $health.sleepGoalMin,
                        in: 300...600,
                        step: 15
                    )
                    .labelsHidden()
                }
                .padding(.vertical, 6)

                GlassDivider().padding(.vertical, 8)

                DatePicker(
                    AppLang.isChinese ? "计划入睡" : "Planned Bedtime",
                    selection: Binding(
                        get: { Health.dateFromMinutesOfDay(health.sleepBedMin) },
                        set: { date in
                            health.updateBedTime(Health.minutesOfDay(from: date))
                        }
                    ),
                    displayedComponents: .hourAndMinute
                )
                .font(.system(size: 15))
                .padding(.vertical, 4)

                GlassDivider().padding(.vertical, 8)

                DatePicker(
                    AppLang.isChinese ? "计划起床" : "Planned Wake",
                    selection: Binding(
                        get: { Health.dateFromMinutesOfDay(health.sleepWakeMin) },
                        set: { date in
                            health.updateWakeTime(Health.minutesOfDay(from: date))
                        }
                    ),
                    displayedComponents: .hourAndMinute
                )
                .font(.system(size: 15))
                .padding(.vertical, 4)

                Text(AppLang.isChinese ? "比计划晚睡超过 30 分钟的入睡时间会标红提示。" : "Bedtimes over 30 minutes past your plan are highlighted.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
        }
    }
}

// MARK: - 步数详情页（近 7 天 / 30 天可左右滑、达标柱实色、每日目标设置）
struct StepsDetailView: View {
    @ObservedObject private var health = Health.shared
    @State private var rangeTab = 0
    @State private var rows7: [(String, Double)]
    @State private var rows30: [(String, Double)]
    @State private var loaded: Bool
    @State private var editingGoal = false
    @State private var goalDraft = ""

    init() {
        let h = Health.shared
        if let c30 = h.cachedSteps(days: 30) {
            _rows30 = State(initialValue: c30)
            _rows7 = State(initialValue: Array(c30.suffix(7)))
            _loaded = State(initialValue: true)
        } else {
            _rows30 = State(initialValue: [])
            _rows7 = State(initialValue: [])
            _loaded = State(initialValue: false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $rangeTab.animation(.snappy)) {
                Text(AppLang.isChinese ? "近 7 天" : "7 Days").tag(0)
                Text(AppLang.isChinese ? "近 30 天" : "30 Days").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            TabView(selection: $rangeTab) {
                stepsPage(rows: rows7, is30d: false, isActive: rangeTab == 0).tag(0)
                stepsPage(rows: rows30, is30d: true, isActive: rangeTab == 1).tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(PageBackground())
        .navigationTitle(String(localized: "Steps"))
        .navigationBarTitleDisplayMode(.large)
        .fullSwipeBack(enabled: rangeTab == 0)
        .trackPerfPage("步数详情")
        .alert(AppLang.isChinese ? "每日步数目标" : "Daily Step Goal", isPresented: $editingGoal) {
            TextField(AppLang.isChinese ? "2000 – 30000" : "2000 – 30000", text: $goalDraft)
                .keyboardType(.numberPad)
            Button(String(localized: "Save")) {
                if let val = Int(goalDraft.filter(\.isNumber)) {
                    health.stepGoal = Health.clampStepGoal(val)
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(AppLang.isChinese ? "范围 2,000 – 30,000 步（按 500 步取整）。" : "Range: 2,000 – 30,000 steps (rounded to 500).")
        }
        .task {
            if loaded { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let list30 = await health.steps(days: 30)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                rows30 = list30
                rows7 = Array(list30.suffix(7))
                loaded = true
            }
        }
    }

    private func stepsPage(rows: [(String, Double)], is30d: Bool, isActive: Bool) -> some View {
        let todayVal = health.todaySteps ?? rows.last?.1 ?? 0
        let pct = Health.stepPercent(steps: todayVal, goal: health.stepGoal)
        let goalDouble = Double(health.stepGoal)

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(AppLang.isChinese ? "今天步数" : "Today's Steps")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Health.formatIntWithCommas(Int(todayVal.rounded())))
                                    .font(.system(size: 34, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(TileColor.steps)
                                Text(AppLang.isChinese ? "步" : "steps")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(TileColor.steps)
                            }
                            Text(AppLang.isChinese ? "目标 \(Health.formatStepGoal(health.stepGoal)) · 已走 \(pct)%" : "Goal \(Health.formatStepGoal(health.stepGoal, isChinese: false)) · \(pct)%")
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }

                        if !loaded || !isActive {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                                .frame(height: 190)
                                .redacted(reason: .placeholder)
                        } else if !rows.isEmpty {
                            let maxS = max(goalDouble * 1.12, (rows.map(\.1).max() ?? 10000) * 1.1)
                            let xValues: [String] = is30d
                                ? [0, 7, 14, 21, max(0, rows.count - 1)].map { "\($0)" }
                                : Array(0..<rows.count).map { "\($0)" }
                            Chart {
                                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                                    let hit = r.1 >= goalDouble
                                    BarMark(
                                        x: .value("Day", "\(i)"),
                                        y: .value("Steps", r.1),
                                        width: .ratio(is30d ? 0.62 : 0.48)
                                    )
                                    .foregroundStyle(hit ? TileColor.steps : TileColor.steps.opacity(0.40))
                                    .cornerRadius(4)
                                }
                                RuleMark(y: .value("Goal", goalDouble))
                                    .foregroundStyle(Color.secondary.opacity(0.75))
                                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                            }
                            .chartYScale(domain: 0...maxS)
                            .chartXAxis {
                                AxisMarks(values: xValues) { val in
                                    AxisValueLabel {
                                        if let s = val.as(String.self), let idx = Int(s), idx >= 0, idx < rows.count {
                                            Text(Day.shortDate(rows[idx].0))
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .chartYAxis {
                                AxisMarks(position: .leading) { val in
                                    AxisValueLabel {
                                        if let v = val.as(Double.self) {
                                            Text(v >= 1000 ? "\(Int((v / 1000).rounded()))k" : "\(Int(v))")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .transaction { $0.animation = nil }
                            .frame(height: 190)
                        } else {
                            Text(AppLang.isChinese ? "Apple 健康里还没有数据" : "No data in Apple Health")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 190)
                        }
                    }
                }

                // 每日目标设置卡
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(AppLang.isChinese ? "每日目标" : "Daily Goal")
                            .font(.system(size: 17, weight: .semibold))
                        HStack(spacing: 12) {
                            Button {
                                goalDraft = "\(health.stepGoal)"
                                editingGoal = true
                            } label: {
                                HStack(spacing: 6) {
                                    Text(Health.formatIntWithCommas(health.stepGoal))
                                        .font(.system(size: 24, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(TileColor.steps)
                                    Text(AppLang.isChinese ? "步" : "steps")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "pencil")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Stepper("", value: $health.stepGoal, in: 2000...30000, step: 500)
                                .labelsHidden()
                        }
                        Text(AppLang.isChinese ? "点击数字可直接输入（范围 2,000 – 30,000 步）。" : "Tap the number to enter directly (2,000 – 30,000 steps).")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                // 每日明细
                if !loaded {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(AppLang.isChinese ? "每日步数" : "Daily Steps")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(.bottom, 12)
                            ForEach(0..<4, id: \.self) { idx in
                                if idx > 0 { GlassDivider().padding(.vertical, 10) }
                                HStack {
                                    Text("12月8日")
                                        .font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    Text("8,432 步")
                                        .font(.system(size: 16, weight: .semibold))
                                }
                                .redacted(reason: .placeholder)
                            }
                        }
                    }
                } else if !rows.isEmpty {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(AppLang.isChinese ? "每日步数" : "Daily Steps")
                                .font(.system(size: 17, weight: .semibold))
                                .padding(.bottom, 12)
                            ForEach(Array(rows.reversed().enumerated()), id: \.element.0) { idx, r in
                                if idx > 0 { GlassDivider().padding(.vertical, 10) }
                                let hit = r.1 >= goalDouble
                                HStack {
                                    Text(Day.label(r.0))
                                        .font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    Text("\(Health.formatIntWithCommas(Int(r.1.rounded())))" + (AppLang.isChinese ? " 步" : ""))
                                        .font(.system(size: 16, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(hit ? TileColor.steps : .primary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }
}
