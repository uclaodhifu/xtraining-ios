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
    let onOpenLibrary: () -> Void
    /// 长按「点一下就记」里的食物，先选份量
    let onOpenPick: (DietPickItem, DietMeal) -> Void

    @ObservedObject private var foodDB = FoodDatabase.shared
    @State private var breakdownMacro: DietMacro? = nil
    /// 进页面时排好，记的过程中不重排，免得手指下面的食物换了位置
    @State private var quickPicks: [DietPickItem] = []
    @State private var proteinPick: (id: String, protein: Int)? = nil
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

                    // 2. 点一下就记
                    if !quickPicks.isEmpty { quickCard }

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
        .task(id: quickKey) { refreshQuickPicks() }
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

    // MARK: - 点一下就记

    private var builder: DietPickBuilder { DietPickBuilder(store: store, db: foodDB) }

    private var quickKey: String { "\(selectedDay)|\(currentMeal.rawValue)|\(foodDB.items.count)" }

    private func refreshQuickPicks() {
        var picks: [DietPickItem] = []
        proteinPick = nil
        // 蛋白还差得多时，把最合适的常吃食物放第一个
        if isToday, let s = store.proteinSuggestion(on: selectedDay, meal: currentMeal),
           let item = store.frequentDietFoods(for: currentMeal).first(where: { $0.id == s.foodKey }) {
            let pick = builder.pick(history: item)
            picks.append(pick)
            proteinPick = (pick.id, Int(pick.per100.scaled(grams: pick.startGrams).protein.rounded()))
        }
        for pick in builder.usual(for: currentMeal, limit: 9) where !picks.contains(where: { !$0.keys.isDisjoint(with: pick.keys) }) {
            picks.append(pick)
        }
        quickPicks = Array(picks.prefix(8))
    }

    private var quickTitle: String {
        let meal = currentMeal.title
        if isToday { return AppLang.isChinese ? "点一下，记到\(meal)" : "Tap to log \(meal)" }
        let day = selectedDay == Day.add(store.todayProvider(), -1)
            ? (AppLang.isChinese ? "昨天" : "Yesterday")
            : Day.label(selectedDay)
        return AppLang.isChinese ? "点一下，记到\(day)\(meal)" : "Tap to log \(day) \(meal)"
    }

    private var quickCard: some View {
        let entries = entriesToday.filter { $0.meal == currentMeal }
        return DietCard(cornerRadius: 28, padding: 0) {
            VStack(spacing: 8) {
                CardTitle(
                    title: quickTitle,
                    actionTitle: AppLang.isChinese ? "全部食物" : "All foods",
                    identifier: "dietAllFoodsButton",
                    action: onOpenLibrary
                )
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(quickPicks) { pick in
                            let logged = entries.last(where: { pick.matches($0) })
                            DietQuickTile(
                                pick: pick,
                                slot: quickKey,
                                loggedText: logged.map { $0.unitLabel ?? "\(Int($0.grams.rounded())) g" },
                                proteinHint: logged == nil && proteinPick?.id == pick.id ? proteinPick?.protein : nil,
                                onTap: { quickLog(pick) }
                            )
                            .equatable()
                            .contextMenu {
                                Button {
                                    Haptic.tap()
                                    onOpenPick(pick, currentMeal)
                                } label: {
                                    Label(AppLang.isChinese ? "选几个再记" : "Choose amount", systemImage: "slider.horizontal.3")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 14)
        }
    }

    private func quickLog(_ pick: DietPickItem) {
        Haptic.success()
        let log = withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy(duration: 0.22)) {
            store.quickLog(pick, day: selectedDay, meal: currentMeal)
        }
        let amount = log.entry.unitLabel ?? "\(Int(log.entry.grams.rounded())) g"
        deleteUndo = UndoItem(message: AppLang.isChinese ? "已记\(pick.shortName) \(amount)" : "Logged \(pick.shortName), \(amount)") {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy(duration: 0.22)) {
                store.undoQuickLog(log)
            }
        }
    }

    /// 餐次那行：「鸡蛋 2 个、燕麦粥」，刚好 1 份的不写数量
    private func previewText(_ items: [MealEntry]) -> String {
        items.map { entry in
            let name = builder.shortName(entry.name)
            if let n = DietCount.parse(entry.unitLabel)?.n, n != 1 { return "\(name) \(entry.unitLabel ?? "")" }
            return name
        }
        .joined(separator: AppLang.isChinese ? "、" : ", ")
    }

    // MARK: - 四餐常驻大卡

    private var mealsCard: some View {
        let grouped = Dictionary(grouping: entriesToday, by: \.meal)
        let prevGrouped = Dictionary(grouping: yesterdayEntries, by: \.meal)

        return DietCard(cornerRadius: 28, padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(DietMeal.allCases.enumerated()), id: \.element.id) { idx, meal in
                    if idx > 0 {
                        GlassDivider(inset: 16)
                    }
                    let items = grouped[meal] ?? []
                    let prevItems = prevGrouped[meal] ?? []
                    let isExpanded = expandedMeals.contains(meal)
                    let isCurrentHighlight = isToday && items.isEmpty && meal == currentMeal
                    let thumbPairs: [DietThumbSpec] = items.prefix(3).map { entry in
                        DietThumbSpec(
                            name: entry.name,
                            photoFile: store.foodPhotoFile(foodId: entry.foodId, name: entry.name)
                        )
                    }
                    let totalKcal = Int(items.reduce(0.0) { $0 + $1.total.kcal }.rounded())
                    let prevKcal = Int(prevItems.reduce(0.0) { $0 + $1.total.kcal }.rounded())
                    let namesPreview = previewText(items)

                    VStack(spacing: 0) {
                        DietMealSummaryRow(
                            meal: meal,
                            day: selectedDay,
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

// MARK: - 「点一下就记」的一格

struct DietQuickTile: View, Equatable {
    let pick: DietPickItem
    /// 记到哪天哪餐；换了就要重画，不然点下去还记到原来那天
    let slot: String
    /// 这一餐已经记了多少，没记是 nil
    let loggedText: String?
    /// 补蛋白的建议，显示能补多少克
    let proteinHint: Int?
    let onTap: () -> Void

    @Environment(\.colorScheme) private var scheme

    static func == (lhs: DietQuickTile, rhs: DietQuickTile) -> Bool {
        lhs.pick == rhs.pick && lhs.slot == rhs.slot && lhs.loggedText == rhs.loggedText && lhs.proteinHint == rhs.proteinHint
    }

    /// 角标：「3 个」只显示 3，按克数记的显示对勾
    private var badge: String? { DietCount.parse(loggedText).map { DietCount.text($0.n) } }

    private var subtitle: String {
        if let loggedText { return AppLang.isChinese ? "已记 \(loggedText)" : loggedText }
        if let proteinHint { return AppLang.isChinese ? "补蛋白 \(proteinHint) g" : "+\(proteinHint) g protein" }
        return "\(pick.startText) · \(pick.startKcal)"
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 3) {
                FoodThumb(name: pick.name, alias: pick.alias, photoFile: pick.photoFile, size: 78, cornerRadius: 20)
                    .equatable()
                    .overlay(alignment: .bottomTrailing) { corner.offset(x: 4, y: 4) }
                    .padding(.bottom, 5)
                Text(verbatim: pick.shortName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: subtitle)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(loggedText == nil && proteinHint != nil ? Theme.accent : .secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: 86)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: "\(pick.shortName)，\(subtitle)"))
        .accessibilityHint(AppLang.isChinese ? "点一下记到这一餐" : "Logs to this meal")
        .accessibilityIdentifier("dietQuick_\(pick.builtinId ?? pick.name)")
    }

    private var corner: some View {
        let on = loggedText != nil
        return Group {
            if let badge {
                Text(verbatim: badge)
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, 6)
            } else {
                Image(systemName: on ? "checkmark" : "plus")
                    .font(.system(size: 12, weight: .bold))
            }
        }
        .foregroundStyle(on ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
        .frame(minWidth: 26, minHeight: 26)
        .background(Capsule().fill(on ? Theme.accent : (scheme == .dark ? Color(white: 0.25) : .white)))
    }
}

// MARK: - 四餐单行（Equatable）

struct DietThumbSpec: Equatable {
    let name: String
    let photoFile: String?
}

struct DietMealSummaryRow: View, Equatable {
    let meal: DietMeal
    let day: String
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
            && lhs.day == rhs.day
            && lhs.hasEntries == rhs.hasEntries
            && lhs.namesPreview == rhs.namesPreview
            && lhs.totalKcal == rhs.totalKcal
            && lhs.thumbs == rhs.thumbs
            && lhs.isCurrentHighlight == rhs.isCurrentHighlight
            && lhs.isExpanded == rhs.isExpanded
            && lhs.yesterdayCount == rhs.yesterdayCount
            && lhs.yesterdayKcal == rhs.yesterdayKcal
    }

    private var cardColor: Color {
        scheme == .dark ? Color(white: 0.11) : .white
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Button(action: onToggleExpand) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(meal.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                        if hasEntries {
                            Text(verbatim: "\(totalKcal) kcal")
                                .font(.system(size: 15))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dietMealRow_\(meal.rawValue)")

                if hasEntries {
                    Text(verbatim: namesPreview)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onToggleExpand)
                } else if yesterdayCount > 0 {
                    Button(action: onCopyYesterday) {
                        Text(
                            AppLang.isChinese
                                ? "照昨天记 · \(yesterdayCount) 样 \(yesterdayKcal) kcal"
                                : "Same as yesterday · \(yesterdayKcal) kcal"
                        )
                        .font(.system(size: 15, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dietCopyYesterday_\(meal.rawValue)")
                } else {
                    Text(AppLang.isChinese ? "还没记" : "Not logged")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
            }

            if !thumbs.isEmpty { thumbStack }

            Button(action: onTapPlus) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(isCurrentHighlight ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isCurrentHighlight ? Theme.accent : DietPalette.chipFill(scheme)))
                    .contentShape(Circle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(AppLang.isChinese ? "加到\(meal.title)" : "Add to \(meal.title)")
            .accessibilityIdentifier("dietMealPlus_\(meal.rawValue)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// 最多 3 张图叠放，用卡片底色描边隔开
    private var thumbStack: some View {
        HStack(spacing: -12) {
            ForEach(Array(thumbs.enumerated()), id: \.offset) { _, thumb in
                FoodThumb(name: thumb.name, photoFile: thumb.photoFile, size: 40, cornerRadius: 12)
                    .equatable()
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(cardColor))
            }
        }
        .accessibilityHidden(true)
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
