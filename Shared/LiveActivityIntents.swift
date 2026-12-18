import AppIntents
import Foundation

// 主 App 与 Widget Extension 共享的后台路由：LiveActivityIntent 在主 App 进程中执行，不拉起前台界面
@MainActor
enum LiveActivityActionRouter {
    static var onCardioTogglePause: (() async -> Void)?
    static var onCardioEnd: (() async -> Void)?
    static var onRestAddSeconds: ((Int) async -> Void)?
    static var onRestSkip: (() async -> Void)?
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
