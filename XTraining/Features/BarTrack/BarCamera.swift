import AVFoundation
import SwiftUI

/// 拍杠铃用的相机：后置 1080p、60 帧，不录声音，最长 90 秒
final class BarCamera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    @MainActor @Published private(set) var recording = false
    @MainActor @Published private(set) var startedAt: Date? = nil
    @MainActor @Published private(set) var denied = false
    @MainActor @Published private(set) var ready = false

    let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "bar.camera")
    private var configured = false
    private var rotation: AVCaptureDevice.RotationCoordinator? = nil
    @MainActor private var onFinish: ((URL?) -> Void)? = nil

    @MainActor
    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            denied = true
            return
        }
        let ok: Bool = await withCheckedContinuation { done in
            queue.async {
                let ok = self.configured || self.configure()
                self.configured = ok
                if ok, !self.session.isRunning { self.session.startRunning() }
                done.resume(returning: ok)
            }
        }
        ready = ok
    }

    func stop() {
        queue.async {
            if self.output.isRecording { self.output.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .inputPriority
        session.addInput(input)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        output.maxRecordedDuration = CMTime(seconds: 90, preferredTimescale: 600)
        if let format = device.formats.first(where: { f in
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return d.width == 1920 && d.height == 1080 && f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 }
        }), (try? device.lockForConfiguration()) != nil {
            device.activeFormat = format
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60)
            device.unlockForConfiguration()
        } else {
            session.sessionPreset = .high
        }
        if let c = output.connection(with: .video) {
            // 防抖会裁切、挪动画面，位置就不准了
            if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .off }
        }
        // 手机横着放也能拍：按重力方向存，算出来的上下才是真的上下
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        return true
    }

    @MainActor
    func record(_ done: @escaping (URL?) -> Void) {
        guard ready, !recording else { return }
        onFinish = done
        recording = true
        startedAt = Date()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bar-\(UUID().uuidString).mov")
        queue.async {
            if let c = self.output.connection(with: .video), let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture,
               c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            self.output.startRecording(to: url, recordingDelegate: self)
        }
    }

    @MainActor
    func finish() {
        guard recording else { return }
        queue.async { self.output.stopRecording() }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection], error: Error?) {
        // 到 90 秒自动停也会报 error，但文件是好的
        let saved = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false)
        Task { @MainActor in
            self.recording = false
            self.startedAt = nil
            self.onFinish?(saved ? url : nil)
            self.onFinish = nil
        }
    }
}

struct BarCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            let angle: CGFloat
            switch window?.windowScene?.interfaceOrientation {
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if let c = preview.connection, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {}
}
