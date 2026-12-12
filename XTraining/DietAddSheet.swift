import SwiftUI
import PhotosUI
import UIKit

// MARK: - 2. 添加面板（对照 diet-v4-add.png：搜索、拍照、扫条码、只记热量、常吃/最近/我的食物、餐盘）

struct DietAddSheet: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var foodDB = FoodDatabase.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let day: String
    let initialMeal: DietMeal
    var initialTrayItems: [DietTrayItem] = []
    var onCommitted: (DietMeal) -> Void

    enum ListTab: Int, CaseIterable {
        case frequent = 0
        case recent = 1
        case mine = 2
    }

    @State private var meal: DietMeal
    @State private var listTab: ListTab = .frequent
    @State private var searchText: String = ""
    @State private var debouncedQuery: String = ""
    @State private var searchLimit: Int = 50
    @State private var tray: [DietTrayItem] = []
    @State private var showTrayDetail: Bool = false

    @State private var portionSubject: DietPortionSubject? = nil
    @State private var showQuickKcal: Bool = false

    // 拍照 & 扫码（结果均放入餐盘）
    @State private var showPhotoSourceDialog = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem? = nil
    @State private var isProcessingScan = false
    @State private var scanPayload: DietScanPayload? = nil
    @State private var scanAlertMessage: String? = nil

    @State private var showBarcodeScanner = false
    @State private var isLookingUpBarcode = false
    @State private var barcodeResult: OFFProductResult? = nil
    @State private var pendingBarcode: String? = nil
    @State private var barcodeAlertMessage: String? = nil

    init(
        day: String,
        initialMeal: DietMeal,
        initialTrayItems: [DietTrayItem] = [],
        onCommitted: @escaping (DietMeal) -> Void
    ) {
        self.day = day
        self.initialMeal = initialMeal
        self.initialTrayItems = initialTrayItems
        self.onCommitted = onCommitted
        _meal = State(initialValue: initialMeal)
        _tray = State(initialValue: initialTrayItems)
    }

    private var trayKeys: Set<String> {
        Set(tray.map(\.foodKey))
    }

    private var trayTotals: Nutrition {
        tray.reduce(.zero) { $0 + $1.total }
    }

    private var trimmedQuery: String {
        debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchedMyFoods: [FoodItem] {
        let q = trimmedQuery.lowercased()
        guard !q.isEmpty else { return store.foods }
        return store.foods.filter { $0.name.lowercased().contains(q) }
    }

    private var matchedBuiltinFoods: [BuiltinFood] {
        guard !trimmedQuery.isEmpty else { return [] }
        return FoodDatabase.search(trimmedQuery, in: foodDB.items, limit: searchLimit)
    }

    private var frequentItems: [DietFrequentItem] {
        store.frequentDietFoods(for: meal)
    }

    private var recentItems: [DietFrequentItem] {
        store.recentDietFoods
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            DietAmbientBackground()

            VStack(spacing: 14) {
                topBar
                searchBar
                quickActionRow
                if trimmedQuery.isEmpty {
                    segmentedBar
                }
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        if !trimmedQuery.isEmpty {
                            searchResultsSection
                        } else {
                            tabListSection
                        }
                    }
                    .padding(.bottom, tray.isEmpty ? 32 : 112)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            if !tray.isEmpty {
                trayBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if isProcessingScan || isLookingUpBarcode {
                processingOverlay
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: tray.isEmpty)
        .trackPerfPage("饮食-添加")
        .task(id: searchText) {
            let q = searchText
            if q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                debouncedQuery = ""
                searchLimit = 50
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            debouncedQuery = q
            searchLimit = 50
        }
        .task {
            // 面板出现动画结束后再静默检查内置库更新，不阻塞动画帧
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled else { return }
            await FoodDatabase.shared.refreshIfNeeded()
        }
        .sheet(item: $portionSubject) { subject in
            DietPortionSheet(subject: subject) { item in
                upsertTrayItem(item)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showQuickKcal) {
            DietQuickKcalSheet(meal: meal) { item in
                upsertTrayItem(item)
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showTrayDetail) {
            DietTrayDetailSheet(
                meal: meal,
                tray: $tray,
                onEditItem: { item in
                    showTrayDetail = false
                    let lastG = store.lastPortion(foodId: item.foodId, name: item.name)?.grams
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        portionSubject = .fromTrayItem(item, lastGrams: lastG)
                    }
                },
                onCommit: {
                    showTrayDetail = false
                    commitTray()
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            AppLang.isChinese ? "拍营养成分表" : "Scan Nutrition Label",
            isPresented: $showPhotoSourceDialog,
            titleVisibility: .visible
        ) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(AppLang.isChinese ? "拍照" : "Take Photo") { showCamera = true }
            }
            Button(AppLang.isChinese ? "从相册选择" : "Choose from Photos") { showPhotoPicker = true }
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showCamera) {
            DietCameraSheet { image in
                showCamera = false
                if let image { processScannedImage(image) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let img = await Task.detached(priority: .userInitiated) {
                        FoodPhotoStore.decodeImage(from: data, maxPixel: 1800)
                    }.value
                    if let img { processScannedImage(img) }
                }
                pickedPhoto = nil
            }
        }
        .sheet(item: $scanPayload) { payload in
            DietScanResultSheet(
                payload: payload,
                pendingBarcode: pendingBarcode,
                onRetake: {
                    scanPayload = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        launchCameraOrPicker()
                    }
                },
                onSave: { food, grams, chosenMeal, saveToLibrary in
                    var finalFood = food
                    if let bc = pendingBarcode, !bc.isEmpty, (finalFood.barcode ?? "").isEmpty {
                        finalFood.barcode = bc
                    }
                    pendingBarcode = nil
                    if saveToLibrary { store.upsertFood(finalFood) }
                    meal = chosenMeal
                    let item = DietTrayItem(
                        foodKey: DietFoodKey.make(foodId: saveToLibrary ? finalFood.id : nil, name: finalFood.name),
                        foodId: saveToLibrary ? finalFood.id : nil,
                        name: finalFood.name,
                        per100: finalFood.per,
                        grams: grams,
                        unitName: finalFood.unitName,
                        unitGrams: finalFood.unitGrams,
                        photoFile: finalFood.photoFile,
                        source: finalFood.source,
                        meal: chosenMeal
                    )
                    upsertTrayItem(item)
                    Haptic.success()
                }
            )
            .presentationDetents([.large])
        }
        .fullScreenCover(isPresented: $showBarcodeScanner) {
            BarcodeScannerSheet { code in
                handleBarcode(code)
            }
            .ignoresSafeArea()
        }
        .sheet(item: $barcodeResult) { product in
            BarcodeResultSheet(
                product: product,
                onSaveToLibrary: { item in
                    store.upsertFood(item)
                },
                onAddToMeal: { item, grams, chosenMeal, displaySource in
                    store.upsertFood(item)
                    meal = chosenMeal
                    let trayItem = DietTrayItem(
                        foodKey: DietFoodKey.make(foodId: item.id, name: item.name),
                        foodId: item.id,
                        name: item.name,
                        per100: item.per,
                        grams: grams,
                        unitName: item.unitName,
                        unitGrams: item.unitGrams,
                        photoFile: item.photoFile,
                        source: displaySource,
                        meal: chosenMeal
                    )
                    upsertTrayItem(trayItem)
                    Haptic.success()
                }
            )
            .presentationDetents([.large])
        }
        .alert(AppLang.isChinese ? "识别未完成" : "Scan Incomplete", isPresented: Binding(get: { scanAlertMessage != nil }, set: { if !$0 { scanAlertMessage = nil } })) {
            Button(AppLang.isChinese ? "知道了" : "OK") { scanAlertMessage = nil }
        } message: {
            Text(scanAlertMessage ?? "")
        }
        .alert(AppLang.isChinese ? "条码暂未收录" : "Barcode Not Found", isPresented: Binding(get: { barcodeAlertMessage != nil }, set: { if !$0 { barcodeAlertMessage = nil } })) {
            Button(AppLang.isChinese ? "拍营养成分表" : "Scan Nutrition Label") {
                barcodeAlertMessage = nil
                launchCameraOrPicker()
            }
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {
                barcodeAlertMessage = nil
                pendingBarcode = nil
            }
        } message: {
            Text(barcodeAlertMessage ?? "")
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        ZStack {
            HStack {
                GlassCircleButton(systemName: "xmark", size: 40, iconSize: 15) {
                    Haptic.tap()
                    dismiss()
                }
                .accessibilityIdentifier("dietAddCloseButton")
                Spacer()
            }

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
                    Text(AppLang.isChinese ? "记到\(meal.title)" : "Add to \(meal.title)")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .tint(.primary)
            .accessibilityIdentifier("dietAddMealMenu")
        }
    }

    // MARK: - 全圆搜索框

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(
                AppLang.isChinese ? "搜索食物、品牌" : "Search food or brand",
                text: $searchText
            )
            .font(.system(size: 15))
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            .accessibilityIdentifier("dietAddSearchField")

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .dietCardSurface(cornerRadius: 22, shadowEnabled: false)
    }

    // MARK: - 三个并排方块快捷按钮

    private var quickActionRow: some View {
        HStack(spacing: 10) {
            quickActionTile(
                icon: "camera",
                title: AppLang.isChinese ? "拍一下" : "Scan"
            ) {
                Haptic.tap()
                launchCameraOrPicker()
            }
            quickActionTile(
                icon: "barcode.viewfinder",
                title: AppLang.isChinese ? "扫条码" : "Barcode"
            ) {
                Haptic.tap()
                showBarcodeScanner = true
            }
            quickActionTile(
                icon: "bolt",
                title: AppLang.isChinese ? "只记热量" : "Quick kcal"
            ) {
                Haptic.tap()
                showQuickKcal = true
            }
        }
    }

    private func quickActionTile(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .dietCardSurface(cornerRadius: 20, shadowEnabled: false)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressScale())
    }

    // MARK: - 分段控件（晚上常吃 / 最近 / 我的食物）

    private var segmentedBar: some View {
        let tabs: [(ListTab, String)] = [
            (.frequent, meal.frequentTabTitle),
            (.recent, AppLang.isChinese ? "最近" : "Recent"),
            (.mine, AppLang.isChinese ? "我的食物" : "My Foods"),
        ]
        return HStack(spacing: 4) {
            ForEach(tabs, id: \.0.rawValue) { item in
                let active = (listTab == item.0)
                Button {
                    Haptic.tap(.light)
                    withAnimation(.snappy(duration: 0.2)) {
                        listTab = item.0
                    }
                } label: {
                    Text(item.1)
                        .font(.system(size: 14, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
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
        .padding(4)
        .dietCardSurface(cornerRadius: 22, shadowEnabled: false)
    }

    // MARK: - 列表内容

    @ViewBuilder
    private var tabListSection: some View {
        switch listTab {
        case .frequent:
            if frequentItems.isEmpty {
                emptyListHint(
                    AppLang.isChinese ? "这个餐次还没常吃记录" : "No usual foods for this meal yet",
                    sub: AppLang.isChinese ? "用上方搜索、拍照或切到「最近 / 我的食物」添加" : "Search, scan, or check Recent / My Foods"
                )
            } else {
                DietCard(cornerRadius: 28, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(frequentItems.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { GlassDivider(inset: 72) }
                            let linked = linkedFood(foodId: item.foodId, name: item.name)
                            DietAddFoodRow(
                                name: item.name,
                                alias: nil,
                                photoFile: linked?.photoFile,
                                subtitle: lastPortionSubtitle(grams: item.lastGrams, unitLabel: item.unitLabel, kcal: item.lastTotal.kcal),
                                inTray: trayKeys.contains(item.id),
                                onTapRow: {
                                    Haptic.tap()
                                    portionSubject = .fromFrequent(item, linkedFood: linked, meal: meal)
                                },
                                onTapQuickAdd: {
                                    toggleFrequentInTray(item, linked: linked)
                                }
                            )
                            .equatable()
                        }
                    }
                }
            }

        case .recent:
            if recentItems.isEmpty {
                emptyListHint(
                    AppLang.isChinese ? "最近还没有记录" : "No recent foods",
                    sub: AppLang.isChinese ? "记过一次后会自动出现在这里" : "Foods you log will show up here"
                )
            } else {
                DietCard(cornerRadius: 28, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(recentItems.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { GlassDivider(inset: 72) }
                            let linked = linkedFood(foodId: item.foodId, name: item.name)
                            DietAddFoodRow(
                                name: item.name,
                                alias: nil,
                                photoFile: linked?.photoFile,
                                subtitle: lastPortionSubtitle(grams: item.lastGrams, unitLabel: item.unitLabel, kcal: item.lastTotal.kcal),
                                inTray: trayKeys.contains(item.id),
                                onTapRow: {
                                    Haptic.tap()
                                    portionSubject = .fromFrequent(item, linkedFood: linked, meal: meal)
                                },
                                onTapQuickAdd: {
                                    toggleFrequentInTray(item, linked: linked)
                                }
                            )
                            .equatable()
                        }
                    }
                }
            }

        case .mine:
            if store.foods.isEmpty {
                emptyListHint(
                    AppLang.isChinese ? "我的食物库还是空的" : "Your food library is empty",
                    sub: AppLang.isChinese ? "拍营养成分表或扫条码会自动保存进来" : "Scanned labels and barcodes save here"
                )
            } else {
                DietCard(cornerRadius: 28, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(store.foods.enumerated()), id: \.element.id) { idx, food in
                            if idx > 0 { GlassDivider(inset: 72) }
                            let key = DietFoodKey.make(foodId: food.id, name: food.name)
                            let lp = store.lastPortion(foodId: food.id, name: food.name)
                            DietAddFoodRow(
                                name: food.name,
                                alias: nil,
                                photoFile: food.photoFile,
                                subtitle: foodSubtitle(food: food, lastPortion: lp),
                                inTray: trayKeys.contains(key),
                                onTapRow: {
                                    Haptic.tap()
                                    portionSubject = .fromFood(food, lastPortion: lp, meal: meal)
                                },
                                onTapQuickAdd: {
                                    toggleMyFoodInTray(food, lastPortion: lp)
                                }
                            )
                            .equatable()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        let mine = matchedMyFoods
        let builtins = matchedBuiltinFoods
        if mine.isEmpty && builtins.isEmpty {
            emptyListHint(
                AppLang.isChinese ? "没找到「\(trimmedQuery)」" : "No results for \"\(trimmedQuery)\"",
                sub: AppLang.isChinese ? "可以试试「拍一下」「扫条码」或「只记热量」" : "Try Scan, Barcode, or Quick kcal above"
            )
        } else {
            if !mine.isEmpty {
                sectionCaption(AppLang.isChinese ? "我的食物" : "My Foods")
                DietCard(cornerRadius: 28, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(mine.enumerated()), id: \.element.id) { idx, food in
                            if idx > 0 { GlassDivider(inset: 72) }
                            let key = DietFoodKey.make(foodId: food.id, name: food.name)
                            let lp = store.lastPortion(foodId: food.id, name: food.name)
                            DietAddFoodRow(
                                name: food.name,
                                alias: nil,
                                photoFile: food.photoFile,
                                subtitle: foodSubtitle(food: food, lastPortion: lp),
                                inTray: trayKeys.contains(key),
                                onTapRow: {
                                    Haptic.tap()
                                    portionSubject = .fromFood(food, lastPortion: lp, meal: meal)
                                },
                                onTapQuickAdd: {
                                    toggleMyFoodInTray(food, lastPortion: lp)
                                }
                            )
                            .equatable()
                        }
                    }
                }
            }

            if !builtins.isEmpty {
                sectionCaption(AppLang.isChinese ? "常见食物" : "Common Foods")
                DietCard(cornerRadius: 28, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(builtins.enumerated()), id: \.element.id) { idx, bf in
                            if idx > 0 { GlassDivider(inset: 72) }
                            let name = bf.displayName
                            let key = DietFoodKey.make(foodId: nil, name: name)
                            let lp = store.lastPortion(foodId: nil, name: name)
                            DietAddFoodRow(
                                name: name,
                                alias: bf.alias?.joined(separator: " "),
                                photoFile: store.foodPhotoFile(foodId: nil, name: name),
                                subtitle: builtinSubtitle(bf, lastPortion: lp),
                                inTray: trayKeys.contains(key),
                                onTapRow: {
                                    Haptic.tap()
                                    portionSubject = .fromBuiltin(bf, lastPortion: lp, meal: meal, photoFile: store.foodPhotoFile(foodId: nil, name: name))
                                },
                                onTapQuickAdd: {
                                    toggleBuiltinInTray(bf, lastPortion: lp)
                                }
                            )
                            .equatable()
                            .onAppear {
                                if idx == builtins.count - 5 && builtins.count >= searchLimit {
                                    searchLimit += 50
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func sectionCaption(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 4)
    }

    private func emptyListHint(_ title: String, sub: String) -> some View {
        DietCard(cornerRadius: 28, padding: 24, alignment: .center) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(sub)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 底部浮动真玻璃餐盘条

    private var trayBar: some View {
        let tot = trayTotals
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return HStack(spacing: 12) {
            Button {
                Haptic.tap()
                showTrayDetail = true
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        AppLang.isChinese
                            ? "\(tray.count) 样 · \(Int(tot.kcal.rounded())) kcal"
                            : "\(tray.count) items · \(Int(tot.kcal.rounded())) kcal"
                    )
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                    Text(
                        AppLang.isChinese
                            ? "蛋白 \(Int(tot.protein.rounded())) g · 碳水 \(Int(tot.carb.rounded())) g"
                            : "P \(Int(tot.protein.rounded())) g · C \(Int(tot.carb.rounded())) g"
                    )
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dietTraySummaryButton")

            DietAccentPillButton(
                title: AppLang.isChinese ? "记入\(meal.title)" : "Log \(meal.title)",
                height: 46,
                fontSize: 16,
                horizontalPadding: 20,
                fullWidth: false
            ) {
                commitTray()
            }
            .accessibilityIdentifier("dietTrayCommitButton")
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .glassSurface(in: shape)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var processingOverlay: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            DietCard(cornerRadius: 22, padding: 20, alignment: .center) {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(
                        isLookingUpBarcode
                            ? (AppLang.isChinese ? "正在查询条形码…" : "Looking up barcode…")
                            : (AppLang.isChinese ? "正在识别营养成分…" : "Recognizing nutrition label…")
                    )
                    .font(.system(size: 15, weight: .medium))
                }
            }
            .frame(maxWidth: 240)
        }
    }

    // MARK: - 业务逻辑

    private func linkedFood(foodId: UUID?, name: String) -> FoodItem? {
        if let fid = foodId, let f = store.foods.first(where: { $0.id == fid }) { return f }
        let norm = DietFoodKey.normalizedName(name)
        return store.foods.first { DietFoodKey.normalizedName($0.name) == norm }
    }

    private func lastPortionSubtitle(grams: Double, unitLabel: String?, kcal: Double) -> String {
        let portion = unitLabel ?? "\(Int(grams.rounded())) g"
        return AppLang.isChinese
            ? "上次 \(portion) · \(Int(kcal.rounded())) kcal"
            : "Last \(portion) · \(Int(kcal.rounded())) kcal"
    }

    private func foodSubtitle(food: FoodItem, lastPortion: LastPortion?) -> String {
        if let lp = lastPortion {
            return lastPortionSubtitle(grams: lp.grams, unitLabel: lp.unitLabel, kcal: lp.total.kcal)
        }
        if let uName = food.unitName, !uName.isEmpty, let ug = food.unitGrams, ug > 0 {
            let k = Int(food.per.scaled(grams: ug).kcal.rounded())
            return AppLang.isChinese ? "每\(uName) \(Int(ug.rounded())) g · \(k) kcal" : "1 \(uName) (\(Int(ug.rounded())) g) · \(k) kcal"
        }
        return AppLang.isChinese ? "每 100 g · \(Int(food.per.kcal.rounded())) kcal" : "100 g · \(Int(food.per.kcal.rounded())) kcal"
    }

    private func builtinSubtitle(_ bf: BuiltinFood, lastPortion: LastPortion?) -> String {
        if let lp = lastPortion {
            return lastPortionSubtitle(grams: lp.grams, unitLabel: lp.unitLabel, kcal: lp.total.kcal)
        }
        if let uName = bf.unit, !uName.isEmpty, let ug = bf.unitGrams, ug > 0 {
            let k = Int(bf.nutrition.scaled(grams: ug).kcal.rounded())
            return AppLang.isChinese ? "1 \(uName) \(Int(ug.rounded())) g · \(k) kcal" : "1 \(uName) (\(Int(ug.rounded())) g) · \(k) kcal"
        }
        return AppLang.isChinese ? "每 100 g · \(Int(bf.kcal.rounded())) kcal" : "100 g · \(Int(bf.kcal.rounded())) kcal"
    }

    private func toggleFrequentInTray(_ item: DietFrequentItem, linked: FoodItem?) {
        Haptic.tap()
        if tray.contains(where: { $0.foodKey == item.id }) {
            tray.removeAll { $0.foodKey == item.id }
            return
        }
        let trayItem = DietTrayItem(
            foodKey: item.id,
            foodId: item.foodId ?? linked?.id,
            name: item.name,
            per100: linked?.per ?? item.lastPer100,
            grams: item.lastGrams,
            unitName: linked?.unitName,
            unitGrams: linked?.unitGrams,
            unitLabel: item.unitLabel,
            photoFile: linked?.photoFile,
            source: item.source,
            meal: meal
        )
        tray.append(trayItem)
    }

    private func toggleMyFoodInTray(_ food: FoodItem, lastPortion: LastPortion?) {
        Haptic.tap()
        let key = DietFoodKey.make(foodId: food.id, name: food.name)
        if tray.contains(where: { $0.foodKey == key }) {
            tray.removeAll { $0.foodKey == key }
            return
        }
        let g = lastPortion?.grams ?? food.unitGrams ?? 100
        let label = lastPortion?.unitLabel ?? (food.unitName.map { "1 \($0)" })
        let trayItem = DietTrayItem(
            foodKey: key,
            foodId: food.id,
            name: food.name,
            per100: food.per,
            grams: g,
            unitName: food.unitName,
            unitGrams: food.unitGrams,
            unitLabel: lastPortion != nil ? lastPortion?.unitLabel : (food.unitGrams != nil ? label : nil),
            photoFile: food.photoFile,
            source: food.source,
            meal: meal
        )
        tray.append(trayItem)
    }

    private func toggleBuiltinInTray(_ bf: BuiltinFood, lastPortion: LastPortion?) {
        Haptic.tap()
        let name = bf.displayName
        let key = DietFoodKey.make(foodId: nil, name: name)
        if tray.contains(where: { $0.foodKey == key }) {
            tray.removeAll { $0.foodKey == key }
            return
        }
        let g = lastPortion?.grams ?? bf.unitGrams ?? 100
        let unitLbl = lastPortion?.unitLabel ?? (bf.unit != nil && bf.unitGrams != nil ? "1 \(bf.unit!)" : nil)
        let trayItem = DietTrayItem(
            foodKey: key,
            foodId: nil,
            name: name,
            alias: bf.alias?.joined(separator: " "),
            per100: bf.nutrition,
            grams: g,
            unitName: bf.unit,
            unitGrams: bf.unitGrams,
            unitLabel: unitLbl,
            photoFile: store.foodPhotoFile(foodId: nil, name: name),
            source: AppLang.isChinese ? "常见食物" : "Common food",
            meal: meal
        )
        tray.append(trayItem)
    }

    private func upsertTrayItem(_ item: DietTrayItem) {
        meal = item.meal
        if let idx = tray.firstIndex(where: { $0.id == item.id }) {
            tray[idx] = item
        } else if let idx = tray.firstIndex(where: { $0.foodKey == item.foodKey }) {
            tray[idx] = item
        } else {
            tray.append(item)
        }
    }

    private func commitTray() {
        guard !tray.isEmpty else { return }
        Haptic.success()
        for item in tray {
            var entry = item.toMealEntry(day: day)
            entry.meal = meal
            store.addMealEntry(entry)
        }
        let committedMeal = meal
        tray.removeAll()
        onCommitted(committedMeal)
        dismiss()
    }

    private func launchCameraOrPicker() {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            showPhotoSourceDialog = true
        } else {
            showPhotoPicker = true
        }
    }

    private func processScannedImage(_ image: UIImage) {
        isProcessingScan = true
        Task {
            do {
                let ocr = try await DietScan.recognizeText(from: image)
                guard !ocr.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw DietScanError.emptyOCR
                }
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
                        initialMeal: meal
                    )
                    return
                }
                let ai = try await DietScan.analyzeWithAI(ocrText: ocr.text, mode: .singleLabelOrIngredients)
                if let first = ai.items.first {
                    isProcessingScan = false
                    scanPayload = DietScanPayload(
                        item: first,
                        basisLabel: AppLang.isChinese ? "每100克" : "per 100g",
                        rawEnergyKJ: nil,
                        estimated: ai.estimated || local.hasIngredientsOnly,
                        hasMacroMismatch: first.per.hasMacroMismatch,
                        image: image,
                        energyBox: ocr.energyBox,
                        initialGrams: first.unitGrams ?? 100,
                        initialMeal: meal
                    )
                } else {
                    throw DietScanError.aiParseFailed
                }
            } catch {
                isProcessingScan = false
                scanAlertMessage = error.localizedDescription
            }
        }
    }

    private func handleBarcode(_ code: String) {
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if let local = store.food(byBarcode: cleaned) {
            let lp = store.lastPortion(foodId: local.id, name: local.name)
            portionSubject = .fromFood(local, lastPortion: lp, meal: meal)
            return
        }
        isLookingUpBarcode = true
        Task {
            let outcome = await OpenFoodFacts.lookup(barcode: cleaned)
            isLookingUpBarcode = false
            switch outcome {
            case .found(let product):
                barcodeResult = product
            case .notFound:
                pendingBarcode = cleaned
                barcodeAlertMessage = AppLang.isChinese
                    ? "这个条码还没收录，拍一下营养成分表"
                    : "This barcode isn't in the database yet. Scan the nutrition label instead."
            case .networkError:
                pendingBarcode = cleaned
                barcodeAlertMessage = AppLang.isChinese
                    ? "网络不好，先拍营养成分表"
                    : "Poor connection. Scan the nutrition label instead."
            }
        }
    }
}

// MARK: - Equatable 食物行

struct DietAddFoodRow: View, Equatable {
    let name: String
    let alias: String?
    let photoFile: String?
    let subtitle: String
    let inTray: Bool
    let onTapRow: () -> Void
    let onTapQuickAdd: () -> Void

    @Environment(\.colorScheme) private var scheme

    static func == (lhs: DietAddFoodRow, rhs: DietAddFoodRow) -> Bool {
        lhs.name == rhs.name
            && lhs.alias == rhs.alias
            && lhs.photoFile == rhs.photoFile
            && lhs.subtitle == rhs.subtitle
            && lhs.inTray == rhs.inTray
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTapRow) {
                HStack(spacing: 12) {
                    FoodThumb(name: name, alias: alias, photoFile: photoFile, size: 44)
                        .equatable()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onTapQuickAdd) {
                ZStack {
                    Circle()
                        .fill(inTray ? Theme.accent : DietPalette.chipFill(scheme))
                        .frame(width: 34, height: 34)
                    Image(systemName: inTray ? "checkmark" : "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(inTray ? (Skin.current == .x ? Color(.systemBackground) : .white) : .primary)
                }
                .contentShape(Circle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(inTray ? "Remove from tray" : "Add to tray")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

