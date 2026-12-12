import SwiftUI

// MARK: - 1. 饮食「今日」分栏（对照 diet-v4-today.png）

struct DietTodayV4Tab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme

    let selectedDay: String
    @Binding var expandedMeals: Set<DietMeal>
    let onOpenAdd: (DietMeal) -> Void
    let onEditEntry: (MealEntry) -> Void

    @State private var dismissedSuggestionKeys: Set<String> = []
    @State private var undoCopiedToast: (meal: DietMeal, ids: [UUID], count: Int, kcal: Int)? = nil
    @State private var undoDismissTask: Task<Void, Never>? = nil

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
                        badgeLabel: badge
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

            if let toast = undoCopiedToast {
                undoCopyBanner(toast)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: undoCopiedToast != nil)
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
                                            Haptic.tap()
                                            onEditEntry(entry)
                                        },
                                        onDelete: {
                                            Haptic.tap()
                                            withAnimation(.snappy(duration: 0.2)) {
                                                store.deleteMealEntry(id: entry.id)
                                            }
                                        }
                                    )
                                    .equatable()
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

// MARK: - 总览卡（Equatable）

struct DietOverviewCard: View, Equatable {
    let eaten: Nutrition
    let target: DietDayTarget
    let badgeLabel: String?

    @Environment(\.colorScheme) private var scheme

    static func == (lhs: DietOverviewCard, rhs: DietOverviewCard) -> Bool {
        lhs.eaten == rhs.eaten && lhs.target == rhs.target && lhs.badgeLabel == rhs.badgeLabel
    }

    var body: some View {
        let goalK = max(1, target.kcal)
        let diffK = Int((goalK - eaten.kcal).rounded())
        let isOver = diffK < 0
        let ringProgress = isOver ? 1.0 : min(1.0, max(0.0, eaten.kcal / goalK))

        let pGoal = max(1, target.protein)
        let cGoal = max(1, target.carb)
        let fGoal = max(1, target.fat)
        let pRemain = Int((pGoal - eaten.protein).rounded())

        DietCard(cornerRadius: 28, padding: 18) {
            VStack(spacing: 16) {
                HStack(alignment: .center, spacing: 18) {
                    // 136pt 青色大圆环（线宽 14，圆头，无发光阴影）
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
                            if isOver {
                                Text(AppLang.isChinese ? "超了 \(-diffK)" : "+\(-diffK)")
                                    .font(.system(size: 23, weight: .bold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(Color(.systemRed))
                                    .minimumScaleFactor(0.75)
                                    .lineLimit(1)
                                Text(AppLang.isChinese ? "超出 kcal" : "over kcal")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color(.systemRed).opacity(0.85))
                            } else {
                                Text(verbatim: "\(diffK)")
                                    .font(.system(size: 32, weight: .bold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(.primary)
                                    .minimumScaleFactor(0.72)
                                    .lineLimit(1)
                                Text(AppLang.isChinese ? "还能吃 kcal" : "kcal left")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                    .frame(width: 136, height: 136)

                    // 右侧三行三大营养素
                    VStack(alignment: .leading, spacing: 11) {
                        // 蛋白（强调色）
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

                        // 碳水（主文字 75%）
                        macroLine(
                            label: AppLang.isChinese ? "碳水" : "Carbs",
                            current: eaten.carb,
                            goal: cGoal
                        )

                        // 脂肪（主文字 75%）
                        macroLine(
                            label: AppLang.isChinese ? "脂肪" : "Fat",
                            current: eaten.fat,
                            goal: fGoal
                        )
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
                    }
                }
            }
        }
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

    @State private var swipeX: CGFloat = 0

    static func == (lhs: DietMealDetailItemRow, rhs: DietMealDetailItemRow) -> Bool {
        lhs.entry == rhs.entry && lhs.photoFile == rhs.photoFile
    }

    private var portionLabel: String {
        if let u = entry.unitLabel, !u.isEmpty { return u }
        return "\(Int(entry.grams.rounded())) g"
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            if swipeX < -6 {
                Button(action: {
                    swipeX = 0
                    onDelete()
                }) {
                    Text(AppLang.isChinese ? "删除" : "Delete")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 34)
                        .background(Capsule().fill(Color(.systemRed)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
            }

            Button(action: {
                if swipeX < 0 {
                    withAnimation(.snappy) { swipeX = 0 }
                } else {
                    onTap()
                }
            }) {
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
            .offset(x: swipeX)
            .gesture(
                DragGesture(minimumDistance: 16, coordinateSpace: .local)
                    .onChanged { v in
                        guard abs(v.translation.width) > abs(v.translation.height) else { return }
                        if v.translation.width < 0 {
                            swipeX = max(-84, v.translation.width)
                        } else if swipeX < 0 {
                            swipeX = min(0, -84 + v.translation.width)
                        }
                    }
                    .onEnded { v in
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            swipeX = v.translation.width < -36 ? -84 : 0
                        }
                    }
            )
            .contextMenu {
                Button(role: .destructive, action: onDelete) {
                    Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
                }
            }
        }
    }
}
