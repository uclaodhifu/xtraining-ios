import SwiftUI
import Charts
import PhotosUI
import UIKit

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
                                .foregroundStyle(HomeChipColor.nutrition)
                            Text(AppLang.isChinese ? "数字可能读错，请核对" : "Numbers may be misread — please verify")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(HomeChipColor.nutrition.opacity(0.10))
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
                                        .fill(HomeChipColor.nutrition)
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
                        .foregroundStyle(HomeChipColor.nutrition)
                    } else {
                        Button(AppLang.isChinese ? "关闭" : "Close") {
                            dismiss()
                        }
                        .foregroundStyle(HomeChipColor.nutrition)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(AppLang.isChinese ? "完成" : "Done") {
                        commitFocusedEdit()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(HomeChipColor.nutrition)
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
                    if let data = try? await picked.loadTransferable(type: Data.self) {
                        let img = await Task.detached(priority: .userInitiated) {
                            FoodPhotoStore.decodeImage(from: data, maxPixel: 1600)
                        }.value
                        if let img {
                            await MainActor.run { customDishPhoto = img }
                        }
                    }
                    await MainActor.run { pickedDishItem = nil }
                }
            }
        }
        .toggleStyle(GreenSwitch())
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
                        .stroke(HomeChipColor.nutrition, lineWidth: 2)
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
                            .foregroundStyle(HomeChipColor.nutrition)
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
                    .foregroundStyle(HomeChipColor.nutrition)
                    .frame(width: 110)
                    .focused($focused, equals: field)
                    .onAppear { focused = field }
                    .accessibilityIdentifier("dietEditField-\(key)")
            } else {
                HStack(spacing: 5) {
                    Text(valueText)
                        .font(.system(size: 16, weight: isEd ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isEd ? HomeChipColor.nutrition : .primary)
                    if isEd {
                        Image(systemName: "pencil")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(HomeChipColor.nutrition)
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
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let img = await Task.detached(priority: .userInitiated) {
                            FoodPhotoStore.decodeImage(from: data, maxPixel: 1800)
                        }.value
                        if let img {
                            await MainActor.run { handle(image: img) }
                        }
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
