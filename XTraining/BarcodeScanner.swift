import SwiftUI
import VisionKit
import AVFoundation

/// 全屏条形码扫描页：优先使用 VisionKit DataScannerViewController，不可用时自动退回 AVFoundation
struct BarcodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onScanned: (String) -> Void

    @State private var showManualInput = false
    @State private var manualCode = ""
    @State private var didScan = false
    @State private var cameraPermissionDenied = false

    private var canUseVisionKit: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    private var canUseAVCapture: Bool {
        AVCaptureDevice.default(for: .video) != nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if !cameraPermissionDenied {
                if canUseVisionKit {
                    VisionKitBarcodeView { code in
                        handleDetected(code)
                    }
                    .ignoresSafeArea()
                } else if canUseAVCapture {
                    AVFoundationBarcodeView { code in
                        handleDetected(code)
                    }
                    .ignoresSafeArea()
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "barcode.viewfinder")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(.white.opacity(0.65))
                        Text(AppLang.isChinese ? "当前设备不支持摄像头扫码，请手动输入条码" : "Camera unavailable. Enter barcode manually.")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.white.opacity(0.65))
                    Text(AppLang.isChinese ? "请在系统设置中允许相机权限，或手动输入条码" : "Allow camera access in Settings, or enter barcode manually.")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            }

            // 中间圆角取景框 + 四角强调色标记
            scannerOverlay

            // 顶部关闭按钮 + 底部提示 & 手动输入条码按钮
            VStack {
                HStack {
                    Button {
                        Haptic.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("barcodeScannerClose")
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                Spacer()

                VStack(spacing: 16) {
                    Text(AppLang.isChinese ? "对准包装上的条形码" : "Align the barcode on the package")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.55)))

                    HStack {
                        Button {
                            Haptic.tap()
                            manualCode = ""
                            showManualInput = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(AppLang.isChinese ? "手动输入条码" : "Enter Barcode")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("barcodeManualInputButton")

                        Spacer()
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 32)
            }
        }
        .onAppear {
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .denied || status == .restricted {
                cameraPermissionDenied = true
            } else if status == .notDetermined {
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async {
                        if !granted { cameraPermissionDenied = true }
                    }
                }
            }
        }
        .alert(AppLang.isChinese ? "手动输入条码" : "Enter Barcode", isPresented: $showManualInput) {
            TextField(AppLang.isChinese ? "例如 6920123456789" : "e.g. 3017620422003", text: $manualCode)
                .keyboardType(.numberPad)
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
            Button(AppLang.isChinese ? "查询" : "Search") {
                let cleaned = manualCode.filter { $0.isNumber }
                if !cleaned.isEmpty {
                    handleDetected(cleaned)
                }
            }
        } message: {
            Text(AppLang.isChinese ? "输入商品包装条形码下方的数字" : "Enter the digits printed below the barcode")
        }
    }

    private var scannerOverlay: some View {
        let boxW: CGFloat = 280
        let boxH: CGFloat = 168
        return ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.65), lineWidth: 1.5)
                .frame(width: boxW, height: boxH)

            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [28, 196]))
                .frame(width: boxW, height: boxH)
        }
        .allowsHitTesting(false)
    }

    private func handleDetected(_ raw: String) {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !didScan, !code.isEmpty else { return }
        didScan = true
        Haptic.success()
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            onScanned(code)
        }
    }
}

// MARK: - VisionKit DataScannerViewController 封装

private struct VisionKitBarcodeView: UIViewControllerRepresentable {
    var onDetect: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDetect: onDetect) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: true,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: true
        )
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onDetect: (String) -> Void
        private var delivered = false

        init(onDetect: @escaping (String) -> Void) {
            self.onDetect = onDetect
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            emitFirst(in: addedItems, from: dataScanner)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            emitFirst(in: updatedItems, from: dataScanner)
        }

        private func emitFirst(in items: [RecognizedItem], from scanner: DataScannerViewController) {
            guard !delivered else { return }
            for item in items {
                if case .barcode(let barcode) = item,
                   let payload = barcode.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !payload.isEmpty {
                    delivered = true
                    scanner.stopScanning()
                    DispatchQueue.main.async {
                        self.onDetect(payload)
                    }
                    return
                }
            }
        }
    }
}

// MARK: - AVFoundation AVCaptureMetadataOutput 回退封装

private struct AVFoundationBarcodeView: UIViewControllerRepresentable {
    var onDetect: (String) -> Void

    func makeUIViewController(context: Context) -> AVBarcodeViewController {
        let vc = AVBarcodeViewController()
        vc.onDetect = onDetect
        return vc
    }

    func updateUIViewController(_ uiViewController: AVBarcodeViewController, context: Context) {}
}

private final class AVBarcodeViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onDetect: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var delivered = false
    private let sessionQueue = DispatchQueue(label: "xtraining.barcode.av")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        sessionQueue.async { [weak self] in
            self?.configureAndStart()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            if self?.session.isRunning == true {
                self?.session.stopRunning()
            }
        }
    }

    private func configureAndStart() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.beginConfiguration()
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            let wanted: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce, .code128]
            output.metadataObjectTypes = wanted.filter { output.availableMetadataObjectTypes.contains($0) }
        }
        session.commitConfiguration()
        session.startRunning()
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !delivered else { return }
        for obj in metadataObjects {
            if let readable = obj as? AVMetadataMachineReadableCodeObject,
               let code = readable.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !code.isEmpty {
                delivered = true
                sessionQueue.async { [weak self] in self?.session.stopRunning() }
                onDetect?(code)
                return
            }
        }
    }
}
