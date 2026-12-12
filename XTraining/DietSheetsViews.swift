import SwiftUI
import Charts
import PhotosUI
import UIKit

// MARK: - 辅助弹窗：每日饮食目标 / 手动添加食物 / 修改记录克数 / 从食物库加入当前餐 / 核对修改导入项

struct DietGoalSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var kcalText = ""
    @State private var proteinText = ""
    @State private var carbText = ""
    @State private var fatText = ""

    private var latestWeightKg: Double? {
        store.weights.sorted { $0.date < $1.date }.last?.kg
    }

    /// 正在输入的热量（解析不了时退回当前已保存的 kcal）
    private var draftKcal: Double {
        if let v = DietNumberParse.parse(kcalText), v > 0 {
            return v.rounded()
        }
        return store.dietGoal.kcal
    }

    private var draftManualProtein: Double? {
        let t = proteinText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let v = DietNumberParse.parse(t), v > 0 else { return nil }
        return v.rounded()
    }

    private var draftManualFat: Double? {
        let t = fatText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let v = DietNumberParse.parse(t), v >= 0 else { return nil }
        return v.rounded()
    }

    private var autoProtein: Int {
        Int(DietGoal(kcal: draftKcal, protein: nil).effectiveProteinGoal(latestWeightKg: latestWeightKg).rounded())
    }

    private var autoFat: Int {
        Int(DietGoal(kcal: draftKcal, fat: nil).effectiveFatGoal().rounded())
    }

    private var autoCarb: Int {
        let preview = DietGoal(
            kcal: draftKcal,
            protein: draftManualProtein,
            carb: nil,
            fat: draftManualFat
        )
        return Int(preview.effectiveCarbGoal(latestWeightKg: latestWeightKg).rounded())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    goalRow(AppLang.isChinese ? "每日热量 (kcal)" : "Daily Calories (kcal)", text: $kcalText, placeholder: "2200")
                    goalRow(AppLang.isChinese ? "蛋白质 (g)" : "Protein (g)", text: $proteinText, placeholder: AppLang.isChinese ? "自动 \(autoProtein) g" : "Auto \(autoProtein) g")
                    goalRow(AppLang.isChinese ? "碳水 (g)" : "Carbs (g)", text: $carbText, placeholder: AppLang.isChinese ? "自动 \(autoCarb) g" : "Auto \(autoCarb) g")
                    goalRow(AppLang.isChinese ? "脂肪 (g)" : "Fat (g)", text: $fatText, placeholder: AppLang.isChinese ? "自动 \(autoFat) g" : "Auto \(autoFat) g")
                } footer: {
                    Text(
                        AppLang.isChinese
                            ? "留空即自动：蛋白质 = 体重 (kg) × 1.6（无体重 120 g），脂肪占总热量 25%，其余热量给碳水。改总热量时自动项会一起重算。"
                            : "Leave blank for auto: protein = body weight (kg) × 1.6 (120 g default), fat = 25% of calories, the rest goes to carbs. Auto values update when you change calories."
                    )
                }
            }
            .navigationTitle(AppLang.isChinese ? "饮食目标" : "Diet Goals")
            .navigationBarTitleDisplayMode(.inline)
            .trackPerfPage("饮食-目标")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "保存" : "Save") {
                        var g = store.dietGoal
                        if let v = DietNumberParse.parse(kcalText), v > 0 { g.kcal = v.rounded() }

                        let pt = proteinText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if pt.isEmpty {
                            g.protein = nil
                        } else if let v = DietNumberParse.parse(pt), v > 0 {
                            g.protein = v.rounded()
                        }

                        let ct = carbText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if ct.isEmpty {
                            g.carb = nil
                        } else if let v = DietNumberParse.parse(ct), v >= 0 {
                            g.carb = v.rounded()
                        }

                        let ft = fatText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if ft.isEmpty {
                            g.fat = nil
                        } else if let v = DietNumberParse.parse(ft), v >= 0 {
                            g.fat = v.rounded()
                        }

                        store.dietGoal = g
                        Haptic.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
                }
            }
            .onAppear {
                kcalText = fmtNum(store.dietGoal.kcal)
                proteinText = store.dietGoal.protein.map { fmtNum($0) } ?? ""
                carbText = store.dietGoal.carb.map { fmtNum($0) } ?? ""
                fatText = store.dietGoal.fat.map { fmtNum($0) } ?? ""
            }
        }
    }

    private func goalRow(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 120)
        }
    }
}

struct MealEntryEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: MealEntry
    var onSaveGrams: (Double) -> Void
    var onDelete: () -> Void

    @State private var grams: Double

    init(entry: MealEntry, onSaveGrams: @escaping (Double) -> Void, onDelete: @escaping () -> Void) {
        self.entry = entry
        self.onSaveGrams = onSaveGrams
        self.onDelete = onDelete
        _grams = State(initialValue: max(5, entry.grams))
    }

    private var scaledKcal: Int {
        guard entry.grams > 0 else { return Int(entry.total.kcal.rounded()) }
        let per100 = entry.total.normalizedPer100(fromGrams: entry.grams)
        return Int(per100.scaled(grams: grams).kcal.rounded())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                GlassCard(cornerRadius: 24, padding: 18) {
                    VStack(spacing: 16) {
                        HStack {
                            Text(entry.name)
                                .font(.system(size: 18, weight: .semibold))
                            Spacer()
                            Text("\(scaledKcal) kcal")
                                .font(.system(size: 22, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(TileColor.diet)
                        }
                        GlassDivider()
                        HStack {
                            Text(AppLang.isChinese ? "摄入克数" : "Amount")
                                .font(.system(size: 16))
                            Spacer()
                            HStack(spacing: 12) {
                                Button {
                                    Haptic.tap()
                                    grams = max(5, grams - 5)
                                } label: {
                                    Image(systemName: "minus")
                                        .frame(width: 34, height: 34)
                                        .background(Circle().fill(Color(.tertiarySystemFill)))
                                }
                                .buttonStyle(.plain)
                                Text("\(fmtNum(grams)) g")
                                    .font(.system(size: 18, weight: .semibold))
                                    .monospacedDigit()
                                    .frame(minWidth: 64)
                                Button {
                                    Haptic.tap()
                                    grams += 5
                                } label: {
                                    Image(systemName: "plus")
                                        .frame(width: 34, height: 34)
                                        .background(Circle().fill(Color(.tertiarySystemFill)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                AccentCapsuleButton(title: AppLang.isChinese ? "保存修改" : "Save Changes", height: 50) {
                    onSaveGrams(grams)
                    dismiss()
                }

                Button(role: .destructive) {
                    onDelete()
                    dismiss()
                } label: {
                    Text(AppLang.isChinese ? "删除这条记录" : "Delete Entry")
                        .font(.system(size: 15, weight: .medium))
                }
                Spacer()
            }
            .padding(16)
            .background(PageBackground())
            .navigationTitle(AppLang.isChinese ? "修改克数" : "Edit Portion")
            .navigationBarTitleDisplayMode(.inline)
            .trackPerfPage("饮食-份量")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") { dismiss() }
                }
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

