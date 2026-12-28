import SwiftUI
import PhotosUI
import UIKit

// MARK: - 数字格式化辅助

enum DietFmt {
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
        let goalKcal = max(1, store.dietTarget(on: Day.today).kcal)
        let filledSegs = Self.progressSegments(todayKcal: today.kcal, goalKcal: goalKcal, hasEntries: hasToday)
        let sub = Self.subtitleText(todayKcal: today.kcal, protein: today.protein, goalKcal: goalKcal, hasEntries: hasToday)

        ZStack(alignment: .topTrailing) {
            Button {
                Haptic.tap()
                onOpenDiet()
            } label: {
                Tile(
                    title: AppLang.isChinese ? "饮食" : String(localized: "Diet"),
                    icon: "leaf.fill",
                    tint: HomeChipColor.nutrition,
                    caption: nil,
                    // 右上角留给相机按钮
                    trailingAccessory: AnyView(Color.clear.frame(width: 28, height: 20))
                ) {
                    HomeChipValue(hasToday ? DietFmt.kcalComma(today.kcal) : "0", unit: "kcal")
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: Int(today.kcal.rounded()))
                    HomeChipFooter(text: sub)
                    HomeChipSegments(filled: filledSegs, total: 6, tint: HomeChipColor.nutrition)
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
                    .foregroundStyle(HomeChipColor.nutrition)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(HomeChipColor.nutrition.opacity(0.14)))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .padding(.trailing, 2)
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

// MARK: - 饮食跨分栏流程状态模型（拍照 / 扫码 / 批量导入 / 目标弹窗隔离在此，不拖累各分栏重算）

@MainActor
final class DietFlowModel: ObservableObject {
    @Published var scanMode: DietScan.AIScanMode = .singleLabelOrIngredients
    @Published var showCamera = false
    @Published var showPhotoPicker = false
    @Published var pickedPhoto: PhotosPickerItem? = nil
    @Published var showSourceChooser = false
    @Published var isProcessingScan = false
    @Published var scanPayload: DietScanPayload? = nil

    @Published var scanAlertTitle = ""
    @Published var scanAlertMessage = ""
    @Published var showScanAlert = false
    @Published var scanAlertFallbackItem: DietScanPayload? = nil

    @Published var showGoalSheet = false
    @Published var showManualFoodSheet = false
    @Published var demoManualInitialPhoto: UIImage? = nil

    @Published var showBarcodeScanner = false
    @Published var isLookingUpBarcode = false
    @Published var barcodeResult: OFFProductResult? = nil
    @Published var demoBarcodeImage: UIImage? = nil
    @Published var pendingBarcodeForScan: String? = nil
    @Published var barcodeAlertTitle = ""
    @Published var barcodeAlertMessage = ""
    @Published var showBarcodeAlert = false

    @Published var pendingImportTitle = ""
    @Published var pendingImportItems: [FoodItem] = []

    @Published var demoLibrarySearchQuery: String? = nil
    @Published var demoEditingFood: FoodItem? = nil
    @Published var demoPickedFood: (food: FoodItem, isBuiltin: Bool)? = nil

    func launchScan(mode: DietScan.AIScanMode, preferCameraDirectly: Bool) {
        scanMode = mode
        if preferCameraDirectly && UIImagePickerController.isSourceTypeAvailable(.camera) {
            showCamera = true
        } else {
            showSourceChooser = true
        }
    }

    func openManualScanResult() {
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

    func processImage(_ image: UIImage, mode: DietScan.AIScanMode, onSwitchToLibrary: @escaping () -> Void) {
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
                        return
                    }
                    do {
                        let ai = try await DietScan.analyzeWithAI(ocrText: ocr.text, mode: .singleLabelOrIngredients)
                        if let first = ai.items.first {
                            let isEst = ai.estimated || local.hasIngredientsOnly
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
                        isProcessingScan = false
                        scanAlertFallbackItem = fallback
                        scanAlertTitle = AppLang.isChinese ? "需要手动填写" : "Manual Entry Needed"
                        scanAlertMessage = error.localizedDescription
                        showScanAlert = true
                    }

                case .calorieTableImport:
                    let ai = try await DietScan.analyzeWithAI(ocrText: ocr.text, mode: .calorieTableImport)
                    isProcessingScan = false
                    pendingImportTitle = (ai.title?.isEmpty == false ? ai.title! : (AppLang.isChinese ? "热量表" : "Calorie Chart"))
                    pendingImportItems = ai.items
                    onSwitchToLibrary()
                    Haptic.success()
                }
            } catch {
                isProcessingScan = false
                scanAlertFallbackItem = nil
                scanAlertTitle = AppLang.isChinese ? "识别未完成" : "Scan Incomplete"
                scanAlertMessage = error.localizedDescription
                showScanAlert = true
            }
        }
    }

    func handleScannedBarcode(_ code: String, store: Store, onFoundLocal: @escaping (FoodItem) -> Void) {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        if let local = store.food(byBarcode: cleaned) {
            onFoundLocal(local)
            return
        }

        isLookingUpBarcode = true
        Task {
            let outcome = await OpenFoodFacts.lookup(barcode: cleaned)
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

// MARK: - 3.3 饮食主页面（精简壳：顶栏日期切换/目标 + 分段控件 + TabView，三个分栏拆为独立子视图）

struct DietView: View {
    @MainActor static var pendingAutoOpenAdd = false

    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var initialTab: Int = 0
    var autoOpenAdd: Bool = false
    var initialScanPayload: DietScanPayload? = nil

    @State private var tab: Int = 0
    @State private var selectedDay: String = Day.today
    @State private var expandedMeals: Set<DietMeal> = []
    @State private var showAddSheet: Bool = false
    @State private var addSheetMeal: DietMeal = DietMeal.currentMeal()
    @State private var editingPortionSubject: DietPortionSubject? = nil
    @State private var demoTrayItems: [DietTrayItem] = []
    @State private var initialized = false
    @State private var showCoach = false
    @StateObject private var flow = DietFlowModel()

    private var todayStr: String {
        store.todayProvider()
    }

    private var canGoNextDay: Bool {
        selectedDay < todayStr
    }

    private var dayCapsuleTitle: String {
        if selectedDay == todayStr {
            return AppLang.isChinese ? "今天" : "Today"
        }
        if selectedDay == Day.add(todayStr, -1) {
            return AppLang.isChinese ? "昨天" : "Yesterday"
        }
        return Day.label(selectedDay)
    }

    private var dayHeaderSubline: String {
        let d = Day.date(selectedDay)
        let dateText: String = {
            if AppLang.isChinese {
                let cal = Calendar.current
                let m = cal.component(.month, from: d)
                let dayNum = cal.component(.day, from: d)
                return "\(m)月\(dayNum)日"
            }
            return Day.label(selectedDay)
        }()
        let parts = store.trainingParts(on: selectedDay)
        if parts.isEmpty {
            return AppLang.isChinese ? "\(dateText) · 休息日" : "\(dateText) · Rest Day"
        }
        if AppLang.isChinese {
            let joined = parts.prefix(2).joined(separator: "、")
            return "\(dateText) · 练了\(joined)"
        } else {
            let joined = parts.prefix(2).map { Parts.englishName($0) }.joined(separator: ", ")
            return "\(dateText) · \(joined)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                topBar
                VStack(alignment: .leading, spacing: 3) {
                    Text(dayHeaderSubline)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(AppLang.isChinese ? "饮食" : String(localized: "Diet"))
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.primary)
                }
                segmentControl
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)

            TabView(selection: $tab) {
                Group {
                    if tab == 0 {
                        DietTodayV4Tab(
                            selectedDay: selectedDay,
                            expandedMeals: $expandedMeals,
                            onOpenAdd: { meal in
                                demoTrayItems = []
                                addSheetMeal = meal
                                showAddSheet = true
                            },
                            onEditEntry: { entry in
                                let linked = store.foods.first(where: { $0.id == entry.foodId })
                                    ?? store.foods.first(where: { DietFoodKey.normalizedName($0.name) == DietFoodKey.normalizedName(entry.name) })
                                let lp = store.lastPortion(foodId: entry.foodId, name: entry.name)
                                editingPortionSubject = .fromMealEntry(entry, linkedFood: linked, lastGrams: lp?.grams)
                            },
                            onOpenGoal: {
                                flow.showGoalSheet = true
                            }
                        )
                    } else {
                        Color.clear
                    }
                }
                .tag(0)

                Group {
                    if tab == 1 {
                        DietLibraryTab(flow: flow, onLoggedToToday: {
                            withAnimation(.snappy) { tab = 0 }
                        })
                    } else {
                        Color.clear
                    }
                }
                .tag(1)

                Group {
                    if tab == 2 {
                        DietHistoryTab()
                    } else {
                        Color.clear
                    }
                }
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(DietAmbientBackground())
        .toolbar(.hidden, for: .navigationBar)
        .fullSwipeBack(enabled: tab == 0)
        .modifier(DietFlowSheetsModifier(flow: flow, onSwitchTab: { next in
            withAnimation(.snappy) { tab = next }
        }))
        .sheet(isPresented: $showAddSheet) {
            DietAddSheet(
                day: selectedDay,
                initialMeal: addSheetMeal,
                initialTrayItems: demoTrayItems
            ) { committedMeal in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                    _ = expandedMeals.insert(committedMeal)
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingPortionSubject) { subject in
            DietPortionSheet(subject: subject) { updated in
                if case .editMealEntry(let entryId) = subject.mode {
                    store.updateMealEntry(
                        id: entryId,
                        grams: updated.grams,
                        meal: updated.meal,
                        createdAt: updated.loggedAt,
                        unitLabel: updated.unitLabel
                    )
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await FoodDatabase.shared.refreshIfNeeded()
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            selectedDay = store.todayProvider()
            tab = initialTab
            if DemoMode.active {
                setupDemoIfNeeded()
            } else if autoOpenAdd || Self.pendingAutoOpenAdd {
                Self.pendingAutoOpenAdd = false
                addSheetMeal = DietMeal.currentMeal()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    showAddSheet = true
                }
            } else if let initialScanPayload {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    flow.scanPayload = initialScanPayload
                }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            GlassCircleButton(systemName: "chevron.left", size: 40, iconSize: 16) {
                Haptic.tap()
                dismiss()
            }
            .accessibilityIdentifier("dietBackButton")

            Spacer()

            if tab == 1 {
                GlassCircleButton(systemName: "plus", size: 40, iconSize: 16, tint: Theme.accent) {
                    Haptic.tap()
                    flow.showManualFoodSheet = true
                }
                .accessibilityIdentifier("dietAddFoodButton")
            } else {
                // ‹ 今天 › 日期切换玻璃胶囊
                HStack(spacing: 2) {
                    Button {
                        Haptic.tap(.light)
                        selectedDay = Day.add(selectedDay, -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 30, height: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dietPrevDayButton")

                    Text(dayCapsuleTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .frame(minWidth: 44)

                    Button {
                        guard canGoNextDay else { return }
                        Haptic.tap(.light)
                        selectedDay = Day.add(selectedDay, 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(canGoNextDay ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: 30, height: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canGoNextDay)
                    .accessibilityIdentifier("dietNextDayButton")
                }
                .padding(.horizontal, 6)
                .frame(height: 40)
                .glassSurface(in: Capsule(), interactive: true)

                GlassCircleButton(systemName: "target", size: 40, iconSize: 17) {
                    Haptic.tap()
                    flow.showGoalSheet = true
                }
                .accessibilityIdentifier("dietGoalButton")

                if FeatureFlags.coachChat {
                    Menu {
                        Button {
                            Haptic.tap()
                            showCoach = true
                        } label: {
                            Label(
                                AppLang.isChinese ? "问大队长" : String(localized: "Ask Coach"),
                                systemImage: "sparkles"
                            )
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 40, height: 40)
                            .glassSurface(in: Circle(), interactive: true)
                    }
                    .sheet(isPresented: $showCoach) {
                        CoachView(
                            initialPrompt: AppLang.isChinese ? "帮我看看今天的饮食和蛋白还差多少" : "Review my diet and remaining protein today",
                            viewingContext: AppLang.isChinese ? "今日饮食（\(selectedDay)）" : "Today's Diet (\(selectedDay))"
                        )
                    }
                }
            }
        }
    }

    private var segmentControl: some View {
        let items: [(Int, String)] = [
            (0, AppLang.isChinese ? "今日" : "Today"),
            (1, AppLang.isChinese ? "食物库" : "Food Library"),
            (2, AppLang.isChinese ? "记录" : "History"),
        ]
        return HStack(spacing: 4) {
            ForEach(items, id: \.0) { item in
                let active = (tab == item.0)
                Button {
                    Haptic.tap(.light)
                    withAnimation(.snappy(duration: 0.22)) {
                        tab = item.0
                    }
                } label: {
                    Text(item.1)
                        .font(.system(size: 14, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background {
                            if active {
                                Capsule()
                                    .fill(scheme == .dark ? Color.white.opacity(0.14) : Color.white)
                                    .shadow(color: scheme == .light ? Color.black.opacity(0.06) : .clear, radius: 6, y: 2)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .dietCardSurface(cornerRadius: 20, shadowEnabled: false)
        .accessibilityIdentifier("dietSegmentPicker")
    }

    private func setupDemoIfNeeded() {
        switch DemoMode.screen {
        case "diet-search":
            tab = 1
            FoodDatabase.shared.loadInMemoryForDemo(DietFoodDBDemo.sampleBuiltinFoods())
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
            flow.demoLibrarySearchQuery = "鸡"
        case "diet-barcode":
            tab = 1
            flow.demoBarcodeImage = DietFoodDBDemo.renderSampleDishImage(
                title: "蛋白棒 20g PROTEIN",
                bg: UIColor(red: 0.86, green: 0.84, blue: 0.79, alpha: 1),
                accent: UIColor(red: 0.24, green: 0.21, blue: 0.19, alpha: 1)
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                flow.barcodeResult = DietFoodDBDemo.sampleBarcodeProduct()
            }
        case "diet-photo":
            tab = 1
            flow.demoManualInitialPhoto = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                flow.showManualFoodSheet = true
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
                    flow.demoEditingFood = withPhoto
                }
            }
        case "diet-goal":
            tab = 0
            store.dietGoal = DietGoal(kcal: 2200, protein: nil, carb: nil, fat: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                flow.showGoalSheet = true
            }
        case "diet-v4-today":
            tab = 0
            seedDietV4DemoData(expandLunch: true)
        case "diet-v4-add":
            tab = 0
            seedDietV4DemoData(expandLunch: false)
            addSheetMeal = .dinner
            let chickenPer = Nutrition(kcal: 165, protein: 31, fat: 3.6, carb: 0)
            let ricePer = Nutrition(kcal: 116, protein: 2.6, fat: 0.3, carb: 25.9)
            demoTrayItems = [
                DietTrayItem(
                    foodKey: DietFoodKey.make(foodId: nil, name: "鸡胸肉（熟）"),
                    name: "鸡胸肉（熟）",
                    per100: chickenPer,
                    grams: 150,
                    unitName: "块",
                    unitGrams: 120,
                    source: "常见食物",
                    meal: .dinner
                ),
                DietTrayItem(
                    foodKey: DietFoodKey.make(foodId: nil, name: "米饭"),
                    name: "米饭",
                    per100: ricePer,
                    grams: 200,
                    unitName: "碗",
                    unitGrams: 200,
                    unitLabel: "1 碗",
                    source: "常见食物",
                    meal: .dinner
                ),
            ]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showAddSheet = true
            }
        case "diet-v4-portion":
            tab = 0
            seedDietV4DemoData(expandLunch: false)
            let chickenPer = Nutrition(kcal: 165, protein: 31, fat: 3.6, carb: 0)
            var cal = Calendar.current
            cal.timeZone = .current
            let t1840 = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 18, minute: 40)) ?? Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                editingPortionSubject = DietPortionSubject(
                    mode: .addToTray,
                    foodKey: DietFoodKey.make(foodId: nil, name: "鸡胸肉（熟）"),
                    foodId: nil,
                    name: "鸡胸肉（熟）",
                    alias: "鸡胸",
                    sourceLabel: AppLang.isChinese ? "常见食物" : "Common food",
                    per100: chickenPer,
                    unitName: AppLang.isChinese ? "块" : "piece",
                    unitGrams: 120,
                    lastGrams: 150,
                    initialGrams: 150,
                    initialMeal: .dinner,
                    initialTime: t1840,
                    photoFile: nil,
                    rawSource: AppLang.isChinese ? "常见食物" : "Common food"
                )
            }
        case "diet-v4-goal":
            tab = 0
            seedDietV4DemoData(expandLunch: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                flow.showGoalSheet = true
            }
        default:
            if flow.pendingImportItems.isEmpty {
                flow.pendingImportTitle = AppLang.isChinese ? "食堂热量表" : "Canteen Menu"
                flow.pendingImportItems = DietDemoSupport.sampleImportedItems()
            }
            if let initialScanPayload {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    flow.scanPayload = initialScanPayload
                }
            }
        }
    }

    private func seedDietV4DemoData(expandLunch: Bool) {
        let today = store.todayProvider()
        let yest = Day.add(today, -1)
        let d2 = Day.add(today, -2)
        let d3 = Day.add(today, -3)
        let d5 = Day.add(today, -5)
        let now = Day.date(today).addingTimeInterval(18 * 3600)

        store.weights = [WeightRow(date: today, kg: 75.0)]
        store.dietGoal = DietGoal(
            kcal: 2300,
            protein: 140,
            carb: nil,
            fat: nil,
            splitByTraining: true,
            legBackKcal: 2500,
            upperKcal: 2350,
            cardioKcal: 2250,
            restKcal: 2050
        )

        // 本周训练分布（让今天是练腿日 +450 / +300，周一上肢、周二练背、周三休息、周四上肢、周五练腿、周六练腿）
        func makeWorkout(_ date: String, _ parts: [String]) -> Workout {
            var w = Workout()
            w.date = date
            w.parts = parts
            w.exercises = [Exercise(name: parts.contains("腿") ? "深蹲" : (parts.contains("背") ? "引体向上" : "卧推"), sets: [SetRow(w: "100", r: "8")])]
            return w
        }
        store.workouts = [
            makeWorkout(today, ["腿"]),
            makeWorkout(yest, ["背"]),
            makeWorkout(d2, ["胸"]),
            makeWorkout(d5, ["背"]),
            makeWorkout(Day.add(today, -6), ["胸"]),
        ]

        let suppId = UUID()
        store.mealLog = [
            // 今天早餐 460 kcal
            MealEntry(day: today, meal: .breakfast, name: "燕麦牛奶", grams: 250, total: Nutrition(kcal: 317, protein: 12, fat: 8, carb: 48), source: "常见食物", createdAt: now.addingTimeInterval(-36000)),
            MealEntry(day: today, meal: .breakfast, name: "煮鸡蛋", grams: 100, total: Nutrition(kcal: 143, protein: 12.8, fat: 9.5, carb: 1.1), source: "常见食物", createdAt: now.addingTimeInterval(-35900), unitLabel: "2 个"),
            // 今天午餐 960 kcal
            MealEntry(day: today, meal: .lunch, name: "鸡胸肉饭", grams: 380, total: Nutrition(kcal: 779, protein: 55.8, fat: 12.5, carb: 98.0), source: "常见食物", createdAt: now.addingTimeInterval(-21600), unitLabel: "1 份"),
            MealEntry(day: today, meal: .lunch, name: "全麦苏打饼干", grams: 45, total: Nutrition(kcal: 181, protein: 5.4, fat: 12.0, carb: 12.9), source: "拍照", createdAt: now.addingTimeInterval(-21500)),
            // 昨天晚餐 3 样 640 kcal（供「照昨天晚餐记一份」显示）
            MealEntry(day: yest, meal: .dinner, name: "鸡胸肉（熟）", grams: 150, total: Nutrition(kcal: 248, protein: 46.5, fat: 5.4, carb: 0), source: "常见食物", createdAt: now.addingTimeInterval(-86400)),
            MealEntry(day: yest, meal: .dinner, name: "米饭", grams: 200, total: Nutrition(kcal: 232, protein: 5.2, fat: 0.6, carb: 51.8), source: "常见食物", createdAt: now.addingTimeInterval(-86300), unitLabel: "1 碗"),
            MealEntry(day: yest, meal: .dinner, name: "西兰花（炒）", grams: 120, total: Nutrition(kcal: 64, protein: 4.2, fat: 2.0, carb: 7.2), source: "常见食物", createdAt: now.addingTimeInterval(-86200)),
            MealEntry(day: yest, meal: .dinner, name: "希腊酸奶", grams: 120, total: Nutrition(kcal: 96, protein: 10.0, fat: 2.0, carb: 8.0), source: "常见食物", createdAt: now.addingTimeInterval(-86100), unitLabel: "1 杯"),
            // 前天/大前天晚餐常吃记录（满足近 30 天 ≥ 2 次，触发蛋白建议卡「再来一份鸡胸肉就够了」）
            MealEntry(day: d2, meal: .dinner, name: "鸡胸肉（熟）", grams: 150, total: Nutrition(kcal: 248, protein: 46.5, fat: 5.4, carb: 0), source: "常见食物", createdAt: now.addingTimeInterval(-172800)),
            MealEntry(day: d2, meal: .dinner, name: "米饭", grams: 200, total: Nutrition(kcal: 232, protein: 5.2, fat: 0.6, carb: 51.8), source: "常见食物", createdAt: now.addingTimeInterval(-172700), unitLabel: "1 碗"),
            MealEntry(day: d3, meal: .dinner, name: "鸡胸肉（熟）", grams: 150, total: Nutrition(kcal: 248, protein: 46.5, fat: 5.4, carb: 0), source: "常见食物", createdAt: now.addingTimeInterval(-259200)),
            MealEntry(day: d3, meal: .dinner, name: "西兰花（炒）", grams: 120, total: Nutrition(kcal: 64, protein: 4.2, fat: 2.0, carb: 7.2), source: "常见食物", createdAt: now.addingTimeInterval(-259100)),
            MealEntry(day: d3, meal: .dinner, name: "煮鸡蛋", grams: 100, total: Nutrition(kcal: 143, protein: 12.8, fat: 9.5, carb: 1.1), source: "常见食物", createdAt: now.addingTimeInterval(-259000), unitLabel: "2 个"),
            // 今天加餐：补剂柜同步的乳清蛋白粉（展示「补剂柜」描边标签）
            MealEntry(day: today, meal: .snack, name: "乳清蛋白粉", grams: 30, total: Nutrition(kcal: 120, protein: 24, fat: 1.5, carb: 3), source: "supplement", createdAt: now.addingTimeInterval(-3600), supplementId: suppId, unitLabel: "1 勺 30 g"),
        ]

        // 若是目标页截图，权重/蛋白质设为自动 120g（75 × 1.6）以完美贴合效果图 diet-v4-goal.png
        if DemoMode.screen == "diet-v4-goal" {
            store.dietGoal.protein = nil
        }

        expandedMeals = expandLunch ? [.lunch] : []
    }
}

/// 隔离扫描/扫码/目标等弹窗监听，避免任何扫描进度变化引起 DietView 与各分栏重算
private struct DietFlowSheetsModifier: ViewModifier {
    @EnvironmentObject var store: Store
    @ObservedObject var flow: DietFlowModel
    let onSwitchTab: (Int) -> Void

    func body(content: Content) -> some View {
        content
            .overlay {
                if flow.isProcessingScan || flow.isLookingUpBarcode {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        GlassCard(cornerRadius: 22, padding: 20, alignment: .center) {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .controlSize(.regular)
                                Text(
                                    flow.isLookingUpBarcode
                                        ? (AppLang.isChinese ? "正在查询条形码…" : "Looking up barcode…")
                                        : (flow.scanMode == .calorieTableImport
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
            .confirmationDialog(
                flow.scanMode == .calorieTableImport
                    ? (AppLang.isChinese ? "拍热量表导入" : "Import Calorie Chart")
                    : (AppLang.isChinese ? "识别食物营养" : "Scan Nutrition"),
                isPresented: $flow.showSourceChooser,
                titleVisibility: .visible
            ) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(AppLang.isChinese ? "拍照" : "Take Photo") {
                        flow.showCamera = true
                    }
                }
                Button(AppLang.isChinese ? "从相册选择" : "Choose from Photos") {
                    flow.showPhotoPicker = true
                }
                Button(AppLang.isChinese ? "手动填写" : "Enter Manually") {
                    let importMode = flow.scanMode == .calorieTableImport
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if importMode {
                            flow.showManualFoodSheet = true
                        } else {
                            flow.openManualScanResult()
                        }
                    }
                }
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $flow.showCamera) {
                DietCameraSheet { image in
                    flow.showCamera = false
                    if let image {
                        flow.processImage(image, mode: flow.scanMode) { onSwitchTab(1) }
                    }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $flow.showPhotoPicker, selection: $flow.pickedPhoto, matching: .images)
            .onChange(of: flow.pickedPhoto) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let img = await Task.detached(priority: .userInitiated) {
                            FoodPhotoStore.decodeImage(from: data, maxPixel: 1800)
                        }.value
                        if let img {
                            flow.processImage(img, mode: flow.scanMode) { onSwitchTab(1) }
                        }
                    }
                    flow.pickedPhoto = nil
                }
            }
            .sheet(item: $flow.scanPayload) { payload in
                DietScanResultSheet(
                    payload: payload,
                    pendingBarcode: flow.pendingBarcodeForScan,
                    onRetake: {
                        flow.scanPayload = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            flow.launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: true)
                        }
                    },
                    onSave: { food, grams, meal, saveToLibrary in
                        var finalFood = food
                        if let bc = flow.pendingBarcodeForScan, !bc.isEmpty, (finalFood.barcode ?? "").isEmpty {
                            finalFood.barcode = bc
                        }
                        flow.pendingBarcodeForScan = nil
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
            .fullScreenCover(isPresented: $flow.showGoalSheet) {
                DietGoalView()
            }
            .sheet(isPresented: $flow.showManualFoodSheet) {
                FoodEditorSheet(editingFood: nil, initialPhoto: flow.demoManualInitialPhoto) { _ in
                    flow.demoManualInitialPhoto = nil
                }
                .presentationDetents([.large])
            }
            .fullScreenCover(isPresented: $flow.showBarcodeScanner) {
                BarcodeScannerSheet { code in
                    flow.handleScannedBarcode(code, store: store) { localFood in
                        flow.demoPickedFood = (localFood, false)
                    }
                }
                .ignoresSafeArea()
            }
            .sheet(item: $flow.barcodeResult) { product in
                BarcodeResultSheet(
                    product: product,
                    demoBannerImage: flow.demoBarcodeImage,
                    onSaveToLibrary: { item in
                        store.upsertFood(item)
                    },
                    onAddToMeal: { item, grams, meal, displaySource in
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
                        onSwitchTab(0)
                    }
                )
                .presentationDetents([.large])
            }
            .alert(flow.barcodeAlertTitle, isPresented: $flow.showBarcodeAlert) {
                Button(AppLang.isChinese ? "拍营养成分表" : "Scan Nutrition Label") {
                    flow.launchScan(mode: .singleLabelOrIngredients, preferCameraDirectly: false)
                }
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {
                    flow.pendingBarcodeForScan = nil
                }
            } message: {
                Text(flow.barcodeAlertMessage)
            }
            .alert(flow.scanAlertTitle, isPresented: $flow.showScanAlert) {
                Button(AppLang.isChinese ? "手动填写" : "Enter Manually") {
                    let fallback = flow.scanAlertFallbackItem
                    flow.scanAlertFallbackItem = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if let fallback {
                            flow.scanPayload = fallback
                        } else {
                            flow.showManualFoodSheet = true
                        }
                    }
                }
                Button(AppLang.isChinese ? "知道了" : "OK", role: .cancel) {
                    flow.scanAlertFallbackItem = nil
                }
            } message: {
                Text(flow.scanAlertMessage)
            }
    }
}
