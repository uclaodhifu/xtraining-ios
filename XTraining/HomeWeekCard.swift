import SwiftUI

/// 本周 7 天计划与实际训练状态（纯数据模型，可独立测试）
struct HomeWeekPlan: Equatable {
    enum CellState: Equatable {
        case trained(parts: [String])
        case todayUnworked(plannedParts: [String])
        case planned(parts: [String])
        case rest
        case missed
    }

    struct DayCell: Equatable, Identifiable {
        let date: String
        let weekdayIndex: Int    // 0 = 周一 ... 6 = 周日
        let weekdayLabel: String
        let state: CellState
        let shortText: String
        let accessibilityLabel: String
        var id: String { date }
    }

    let days: [DayCell]
    let trainedCount: Int
    let plannedCount: Int
    let cycleOn: Bool

    private static let zhWeekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private static let enWeekdays = ["M", "T", "W", "T", "F", "S", "S"]
    private static let zhWeekdayFull = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private static let enWeekdayFull = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    /// 部位缩写：中文取单字（胸 肩 背 腿 臂 腹 氧），两部位写两字，三部位以上写首字+；英文用 Ch/Sh/Ba/Le/Ar/Ab/Ca
    static func shortPartText(_ parts: [String], isChinese: Bool = AppLang.isChinese) -> String {
        let ordered = Parts.all.filter { parts.contains($0) }
        let list = ordered.isEmpty ? parts : ordered
        guard !list.isEmpty else { return isChinese ? "练" : "Tr" }

        func abbrev(_ p: String) -> String {
            if isChinese {
                switch p {
                case "胸": return "胸"
                case "肩": return "肩"
                case "背": return "背"
                case "腿": return "腿"
                case "手臂": return "臂"
                case "腹": return "腹"
                case "有氧": return "氧"
                default: return String(p.prefix(1))
                }
            } else {
                switch p {
                case "胸": return "Ch"
                case "肩": return "Sh"
                case "背": return "Ba"
                case "腿": return "Le"
                case "手臂": return "Ar"
                case "腹": return "Ab"
                case "有氧": return "Ca"
                default: return String(Parts.englishName(p).prefix(2))
                }
            }
        }

        if list.count == 1 {
            return abbrev(list[0])
        }
        if list.count == 2 {
            return isChinese ? (abbrev(list[0]) + abbrev(list[1])) : "\(abbrev(list[0]))+"
        }
        return "\(abbrev(list[0]))+"
    }

    static func build(
        cycle: Cycle,
        workouts: [Workout],
        today: String = Day.today,
        isChinese: Bool = AppLang.isChinese
    ) -> HomeWeekPlan {
        let weekDates = HomeCyclePlanChip.weekDays(today: today)
        let weekSet = Set(weekDates)

        // 按日期聚合本周实际训练的部位（空训练不算）
        var actualPartsByDate: [String: [String]] = [:]
        for w in workouts where weekSet.contains(w.date) {
            guard !w.exercises.isEmpty || !w.parts.isEmpty else { continue }
            var merged = actualPartsByDate[w.date] ?? []
            var parts = w.parts
            if parts.isEmpty {
                parts = w.exercises.compactMap { Parts.of($0.name) }
            }
            for p in parts where !merged.contains(p) {
                merged.append(p)
            }
            actualPartsByDate[w.date] = merged
        }

        let cycleActive = cycle.on && !cycle.steps.isEmpty
        var cells: [DayCell] = []
        var trainedCount = 0

        for (idx, day) in weekDates.enumerated() {
            let wdShort = isChinese ? zhWeekdays[idx] : enWeekdays[idx]
            let wdFull = isChinese ? zhWeekdayFull[idx] : enWeekdayFull[idx]
            let dayPrefix = (day == today) ? (isChinese ? "今天" : "Today") : wdFull

            if let actual = actualPartsByDate[day] {
                trainedCount += 1
                let short = shortPartText(actual, isChinese: isChinese)
                let joined = HomeView.partNamesJoined(actual, separator: "、", isChinese: isChinese)
                let a11y = isChinese
                    ? "\(dayPrefix)，练了\(joined.isEmpty ? "训练" : joined)"
                    : "\(dayPrefix), trained \(joined.isEmpty ? "workout" : joined)"
                cells.append(DayCell(
                    date: day,
                    weekdayIndex: idx,
                    weekdayLabel: wdShort,
                    state: .trained(parts: actual),
                    shortText: short,
                    accessibilityLabel: a11y
                ))
            } else if day == today {
                let planned = cycleActive ? cycle.effectiveParts(at: cycle.index(on: day)) : []
                let short: String
                let a11y: String
                if !planned.isEmpty {
                    short = shortPartText(planned, isChinese: isChinese)
                    let joined = HomeView.partNamesJoined(planned, separator: "、", isChinese: isChinese)
                    a11y = isChinese ? "今天，计划练\(joined)" : "Today, planned \(joined)"
                } else if cycleActive {
                    short = isChinese ? "休" : "R"
                    a11y = isChinese ? "今天，休息日" : "Today, rest day"
                } else {
                    short = isChinese ? "今" : "T"
                    a11y = isChinese ? "今天，未训练" : "Today, not trained yet"
                }
                cells.append(DayCell(
                    date: day,
                    weekdayIndex: idx,
                    weekdayLabel: wdShort,
                    state: .todayUnworked(plannedParts: planned),
                    shortText: short,
                    accessibilityLabel: a11y
                ))
            } else if day < today {
                cells.append(DayCell(
                    date: day,
                    weekdayIndex: idx,
                    weekdayLabel: wdShort,
                    state: .missed,
                    shortText: "–",
                    accessibilityLabel: isChinese ? "\(wdFull)，未训练" : "\(wdFull), no workout"
                ))
            } else {
                let planned = cycleActive ? cycle.effectiveParts(at: cycle.index(on: day)) : []
                if !planned.isEmpty {
                    let short = shortPartText(planned, isChinese: isChinese)
                    let joined = HomeView.partNamesJoined(planned, separator: "、", isChinese: isChinese)
                    cells.append(DayCell(
                        date: day,
                        weekdayIndex: idx,
                        weekdayLabel: wdShort,
                        state: .planned(parts: planned),
                        shortText: short,
                        accessibilityLabel: isChinese ? "\(wdFull)，计划练\(joined)" : "\(wdFull), planned \(joined)"
                    ))
                } else if cycleActive {
                    cells.append(DayCell(
                        date: day,
                        weekdayIndex: idx,
                        weekdayLabel: wdShort,
                        state: .rest,
                        shortText: isChinese ? "休" : "R",
                        accessibilityLabel: isChinese ? "\(wdFull)，休息" : "\(wdFull), rest"
                    ))
                } else {
                    cells.append(DayCell(
                        date: day,
                        weekdayIndex: idx,
                        weekdayLabel: wdShort,
                        state: .missed,
                        shortText: "–",
                        accessibilityLabel: isChinese ? "\(wdFull)，暂无计划" : "\(wdFull), unscheduled"
                    ))
                }
            }
        }

        let plannedCount = cycleActive ? HomeCyclePlanChip.perWeek(cycle) : 0
        return HomeWeekPlan(
            days: cells,
            trainedCount: trainedCount,
            plannedCount: plannedCount,
            cycleOn: cycleActive
        )
    }
}

/// 训练页的一周圆圈，直接放在页面上：练过绿底，今天粉底白圈，计划灰底，休息写「休」
struct TrainWeekStrip: View {
    @Environment(\.colorScheme) private var scheme
    let plan: HomeWeekPlan
    /// 今天实际要练的（换过一天就是换过来的那天）
    var todayParts: [String] = []
    /// 今天换练的是哪天的计划
    var pickedDate: String? = nil
    /// 今天点了休息：那一格写「休」，不管练没练过
    var restingToday: Bool = false
    let onTap: (HomeWeekPlan.DayCell) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(plan.days) { cell in
                Button { onTap(cell) } label: { day(cell) }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(
                        restingToday && cell.date == Day.today
                            ? (AppLang.isChinese ? "今天，休息日" : "Today, rest day")
                            : cell.accessibilityLabel
                    )
                    .accessibilityHint(hint(cell))
            }
        }
        .accessibilityIdentifier("homeWeekCard")
    }

    private func hint(_ cell: HomeWeekPlan.DayCell) -> Text {
        let zh = AppLang.isChinese
        switch cell.state {
        case .trained: return Text(verbatim: zh ? "查看那天的记录" : "Open that workout")
        case .planned: return Text(verbatim: zh ? "今天改练这天的" : "Train this day's plan today")
        default: return Text(verbatim: "")
        }
    }

    private func day(_ cell: HomeWeekPlan.DayCell) -> some View {
        let dark = scheme == .dark
        let isToday = cell.date == Day.today
        let resting = isToday && restingToday
        let trained: Bool = { if case .trained = cell.state { return !resting } else { return false } }()
        let planned: Bool = { if case .planned = cell.state { return true } else { return false } }()
        let text = resting
            ? (AppLang.isChinese ? "休" : "R")
            : isToday && !trained && !todayParts.isEmpty ? HomeWeekPlan.shortPartText(todayParts) : cell.shortText
        let filled = trained || isToday
        let ink: Color = filled ? .white : (planned ? .primary : .secondary)
        let colors: [Color] = trained
            ? [Color(hex: 0x4CD471), Color(hex: 0x27B04C)]
            : (isToday
                ? [Theme.accent.blended(with: .white, 0.18), Theme.accent.blended(with: .black, 0.06)]
                : (dark ? [.white.opacity(0.17), .white.opacity(0.09)] : [Color(hex: 0xF5F1F5), Color(hex: 0xE0DBE1)]))
        return VStack(spacing: 6) {
            Text(verbatim: cell.weekdayLabel)
                .font(.system(size: 12, weight: isToday ? .bold : .medium))
                .foregroundStyle(isToday ? Color.primary : Color.secondary)
            ZStack {
                Circle().fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(.white.opacity(dark && !filled ? 0.12 : 0.35), lineWidth: 0.7)
                if isToday {
                    Circle()
                        .strokeBorder(.white.opacity(dark ? 0.85 : 1), lineWidth: 2.5)
                        .padding(-2.5)
                } else if cell.date == pickedDate {
                    Circle().strokeBorder(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }
                Text(verbatim: text)
                    .font(.system(size: text.count >= 2 ? 13 : 15, weight: trained || isToday ? .bold : .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.opacity)
            }
            .frame(width: 42, height: 42)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}
