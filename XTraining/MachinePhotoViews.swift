import ImageIO
import PhotosUI
import SwiftUI
import UIKit

// MARK: - 列表专用缩略图（固定 56×56 圆角 12，只读缩略图，后台解码不卡滑动）

struct MachineThumb: View {
    let file: String?
    @State private var image: UIImage? = nil

    var body: some View {
        let ready = image ?? MachinePhotoStore.shared.cachedThumbnail(file)
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemFill))
            if let ready {
                Image(uiImage: ready)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "camera")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: file) {
            if let cached = MachinePhotoStore.shared.cachedThumbnail(file) {
                image = cached
                return
            }
            image = await MachinePhotoStore.shared.loadThumbnailAsync(file)
        }
    }
}

// MARK: - 动作卡内的器械信息行（效果图④）

struct MachineInfoRow: View {
    let info: MachineInfo
    let onTap: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var hasLocalPhoto: Bool {
        MachinePhotoStore.shared.hasPhoto(info.photo)
    }

    private var titleText: String {
        if let brand = info.brand?.trimmingCharacters(in: .whitespacesAndNewlines), !brand.isEmpty {
            return "\(info.name) · \(brand)"
        }
        return info.name
    }

    private var subtitleText: String {
        let dateStr = Self.shortMonthDay(info.date)
        if hasLocalPhoto {
            return AppLang.isChinese
                ? "\(dateStr)拍 · 点开看大图"
                : "Taken \(dateStr) · Tap to view"
        }
        if let model = info.model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
            return "\(model) · \(dateStr)"
        }
        return AppLang.isChinese ? "\(dateStr)记录" : "Saved \(dateStr)"
    }

    static func shortMonthDay(_ date: Date) -> String {
        if AppLang.isChinese {
            let c = Calendar.current.dateComponents([.month, .day], from: date)
            return "\(c.month ?? 1)月\(c.day ?? 1)日"
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if hasLocalPhoto {
                    MachineThumb(file: info.photo)
                } else {
                    Image(systemName: "camera")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(titleText)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("machineInfoRow")
    }
}

// MARK: - 相机 / 相册采集封装

struct MachineCameraPicker: UIViewControllerRepresentable {
    var sourceType: UIImagePickerController.SourceType
    let onPicked: (Data?, UIImage?) -> Void
    let onCancel: () -> Void

    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(sourceType) ? sourceType : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPicked: (Data?, UIImage?) -> Void
        let onCancel: () -> Void

        init(onPicked: @escaping (Data?, UIImage?) -> Void, onCancel: @escaping () -> Void) {
            self.onPicked = onPicked
            self.onCancel = onCancel
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let url = info[.imageURL] as? URL, let data = try? Data(contentsOf: url) {
                onPicked(data, info[.originalImage] as? UIImage)
                return
            }
            let image = info[.originalImage] as? UIImage
            onPicked(nil, image)
        }
    }
}

// MARK: - 识别确认页（效果图③）

struct MachineRecognizeSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let exerciseName: String
    /// 初始传入的拍照原始数据或图片（若为 nil，打开后自动唤起相机/相册）
    var initialData: Data? = nil
    var initialImage: UIImage? = nil
    /// 仅供演示/截图测试注入预置候选，正常使用为 nil（走真实本地模型与 OCR）
    var demoSeed: DemoSeed? = nil

    struct DemoSeed {
        var image: UIImage
        var candidates: [EquipmentPrediction]
        var brand: String?
        var model: String?
    }

    @State private var photoData: Data? = nil
    @State private var previewImage: UIImage? = nil
    @State private var recognizing = false
    @State private var candidates: [EquipmentPrediction] = []
    @State private var selectedIndex: Int? = 0
    @State private var manualMode = false
    @State private var manualName = ""
    @State private var brandText = ""
    @State private var modelText = ""
    @State private var editingOCR = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var pickerItem: PhotosPickerItem? = nil
    @State private var didBootstrap = false

    private var hasCandidates: Bool { !candidates.isEmpty }
    private var quickPresets: [String] { MachineCandidates.quickPresets() }

    private var finalName: String {
        if manualMode || !hasCandidates {
            return manualName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let idx = selectedIndex, candidates.indices.contains(idx) {
            let pred = candidates[idx]
            return MachineCandidates.displayName(for: pred.label, profile: pred.profile)
        }
        return manualName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var finalConfidence: Double? {
        guard !manualMode, hasCandidates, let idx = selectedIndex, candidates.indices.contains(idx) else {
            return nil
        }
        return candidates[idx].confidence
    }

    private var navTitle: String {
        let exDisp = DataVocab.exercise(exerciseName)
        return AppLang.isChinese ? "\(exDisp) · 器械" : "\(exDisp) · Machine"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        photoCard

                        if recognizing {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Recognizing machine on device…")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 8)
                        } else if previewImage != nil {
                            if hasCandidates {
                                candidatesSection
                            } else {
                                manualFallbackSection
                            }
                            ocrSection
                        } else {
                            emptyCaptureCard
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)

                if previewImage != nil {
                    VStack(spacing: 0) {
                        AccentCapsuleButton(
                            title: String(localized: "Save to This Exercise"),
                            height: 52
                        ) {
                            saveAndClose()
                        }
                        .disabled(finalName.isEmpty || recognizing)
                        .opacity(finalName.isEmpty || recognizing ? 0.45 : 1)
                        .accessibilityIdentifier("machineSaveButton")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 16)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                MachineCameraPicker(
                    sourceType: .camera,
                    onPicked: { data, img in
                        showCamera = false
                        handlePicked(data: data, image: img)
                    },
                    onCancel: {
                        showCamera = false
                        if previewImage == nil { dismiss() }
                    }
                )
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run {
                            pickerItem = nil
                            handlePicked(data: data, image: nil)
                        }
                    }
                }
            }
            .onAppear {
                guard !didBootstrap else { return }
                didBootstrap = true
                if let seed = demoSeed {
                    previewImage = seed.image
                    candidates = MachineCandidates.top3(seed.candidates)
                    selectedIndex = candidates.isEmpty ? nil : 0
                    brandText = seed.brand ?? ""
                    modelText = seed.model ?? ""
                    recognizing = false
                } else if initialData != nil || initialImage != nil {
                    handlePicked(data: initialData, image: initialImage)
                } else {
                    triggerCapture()
                }
            }
        }
    }

    private var photoCard: some View {
        ZStack(alignment: .bottomTrailing) {
            if let img = previewImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 296)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .frame(maxWidth: .infinity)
                    .frame(height: 296)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "camera")
                                .font(.system(size: 32, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("Take a photo of the machine")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                    }
            }

            if previewImage != nil {
                Button {
                    Haptic.tap()
                    triggerCapture()
                } label: {
                    Text("Retake Photo")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.65)))
                }
                .buttonStyle(PressScale())
                .padding(12)
                .accessibilityIdentifier("machineRetakeButton")
            }
        }
    }

    private var emptyCaptureCard: some View {
        HStack(spacing: 12) {
            if MachineCameraPicker.isCameraAvailable {
                Button {
                    Haptic.tap()
                    showCamera = true
                } label: {
                    Label("Open Camera", systemImage: "camera")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent))
                        .foregroundStyle(.white)
                }
                .buttonStyle(PressScale())
            }
            Button {
                Haptic.tap()
                showPhotoPicker = true
            } label: {
                Label("Choose Photo", systemImage: "photo")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(PressScale())
        }
    }

    private var candidatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Identified as (tap to confirm)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                ForEach(Array(candidates.enumerated()), id: \.offset) { idx, pred in
                    let isSelected = !manualMode && selectedIndex == idx
                    let labelText = MachineCandidates.displayName(for: pred.label, profile: pred.profile)
                    let pct = Int((pred.confidence * 100).rounded())

                    Button {
                        Haptic.tap()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            manualMode = false
                            selectedIndex = idx
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .strokeBorder(
                                        isSelected ? Theme.accent : Color.secondary.opacity(0.35),
                                        lineWidth: isSelected ? 5 : 1.5
                                    )
                                    .frame(width: 20, height: 20)
                            }
                            Text(labelText)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Text("\(pct)%")
                                .font(.system(size: 14, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(
                                    isSelected
                                        ? (scheme == .dark ? Theme.accent.opacity(0.14) : Color(.secondarySystemGroupedBackground))
                                        : (scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(isSelected ? Theme.accent : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                Haptic.tap()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    manualMode.toggle()
                }
            } label: {
                Text("None of these? Enter name manually")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 2)
            }
            .buttonStyle(.plain)

            if manualMode {
                manualInputFields
            }
        }
    }

    private var manualFallbackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Enter machine name")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            manualInputFields
        }
    }

    private var manualInputFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("e.g. Seated Chest Press", text: $manualName)
                .font(.system(size: 16))
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.6), lineWidth: 1)
                )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickPresets, id: \.self) { preset in
                        Button {
                            Haptic.tap()
                            manualMode = true
                            manualName = preset
                        } label: {
                            Text(preset)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var ocrSection: some View {
        let cleanBrand = brandText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = modelText.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined = [cleanBrand, cleanModel].filter { !$0.isEmpty }.joined(separator: " · ")

        if !joined.isEmpty || editingOCR {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        editingOCR.toggle()
                    }
                } label: {
                    Group {
                        if AppLang.isChinese {
                            Text("机身文字：")
                                .foregroundStyle(.secondary)
                            + Text(joined.isEmpty ? "点击填写" : joined)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                            + Text("（已记成品牌和型号，可改）")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Label text: ")
                                .foregroundStyle(.secondary)
                            + Text(joined.isEmpty ? "Tap to edit" : joined)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                            + Text(" (saved as brand & model, tap to edit)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 13))
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)

                if editingOCR {
                    HStack(spacing: 8) {
                        TextField("Brand", text: $brandText)
                            .font(.system(size: 14))
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                        TextField("Model", text: $modelText)
                            .font(.system(size: 14))
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                    }
                }
            }
        }
    }

    private func triggerCapture() {
        if MachineCameraPicker.isCameraAvailable {
            showCamera = true
        } else {
            showPhotoPicker = true
        }
    }

    private func handlePicked(data: Data?, image: UIImage?) {
        let resolvedData: Data? = data ?? image?.jpegData(compressionQuality: 0.9)
        photoData = resolvedData

        // 生成适合展示与识别的预览图（避免将 4000×3000 整图直接放进内存）
        let displayImage: UIImage? = {
            if let resolvedData,
               let src = CGImageSourceCreateWithData(resolvedData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
               let cg = MachinePhotoStore.createThumbnail(from: src, maxPixelSize: 1200) {
                return UIImage(cgImage: cg)
            }
            return image
        }()

        guard let displayImage else { return }
        previewImage = displayImage
        recognizing = true
        candidates = []
        selectedIndex = 0
        manualMode = false
        brandText = ""
        modelText = ""
        editingOCR = false

        let cgForVision = displayImage.cgImage
        Task {
            guard let cg = cgForVision else {
                await MainActor.run {
                    recognizing = false
                    manualMode = true
                }
                return
            }

            async let predsTask = EquipmentClassifierService().classify(cg, orientation: .up)
            async let ocrTask = MachineTextOCR.extractBrandModel(from: cg, orientation: .up)

            let rawPreds = await predsTask
            let ocr = await ocrTask
            let top = MachineCandidates.top3(rawPreds)

            await MainActor.run {
                candidates = top
                selectedIndex = top.isEmpty ? nil : 0
                manualMode = top.isEmpty
                brandText = ocr.brand ?? ""
                modelText = ocr.model ?? ""
                recognizing = false
            }
        }
    }

    private func saveAndClose() {
        let cleanName = finalName
        guard !cleanName.isEmpty else { return }

        // 重拍时删掉旧的两份照片文件
        if let oldPhoto = store.machineInfo[exerciseName]?.photo {
            MachinePhotoStore.shared.delete(oldPhoto)
        }

        let savedFile: String? = {
            if let data = photoData {
                return MachinePhotoStore.shared.save(data: data)
            }
            if let img = previewImage {
                return MachinePhotoStore.shared.save(img)
            }
            return nil
        }()

        let cleanBrand = brandText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = modelText.trimmingCharacters(in: .whitespacesAndNewlines)

        store.machineInfo[exerciseName] = MachineInfo(
            name: cleanName,
            brand: cleanBrand.isEmpty ? nil : cleanBrand,
            model: cleanModel.isEmpty ? nil : cleanModel,
            photo: savedFile,
            confidence: finalConfidence,
            date: Date()
        )
        Haptic.success()
        dismiss()
    }
}

// MARK: - 全屏看大图（支持双指缩放、下滑关闭、底部信息与重拍）

struct MachinePhotoViewer: View {
    @Environment(\.dismiss) private var dismiss

    let exerciseName: String
    let info: MachineInfo
    let onRetake: () -> Void

    @State private var fullImage: UIImage? = nil
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var dragY: CGFloat = 0

    private var brandModelLine: String? {
        let parts = [info.brand, info.model]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Group {
                if let fullImage {
                    Image(uiImage: fullImage)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = min(max(lastScale * value, 1), 4)
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                    if scale < 1.05 {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            scale = 1
                                            lastScale = 1
                                        }
                                    }
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                scale = scale > 1.2 ? 1 : 2.2
                                lastScale = scale
                            }
                        }
                } else if MachinePhotoStore.shared.hasPhoto(info.photo) {
                    ProgressView().tint(.white)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "camera")
                            .font(.system(size: 40, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                        Text("Photo is only saved on the device where it was taken")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            }
            .offset(y: dragY)
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { v in
                        guard scale <= 1.02, v.translation.height > 0 else { return }
                        dragY = v.translation.height
                    }
                    .onEnded { v in
                        guard scale <= 1.02 else { return }
                        if v.translation.height > 110 {
                            dismiss()
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                dragY = 0
                            }
                        }
                    }
            )

            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.white.opacity(0.18)))
                    }
                    .padding(.trailing, 16)
                    .padding(.top, 12)
                }

                Spacer()

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.name)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        if let bm = brandModelLine {
                            Text(bm)
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        Text(AppLang.isChinese
                             ? "\(MachineInfoRow.shortMonthDay(info.date))拍 · \(DataVocab.exercise(exerciseName))"
                             : "Taken \(MachineInfoRow.shortMonthDay(info.date)) · \(DataVocab.exercise(exerciseName))")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.65))
                    }

                    Spacer()

                    Button {
                        Haptic.tap()
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onRetake()
                        }
                    } label: {
                        Label("Retake Photo", systemImage: "camera")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color.white.opacity(0.22)))
                    }
                    .buttonStyle(PressScale())
                }
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .environment(\.colorScheme, .dark)
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
        }
        .task {
            fullImage = await MachinePhotoStore.shared.loadFullAsync(info.photo)
        }
    }
}
