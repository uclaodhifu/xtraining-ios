import SwiftUI

// MARK: - 首页「分化计划」小卡（2026.12.21 home-chips-v3.png / home-hero-start.png：原打卡地球卡位置）
// 第一行：橙色图标 + 「分化计划」+ 右侧 ›；中间：「4 分化 · 每周 4 练」；底部：本周一到周日七个小格
// 小格：今天 = 实心橙；练过或计划要练 = 淡橙；休息 = 灰。点整张卡打开分化周期编辑页。

struct HomeCyclePlanChip: View {
    @EnvironmentObject var store: Store
    let onTap: () -> Void

    enum DayState: Equatable {
        case today
        case training   // 这周已练过，或者计划要练
        case rest
    }

    /// 一圈里要练的天数（「N 分化」）
    static func splitCount(_ cycle: Cycle) -> Int {
        cycle.steps.indices.filter { !cycle.effectiveParts(at: $0).isEmpty }.count
    }

    /// 每周练几次：按星期排就是要练的天数；按循环天数排就按 7 天折算
    static func perWeek(_ cycle: Cycle) -> Int {
        let n = splitCount(cycle)
        guard !cycle.isWeekly, !cycle.steps.isEmpty else { return n }
        return Int((Double(n) * 7.0 / Double(cycle.steps.count)).rounded())
    }

    /// 本周周一到周日（Day 字符串）
    static func weekDays(today: String = Day.today) -> [String] {
        let monday = Day.add(today, -Cycle.weekdayIndex(today))
        return (0..<7).map { Day.add(monday, $0) }
    }

    static func dayStates(cycle: Cycle, trainedDays: Set<String>, today: String = Day.today) -> [DayState] {
        weekDays(today: today).map { day in
            if day == today { return .today }
            if trainedDays.contains(day) { return .training }
            // 已经过去还没练的天算休息；今天之后按计划
            if day < today { return .rest }
            guard cycle.on, !cycle.steps.isEmpty else { return .rest }
            return cycle.effectiveParts(at: cycle.index(on: day)).isEmpty ? .rest : .training
        }
    }

    static func summary(_ cycle: Cycle, isChinese: Bool = AppLang.isChinese) -> String {
        let n = splitCount(cycle)
        let w = perWeek(cycle)
        return isChinese ? "\(n) 分化 · 每周 \(w) 练" : "\(n)-Day Split · \(w)×/wk"
    }

    private static let zhNames = ["一", "二", "三", "四", "五", "六", "日"]
    private static let enNames = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let cycle = store.cycle
        let today = Day.today
        let week = Set(Self.weekDays(today: today))
        let trained = Set(store.workouts.lazy.map(\.date).filter { week.contains($0) })
        let states = Self.dayStates(cycle: cycle, trainedDays: trained, today: today)
        let tint = HomeChipColor.activity

        Button {
            Haptic.tap()
            onTap()
        } label: {
            HomeChip(
                title: String(localized: "Split Plan"),
                icon: "calendar",
                tint: tint,
                trailingAccessory: AnyView(
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                ),
                minHeight: 104
            ) {
                Text(cycle.on ? Self.summary(cycle) : String(localized: "Set up your split"))
                    .font(.system(size: 20, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        dayCell(i, state: states[i], tint: tint)
                    }
                }
            }
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeCyclePlanChip")
    }

    private func dayCell(_ i: Int, state: DayState, tint: Color) -> some View {
        let name = AppLang.isChinese ? Self.zhNames[i] : Self.enNames[i]
        let fill: Color
        let fg: Color
        switch state {
        case .today:
            fill = tint
            fg = .white
        case .training:
            fill = tint.opacity(0.18)
            fg = tint
        case .rest:
            fill = Color.primary.opacity(0.06)
            fg = .secondary
        }
        return Text(verbatim: name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill))
            .accessibilityHidden(true)
    }
}
