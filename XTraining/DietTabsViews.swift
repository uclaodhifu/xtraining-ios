import SwiftUI
import Charts
import UIKit

// MARK: - 独立 Equatable 饮食行子视图（避免单行变动拖累整张列表重算）

struct DietMealEntryRowView: View, Equatable {
    let name: String
    let subtitle: String
    let kcalText: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(kcalText)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    static func subtitle(for entry: MealEntry) -> String {
        if entry.source.contains("·") || entry.source == "我的食物库" || entry.source == "Food Library" {
            return entry.source
        }
        let unit = entry.name.contains("奶") || entry.name.contains("汁") || entry.name.contains("汤") ? "ml" : "g"
        return "\(fmtNum(entry.grams)) \(unit) · \(entry.source)"
    }
}

struct DietFoodListRowContent: View, Equatable {
    let name: String
    let photoFile: String?
    let subtitle: String
    let kcalText: String

    var body: some View {
        HStack(spacing: 12) {
            FoodThumbView(name: name, photoFile: photoFile, size: 44)
                .equatable()
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(kcalText)
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(verbatim: "kcal")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Tab 0：今日（独立视图，不观察搜索/历史状态）

struct DietTodayTab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    let flow: DietFlowModel

    @State private var editingEntry: MealEntry? = nil

    private var cardRowBackground: Color {
        scheme == .dark ? Color(white: 0.11) : Color.white
    }

    var body: some View {
        let today = store.dietToday
        let goal = store.dietGoal
        let proteinGoal = store.effectiveProteinGoal
        let carbGoal = store.effectiveCarbGoal
        let fatGoal = store.effectiveFatGoal
        let entries = store.mealEntries(on: Day.today)
        let activeMeals = DietMeal.allCases.filter { m in entries.contains(where: { $0.meal == m }) }

        ZStack(alignment: .bottomTrailing) {
            List {
                Section {
                    HStack(spacing: 18) {
                        calorieRing(consumed: today.kcal, goal: goal.kcal)

                        VStack(spacing: 11) {
                            macroBar(
                                title: AppLang.isChinese ? "蛋白质" : "Protein",
                                value: today.protein,
                                goal: proteinGoal
                            )
                            macroBar(
                                title: AppLang.isChinese ? "碳水" : "Carbs",
                                value: today.carb,
                                goal: carbGoal
                            )
                            macroBar(
                                title: AppLang.isChinese ? "脂肪" : "Fat",
                                value: today.fat,
                                goal: fatGoal
                            )
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(cardRowBackground)

                if activeMeals.isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "fork.knife")
                                .font(.system(size: 26, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(AppLang.isChinese ? "今天还没有饮食记录" : "No meals logged today")
                                .font(.system(size: 16, weight: .semibold))
                            Text(AppLang.isChinese ? "点右下角「拍一下」扫营养成分表，或去食物库选" : "Tap Snap to scan a label, or pick from Food Library")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }
                    .listRowBackground(cardRowBackground)
                } else {
                    ForEach(activeMeals) { meal in
                        let mealEntries = entries.filter { $0.meal == meal }
                        let subKcal = mealEntries.reduce(0.0) { $0 + $1.total.kcal }
                        Section {
                            ForEach(mealEntries) { entry in
                                Button {
                                    Haptic.tap()
                                    editingEntry = entry
                                } label: {
                                    DietMealEntryRowView(
                                        name: entry.name,
                                        subtitle: DietMealEntryRowView.subtitle(for: entry),
                                        kcalText: "\(Int(entry.total.kcal.rounded()))"
                                    )
                                    .equatable()
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        Haptic.tap()
                                        withAnimation { store.deleteMealEntry(id: entry.id) }
                                    } label: {
                                        Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                Text(meal.title)
                                    .font(.system(size: 14, weight: .regular))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(subKcal.rounded())) kcal")
                                    .font(.system(size: 14, weight: .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .textCase(nil)
                        }
                        .listRowBackground(cardRowBackground)
                    }
                }

                Section {
                    Color.clear
                        .frame(height: 64)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 4, for: .scrollContent)
            .accessibilityIdentifier("dietTodayView")

            Button {
                Haptic.tap()
                flow.launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: false)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "camera")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text(AppLang.isChinese ? "拍一下" : "Scan")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 18)
                .frame(height: 46)
                .contentShape(Capsule())
                .glassSurface(in: Capsule(), interactive: true)
            }
            .buttonStyle(PressScale())
            .padding(.trailing, 16)
            .padding(.bottom, 16)
            .accessibilityIdentifier("dietFloatingCameraButton")
        }
        .trackPerfPage("饮食-今日")
        .sheet(item: $editingEntry) { entry in
            MealEntryEditSheet(entry: entry) { newGrams in
                store.updateMealEntryGrams(id: entry.id, grams: newGrams)
                Haptic.success()
            } onDelete: {
                store.deleteMealEntry(id: entry.id)
                Haptic.tap()
            }
            .presentationDetents([.medium])
        }
    }

    private func calorieRing(consumed: Double, goal: Double) -> some View {
        let ratio = goal > 0 ? min(1.0, max(0, consumed / goal)) : 0
        return ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: 10)
            Circle()
                .trim(from: 0, to: ratio)
                .stroke(TileColor.diet, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: ratio)
            VStack(spacing: 1) {
                Text("\(Int(consumed.rounded()))")
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                Text("/ \(Int(goal.rounded()))")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
        }
        .frame(width: 96, height: 96)
    }

    private func macroBar(title: String, value: Double, goal: Double) -> some View {
        let ratio = goal > 0 ? min(1.0, max(0, value / goal)) : 0
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(value.rounded())) / \(Int(goal.rounded())) g")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(Color.primary.opacity(0.70))
                        .frame(width: max(ratio > 0 ? 4 : 0, geo.size.width * ratio))
                }
            }
            .frame(height: 5)
        }
    }
}

// MARK: - Tab 1：食物库（独立视图，支持前 50 条分批懒加载）

struct DietLibraryTab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var flow: DietFlowModel
    @ObservedObject private var foodDB = FoodDatabase.shared
    let onLoggedToToday: () -> Void

    @State private var searchText: String = ""
    @State private var builtinSearchResults: [BuiltinFood] = []
    @State private var visibleBuiltinLimit: Int = 50
    @State private var searchDebounceTask: Task<Void, Never>? = nil
    @State private var editingFood: FoodItem? = nil
    @State private var pickingFood: FoodItem? = nil
    @State private var pickingFoodIsBuiltin = false
    @State private var editingPendingItem: FoodItem? = nil

    private var cardRowBackground: Color {
        scheme == .dark ? Color(white: 0.11) : Color.white
    }

    var body: some View {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !q.isEmpty
        let myFilteredFoods: [FoodItem] = {
            if q.isEmpty { return store.foods }
            return store.foods.filter {
                $0.name.localizedCaseInsensitiveContains(q) || $0.source.localizedCaseInsensitiveContains(q)
            }
        }()
        let visibleBuiltins = Array(builtinSearchResults.prefix(visibleBuiltinLimit))

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(AppLang.isChinese ? "搜索食物" : "Search foods", text: $searchText)
                        .font(.system(size: 15))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("dietFoodSearchField")
                    if !searchText.isEmpty {
                        Button {
                            Haptic.tap()
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(.tertiarySystemFill))
                )

                Button {
                    Haptic.tap()
                    flow.showBarcodeScanner = true
                } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 38, height: 38)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dietBarcodeScanButton")
                .accessibilityLabel(AppLang.isChinese ? "扫条形码" : "Scan Barcode")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            List {
                if !isSearching {
                    Section {
                        Button {
                            Haptic.tap()
                            flow.launchScan(mode: .calorieTableImport, preferCameraDirectly: false)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "camera")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(Color(.tertiarySystemFill)))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(AppLang.isChinese ? "拍热量表导入" : "Import Calorie Chart")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    Text(AppLang.isChinese ? "食堂、外卖菜单都行，AI 一次拆成多种食物" : "Canteen or menu chart — AI splits into items")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dietImportChartButton")
                    }
                    .listRowBackground(cardRowBackground)

                    if !flow.pendingImportItems.isEmpty {
                        Section {
                            ForEach(flow.pendingImportItems) { item in
                                Button {
                                    Haptic.tap()
                                    editingPendingItem = item
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.name)
                                                .font(.system(size: 16, weight: .medium))
                                                .foregroundStyle(item.edited.contains("name") ? Theme.accent : .primary)
                                                .lineLimit(1)
                                            Text(pendingSubtitle(item))
                                                .font(.system(size: 13))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        Text("\(Int(item.displayRefKcal.rounded()))")
                                            .font(.system(size: 17, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(item.edited.contains("kcal") ? Theme.accent : .primary)
                                    }
                                    .padding(.vertical, 1)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        Haptic.tap()
                                        withAnimation {
                                            flow.pendingImportItems.removeAll { $0.id == item.id }
                                        }
                                    } label: {
                                        Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                let title = flow.pendingImportTitle.isEmpty ? (AppLang.isChinese ? "热量表" : "Chart") : flow.pendingImportTitle
                                Text(
                                    AppLang.isChinese
                                        ? "\(title) · 刚导入 \(flow.pendingImportItems.count) 种"
                                        : "\(title) · \(flow.pendingImportItems.count) imported"
                                )
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                Spacer()
                                Text(AppLang.isChinese ? "核对后保存" : "Review & save")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            .textCase(nil)
                        } footer: {
                            Text(AppLang.isChinese ? "左滑删除，点数字改；红色是你改过的" : "Swipe left to remove, tap to edit; red marks your edits")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .listRowBackground(cardRowBackground)

                        Section {
                            AccentCapsuleButton(
                                title: AppLang.isChinese
                                    ? "保存 \(flow.pendingImportItems.count) 种到食物库"
                                    : "Save \(flow.pendingImportItems.count) Items to Library",
                                height: 52
                            ) {
                                for item in flow.pendingImportItems {
                                    store.upsertFood(item)
                                }
                                withAnimation {
                                    flow.pendingImportItems = []
                                    flow.pendingImportTitle = ""
                                }
                                Haptic.success()
                            }
                            .accessibilityIdentifier("dietSaveImportedButton")
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                        }
                    }

                    Section {
                        if store.foods.isEmpty {
                            Text(AppLang.isChinese ? "拍过的或手动添加的食物会存这里，下次一点就记" : "Scanned or custom foods appear here for one-tap logging")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(store.foods) { food in
                                myFoodRow(food)
                            }
                        }
                    } header: {
                        Text(AppLang.isChinese ? "我的食物 · \(store.foods.count)" : "My Foods · \(store.foods.count)")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    } footer: {
                        if !foodDB.items.isEmpty {
                            Text(AppLang.isChinese ? "已内置 \(foodDB.items.count) 种常见食物，输入关键词即可搜索" : "\(foodDB.items.count) common foods ready — type to search")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else if foodDB.needsInitialNetwork {
                            HStack(spacing: 8) {
                                Text(AppLang.isChinese ? "常见食物需要联网下载一次" : "Common foods require an internet connection once")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                Button(AppLang.isChinese ? "重试" : "Retry") {
                                    Task { await foodDB.refreshIfNeeded(force: true) }
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .listRowBackground(cardRowBackground)
                } else {
                    if !myFilteredFoods.isEmpty {
                        Section {
                            ForEach(myFilteredFoods) { food in
                                myFoodRow(food)
                            }
                        } header: {
                            Text(AppLang.isChinese ? "我的食物 · \(myFilteredFoods.count)" : "My Foods · \(myFilteredFoods.count)")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .textCase(nil)
                        }
                        .listRowBackground(cardRowBackground)
                    }

                    if !visibleBuiltins.isEmpty {
                        Section {
                            ForEach(visibleBuiltins) { bf in
                                builtinFoodRow(bf)
                                    .onAppear {
                                        if bf.id == visibleBuiltins.last?.id,
                                           visibleBuiltinLimit < builtinSearchResults.count {
                                            visibleBuiltinLimit += 50
                                        }
                                    }
                            }
                        } header: {
                            HStack {
                                Text(AppLang.isChinese ? "常见食物 · \(builtinSearchResults.count)" : "Common Foods · \(builtinSearchResults.count)")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(AppLang.isChinese ? "每 100g" : "Per 100g")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            .textCase(nil)
                        } footer: {
                            Text(
                                AppLang.isChinese
                                    ? "常见食物数据：《中国食物成分表》整理、USDA FoodData Central"
                                    : "Common food data: China Food Composition Table (curated), USDA FoodData Central"
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        }
                        .listRowBackground(cardRowBackground)
                    } else if foodDB.items.isEmpty && foodDB.needsInitialNetwork {
                        Section {
                            HStack(spacing: 10) {
                                Text(AppLang.isChinese ? "常见食物需要联网下载一次" : "Common foods require an internet connection once")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(AppLang.isChinese ? "重试" : "Retry") {
                                    Task { await foodDB.refreshIfNeeded(force: true) }
                                }
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.accent)
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(cardRowBackground)
                    }

                    if myFilteredFoods.isEmpty && builtinSearchResults.isEmpty && !(foodDB.items.isEmpty && foodDB.needsInitialNetwork) {
                        Section {
                            VStack(spacing: 14) {
                                Text(AppLang.isChinese ? "没找到“\(q)”" : "No results for \"\(q)\"")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 12) {
                                    Button {
                                        Haptic.tap()
                                        flow.showBarcodeScanner = true
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "barcode.viewfinder")
                                                .font(.system(size: 14, weight: .medium))
                                            Text(AppLang.isChinese ? "扫条形码" : "Scan Barcode")
                                                .font(.system(size: 14, weight: .medium))
                                        }
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(Capsule().fill(Color(.tertiarySystemFill)))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Haptic.tap()
                                        flow.showManualFoodSheet = true
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "plus")
                                                .font(.system(size: 14, weight: .semibold))
                                            Text(AppLang.isChinese ? "手动添加" : "Add Manually")
                                                .font(.system(size: 14, weight: .semibold))
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(Capsule().fill(Theme.accent))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                        }
                        .listRowBackground(cardRowBackground)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(12)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 2, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
        }
        .accessibilityIdentifier("dietLibraryView")
        .trackPerfPage("饮食-食物库")
        .onChange(of: searchText) { _, newQuery in
            scheduleBuiltinSearch(for: newQuery)
        }
        .onChange(of: foodDB.items.count) { _, _ in
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                scheduleBuiltinSearch(for: searchText)
            }
        }
        .onAppear {
            if let dq = flow.demoLibrarySearchQuery, searchText.isEmpty {
                searchText = dq
                builtinSearchResults = FoodDatabase.search(dq, in: foodDB.items, limit: 250)
                visibleBuiltinLimit = 50
            }
            if let ef = flow.demoEditingFood {
                editingFood = ef
                flow.demoEditingFood = nil
            }
        }
        .onChange(of: flow.demoEditingFood) { _, ef in
            if let ef {
                editingFood = ef
                flow.demoEditingFood = nil
            }
        }
        .onChange(of: flow.demoPickedFood?.food.id) { _, _ in
            if let picked = flow.demoPickedFood {
                pickingFoodIsBuiltin = picked.isBuiltin
                pickingFood = picked.food
                flow.demoPickedFood = nil
            }
        }
        .sheet(item: $editingFood) { food in
            FoodEditorSheet(editingFood: food) { _ in }
                .presentationDetents([.large])
        }
        .sheet(item: $pickingFood) { food in
            FoodPickToMealSheet(
                food: food,
                isBuiltin: pickingFoodIsBuiltin,
                onSaveToLibrary: { item in
                    store.upsertFood(item)
                    Haptic.success()
                },
                onAdd: { selectedFood, grams, meal, displaySource in
                    let entry = MealEntry(
                        day: Day.today,
                        meal: meal,
                        name: selectedFood.name,
                        grams: grams,
                        total: selectedFood.per.scaled(grams: grams),
                        foodId: pickingFoodIsBuiltin ? nil : selectedFood.id,
                        source: displaySource,
                        createdAt: Date()
                    )
                    store.addMealEntry(entry)
                    Haptic.success()
                    onLoggedToToday()
                }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $editingPendingItem) { item in
            DietPendingFoodEditSheet(item: item) { updated in
                if let idx = flow.pendingImportItems.firstIndex(where: { $0.id == updated.id }) {
                    flow.pendingImportItems[idx] = updated
                }
                Haptic.success()
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func myFoodRow(_ food: FoodItem) -> some View {
        Button {
            Haptic.tap()
            pickingFoodIsBuiltin = false
            pickingFood = food
        } label: {
            DietFoodListRowContent(
                name: food.name,
                photoFile: food.photoFile,
                subtitle: savedFoodSubtitle(food),
                kcalText: "\(Int(food.displayRefKcal.rounded()))"
            )
            .equatable()
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                Haptic.tap()
                editingFood = food
            } label: {
                Label(AppLang.isChinese ? "编辑" : "Edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                Haptic.tap()
                withAnimation { store.deleteFood(id: food.id) }
            } label: {
                Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                Haptic.tap()
                withAnimation { store.deleteFood(id: food.id) }
            } label: {
                Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
            }
            Button {
                Haptic.tap()
                editingFood = food
            } label: {
                Label(AppLang.isChinese ? "编辑" : "Edit", systemImage: "pencil")
            }
            .tint(.secondary)
        }
    }

    private func builtinFoodRow(_ bf: BuiltinFood) -> some View {
        Button {
            Haptic.tap()
            pickingFoodIsBuiltin = true
            pickingFood = bf.toFoodItem()
        } label: {
            DietFoodListRowContent(
                name: bf.displayName,
                photoFile: nil,
                subtitle: builtinFoodSubtitle(bf),
                kcalText: "\(Int(bf.kcal.rounded()))"
            )
            .equatable()
        }
        .buttonStyle(.plain)
    }

    private func scheduleBuiltinSearch(for query: String) {
        searchDebounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            builtinSearchResults = []
            visibleBuiltinLimit = 50
            return
        }
        let snapshot = foodDB.items
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) {
                FoodDatabase.search(trimmed, in: snapshot, limit: 250)
            }.value
            guard !Task.isCancelled else { return }
            builtinSearchResults = found
            visibleBuiltinLimit = 50
        }
    }

    private func pendingSubtitle(_ item: FoodItem) -> String {
        if let g = item.unitGrams, g > 0 {
            let u = item.unitName ?? (AppLang.isChinese ? "份" : "serving")
            return "1 \(u) · \(fmtNum(g)) g"
        }
        return AppLang.isChinese ? "每 100 g" : "per 100 g"
    }

    private func savedFoodSubtitle(_ food: FoodItem) -> String {
        let basis: String
        if let g = food.unitGrams, g > 0 {
            let u = food.unitName ?? (AppLang.isChinese ? "份" : "serving")
            basis = "1 \(u) \(fmtNum(g))g"
        } else {
            basis = AppLang.isChinese ? "每 100g" : "per 100g"
        }
        return "\(basis) · \(food.source)"
    }

    private func builtinFoodSubtitle(_ bf: BuiltinFood) -> String {
        let pStr = fmtNum(bf.protein)
        let fStr = fmtNum(bf.fat)
        if let ug = bf.unitGrams, ug > 0 {
            let u = bf.unit ?? (AppLang.isChinese ? "份" : "sv")
            return AppLang.isChinese
                ? "1 \(u) \(fmtNum(ug))g · 蛋白 \(pStr)g"
                : "1 \(u) \(fmtNum(ug))g · P \(pStr)g"
        }
        return AppLang.isChinese
            ? "蛋白 \(pStr)g · 脂肪 \(fStr)g"
            : "P \(pStr)g · F \(fStr)g"
    }
}

// MARK: - Tab 2：记录（独立视图，直接复用 Store.dietTotalByDay 缓存）

struct DietHistoryTab: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var selectedHistoryDay: String = Day.today

    private struct DayPoint: Identifiable {
        let id: String
        let day: String
        let shortLabel: String
        let kcal: Double
        let protein: Double
    }

    private var cardRowBackground: Color {
        scheme == .dark ? Color(white: 0.11) : Color.white
    }

    var body: some View {
        let today = Day.today
        let totalsByDay = store.dietTotalByDay
        let points: [DayPoint] = (0..<7).map { offset in
            let d = Day.add(today, -(6 - offset))
            let tot = totalsByDay[d] ?? .zero
            return DayPoint(
                id: d,
                day: d,
                shortLabel: shortWeekday(d),
                kcal: tot.kcal,
                protein: tot.protein
            )
        }
        let goalKcal = store.dietGoal.kcal
        let maxKcal = max(goalKcal * 1.15, (points.map(\.kcal).max() ?? 0) * 1.15, 500)
        let activeDay = points.contains(where: { $0.day == selectedHistoryDay }) ? selectedHistoryDay : today
        let dayEntries = store.mealEntries(on: activeDay)
        let dayTotal = totalsByDay[activeDay] ?? .zero

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(AppLang.isChinese ? "近 7 天热量" : "Last 7 Days")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(AppLang.isChinese ? "目标 \(Int(goalKcal.rounded())) kcal" : "Goal \(Int(goalKcal.rounded())) kcal")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Chart {
                        ForEach(points) { pt in
                            BarMark(
                                x: .value("Day", pt.id),
                                y: .value("kcal", pt.kcal),
                                width: .ratio(0.54)
                            )
                            .foregroundStyle(pt.day == activeDay ? TileColor.diet : TileColor.diet.opacity(0.42))
                            .cornerRadius(6)
                        }
                        RuleMark(y: .value("Goal", goalKcal))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(.secondary.opacity(0.65))
                    }
                    .chartYScale(domain: 0...maxKcal)
                    .chartXAxis {
                        AxisMarks(values: points.map(\.id)) { val in
                            AxisValueLabel {
                                if let s = val.as(String.self), let pt = points.first(where: { $0.id == s }) {
                                    Text(pt.shortLabel)
                                        .font(.system(size: 12, weight: pt.day == activeDay ? .semibold : .regular))
                                        .foregroundStyle(pt.day == activeDay ? .primary : .secondary)
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { val in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                                .foregroundStyle(.secondary.opacity(0.18))
                            AxisValueLabel {
                                if let v = val.as(Double.self) {
                                    Text("\(Int(v.rounded()))")
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(height: 190)

                    HStack(spacing: 6) {
                        ForEach(points) { pt in
                            let selected = pt.day == activeDay
                            Button {
                                Haptic.tap()
                                withAnimation(.snappy) { selectedHistoryDay = pt.day }
                            } label: {
                                VStack(spacing: 2) {
                                    Text(pt.shortLabel)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? .white : .secondary)
                                    Text(pt.kcal > 0 ? "\(Int(pt.kcal.rounded()))" : "—")
                                        .font(.system(size: 11, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(selected ? .white : .primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? TileColor.diet : Color.primary.opacity(0.06))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(cardRowBackground)

            Section {
                if dayEntries.isEmpty {
                    Text(AppLang.isChinese ? "这一天没有饮食记录" : "No entries on this day")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(dayEntries) { entry in
                        DietMealEntryRowView(
                            name: entry.name,
                            subtitle: DietMealEntryRowView.subtitle(for: entry),
                            kcalText: "\(Int(entry.total.kcal.rounded()))"
                        )
                        .equatable()
                    }
                }
            } header: {
                HStack {
                    Text(Day.label(activeDay))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(
                        AppLang.isChinese
                            ? "\(Int(dayTotal.kcal.rounded())) kcal · 蛋白 \(Int(dayTotal.protein.rounded()))g"
                            : "\(Int(dayTotal.kcal.rounded())) kcal · \(Int(dayTotal.protein.rounded()))g P"
                    )
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                .textCase(nil)
            }
            .listRowBackground(cardRowBackground)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 4, for: .scrollContent)
        .accessibilityIdentifier("dietHistoryView")
        .trackPerfPage("饮食-记录")
    }

    private func shortWeekday(_ day: String) -> String {
        if day == Day.today { return AppLang.isChinese ? "今天" : "Today" }
        let d = Day.date(day)
        let w = Calendar.current.component(.weekday, from: d)
        let zh = ["日", "一", "二", "三", "四", "五", "六"]
        let en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let idx = max(0, min(6, w - 1))
        return AppLang.isChinese ? "周\(zh[idx])" : en[idx]
    }
}
