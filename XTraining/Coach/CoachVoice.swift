import AVFoundation
import Speech
import SwiftUI

// MARK: - 语音设置与纯函数工具（按住说话 + 戴耳机自动念出 + 训练中语音确认）

enum CoachSpeakMode: String, CaseIterable, Identifiable {
    case off
    case headphonesOnly
    case always

    var id: String { rawValue }

    static let storageKey = "xt.coach.speakMode"

    static func load(defaults: UserDefaults = .standard) -> CoachSpeakMode {
        guard let raw = defaults.string(forKey: storageKey),
              let mode = CoachSpeakMode(rawValue: raw) else {
            return .headphonesOnly
        }
        return mode
    }

    static func save(_ mode: CoachSpeakMode, defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: storageKey)
    }

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .off: return isChinese ? "关" : String(localized: "Off")
        case .headphonesOnly: return isChinese ? "戴耳机时念" : String(localized: "Headphones Only")
        case .always: return isChinese ? "总是念" : String(localized: "Always")
        }
    }
}

enum CoachVoice {
    /// 纯函数：根据「念出回答」三档设置与当前音频输出端口判断是否应该朗读
    static func shouldSpeak(mode: CoachSpeakMode, outputPortTypes: [AVAudioSession.Port]) -> Bool {
        switch mode {
        case .off:
            return false
        case .always:
            return true
        case .headphonesOnly:
            let headphonePorts: Set<AVAudioSession.Port> = [
                .headphones,
                .bluetoothA2DP,
                .bluetoothHFP,
                .bluetoothLE,
                .usbAudio,
                .headsetMic,
            ]
            return outputPortTypes.contains { headphonePorts.contains($0) }
        }
    }

    /// 纯函数：清洗大队长正文用于朗读（去掉代码块、卡片块、跳转块、URL、参考来源标号与 Markdown 符号）
    static func cleanForSpeech(_ raw: String) -> String {
        var s = raw
        // 1. 去掉闭合的代码块 ```...```
        while let start = s.range(of: "```") {
            let afterStart = start.upperBound
            if let end = s[afterStart...].range(of: "```") {
                s.removeSubrange(start.lowerBound..<end.upperBound)
            } else {
                // 未闭合的代码块：截断到底
                s.removeSubrange(start.lowerBound..<s.endIndex)
                break
            }
        }
        // 2. Markdown 链接 [文本](url) → 文本
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)
        // 3. 裸链接 URL 去掉
        s = s.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
        // 4. 参考引用标注 [参考 1] / [1] / （出处：...）
        s = s.replacingOccurrences(of: #"\[(?:参考\s*)?\d+\]"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"（出处：[^）]*）"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\(Source:[^\)]*\)"#, with: "", options: .regularExpression)
        // 5. Markdown 格式符号
        s = s.replacingOccurrences(of: #"[*_`#>~]"#, with: "", options: .regularExpression)
        // 6. 合并多余空行和空格
        s = s.replacingOccurrences(of: #"\n{2,}"#, with: "。", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"。{2,}"#, with: "。", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 训练中待确认动作时，判断口语是否为确认指令（「记下」「好」等）
    static func isVoiceConfirm(_ transcript: String) -> Bool {
        let stripped = transcript
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"[。，！？,.!?\s]"#, with: "", options: .regularExpression)
        let phrases: Set<String> = [
            "记下", "记下来", "记上", "记吧", "好", "好的", "可以", "确认", "对", "是的", "行", "ok", "yes", "save", "confirm", "yep",
        ]
        return phrases.contains(stripped)
    }

    /// 构造训练组动作的语音复述确认句
    static func confirmPrompt(for action: CoachAction, isChinese: Bool = AppLang.isChinese) -> String? {
        guard case let .logSets(exercise, sets, unit) = action, let first = sets.first else {
            return nil
        }
        let exName = DataVocab.exercise(exercise)
        let wPart = first.w.isEmpty ? "" : (isChinese ? "\(first.w)\(unit == .kg ? "公斤" : "磅")" : "\(first.w) \(unit.rawValue)")
        let rPart = first.r.isEmpty ? "" : (isChinese ? "\(first.r)个" : "\(first.r) reps")
        let countPart = sets.count > 1 ? (isChinese ? "，共\(sets.count)组" : ", \(sets.count) sets") : ""
        if isChinese {
            return "\(exName) \(wPart) \(rPart)\(countPart)，记下吗？".replacingOccurrences(of: "  ", with: " ")
        }
        return "\(exName) \(wPart) \(rPart)\(countPart). Save it?"
    }
}

// MARK: - 语音录制（设备端识别）+ 朗读控制器

@MainActor
final class CoachVoiceManager: NSObject, ObservableObject {
    static let shared = CoachVoiceManager()

    @Published var isRecording = false
    @Published var isCancelling = false
    @Published var liveTranscript = ""
    @Published var audioLevel: CGFloat = 0.15
    @Published var isSpeaking = false
    @Published var permissionDenied = false

    private let synthesizer = AVSpeechSynthesizer()
    private let audioEngine = AVAudioEngine()
    private var speechTask: SFSpeechRecognitionTask?
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    private var modernStopHandler: (() async -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // MARK: - 朗读控制（.playAndRecord + .duckOthers，不打断 Apple Music）

    func speakIfNeeded(_ rawText: String, force: Bool = false) {
        let mode = CoachSpeakMode.load()
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        guard force || CoachVoice.shouldSpeak(mode: mode, outputPortTypes: ports) else { return }

        let cleaned = CoachVoice.cleanForSpeech(rawText)
        guard !cleaned.isEmpty else { return }

        stopSpeaking()
        configureDuckingSession()

        let langCode = AppLang.isChinese ? "zh-CN" : "en-US"
        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = preferredVoice(for: langCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.03
        utterance.preUtteranceDelay = 0.05
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        if synthesizer.isSpeaking || isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
            isSpeaking = false
            deactivateSessionIfIdle()
        }
    }

    private func preferredVoice(for langCode: String) -> AVSpeechSynthesisVoice? {
        let prefix = String(langCode.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(prefix) }
        if let enhanced = voices.first(where: { $0.language == langCode && $0.quality == .enhanced }) {
            return enhanced
        }
        if let anyEnhanced = voices.first(where: { $0.quality == .enhanced }) {
            return anyEnhanced
        }
        return AVSpeechSynthesisVoice(language: langCode)
    }

    private func configureDuckingSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playAndRecord,
            mode: .spokenAudio,
            options: [.duckOthers, .defaultToSpeaker, .allowBluetooth]
        )
        try? session.setActive(true)
    }

    private func deactivateSessionIfIdle() {
        guard !isRecording && !isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    // MARK: - 按住说话（首次按下时请求权限，仅设备端识别，不保存录音）

    func startRecording() {
        stopSpeaking()
        guard !isRecording else { return }
        liveTranscript = ""
        isCancelling = false

        Task {
            let granted = await ensurePermissions()
            guard granted else {
                self.permissionDenied = true
                return
            }
            self.permissionDenied = false
            await beginEngineCapture()
        }
    }

    func finishRecording(cancelled: Bool, onTranscript: @escaping (String) -> Void) {
        guard isRecording else { return }
        let finalText = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        isRecording = false
        isCancelling = false
        audioLevel = 0.15

        Task {
            await stopEngineCapture()
            if !cancelled, !finalText.isEmpty {
                onTranscript(finalText)
            }
            liveTranscript = ""
        }
    }

    private func ensurePermissions() async -> Bool {
        let micOK: Bool = await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { granted in
                cont.resume(returning: granted)
            }
        }
        guard micOK else { return false }

        let speechStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }
        return speechStatus == .authorized
    }

    private func beginEngineCapture() async {
        let localeId = AppLang.isChinese ? "zh-CN" : "en-US"
        let desiredLocale = Locale(identifier: localeId)
        configureDuckingSession()

        // iOS 26+ 优先尝试设备端 SpeechAnalyzer / SpeechTranscriber
        if #available(iOS 26.0, *) {
            if await startModernAnalyzer(locale: desiredLocale) {
                isRecording = true
                return
            }
        }

        // 兜底 / iOS 17–25：设备端 SFSpeechRecognizer（requiresOnDeviceRecognition = true）
        startLegacyRecognizer(locale: desiredLocale)
    }

    @available(iOS 26.0, *)
    private func startModernAnalyzer(locale desiredLocale: Locale) async -> Bool {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: desiredLocale) else {
            return false
        }
        let transcriber = SpeechTranscriber(
            locale: supported,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: []
        )
        // 若设备端模型尚未安装，不阻塞用户，退回 SFSpeechRecognizer
        if let installReq = try? await AssetInventory.assetInstallationRequest(supporting: [transcriber]), installReq != nil {
            return false
        }
        guard let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            return false
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let resultsTask = Task { @MainActor [weak self] in
            var committed = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal {
                        committed += text
                        self?.liveTranscript = committed
                    } else {
                        self?.liveTranscript = committed + text
                    }
                }
            } catch {
                // 静默忽略取消错误
            }
        }

        do {
            try await analyzer.prepareToAnalyze(in: targetFormat)
            try await analyzer.start(inputSequence: stream)
            let inputNode = audioEngine.inputNode
            let nativeFormat = inputNode.outputFormat(forBus: 0)
            let converter = AVAudioConverter(from: nativeFormat, to: targetFormat)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: nativeFormat) { [weak self] buffer, _ in
                let level = Self.computeLevel(buffer)
                Task { @MainActor in self?.audioLevel = level }
                guard let converter else { return }
                let ratio = targetFormat.sampleRate / max(1, nativeFormat.sampleRate)
                let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
                guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: cap) else { return }
                var err: NSError?
                var fed = false
                converter.convert(to: converted, error: &err) { _, outStatus in
                    if fed {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    fed = true
                    outStatus.pointee = .haveData
                    return buffer
                }
                if err == nil && converted.frameLength > 0 {
                    continuation.yield(AnalyzerInput(buffer: converted))
                }
            }
            audioEngine.prepare()
            try audioEngine.start()
            modernStopHandler = {
                continuation.finish()
                try? await analyzer.finalizeAndFinishThroughEndOfInput()
                resultsTask.cancel()
            }
            return true
        } catch {
            continuation.finish()
            resultsTask.cancel()
            return false
        }
    }

    private func startLegacyRecognizer(locale: Locale) {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        speechRequest = req

        speechTask = recognizer.recognitionTask(with: req) { [weak self] result, _ in
            guard let self, let result else { return }
            let text = result.bestTranscription.formattedString
            Task { @MainActor in
                self.liveTranscript = text
            }
        }

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            req.append(buffer)
            let level = Self.computeLevel(buffer)
            Task { @MainActor in self?.audioLevel = level }
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
            isRecording = true
        } catch {
            speechRequest = nil
            speechTask?.cancel()
            speechTask = nil
        }
    }

    private func stopEngineCapture() async {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        speechRequest?.endAudio()
        speechRequest = nil
        speechTask?.cancel()
        speechTask = nil
        if let stopModern = modernStopHandler {
            modernStopHandler = nil
            await stopModern()
        }
        deactivateSessionIfIdle()
    }

    nonisolated private static func computeLevel(_ buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let ch = buffer.floatChannelData?[0] else { return 0.15 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0.15 }
        var sum: Float = 0
        for i in stride(from: 0, to: count, by: 4) {
            let v = ch[i]
            sum += v * v
        }
        let rms = sqrt(sum / Float(max(1, count / 4)))
        return CGFloat(min(1.0, max(0.15, rms * 6.0)))
    }
}

extension CoachVoiceManager: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            self.deactivateSessionIfIdle()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            self.deactivateSessionIfIdle()
        }
    }
}
