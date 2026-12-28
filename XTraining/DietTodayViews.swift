import SwiftUI

// MARK: - 1. 饮食「今日」分栏（对照 diet-v4-today.png）

struct DietTodayV4Tab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme

    let selectedDay: String
    @Binding var expandedMeals: Set<DietMeal>
    let onOpenAdd: (DietMeal) -> Void
    let onEditEntry: (MealEntry) -> Void
    let onOpenGoal: () -> Void

    @State private var breakdownMacro: DietMacro? = nil
    @State private var dismissedSuggestionKeys: Set<String> = []
    @State private var undoCopiedToast: (meal: DietMeal, ids: [UUID], count: Int, kcal: Int)? = nil
    @State private var undoDismissTask: Task<Void, Never>? = nil
    @State private var openSwipeID: UUID? = nil
    @State private var deleteUndo: UndoItem? = nil

    private var isToday: Bool {
        selectedDay == store.todayProvider()
    }

    private var currentMeal: DietMeal {
        DietMeal.currentMeal(for: DemoMode.active ? Date(timeIntervalSince1970: 1_765_558_800) : Date())
    }

    private var entriesToday: [MealEntry] {
        store.mealEntries(on: selectedDay)
    }

    private var yesterdayEntries: [MealEntry] {
        store.mealEntries(on: Day.add(selectedDay, -1))
    }

    var body: some View {
        let eaten = store.dietTotal(on: selectedDay)
        let target = store.dietTarget(on: selectedDay)
        let badge = store.dietBadgeLabel(on: selectedDay)
        let suggestion = isToday
            ? store.proteinSuggestion(on: selectedDay, meal: currentMeal, excludingKeys: dismissedSuggestionKeys)
            : nil

        ZStack(alignment: .bottom) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. 总览卡（136pt 青色渐变圆环 + 蛋白强调色/碳水脂肪 75% 条 + 底栏训练日胶囊 & 已吃）
                    DietOverviewCard(
                        eaten: eaten,
                        target: target,
                        badgeLabel: badge,
                        onTapMacro: { macro in
                            Haptic.tap()
                            breakdownMacro = macro
                        },
                        onOpenGoal: {
                            Haptic.tap()
                            onOpenGoal()
                        }
                    )
                    .equatable()

                    // 2. 蛋白建议卡（满足条件才出现）
                    if let suggestion {
                        DietProteinSuggestionCard(
                            suggestion: suggestion,
                            onLog: {
                                logSuggestion(suggestion)
                            }
                        )
                        .equatable()
                    }

                    // 3. 四餐常驻大卡（早餐 / 午餐 / 晚餐 / 加餐）
                    mealsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 108)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }

            VStack(spacing: 8) {
                UndoBar(item: $deleteUndo)
                if let toast = undoCopiedToast {
                    undoCopyBanner(toast)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 16)
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: undoCopiedToast != nil)
        .sheet(item: $breakdownMacro) { macro in
            DietMacroBreakdownSheet(
                macro: macro,
                entries: entriesToday,
                goal: macro.value(in: target),
                photoFile: { store.foodPhotoFile(foodId: $0.foodId, name: $0.name) }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .trackPerfPage("饮食-今日")
    }

    // MARK: - 四餐常驻大卡

    private var mealsCard: some View {
        let grouped = Dictionary(grouping: entriesToday, by: \.meal)
        let prevGrouped = Dictionary(grouping: yesterdayEntries, by: \.meal)

        return DietCard(cornerRadius: 28, padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(DietMeal.allCases.enumerated()), id: \.element.id) { idx, meal in
                    if idx > 0 {
                        GlassDivider(inset: 72)
                    }
                    let items = grouped[meal] ?? []
                    let prevItems = prevGrouped[meal] ?? []
                    let isExpanded = expandedMeals.contains(meal)
                    let isCurrentHighlight = isToday && items.isEmpty && meal == currentMeal
                    let thumbPairs: [DietThumbSpec] = items.prefix(2).map { entry in
                        DietThumbSpec(
                            name: entry.name,
                            photoFile: store.foodPhotoFile(foodId: entry.foodId, name: entry.name)
                        )
                    }
                    let totalKcal = Int(items.reduce(0.0) { $0 + $1.total.kcal }.rounded())
                    let prevKcal = Int(prevItems.reduce(0.0) { $0 + $1.total.kcal }.rounded())
                    let namesPreview = items.map(\.name).joined(separator: AppLang.isChinese ? "、" : ", ")

                    VStack(spacing: 0) {
                        DietMealSummaryRow(
                            meal: meal,
                            hasEntries: !items.isEmpty,
                            namesPreview: namesPreview,
                            totalKcal: totalKcal,
                            thumbs: thumbPairs,
                            isCurrentHighlight: isCurrentHighlight,
                            isExpanded: isExpanded,
                            yesterdayCount: items.isEmpty ? prevItems.count : 0,
                            yesterdayKcal: items.isEmpty ? prevKcal : 0,
                            onToggleExpand: {
                                guard !items.isEmpty else {
                                    Haptic.tap()
                                    onOpenAdd(meal)
                                    return
                                }
                                Haptic.tap(.light)
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                                    if expandedMeals.contains(meal) {
                                        _ = expandedMeals.remove(meal)
                                    } else {
                                        _ = expandedMeals.insert(meal)
                                    }
                                }
                            },
                            onTapPlus: {
                                Haptic.tap()
                                onOpenAdd(meal)
                            },
                            onCopyYesterday: {
                                copyYesterday(meal)
                            }
                        )
                        .equatable()

                        if isExpanded && !items.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(items) { entry in
                                    GlassDivider(inset: 72)
                                    DietMealDetailItemRow(
                                        entry: entry,
                                        photoFile: store.foodPhotoFile(foodId: entry.foodId, name: entry.name),
                                        onTap: {
                                            openSwipeID = nil
                                            Haptic.tap()
                                            onEditEntry(entry)
                                        },
                                        onDelete: {
                                            deleteMealEntryWithUndo(entry)
                                        }
                                    )
                                    .equatable()
                                    .swipeToDelete(
                                        id: entry.id,
                                        openID: $openSwipeID,
                                        actionLabel: String(localized: "Delete")
                                    ) {
                                        deleteMealEntryWithUndo(entry)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3 秒撤销玻璃提示条

    private func undoCopyBanner(_ toast: (meal: DietMeal, ids: [UUID], count: Int, kcal: Int)) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    AppLang.isChinese
                        ? "已照昨天\(toast.meal.title)记入 \(toast.count) 样"
                        : "Copied \(toast.count) items from yesterday's \(toast.meal.title)"
                )
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                Text("\(toast.kcal) kcal")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Haptic.tap()
                for id in toast.ids {
                    store.deleteMealEntry(id: id)
                }
                undoDismissTask?.cancel()
                undoCopiedToast = nil
            } label: {
                Text(AppLang.isChinese ? "撤销" : "Undo")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassSurface(in: shape)
    }

    // MARK: - 动作

    private func deleteMealEntryWithUndo(_ entry: MealEntry) {
        if openSwipeID == entry.id { openSwipeID = nil }
        Haptic.tap()
        var token: Store.DeletedMealUndo?
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy(duration: 0.2)) {
            token = store.deleteMealEntryForUndo(id: entry.id)
        }
        guard let token else { return }
        let msg = AppLang.isChinese ? "已删除 \(entry.name)" : "Deleted \(entry.name)"
        deleteUndo = UndoItem(message: msg) {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                store.restoreMealEntry(token)
            }
        }
    }

    private func logSuggestion(_ s: DietProteinSuggestion) {
        Haptic.success()
        let entry = MealEntry(
            day: selectedDay,
            meal: s.meal,
            name: s.name,
            grams: s.grams,
            total: s.nutrition,
            foodId: s.foodId,
            source: s.source,
            createdAt: Date(),
            supplementId: nil,
            unitLabel: s.unitLabel
        )
        store.addMealEntry(entry)
        dismissedSuggestionKeys.insert(s.foodKey)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
            _ = expandedMeals.insert(s.meal)
        }
    }

    private func copyYesterday(_ meal: DietMeal) {
        let created = store.copyYesterdayMeal(meal, to: selectedDay)
        guard !created.isEmpty else { return }
        Haptic.success()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
            _ = expandedMeals.insert(meal)
        }
        let kcal = Int(created.reduce(0.0) { $0 + $1.total.kcal }.rounded())
        undoDismissTask?.cancel()
        undoCopiedToast = (meal: meal, ids: created.map(\.id), count: created.count, kcal: kcal)
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                undoCopiedToast = nil
            }
        }
    }
}

// MARK: - 圆环显示逻辑（数字和弧长说的是同一件事）

struct DietRingState: Equatable {
    /// 圆环中间的数字（已经是正数）
    let number: Int
    /// 弧长 0...1
    let progress: Double
    let isOver: Bool

    /// showsEaten = false：数字是「还能吃」，弧长也是剩下的比例，越吃越短
    /// showsEaten = true：数字是「已吃」，弧长是吃掉的比例，越吃越长
    static func make(eaten: Double, goal: Double, showsEaten: Bool) -> DietRingState {
        let g = max(1, goal)
        let e = max(0, eaten)
        let left = Int((g - e).rounded())
        let isOver = left < 0
        if showsEaten {
            return DietRingState(number: Int(e.rounded()), progress: min(1, e / g), isOver: isOver)
        }
        return DietRingState(number: abs(left), progress: isOver ? 1 : max(0, 1 - e / g), isOver: isOver)
    }
}

enum DietMacro: String, Identifiable, CaseIterable {
    case protein, carb, fat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .protein: return AppLang.isChinese ? "蛋白" : "Protein"
        case .carb: return AppLang.isChinese ? "碳水" : "Carbs"
        case .fat: return AppLang.isChinese ? "脂肪" : "Fat"
        }
    }

    func value(in n: Nutrition) -> Double {
        switch self {
        case .protein: return n.protein
        case .carb: return n.carb
        case .fat: return n.fat
        }
    }

    func value(in t: DietDayTarget) -> Double {
        switch self {
        case .protein: return t.protein
        case .carb: return t.carb
        case .fat: return t.fat
        }
    }

    /// 含这种营养的条目，从多到少
    func ranked(_ entries: [MealEntry]) -> [MealEntry] {
        entries
            .filter { value(in: $0.total) > 0 }
            .sorted { value(in: $0.total) > value(in: $1.total) }
    }
}

// MARK: - 营养来源（点蛋白 / 碳水 / 脂肪打开）

struct DietMacroBreakdownSheet: View {
    let macro: DietMacro
    let entries: [MealEntry]
    let goal: Double
    let photoFile: (MealEntry) -> String?

    var body: some View {
        let ranked = macro.ranked(entries)
        let total = entries.reduce(0.0) { $0 + macro.value(in: $1.total) }

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLang.isChinese ? "\(macro.title)从哪来" : "Where your \(macro.title.lowercased()) came from")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.primary)
                    Text(
                        AppLang.isChinese
                            ? "已吃 \(Int(total.rounded())) / \(Int(goal.rounded())) g"
                            : "\(Int(total.rounded())) of \(Int(goal.rounded())) g"
                    )
                    .font(.system(size: 15))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }

                if ranked.isEmpty {
                    Text(AppLang.isChinese ? "还没记到含\(macro.title)的食物" : "Nothing logged yet")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                } else {
                    DietCard(cornerRadius: 28, padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(ranked.enumerated()), id: \.element.id) { idx, entry in
                                if idx > 0 { GlassDivider(inset: 72) }
                                row(entry)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .background(DietAmbientBackground())
        .accessibilityIdentifier("dietMacroBreakdown")
    }

    private func row(_ entry: MealEntry) -> some View {
        HStack(spacing: 12) {
            FoodThumb(name: entry.name, photoFile: photoFile(entry), size: 44)
                .equatable()
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(verbatim: "\(entry.meal.title) · \(entry.unitLabel ?? "\(Int(entry.grams.rounded())) g")")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(verbatim: "\(DietFmt.oneDecimal(macro.value(in: entry.total))) g")
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 总览卡（Equatable）

struct DietOverviewCard: View, Equatable {
    let eaten: Nutrition
    let target: DietDayTarget
    let badgeLabel: String?
    let onTapMacro: (DietMacro) -> Void
    let onOpenGoal: () -> Void

    @Environment(\.colorScheme) private var scheme
    /// 点圆环切换「还能吃 / 已吃」，记住上次的选择
    @AppStorage("xt.dietRingShowsEaten") private var showsEaten = false

    static func == (lhs: DietOverviewCard, rhs: DietOverviewCard) -> Bool {
        lhs.eaten == rhs.eaten && lhs.target == rhs.target && lhs.badgeLabel == rhs.badgeLabel
    }

    var body: some View {
        let goalK = max(1, target.kcal)
        let ring = DietRingState.make(eaten: eaten.kcal, goal: goalK, showsEaten: showsEaten)
        let isOver = ring.isOver
        let ringProgress = ring.progress

        let pGoal = max(1, target.protein)
        let cGoal = max(1, target.carb)
        let fGoal = max(1, target.fat)
        let pRemain = Int((pGoal - eaten.protein).rounded())

        DietCard(cornerRadius: 28, padding: 18) {
            VStack(spacing: 16) {
                HStack(alignment: .center, spacing: 18) {
                    // 136pt 青色大圆环（线宽 14，圆头，无发光阴影）；点一下切换还能吃 / 已吃
                    Button {
                        Haptic.tap(.light)
                        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.45, dampingFraction: 0.85)) {
                            showsEaten.toggle()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(DietPalette.macroTrack(scheme), lineWidth: 14)
                            Circle()
                                .trim(from: 0, to: ringProgress)
                                .stroke(
                                    isOver
                                        ? AnyShapeStyle(Color(.systemRed))
                                        : AnyShapeStyle(DietPalette.ringGradient(scheme)),
                                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: ringProgress)

                            VStack(spacing: 2) {
                                Text(verbatim: "\(ring.number)")
                                    .font(.system(size: 32, weight: .bold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(isOver ? Color(.systemRed) : .primary)
                                    .minimumScaleFactor(0.72)
                                    .lineLimit(1)
                                Text(ringCaption(isOver: isOver))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                        }
                        .frame(width: 136, height: 136)
                        .contentShape(Circle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(Text(verbatim: "\(ringCaption(isOver: isOver)) \(ring.number)"))
                    .accessibilityHint(AppLang.isChinese ? "点一下切换还能吃和已吃" : "Switches between left and eaten")
                    .accessibilityIdentifier("dietRingButton")

                    // 右侧三行三大营养素
                    VStack(alignment: .leading, spacing: 11) {
                        // 蛋白（强调色）
                        macroButton(.protein) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(AppLang.isChinese ? "蛋白" : "Protein")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Spacer()
                                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                                        Text("\(Int(eaten.protein.rounded()))")
                                            .font(.system(size: 16, weight: .bold))
                                            .monospacedDigit()
                                            .contentTransition(.numericText())
                                            .foregroundStyle(.primary)
                                        Text("/ \(Int(pGoal.rounded())) g")
                                            .font(.system(size: 12, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                macroBar(ratio: eaten.protein / pGoal, fill: Theme.accent)
                                Text(
                                    pRemain > 0
                                        ? (AppLang.isChinese ? "还差 \(pRemain) g" : "\(pRemain) g to go")
                                        : (AppLang.isChinese ? "已达标" : "Goal met")
                                )
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(pRemain > 0 ? Theme.accent : .secondary)
                            }
                        }

                        // 碳水（主文字 75%）
                        macroButton(.carb) {
                            macroLine(
                                label: AppLang.isChinese ? "碳水" : "Carbs",
                                current: eaten.carb,
                                goal: cGoal
                            )
                        }

                        // 脂肪（主文字 75%）
                        macroButton(.fat) {
                            macroLine(
                                label: AppLang.isChinese ? "脂肪" : "Fat",
                                current: eaten.fat,
                                goal: fGoal
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                GlassDivider()

                // 底栏：左训练日胶囊 + 右已吃/目标
                HStack(spacing: 8) {
                    if let badgeLabel {
                        HStack(spacing: 5) {
                            Image(systemName: "dumbbell")
                                .font(.system(size: 12, weight: .semibold))
                            Text(badgeLabel)
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(DietPalette.chipFill(scheme)))
                    }

                    Spacer(minLength: 4)

                    Button(action: onOpenGoal) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(AppLang.isChinese ? "已吃" : "Eaten")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Text(verbatim: "\(Int(eaten.kcal.rounded()))")
                                .font(.system(size: 14, weight: .bold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.primary)
                            Text(verbatim: "/ \(Int(goalK.rounded()))")
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(AppLang.isChinese ? "改饮食目标" : "Edit diet goals")
                    .accessibilityIdentifier("dietOverviewGoalButton")
                }
            }
        }
    }

    private func ringCaption(isOver: Bool) -> String {
        if showsEaten { return AppLang.isChinese ? "已吃 kcal" : "kcal eaten" }
        if isOver { return AppLang.isChinese ? "超出 kcal" : "kcal over" }
        return AppLang.isChinese ? "还能吃 kcal" : "kcal left"
    }

    /// 点营养条看是哪些食物来的
    private func macroButton<Label: View>(_ macro: DietMacro, @ViewBuilder label: () -> Label) -> some View {
        Button {
            onTapMacro(macro)
        } label: {
            label()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(AppLang.isChinese ? "看是哪些食物来的" : "Shows which foods it came from")
        .accessibilityIdentifier("dietMacro_\(macro.rawValue)")
    }

    private func macroLine(label: String, current: Double, goal: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(current.rounded()))")
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.primary)
                    Text("/ \(Int(goal.rounded())) g")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            macroBar(ratio: current / goal, fill: DietPalette.macroSecondaryFill(scheme))
        }
    }

    private func macroBar(ratio: Double, fill: Color) -> some View {
        let clamped = min(1.0, max(0.0, ratio))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DietPalette.macroTrack(scheme))
                Capsule()
                    .fill(fill)
                    .frame(width: clamped > 0 ? max(6, geo.size.width * clamped) : 0)
            }
        }
        .frame(height: 6)
    }
}

// MARK: - 蛋白建议卡（Equatable）

struct DietProteinSuggestionCard: View, Equatable {
    let suggestion: DietProteinSuggestion
    let onLog: () -> Void

    static func == (lhs: DietProteinSuggestionCard, rhs: DietProteinSuggestionCard) -> Bool {
        lhs.suggestion == rhs.suggestion
    }

    private var headline: String {
        let rem = Int(suggestion.remainingProteinAfter.rounded())
        if AppLang.isChinese {
            return rem <= 5
                ? "再来一份\(suggestion.name)就够了"
                : "再来一份\(suggestion.name)，蛋白还差 \(rem) g"
        } else {
            return rem <= 5
                ? "One more \(suggestion.name) hits your protein"
                : "Add \(suggestion.name), \(rem) g protein left"
        }
    }

    private var subline: String {
        let portion = suggestion.unitLabel ?? "\(Int(suggestion.grams.rounded())) g"
        let p = Int(suggestion.nutrition.protein.rounded())
        let k = Int(suggestion.nutrition.kcal.rounded())
        return AppLang.isChinese
            ? "\(portion) · 蛋白 \(p) g · \(k) kcal"
            : "\(portion) · \(p) g protein · \(k) kcal"
    }

    var body: some View {
        DietCard(cornerRadius: 24, padding: 14) {
            HStack(spacing: 12) {
                FoodThumb(
                    name: suggestion.name,
                    photoFile: suggestion.photoFile,
                    size: 44
                )
                .equatable()

                VStack(alignment: .leading, spacing: 3) {
                    Text(headline)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(subline)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                DietAccentPillButton(
                    title: AppLang.isChinese ? "记一份" : "Log",
                    height: 36,
                    fontSize: 14,
                    horizontalPadding: 14,
                    fullWidth: false,
                    action: onLog
                )
                .accessibilityIdentifier("dietProteinSuggestionLogButton")
            }
        }
    }
}

// MARK: - 四餐单行（Equatable）

struct DietThumbSpec: Equatable {
    let name: String
    let photoFile: String?
}

struct DietMealSummaryRow: View, Equatable {
    let meal: DietMeal
    let hasEntries: Bool
    let namesPreview: String
    let totalKcal: Int
    let thumbs: [DietThumbSpec]
    let isCurrentHighlight: Bool
    let isExpanded: Bool
    let yesterdayCount: Int
    let yesterdayKcal: Int
    let onToggleExpand: () -> Void
    let onTapPlus: () -> Void
    let onCopyYesterday: () -> Void

    @Environment(\.colorScheme) private var scheme

    static func == (lhs: DietMealSummaryRow, rhs: DietMealSummaryRow) -> Bool {
        lhs.meal == rhs.meal
            && lhs.hasEntries == rhs.hasEntries
            && lhs.namesPreview == rhs.namesPreview
            && lhs.totalKcal == rhs.totalKcal
            && lhs.thumbs == rhs.thumbs
            && lhs.isCurrentHighlight == rhs.isCurrentHighlight
            && lhs.isExpanded == rhs.isExpanded
            && lhs.yesterdayCount == rhs.yesterdayCount
            && lhs.yesterdayKcal == rhs.yesterdayKcal
    }

    private var overlapStrokeColor: Color {
        scheme == .dark ? Color(white: 0.13) : Color.white
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button(action: onToggleExpand) {
                    HStack(spacing: 12) {
                        leadingThumbnail
                        VStack(alignment: .leading, spacing: 3) {
                            Text(meal.title)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(hasEntries ? namesPreview : (AppLang.isChinese ? "还没记" : "Not logged"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if hasEntries {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(totalKcal)")
                                    .font(.system(size: 18, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Text(verbatim: "kcal")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onTapPlus) {
                    ZStack {
                        Circle()
                            .fill(isCurrentHighlight ? Theme.accent : DietPalette.chipFill(scheme))
                            .frame(width: 34, height: 34)
                            .shadow(
                                color: isCurrentHighlight ? Theme.accent.opacity(0.32) : .clear,
                                radius: isCurrentHighlight ? 8 : 0,
                                x: 0,
                                y: isCurrentHighlight ? 4 : 0
                            )
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(isCurrentHighlight ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("dietMealPlus_\(meal.rawValue)")
            }

            if !hasEntries && yesterdayCount > 0 {
                Button(action: onCopyYesterday) {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Text(
                            AppLang.isChinese
                                ? "照昨天\(meal.title)记一份"
                                : "Copy yesterday's \(meal.title)"
                        )
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        Text(
                            AppLang.isChinese
                                ? "· \(yesterdayCount) 样 \(yesterdayKcal) kcal"
                                : "· \(yesterdayCount) items · \(yesterdayKcal) kcal"
                        )
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                    .padding(.leading, 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dietCopyYesterday_\(meal.rawValue)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var leadingThumbnail: some View {
        if hasEntries {
            if thumbs.count >= 2 {
                // 叠放两张 36×36，后一张往左压 14pt，中间 2pt 卡片底色描边隔开
                ZStack(alignment: .leading) {
                    FoodThumb(name: thumbs[1].name, photoFile: thumbs[1].photoFile, size: 36, cornerRadius: 11)
                        .equatable()
                        .offset(x: 22)
                    FoodThumb(name: thumbs[0].name, photoFile: thumbs[0].photoFile, size: 36, cornerRadius: 11)
                        .equatable()
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(overlapStrokeColor, lineWidth: 2)
                        )
                }
                .frame(width: 58, height: 38, alignment: .leading)
            } else if let first = thumbs.first {
                FoodThumb(name: first.name, photoFile: first.photoFile, size: 42, cornerRadius: 13)
                    .equatable()
                    .frame(width: 44, height: 44)
            }
        } else {
            ZStack {
                Circle()
                    .fill(DietPalette.chipFill(scheme))
                    .frame(width: 44, height: 44)
                Image(systemName: meal.emptyIconName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 展开后的单条明细行（Equatable，支持点击改份量 + 左滑删除）

struct DietMealDetailItemRow: View, Equatable {
    let entry: MealEntry
    let photoFile: String?
    let onTap: () -> Void
    let onDelete: () -> Void

    static func == (lhs: DietMealDetailItemRow, rhs: DietMealDetailItemRow) -> Bool {
        lhs.entry == rhs.entry && lhs.photoFile == rhs.photoFile
    }

    private var portionLabel: String {
        if let u = entry.unitLabel, !u.isEmpty { return u }
        return "\(Int(entry.grams.rounded())) g"
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                FoodThumb(name: entry.name, photoFile: photoFile, size: 34, cornerRadius: 10)
                    .equatable()

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if entry.isFromSupplement {
                            Text(AppLang.isChinese ? "补剂柜" : "Supplements")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .overlay(
                                    Capsule().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.7)
                                )
                        }
                    }
                    Text("\(portionLabel) · \(AppLang.isChinese ? "蛋白" : "P") \(Int(entry.total.protein.rounded())) g")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Text("\(Int(entry.total.kcal.rounded())) kcal")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 28)
            .padding(.trailing, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive, action: onDelete) {
                Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
            }
        }
    }
}
