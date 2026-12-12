import SwiftUI
import Charts
import PhotosUI
import UIKit

// MARK: - 辅助弹窗：只记热量 / 餐盘清单 / 从食物库加入当前餐 / 核对修改导入项

struct DietQuickKcalSheet: View {
    @Environment(\.dismiss) private var dismiss

    let meal: DietMeal
    let onAdd: (DietTrayItem) -> Void

    @State private var name: String = ""
    @State private var kcalText: String = ""
    @State private var proteinText: String = ""
    @State private var carbText: String = ""
    @State private var fatText: String = ""
    @FocusState private var kcalFocused: Bool

    private var kcalValue: Double? {
        guard let v = DietNumberParse.parse(kcalText), v > 0 else { return nil }
        return v.rounded()
    }

    var body: some View {
        ZStack {
            DietAmbientBackground()
            VStack(spacing: 16) {
                HStack {
                    GlassCircleButton(systemName: "xmark", size: 38, iconSize: 14) { dismiss() }
                    Spacer()
                    Text(AppLang.isChinese ? "只记热量" : "Quick Calories")
                        .font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Color.clear.frame(width: 38, height: 38)
                }

                DietCard(cornerRadius: 24, padding: 0) {
                    VStack(spacing: 0) {
                        inputRow(
                            label: AppLang.isChinese ? "热量（必填）" : "Calories (Required)",
                            placeholder: "kcal",
                            text: $kcalText,
                            keyboard: .decimalPad
                        )
                        .focused($kcalFocused)
                        GlassDivider(inset: 16)
                        inputRow(
                            label: AppLang.isChinese ? "名称（选填）" : "Name (Optional)",
                            placeholder: AppLang.isChinese ? "快速记录" : "Quick Entry",
                            text: $name,
                            keyboard: .default
                        )
                        GlassDivider(inset: 16)
                        inputRow(
                            label: AppLang.isChinese ? "蛋白质 g（选填）" : "Protein g",
                            placeholder: "0",
                            text: $proteinText,
                            keyboard: .decimalPad
                        )
                        GlassDivider(inset: 16)
                        inputRow(
                            label: AppLang.isChinese ? "碳水 g（选填）" : "Carbs g",
                            placeholder: "0",
                            text: $carbText,
                            keyboard: .decimalPad
                        )
                        GlassDivider(inset: 16)
                        inputRow(
                            label: AppLang.isChinese ? "脂肪 g（选填）" : "Fat g",
                            placeholder: "0",
                            text: $fatText,
                            keyboard: .decimalPad
                        )
                    }
                }

                Spacer(minLength: 4)

                DietAccentPillButton(
                    title: AppLang.isChinese ? "放进餐盘" : "Add to Tray",
                    disabled: kcalValue == nil
                ) {
                    guard let k = kcalValue else { return }
                    let p = max(0, DietNumberParse.parse(proteinText) ?? 0)
                    let c = max(0, DietNumberParse.parse(carbText) ?? 0)
                    let f = max(0, DietNumberParse.parse(fatText) ?? 0)
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalName = trimmedName.isEmpty ? (AppLang.isChinese ? "快速记录" : "Quick Entry") : trimmedName
                    let nut = Nutrition(kcal: k, protein: p, fat: f, carb: c)
                    let item = DietTrayItem(
                        foodKey: "quick:\(UUID().uuidString)",
                        foodId: nil,
                        name: finalName,
                        per100: nut,
                        grams: 100,
                        unitLabel: AppLang.isChinese ? "1 份" : "1 serving",
                        photoFile: nil,
                        source: AppLang.isChinese ? "快速记录" : "Quick",
                        meal: meal
                    )
                    Haptic.success()
                    onAdd(item)
                    dismiss()
                }
            }
            .padding(16)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                kcalFocused = true
            }
        }
    }

    private func inputRow(label: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(.primary)
            Spacer()
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .frame(maxWidth: 150)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}

struct DietTrayDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let meal: DietMeal
    @Binding var tray: [DietTrayItem]
    let onEditItem: (DietTrayItem) -> Void
    let onCommit: () -> Void

    private var totals: Nutrition {
        tray.reduce(.zero) { $0 + $1.total }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            DietAmbientBackground()
            VStack(spacing: 14) {
                HStack {
                    GlassCircleButton(systemName: "xmark", size: 38, iconSize: 14) { dismiss() }
                    Spacer()
                    Text(AppLang.isChinese ? "餐盘（\(tray.count) 样）" : "Tray (\(tray.count))")
                        .font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Color.clear.frame(width: 38, height: 38)
                }

                ScrollView(showsIndicators: false) {
                    if tray.isEmpty {
                        DietCard(cornerRadius: 24, padding: 24, alignment: .center) {
                            Text(AppLang.isChinese ? "餐盘是空的" : "Tray is empty")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        DietCard(cornerRadius: 24, padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(tray.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 { GlassDivider(inset: 68) }
                                    HStack(spacing: 12) {
                                        Button {
                                            Haptic.tap()
                                            onEditItem(item)
                                        } label: {
                                            HStack(spacing: 12) {
                                                FoodThumb(name: item.name, alias: item.alias, photoFile: item.photoFile, size: 40)
                                                    .equatable()
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(item.name)
                                                        .font(.system(size: 15, weight: .semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text("\(item.unitLabel ?? "\(Int(item.grams.rounded())) g") · \(Int(item.total.kcal.rounded())) kcal")
                                                        .font(.system(size: 13))
                                                        .monospacedDigit()
                                                        .foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            Haptic.tap()
                                            tray.removeAll { $0.id == item.id }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 32, height: 32)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 84)
            }
            .padding(16)

            if !tray.isEmpty {
                VStack(spacing: 0) {
                    DietAccentPillButton(
                        title: AppLang.isChinese
                            ? "记入\(meal.title) · \(Int(totals.kcal.rounded())) kcal"
                            : "Log \(meal.title) · \(Int(totals.kcal.rounded())) kcal"
                    ) {
                        onCommit()
                    }
                }
                .padding(10)
                .glassSurface(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
        }
    }
}

struct FoodPickToMealSheet: View {
    @Environment(\.dismiss) private var dismiss
    let isBuiltin: Bool
    var onSaveToLibrary: ((FoodItem) -> Void)? = nil
    var onAdd: (FoodItem, Double, DietMeal, String) -> Void

    @State private var currentFood: FoodItem
    @State private var grams: Double
    @State private var byServing: Bool
    @State private var meal: DietMeal = DietMeal.defaultMeal()
    @State private var showEditor = false
    @State private var savedToLibrary = false

    init(
        food: FoodItem,
        isBuiltin: Bool = false,
        onSaveToLibrary: ((FoodItem) -> Void)? = nil,
        onAdd: @escaping (FoodItem, Double, DietMeal, String) -> Void
    ) {
        self.isBuiltin = isBuiltin
        self.onSaveToLibrary = onSaveToLibrary
        self.onAdd = onAdd
        _currentFood = State(initialValue: food)
        if let ug = food.unitGrams, ug > 0 {
            _grams = State(initialValue: ug)
            _byServing = State(initialValue: true)
        } else {
            _grams = State(initialValue: 100)
            _byServing = State(initialValue: false)
        }
    }

    private var servings: Double {
        guard let ug = currentFood.unitGrams, ug > 0 else { return 1 }
        return ((grams / ug) * 10).rounded() / 10
    }

    var body: some View {
        let total = currentFood.per.scaled(grams: grams)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 有照片时顶部显示 120 高圆角 16 照片
                    FoodBannerPhotoView(
                        photoFile: currentFood.photoFile,
                        remoteImageURL: currentFood.remoteImageURL
                    )

                    GlassCard(cornerRadius: 24, padding: 18) {
                        VStack(spacing: 14) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(currentFood.name)
                                        .font(.system(size: 18, weight: .semibold))
                                    Text(currentFood.source)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text("\(Int(total.kcal.rounded()))")
                                        .font(.system(size: 26, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(TileColor.diet)
                                    Text(verbatim: "kcal")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(TileColor.diet)
                                }
                            }

                            GlassDivider()

                            HStack {
                                Text(AppLang.isChinese ? "份量" : "Amount")
                                    .font(.system(size: 16))
                                if let ug = currentFood.unitGrams, ug > 0 {
                                    Button {
                                        Haptic.tap()
                                        byServing.toggle()
                                    } label: {
                                        Text(byServing ? (AppLang.isChinese ? "按\(currentFood.unitName ?? "份")" : "Serving") : (AppLang.isChinese ? "按克" : "g"))
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                                HStack(spacing: 10) {
                                    Button {
                                        Haptic.tap()
                                        if byServing, let ug = currentFood.unitGrams, ug > 0 {
                                            grams = max(ug * 0.5, grams - ug * 0.5)
                                        } else {
                                            grams = max(5, grams - 10)
                                        }
                                    } label: {
                                        Image(systemName: "minus")
                                            .frame(width: 32, height: 32)
                                            .background(Circle().fill(Color(.tertiarySystemFill)))
                                    }
                                    .buttonStyle(.plain)

                                    Text(
                                        byServing
                                            ? "\(fmtNum(servings)) \(currentFood.unitName ?? (AppLang.isChinese ? "份" : "sv"))"
                                            : "\(fmtNum(grams)) g"
                                    )
                                    .font(.system(size: 17, weight: .semibold))
                                    .monospacedDigit()
                                    .frame(minWidth: 64)

                                    Button {
                                        Haptic.tap()
                                        if byServing, let ug = currentFood.unitGrams, ug > 0 {
                                            grams += ug * 0.5
                                        } else {
                                            grams += 10
                                        }
                                    } label: {
                                        Image(systemName: "plus")
                                            .frame(width: 32, height: 32)
                                            .background(Circle().fill(Color(.tertiarySystemFill)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            GlassDivider()

                            Picker("", selection: $meal) {
                                ForEach(DietMeal.allCases) { m in
                                    Text(m.title).tag(m)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }

                    if isBuiltin, let onSaveToLibrary {
                        Button {
                            var copy = currentFood
                            copy.id = UUID()
                            onSaveToLibrary(copy)
                            savedToLibrary = true
                        } label: {
                            Text(
                                savedToLibrary
                                    ? (AppLang.isChinese ? "已存进我的食物库" : "Saved to Food Library")
                                    : (AppLang.isChinese ? "存进我的食物库" : "Save to Food Library")
                            )
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(savedToLibrary ? .secondary : .primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(PressScale())
                        .disabled(savedToLibrary)
                        .accessibilityIdentifier("builtinSaveToLibraryButton")
                    }

                    AccentCapsuleButton(title: AppLang.isChinese ? "加入\(meal.title)" : "Add to \(meal.title)", height: 52) {
                        let src: String
                        if byServing, let ug = currentFood.unitGrams, ug > 0 {
                            let u = currentFood.unitName ?? (AppLang.isChinese ? "份" : "sv")
                            src = "\(currentFood.source) · \(fmtNum(servings)) \(u)"
                        } else {
                            src = currentFood.source
                        }
                        onAdd(currentFood, grams, meal, src)
                        dismiss()
                    }
                }
                .padding(16)
            }
            .background(PageBackground())
            .navigationTitle(AppLang.isChinese ? "加入今日饮食" : "Log Food")
            .navigationBarTitleDisplayMode(.inline)
            .trackPerfPage("饮食-份量")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
                if !isBuiltin {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(AppLang.isChinese ? "编辑" : "Edit") {
                            Haptic.tap()
                            showEditor = true
                        }
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("foodPickEditButton")
                    }
                }
            }
            .sheet(isPresented: $showEditor) {
                FoodEditorSheet(editingFood: currentFood) { updated in
                    currentFood = updated
                    if let ug = updated.unitGrams, ug > 0, byServing {
                        grams = ug
                    }
                }
                .presentationDetents([.large])
            }
        }
    }
}

struct DietPendingFoodEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: FoodItem
    var onSave: (FoodItem) -> Void

    @State private var nameText: String
    @State private var refKcalText: String
    @State private var proteinText: String
    @State private var fatText: String
    @State private var carbText: String

    init(item: FoodItem, onSave: @escaping (FoodItem) -> Void) {
        self.onSave = onSave
        _item = State(initialValue: item)
        _nameText = State(initialValue: item.name)
        _refKcalText = State(initialValue: fmtNum(item.displayRefKcal))
        _proteinText = State(initialValue: fmtNum(item.per.protein))
        _fatText = State(initialValue: fmtNum(item.per.fat))
        _carbText = State(initialValue: fmtNum(item.per.carb))
    }

    var body: some View {
        let basisText: String = {
            if let g = item.unitGrams, g > 0 {
                return AppLang.isChinese ? "每份 (\(fmtNum(g)) g) 热量 (kcal)" : "Calories per serving (\(fmtNum(g)) g)"
            }
            return AppLang.isChinese ? "每 100 g 热量 (kcal)" : "Calories per 100 g"
        }()

        NavigationStack {
            Form {
                Section(AppLang.isChinese ? "核对并修改" : "Review & Edit") {
                    TextField(AppLang.isChinese ? "食物名称" : "Name", text: $nameText)
                    numRow(basisText, text: $refKcalText)
                    numRow(AppLang.isChinese ? "每 100 g 蛋白质 (g)" : "Protein / 100g", text: $proteinText)
                    numRow(AppLang.isChinese ? "每 100 g 脂肪 (g)" : "Fat / 100g", text: $fatText)
                    numRow(AppLang.isChinese ? "每 100 g 碳水 (g)" : "Carbs / 100g", text: $carbText)
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "确定" : "Done") {
                        var next = item
                        let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty && trimmed != next.name {
                            next.name = trimmed
                            next.edited.insert("name")
                        }
                        if let v = DietNumberParse.parse(refKcalText), v >= 0 {
                            let oldRef = next.displayRefKcal
                            if abs(v - oldRef) > 0.4 {
                                if let ug = next.unitGrams, ug > 0 {
                                    next.per.kcal = (v * 100.0 / ug).rounded()
                                } else {
                                    next.per.kcal = v.rounded()
                                }
                                next.edited.insert("kcal")
                            }
                        }
                        if let v = DietNumberParse.parse(proteinText), v >= 0, abs(v - next.per.protein) > 0.05 {
                            next.per.protein = (v * 10).rounded() / 10
                            next.edited.insert("protein")
                        }
                        if let v = DietNumberParse.parse(fatText), v >= 0, abs(v - next.per.fat) > 0.05 {
                            next.per.fat = (v * 10).rounded() / 10
                            next.edited.insert("fat")
                        }
                        if let v = DietNumberParse.parse(carbText), v >= 0, abs(v - next.per.carb) > 0.05 {
                            next.per.carb = (v * 10).rounded() / 10
                            next.edited.insert("carb")
                        }
                        onSave(next)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func numRow(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 96)
        }
    }
}

