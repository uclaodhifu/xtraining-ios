import SwiftUI
import PhotosUI
import UIKit

// MARK: - 2. 添加面板（挑食物用 DietFoodPicker，这里管餐次、拍照和扫码）

struct DietAddSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    let day: String
    let initialMeal: DietMeal
    var initialTrayItems: [DietTrayItem] = []
    var onCommitted: (DietMeal) -> Void

    @StateObject private var tray: DietTrayModel
    @StateObject private var flow = DietFlowModel()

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
        _tray = StateObject(wrappedValue: DietTrayModel(items: initialTrayItems, meal: initialMeal))
    }

    var body: some View {
        ZStack {
            DietAmbientBackground()

            VStack(spacing: 12) {
                topBar.padding(.horizontal, 16)
                DietFoodPicker(
                    tray: tray,
                    flow: flow,
                    day: day,
                    isLibrary: false,
                    onScan: launchCameraOrPicker,
                    onBarcode: { showBarcodeScanner = true },
                    onCommitted: { meal in
                        onCommitted(meal)
                        dismiss()
                    }
                )
            }
            .padding(.top, 14)
            .frame(maxWidth: 720)

            if isProcessingScan || isLookingUpBarcode {
                processingOverlay
            }
        }
        .trackPerfPage("饮食-添加")
        .task {
            // 面板出现动画结束后再静默检查内置库更新，不阻塞动画帧
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled else { return }
            await FoodDatabase.shared.refreshIfNeeded()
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
                    tray.meal = chosenMeal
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
                    tray.upsert(item)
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
                    tray.meal = chosenMeal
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
                    tray.upsert(trayItem)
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
                        tray.meal = m
                    } label: {
                        if m == tray.meal {
                            Label(m.title, systemImage: "checkmark")
                        } else {
                            Text(m.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(AppLang.isChinese ? "记到\(tray.meal.title)" : "Add to \(tray.meal.title)")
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
                        initialMeal: tray.meal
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
                        initialMeal: tray.meal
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
            flow.demoPickedFood = (local, false)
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
