import AppIntents
import Foundation

// 主 App 与 Widget Extension 共享的后台路由：LiveActivityIntent 在主 App 进程中执行，不拉起前台界面
@MainActor
enum LiveActivityActionRouter {
    static var onCardioTogglePause: (() async -> Void)?
    static var onCardioEnd: (() async -> Void)?
    static var onRestAddSeconds: ((Int) async -> Void)?
    static var onRestSkip: (() async -> Void)?
    static var onFinishSet: (() async -> Void)?
    static var onMusicTogglePlay: (() async -> Void)?
    static var onMusicSkip: ((Int) async -> Void)?   // +1 下一首，-1 上一首
}

struct PauseResumeCardioIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or Resume Cardio"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let handler = await MainActor.run { LiveActivityActionRouter.onCardioTogglePause }
        await handler?()
        return .result()
    }
}

struct EndCardioIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End Cardio Workout"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let handler = await MainActor.run { LiveActivityActionRouter.onCardioEnd }
        await handler?()
        return .result()
    }
}

struct AddRestTimeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Add Rest Time"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Seconds")
    var seconds: Int

    init() {
        self.seconds = 30
    }

    init(seconds: Int) {
        self.seconds = seconds
    }

    func perform() async throws -> some IntentResult {
        let sec = seconds
        let handler = await MainActor.run { LiveActivityActionRouter.onRestAddSeconds }
        await handler?(sec)
        return .result()
    }
}

struct SkipRestIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Skip Rest Timer"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let handler = await MainActor.run { LiveActivityActionRouter.onRestSkip }
        await handler?()
        return .result()
    }
}

struct FinishSetIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Finish Set and Start Rest"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let handler = await MainActor.run { LiveActivityActionRouter.onFinishSet }
        await handler?()
        return .result()
    }
}

// MARK: - 锁屏训练音乐卡：暂停 / 切歌不用解锁（控制系统「音乐」App 的播放器）

struct ToggleWorkoutMusicIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Play or Pause Workout Music"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        let handler = await MainActor.run { LiveActivityActionRouter.onMusicTogglePlay }
        await handler?()
        return .result()
    }
}

struct SkipWorkoutMusicIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Skip Workout Music Track"
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Direction")
    var direction: Int

    init() {
        self.direction = 1
    }

    init(direction: Int) {
        self.direction = direction
    }

    func perform() async throws -> some IntentResult {
        let dir = direction
        let handler = await MainActor.run { LiveActivityActionRouter.onMusicSkip }
        await handler?(dir)
        return .result()
    }
}
