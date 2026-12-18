import HealthKit
import XCTest
@testable import XTraining

private final class MockWorkoutSessionHandle: CardioWorkoutSessionHandle {
    let activityTypeRaw: UInt
    var endCallCount = 0
    var pauseCallCount = 0
    var resumeCallCount = 0
    var sentPayloads: [Data] = []
    weak var assignedDelegate: HKWorkoutSessionDelegate?

    init(activityTypeRaw: UInt = HKWorkoutActivityType.running.rawValue) {
        self.activityTypeRaw = activityTypeRaw
    }

    func pause() { pauseCallCount += 1 }
    func resume() { resumeCallCount += 1 }
    func end() { endCallCount += 1 }
    func sendData(_ data: Data) async throws { sentPayloads.append(data) }
    func setDelegate(_ delegate: HKWorkoutSessionDelegate?) { assignedDelegate = delegate }
}

final class PR11WorkoutSessionLifecycleTests: XCTestCase {

    // MARK: - 1. attachMirroredSession 在 isActive == false 时必须直接 end()，绝不把 isActive 置 true

    @MainActor
    func testAttachMirroredSessionEndsAndDoesNotActivateWhenNotActive() {
        let suite = "xt.test.cardio.mirror.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = CardioController(defaults: defaults, activateWatchSession: false)
        var sentCommands: [[String: Any]] = []
        controller.watchCommandSender = { sentCommands.append($0) }

        XCTAssertFalse(controller.isActive)
        let mockSession = MockWorkoutSessionHandle()
        controller.attachMirroredSession(mockSession)

        XCTAssertEqual(mockSession.endCallCount, 1, "未在进行有氧时收到迟到镜像会话，必须立即调用 end()")
        XCTAssertFalse(controller.isActive, "绝不能把 isActive 置为 true 自启新计时")
        XCTAssertFalse(controller.watchMirrorConnected)
        XCTAssertEqual(sentCommands.last?["cmd"] as? String, "end")
    }

    @MainActor
    func testAttachMirroredSessionOnlyAttachesWhenWaitingForWatch() async {
        let suite = "xt.test.cardio.attach.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = CardioController(defaults: defaults, activateWatchSession: false)
        var sentCommands: [[String: Any]] = []
        controller.watchCommandSender = { sentCommands.append($0) }

        await controller.startSession(sport: .outdoorRun, deviceMode: .appleWatch)
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(controller.deviceMode, .appleWatch)
        XCTAssertFalse(controller.watchMirrorConnected)

        let firstSession = MockWorkoutSessionHandle()
        controller.attachMirroredSession(firstSession)
        XCTAssertEqual(firstSession.endCallCount, 0)
        XCTAssertTrue(controller.watchMirrorConnected, "正在等待手表镜像时应正常接上")

        // 已经连上后再来第二个重复镜像，应直接 end() 拒绝
        let duplicateSession = MockWorkoutSessionHandle()
        controller.attachMirroredSession(duplicateSession)
        XCTAssertEqual(duplicateSession.endCallCount, 1)

        // 退回手机计时后若再收到迟到镜像，也应直接 end()
        controller.fallbackToPhone(reason: "timeout")
        XCTAssertEqual(firstSession.endCallCount, 1)
        let lateSession = MockWorkoutSessionHandle()
        controller.attachMirroredSession(lateSession)
        XCTAssertEqual(lateSession.endCallCount, 1)
        XCTAssertEqual(controller.deviceMode, .phoneOnly)
        XCTAssertFalse(sentCommands.isEmpty)
    }

    // MARK: - 2. fallbackToPhone 会通过可注入 sender 发出手表 end 指令

    @MainActor
    func testFallbackToPhoneSendsWatchEndCommand() async {
        let suite = "xt.test.cardio.fallback.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = CardioController(defaults: defaults, activateWatchSession: false)
        var sentCommands: [[String: Any]] = []
        controller.watchCommandSender = { payload in
            sentCommands.append(payload)
        }

        await controller.startSession(sport: .indoorRun, deviceMode: .appleWatch)
        controller.fallbackToPhone(reason: "手表超时")

        XCTAssertEqual(controller.deviceMode, .phoneOnly)
        XCTAssertEqual(sentCommands.count, 1)
        XCTAssertEqual(sentCommands.first?["cmd"] as? String, "end")
        XCTAssertEqual(sentCommands.first?["discard"] as? Bool, true)
    }

    // MARK: - 3. finishAndSave 与 discardSession 均会结束镜像并发出 WC end 指令

    @MainActor
    func testFinishAndDiscardSendWatchEndAndEndMirroredSession() async {
        let suite = "xt.test.cardio.finish.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = CardioController(defaults: defaults, activateWatchSession: false)
        var sentCommands: [[String: Any]] = []
        controller.watchCommandSender = { sentCommands.append($0) }

        // (a) finishAndSave
        await controller.startSession(sport: .outdoorWalk, deviceMode: .appleWatch)
        let mirrored1 = MockWorkoutSessionHandle()
        controller.attachMirroredSession(mirrored1)
        let store = Store()
        await controller.finishAndSave(store: store)
        XCTAssertEqual(mirrored1.endCallCount, 1)
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(sentCommands.last?["cmd"] as? String, "end")
        XCTAssertEqual(sentCommands.last?["discard"] as? Bool, false)

        // (b) discardSession
        sentCommands.removeAll()
        await controller.startSession(sport: .rowing, deviceMode: .appleWatch)
        let mirrored2 = MockWorkoutSessionHandle()
        controller.attachMirroredSession(mirrored2)
        controller.discardSession(reason: "unit-test")
        XCTAssertEqual(mirrored2.endCallCount, 1)
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(sentCommands.last?["cmd"] as? String, "end")
        XCTAssertEqual(sentCommands.last?["discard"] as? Bool, true)
    }

    // MARK: - 4. 启动孤儿会话清理

    @MainActor
    func testOrphanRecoveredWorkoutSessionIsEndedAndLogged() {
        let suite = "xt.test.cardio.orphan.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        HeartLive.shared.resetForTesting()
        let controller = CardioController(defaults: defaults, activateWatchSession: false)
        let orphan = MockWorkoutSessionHandle()
        let since = Date().addingTimeInterval(-1)

        controller.handleRecoveredWorkoutSession(orphan, isHeartLiveCurrent: false)

        XCTAssertEqual(orphan.endCallCount, 1, "启动恢复出的孤儿会话必须被 end()")
        let report = BugLog.report(note: "", from: since)
        XCTAssertTrue(report.contains("Cardio: ended orphan workout session"))
        XCTAssertTrue(report.contains("HKWorkoutSession end"))
    }

    // MARK: - 5. 休息计时结束且不在记录页 → HeartLive 进入 stopLater（并在 30 秒内 stop）

    @MainActor
    func testRestTimerStopOutsideEntrySchedulesHeartLiveStopLater() async throws {
        let hr = HeartLive.shared
        let rest = RestTimer.shared
        hr.resetForTesting()
        rest.stop()
        defer {
            rest.stop()
            hr.resetForTesting()
        }

        // 默认延迟必须 <= 30 秒
        XCTAssertLessThanOrEqual(HeartLive.defaultStopLaterDelay, .seconds(30))

        // 场景 A：不在记录页，开始休息后手动跳过/结束 → 必须进入 stopLater 并在延迟后 stop
        hr.stopLaterDelay = .milliseconds(40)
        hr.inEntry = false
        rest.begin(60, exercise: "卧推")
        XCTAssertTrue(hr.running)
        XCTAssertFalse(hr.isStopLaterScheduled)

        rest.stop()
        XCTAssertTrue(hr.isStopLaterScheduled, "不在记录页时休息结束，HeartLive 必须进入 stopLater")
        XCTAssertEqual(hr.stopLaterCallCount, 1)

        let deadline = Date().addingTimeInterval(1.5)
        while (hr.running || hr.isStopLaterScheduled) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertFalse(hr.running, "stopLater 到期后应自动 stop()")
        XCTAssertFalse(hr.isStopLaterScheduled)

        // 场景 B：在记录页中结束休息 → 不应触发 stopLater
        hr.resetForTesting()
        hr.inEntry = true
        rest.begin(60, exercise: "深蹲")
        rest.stop()
        XCTAssertFalse(hr.isStopLaterScheduled, "仍在记录页内结束休息不应触发 stopLater")
        XCTAssertEqual(hr.stopLaterCallCount, 0)
    }

    // MARK: - 6. 「读耳机心率」开关与 App 进后台立即停止规则

    @MainActor
    func testEarbudSessionToggleOutsideEntryDoesNotStartAndBackgroundStopsImmediately() async throws {
        let hr = HeartLive.shared
        hr.resetForTesting()
        defer { hr.resetForTesting() }

        // 在「我」页（不在记录页且无休息计时）打开开关 → 不得启动会话，只显示记录训练时自动开始
        hr.inEntry = false
        hr.isRestTimerRunningProvider = { false }
        hr.setSession(true)
        XCTAssertFalse(hr.sessionOn, "在「我」页打开读耳机心率开关不能立刻开启 HKWorkoutSession")
        XCTAssertFalse(hr.running)
        XCTAssertEqual(hr.sessionStatus, String(localized: "Auto-starts when logging"))

        // 离开记录页后切后台（不在记录/休息中）→ 立即 stop
        hr.inEntry = true
        hr.start(source: "EntryView")
        XCTAssertTrue(hr.running)

        hr.inEntry = false
        hr.stopLater(reason: "leaveEntry")
        XCTAssertTrue(hr.isStopLaterScheduled)

        let prevStops = hr.stopCallCount
        hr.handleAppDidEnterBackground()
        XCTAssertEqual(hr.stopCallCount, prevStops + 1, "App 进后台且不在记录/休息中应立即 stop()")
        XCTAssertFalse(hr.running)
        XCTAssertFalse(hr.isStopLaterScheduled)

        // App 进后台时仍在休息计时，超过后台超时且没在记录/有氧中 → 自动 stop
        hr.resetForTesting()
        hr.inEntry = false
        hr.isRestTimerRunningProvider = { true }
        hr.isCardioActiveProvider = { false }
        hr.backgroundStopDelay = .milliseconds(40)
        hr.start(source: "RestTimer")
        hr.handleAppDidEnterBackground()
        XCTAssertTrue(hr.running)

        let deadline = Date().addingTimeInterval(1.0)
        while hr.running && Date() < deadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertFalse(hr.running, "App 进后台超过超时且不在记录/有氧中应自动 stop()")
    }
}
