import AVFoundation
import AudioToolbox
import UIKit

/// 组间休息结束提醒：
/// - 震动：最后 3 秒每秒轻震一下，到点连震三下（App 在前台时）
/// - 耳机：最后 3 秒「嘀」，到点「叮」+ 语音「休息结束，下一组 卧推 60 公斤 8 次」，播报时压低正在放的音乐
/// - 玩别的 App / 锁屏：通知（时效性）照常震动响铃；戴着耳机时 App 在后台保持一个静音的混音会话，到点照样在耳机里播报
@MainActor
final class RestAlert: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = RestAlert()

    /// 「我」页开关（`xt.` 前缀，清空数据时一起清）
    static let vibrateKey = "xt.restVibrate"   // Bool，默认开
    static let voiceKey = "xt.restVoice"       // Int，VoiceMode，默认仅耳机

    enum VoiceMode: Int, CaseIterable {
        case off = 0, headphones = 1, always = 2
    }

    static var vibrateOn: Bool {
        UserDefaults.standard.object(forKey: vibrateKey) as? Bool ?? true
    }

    static var voiceMode: VoiceMode {
        VoiceMode(rawValue: UserDefaults.standard.object(forKey: voiceKey) as? Int ?? 1) ?? .headphones
    }

    /// 算耳机的输出口（有线、AirPods/蓝牙耳机）
    static let headphonePorts: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE]

    static func isHeadphones(_ ports: [AVAudioSession.Port]) -> Bool {
        ports.contains { headphonePorts.contains($0) }
    }

    static var headphonesConnected: Bool {
        isHeadphones(AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType))
    }

    /// 要不要出声（纯逻辑，便于单测）
    static func shouldSound(mode: VoiceMode, headphones: Bool) -> Bool {
        switch mode {
        case .off: return false
        case .headphones: return headphones
        case .always: return true
        }
    }

    /// 播报内容：「休息结束，下一组 卧推 60 公斤 8 次」
    static func speechText(exercise: String, nextWeight: String?, nextReps: Int?, isChinese: Bool) -> String {
        var parts: [String] = []
        if isChinese {
            parts.append("休息结束")
            var next = "下一组"
            if !exercise.isEmpty { next += " \(exercise)" }
            if let w = nextWeight, !w.isEmpty {
                next += " " + w.replacingOccurrences(of: "kg", with: "公斤").replacingOccurrences(of: "lb", with: "磅")
            }
            if let r = nextReps { next += " \(r) 次" }
            parts.append(next)
            return parts.joined(separator: "，")
        } else {
            parts.append("Rest is over")
            var next = "Next set"
            if !exercise.isEmpty { next += ", \(exercise)" }
            if let w = nextWeight, !w.isEmpty {
                next += ", " + w.replacingOccurrences(of: "kg", with: "kilograms").replacingOccurrences(of: "lb", with: "pounds")
            }
            if let r = nextReps { next += ", \(r) reps" }
            parts.append(next)
            return parts.joined(separator: ". ")
        }
    }

    private let synth = AVSpeechSynthesizer()
    private var keepAlive: AVAudioPlayer?
    private var tonePlayer: AVAudioPlayer?
    private var sessionOn = false
    private lazy var pipData = Self.toneWAV(freq: 880, seconds: 0.12, volume: 0.5)
    private lazy var chimeData = Self.chimeWAV()
    private lazy var silentData = Self.toneWAV(freq: 0, seconds: 1.0, volume: 0)

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: - 休息开始 / 结束

    /// 休息开始：戴着耳机就开一个静音、和别的音乐混在一起的会话，让 App 退到后台时也能到点播报
    func restStarted() {
        guard Self.shouldSound(mode: Self.voiceMode, headphones: Self.headphonesConnected) else { return }
        activate(duck: false)
        if keepAlive == nil {
            keepAlive = try? AVAudioPlayer(data: silentData)
            keepAlive?.numberOfLoops = -1
            keepAlive?.volume = 0
        }
        keepAlive?.play()
    }

    /// 倒数最后 3 秒：每秒轻震 + 耳机里「嘀」
    func countdown(_ secondsLeft: Int) {
        let active = UIApplication.shared.applicationState == .active
        if active, Self.vibrateOn { Haptic.tap(.rigid) }
        if sessionOn, Self.shouldSound(mode: Self.voiceMode, headphones: Self.headphonesConnected) {
            play(pipData)
        }
    }

    /// 到点：连震三下 + 「叮」+ 语音播报
    func restFinished(exercise: String, nextWeight: String?, nextReps: Int?) {
        let active = UIApplication.shared.applicationState == .active
        if Self.vibrateOn {
            if active {
                Self.vibratePattern()
            } else {
                // 后台时 App 还活着（耳机会话/心率带），补一下系统震动；通知本身也会震
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }
        keepAlive?.stop()
        guard Self.shouldSound(mode: Self.voiceMode, headphones: Self.headphonesConnected) else {
            deactivate()
            return
        }
        activate(duck: true)
        play(chimeData)
        let text = Self.speechText(
            exercise: exercise,
            nextWeight: nextWeight,
            nextReps: nextReps,
            isChinese: AppLang.isChinese
        )
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: AppLang.isChinese ? "zh-CN" : "en-US")
        u.preUtteranceDelay = 0.45   // 等「叮」响完再说
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    /// 手动跳过 / 清掉：不响，直接还原音频会话
    func cancel() {
        keepAlive?.stop()
        if !synth.isSpeaking { deactivate() }
    }

    // MARK: - 震动

    /// 三下重震（间隔 0.18 秒），比单次 success 明显得多
    static func vibratePattern() {
        Haptic.tap(.heavy)
        for i in 1...2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18 * Double(i)) {
                Haptic.tap(.heavy)
            }
        }
    }

    // MARK: - 音频会话

    private func activate(duck: Bool) {
        let s = AVAudioSession.sharedInstance()
        let opts: AVAudioSession.CategoryOptions = duck
            ? [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
            : [.mixWithOthers]
        try? s.setCategory(.playback, mode: duck ? .voicePrompt : .default, options: opts)
        try? s.setActive(true)
        sessionOn = true
    }

    private func deactivate() {
        guard sessionOn else { return }
        sessionOn = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func play(_ data: Data) {
        tonePlayer = try? AVAudioPlayer(data: data)
        tonePlayer?.play()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            // 播完把音乐音量还回去
            if RestTimer.shared.running {
                self.restStarted()
            } else {
                self.deactivate()
            }
        }
    }

    // MARK: - 生成提示音（不带音频文件，代码里合成 16-bit 单声道 WAV）

    static func toneWAV(freq: Double, seconds: Double, volume: Double, sampleRate: Double = 44_100) -> Data {
        let n = Int(seconds * sampleRate)
        var samples = [Int16](repeating: 0, count: n)
        if freq > 0 {
            let fade = Int(0.01 * sampleRate)
            for i in 0..<n {
                var env = 1.0
                if i < fade { env = Double(i) / Double(fade) }
                if i > n - fade { env = Double(n - i) / Double(fade) }
                samples[i] = Int16(sin(2 * .pi * freq * Double(i) / sampleRate) * volume * env * 32_767)
            }
        }
        return wav(samples, sampleRate: Int(sampleRate))
    }

    /// 「叮——」两个音（E6 → A6）带衰减
    static func chimeWAV(sampleRate: Double = 44_100) -> Data {
        let notes: [(Double, Double, Double)] = [(1318.5, 0.0, 0.5), (1760.0, 0.14, 0.7)]
        let n = Int(0.85 * sampleRate)
        var mix = [Double](repeating: 0, count: n)
        for (f, start, len) in notes {
            let s0 = Int(start * sampleRate)
            let m = Int(len * sampleRate)
            for i in 0..<m where s0 + i < n {
                let t = Double(i) / sampleRate
                let env = min(1, Double(i) / (0.005 * sampleRate)) * exp(-t * 5)
                mix[s0 + i] += sin(2 * .pi * f * t) * env * 0.4
            }
        }
        return wav(mix.map { Int16(max(-1, min(1, $0)) * 32_767) }, sampleRate: Int(sampleRate))
    }

    private static func wav(_ samples: [Int16], sampleRate: Int) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let dataBytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataBytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataBytes)
        samples.withUnsafeBufferPointer { p in
            p.forEach { s in var x = s.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        }
        return d
    }
}
