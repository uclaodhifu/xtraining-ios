import SwiftUI
import Charts
import PhotosUI
import UIKit

// MARK: - 数字格式化辅助

private enum DietFmt {
    static let comma: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.maximumFractionDigits = 0
        return f
    }()

    static func kcalComma(_ v: Double) -> String {
        let n = Int(v.rounded())
        return comma.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func oneDecimal(_ v: Double) -> String {
        String(format: "%.1f", v)
    }
}

// MARK: - 3.1 首页「饮食」小卡（只有大数字+单位带 teal 色，六格进度，右上相机直达拍照）

struct DietHomeTile: View {
    @EnvironmentObject var store: Store
    var onOpenDiet: () -> Void
    var onCamera: () -> Void

    static func progressSegments(todayKcal: Double, goalKcal: Double, hasEntries: Bool) -> Int {
        guard hasEntries, goalKcal > 0 else { return 0 }
        return min(6, max(0, Int((todayKcal / goalKcal * 6.0).rounded())))
    }

    static func subtitleText(
        todayKcal: Double,
        protein: Double,
        goalKcal: Double,
        hasEntries: Bool,
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        guard hasEntries else {
            return isChinese ? "拍一下配料表开始记" : "Snap a label to start"
        }
        let diff = Int((goalKcal - todayKcal).rounded())
        let pInt = Int(protein.rounded())
        if diff >= 0 {
            return isChinese ? "还能吃 \(diff) · 蛋白 \(pInt)g" : "\(diff) left · \(pInt)g protein"
        } else {
            return isChinese ? "超出 \(-diff) · 蛋白 \(pInt)g" : "\(-diff) over · \(pInt)g protein"
        }
    }

    var body: some View {
        let entries = store.mealEntries(on: Day.today)
        let hasToday = !entries.isEmpty
        let today = store.dietToday
        let goalKcal = max(1, store.dietGoal.kcal)
        let filledSegs = Self.progressSegments(todayKcal: today.kcal, goalKcal: goalKcal, hasEntries: hasToday)
        let sub = Self.subtitleText(todayKcal: today.kcal, protein: today.protein, goalKcal: goalKcal, hasEntries: hasToday)

        ZStack(alignment: .topTrailing) {
            Button {
                Haptic.tap()
                onOpenDiet()
            } label: {
                Tile(title: AppLang.isChinese ? "饮食" : String(localized: "Diet"), icon: "fork.knife", tint: TileColor.diet) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(hasToday ? DietFmt.kcalComma(today.kcal) : "0")
                            .font(.system(size: 30, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(TileColor.diet)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        Text(verbatim: "kcal")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(TileColor.diet)
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: Int(today.kcal.rounded()))

                    Text(sub)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Spacer(minLength: 2)

                    HStack(spacing: 4) {
                        ForEach(0..<6, id: \.self) { idx in
                            Capsule()
                                .fill(idx < filledSegs ? TileColor.diet : Color.primary.opacity(0.12))
                                .frame(height: 4)
                        }
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: filledSegs)
                }
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("dietHomeTile")

            Button {
                Haptic.tap()
                onCamera()
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(.tertiarySystemFill)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
            .padding(.trailing, 14)
            .accessibilityIdentifier("dietHomeCameraButton")
            .accessibilityLabel(AppLang.isChinese ? "拍照识别配料表" : "Scan Nutrition Label")
        }
    }
}

// MARK: - 扫描载荷（纯内存，照片绝不落盘、绝不上传）

struct DietScanPayload: Identifiable {
    let id = UUID()
    var item: FoodItem
    var basisLabel: String
    var rawEnergyKJ: Double?
    var estimated: Bool
    var hasMacroMismatch: Bool
    var image: UIImage?
    var energyBox: CGRect?
    var initialGrams: Double = 100
    var initialMeal: DietMeal = DietMeal.defaultMeal()
    /// 手动填写（没拍照）：打开后直接进入填写名称，所有行点一下就能输入
    var manual: Bool = false
}

// MARK: - 3.3 饮食主页面（今日 | 我的食物库 | 记录，左右滑切换 + 全屏右滑返回）

struct DietView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme

    var initialTab: Int = 0
    var initialScanPayload: DietScanPayload? = nil

    @State private var tab: Int = 0
    @State private var initialized = false

    // 拍照与相册状态
    @State private var scanMode: DietScan.AIScanMode = .singleLabelOrIngredients
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem? = nil
    @State private var showSourceChooser = false
    @State private var isProcessingScan = false
    @State private var scanPayload: DietScanPayload? = nil

    // 错误与缺 Key 提示
    @State private var scanAlertTitle = ""
    @State private var scanAlertMessage = ""
    @State private var showScanAlert = false
    @State private var scanAlertFallbackItem: DietScanPayload? = nil

    // 弹窗状态
    @State private var showGoalSheet = false
    @State private var showManualFoodSheet = false
    @State private var editingFood: FoodItem? = nil
    @State private var editingEntry: MealEntry? = nil
    @State private var pickingFood: FoodItem? = nil
    @State private var pickingFoodIsBuiltin = false

    // 内置常见食物库与扫码状态
    @ObservedObject private var foodDB = FoodDatabase.shared
    @State private var builtinSearchResults: [BuiltinFood] = []
    @State private var searchDebounceTask: Task<Void, Never>? = nil
    @State private var showBarcodeScanner = false
    @State private var isLookingUpBarcode = false
    @State private var barcodeResult: OFFProductResult? = nil
    @State private var demoBarcodeImage: UIImage? = nil
    @State private var demoManualInitialPhoto: UIImage? = nil
    @State private var pendingBarcodeForScan: String? = nil
    @State private var barcodeAlertTitle = ""
    @State private var barcodeAlertMessage = ""
    @State private var showBarcodeAlert = false

    // 食物库：拍热量表批量导入待核对列表
    @State private var pendingImportTitle: String = ""
    @State private var pendingImportItems: [FoodItem] = []
    @State private var editingPendingItem: FoodItem? = nil
    @State private var searchText: String = ""

    // 记录页选中展开的天
    @State private var selectedHistoryDay: String = Day.today

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab.animation(.snappy)) {
                Text(AppLang.isChinese ? "今日" : "Today").tag(0)
                Text(AppLang.isChinese ? "食物库" : "Food Library").tag(1)
                Text(AppLang.isChinese ? "记录" : "History").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 10)
            .accessibilityIdentifier("dietSegmentPicker")

            TabView(selection: $tab) {
                Group {
                    if tab == 0 { todayTab } else { Color.clear }
                }
                .tag(0)
                Group {
                    if tab == 1 { libraryTab } else { Color.clear }
                }
                .tag(1)
                Group {
                    if tab == 2 { historyTab } else { Color.clear }
                }
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(PageBackground())
        .navigationTitle(AppLang.isChinese ? "饮食" : String(localized: "Diet"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if tab == 1 {
                    Button(AppLang.isChinese ? "添加" : "Add") {
                        Haptic.tap()
                        showManualFoodSheet = true
                    }
                    .foregroundStyle(Theme.accent)
                    .fontWeight(.medium)
                    .accessibilityIdentifier("dietAddFoodButton")
                } else {
                    Button(AppLang.isChinese ? "目标" : "Goals") {
                        Haptic.tap()
                        showGoalSheet = true
                    }
                    .foregroundStyle(Theme.accent)
                    .fontWeight(.medium)
                    .accessibilityIdentifier("dietGoalButton")
                }
            }
        }
        // 在「今日」页（第一页）全屏任意位置右滑返回首页；在「食物库 / 记录」页右滑切回上一分栏
        .fullSwipeBack(enabled: tab == 0)
        .trackPerfPage("饮食")
        .overlay {
            if isProcessingScan || isLookingUpBarcode {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    GlassCard(cornerRadius: 22, padding: 20, alignment: .center) {
                        VStack(spacing: 12) {
                            ProgressView()
                                .controlSize(.regular)
                            Text(
                                isLookingUpBarcode
                                    ? (AppLang.isChinese ? "正在查询条形码…" : "Looking up barcode…")
                                    : (scanMode == .calorieTableImport
                                        ? (AppLang.isChinese ? "AI 正在拆分热量表…" : "Extracting items with AI…")
                                        : (AppLang.isChinese ? "正在识别营养成分…" : "Recognizing nutrition label…"))
                            )
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                        }
                    }
                    .frame(maxWidth: 240)
                }
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await foodDB.refreshIfNeeded()
        }
        .onChange(of: searchText) { _, newQuery in
            scheduleBuiltinSearch(for: newQuery)
        }
        .onChange(of: foodDB.items.count) { _, _ in
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                scheduleBuiltinSearch(for: searchText)
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            tab = initialTab
            selectedHistoryDay = Day.today
            if DemoMode.active {
                setupFoodDBDemoIfNeeded()
            } else if let initialScanPayload {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    scanPayload = initialScanPayload
                }
            }
        }
        .confirmationDialog(
            scanMode == .calorieTableImport
                ? (AppLang.isChinese ? "拍热量表导入" : "Import Calorie Chart")
                : (AppLang.isChinese ? "识别食物营养" : "Scan Nutrition"),
            isPresented: $showSourceChooser,
            titleVisibility: .visible
        ) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(AppLang.isChinese ? "拍照" : "Take Photo") {
                    showCamera = true
                }
            }
            Button(AppLang.isChinese ? "从相册选择" : "Choose from Photos") {
                showPhotoPicker = true
            }
            Button(AppLang.isChinese ? "手动填写" : "Enter Manually") {
                // 等选择菜单完全收起再弹出填写页，否则弹窗会被系统吞掉、填不了
                let importMode = scanMode == .calorieTableImport
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if importMode {
                        showManualFoodSheet = true
                    } else {
                        openManualScanResult()
                    }
                }
            }
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showCamera) {
            DietCameraSheet { image in
                showCamera = false
                if let image {
                    processImage(image, mode: scanMode)
                }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await MainActor.run {
                        processImage(image, mode: scanMode)
                    }
                }
                await MainActor.run { pickedPhoto = nil }
            }
        }
        .sheet(item: $scanPayload) { payload in
            DietScanResultSheet(
                payload: payload,
                pendingBarcode: pendingBarcodeForScan,
                onRetake: {
                    scanPayload = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: true)
                    }
                },
                onSave: { food, grams, meal, saveToLibrary in
                    var finalFood = food
                    if let bc = pendingBarcodeForScan, !bc.isEmpty, (finalFood.barcode ?? "").isEmpty {
                        finalFood.barcode = bc
                    }
                    pendingBarcodeForScan = nil
                    if saveToLibrary {
                        store.upsertFood(finalFood)
                    }
                    let entry = MealEntry(
                        day: Day.today,
                        meal: meal,
                        name: finalFood.name,
                        grams: grams,
                        total: finalFood.per.scaled(grams: grams),
                        foodId: saveToLibrary ? finalFood.id : nil,
                        source: finalFood.source,
                        createdAt: Date()
                    )
                    store.addMealEntry(entry)
                    Haptic.success()
                }
            )
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showGoalSheet) {
            DietGoalSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showManualFoodSheet) {
            FoodEditorSheet(editingFood: nil, initialPhoto: demoManualInitialPhoto) { _ in
                demoManualInitialPhoto = nil
            }
            .presentationDetents([.large])
        }
        .sheet(item: $editingFood) { food in
            FoodEditorSheet(editingFood: food) { _ in }
                .presentationDetents([.large])
        }
        .fullScreenCover(isPresented: $showBarcodeScanner) {
            BarcodeScannerSheet { code in
                handleScannedBarcode(code)
            }
            .ignoresSafeArea()
        }
        .sheet(item: $barcodeResult) { product in
            BarcodeResultSheet(
                product: product,
                demoBannerImage: demoBarcodeImage,
                onSaveToLibrary: { item in
                    store.upsertFood(item)
                },
                onAddToMeal: { item, grams, meal, displaySource in
                    // 扫过的商品加入餐次时自动存进我的食物库（带条码与照片）
                    store.upsertFood(item)
                    let entry = MealEntry(
                        day: Day.today,
                        meal: meal,
                        name: item.name,
                        grams: grams,
                        total: item.per.scaled(grams: grams),
                        foodId: item.id,
                        source: displaySource,
                        createdAt: Date()
                    )
                    store.addMealEntry(entry)
                    Haptic.success()
                    withAnimation(.snappy) { tab = 0 }
                }
            )
            .presentationDetents([.large])
        }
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
                    withAnimation(.snappy) { tab = 0 }
                }
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $editingPendingItem) { item in
            DietPendingFoodEditSheet(item: item) { updated in
                if let idx = pendingImportItems.firstIndex(where: { $0.id == updated.id }) {
                    pendingImportItems[idx] = updated
                }
                Haptic.success()
            }
            .presentationDetents([.medium, .large])
        }
        .alert(barcodeAlertTitle, isPresented: $showBarcodeAlert) {
            Button(AppLang.isChinese ? "拍营养成分表" : "Scan Nutrition Label") {
                launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: false)
            }
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {
                pendingBarcodeForScan = nil
            }
        } message: {
            Text(barcodeAlertMessage)
        }
        .alert(scanAlertTitle, isPresented: $showScanAlert) {
            Button(AppLang.isChinese ? "手动填写" : "Enter Manually") {
                let fallback = scanAlertFallbackItem
                scanAlertFallbackItem = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if let fallback {
                        scanPayload = fallback
                    } else {
                        showManualFoodSheet = true
                    }
                }
            }
            Button(AppLang.isChinese ? "知道了" : "OK", role: .cancel) {
                scanAlertFallbackItem = nil
            }
        } message: {
            Text(scanAlertMessage)
        }
    }

    // MARK: Tab 0 — 今日

    private var todayTab: some View {
        let today = store.dietToday
        let goal = store.dietGoal
        let proteinGoal = store.effectiveProteinGoal
        let carbGoal = store.effectiveCarbGoal
        let fatGoal = store.effectiveFatGoal
        let entries = store.mealEntries(on: Day.today)
        let activeMeals = DietMeal.allCases.filter { m in entries.contains(where: { $0.meal == m }) }

        return ZStack(alignment: .bottomTrailing) {
            List {
                // 热量环 + 三大营养素汇总卡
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
                                    mealEntryRow(entry)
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

                // 底部留空避免被右下浮动按钮遮挡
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

            // 右下浮动玻璃按钮「拍一下」
            Button {
                Haptic.tap()
                launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: false)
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

    private func mealEntryRow(_ entry: MealEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(entrySubtitle(entry))
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(Int(entry.total.kcal.rounded()))")
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func entrySubtitle(_ entry: MealEntry) -> String {
        if entry.source.contains("·") || entry.source == "我的食物库" || entry.source == "Food Library" {
            return entry.source
        }
        let unit = entry.name.contains("奶") || entry.name.contains("汁") || entry.name.contains("汤") ? "ml" : "g"
        return "\(fmtNum(entry.grams)) \(unit) · \(entry.source)"
    }

    // MARK: Tab 1 — 食物库（照 food-library-search.png）

    private var libraryTab: some View {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !q.isEmpty
        let myFilteredFoods: [FoodItem] = {
            if q.isEmpty { return store.foods }
            return store.foods.filter {
                $0.name.localizedCaseInsensitiveContains(q) || $0.source.localizedCaseInsensitiveContains(q)
            }
        }()

        return VStack(spacing: 0) {
            // 顶部独立搜索框 + 右边 38×38 圆角 12 扫码按钮（照 food-library-search.png）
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
                    showBarcodeScanner = true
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
                    // 搜索框为空时：拍热量表导入卡 + 待核对导入 + 我的食物
                    Section {
                        Button {
                            Haptic.tap()
                            launchScan(mode: .calorieTableImport, preferCameraDirectly: false)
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

                    // 若有刚识别出的批量热量表待核对，优先展示核对列表
                    if !pendingImportItems.isEmpty {
                        Section {
                            ForEach(pendingImportItems) { item in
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
                                            pendingImportItems.removeAll { $0.id == item.id }
                                        }
                                    } label: {
                                        Label(AppLang.isChinese ? "删除" : "Delete", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                let title = pendingImportTitle.isEmpty ? (AppLang.isChinese ? "热量表" : "Chart") : pendingImportTitle
                                Text(
                                    AppLang.isChinese
                                        ? "\(title) · 刚导入 \(pendingImportItems.count) 种"
                                        : "\(title) · \(pendingImportItems.count) imported"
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
                                    ? "保存 \(pendingImportItems.count) 种到食物库"
                                    : "Save \(pendingImportItems.count) Items to Library",
                                height: 52
                            ) {
                                for item in pendingImportItems {
                                    store.upsertFood(item)
                                }
                                withAnimation {
                                    pendingImportItems = []
                                    pendingImportTitle = ""
                                }
                                Haptic.success()
                            }
                            .accessibilityIdentifier("dietSaveImportedButton")
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                        }
                    }

                    // 我的食物（空搜索态）
                    Section {
                        if store.foods.isEmpty {
                            Text(
                                AppLang.isChinese
                                    ? "还没有保存的食物，搜一搜常见食物、扫条形码或点右上角添加"
                                    : "No saved foods yet. Search common foods, scan a barcode, or tap Add."
                            )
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
                    // 有关键词时分两组：「我的食物 · N」在上，「常见食物 · N」在下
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

                    if !builtinSearchResults.isEmpty {
                        Section {
                            ForEach(builtinSearchResults) { bf in
                                builtinFoodRow(bf)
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

                    // 两组都没结果：「没找到“xxx”」+ 两个按钮「扫条形码」「手动添加」
                    if myFilteredFoods.isEmpty && builtinSearchResults.isEmpty && !(foodDB.items.isEmpty && foodDB.needsInitialNetwork) {
                        Section {
                            VStack(spacing: 14) {
                                Text(AppLang.isChinese ? "没找到“\(q)”" : "No results for \"\(q)\"")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 12) {
                                    Button {
                                        Haptic.tap()
                                        showBarcodeScanner = true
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
                                        showManualFoodSheet = true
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
    }

    private func myFoodRow(_ food: FoodItem) -> some View {
        Button {
            Haptic.tap()
            pickingFoodIsBuiltin = false
            pickingFood = food
        } label: {
            HStack(spacing: 12) {
                FoodThumbView(name: food.name, photoFile: food.photoFile, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(food.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(savedFoodSubtitle(food))
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(food.displayRefKcal.rounded()))")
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
            HStack(spacing: 12) {
                FoodThumbView(name: bf.displayName, photoFile: nil, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(bf.displayName)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(builtinFoodSubtitle(bf))
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(bf.kcal.rounded()))")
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
        .buttonStyle(.plain)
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

    private func scheduleBuiltinSearch(for query: String) {
        searchDebounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            builtinSearchResults = []
            return
        }
        let snapshot = foodDB.items
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 150_000_000) // 150ms 防抖
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) {
                FoodDatabase.search(trimmed, in: snapshot, limit: 50)
            }.value
            guard !Task.isCancelled else { return }
            await MainActor.run {
                builtinSearchResults = found
            }
        }
    }

    private func handleScannedBarcode(_ code: String) {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        // 1. 本机「我的食物」里已有相同 barcode → 直接打开（不打网络）
        if let local = store.food(byBarcode: cleaned) {
            pickingFoodIsBuiltin = false
            pickingFood = local
            return
        }

        // 2. 查 Open Food Facts（先走 api.linshan.cloud/api/off/{code}，失败直连 OFF）
        isLookingUpBarcode = true
        Task {
            let outcome = await OpenFoodFacts.lookup(barcode: cleaned)
            await MainActor.run {
                isLookingUpBarcode = false
                switch outcome {
                case .found(let product):
                    demoBarcodeImage = nil
                    barcodeResult = product
                case .notFound:
                    pendingBarcodeForScan = cleaned
                    barcodeAlertTitle = AppLang.isChinese ? "条码暂未收录" : "Barcode Not Found"
                    barcodeAlertMessage = AppLang.isChinese
                        ? "这个条码还没收录，拍一下营养成分表"
                        : "This barcode isn't in the database yet. Scan the nutrition label instead."
                    showBarcodeAlert = true
                case .networkError:
                    pendingBarcodeForScan = cleaned
                    barcodeAlertTitle = AppLang.isChinese ? "网络请求失败" : "Network Unavailable"
                    barcodeAlertMessage = AppLang.isChinese
                        ? "网络不好，先拍营养成分表"
                        : "Poor connection. Scan the nutrition label instead."
                    showBarcodeAlert = true
                }
            }
        }
    }

    private func setupFoodDBDemoIfNeeded() {
        switch DemoMode.screen {
        case "diet-search":
            tab = 1
            foodDB.loadInMemoryForDemo(DietFoodDBDemo.sampleBuiltinFoods())
            let chickenId = UUID()
            let saladId = UUID()
            let img1 = DietFoodDBDemo.renderSampleDishImage(
                title: "鸡胸",
                bg: UIColor(red: 0.22, green: 0.28, blue: 0.24, alpha: 1),
                accent: UIColor(red: 0.85, green: 0.67, blue: 0.45, alpha: 1)
            )
            let img2 = DietFoodDBDemo.renderSampleDishImage(
                title: "沙拉",
                bg: UIColor(red: 0.88, green: 0.90, blue: 0.86, alpha: 1),
                accent: UIColor(red: 0.45, green: 0.68, blue: 0.35, alpha: 1)
            )
            let f1 = FoodPhotoStore.shared.save(img1, for: chickenId)
            let f2 = FoodPhotoStore.shared.save(img2, for: saladId)
            store.foods = [
                FoodItem(id: chickenId, name: "香煎鸡胸", per: Nutrition(kcal: 132, protein: 26, fat: 3, carb: 0), unitName: "块", unitGrams: 150, source: "拍照", photoFile: f1),
                FoodItem(id: saladId, name: "鸡肉沙拉碗", per: Nutrition(kcal: 129, protein: 11.2, fat: 5.4, carb: 8.5), unitName: "碗", unitGrams: 320, source: "手动", photoFile: f2),
            ]
            searchText = "鸡"
            builtinSearchResults = FoodDatabase.search("鸡", in: foodDB.items, limit: 50)
        case "diet-barcode":
            tab = 1
            demoBarcodeImage = DietFoodDBDemo.renderSampleDishImage(
                title: "蛋白棒 20g PROTEIN",
                bg: UIColor(red: 0.86, green: 0.84, blue: 0.79, alpha: 1),
                accent: UIColor(red: 0.24, green: 0.21, blue: 0.19, alpha: 1)
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                barcodeResult = DietFoodDBDemo.sampleBarcodeProduct()
            }
        case "diet-photo":
            tab = 1
            demoManualInitialPhoto = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showManualFoodSheet = true
            }
        case "diet-photo-filled":
            tab = 1
            let saladImg = DietFoodDBDemo.renderSampleDishImage(
                title: "鸡肉沙拉碗",
                bg: UIColor(red: 0.87, green: 0.89, blue: 0.84, alpha: 1),
                accent: UIColor(red: 0.78, green: 0.62, blue: 0.42, alpha: 1)
            )
            let sample = FoodItem(
                name: "鸡肉沙拉碗",
                per: Nutrition(kcal: 129, protein: 11.2, fat: 5.4, carb: 8.5),
                unitName: "碗",
                unitGrams: 320,
                source: "拍照"
            )
            store.upsertFood(sample)
            if let pf = FoodPhotoStore.shared.save(saladImg, for: sample.id) {
                var withPhoto = sample
                withPhoto.photoFile = pf
                store.upsertFood(withPhoto)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    editingFood = withPhoto
                }
            }
        case "diet-goal":
            tab = 0
            store.dietGoal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showGoalSheet = true
            }
        default:
            if pendingImportItems.isEmpty {
                pendingImportTitle = AppLang.isChinese ? "食堂热量表" : "Canteen Menu"
                pendingImportItems = DietDemoSupport.sampleImportedItems()
            }
            if let initialScanPayload {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    scanPayload = initialScanPayload
                }
            }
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

    // MARK: Tab 2 — 记录（近 7 天热量柱图 + 点某天展开明细）

    private struct DayPoint: Identifiable {
        let id: String
        let day: String
        let shortLabel: String
        let kcal: Double
        let protein: Double
    }

    private var historyTab: some View {
        let today = Day.today
        let points: [DayPoint] = (0..<7).map { offset in
            let d = Day.add(today, -(6 - offset))
            let tot = store.dietTotal(on: d)
            return DayPoint(
                id: "\(offset)",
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
        let dayTotal = store.dietTotal(on: activeDay)

        return List {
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

                    // 离散字符串 X 轴，确保 Swift Charts BarMark 在任何设备下正常渲染柱宽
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
                                if let s = val.as(String.self), let idx = Int(s), idx < points.count {
                                    Text(points[idx].shortLabel)
                                        .font(.system(size: 12, weight: points[idx].day == activeDay ? .semibold : .regular))
                                        .foregroundStyle(points[idx].day == activeDay ? .primary : .secondary)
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

                    // 7 天快速切换条（点任意一天展开当天明细）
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
                        mealEntryRow(entry)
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
    }

    private var cardRowBackground: Color {
        scheme == .dark ? Color(white: 0.11) : Color.white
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

    // MARK: 拍照 / OCR / AI 串联

    private func launchScan(mode: DietScan.AIScanMode, preferCameraDirectly: Bool) {
        scanMode = mode
        if preferCameraDirectly && UIImagePickerController.isSourceTypeAvailable(.camera) {
            showCamera = true
        } else {
            showSourceChooser = true
        }
    }

    private func openManualScanResult() {
        let blank = FoodItem(
            name: AppLang.isChinese ? "未命名食物" : "Custom Food",
            per: .zero,
            source: AppLang.isChinese ? "手动" : "Manual"
        )
        scanPayload = DietScanPayload(
            item: blank,
            basisLabel: AppLang.isChinese ? "每100克" : "per 100g",
            rawEnergyKJ: nil,
            estimated: false,
            hasMacroMismatch: false,
            image: nil,
            energyBox: nil,
            initialGrams: 100,
            initialMeal: DietMeal.defaultMeal(),
            manual: true
        )
    }

    private func processImage(_ image: UIImage, mode: DietScan.AIScanMode) {
        isProcessingScan = true
        Task {
            do {
                let ocr = try await DietScan.recognizeText(from: image)
                guard !ocr.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DietScanError.emptyOCR
                }

                switch mode {
                case .singleLabelOrIngredients:
                    let local = DietScan.parseLabel(ocrText: ocr.text)
                    if !local.needsAI {
                        await MainActor.run {
                            isProcessingScan = false
                            scanPayload = DietScanPayload(
                                item: local.item,
                                basisLabel: local.basisLabel,
                                rawEnergyKJ: local.rawEnergyKJ,
                                estimated: false,
                                hasMacroMismatch: local.hasMacroMismatch,
                                image: image,
                                energyBox: ocr.energyBox,
                                initialGrams: local.item.unitGrams ?? 100,
                                initialMeal: DietMeal.defaultMeal()
                            )
                        }
                        return
                    }
                    // 缺能量或仅拍到配料表 → 走 AI（仅发 OCR 文字，不传图片）
                    do {
                        let ai = try await DietScan.analyzeWithAI(ocrText: ocr.text, mode: .singleLabelOrIngredients)
                        if let first = ai.items.first {
                            let isEst = ai.estimated || local.hasIngredientsOnly
                            await MainActor.run {
                                isProcessingScan = false
                                scanPayload = DietScanPayload(
                                    item: first,
                                    basisLabel: AppLang.isChinese ? "每100克" : "per 100g",
                                    rawEnergyKJ: nil,
                                    estimated: isEst,
                                    hasMacroMismatch: first.per.hasMacroMismatch,
                                    image: image,
                                    energyBox: ocr.energyBox,
                                    initialGrams: first.unitGrams ?? 100,
                                    initialMeal: DietMeal.defaultMeal()
                                )
                            }
                            return
                        }
                        throw DietScanError.aiParseFailed
                    } catch {
                        let fallback = DietScanPayload(
                            item: local.item,
                            basisLabel: local.basisLabel,
                            rawEnergyKJ: local.rawEnergyKJ,
                            estimated: false,
                            hasMacroMismatch: false,
                            image: image,
                            energyBox: ocr.energyBox,
                            initialGrams: local.item.unitGrams ?? 100,
                            initialMeal: DietMeal.defaultMeal()
                        )
                        await MainActor.run {
                            isProcessingScan = false
                            scanAlertFallbackItem = fallback
                            scanAlertTitle = AppLang.isChinese ? "需要手动填写" : "Manual Entry Needed"
                            scanAlertMessage = error.localizedDescription
                            showScanAlert = true
                        }
                    }

                case .calorieTableImport:
                    let ai = try await DietScan.analyzeWithAI(ocrText: ocr.text, mode: .calorieTableImport)
                    await MainActor.run {
                        isProcessingScan = false
                        pendingImportTitle = (ai.title?.isEmpty == false ? ai.title! : (AppLang.isChinese ? "热量表" : "Calorie Chart"))
                        pendingImportItems = ai.items
                        withAnimation(.snappy) { tab = 1 }
                        Haptic.success()
                    }
                }
            } catch {
                await MainActor.run {
                    isProcessingScan = false
                    scanAlertFallbackItem = nil
                    scanAlertTitle = AppLang.isChinese ? "识别未完成" : "Scan Incomplete"
                    scanAlertMessage = error.localizedDescription
                    showScanAlert = true
                }
            }
        }
    }
}

// MARK: - 3.2 识别结果页（照 diet-scan.png，点击任意数字直接改、红色标出改过项）

struct DietScanResultSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var pendingBarcode: String? = nil
    var onRetake: (() -> Void)? = nil
    var onSave: (FoodItem, Double, DietMeal, Bool) -> Void

    @State private var item: FoodItem
    @State private var basisLabel: String
    @State private var rawEnergyKJ: Double?
    @State private var estimated: Bool
    @State private var image: UIImage?
    @State private var energyBox: CGRect?

    @State private var grams: Double
    @State private var byServing: Bool = false
    @State private var saveToLibrary: Bool = true
    @State private var meal: DietMeal

    // 选填食物外观照片（默认不带配料表照片）
    @State private var customDishPhoto: UIImage? = nil
    @State private var showDishPhotoMenu = false
    @State private var showDishCamera = false
    @State private var showDishPhotoPicker = false
    @State private var pickedDishItem: PhotosPickerItem? = nil

    private enum EditField: Hashable {
        case name, kcal, protein, fat, carb, amount
    }
    @FocusState private var focused: EditField?
    /// 当前正在输入的行。输入框先显示出来、下一拍再给焦点；
    /// 以前直接把焦点设给还不存在的输入框，系统会把焦点丢掉，导致点了没反应、填不了
    @State private var editing: EditField?
    @State private var draftText: String = ""
    @State private var isManual: Bool
    @State private var didAutoFocus = false

    init(
        payload: DietScanPayload,
        pendingBarcode: String? = nil,
        onRetake: (() -> Void)? = nil,
        onSave: @escaping (FoodItem, Double, DietMeal, Bool) -> Void
    ) {
        self.pendingBarcode = pendingBarcode
        self.onRetake = onRetake
        self.onSave = onSave
        var initialItem = payload.item
        if let bc = pendingBarcode, !bc.isEmpty, (initialItem.barcode ?? "").isEmpty {
            initialItem.barcode = bc
        }
        _item = State(initialValue: initialItem)
        _basisLabel = State(initialValue: payload.basisLabel)
        _rawEnergyKJ = State(initialValue: payload.rawEnergyKJ)
        _estimated = State(initialValue: payload.estimated)
        _image = State(initialValue: payload.image)
        _energyBox = State(initialValue: payload.energyBox)
        _grams = State(initialValue: max(5, payload.initialGrams))
        _meal = State(initialValue: payload.initialMeal)
        _isManual = State(initialValue: payload.manual)
    }

    private var currentTotal: Nutrition {
        item.per.scaled(grams: grams)
    }

    private var servingsCount: Double {
        guard let ug = item.unitGrams, ug > 0 else { return 1 }
        return ((grams / ug) * 10).rounded() / 10
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 宏量热量校验不一致提示
                    if item.per.hasMacroMismatch {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                            Text(AppLang.isChinese ? "数字可能读错，请核对" : "Numbers may be misread — please verify")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.accent.opacity(0.10))
                        )
                    }

                    // 顶部照片缩略图（高 150，圆角 16）+ 能量行强调色框 + 右下角标签
                    if let img = image {
                        photoHeader(img)
                    }

                    // 卡片 1：名称 + 四项营养成分（点任意数字即可编辑，改过的标强调色 + pencil）
                    GlassCard(cornerRadius: 24, padding: 0) {
                        VStack(spacing: 0) {
                            editableNameRow
                            GlassDivider(inset: 16)
                            editableNumberRow(
                                field: .kcal,
                                key: "kcal",
                                label: AppLang.isChinese ? "能量" : "Energy",
                                subtitle: energySubtitle,
                                valueText: "\(Int(item.per.kcal.rounded())) kcal / 100g",
                                currentNumber: item.per.kcal
                            )
                            GlassDivider(inset: 16)
                            editableNumberRow(
                                field: .protein,
                                key: "protein",
                                label: AppLang.isChinese ? "蛋白质" : "Protein",
                                subtitle: estimated ? (AppLang.isChinese ? "估算" : "Est.") : nil,
                                valueText: "\(DietFmt.oneDecimal(item.per.protein)) g",
                                currentNumber: item.per.protein
                            )
                            GlassDivider(inset: 16)
                            editableNumberRow(
                                field: .fat,
                                key: "fat",
                                label: AppLang.isChinese ? "脂肪" : "Fat",
                                subtitle: estimated ? (AppLang.isChinese ? "估算" : "Est.") : nil,
                                valueText: "\(DietFmt.oneDecimal(item.per.fat)) g",
                                currentNumber: item.per.fat
                            )
                            GlassDivider(inset: 16)
                            editableNumberRow(
                                field: .carb,
                                key: "carb",
                                label: AppLang.isChinese ? "碳水" : "Carbs",
                                subtitle: estimated ? (AppLang.isChinese ? "估算" : "Est.") : nil,
                                valueText: "\(DietFmt.oneDecimal(item.per.carb)) g",
                                currentNumber: item.per.carb
                            )
                        }
                    }

                    Text(
                        isManual
                            ? (AppLang.isChinese ? "点任意一行直接填写，数字按每 100 克" : "Tap any row to fill in; numbers are per 100 g")
                            : (AppLang.isChinese ? "识别不准？点任意数字直接改，红色是你改过的" : "Tap any number to edit; red highlights your edits")
                    )
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    // 卡片 2：这次吃了 + 存进我的食物库 + 本次热量
                    GlassCard(cornerRadius: 24, padding: 0) {
                        VStack(spacing: 0) {
                            portionRow
                            GlassDivider(inset: 16)
                            HStack {
                                Text(AppLang.isChinese ? "存进我的食物库" : "Save to Food Library")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Toggle("", isOn: $saveToLibrary)
                                    .labelsHidden()
                                    .tint(.green)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if saveToLibrary {
                                GlassDivider(inset: 16)
                                Button {
                                    Haptic.tap()
                                    showDishPhotoMenu = true
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(AppLang.isChinese ? "加食物照片（选填）" : "Add Food Photo (Optional)")
                                            .font(.system(size: 15))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if let dish = customDishPhoto {
                                            Image(uiImage: dish)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 34, height: 34)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        } else {
                                            HStack(spacing: 4) {
                                                Image(systemName: "photo.badge.plus")
                                                    .font(.system(size: 14))
                                                Text(AppLang.isChinese ? "选一张" : "Add")
                                                    .font(.system(size: 14))
                                            }
                                            .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            GlassDivider(inset: 16)
                            HStack(alignment: .firstTextBaseline) {
                                Text(AppLang.isChinese ? "本次" : "This meal")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text("\(Int(currentTotal.kcal.rounded()))")
                                        .font(.system(size: 32, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(TileColor.diet)
                                        .contentTransition(.numericText())
                                    Text(verbatim: "kcal")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(TileColor.diet)
                                }
                                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: Int(currentTotal.kcal.rounded()))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                    }

                    // 底部主按钮（高 52、圆角 26）：加入早餐/午餐/晚餐/加餐，点餐次文字/右侧图标可切换
                    ZStack(alignment: .trailing) {
                        Button {
                            commitFocusedEdit()
                            var finalItem = item
                            if saveToLibrary, let dish = customDishPhoto {
                                finalItem.photoFile = FoodPhotoStore.shared.save(dish, for: finalItem.id)
                            }
                            onSave(finalItem, grams, meal, saveToLibrary)
                            dismiss()
                        } label: {
                            Text(AppLang.isChinese ? "加入\(meal.title)" : "Add to \(meal.title)")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(
                                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                                        .fill(Theme.accent)
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("dietScanSaveButton")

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
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 44, height: 52)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("dietMealSwitcher")
                        .accessibilityLabel(AppLang.isChinese ? "切换餐次" : "Switch Meal")
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PageBackground())
            .navigationTitle(
                isManual
                    ? (AppLang.isChinese ? "手动填写" : "Enter Manually")
                    : (AppLang.isChinese ? "识别结果" : "Scan Result")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let onRetake, !isManual {
                        Button(AppLang.isChinese ? "重拍" : "Retake") {
                            Haptic.tap()
                            onRetake()
                        }
                        .foregroundStyle(Theme.accent)
                    } else {
                        Button(AppLang.isChinese ? "关闭" : "Close") {
                            dismiss()
                        }
                        .foregroundStyle(Theme.accent)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(AppLang.isChinese ? "完成" : "Done") {
                        commitFocusedEdit()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.accent)
                }
            }
            .onChange(of: focused) { _, newVal in
                guard newVal == nil else { return }
                // 键盘收起（点空白/下滑）时保存当前行；切换行时焦点会短暂为空，所以下一拍再确认
                DispatchQueue.main.async {
                    if focused == nil, let e = editing {
                        applyDraft(for: e)
                        editing = nil
                    }
                }
            }
            .onAppear {
                guard isManual, !didAutoFocus else { return }
                didAutoFocus = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    beginEdit(.name)
                }
            }
            .confirmationDialog(
                AppLang.isChinese ? "添加食物照片" : "Add Food Photo",
                isPresented: $showDishPhotoMenu,
                titleVisibility: .visible
            ) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(AppLang.isChinese ? "拍照" : "Take Photo") {
                        showDishCamera = true
                    }
                }
                Button(AppLang.isChinese ? "从相册选" : "Choose from Photos") {
                    showDishPhotoPicker = true
                }
                if customDishPhoto != nil {
                    Button(AppLang.isChinese ? "移除照片" : "Remove Photo", role: .destructive) {
                        customDishPhoto = nil
                    }
                }
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $showDishCamera) {
                DietCameraSheet { img in
                    showDishCamera = false
                    if let img { customDishPhoto = img }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showDishPhotoPicker, selection: $pickedDishItem, matching: .images)
            .onChange(of: pickedDishItem) { _, picked in
                guard let picked else { return }
                Task {
                    if let data = try? await picked.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run { customDishPhoto = img }
                    }
                    await MainActor.run { pickedDishItem = nil }
                }
            }
        }
    }

    private var energySubtitle: String? {
        if let kj = rawEnergyKJ, kj > 0 {
            return "\(fmtNum(kj)) kJ ÷ 4.184"
        }
        if estimated {
            return AppLang.isChinese ? "估算" : "Est."
        }
        return nil
    }

    private func photoHeader(_ img: UIImage) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .bottomTrailing) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: w, height: h)
                    .clipped()

                if let box = energyBox {
                    let rect = CGRect(
                        x: box.minX * w,
                        y: (1.0 - box.maxY) * h,
                        width: max(24, box.width * w),
                        height: max(18, box.height * h)
                    )
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.accent, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }

                Text(
                    estimated
                        ? (AppLang.isChinese ? "AI 估算 · \(basisLabel)" : "AI Est. · \(basisLabel)")
                        : (AppLang.isChinese ? "已识别 · \(basisLabel)" : "Scanned · \(basisLabel)")
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.62)))
                .padding(10)
            }
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var editableNameRow: some View {
        let isEd = item.edited.contains("name")
        return HStack(spacing: 10) {
            Text(AppLang.isChinese ? "名称" : "Name")
                .font(.system(size: 16))
                .foregroundStyle(.primary)
            Spacer(minLength: 12)
            if editing == .name {
                TextField(AppLang.isChinese ? "食物名称" : "Food name", text: $draftText)
                    .font(.system(size: 16))
                    .multilineTextAlignment(.trailing)
                    .focused($focused, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { beginEdit(.kcal) }
                    .onAppear { focused = .name }
                    .accessibilityIdentifier("dietEditField-name")
            } else {
                HStack(spacing: 5) {
                    Text(item.name)
                        .font(.system(size: 16))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if isEd {
                        Image(systemName: "pencil")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .onTapGesture { beginEdit(.name) }
        .accessibilityIdentifier("dietRow-name")
    }

    private func editableNumberRow(
        field: EditField,
        key: String,
        label: String,
        subtitle: String?,
        valueText: String,
        currentNumber: Double
    ) -> some View {
        let isEd = item.edited.contains(key)
        return HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(label)
                    .font(.system(size: 16))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if editing == field {
                TextField("0", text: $draftText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 16, weight: .medium))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 110)
                    .focused($focused, equals: field)
                    .onAppear { focused = field }
                    .accessibilityIdentifier("dietEditField-\(key)")
            } else {
                HStack(spacing: 5) {
                    Text(valueText)
                        .font(.system(size: 16, weight: isEd ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isEd ? Theme.accent : .primary)
                    if isEd {
                        Image(systemName: "pencil")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .onTapGesture { beginEdit(field) }
        .accessibilityIdentifier("dietRow-\(key)")
    }

    private var portionRow: some View {
        HStack(spacing: 10) {
            Text(AppLang.isChinese ? "这次吃了" : "Portion")
                .font(.system(size: 16))
                .foregroundStyle(.primary)

            if let uName = item.unitName, let ug = item.unitGrams, ug > 0 {
                Button {
                    Haptic.tap()
                    byServing.toggle()
                } label: {
                    Text(byServing ? (AppLang.isChinese ? "按\(uName)" : "Serving") : (AppLang.isChinese ? "按克" : "g"))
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
                    if byServing, let ug = item.unitGrams, ug > 0 {
                        grams = max(ug * 0.5, grams - ug * 0.5)
                    } else {
                        grams = max(5, grams - 5)
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)

                if editing == .amount {
                    TextField("100", text: $draftText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .frame(width: 64)
                        .focused($focused, equals: .amount)
                        .onAppear { focused = .amount }
                } else {
                    Button {
                        beginEdit(.amount)
                    } label: {
                        Text(
                            byServing
                                ? "\(fmtNum(servingsCount)) \(item.unitName ?? (AppLang.isChinese ? "份" : "sv"))"
                                : "\(fmtNum(grams)) g"
                        )
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .frame(minWidth: 56)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    Haptic.tap()
                    if byServing, let ug = item.unitGrams, ug > 0 {
                        grams += ug * 0.5
                    } else {
                        grams += 5
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func commitFocusedEdit() {
        if let e = editing {
            applyDraft(for: e)
            editing = nil
        }
        focused = nil
        hideKeyboard()
    }

    /// 开始填写某一行：先保存上一行，再显示输入框，下一拍把键盘焦点给它
    private func beginEdit(_ field: EditField) {
        if editing == field {
            focused = field
            return
        }
        if let prev = editing { applyDraft(for: prev) }
        switch field {
        case .name:
            // 手动填写时占位名不放进输入框，直接打字
            draftText = (isManual && !item.edited.contains("name")) ? "" : item.name
        case .kcal: draftText = blankIfZero(item.per.kcal, key: "kcal")
        case .protein: draftText = blankIfZero(item.per.protein, key: "protein")
        case .fat: draftText = blankIfZero(item.per.fat, key: "fat")
        case .carb: draftText = blankIfZero(item.per.carb, key: "carb")
        case .amount:
            if byServing, let ug = item.unitGrams, ug > 0 {
                draftText = fmtNum(grams / ug)
            } else {
                draftText = fmtNum(grams)
            }
        }
        editing = field
        DispatchQueue.main.async { focused = field }
    }

    private func blankIfZero(_ v: Double, key: String) -> String {
        (isManual && v == 0 && !item.edited.contains(key)) ? "" : fmtNum(v)
    }

    private func applyDraft(for field: EditField) {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field {
        case .name:
            item.applyManualEdit(.name, text: trimmed)
        case .kcal:
            if item.applyManualEdit(.kcal, text: trimmed) { rawEnergyKJ = nil }
        case .protein:
            item.applyManualEdit(.protein, text: trimmed)
        case .fat:
            item.applyManualEdit(.fat, text: trimmed)
        case .carb:
            item.applyManualEdit(.carb, text: trimmed)
        case .amount:
            if let v = DietNumberParse.parse(trimmed), v > 0 {
                if byServing, let ug = item.unitGrams, ug > 0 {
                    grams = max(1, (v * ug).rounded())
                } else {
                    grams = max(1, v.rounded())
                }
            }
        }
    }
}

// MARK: - 辅助弹窗：每日饮食目标 / 手动添加食物 / 修改记录克数 / 从食物库加入当前餐 / 核对修改导入项

private struct DietGoalSheet: View {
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

private struct MealEntryEditSheet: View {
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct FoodPickToMealSheet: View {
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

private struct DietPendingFoodEditSheet: View {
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

// MARK: - 相机包装器（照片仅在内存流转，不落盘不上传）

struct DietCameraSheet: UIViewControllerRepresentable {
    var onPicked: (UIImage?) -> Void

    func makeCoordinator() -> Coord { Coord(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coord: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onPicked: (UIImage?) -> Void
        init(onPicked: @escaping (UIImage?) -> Void) { self.onPicked = onPicked }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPicked(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPicked(nil)
        }
    }
}

// MARK: - 首页直达拍照识别控制器包装（供 DataWall 卡片相机按钮直接调用）

struct DietQuickScanCoordinator: ViewModifier {
    @EnvironmentObject var store: Store
    @Binding var triggerCamera: Bool

    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem? = nil
    @State private var isProcessing = false
    @State private var scanPayload: DietScanPayload? = nil
    @State private var alertMessage: String? = nil
    @State private var fallbackPayload: DietScanPayload? = nil

    func body(content: Content) -> some View {
        content
            .onChange(of: triggerCamera) { _, go in
                guard go else { return }
                triggerCamera = false
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else {
                    showPhotoPicker = true
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                DietCameraSheet { img in
                    showCamera = false
                    if let img { handle(image: img) }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        await MainActor.run { handle(image: img) }
                    }
                    await MainActor.run { pickedPhoto = nil }
                }
            }
            .sheet(item: $scanPayload) { payload in
                DietScanResultSheet(
                    payload: payload,
                    onRetake: {
                        scanPayload = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            triggerCamera = true
                        }
                    },
                    onSave: { food, grams, meal, saveToLibrary in
                        if saveToLibrary { store.upsertFood(food) }
                        store.addMealEntry(
                            MealEntry(
                                day: Day.today,
                                meal: meal,
                                name: food.name,
                                grams: grams,
                                total: food.per.scaled(grams: grams),
                                foodId: saveToLibrary ? food.id : nil,
                                source: food.source,
                                createdAt: Date()
                            )
                        )
                        Haptic.success()
                    }
                )
                .presentationDetents([.large])
            }
            .overlay {
                if isProcessing {
                    ZStack {
                        Color.black.opacity(0.22).ignoresSafeArea()
                        GlassCard(cornerRadius: 20, padding: 18, alignment: .center) {
                            VStack(spacing: 10) {
                                ProgressView()
                                Text(AppLang.isChinese ? "正在识别营养成分…" : "Scanning nutrition label…")
                                    .font(.system(size: 15, weight: .medium))
                            }
                        }
                        .frame(maxWidth: 220)
                    }
                }
            }
            .alert(
                AppLang.isChinese ? "需要手动填写" : "Manual Entry Needed",
                isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })
            ) {
                Button(AppLang.isChinese ? "手动填写" : "Enter Manually") {
                    let fb = fallbackPayload ?? DietScanPayload(
                        item: FoodItem(name: AppLang.isChinese ? "未命名食物" : "Food", per: .zero, source: AppLang.isChinese ? "手动" : "Manual"),
                        basisLabel: AppLang.isChinese ? "每100克" : "per 100g",
                        rawEnergyKJ: nil,
                        estimated: false,
                        hasMacroMismatch: false,
                        image: nil,
                        energyBox: nil,
                        manual: true
                    )
                    fallbackPayload = nil
                    alertMessage = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        scanPayload = fb
                    }
                }
                Button(AppLang.isChinese ? "知道了" : "OK", role: .cancel) {
                    fallbackPayload = nil
                    alertMessage = nil
                }
            } message: {
                Text(alertMessage ?? "")
            }
    }

    private func handle(image: UIImage) {
        isProcessing = true
        Task {
            do {
                let ocr = try await DietScan.recognizeText(from: image)
                guard !ocr.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DietScanError.emptyOCR
                }
                let local = DietScan.parseLabel(ocrText: ocr.text)
                if !local.needsAI {
                    await MainActor.run {
                        isProcessing = false
                        scanPayload = DietScanPayload(
                            item: local.item,
                            basisLabel: local.basisLabel,
                            rawEnergyKJ: local.rawEnergyKJ,
                            estimated: false,
                            hasMacroMismatch: local.hasMacroMismatch,
                            image: image,
                            energyBox: ocr.energyBox,
                            initialGrams: local.item.unitGrams ?? 100
                        )
                    }
                    return
                }
                do {
                    let ai = try await DietScan.analyzeWithAI(ocrText: ocr.text, mode: .singleLabelOrIngredients)
                    if let first = ai.items.first {
                        await MainActor.run {
                            isProcessing = false
                            scanPayload = DietScanPayload(
                                item: first,
                                basisLabel: AppLang.isChinese ? "每100克" : "per 100g",
                                rawEnergyKJ: nil,
                                estimated: ai.estimated || local.hasIngredientsOnly,
                                hasMacroMismatch: first.per.hasMacroMismatch,
                                image: image,
                                energyBox: ocr.energyBox,
                                initialGrams: first.unitGrams ?? 100
                            )
                        }
                        return
                    }
                    throw DietScanError.aiParseFailed
                } catch {
                    await MainActor.run {
                        isProcessing = false
                        fallbackPayload = DietScanPayload(
                            item: local.item,
                            basisLabel: local.basisLabel,
                            rawEnergyKJ: local.rawEnergyKJ,
                            estimated: false,
                            hasMacroMismatch: false,
                            image: image,
                            energyBox: ocr.energyBox
                        )
                        alertMessage = error.localizedDescription
                    }
                }
            } catch {
                await MainActor.run {
                    isProcessing = false
                    fallbackPayload = nil
                    alertMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Demo 截图支持（合成国标 GB 28050 营养成分表样图与样例数据，仅用于 -demoData YES）

enum DietDemoSupport {
    static func sampleScanPayload() -> DietScanPayload {
        let (img, energyBox) = renderSampleLabelImage()
        let item = FoodItem(
            name: AppLang.isChinese ? "全麦苏打饼干" : "Whole Wheat Crackers",
            per: Nutrition(kcal: 402, protein: 8.0, fat: 16.5, carb: 52.0, sodiumMg: 540),
            unitName: nil,
            unitGrams: nil,
            source: AppLang.isChinese ? "拍照" : "Scan",
            edited: ["name", "fat"]
        )
        return DietScanPayload(
            item: item,
            basisLabel: AppLang.isChinese ? "每100克" : "per 100g",
            rawEnergyKJ: 1680,
            estimated: false,
            hasMacroMismatch: false,
            image: img,
            energyBox: energyBox,
            initialGrams: 45,
            initialMeal: .lunch
        )
    }

    static func sampleImportedItems() -> [FoodItem] {
        [
            FoodItem(
                name: AppLang.isChinese ? "鸡胸肉饭" : "Chicken Breast Bowl",
                per: Nutrition(kcal: 205, protein: 14.7, fat: 3.3, carb: 25.8),
                unitName: AppLang.isChinese ? "份" : "serving",
                unitGrams: 380,
                source: AppLang.isChinese ? "热量表·食堂热量表" : "Chart·Canteen"
            ),
            FoodItem(
                name: AppLang.isChinese ? "番茄炒蛋" : "Tomato & Egg",
                per: Nutrition(kcal: 93, protein: 6.5, fat: 5.8, carb: 4.2),
                unitName: AppLang.isChinese ? "份" : "serving",
                unitGrams: 200,
                source: AppLang.isChinese ? "热量表·食堂热量表" : "Chart·Canteen",
                edited: ["kcal"]
            ),
            FoodItem(
                name: AppLang.isChinese ? "清炒西兰花" : "Sautéed Broccoli",
                per: Nutrition(kcal: 63, protein: 3.5, fat: 2.8, carb: 6.0),
                unitName: AppLang.isChinese ? "份" : "serving",
                unitGrams: 150,
                source: AppLang.isChinese ? "热量表·食堂热量表" : "Chart·Canteen"
            ),
            FoodItem(
                name: AppLang.isChinese ? "红烧牛肉" : "Braised Beef",
                per: Nutrition(kcal: 229, protein: 21.0, fat: 12.5, carb: 7.5),
                unitName: AppLang.isChinese ? "份" : "serving",
                unitGrams: 180,
                source: AppLang.isChinese ? "热量表·食堂热量表" : "Chart·Canteen"
            ),
            FoodItem(
                name: AppLang.isChinese ? "米饭" : "Steamed Rice",
                per: Nutrition(kcal: 116, protein: 2.6, fat: 0.3, carb: 25.6),
                unitName: AppLang.isChinese ? "碗" : "bowl",
                unitGrams: 150,
                source: AppLang.isChinese ? "热量表·食堂热量表" : "Chart·Canteen"
            ),
            FoodItem(
                name: AppLang.isChinese ? "紫菜蛋花汤" : "Seaweed Egg Soup",
                per: Nutrition(kcal: 27, protein: 2.1, fat: 1.0, carb: 2.4),
                unitName: AppLang.isChinese ? "碗" : "bowl",
                unitGrams: 250,
                source: AppLang.isChinese ? "热量表·食堂热量表" : "Chart·Canteen"
            ),
        ]
    }

    static func renderSampleLabelImage() -> (UIImage, CGRect) {
        let size = CGSize(width: 720, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.85, green: 0.83, blue: 0.78, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            cg.saveGState()
            cg.translateBy(x: size.width * 0.5, y: size.height * 0.52)
            cg.rotate(by: -0.025)
            cg.translateBy(x: -size.width * 0.5, y: -size.height * 0.52)

            let tableRect = CGRect(x: 92, y: 18, width: 536, height: 280)
            UIColor(red: 0.98, green: 0.98, blue: 0.96, alpha: 1).setFill()
            cg.fill(tableRect)
            UIColor(white: 0.2, alpha: 1).setStroke()
            cg.setLineWidth(2.0)
            cg.stroke(tableRect)

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor.black,
            ]
            let rowAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 19, weight: .medium),
                .foregroundColor: UIColor(white: 0.12, alpha: 1),
            ]
            let headerAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
                .foregroundColor: UIColor(white: 0.15, alpha: 1),
            ]

            let title = "营养成分表" as NSString
            let tSize = title.size(withAttributes: titleAttr)
            title.draw(at: CGPoint(x: tableRect.midX - tSize.width / 2, y: tableRect.minY + 12), withAttributes: titleAttr)

            let rows: [(String, String, String)] = [
                ("项目", "每100克", "NRV%"),
                ("能量", "1680千焦", "20%"),
                ("蛋白质", "8.0克", "13%"),
                ("脂肪", "18.0克", "30%"),
                ("碳水化合物", "52.0克", "17%"),
            ]

            var y = tableRect.minY + 52
            let rowH: CGFloat = 44
            for (idx, r) in rows.enumerated() {
                UIColor(white: 0.25, alpha: 1).setStroke()
                cg.setLineWidth(idx <= 1 ? 1.8 : 1.0)
                cg.move(to: CGPoint(x: tableRect.minX, y: y))
                cg.addLine(to: CGPoint(x: tableRect.maxX, y: y))
                cg.strokePath()

                let attr = idx == 0 ? headerAttr : rowAttr
                (r.0 as NSString).draw(at: CGPoint(x: tableRect.minX + 18, y: y + 10), withAttributes: attr)
                (r.1 as NSString).draw(at: CGPoint(x: tableRect.minX + 215, y: y + 10), withAttributes: attr)
                (r.2 as NSString).draw(at: CGPoint(x: tableRect.maxX - 92, y: y + 10), withAttributes: attr)
                y += rowH
            }
            cg.restoreGState()
        }
        // Vision 归一化坐标（左下角原点）：对应「能量 1680千焦 20%」整行
        let energyBox = CGRect(x: 0.125, y: 0.49, width: 0.75, height: 0.165)
        return (img, energyBox)
    }
}
