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

// MARK: - 语音识别引擎（抽成协议，单测用假的，不碰真麦克风）

@MainActor
protocol CoachSpeechEngine: AnyObject {
    /// 马上开麦，再启动识别器；启动期间说的话先攒着，不丢
    func start(onText: @escaping (String) -> Void, onLevel: @escaping (CGFloat) -> Void) async throws
    /// 只关麦，已经录到的还会识别完
    func stopCapture()
    /// 关麦并等识别器给出最后结果
    func finish() async -> String
    /// 关麦并丢弃
    func cancel()
}

enum CoachSpeechError: Error {
    case noMicrophone, recognizerUnavailable
}

/// 只用设备端识别：iOS 26 优先 SpeechAnalyzer，否则 SFSpeechRecognizer；不保存录音
@MainActor
final class CoachLiveSpeechEngine: CoachSpeechEngine {
    private let audioEngine = AVAudioEngine()
    private var captureContinuation: AsyncStream<AVAudioPCMBuffer>.Continuation?
    private var finishRecognizer: (() async -> Void)?
    private var abortRecognizer: (() -> Void)?
    private var text = ""

    func start(onText: @escaping (String) -> Void, onLevel: @escaping (CGFloat) -> Void) async throws {
        text = ""
        let (stream, format) = try startCapture(onLevel: onLevel)
        let locale = Locale(identifier: AppLang.isChinese ? "zh-CN" : "en-US")
        let publish: (String) -> Void = { [weak self] t in
            self?.text = t
            onText(t)
        }
        if #available(iOS 26.0, *) {
            if await startAnalyzer(locale: locale, stream: stream, nativeFormat: format, publish: publish) { return }
        }
        try startLegacy(locale: locale, stream: stream, publish: publish)
    }

    func stopCapture() {
        guard let cont = captureContinuation else { return }
        captureContinuation = nil
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        cont.finish()
    }

    func finish() async -> String {
        stopCapture()
        let wait = finishRecognizer
        finishRecognizer = nil
        await wait?()
        abortRecognizer = nil
        return text
    }

    func cancel() {
        stopCapture()
        finishRecognizer = nil
        abortRecognizer?()
        abortRecognizer = nil
    }

    private func startCapture(onLevel: @escaping (CGFloat) -> Void) throws -> (AsyncStream<AVAudioPCMBuffer>, AVAudioFormat) {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .spokenAudio,
            options: [.duckOthers, .defaultToSpeaker, .allowBluetooth]
        )
        try session.setActive(true)

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        // 没有可用麦克风时格式是 0，直接装 tap 会崩
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CoachSpeechError.noMicrophone }
        let (stream, continuation) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            continuation.yield(buffer)
            let level = Self.computeLevel(buffer)
            Task { @MainActor in onLevel(level) }
        }
        captureContinuation = continuation
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            stopCapture()
            throw error
        }
        return (stream, format)
    }

    @available(iOS 26.0, *)
    private func startAnalyzer(
        locale desiredLocale: Locale,
        stream: AsyncStream<AVAudioPCMBuffer>,
        nativeFormat: AVAudioFormat,
        publish: @escaping (String) -> Void
    ) async -> Bool {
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
        // 设备端模型还没装：后台去下，下次能用；这次退回 SFSpeechRecognizer
        if let install = try? await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            Task { try? await install.downloadAndInstall() }
            return false
        }
        guard let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
              let converter = AVAudioConverter(from: nativeFormat, to: targetFormat) else {
            return false
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
        let resultsTask = Task { @MainActor in
            var committed = ""
            do {
                for try await result in transcriber.results {
                    let piece = String(result.text.characters)
                    if result.isFinal {
                        committed += piece
                        publish(committed)
                    } else {
                        publish(committed + piece)
                    }
                }
            } catch {
                // 取消时会走到这里，已有的文字照用
            }
        }

        do {
            try await analyzer.prepareToAnalyze(in: targetFormat)
            try await analyzer.start(inputSequence: inputs)
        } catch {
            inputContinuation.finish()
            resultsTask.cancel()
            return false
        }

        let feedTask = Task.detached {
            for await buffer in stream {
                if let converted = Self.convert(buffer, with: converter, to: targetFormat) {
                    inputContinuation.yield(AnalyzerInput(buffer: converted))
                }
            }
            inputContinuation.finish()
        }
        finishRecognizer = {
            await feedTask.value
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            // 等结果流自己结束，最后一段才不会丢
            await resultsTask.value
        }
        abortRecognizer = {
            feedTask.cancel()
            inputContinuation.finish()
            resultsTask.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
        return true
    }

    private func startLegacy(
        locale: Locale,
        stream: AsyncStream<AVAudioPCMBuffer>,
        publish: @escaping (String) -> Void
    ) throws {
        // 权限说明写的是只在本机识别，所以没有离线模型时不改走在线识别
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw CoachSpeechError.recognizerUnavailable
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true

        let (done, doneContinuation) = AsyncStream<Void>.makeStream()
        let task = recognizer.recognitionTask(with: request) { result, error in
            let piece = result?.bestTranscription.formattedString ?? ""
            let ended = error != nil || result?.isFinal == true
            Task { @MainActor in
                if !piece.isEmpty { publish(piece) }
                if ended { doneContinuation.finish() }
            }
        }
        let feedTask = Task.detached {
            for await buffer in stream { request.append(buffer) }
            request.endAudio()
        }
        finishRecognizer = {
            await feedTask.value
            for await _ in done {}
        }
        abortRecognizer = {
            feedTask.cancel()
            task.cancel()
            doneContinuation.finish()
        }
    }

    nonisolated private static func convert(
        _ buffer: AVAudioPCMBuffer,
        with converter: AVAudioConverter,
        to format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / max(1, buffer.format.sampleRate)
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var error: NSError?
        var fed = false
        converter.convert(to: converted, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && converted.frameLength > 0 ? converted : nil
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

// MARK: - 语音录制（设备端识别）+ 朗读控制器

@MainActor
final class CoachVoiceManager: NSObject, ObservableObject {
    static let shared = CoachVoiceManager(
        makeEngine: { CoachLiveSpeechEngine() },
        requestPermission: { await CoachVoiceManager.askPermissions() }
    )

    enum State: Equatable { case idle, starting, recording, finishing }
    enum Permission { case granted, grantedAfterPrompt, denied }

    @Published private(set) var state: State = .idle {
        didSet {
            guard state != oldValue else { return }
            Self.log("Voice state \(oldValue)→\(state)")
        }
    }
    @Published var isCancelling = false
    @Published private(set) var liveTranscript = ""
    @Published private(set) var audioLevel: CGFloat = 0.15
    @Published var isSpeaking = false
    @Published private(set) var permissionDenied = false
    /// 输入栏上方的一行提示，几秒后自己消失
    @Published private(set) var notice: String?

    /// 手指还按着（包括识别器正在启动）
    var isRecording: Bool { state == .starting || state == .recording }

    private struct PendingStop {
        let cancelled: Bool
        let onTranscript: (String) -> Void
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let makeEngine: () -> CoachSpeechEngine
    private let requestPermission: () async -> Permission
    private let finishTimeout: Double
    private var engine: CoachSpeechEngine?
    private var pendingStop: PendingStop?
    private var noticeTask: Task<Void, Never>?

    init(
        makeEngine: @escaping () -> CoachSpeechEngine,
        requestPermission: @escaping () async -> Permission,
        finishTimeout: Double = 1.5
    ) {
        self.makeEngine = makeEngine
        self.requestPermission = requestPermission
        self.finishTimeout = finishTimeout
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
        guard state == .idle && !isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    // MARK: - 按住说话（首次按下时请求权限，仅设备端识别，不保存录音）

    func startRecording() {
        guard state == .idle else { return }
        state = .starting
        stopSpeaking()
        liveTranscript = ""
        isCancelling = false
        notice = nil
        pendingStop = nil

        Task {
            switch await requestPermission() {
            case .denied:
                reset()
                permissionDenied = true
                return
            case .grantedAfterPrompt:
                // 弹过权限框，手指早就松开了，不能自己接着录
                reset()
                show(AppLang.isChinese ? "已开启，再按住说一次" : String(localized: "Microphone is on. Hold to speak again."))
                return
            case .granted:
                permissionDenied = false
            }
            // 等权限时就已经上滑取消
            if pendingStop?.cancelled == true {
                reset()
                return
            }

            let engine = makeEngine()
            self.engine = engine
            do {
                try await engine.start(
                    onText: { [weak self, weak engine] text in
                        guard let self, let engine, self.engine === engine else { return }
                        self.liveTranscript = text
                    },
                    onLevel: { [weak self, weak engine] level in
                        guard let self, let engine, self.engine === engine, self.isRecording else { return }
                        self.audioLevel = level
                    }
                )
            } catch {
                Self.log("Voice error \((error as NSError).domain)/\((error as NSError).code)")
                engine.cancel()
                let cancelled = pendingStop?.cancelled == true
                reset()
                if !cancelled {
                    show(AppLang.isChinese ? "语音识别暂时用不了，可以先打字" : String(localized: "Speech recognition isn't available right now. You can type instead."))
                }
                return
            }
            // 启动时手指已经松开，接着走正常的收尾
            if let stop = pendingStop {
                pendingStop = nil
                await complete(stop)
            } else {
                state = .recording
            }
        }
    }

    func finishRecording(cancelled: Bool, onTranscript: @escaping (String) -> Void) {
        let stop = PendingStop(cancelled: cancelled, onTranscript: onTranscript)
        switch state {
        case .starting:
            state = .finishing
            pendingStop = stop
            engine?.stopCapture()
        case .recording:
            state = .finishing
            Task { await complete(stop) }
        case .idle, .finishing:
            break
        }
    }

    /// 离开页面或进后台：丢弃这次录音，别让麦克风一直开着
    func abortRecording() {
        guard isRecording else { return }
        finishRecording(cancelled: true) { _ in }
    }

    private func complete(_ stop: PendingStop) async {
        guard let engine else {
            reset()
            return
        }
        if stop.cancelled {
            engine.cancel()
            reset()
            return
        }
        let result = await finalText(of: engine)
        if result == nil { engine.cancel() }
        // 超时或结果为空时，用已经显示出来的文字
        var spoken = (result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if spoken.isEmpty { spoken = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines) }
        Self.log("Voice result len=\(spoken.count) timeout=\(result == nil)")
        reset()
        if spoken.isEmpty {
            show(AppLang.isChinese ? "没听清，按住再说一次" : String(localized: "Didn't catch that. Hold and try again."))
        } else {
            stop.onTranscript(spoken)
        }
    }

    /// 等识别器收尾，最多等 finishTimeout 秒；超时返回 nil
    private func finalText(of engine: CoachSpeechEngine) async -> String? {
        let once = ResumeOnce()
        let limit = finishTimeout
        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            once.cont = cont
            Task { @MainActor in once.resume(await engine.finish()) }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
                once.resume(nil)
            }
        }
    }

    @MainActor
    private final class ResumeOnce {
        var cont: CheckedContinuation<String?, Never>?
        func resume(_ value: String?) {
            cont?.resume(returning: value)
            cont = nil
        }
    }

    private func reset() {
        engine = nil
        pendingStop = nil
        liveTranscript = ""
        isCancelling = false
        audioLevel = 0.15
        state = .idle
        deactivateSessionIfIdle()
    }

    private func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            notice = nil
        }
    }

    /// 只在内部版记状态和字数，不记说了什么
    private static func log(_ line: String) {
        #if INTERNAL
        BugLog.add(line)
        #endif
    }

    private static func askPermissions() async -> Permission {
        let prompted = AVAudioApplication.shared.recordPermission == .undetermined
            || SFSpeechRecognizer.authorizationStatus() == .notDetermined
        let micOK: Bool = await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { granted in
                cont.resume(returning: granted)
            }
        }
        guard micOK else { return .denied }
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }
        guard speech == .authorized else { return .denied }
        return prompted ? .grantedAfterPrompt : .granted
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
