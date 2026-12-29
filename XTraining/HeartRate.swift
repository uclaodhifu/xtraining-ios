import SwiftUI
import HealthKit
import CoreBluetooth
import UserNotifications

// MARK: - 心率数据（本机存一份：训练时的实时心率 + 每次组间休息的起止时间）

struct HRPoint: Codable, Hashable { var t: Double; var v: Int }            // t = 秒（1970 起）
struct RestMark: Codable, Hashable { var t: Double; var end: Double?; var ex: String }

enum HRLog {
    private static var dir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("hr", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static func file(_ day: String, _ kind: String) -> URL { dir.appendingPathComponent("\(kind)-\(day).json") }
    private static func read<T: Decodable>(_ u: URL) -> [T] {
        guard let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: d)) ?? []
    }
    private static func write<T: Encodable>(_ v: [T], _ u: URL) {
        if let d = try? JSONEncoder().encode(v) { try? d.write(to: u, options: .atomic) }
    }

    // 实时心率先攒在内存里，每 20 秒写一次文件
    private static var buffer: [HRPoint] = []
    private static var lastT: Double = 0
    private static var lastFlush = Date()
    static func add(_ v: Int, at d: Date = Date()) {
        let t = d.timeIntervalSince1970
        guard t - lastT >= 2 else { return }
        lastT = t
        buffer.append(HRPoint(t: t, v: v))
        if Date().timeIntervalSince(lastFlush) > 20 { flush() }
    }
    static func flush() {
        lastFlush = Date()
        guard !buffer.isEmpty else { return }
        let byDay = Dictionary(grouping: buffer) { Day.str(Date(timeIntervalSince1970: $0.t)) }
        buffer = []
        for (day, ps) in byDay {
            let u = file(day, "pts")
            var all: [HRPoint] = read(u)
            all += ps
            write(all, u)
        }
        cleanup()
    }
    static func points(_ day: String) -> [HRPoint] {
        var all: [HRPoint] = read(file(day, "pts"))
        all += buffer.filter { Day.str(Date(timeIntervalSince1970: $0.t)) == day }
        return all.sorted { $0.t < $1.t }
    }

    static func rests(_ day: String) -> [RestMark] { read(file(day, "rest")) }
    static func addRest(_ ex: String, at d: Date) {
        let day = Day.str(d)
        var r = rests(day)
        // 上一次休息没记结束（比如直接开始了新的休息）：按这次开始算结束
        if let i = r.indices.last, r[i].end == nil { r[i].end = d.timeIntervalSince1970 }
        r.append(RestMark(t: d.timeIntervalSince1970, end: nil, ex: ex))
        write(r, file(day, "rest"))
    }
    static func endRest(at d: Date) {
        let day = Day.str(d)
        var r = rests(day)
        guard let i = r.indices.last, r[i].end == nil else { return }
        r[i].end = d.timeIntervalSince1970
        write(r, file(day, "rest"))
    }
    // 有休息记录的日子（最近的在前）
    static func restDays() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.hasPrefix("rest-") }.map { String($0.dropFirst(5).dropLast(5)) }.sorted(by: >)
    }
    private static var cleaned = false
    private static func cleanup() {
        guard !cleaned else { return }
        cleaned = true
        let cut = Day.add(Day.today, -180)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for n in names {
            let day = String(n.split(separator: "-", maxSplits: 1).last?.dropLast(5) ?? "")
            if day < cut { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
        }
    }
}

// MARK: - 实时心率：耳机 / 手表（iPhone 上开始训练）、蓝牙手环（心率广播）、Apple 健康

@MainActor
final class HeartLive: ObservableObject {
    static let shared = HeartLive()
    private enum SourceKind { case none, ble, session, health }
    private var sourceKind: SourceKind = .none

    @Published private(set) var bpm: Int?
    @Published private(set) var lastAt: Date?
    @Published private(set) var source = ""
    @Published var bleStatus = String(localized: "Disconnected")
    @Published var bleName: String?
    @Published private(set) var sessionOn = false
    @Published private(set) var running = false
    var inEntry = false                                 // 记录页开着

    @AppStorage("xt.hrLine") var line = 115            // 恢复线：心率降到这里就提醒开下一组（自己设）
    @AppStorage("xt.hrAlert") var alertOn = true
    @AppStorage("xt.hrBLE") var bleOn = false
    @AppStorage("xt.hrSession2") var sessionWanted = true   // 默认打开：戴着 AirPods Pro 3 / 手表就直接有心率
    @Published var sessionStatus = String(localized: "Auto-starts when logging")

    static let defaultStopLaterDelay: Duration = .seconds(20)
    static let defaultBackgroundTimeoutDelay: Duration = .seconds(600)

    /// 离开记录页后延迟关闭的时长（默认 20 秒，确保 30 秒内关闭；单测可调短）
    var stopLaterDelay: Duration = HeartLive.defaultStopLaterDelay
    /// App 进后台兜底关闭时长（默认 10 分钟；单测可调短）
    var backgroundStopDelay: Duration = HeartLive.defaultBackgroundTimeoutDelay
    var isRestTimerRunningProvider: () -> Bool = { RestTimer.shared.running }
    var isCardioActiveProvider: () -> Bool = { CardioController.shared.isActive }

    private(set) var isStopLaterScheduled = false
    private(set) var stopLaterCallCount = 0
    private(set) var stopCallCount = 0
    private(set) var isInBackground = false

    private let ble = HRBLE()
    private var session: AnyObject?                     // iOS 26 的 HRSession
    private var hkQuery: HKAnchoredObjectQuery?
    private var stopTask: Task<Void, Never>?
    private var sessionStartTask: Task<Void, Never>?
    private var backgroundStopTask: Task<Void, Never>?
    private var started: Date?

    static var canSession: Bool { if #available(iOS 26.0, *) { return true } else { return false } }

    // 15 秒内收到的才算实时
    var fresh: Int? {
        guard let b = bpm, let l = lastAt, Date().timeIntervalSince(l) < 15 else { return nil }
        return b
    }

    init() {
        let wanted = UserDefaults.standard.object(forKey: "xt.hrSession2") as? Bool ?? true
        sessionStatus = wanted ? String(localized: "Auto-starts when logging") : String(localized: "Off")
        ble.onBPM = { v in MainActor.assumeIsolated { HeartLive.shared.receive(v, from: String(localized: "Band"), kind: .ble) } }
        ble.onStatus = { s, name in MainActor.assumeIsolated { HeartLive.shared.bleStatus = s; if let name { HeartLive.shared.bleName = name } } }
    }

    func isCurrentSession(_ candidate: HKWorkoutSession) -> Bool {
        if #available(iOS 26.0, *), let hr = session as? HRSession {
            return hr.matches(candidate)
        }
        return false
    }

    func receive(_ v: Int, from src: String) {
        receive(v, from: src, kind: .none)
    }

    private func receive(_ v: Int, from src: String, kind: SourceKind) {
        guard v > 30, v < 230 else { return }
        bpm = v; lastAt = Date(); source = src; sourceKind = kind
        HRLog.add(v)
    }

    /// iOS 26+ 训练进行中（记录页开着或在休息）保持 HKWorkoutSession 运行，即使没有心率耳机也不挂起 App，以便锁屏切歌实时更新
    var shouldKeepBackgroundSession: Bool {
        let activeWorkout = inEntry || isRestTimerRunningProvider()
        guard activeWorkout else { return false }
        return sessionWanted || (HeartLive.canSession && FeatureFlags.workoutMusic)
    }

    // 打开记录页或开始休息计时时调用：只在记录页（inEntry == true）或休息计时进行中才开启 HKWorkoutSession
    func start(source: String = "EntryView") {
        stopTask?.cancel(); stopTask = nil; isStopLaterScheduled = false
        backgroundStopTask?.cancel(); backgroundStopTask = nil
        if !running { started = Date() }
        running = true
        if bleOn { ble.start() }
        if shouldKeepBackgroundSession {
            sessionStartTask?.cancel()
            let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            if !DemoMode.active && !isUnitTest {
                sessionStartTask = Task { [weak self] in
                    _ = await Health.shared.ensureHeart()
                    guard let self, !Task.isCancelled else { return }
                    guard self.running, self.shouldKeepBackgroundSession else { return }
                    self.startSession(source: source)
                }
            }
        }
        startHealthWatch()
    }

    // 离开记录页且没有休息计时 → 30 秒内（默认 20 秒）自动停掉，避免体能训练图标残留
    func stopLater(reason: String = "leaveEntry") {
        stopTask?.cancel()
        stopLaterCallCount += 1
        isStopLaterScheduled = true
        let delay = stopLaterDelay
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            self.isStopLaterScheduled = false
            guard !self.inEntry && !self.isRestTimerRunningProvider() else { return }
            self.stop(reason: "stopLater:\(reason)")
        }
    }

    func stop(reason: String = "manual") {
        stopTask?.cancel(); stopTask = nil; isStopLaterScheduled = false
        sessionStartTask?.cancel(); sessionStartTask = nil
        backgroundStopTask?.cancel(); backgroundStopTask = nil
        stopCallCount += 1
        running = false
        ble.stop()
        stopSession(source: reason)
        if let q = hkQuery { Health.shared.hk.stop(q); hkQuery = nil }
        HRLog.flush()
        if sessionWanted && !sessionOn {
            sessionStatus = String(localized: "Auto-starts when logging")
        }
    }

    /// 启动独立有氧会话前先释放耳机心率力量会话，避免双 HKWorkoutSession 冲突
    func stopSessionForCardio() {
        sessionStartTask?.cancel(); sessionStartTask = nil
        stopSession(source: "CardioTakeover")
    }

    /// App 进后台：不在记录/休息中则立即 stop；否则挂 10 分钟兜底检查（进后台超 10 分钟且没在记录/有氧中就 stop）
    func handleAppDidEnterBackground() {
        isInBackground = true
        backgroundStopTask?.cancel(); backgroundStopTask = nil
        if !inEntry && !isRestTimerRunningProvider() {
            if running || sessionOn || isStopLaterScheduled {
                stop(reason: "appBackground")
            }
            return
        }
        let delay = backgroundStopDelay
        backgroundStopTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, self.isInBackground else { return }
            guard !self.inEntry && !self.isCardioActiveProvider() else { return }
            self.stop(reason: "backgroundTimeout10m")
        }
    }

    func handleAppDidBecomeActive() {
        isInBackground = false
        backgroundStopTask?.cancel(); backgroundStopTask = nil
    }

    func setBLE(_ on: Bool) {
        bleOn = on
        if on {
            ble.start(); running = true
            if !inEntry { stopLater(reason: "blePreview") }      // 在「我」页先连上看看，过一会儿自动断开
        } else { ble.stop(); bleStatus = String(localized: "Disconnected") }
    }
    func forgetBLE() { ble.forget(); bleName = nil; if bleOn { ble.start() } }

    func setSession(_ on: Bool) {
        sessionWanted = on
        sessionStartTask?.cancel(); sessionStartTask = nil
        if on {
            // 只在记录页打开或休息计时进行中才真的开会话；在「我」页打开绝不开会话，只显示「记录训练时自动开始」
            let canStartNow = inEntry || isRestTimerRunningProvider()
            if !canStartNow {
                sessionStatus = String(localized: "Auto-starts when logging")
                let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
                if !DemoMode.active && !isUnitTest {
                    Task { _ = await Health.shared.ensureHeart() }
                }
                return
            }
            let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            if !DemoMode.active && !isUnitTest {
                sessionStartTask = Task { [weak self] in
                    _ = await Health.shared.ensureHeart()
                    guard let self, !Task.isCancelled, self.sessionWanted else { return }
                    if self.inEntry || self.isRestTimerRunningProvider() {
                        self.running = true
                        self.startSession(source: "HeartSheet")
                    } else {
                        self.sessionStatus = String(localized: "Auto-starts when logging")
                    }
                }
            }
        } else {
            stopSession(source: "toggleOff")
            sessionStatus = String(localized: "Off")
        }
    }

    private func startSession(source: String) {
        guard session == nil, shouldKeepBackgroundSession else { return }
        if #available(iOS 26.0, *) {
            let s = HRSession(store: Health.shared.hk)
            s.onBPM = { v in MainActor.assumeIsolated { HeartLive.shared.receive(v, from: String(localized: "Earbuds / Watch"), kind: .session); HeartLive.shared.sessionStatus = String(localized: "Reading live HR from Earbuds / Watch") } }
            s.onStatus = { t in MainActor.assumeIsolated { HeartLive.shared.sessionStatus = t; BugLog.add("HR session: " + t) } }
            do {
                try s.start(source: source); session = s; sessionOn = true
                sessionStatus = String(localized: "Session started — waiting for earbud HR…")
                // 25 秒还没收到心率：提示检查耳机
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(25))
                    guard let self, self.sessionOn, self.sourceKind != .session || self.fresh == nil else { return }
                    self.sessionStatus = String(localized: "Session started, but no HR received yet. Wear both AirPods and enable Heart Rate in Settings → Your AirPods.")
                }
            } catch {
                sessionOn = false
                sessionStatus = String(localized: "Failed to start session: \(error.localizedDescription)")
                BugLog.add("HR session failed: \(error)")
            }
        } else {
            sessionStatus = String(localized: "Requires iOS 26 or later")
        }
    }
    private func stopSession(source: String) {
        if #available(iOS 26.0, *), let s = session as? HRSession {
            // 练了 5 分钟以上就存成一次力量训练（Apple 健康里能看到时长、心率、消耗）
            s.stop(save: Date().timeIntervalSince(s.began) > 300, source: source)
        }
        session = nil; sessionOn = false
    }

    /// 单测用：重置状态与可注入依赖
    func resetForTesting() {
        stopTask?.cancel(); stopTask = nil
        sessionStartTask?.cancel(); sessionStartTask = nil
        backgroundStopTask?.cancel(); backgroundStopTask = nil
        isStopLaterScheduled = false
        stopLaterCallCount = 0
        stopCallCount = 0
        isInBackground = false
        inEntry = false
        running = false
        sessionOn = false
        session = nil
        stopLaterDelay = Self.defaultStopLaterDelay
        backgroundStopDelay = Self.defaultBackgroundTimeoutDelay
        isRestTimerRunningProvider = { RestTimer.shared.running }
        isCardioActiveProvider = { CardioController.shared.isActive }
    }

    // Apple Watch 等写进 Apple 健康的心率：有新数据就拿最新的一条（手表同步会慢几秒到几分钟）
    private func startHealthWatch() {
        guard Health.shared.connected, hkQuery == nil else { return }
        let type = HKQuantityType(.heartRate)
        let pred = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-120), end: nil)
        let handler: (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, Error?) -> Void = { _, samples, _, _, _ in
            guard let q = (samples as? [HKQuantitySample])?.max(by: { $0.endDate < $1.endDate }) else { return }
            let v = Int(q.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
            let at = q.endDate
            let watch = q.sourceRevision.productType?.contains("Watch") == true
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let me = HeartLive.shared
                    // 只在比现有的新、而且是 2 分钟内的数据时才用（耳机/手环直连的更实时，优先）
                    guard Date().timeIntervalSince(at) < 120, (me.lastAt ?? .distantPast) < at else { return }
                    if (me.sourceKind == .ble || me.sourceKind == .session), me.fresh != nil { return }
                    me.bpm = v; me.lastAt = at; me.sourceKind = .health
                    me.source = watch ? "Apple Watch" : String(localized: "Apple Health")
                }
            }
        }
        let q = HKAnchoredObjectQuery(type: type, predicate: pred, anchor: nil, limit: HKObjectQueryNoLimit, resultsHandler: handler)
        q.updateHandler = handler
        Health.shared.hk.execute(q)
        hkQuery = q
    }
}

// MARK: - 蓝牙心率（标准心率服务 0x180D，小米/华为手环的「心率广播」、心率带都支持）

final class HRBLE: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let service = CBUUID(string: "180D")
    private static let measure = CBUUID(string: "2A37")
    private static let savedKey = "xt.hrBLEId"
    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var wanted = false
    var onBPM: (Int) -> Void = { _ in }
    var onStatus: (String, String?) -> Void = { _, _ in }

    func start() {
        if wanted, device != nil { return }
        wanted = true
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) } else { go() }
    }
    func stop() {
        wanted = false
        central?.stopScan()
        if let d = device { central?.cancelPeripheralConnection(d) }
        device = nil
    }
    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
        stop()
    }

    private func go() {
        guard wanted, let c = central, c.state == .poweredOn else { return }
        // 1. 以前连过的那个  2. 已经连在手机上的心率设备  3. 搜附近开着心率广播的
        if let s = UserDefaults.standard.string(forKey: Self.savedKey), let id = UUID(uuidString: s),
           let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            connect(p); return
        }
        if let p = c.retrieveConnectedPeripherals(withServices: [Self.service]).first { connect(p); return }
        onStatus(String(localized: "Scanning…"), nil)
        c.scanForPeripherals(withServices: [Self.service])
    }
    private func connect(_ p: CBPeripheral) {
        device = p
        p.delegate = self
        onStatus(String(localized: "Connecting…"), p.name)
        central?.connect(p)
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: go()
        case .unauthorized: onStatus(String(localized: "Bluetooth permission denied — enable in Settings"), nil)
        case .poweredOff: onStatus(String(localized: "Bluetooth is off"), nil)
        default: break
        }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        c.stopScan()
        connect(p)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.savedKey)
        onStatus(String(localized: "Connected"), p.name)
        p.discoverServices([Self.service])
    }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        onStatus(String(localized: "Connection failed — check HR broadcast on band"), p.name)
        if wanted { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.go() } }
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        onStatus(wanted ? String(localized: "Disconnected, reconnecting…") : String(localized: "Disconnected"), p.name)
        if wanted { c.connect(p) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] where s.uuid == Self.service { p.discoverCharacteristics([Self.measure], for: s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] where ch.uuid == Self.measure { p.setNotifyValue(true, for: ch) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let d = ch.value, d.count >= 2 else { return }
        let b = [UInt8](d)
        let v = (b[0] & 0x01) == 0 ? Int(b[1]) : (d.count >= 3 ? Int(b[1]) | (Int(b[2]) << 8) : 0)
        if v > 0 { onBPM(v) }
    }
}

// MARK: - iOS 26：在 iPhone 上开始一次力量训练，读 AirPods Pro 3 / Powerbeats Pro 2 / 手表的实时心率

@available(iOS 26.0, *)
final class HRSession: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    let store: HKHealthStore
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    var began = Date()
    var onBPM: (Int) -> Void = { _ in }
    var onStatus: (String) -> Void = { _ in }
    /// 默认是力量训练（记录页耳机心率）；有氧 AirPods 模式传入对应运动的配置
    let configuration: HKWorkoutConfiguration
    init(store: HKHealthStore, configuration: HKWorkoutConfiguration? = nil) {
        self.store = store
        if let configuration {
            self.configuration = configuration
        } else {
            let c = HKWorkoutConfiguration()
            c.activityType = .traditionalStrengthTraining
            c.locationType = .indoor
            self.configuration = c
        }
    }
    private func status(_ t: String) { DispatchQueue.main.async { self.onStatus(t) } }

    func matches(_ candidate: HKWorkoutSession) -> Bool {
        session === candidate
    }

    func start(source: String = "HeartLive") throws {
        let c = configuration
        let s = try HKWorkoutSession(healthStore: store, configuration: c)
        let b = s.associatedWorkoutBuilder()
        let src = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: c)
        src.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)   // 明确要心率
        b.dataSource = src
        s.delegate = self
        b.delegate = self
        session = s; builder = b
        began = Date()
        BugLog.workoutSession(action: "start", type: "strength-earbud-hr", source: source, at: began)
        s.startActivity(with: began)
        b.beginCollection(withStart: began) { [weak self] ok, err in
            if !ok { self?.status(String(localized: "Failed to start recording: \(err?.localizedDescription ?? String(localized: "Unknown error"))")) }
        }
    }

    func stop(save: Bool, source: String = "HeartLive", completion: ((Bool) -> Void)? = nil) {
        guard let s = session, let b = builder else { completion?(false); return }
        let endedAt = Date()
        BugLog.workoutSession(action: "end", type: "strength-earbud-hr(save=\(save))", source: source, at: endedAt)
        s.end()
        b.endCollection(withEnd: endedAt) { _, _ in
            if save {
                b.finishWorkout { w, _ in DispatchQueue.main.async { completion?(w != nil) } }
            } else {
                b.discardWorkout()
                DispatchQueue.main.async { completion?(false) }
            }
        }
        session = nil; builder = nil
    }

    func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let t = HKQuantityType(.heartRate)
        guard types.contains(t), let q = b.statistics(for: t)?.mostRecentQuantity() else { return }
        let v = Int(q.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
        DispatchQueue.main.async { self.onBPM(v) }
    }
    func workoutBuilderDidCollectEvent(_ b: HKLiveWorkoutBuilder) {}
    func workoutSession(_ s: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        if toState == .stopped || toState == .ended {
            BugLog.workoutSession(action: "end", type: "strength-earbud-hr", source: "HRSession.didChangeTo(\(toState.rawValue))", at: date)
            status(String(localized: "Session ended"))
        }
    }
    func workoutSession(_ s: HKWorkoutSession, didFailWithError error: Error) {
        status(String(localized: "Session error: \(error.localizedDescription)"))
    }
}

// MARK: - 心率设置（休息条上点心形打开）

struct HeartSheet: View {
    @ObservedObject private var hr = HeartLive.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "heart.fill").foregroundStyle(.red)
                                .symbolEffect(.pulse, isActive: hr.fresh != nil)
                            Text(hr.fresh.map(String.init) ?? "--")
                                .font(.system(size: 48, weight: .heavy, design: .rounded)).monospacedDigit()
                                .contentTransition(.numericText())
                            Text("bpm").foregroundStyle(.secondary)
                            Spacer()
                            Text(hr.fresh != nil ? hr.source : String(localized: "No live heart rate")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(height: 60)
                    }
                }
                Section {
                    if HeartLive.canSession {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: Binding(get: { hr.sessionWanted }, set: { hr.setSession($0) })) {
                                Label("Earbuds / Apple Watch", systemImage: "airpodspro")
                            }
                            Text(
                                AppLang.isChinese
                                    ? "开启后，记录训练时控制中心会显示『体能训练』图标，这是 iPhone 读取耳机心率的系统要求，离开记录页会自动关闭。"
                                    : "When enabled, Control Center shows the Workout icon while logging — required by iOS to read live earbud heart rate, and turns off automatically after leaving."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        if hr.sessionWanted {
                            // 固定 3 行高：文字变了行高也不变（列表行高反复变会让排版死循环）
                            Text(hr.sessionStatus).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(3, reservesSpace: true)
                        }
                    }
                    Toggle(isOn: Binding(get: { hr.bleOn }, set: { hr.setBLE($0) })) {
                        Label("HR Band / Strap (Bluetooth)", systemImage: "dot.radiowaves.left.and.right")
                    }
                    if hr.bleOn {
                        HStack {
                            Text(hr.bleName ?? String(localized: "Band")).foregroundStyle(.secondary)
                            Spacer()
                            Text(hr.bleStatus).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if hr.bleName != nil { Button("Switch Device") { hr.forgetBLE() } }
                    }
                } header: { Text("Heart Rate Sources") } footer: {
                    if HeartLive.canSession {
                        Text("Earbuds / Apple Watch: starts an indoor strength session on iPhone when logging to read live HR from AirPods Pro 3 or Powerbeats Pro 2 (other AirPods don't measure HR) and saves to Apple Health.\nHR Band: enable Heart Rate Broadcast in your band's app (Xiaomi, Huawei, Polar, Garmin, etc.) to auto-connect.\nApple Watch HR synced via Apple Health is also used automatically with a slight delay.")
                    } else {
                        Text("HR Band: enable Heart Rate Broadcast in your band's app (Xiaomi, Huawei, Polar, Garmin, etc.) to auto-connect.\nApple Watch HR synced via Apple Health is also used automatically with a slight delay.")
                    }
                }
                Section {
                    Stepper(value: $hr.line, in: 80...160, step: 5) {
                        HStack {
                            Text("Alert at")
                            Text("\(hr.line)").font(.title3.bold()).monospacedDigit().foregroundStyle(.green)
                            Text("bpm")
                        }
                    }
                    Toggle("Alert when HR drops to recovery line", isOn: $hr.alertOn)
                } header: { Text("Recovery Line") } footer: {
                    Text("During rest, whichever finishes first — countdown or HR dropping to this line — triggers an alert. Set lower for longer rest, higher for faster pace.")
                }
            }
            .navigationTitle("HR Recovery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .toggleStyle(GreenSwitch())
    }
}
