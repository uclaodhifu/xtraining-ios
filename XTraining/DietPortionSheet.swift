import SwiftUI

// MARK: - 餐盘临时条目 & 份量页输入模型

struct DietTrayItem: Identifiable, Equatable {
    let id: UUID
    let foodKey: String
    let foodId: UUID?
    let name: String
    let alias: String?
    let per100: Nutrition
    let grams: Double
    let unitName: String?
    let unitGrams: Double?
    let unitLabel: String?
    let photoFile: String?
    let source: String
    let meal: DietMeal
    let loggedAt: Date

    var total: Nutrition {
        per100.scaled(grams: grams)
    }

    init(
        id: UUID = UUID(),
        foodKey: String,
        foodId: UUID? = nil,
        name: String,
        alias: String? = nil,
        per100: Nutrition,
        grams: Double,
        unitName: String? = nil,
        unitGrams: Double? = nil,
        unitLabel: String? = nil,
        photoFile: String? = nil,
        source: String,
        meal: DietMeal,
        loggedAt: Date = Date()
    ) {
        self.id = id
        self.foodKey = foodKey
        self.foodId = foodId
        self.name = name
        self.alias = alias
        self.per100 = per100
        self.grams = max(1, grams)
        self.unitName = unitName
        self.unitGrams = unitGrams
        self.unitLabel = unitLabel
        self.photoFile = photoFile
        self.source = source
        self.meal = meal
        self.loggedAt = loggedAt
    }

    func toMealEntry(day: String) -> MealEntry {
        MealEntry(
            id: UUID(),
            day: day,
            meal: meal,
            name: name,
            grams: grams,
            total: total,
            foodId: foodId,
            source: source,
            createdAt: loggedAt,
            supplementId: nil,
            unitLabel: unitLabel
        )
    }
}

struct DietPortionSubject: Identifiable, Equatable {
    enum Mode: Equatable {
        case addToTray
        case editTrayItem(UUID)
        case editMealEntry(UUID)
    }

    let id = UUID()
    let mode: Mode
    let foodKey: String
    let foodId: UUID?
    let name: String
    let alias: String?
    let sourceLabel: String
    let per100: Nutrition
    let unitName: String?
    let unitGrams: Double?
    let lastGrams: Double?
    let initialGrams: Double
    let initialMeal: DietMeal
    let initialTime: Date
    let photoFile: String?
    let rawSource: String

    static func fromFood(
        _ food: FoodItem,
        lastPortion: LastPortion?,
        meal: DietMeal,
        mode: Mode = .addToTray
    ) -> DietPortionSubject {
        let key = DietFoodKey.make(foodId: food.id, name: food.name)
        let defaultG: Double = lastPortion?.grams ?? food.unitGrams ?? 100
        return DietPortionSubject(
            mode: mode,
            foodKey: key,
            foodId: food.id,
            name: food.name,
            alias: nil,
            sourceLabel: food.source,
            per100: food.per,
            unitName: food.unitName,
            unitGrams: food.unitGrams,
            lastGrams: lastPortion?.grams,
            initialGrams: max(1, defaultG.rounded()),
            initialMeal: meal,
            initialTime: Date(),
            photoFile: food.photoFile,
            rawSource: food.source
        )
    }

    static func fromBuiltin(
        _ bf: BuiltinFood,
        lastPortion: LastPortion?,
        meal: DietMeal,
        photoFile: String? = nil
    ) -> DietPortionSubject {
        let display = bf.displayName
        let key = DietFoodKey.make(foodId: nil, name: display)
        let defaultG: Double = lastPortion?.grams ?? bf.unitGrams ?? 100
        return DietPortionSubject(
            mode: .addToTray,
            foodKey: key,
            foodId: nil,
            name: display,
            alias: bf.alias?.joined(separator: " "),
            sourceLabel: AppLang.isChinese ? "常见食物" : "Common food",
            per100: bf.nutrition,
            unitName: bf.unit,
            unitGrams: bf.unitGrams,
            lastGrams: lastPortion?.grams,
            initialGrams: max(1, defaultG.rounded()),
            initialMeal: meal,
            initialTime: Date(),
            photoFile: photoFile,
            rawSource: AppLang.isChinese ? "常见食物" : "Common food"
        )
    }

    static func fromFrequent(
        _ item: DietFrequentItem,
        linkedFood: FoodItem?,
        meal: DietMeal
    ) -> DietPortionSubject {
        DietPortionSubject(
            mode: .addToTray,
            foodKey: item.id,
            foodId: item.foodId ?? linkedFood?.id,
            name: item.name,
            alias: nil,
            sourceLabel: linkedFood?.source ?? item.source,
            per100: linkedFood?.per ?? item.lastPer100,
            unitName: linkedFood?.unitName,
            unitGrams: linkedFood?.unitGrams,
            lastGrams: item.lastGrams,
            initialGrams: max(1, item.lastGrams.rounded()),
            initialMeal: meal,
            initialTime: Date(),
            photoFile: linkedFood?.photoFile,
            rawSource: item.source
        )
    }

    static func fromMealEntry(
        _ entry: MealEntry,
        linkedFood: FoodItem?,
        lastGrams: Double?
    ) -> DietPortionSubject {
        let per100: Nutrition = linkedFood?.per ?? (entry.grams > 0 ? entry.total.normalizedPer100(fromGrams: entry.grams) : entry.total)
        let key = DietFoodKey.make(foodId: entry.foodId, name: entry.name)
        return DietPortionSubject(
            mode: .editMealEntry(entry.id),
            foodKey: key,
            foodId: entry.foodId,
            name: entry.name,
            alias: nil,
            sourceLabel: entry.isFromSupplement ? (AppLang.isChinese ? "补剂柜" : "Supplements") : entry.source,
            per100: per100,
            unitName: linkedFood?.unitName,
            unitGrams: linkedFood?.unitGrams,
            lastGrams: lastGrams,
            initialGrams: max(1, entry.grams.rounded()),
            initialMeal: entry.meal,
            initialTime: entry.createdAt,
            photoFile: linkedFood?.photoFile,
            rawSource: entry.source
        )
    }

    static func fromTrayItem(_ item: DietTrayItem, lastGrams: Double?) -> DietPortionSubject {
        DietPortionSubject(
            mode: .editTrayItem(item.id),
            foodKey: item.foodKey,
            foodId: item.foodId,
            name: item.name,
            alias: item.alias,
            sourceLabel: item.source,
            per100: item.per100,
            unitName: item.unitName,
            unitGrams: item.unitGrams,
            lastGrams: lastGrams,
            initialGrams: max(1, item.grams.rounded()),
            initialMeal: item.meal,
            initialTime: item.loggedAt,
            photoFile: item.photoFile,
            rawSource: item.source
        )
    }
}

// MARK: - 3. 份量页（对照 diet-v4-portion.png）

struct DietPortionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let subject: DietPortionSubject
    let onConfirm: (DietTrayItem) -> Void

    @State private var grams: Int
    @State private var meal: DietMeal
    @State private var loggedAt: Date
    @State private var showTimePicker = false

    init(subject: DietPortionSubject, onConfirm: @escaping (DietTrayItem) -> Void) {
        self.subject = subject
        self.onConfirm = onConfirm
        _grams = State(initialValue: max(1, min(1000, Int(subject.initialGrams.rounded()))))
        _meal = State(initialValue: subject.initialMeal)
        _loggedAt = State(initialValue: subject.initialTime)
    }

    private var currentNutrition: Nutrition {
        subject.per100.scaled(grams: Double(grams))
    }

    private var primaryButtonTitle: String {
        switch subject.mode {
        case .addToTray:
            return AppLang.isChinese ? "放进餐盘" : "Add to Tray"
        case .editTrayItem, .editMealEntry:
            return AppLang.isChinese ? "保存" : "Save"
        }
    }

    private var presetOptions: [DietPortionPreset] {
        var list: [DietPortionPreset] = []
        let zh = AppLang.isChinese

        // 1. 100 g 常用
        list.append(DietPortionPreset(
            id: "common100",
            title: "100 g",
            subtitle: zh ? "常用" : "Std",
            grams: 100,
            unitLabel: nil
        ))

        // 2. 上次（没吃过则换 50 g）
        if let lg = subject.lastGrams, lg >= 1 {
            let lgInt = max(1, min(1000, Int(lg.rounded())))
            if lgInt != 100 {
                list.append(DietPortionPreset(
                    id: "last",
                    title: "\(lgInt) g",
                    subtitle: zh ? "上次" : "Last",
                    grams: lgInt,
                    unitLabel: nil
                ))
            } else {
                list[0] = DietPortionPreset(
                    id: "last100",
                    title: "100 g",
                    subtitle: zh ? "上次" : "Last",
                    grams: 100,
                    unitLabel: nil
                )
                list.append(DietPortionPreset(
                    id: "small50",
                    title: "50 g",
                    subtitle: zh ? "小份" : "Small",
                    grams: 50,
                    unitLabel: nil
                ))
            }
        } else {
            list.append(DietPortionPreset(
                id: "small50",
                title: "50 g",
                subtitle: zh ? "小份" : "Small",
                grams: 50,
                unitLabel: nil
            ))
        }

        // 3. 1 个单位（有 unitName 和 unitGrams 时显示）
        if let uName = subject.unitName, !uName.isEmpty,
           let uGrams = subject.unitGrams, uGrams >= 1 {
            let ugInt = max(1, min(1000, Int(uGrams.rounded())))
            list.append(DietPortionPreset(
                id: "unit",
                title: "1 \(uName)",
                subtitle: zh ? "约 \(ugInt) g" : "~\(ugInt) g",
                grams: ugInt,
                unitLabel: "1 \(uName)"
            ))
        } else if !list.contains(where: { $0.grams == 150 }) {
            list.append(DietPortionPreset(
                id: "mid150",
                title: "150 g",
                subtitle: zh ? "中份" : "Med",
                grams: 150,
                unitLabel: nil
            ))
        }

        // 4. 200 g 大份（如已占则用 250 g）
        let largeG = list.contains(where: { $0.grams == 200 }) ? 250 : 200
        list.append(DietPortionPreset(
            id: "large",
            title: "\(largeG) g",
            subtitle: zh ? "大份" : "Large",
            grams: largeG,
            unitLabel: nil
        ))

        return Array(list.prefix(4))
    }

    private var timeText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: loggedAt)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            DietAmbientBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    topBar

                    // 顶部食物大插画 / 照片（88×88 圆角 26）
                    VStack(spacing: 12) {
                        FoodThumb(
                            name: subject.name,
                            alias: subject.alias,
                            photoFile: subject.photoFile,
                            size: 88,
                            cornerRadius: 26
                        )
                        .equatable()

                        Text(
                            AppLang.isChinese
                                ? "\(subject.sourceLabel) · 每 100 g \(Int(subject.per100.kcal.rounded())) kcal"
                                : "\(subject.sourceLabel) · \(Int(subject.per100.kcal.rounded())) kcal / 100 g"
                        )
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)

                    // 大数字热量（56pt 粗体 + 单位灰）
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int(currentNutrition.kcal.rounded()))")
                            .font(.system(size: 56, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(.primary)
                        Text(verbatim: "kcal")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .animation(.snappy(duration: 0.18), value: Int(currentNutrition.kcal.rounded()))

                    // 三栏营养卡
                    DietCard(cornerRadius: 24, padding: 14) {
                        HStack(spacing: 0) {
                            macroColumn(
                                title: AppLang.isChinese ? "蛋白质" : "Protein",
                                value: currentNutrition.protein
                            )
                            verticalRule
                            macroColumn(
                                title: AppLang.isChinese ? "碳水" : "Carbs",
                                value: currentNutrition.carb
                            )
                            verticalRule
                            macroColumn(
                                title: AppLang.isChinese ? "脂肪" : "Fat",
                                value: currentNutrition.fat
                            )
                        }
                    }

                    // 4 个份量按钮（Equatable）
                    HStack(spacing: 8) {
                        ForEach(presetOptions) { preset in
                            DietPortionPresetButton(
                                title: preset.title,
                                subtitle: preset.subtitle,
                                selected: grams == preset.grams
                            ) {
                                Haptic.tap(.light)
                                withAnimation(.snappy(duration: 0.2)) {
                                    grams = preset.grams
                                }
                            }
                            .equatable()
                        }
                    }

                    // 横向 Canvas 刻度尺
                    DietGramsRuler(grams: $grams)
                        .frame(height: 76)

                    // 记到 + 时间卡片
                    DietCard(cornerRadius: 24, padding: 0) {
                        VStack(spacing: 0) {
                            HStack {
                                Text(AppLang.isChinese ? "记到" : "Meal")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Menu {
                                    ForEach(DietMeal.allCases) { m in
                                        Button {
                                            Haptic.tap()
                                            meal = m
                                        } label: {
                                            if m == meal {
                                                Label(m.title, systemImage: "checkmark")
                                            } else {
                                                Text(m.title)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(meal.title)
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundStyle(.secondary)
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .tint(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 15)

                            GlassDivider(inset: 16)

                            Button {
                                Haptic.tap()
                                withAnimation(.snappy(duration: 0.2)) {
                                    showTimePicker.toggle()
                                }
                            } label: {
                                HStack {
                                    Text(AppLang.isChinese ? "时间" : "Time")
                                        .font(.system(size: 16))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    HStack(spacing: 5) {
                                        Image(systemName: "clock")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.secondary)
                                        Text(timeText)
                                            .font(.system(size: 16, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 15)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showTimePicker {
                                GlassDivider(inset: 16)
                                DatePicker(
                                    "",
                                    selection: $loggedAt,
                                    displayedComponents: .hourAndMinute
                                )
                                .datePickerStyle(.wheel)
                                .labelsHidden()
                                .frame(height: 128)
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 116)
            }

            // 底部浮动真玻璃条 + 整宽粉色按钮
            bottomBar
        }
        .trackPerfPage("饮食-份量")
    }

    private var topBar: some View {
        ZStack {
            HStack {
                GlassCircleButton(systemName: "xmark", size: 40, iconSize: 15) {
                    Haptic.tap()
                    dismiss()
                }
                .accessibilityIdentifier("portionCloseButton")
                Spacer()
            }
            Text(subject.name)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.horizontal, 52)
        }
        .padding(.top, 6)
    }

    private var verticalRule: some View {
        Rectangle()
            .fill(scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
            .frame(width: 0.5, height: 36)
    }

    private func macroColumn(title: String, value: Double) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value == value.rounded() ? "\(Int(value.rounded()))" : DietFmt.oneDecimal(value))
                    .font(.system(size: 20, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                Text(verbatim: "g")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var bottomBar: some View {
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        return VStack(spacing: 0) {
            DietAccentPillButton(title: primaryButtonTitle, height: 52) {
                Haptic.success()
                let matchedPreset = presetOptions.first(where: { $0.grams == grams })
                let itemId: UUID = {
                    if case .editTrayItem(let existingId) = subject.mode { return existingId }
                    return UUID()
                }()
                let result = DietTrayItem(
                    id: itemId,
                    foodKey: subject.foodKey,
                    foodId: subject.foodId,
                    name: subject.name,
                    alias: subject.alias,
                    per100: subject.per100,
                    grams: Double(grams),
                    unitName: subject.unitName,
                    unitGrams: subject.unitGrams,
                    unitLabel: matchedPreset?.unitLabel,
                    photoFile: subject.photoFile,
                    source: subject.rawSource,
                    meal: meal,
                    loggedAt: loggedAt
                )
                onConfirm(result)
                dismiss()
            }
            .accessibilityIdentifier("portionConfirmButton")
        }
        .padding(10)
        .glassSurface(in: shape)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

private struct DietPortionPreset: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let grams: Int
    let unitLabel: String?
}

/// Equatable 份量预设按钮（避免拖动刻度尺时未改变选中态的按钮重算）
struct DietPortionPresetButton: View, Equatable {
    let title: String
    let subtitle: String
    let selected: Bool
    let action: () -> Void

    static func == (lhs: DietPortionPresetButton, rhs: DietPortionPresetButton) -> Bool {
        lhs.title == rhs.title && lhs.subtitle == rhs.subtitle && lhs.selected == rhs.selected
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .opacity(selected ? 0.9 : 0.65)
            }
            .foregroundStyle(selected ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background {
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                if selected {
                    shape
                        .fill(Theme.accent)
                        .shadow(color: Theme.accent.opacity(0.28), radius: 10, x: 0, y: 5)
                } else {
                    Color.clear.dietCardSurface(cornerRadius: 18, shadowEnabled: false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScale())
    }
}

// MARK: - 横向 Canvas 刻度尺（单张 Canvas 一次画完，每 1g 细格、每 5g 长格、每 5g 轻震、中间粉色竖针、两边渐隐）

struct DietGramsRuler: View {
    @Binding var grams: Int
    var minGrams: Int = 5
    var maxGrams: Int = 1000

    @Environment(\.colorScheme) private var scheme
    @State private var lastHapticStep: Int = -1
    @State private var dragStartGrams: Int? = nil

    private let stepWidth: CGFloat = 10

    var body: some View {
        if #available(iOS 18.0, *) {
            DietGramsRulerScrollIOS18(
                grams: $grams,
                minGrams: minGrams,
                maxGrams: maxGrams,
                stepWidth: stepWidth
            )
        } else {
            legacyCanvasRuler
        }
    }

    private var legacyCanvasRuler: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .top) {
                Canvas { ctx, size in
                    DietRulerPainter.draw(
                        in: &ctx,
                        size: size,
                        centerGrams: Double(grams),
                        minGrams: minGrams,
                        maxGrams: maxGrams,
                        stepWidth: stepWidth,
                        isDark: scheme == .dark
                    )
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.14),
                            .init(color: .black, location: 0.86),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

                centerIndicator
            }
            .frame(width: w, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if dragStartGrams == nil {
                            dragStartGrams = grams
                            lastHapticStep = grams / 5
                        }
                        let start = dragStartGrams ?? grams
                        let delta = Int((-value.translation.width / stepWidth).rounded())
                        let next = max(minGrams, min(maxGrams, start + delta))
                        if next != grams {
                            grams = next
                            let step5 = next / 5
                            if step5 != lastHapticStep {
                                lastHapticStep = step5
                                Haptic.tap(.light)
                            }
                        }
                    }
                    .onEnded { _ in
                        dragStartGrams = nil
                    }
            )
        }
    }

    private var centerIndicator: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(Theme.accent)
                .frame(width: 3, height: 42)
                .shadow(color: Theme.accent.opacity(0.35), radius: 4, x: 0, y: 0)
            Text("\(grams) g")
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .allowsHitTesting(false)
    }
}

@available(iOS 18.0, *)
private struct DietGramsRulerScrollIOS18: View {
    @Binding var grams: Int
    let minGrams: Int
    let maxGrams: Int
    let stepWidth: CGFloat

    @Environment(\.colorScheme) private var scheme
    @State private var scrollPos = ScrollPosition(edge: .leading)
    @State private var isProgrammatic = false
    @State private var isUserScrolling = false
    @State private var lastHapticStep: Int = -1
    @State private var didInitScroll = false

    private var totalTrackWidth: CGFloat {
        CGFloat(maxGrams - minGrams) * stepWidth
    }

    var body: some View {
        GeometryReader { geo in
            let halfW = geo.size.width / 2
            ZStack(alignment: .top) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Canvas { ctx, size in
                        DietRulerPainter.drawFullStrip(
                            in: &ctx,
                            size: size,
                            leadingInset: halfW,
                            minGrams: minGrams,
                            maxGrams: maxGrams,
                            stepWidth: stepWidth,
                            selectedGrams: grams,
                            isDark: scheme == .dark
                        )
                    }
                    .frame(width: totalTrackWidth + geo.size.width, height: 74)
                }
                .scrollPosition($scrollPos)
                .onScrollGeometryChange(for: CGFloat.self) { g in
                    g.contentOffset.x + g.contentInsets.leading
                } action: { _, offsetX in
                    guard didInitScroll, !isProgrammatic else { return }
                    let raw = Double(offsetX / stepWidth) + Double(minGrams)
                    let next = max(minGrams, min(maxGrams, Int(raw.rounded())))
                    if next != grams {
                        grams = next
                        let step5 = next / 5
                        if step5 != lastHapticStep {
                            lastHapticStep = step5
                            Haptic.tap(.light)
                        }
                    }
                }
                .onScrollPhaseChange { _, newPhase in
                    isUserScrolling = (newPhase != .idle)
                    if newPhase == .idle {
                        let snappedX = CGFloat(grams - minGrams) * stepWidth
                        isProgrammatic = true
                        scrollPos.scrollTo(x: snappedX)
                        DispatchQueue.main.async { isProgrammatic = false }
                    }
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.14),
                            .init(color: .black, location: 0.86),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

                // 中央固定粉色竖针 + 当前值
                VStack(spacing: 6) {
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: 3, height: 42)
                        .shadow(color: Theme.accent.opacity(0.35), radius: 4, x: 0, y: 0)
                    Text("\(grams) g")
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                .allowsHitTesting(false)
            }
            .onAppear {
                guard !didInitScroll else { return }
                let targetX = CGFloat(grams - minGrams) * stepWidth
                lastHapticStep = grams / 5
                isProgrammatic = true
                scrollPos.scrollTo(x: targetX)
                DispatchQueue.main.async {
                    didInitScroll = true
                    isProgrammatic = false
                }
            }
            .onChange(of: grams) { _, newValue in
                let targetX = CGFloat(newValue - minGrams) * stepWidth
                if !isProgrammatic && !isUserScrolling {
                    lastHapticStep = newValue / 5
                    isProgrammatic = true
                    withAnimation(.snappy(duration: 0.22)) {
                        scrollPos.scrollTo(x: targetX)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        isProgrammatic = false
                    }
                }
            }
        }
    }
}

private enum DietRulerPainter {
    /// 静态窗口绘制（iOS 17 兜底）
    static func draw(
        in ctx: inout GraphicsContext,
        size: CGSize,
        centerGrams: Double,
        minGrams: Int,
        maxGrams: Int,
        stepWidth: CGFloat,
        isDark: Bool
    ) {
        let midX = size.width / 2
        let visibleSpan = Int(ceil(size.width / stepWidth / 2)) + 2
        let start = max(minGrams, Int(centerGrams) - visibleSpan)
        let end = min(maxGrams, Int(centerGrams) + visibleSpan)
        for g in start...end {
            let x = midX + CGFloat(Double(g) - centerGrams) * stepWidth
            drawTick(in: &ctx, x: x, g: g, selectedGrams: Int(centerGrams.rounded()), isDark: isDark)
        }
    }

    /// 完整条带绘制（iOS 18+ ScrollView 单 Canvas）
    static func drawFullStrip(
        in ctx: inout GraphicsContext,
        size: CGSize,
        leadingInset: CGFloat,
        minGrams: Int,
        maxGrams: Int,
        stepWidth: CGFloat,
        selectedGrams: Int,
        isDark: Bool
    ) {
        let _ = size
        for g in minGrams...maxGrams {
            let x = leadingInset + CGFloat(g - minGrams) * stepWidth
            drawTick(in: &ctx, x: x, g: g, selectedGrams: selectedGrams, isDark: isDark)
        }
    }

    private static func drawTick(
        in ctx: inout GraphicsContext,
        x: CGFloat,
        g: Int,
        selectedGrams: Int,
        isDark: Bool
    ) {
        let isTen = (g % 10 == 0)
        let isFive = (g % 5 == 0)
        let tickH: CGFloat = isTen ? 30 : (isFive ? 20 : 12)
        let tickW: CGFloat = isTen ? 1.8 : 1.1
        let yTop: CGFloat = 6
        let alpha: Double = isTen ? (isDark ? 0.55 : 0.42) : (isFive ? (isDark ? 0.32 : 0.25) : (isDark ? 0.18 : 0.15))
        let color = (isDark ? Color.white : Color.black).opacity(alpha)

        let rect = CGRect(x: x - tickW / 2, y: yTop, width: tickW, height: tickH)
        ctx.fill(Path(roundedRect: rect, cornerRadius: tickW / 2), with: .color(color))

        // 每 10g 在下方画刻字，避开中央当前值附近 ±4g 防止文字重叠
        if isTen && abs(g - selectedGrams) >= 5 {
            let text = Text("\(g)")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle((isDark ? Color.white : Color.black).opacity(0.45))
            ctx.draw(text, at: CGPoint(x: x, y: 54), anchor: .center)
        }
    }
}
