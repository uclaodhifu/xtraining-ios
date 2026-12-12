import SwiftUI
import PhotosUI
import UIKit

// MARK: - 食物缩略图（44×44：有照片圆角 10 铺满，无照片灰色圆圈 + 首字，无彩色无 emoji）

struct FoodThumbView: View, Equatable {
    let name: String
    var photoFile: String? = nil
    var size: CGFloat = 44

    private var initialChar: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    var body: some View {
        if let file = photoFile, !file.isEmpty {
            AsyncThumb(file: file, pointSize: size, cornerRadius: 10) {
                fallbackInitial
            }
        } else {
            fallbackInitial
        }
    }

    private var fallbackInitial: some View {
        Text(initialChar)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .background(Circle().fill(Color(.tertiarySystemFill)))
    }
}

// MARK: - FoodPickToMealSheet 顶部照片横幅（高 120、圆角 16；后台异步解码）

struct FoodBannerPhotoView: View {
    let photoFile: String?
    let remoteImageURL: String?
    @State private var localImage: UIImage? = nil

    var body: some View {
        let cached = FoodPhotoStore.shared.cachedThumbnail(photoFile, pixelSize: 720)
        let img = cached ?? localImage

        Group {
            if let file = photoFile, !file.isEmpty {
                Group {
                    if let img {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .transition(.opacity)
                    } else {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                            .frame(maxWidth: .infinity)
                            .frame(height: 120)
                    }
                }
                .task(id: file) {
                    if FoodPhotoStore.shared.cachedThumbnail(file, pixelSize: 720) != nil { return }
                    let decoded = await FoodPhotoStore.shared.thumbnail(file, pixelSize: 720)
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeIn(duration: 0.15)) {
                        localImage = decoded
                    }
                }
            } else if let urlStr = remoteImageURL, let url = URL(string: urlStr) {
                CachedAsyncImage(url: url, maxPointSize: 360) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } placeholder: {
                    EmptyView()
                }
            }
        }
    }
}

// MARK: - 添加 / 编辑食物带照片弹窗（照 food-photo.png）

struct FoodEditorSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    /// 非 nil 时为编辑已存食物（按 id 更新，支持改名和换照片）；nil 时为新建食物
    let editingFood: FoodItem?
    var initialPhoto: UIImage? = nil
    var onSaved: (FoodItem) -> Void

    @State private var name: String
    @State private var kcal: String
    @State private var protein: String
    @State private var carb: String
    @State private var fat: String
    @State private var unitName: String
    @State private var unitGrams: String

    @State private var selectedPhoto: UIImage?
    @State private var photoRemoved = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedItem: PhotosPickerItem? = nil
    @State private var showChangePhotoMenu = false
    @State private var duplicateAlert = false

    @FocusState private var nameFocused: Bool

    init(
        editingFood: FoodItem? = nil,
        initialPhoto: UIImage? = nil,
        onSaved: @escaping (FoodItem) -> Void
    ) {
        self.editingFood = editingFood
        self.initialPhoto = initialPhoto
        self.onSaved = onSaved

        if let f = editingFood {
            _name = State(initialValue: f.name)
            _kcal = State(initialValue: fmtNum(f.per.kcal))
            _protein = State(initialValue: fmtNum(f.per.protein))
            _carb = State(initialValue: fmtNum(f.per.carb))
            _fat = State(initialValue: fmtNum(f.per.fat))
            _unitName = State(initialValue: f.unitName ?? "")
            _unitGrams = State(initialValue: f.unitGrams.map { fmtNum($0) } ?? "")
            _selectedPhoto = State(initialValue: initialPhoto ?? FoodPhotoStore.shared.load(f.photoFile))
        } else {
            _name = State(initialValue: "")
            _kcal = State(initialValue: "")
            _protein = State(initialValue: "")
            _carb = State(initialValue: "")
            _fat = State(initialValue: "")
            _unitName = State(initialValue: "")
            _unitGrams = State(initialValue: "")
            _selectedPhoto = State(initialValue: initialPhoto)
        }
    }

    private var isEditing: Bool { editingFood != nil }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 顶部照片区（高 180、圆角 20）
                    photoSection

                    // 卡片 1：名称 + 常用份量
                    GlassCard(cornerRadius: 20, padding: 0) {
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Text(AppLang.isChinese ? "名称" : "Name")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 12)
                                TextField(
                                    AppLang.isChinese ? "例如 鸡肉沙拉碗" : "e.g. Chicken Salad Bowl",
                                    text: $name
                                )
                                .font(.system(size: 16))
                                .multilineTextAlignment(.trailing)
                                .focused($nameFocused)
                                .accessibilityIdentifier("manualFoodName")
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)

                            GlassDivider(inset: 16)

                            HStack(spacing: 10) {
                                Text(AppLang.isChinese ? "常用份量" : "Serving")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                TextField(AppLang.isChinese ? "单位(碗/个)" : "Unit", text: $unitName)
                                    .font(.system(size: 15))
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 88)
                                Text(verbatim: "·")
                                    .foregroundStyle(.tertiary)
                                HStack(spacing: 4) {
                                    TextField(AppLang.isChinese ? "选填" : "Optional", text: $unitGrams)
                                        .keyboardType(.decimalPad)
                                        .font(.system(size: 15))
                                        .monospacedDigit()
                                        .multilineTextAlignment(.trailing)
                                        .frame(width: 60)
                                    Text(verbatim: "g")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                    }

                    // 每 100g 营养一组
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AppLang.isChinese ? "每 100g" : "Per 100g")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        GlassCard(cornerRadius: 20, padding: 0) {
                            VStack(spacing: 0) {
                                nutrientRow(
                                    AppLang.isChinese ? "热量" : "Calories",
                                    text: $kcal,
                                    unit: "kcal"
                                )
                                GlassDivider(inset: 16)
                                nutrientRow(
                                    AppLang.isChinese ? "蛋白质" : "Protein",
                                    text: $protein,
                                    unit: "g"
                                )
                                GlassDivider(inset: 16)
                                nutrientRow(
                                    AppLang.isChinese ? "碳水" : "Carbs",
                                    text: $carb,
                                    unit: "g"
                                )
                                GlassDivider(inset: 16)
                                nutrientRow(
                                    AppLang.isChinese ? "脂肪" : "Fat",
                                    text: $fat,
                                    unit: "g"
                                )
                            }
                        }
                    }

                    Text(
                        AppLang.isChinese
                            ? "照片只存在你手机上，用来在食物库里认出它"
                            : "Photos stay on your device to help you spot this food in your library."
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(PageBackground())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(
                isEditing
                    ? (AppLang.isChinese ? "编辑食物" : "Edit Food")
                    : (AppLang.isChinese ? "添加食物" : "Add Food")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(Theme.accent)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "保存" : "Save") {
                        commitSave()
                    }
                    .disabled(!canSave)
                    .fontWeight(.semibold)
                    .foregroundStyle(canSave ? Theme.accent : .secondary)
                    .accessibilityIdentifier("foodEditorSaveButton")
                }
            }
            .onAppear {
                if !isEditing && !DemoMode.active {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        nameFocused = true
                    }
                }
            }
            .confirmationDialog(
                AppLang.isChinese ? "更换食物照片" : "Change Photo",
                isPresented: $showChangePhotoMenu,
                titleVisibility: .visible
            ) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(AppLang.isChinese ? "拍照" : "Take Photo") {
                        showCamera = true
                    }
                }
                Button(AppLang.isChinese ? "从相册选" : "Choose from Photos") {
                    showPhotoPicker = true
                }
                Button(AppLang.isChinese ? "删除照片" : "Remove Photo", role: .destructive) {
                    Haptic.tap()
                    selectedPhoto = nil
                    photoRemoved = true
                }
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $showCamera) {
                DietCameraSheet { img in
                    showCamera = false
                    if let img {
                        selectedPhoto = img
                        photoRemoved = false
                    }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItem, matching: .images)
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let img = await Task.detached(priority: .userInitiated) {
                            FoodPhotoStore.decodeImage(from: data, maxPixel: 1600)
                        }.value
                        if let img {
                            await MainActor.run {
                                selectedPhoto = img
                                photoRemoved = false
                            }
                        }
                    }
                    await MainActor.run { pickedItem = nil }
                }
            }
            .alert(AppLang.isChinese ? "已有同名食物" : "Duplicate Food Name", isPresented: $duplicateAlert) {
                Button(AppLang.isChinese ? "知道了" : "OK", role: .cancel) {}
            } message: {
                Text(
                    AppLang.isChinese
                        ? "食物库里已经有同名的食物了，请换一个名字再保存。"
                        : "A food with this name already exists in your library. Please choose another name."
                )
            }
        }
    }

    @ViewBuilder
    private var photoSection: some View {
        if let img = selectedPhoto {
            ZStack(alignment: .bottomTrailing) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .clipped()

                Button {
                    Haptic.tap()
                    showChangePhotoMenu = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "camera")
                            .font(.system(size: 12, weight: .semibold))
                        Text(AppLang.isChinese ? "换照片" : "Change")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                }
                .buttonStyle(.plain)
                .padding(12)
                .accessibilityIdentifier("foodEditorChangePhotoButton")
            }
            .frame(height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            VStack(spacing: 10) {
                Image(systemName: "photo")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(.secondary)
                Text(
                    AppLang.isChinese
                        ? "加一张照片，方便认出这道菜"
                        : "Add a photo to spot this dish quickly"
                )
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            Haptic.tap()
                            showCamera = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "camera")
                                    .font(.system(size: 13, weight: .medium))
                                Text(AppLang.isChinese ? "拍照" : "Camera")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Haptic.tap()
                        showPhotoPicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 13, weight: .medium))
                            Text(AppLang.isChinese ? "相册" : "Photos")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color(.tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(0.18),
                        style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])
                    )
            )
        }
    }

    private func nutrientRow(_ title: String, text: Binding<String>, unit: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 16))
                .foregroundStyle(.primary)
            Spacer(minLength: 12)
            TextField(unit, text: text)
                .keyboardType(.decimalPad)
                .font(.system(size: 16))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 96)
            if !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: unit)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func commitSave() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // 检查是否与其他已有食物重名
        let key = trimmed.lowercased()
        let conflict = store.foods.contains { f in
            if let editingFood, f.id == editingFood.id { return false }
            return f.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
        }
        if conflict {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            duplicateAlert = true
            return
        }

        func num(_ s: String) -> Double { max(0, DietNumberParse.parse(s) ?? 0) }
        let per = Nutrition(
            kcal: num(kcal).rounded(),
            protein: (num(protein) * 10).rounded() / 10,
            fat: (num(fat) * 10).rounded() / 10,
            carb: (num(carb) * 10).rounded() / 10,
            sodiumMg: editingFood?.per.sodiumMg
        )
        let uName = unitName.trimmingCharacters(in: .whitespacesAndNewlines)
        let uG = DietNumberParse.parse(unitGrams).flatMap { $0 > 0 ? $0 : nil }

        if var existing = editingFood {
            let oldName = existing.name
            existing.name = trimmed
            existing.per = per
            existing.unitName = uName.isEmpty ? nil : uName
            existing.unitGrams = uG
            if oldName != trimmed {
                existing.edited.insert("name")
            }

            if photoRemoved {
                existing.photoFile = nil
            } else if let img = selectedPhoto {
                // 重新写入（若换图或首次加图，覆盖保存为 <uuid>.jpg）
                if let saved = FoodPhotoStore.shared.save(img, for: existing.id) {
                    existing.photoFile = saved
                }
            }

            guard store.updateFood(existing) else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                duplicateAlert = true
                return
            }
            Haptic.success()
            onSaved(existing)
            dismiss()
        } else {
            let newId = UUID()
            var savedFile: String? = nil
            if let img = selectedPhoto {
                savedFile = FoodPhotoStore.shared.save(img, for: newId)
            }
            let item = FoodItem(
                id: newId,
                name: trimmed,
                per: per,
                unitName: uName.isEmpty ? nil : uName,
                unitGrams: uG,
                source: savedFile != nil
                    ? (AppLang.isChinese ? "拍照" : "Photo")
                    : (AppLang.isChinese ? "手动" : "Manual"),
                edited: [],
                photoFile: savedFile
            )
            store.upsertFood(item)
            Haptic.success()
            onSaved(item)
            dismiss()
        }
    }
}

// MARK: - 扫条形码结果页（照 food-barcode.png）

struct BarcodeResultSheet: View {
    @Environment(\.dismiss) private var dismiss

    let product: OFFProductResult
    var demoBannerImage: UIImage? = nil
    var onSaveToLibrary: (FoodItem) -> Void
    var onAddToMeal: (FoodItem, Double, DietMeal, String) -> Void

    @State private var grams: Double
    @State private var byServing: Bool
    @State private var customPhoto: UIImage? = nil
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickedItem: PhotosPickerItem? = nil
    @State private var showChangePhotoMenu = false
    @State private var savedToLibraryHint = false

    private let defaultMeal = DietMeal.defaultMeal()

    init(
        product: OFFProductResult,
        demoBannerImage: UIImage? = nil,
        onSaveToLibrary: @escaping (FoodItem) -> Void,
        onAddToMeal: @escaping (FoodItem, Double, DietMeal, String) -> Void
    ) {
        self.product = product
        self.demoBannerImage = demoBannerImage
        self.onSaveToLibrary = onSaveToLibrary
        self.onAddToMeal = onAddToMeal
        if let ug = product.unitGrams, ug > 0 {
            _grams = State(initialValue: ug)
            _byServing = State(initialValue: true)
        } else {
            _grams = State(initialValue: 100)
            _byServing = State(initialValue: false)
        }
    }

    private var servings: Double {
        guard let ug = product.unitGrams, ug > 0 else { return 1 }
        return ((grams / ug) * 10).rounded() / 10
    }

    private var currentTotal: Nutrition {
        product.per.scaled(grams: grams)
    }

    private var formattedBarcode: String {
        let digits = product.barcode
        guard digits.count >= 8 else { return digits }
        // 每位间加细窄空格便于阅读，接近效果图样式
        return digits.map(String.init).joined(separator: " ")
    }

    private var subtitleText: String {
        var parts: [String] = []
        if let b = product.brand, !b.isEmpty {
            parts.append(b)
        }
        parts.append(AppLang.isChinese ? "条码 \(formattedBarcode)" : "Barcode \(product.barcode)")
        if let ug = product.unitGrams, ug > 0 {
            let u = product.unitName ?? (AppLang.isChinese ? "份" : "serving")
            parts.append("1 \(u) \(fmtNum(ug))g")
        } else {
            parts.append(AppLang.isChinese ? "每 100g" : "per 100g")
        }
        return parts.joined(separator: " · ")
    }

    private var portionHeading: String {
        if byServing, let u = product.unitName {
            if abs(servings - 1) < 0.01 {
                return AppLang.isChinese ? "这一\(u)" : "1 \(u)"
            }
            return AppLang.isChinese ? "这 \(fmtNum(servings)) \(u)" : "\(fmtNum(servings)) \(u)"
        }
        return AppLang.isChinese ? "\(fmtNum(grams)) g" : "\(fmtNum(grams)) g"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 顶部商品图（高 200、圆角 20 + 右下角「换照片」胶囊）
                    productHeroImage

                    // 名称 20pt 粗体 + 副标题
                    VStack(alignment: .leading, spacing: 4) {
                        Text(product.name)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitleText)
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 2)

                    // 营养汇总卡（kcal 用饮食青蓝色 TileColor.diet）
                    GlassCard(cornerRadius: 24, padding: 0) {
                        VStack(spacing: 0) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(portionHeading)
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
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(TileColor.diet)
                                }
                                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: Int(currentTotal.kcal.rounded()))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)

                            GlassDivider(inset: 16)
                            macroRow(AppLang.isChinese ? "蛋白质" : "Protein", value: currentTotal.protein)
                            GlassDivider(inset: 16)
                            macroRow(AppLang.isChinese ? "碳水" : "Carbs", value: currentTotal.carb)
                            GlassDivider(inset: 16)
                            macroRow(AppLang.isChinese ? "脂肪" : "Fat", value: currentTotal.fat)
                            GlassDivider(inset: 16)
                            portionStepperRow
                        }
                    }

                    // ODbL 来源声明
                    Text(
                        AppLang.isChinese
                            ? "营养数据来自 Open Food Facts（ODbL）· 查不到就拍营养成分表"
                            : "Nutrition data from Open Food Facts (ODbL) · Scan the label if missing"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                    // 底部两个按钮：次要灰「存进我的食物库」+ 主按钮强调色「加入<当前默认餐次>」
                    VStack(spacing: 12) {
                        Button {
                            let item = buildFoodItem()
                            onSaveToLibrary(item)
                            Haptic.success()
                            savedToLibraryHint = true
                        } label: {
                            Text(
                                savedToLibraryHint
                                    ? (AppLang.isChinese ? "已存进我的食物库" : "Saved to Food Library")
                                    : (AppLang.isChinese ? "存进我的食物库" : "Save to Food Library")
                            )
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(savedToLibraryHint ? .secondary : .primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(PressScale())
                        .disabled(savedToLibraryHint)
                        .accessibilityIdentifier("barcodeSaveLibraryButton")

                        AccentCapsuleButton(
                            title: AppLang.isChinese ? "加入\(defaultMeal.title)" : "Add to \(defaultMeal.title)",
                            height: 52
                        ) {
                            let item = buildFoodItem()
                            let src: String
                            if byServing, let ug = item.unitGrams, ug > 0 {
                                let u = item.unitName ?? (AppLang.isChinese ? "份" : "sv")
                                src = "\(item.source) · \(fmtNum(servings)) \(u)"
                            } else {
                                src = item.source
                            }
                            onAddToMeal(item, grams, defaultMeal, src)
                            dismiss()
                        }
                        .accessibilityIdentifier("barcodeAddMealButton")
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(PageBackground())
            .navigationTitle(AppLang.isChinese ? "扫码结果" : "Barcode Result")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLang.isChinese ? "取消" : "Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
            .confirmationDialog(
                AppLang.isChinese ? "更换商品照片" : "Change Photo",
                isPresented: $showChangePhotoMenu,
                titleVisibility: .visible
            ) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(AppLang.isChinese ? "拍照" : "Take Photo") {
                        showCamera = true
                    }
                }
                Button(AppLang.isChinese ? "从相册选" : "Choose from Photos") {
                    showPhotoPicker = true
                }
                if customPhoto != nil {
                    Button(AppLang.isChinese ? "恢复原图" : "Reset Photo", role: .destructive) {
                        customPhoto = nil
                    }
                }
                Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            }
            .fullScreenCover(isPresented: $showCamera) {
                DietCameraSheet { img in
                    showCamera = false
                    if let img { customPhoto = img }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItem, matching: .images)
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let img = await Task.detached(priority: .userInitiated) {
                            FoodPhotoStore.decodeImage(from: data, maxPixel: 1600)
                        }.value
                        if let img {
                            await MainActor.run { customPhoto = img }
                        }
                    }
                    await MainActor.run { pickedItem = nil }
                }
            }
        }
    }

    private var productHeroImage: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let img = customPhoto ?? demoBannerImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else if let urlStr = product.remoteImageURL, let url = URL(string: urlStr) {
                    CachedAsyncImage(url: url, maxPointSize: 420) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        placeholderHero
                    }
                } else {
                    placeholderHero
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 200)
            .clipped()

            Button {
                Haptic.tap()
                showChangePhotoMenu = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "camera")
                        .font(.system(size: 12, weight: .semibold))
                    Text(AppLang.isChinese ? "换照片" : "Change")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(0.6)))
            }
            .buttonStyle(.plain)
            .padding(12)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var placeholderHero: some View {
        ZStack {
            Color(.tertiarySystemFill)
            Image(systemName: "barcode")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
        }
    }

    private func macroRow(_ title: String, value: Double) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 16))
                .foregroundStyle(.primary)
            Spacer()
            Text(String(format: "%.1f g", value))
                .font(.system(size: 16, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var portionStepperRow: some View {
        HStack {
            Text(AppLang.isChinese ? "份量" : "Amount")
                .font(.system(size: 16))
                .foregroundStyle(.primary)
            if let ug = product.unitGrams, ug > 0 {
                Button {
                    Haptic.tap()
                    byServing.toggle()
                } label: {
                    Text(
                        byServing
                            ? (AppLang.isChinese ? "按\(product.unitName ?? "份")" : "Serving")
                            : (AppLang.isChinese ? "按克" : "g")
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            HStack(spacing: 12) {
                Button {
                    Haptic.tap()
                    if byServing, let ug = product.unitGrams, ug > 0 {
                        grams = max(ug * 0.5, grams - ug * 0.5)
                    } else {
                        grams = max(10, grams - 10)
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)

                Text(
                    byServing
                        ? "\(fmtNum(servings)) \(product.unitName ?? (AppLang.isChinese ? "份" : "sv"))"
                        : "\(fmtNum(grams)) g"
                )
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .frame(minWidth: 58)

                Button {
                    Haptic.tap()
                    if byServing, let ug = product.unitGrams, ug > 0 {
                        grams += ug * 0.5
                    } else {
                        grams += 10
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

    private func buildFoodItem() -> FoodItem {
        var item = product.toFoodItem()
        if let photo = customPhoto {
            item.photoFile = FoodPhotoStore.shared.save(photo, for: item.id)
        }
        return item
    }
}

// MARK: - Demo 截图支持（用于 PR 白天/夜间 6 张效果图验收）

enum DietFoodDBDemo {
    static func sampleBuiltinFoods() -> [BuiltinFood] {
        [
            BuiltinFood(id: "cn-0101", name: "鸡胸肉（熟）", alias: ["水煮鸡胸","鸡胸"], en: "Chicken breast, cooked", kcal: 165, protein: 31.0, fat: 3.6, carb: 0.0, sodium: 74, unit: nil, unitGrams: nil, src: "cn"),
            BuiltinFood(id: "cn-0136", name: "鸡蛋（煮）", alias: ["水煮蛋","鸡蛋"], en: "Boiled egg", kcal: 143, protein: 12.8, fat: 9.5, carb: 1.1, sodium: 131, unit: "个", unitGrams: 50, src: "cn"),
            BuiltinFood(id: "cn-0104", name: "鸡腿肉（去皮）", alias: ["烤鸡腿去皮"], en: "Chicken thigh, skinless", kcal: 181, protein: 19.0, fat: 8.0, carb: 0.0, sodium: 95, unit: nil, unitGrams: nil, src: "cn"),
            BuiltinFood(id: "cn-0280", name: "鸡肉丸", alias: ["低脂鸡肉丸"], en: "Chicken meatballs", kcal: 198, protein: 14.0, fat: 11.0, carb: 8.0, sodium: 520, unit: nil, unitGrams: nil, src: "cn"),
            BuiltinFood(id: "cn-0220", name: "宫保鸡丁", alias: ["kung pao chicken"], en: "Kung Pao chicken", kcal: 172, protein: 14.5, fat: 9.2, carb: 8.2, sodium: 520, unit: "份", unitGrams: 220, src: "cn"),
            BuiltinFood(id: "cn-0001", name: "米饭（蒸）", alias: ["白米饭","rice"], en: "Steamed white rice", kcal: 116, protein: 2.6, fat: 0.3, carb: 25.9, sodium: 2.5, unit: "碗", unitGrams: 150, src: "cn"),
        ]
    }

    static func sampleBarcodeProduct() -> OFFProductResult {
        OFFProductResult(
            barcode: "6920123456789",
            name: AppLang.isChinese ? "巧克力味蛋白棒" : "Chocolate Protein Bar",
            brand: nil,
            per: Nutrition(kcal: 363, protein: 34.0, fat: 11.0, carb: 35.0, sodiumMg: 260),
            unitName: AppLang.isChinese ? "根" : "bar",
            unitGrams: 60,
            remoteImageURL: nil
        )
    }

    static func renderSampleDishImage(title: String, bg: UIColor, accent: UIColor) -> UIImage {
        let size = CGSize(width: 640, height: 360)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            bg.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            // 简洁干净的盘子/食物几何块示意，仅用于模拟器 Demo 截图
            UIColor.white.withAlphaComponent(0.92).setFill()
            cg.fillEllipse(in: CGRect(x: 160, y: 40, width: 320, height: 280))
            accent.setFill()
            cg.fillEllipse(in: CGRect(x: 225, y: 105, width: 190, height: 150))
            UIColor(red: 0.42, green: 0.68, blue: 0.34, alpha: 0.9).setFill()
            cg.fillEllipse(in: CGRect(x: 205, y: 145, width: 90, height: 70))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
                .foregroundColor: UIColor.white,
            ]
            let s = title as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: 320 - sz.width / 2, y: 180 - sz.height / 2), withAttributes: attrs)
        }
    }
}
