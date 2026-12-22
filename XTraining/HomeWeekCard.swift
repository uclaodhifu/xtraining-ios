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

/// 首页「这周计划」大卡：外壳用 HomeChipGroup，颜色用 HomeChipColor.activity（活动橙）
struct HomeWeekCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    let onTapCycle: () -> Void

    var body: some View {
        let isZh = AppLang.isChinese
        let plan = HomeWeekPlan.build(cycle: store.cycle, workouts: store.workouts, isChinese: isZh)
        let titleText = isZh
            ? "这周练了 \(plan.trainedCount) 次"
            : String(localized: "\(plan.trainedCount) workouts this week")
        let actionText = plan.cycleOn
            ? (isZh ? "计划 \(plan.plannedCount) 次" : String(localized: "Plan \(plan.plannedCount)×"))
            : String(localized: "Set Plan")

        HomeChipGroup(
            title: titleText,
            actionTitle: actionText,
            action: onTapCycle,
            actionIdentifier: "homeWeekPlanAction"
        ) {
            HStack(spacing: 6) {
                ForEach(plan.days) { cell in
                    dayColumn(cell)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("homeWeekCard")
    }

    private func dayColumn(_ cell: HomeWeekPlan.DayCell) -> some View {
        let tint = HomeChipColor.activity
        let dark = (scheme == .dark)
        let isToday: Bool = {
            if case .todayUnworked = cell.state { return true }
            return cell.date == Day.today
        }()

        return VStack(spacing: 6) {
            Text(verbatim: cell.weekdayLabel)
                .font(.system(size: 12, weight: isToday ? .bold : .medium))
                .foregroundStyle(isToday ? tint : Color.secondary)

            ZStack {
                switch cell.state {
                case .trained:
                    Circle()
                        .fill(tint)
                    Text(verbatim: cell.shortText)
                        .font(.system(size: cell.shortText.count >= 2 ? 12 : 14, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                case .todayUnworked:
                    Circle()
                        .fill(tint.opacity(dark ? 0.14 : 0.08))
                    Circle()
                        .strokeBorder(tint, lineWidth: 1.8)
                    Text(verbatim: cell.shortText)
                        .font(.system(size: cell.shortText.count >= 2 ? 12 : 14, weight: .bold))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                case .planned:
                    Circle()
                        .fill(HomeChipColor.surface)
                    Circle()
                        .strokeBorder(Color.primary.opacity(dark ? 0.16 : 0.12), lineWidth: 0.8)
                    Text(verbatim: cell.shortText)
                        .font(.system(size: cell.shortText.count >= 2 ? 12 : 13, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                case .rest, .missed:
                    Circle()
                        .fill(HomeChipColor.surface)
                    Text(verbatim: cell.shortText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 40, height: 40)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cell.accessibilityLabel)
    }
}
