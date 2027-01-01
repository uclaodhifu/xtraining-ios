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
        /// 不经过餐盘，确认后直接记
        case logNow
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
    var builtinId: String? = nil
    var variants: [DietPickVariant] = []
}

// MARK: - 3. 份量页（先选几个，想更准再按克数填）

struct DietPortionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let subject: DietPortionSubject
    let onConfirm: (DietTrayItem) -> Void

    /// 换做法时一起变的部分
    private struct Choice: Equatable {
        var builtinId: String?
        var foodKey: String
        var name: String
        var alias: String?
        var per100: Nutrition
        var unitName: String?
        var unitGrams: Double?
    }

    @State private var choice: Choice
    @State private var grams: Double
    @State private var byGrams: Bool
    @State private var meal: DietMeal
    @State private var loggedAt: Date
    @State private var showTimePicker = false

    init(subject: DietPortionSubject, onConfirm: @escaping (DietTrayItem) -> Void) {
        self.subject = subject
        self.onConfirm = onConfirm
        let g = max(1, min(DietCount.maxGrams, subject.initialGrams))
        _choice = State(initialValue: Choice(
            builtinId: subject.builtinId,
            foodKey: subject.foodKey,
            name: subject.name,
            alias: subject.alias,
            per100: subject.per100,
            unitName: subject.unitName,
            unitGrams: subject.unitGrams
        ))
        _grams = State(initialValue: g)
        _byGrams = State(initialValue: subject.unitName == nil || DietCount.count(grams: g, unitGrams: subject.unitGrams) == nil)
        _meal = State(initialValue: subject.initialMeal)
        _loggedAt = State(initialValue: subject.initialTime)
    }

    private var hasUnit: Bool {
        !(choice.unitName ?? "").isEmpty && (choice.unitGrams ?? 0) > 0
    }

    private var unitText: String { DietUnit.display(choice.unitName ?? "") }

    private var count: Double? {
        byGrams ? nil : DietCount.count(grams: grams, unitGrams: choice.unitGrams)
    }

    private var currentNutrition: Nutrition { choice.per100.scaled(grams: grams) }

    private var wholeGrams: Int { Int(grams.rounded()) }

    private var gramsBinding: Binding<Int> {
        Binding(get: { wholeGrams }, set: { grams = Double($0) })
    }

    private var title: String {
        if let id = choice.builtinId, let common = DietCommonFoods.byFoodId[id] { return common.title }
        return choice.name
    }

    private var spring: Animation {
        Motion.reduce ? .easeOut(duration: 0.16) : .snappy(duration: 0.22)
    }

    private var primaryButtonTitle: String {
        switch subject.mode {
        case .addToTray:
            return AppLang.isChinese ? "放进餐盘" : "Add to Tray"
        case .logNow:
            return AppLang.isChinese ? "记入\(meal.title)" : "Log \(meal.title)"
        case .editTrayItem, .editMealEntry:
            return AppLang.isChinese ? "保存" : "Save"
        }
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
                VStack(spacing: 14) {
                    topBar
                    hero
                    kcalHeader

                    if byGrams {
                        gramsSection
                    } else {
                        countCard
                        if let sizes = sizeOptions { sizeCard(sizes) }
                    }
                    if !subject.variants.isEmpty { variantCard }
                    if hasUnit { modeRow }
                    macroCard
                    mealTimeCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 116)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }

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
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.horizontal, 52)
        }
        .padding(.top, 6)
    }

    // MARK: 顶部图：选几个就画几个

    private var artName: String {
        // 数个数时画单个鸡蛋，不画一对
        if let id = choice.builtinId, DietCommonFoods.sized.contains(id) { return "foodart_egg1" }
        return FoodArt.assetName(for: choice.name, alias: choice.alias)
    }

    @ViewBuilder
    private var hero: some View {
        if let photo = subject.photoFile, !photo.isEmpty {
            FoodThumb(name: choice.name, alias: choice.alias, photoFile: photo, size: 104, cornerRadius: 28)
                .equatable()
                .frame(height: 112)
        } else if let n = count, n <= 5 {
            let whole = Int(n)
            let hasHalf = n > Double(whole)
            let shown = whole + (hasHalf ? 1 : 0)
            let size: CGFloat = shown <= 2 ? 112 : (shown == 3 ? 100 : (shown == 4 ? 80 : 66))
            HStack(spacing: 0) {
                ForEach(0..<whole, id: \.self) { _ in
                    art(size: size)
                        .transition(Motion.reduce ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                }
                if hasHalf {
                    art(size: size)
                        .frame(width: size / 2, alignment: .leading)
                        .clipped()
                        .transition(.opacity)
                }
            }
            .frame(height: 112)
            .accessibilityHidden(true)
        } else {
            HStack(spacing: 8) {
                art(size: 104)
                if let n = count {
                    Text(verbatim: "×\(DietCount.text(n))")
                        .font(.system(size: 24, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 112)
            .accessibilityHidden(true)
        }
    }

    private func art(size: CGFloat) -> some View {
        Image(artName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }

    private var kcalHeader: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(Int(currentNutrition.kcal.rounded()))")
                    .font(.system(size: 52, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("portionKcal")
                Text(verbatim: "kcal")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: subline)
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private var subline: String {
        if let n = count, let unit = choice.unitName {
            let label = DietCount.label(n, unit: unit)
            return AppLang.isChinese ? "\(label)约 \(wholeGrams) g" : "\(label), about \(wholeGrams) g"
        }
        let k = Int(choice.per100.kcal.rounded())
        return AppLang.isChinese ? "\(wholeGrams) g，每 100 g \(k) kcal" : "\(wholeGrams) g, \(k) kcal per 100 g"
    }

    // MARK: 个数

    private var countCard: some View {
        let ug = choice.unitGrams ?? 1
        let step = DietCount.step(unitGrams: ug)
        let n = count ?? step
        let quick: [Double] = step == 1 ? [1, 2, 3, 4, 5] : [0.5, 1, 1.5, 2]
        return DietCard(cornerRadius: 28, padding: 16) {
            VStack(spacing: 14) {
                HStack {
                    stepButton("minus", enabled: n > step, id: "portionMinusButton") { setCount(n - step) }
                    Spacer(minLength: 8)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: DietCount.text(n))
                            .font(.system(size: 44, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(verbatim: unitText)
                            .font(.system(size: 20, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    stepButton("plus", enabled: (n + step) * ug <= DietCount.maxGrams, id: "portionPlusButton") { setCount(n + step) }
                }
                HStack(spacing: 8) {
                    ForEach(quick, id: \.self) { value in
                        optionButton(title: quickTitle(value), subtitle: nil, selected: abs(value - n) < 0.01) {
                            setCount(value)
                        }
                        .accessibilityIdentifier("portionCount_\(DietCount.text(value))")
                    }
                }
            }
        }
    }

    private func quickTitle(_ value: Double) -> String {
        if DietCount.step(unitGrams: choice.unitGrams ?? 1) == 1 { return DietCount.text(value) }
        if value == 0.5 { return AppLang.isChinese ? "半\(unitText)" : "½" }
        return AppLang.isChinese ? "\(DietCount.text(value)) \(unitText)" : DietCount.text(value)
    }

    private func setCount(_ n: Double) {
        guard let ug = choice.unitGrams, n > 0, n * ug <= DietCount.maxGrams else { return }
        Haptic.tap(.light)
        withAnimation(spring) { grams = n * ug }
    }

    private func stepButton(_ icon: String, enabled: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.4))
                .frame(width: 60, height: 60)
                .background(Circle().fill(DietPalette.chipFill(scheme)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .accessibilityLabel(icon == "plus" ? (AppLang.isChinese ? "加" : "More") : (AppLang.isChinese ? "减" : "Less"))
        .accessibilityIdentifier(id)
    }

    private func optionButton(title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 2) {
                Text(verbatim: title)
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .frame(height: subtitle == nil ? 44 : 54)
            .background(shape.fill(selected ? HomeChipColor.nutrition.opacity(0.12) : DietPalette.chipFill(scheme)))
            .overlay(shape.strokeBorder(selected ? HomeChipColor.nutrition : Color.clear, lineWidth: 1.5))
            .contentShape(shape)
        }
        .buttonStyle(PressScale())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: 个头（鸡蛋）

    private struct SizeOption: Identifiable {
        let id: String
        let title: String
        let grams: Double
    }

    private var sizeOptions: [SizeOption]? {
        guard let id = choice.builtinId, DietCommonFoods.sized.contains(id),
              let base = subject.variants.first(where: { $0.id == id })?.food.unitGrams else { return nil }
        let zh = AppLang.isChinese
        return [
            SizeOption(id: "s", title: zh ? "小" : "Small", grams: base * 0.8),
            SizeOption(id: "m", title: zh ? "中" : "Medium", grams: base),
            SizeOption(id: "l", title: zh ? "大" : "Large", grams: base * 1.2),
        ]
    }

    private func sizeCard(_ sizes: [SizeOption]) -> some View {
        DietCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: AppLang.isChinese ? "个头" : "Size")
                HStack(spacing: 8) {
                    ForEach(sizes) { option in
                        optionButton(
                            title: option.title,
                            subtitle: "\(Int(option.grams.rounded())) g",
                            selected: abs((choice.unitGrams ?? 0) - option.grams) < 0.6
                        ) {
                            let n = count ?? 1
                            Haptic.tap(.light)
                            withAnimation(spring) {
                                choice.unitGrams = option.grams
                                grams = n * option.grams
                            }
                        }
                        .accessibilityIdentifier("portionSize_\(option.id)")
                    }
                }
            }
        }
    }

    // MARK: 做法

    private var variantCard: some View {
        DietCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: AppLang.isChinese ? "种类和做法" : "Type")
                HStack(spacing: 8) {
                    ForEach(subject.variants) { variant in
                        optionButton(
                            title: variant.label,
                            subtitle: "\(Int(variant.food.kcal.rounded())) kcal",
                            selected: choice.builtinId == variant.id
                        ) {
                            select(variant)
                        }
                        .accessibilityIdentifier("portionVariant_\(variant.id)")
                    }
                }
                Text(AppLang.isChinese ? "每 100 g 的热量" : "Calories per 100 g")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 换做法：个数不变，名称、营养、单位一起换
    private func select(_ variant: DietPickVariant) {
        guard choice.builtinId != variant.id else { return }
        Haptic.tap(.light)
        let n = count
        // 鸡蛋选过大小的，换做法后保持同样的个头
        var factor = 1.0
        if let id = choice.builtinId, DietCommonFoods.sized.contains(id),
           let base = subject.variants.first(where: { $0.id == id })?.food.unitGrams, base > 0,
           let ug = choice.unitGrams {
            factor = ug / base
        }
        let unitGrams = variant.food.unitGrams.map { $0 * factor }
        withAnimation(spring) {
            choice = Choice(
                builtinId: variant.id,
                foodKey: variant.foodKey,
                name: variant.food.displayName,
                alias: variant.food.alias?.joined(separator: " "),
                per100: variant.food.nutrition,
                unitName: variant.food.unit,
                unitGrams: unitGrams
            )
            if let n {
                if let unitGrams {
                    let step = DietCount.step(unitGrams: unitGrams)
                    let maxCount = (DietCount.maxGrams / unitGrams / step).rounded(.down) * step
                    grams = min(max(step, (n / step).rounded() * step), maxCount) * unitGrams
                } else {
                    byGrams = true
                }
            }
        }
    }

    // MARK: 按克数填

    private var modeRow: some View {
        HStack {
            Text(byGrams
                ? (AppLang.isChinese ? "不想称重" : "No scale?")
                : (AppLang.isChinese ? "想更准" : "More precise"))
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                Haptic.tap()
                withAnimation(spring) {
                    if byGrams, let ug = choice.unitGrams {
                        let step = DietCount.step(unitGrams: ug)
                        grams = max(step, (grams / ug / step).rounded() * step) * ug
                    }
                    byGrams.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    Text(byGrams
                        ? (AppLang.isChinese ? "按\(unitText)选" : "Pick by \(unitText)")
                        : (AppLang.isChinese ? "按克数填" : "Enter grams"))
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(HomeChipColor.nutrition)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("portionModeButton")
        }
        .padding(.horizontal, 4)
    }

    private var presetOptions: [DietPortionPreset] {
        let zh = AppLang.isChinese
        var list: [DietPortionPreset] = []
        func add(_ grams: Int, _ subtitle: String) {
            guard list.count < 4, !list.contains(where: { $0.grams == grams }) else { return }
            list.append(DietPortionPreset(grams: grams, subtitle: subtitle))
        }
        if let last = subject.lastGrams, last >= 5 {
            add(min(1000, Int(last.rounded())), zh ? "上次" : "Last")
        }
        add(50, zh ? "小份" : "Small")
        add(100, zh ? "常用" : "Std")
        add(150, zh ? "中份" : "Med")
        add(200, zh ? "大份" : "Large")
        return list.sorted { $0.grams < $1.grams }
    }

    private var gramsSection: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(presetOptions) { preset in
                    optionButton(title: "\(preset.grams) g", subtitle: preset.subtitle, selected: wholeGrams == preset.grams) {
                        Haptic.tap(.light)
                        withAnimation(spring) { grams = Double(preset.grams) }
                    }
                }
            }
            DietGramsRuler(grams: gramsBinding)
                .frame(height: 76)
        }
    }

    // MARK: 营养、餐次、时间

    private var macroCard: some View {
        DietCard(cornerRadius: 28, padding: 16) {
            HStack(spacing: 0) {
                macroColumn(title: AppLang.isChinese ? "蛋白" : "Protein", value: currentNutrition.protein)
                verticalRule
                macroColumn(title: AppLang.isChinese ? "碳水" : "Carbs", value: currentNutrition.carb)
                verticalRule
                macroColumn(title: AppLang.isChinese ? "脂肪" : "Fat", value: currentNutrition.fat)
            }
        }
    }

    private var mealTimeCard: some View {
        DietCard(cornerRadius: 28, padding: 0) {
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
        return DietAccentPillButton(title: primaryButtonTitle, height: 52, action: confirm)
            .accessibilityIdentifier("portionConfirmButton")
            .padding(10)
            .glassSurface(in: shape)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
    }

    private func confirm() {
        Haptic.success()
        let itemId: UUID = {
            if case .editTrayItem(let existing) = subject.mode { return existing }
            return UUID()
        }()
        let label: String? = byGrams
            ? nil
            : DietCount.unitLabel(grams: grams, unit: choice.unitName, unitGrams: choice.unitGrams)
        onConfirm(DietTrayItem(
            id: itemId,
            foodKey: choice.foodKey,
            foodId: subject.foodId,
            name: choice.name,
            alias: choice.alias,
            per100: choice.per100,
            grams: grams,
            unitName: choice.unitName,
            unitGrams: choice.unitGrams,
            unitLabel: label,
            photoFile: subject.photoFile,
            source: subject.rawSource,
            meal: meal,
            loggedAt: loggedAt
        ))
        dismiss()
    }
}

private struct DietPortionPreset: Identifiable, Equatable {
    let grams: Int
    let subtitle: String
    var id: Int { grams }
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
                .fill(HomeChipColor.nutrition)
                .frame(width: 3, height: 42)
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
                        .fill(HomeChipColor.nutrition)
                        .frame(width: 3, height: 42)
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
