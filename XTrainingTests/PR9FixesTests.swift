import CoreLocation
import XCTest
@testable import XTraining

final class PR9FixesTests: XCTestCase {

    // MARK: - 1. 首页天气默认开启 & 关闭后为 false

    @MainActor
    func testHomeWeatherStoreDefaultsToEnabledAndPersistsToggle() {
        let suiteName = "xt.test.weather.default.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = HomeWeatherStore(defaults: defaults, startLocationManager: false)
        XCTAssertTrue(store.isEnabled, "未设置过 xt.showHomeWeather 时默认应为 true")

        store.setEnabled(false)
        XCTAssertFalse(store.isEnabled, "手动关闭后应为 false")

        let reloaded = HomeWeatherStore(defaults: defaults, startLocationManager: false)
        XCTAssertFalse(reloaded.isEnabled, "重新实例化后应保持 false")

        reloaded.setEnabled(true)
        XCTAssertTrue(reloaded.isEnabled)
    }

    // MARK: - 2. 无权限 / 无数据时仍显示占位胶囊（shouldShowPlaceholder）

    @MainActor
    func testHomeWeatherPlaceholderShownWhenNoPermissionOrNoSnapshot() {
        let suiteName = "xt.test.weather.placeholder.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = HomeWeatherStore(defaults: defaults, startLocationManager: false)
        store.authorizationStatus = .notDetermined
        store.snapshot = nil
        XCTAssertFalse(store.shouldShowCapsule)
        XCTAssertTrue(store.shouldShowPlaceholder, "开关开启且未授权定位时应渲染 --° 占位胶囊")

        store.authorizationStatus = .denied
        XCTAssertTrue(store.isLocationDenied)
        XCTAssertFalse(store.shouldShowCapsule)
        XCTAssertTrue(store.shouldShowPlaceholder, "定位被拒时仍应渲染 --° 占位胶囊以便点击跳转设置")

        store.authorizationStatus = .authorizedWhenInUse
        XCTAssertFalse(store.shouldShowCapsule)
        XCTAssertTrue(store.shouldShowPlaceholder, "已授权但尚未拉到天气数据时应渲染 --° 占位胶囊")

        store.snapshot = HomeWeatherStore.demoSnapshot(dark: false)
        XCTAssertTrue(store.shouldShowCapsule)
        XCTAssertFalse(store.shouldShowPlaceholder, "拿到天气快照后切换为正式天气胶囊")

        store.setEnabled(false)
        XCTAssertFalse(store.shouldShowCapsule)
        XCTAssertFalse(store.shouldShowPlaceholder, "开关关闭时不显示任何天气胶囊")
    }

    // MARK: - 3. 训练音乐开关默认开启

    @MainActor
    func testWorkoutMusicRecordingDefaultsToEnabled() {
        let suiteName = "xt.test.music.enabled.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertTrue(WorkoutMusicRecorder.isRecordingEnabled(defaults: defaults))
        defaults.set(false, forKey: WorkoutMusicRecorder.enabledKey)
        XCTAssertFalse(WorkoutMusicRecorder.isRecordingEnabled(defaults: defaults))
    }

    // MARK: - 4. 有氧 13 种运动与旧版 rawValue 解码兼容

    func testCardioSportKindHasThirteenCasesAndDecodesLegacyRawValues() throws {
        XCTAssertEqual(CardioSportKind.allCases.count, 13)

        let legacyJSON = Data(#"["outdoorRun","indoorCycle","stairStepper","elliptical"]"#.utf8)
        let decoded = try JSONDecoder().decode([CardioSportKind].self, from: legacyJSON)
        XCTAssertEqual(decoded, [.outdoorRun, .indoorCycle, .stairStepper, .elliptical])

        let packetJSON = Data(#"{"elapsedSeconds":120,"distanceMeters":500,"activeEnergyKcal":40,"isPaused":false,"sportRaw":"outdoorRun"}"#.utf8)
        let pkt = try JSONDecoder().decode(CardioLivePacket.self, from: packetJSON)
        XCTAssertEqual(pkt.sportRaw, "outdoorRun")
        XCTAssertNil(pkt.goalMinutes)
    }

    // MARK: - 5. 有氧自动设备选择优先级（Watch > 小米手环 > 手机，手动切换优先）

    func testCardioDeviceAutoSelectionAndSavedPreference() {
        XCTAssertEqual(
            CardioDeviceResolver.resolve(isWatchConnected: true, isBandPaired: true, savedPreferenceRaw: nil),
            .appleWatch
        )
        XCTAssertEqual(
            CardioDeviceResolver.resolve(isWatchConnected: false, isBandPaired: true, savedPreferenceRaw: nil),
            .xiaomiBand
        )
        XCTAssertEqual(
            CardioDeviceResolver.resolve(isWatchConnected: false, isBandPaired: false, savedPreferenceRaw: nil),
            .phoneOnly
        )
        XCTAssertEqual(
            CardioDeviceResolver.resolve(isWatchConnected: true, isBandPaired: false, savedPreferenceRaw: CardioDeviceMode.phoneOnly.rawValue),
            .phoneOnly
        )
    }

    // MARK: - 6. 点卡片启动 startSession 且暂停时 elapsedSeconds 不增加

    @MainActor
    func testCardioStartSessionRecordsSportAndPauseFreezesElapsedSeconds() async {
        let suiteName = "xt.test.cardio.ctrl.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let ctrl = CardioController(defaults: defaults, activateWatchSession: false)
        var capturedSport: CardioSportKind? = nil
        var capturedGoal: Int? = nil
        ctrl.onStartSessionForTesting = { s, _, g in
            capturedSport = s
            capturedGoal = g
        }

        ctrl.setGoal(30, for: .rowing)
        XCTAssertEqual(ctrl.goal(for: .rowing), 30)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        await ctrl.startSession(sport: .rowing, deviceMode: .phoneOnly, goalMinutes: ctrl.goal(for: .rowing), at: t0)

        XCTAssertEqual(capturedSport, .rowing)
        XCTAssertEqual(capturedGoal, 30)
        XCTAssertEqual(ctrl.sport, .rowing)
        XCTAssertEqual(ctrl.lastUsedSport, .rowing)
        XCTAssertEqual(ctrl.elapsedSeconds, 0)

        // 运行 45 秒
        ctrl.advanceTick(now: t0.addingTimeInterval(45))
        XCTAssertEqual(ctrl.elapsedSeconds, 45, accuracy: 0.01)

        // 第 45 秒暂停，再推进 30 秒：elapsedSeconds 必须保持 45 秒不增加
        ctrl.togglePause(at: t0.addingTimeInterval(45))
        XCTAssertTrue(ctrl.isPaused)
        ctrl.advanceTick(now: t0.addingTimeInterval(75))
        XCTAssertEqual(ctrl.elapsedSeconds, 45, accuracy: 0.01, "暂停期间计时不能增加")

        // 第 75 秒恢复，推进到第 85 秒：应只增加 10 秒 -> 55 秒
        ctrl.togglePause(at: t0.addingTimeInterval(75))
        XCTAssertFalse(ctrl.isPaused)
        ctrl.advanceTick(now: t0.addingTimeInterval(85))
        XCTAssertEqual(ctrl.elapsedSeconds, 55, accuracy: 0.01)

        // 清理后台任务
        let store = Store()
        await ctrl.finishAndSave(store: store)
    }
}
