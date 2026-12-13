import SwiftUI
import CoreLocation
import MapKit
import PhotosUI
import Security

// MARK: - 健身房打卡地球：数据
// 服务器和问题记录共用（xt-bugs，香港机房）。只上传选中的健身房 + 昵称 + 部位，不传个人坐标。

// 训练里记的“本次训练地点”
struct GymRef: Codable, Hashable {
    var id: String = ""        // 服务器上的编号；空 = 还没在服务器建（网不好时先记着，之后补传）
    var name: String
    var city: String = ""
    var lat: Double
    var lon: Double
}

// 今天的训练（打卡地球上点小人看）
struct TodayEx: Codable, Hashable { var n: String; var plan: Int; var done: Int; var top: String? = nil }
struct TodayItem: Codable, Hashable { var gym: String; var level: Int; var t: Double; var ex: [TodayEx] }
struct TodayResp: Codable { var ok: Bool; var item: TodayItem? }

struct GymPerson: Codable, Hashable {
    var uid: String
    var nick: String
    var parts: [String]
    var t: Double
    var a: String? = nil      // 这个人选的打卡小人
    var p: String? = nil      // 选「我自己」且照片审核通过：照片地址
}

struct GymPending: Codable, Hashable { var url: String; var uid: String }

struct GymInfo: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var city: String
    var lat: Double
    var lon: Double
    var by: String
    var uid: String
    var total: Int
    var checkins: Int
    var week: Int
    var month: Int
    var top: [String]
    var cover: String?
    var photos: [String]
    var pending: [GymPending]
    var recent: [GymPerson]
    var dy: String? = nil
    var dyu: String? = nil
    var dyuid: String? = nil
    var dyn: String? = nil
    var dya: String? = nil
    var dyf: Int? = nil
    var ref: GymRef { GymRef(id: id, name: name, city: city, lat: lat, lon: lon) }
    func count(_ range: Int) -> Int { range == 0 ? week : range == 1 ? month : total }
}

struct GymWorld: Codable, Equatable {
    var t: Double
    var weekPeople: Int
    var weekGyms: Int
    var monthPeople: Int
    var monthGyms: Int
    var allPeople: Int
    var gyms: [GymInfo]

    /// 忽略服务器响应时间戳 t，只比较业务内容是否真的变了（避免回首页刷新导致无意义全量重画）
    func hasSameContent(as other: GymWorld) -> Bool {
        weekPeople == other.weekPeople
            && weekGyms == other.weekGyms
            && monthPeople == other.monthPeople
            && monthGyms == other.monthGyms
            && allPeople == other.allPeople
            && gyms == other.gyms
    }
}

// 本机设备密钥：32 字节随机数转 64 位十六进制，存进 Keychain（xt.deviceKey，AfterFirstUnlock）
enum DeviceKeyStore {
    static let defaultAccount = "xt.deviceKey"
    private static let lock = NSLock()
    private static var memoryFallback: [String: String] = [:]

    static func generateHexKey() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255, using: &rng) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func isValidKey(_ key: String) -> Bool {
        key.count >= 32 && key.count <= 128 && key.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0)
        }
    }

    static func current(account: String = defaultAccount) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let stored = Keychain.get(account), isValidKey(stored) {
            memoryFallback.removeValue(forKey: account)
            return stored
        }
        if let cached = memoryFallback[account], isValidKey(cached) {
            return cached
        }
        let fresh = generateHexKey()
        let status = Keychain.setStatus(fresh, account)
        if status != errSecSuccess {
            memoryFallback[account] = fresh
        }
        return fresh
    }

    static func delete(account: String = defaultAccount) {
        lock.lock()
        defer { lock.unlock() }
        memoryFallback.removeValue(forKey: account)
        Keychain.delete(account)
    }

    @discardableResult
    static func regenerate(account: String = defaultAccount) -> String {
        delete(account: account)
        return current(account: account)
    }
}

enum GymAPI {
    // 先走自己的域名（国内能连），连不上再试 vercel.app
    static let bases = ["https://api.linshan.cloud/api/", "https://xt-bugs.vercel.app/api/"]
    static let base = bases[0]
    // 照片存储的域名国内常打不开：改走自己的域名转一下
    static func img(_ s: String) -> String {
        guard let r = s.range(of: ".public.blob.vercel-storage.com/") else { return s }
        return "https://api.linshan.cloud/img/" + s[r.upperBound...]
    }
    // 依次试每个地址，返回第一个 200 的结果；403 bad_key 立即停止并提示用户，不换 uid
    private static func send(_ r: URLRequest) async -> Data? {
        guard Net.allowed, FeatureFlags.gymGlobe, PrivacyConsent.granted else { return nil }
        for b in bases {
            var x = r
            x.url = URL(string: r.url!.absoluteString.replacingOccurrences(of: base, with: b))
            guard let (d, resp) = try? await URLSession.shared.data(for: x),
                  let http = resp as? HTTPURLResponse else { continue }
            if http.statusCode == 200 { return d }
            if http.statusCode == 403,
               let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               j["why"] as? String == "bad_key" {
                await MainActor.run { GymStore.shared.reportBadKeyError() }
                return nil
            }
        }
        return nil
    }
    static func req(_ path: String, method: String = "GET", json: Any? = nil, body: Data? = nil, type: String? = nil, timeout: Double = 15) -> URLRequest {
        var r = URLRequest(url: URL(string: base + path)!, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue("xtraining", forHTTPHeaderField: "X-App")
        r.setValue(DeviceKeyStore.current(), forHTTPHeaderField: "X-Key")
        if let json { r.httpBody = try? JSONSerialization.data(withJSONObject: json); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let body { r.httpBody = body; r.setValue(type ?? "application/octet-stream", forHTTPHeaderField: "Content-Type") }
        return r
    }
    private static func call(_ r: URLRequest) async -> [String: Any]? {
        guard let d = await send(r),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["ok"] as? Bool == true else { return nil }
        if let p = j["pid"] as? String, !p.isEmpty {
            await MainActor.run { GymStore.shared.updatePID(p) }
        }
        return j
    }
    static func world() async -> (GymWorld, Data)? {
        guard let d = await send(req("gyms", timeout: 20)) else { return nil }
        let decoded: GymWorld? = await Task.detached(priority: .utility) {
            try? JSONDecoder().decode(GymWorld.self, from: d)
        }.value
        guard let w = decoded else { return nil }
        return (w, d)
    }
    static func create(_ g: GymRef, by: String, uid: String) async -> String? {
        await call(req("gyms", method: "POST", json: ["name": g.name, "city": g.city, "lat": g.lat, "lon": g.lon, "by": by, "uid": uid]))?["id"] as? String
    }
    static func checkin(gym: String, uid: String, nick: String, parts: [String]) async -> Bool {
        await call(req("checkin", method: "POST", json: ["gym": gym, "uid": uid, "nick": nick, "parts": parts, "a": LifterChar.mine.rawValue])) != nil
    }
    static func setChar(uid: String, char: String) async -> Bool {
        await call(req("me", method: "POST", json: ["uid": uid, "a": char])) != nil
    }
    static func fix(gym: String, uid: String, lat: Double, lon: Double, city: String) async -> Bool {
        await call(req("gymfix", method: "POST", json: ["gym": gym, "uid": uid, "lat": lat, "lon": lon, "city": city])) != nil
    }
    static func avatar(uid: String, jpg: Data) async -> Bool {
        await call(req("avatar?uid=\(uid)", method: "POST", body: jpg, type: "image/jpeg", timeout: 40)) != nil
    }
    // 「看 TA 今天练什么」：上传自己今天的训练（按公开档位），读别人的
    static func shareToday(uid: String, gym: String, level: Int, ex: [TodayEx]) async -> Bool {
        let arr: [[String: Any]] = ex.map { x in
            var d: [String: Any] = ["n": x.n, "plan": x.plan, "done": x.done]
            if let t = x.top { d["top"] = t }
            return d
        }
        return await call(req("today", method: "POST", json: ["uid": uid, "gym": gym, "level": level, "ex": arr])) != nil
    }
    static func today(uid: String) async -> TodayItem?? {
        guard let d = await send(req("today?uid=\(uid)", timeout: 12)),
              let r = try? JSONDecoder().decode(TodayResp.self, from: d), r.ok else { return nil }
        return .some(r.item)
    }
    static func photo(gym: String, uid: String, jpg: Data) async -> Bool {
        await call(req("photo?gym=\(gym)&uid=\(uid)", method: "POST", body: jpg, type: "image/jpeg", timeout: 40)) != nil
    }
    static func report(uid: String, targetType: String, targetId: String, reason: String) async -> Bool {
        await call(req("report", method: "POST", json: [
            "uid": uid,
            "target_type": targetType,
            "target_id": targetId,
            "reason": reason,
        ])) != nil
    }
    static func deleteMe(uid: String) async -> Bool {
        let ok = await call(req("delete-me", method: "POST", json: ["uid": uid])) != nil
        if ok {
            DeviceKeyStore.delete()
            UserDefaults.standard.removeObject(forKey: "xt.pid")
            await MainActor.run { GymStore.shared.clearPID() }
        }
        return ok
    }
}

@MainActor
final class GymStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = GymStore()
    @Published var world: GymWorld? = nil
    @Published var loading = false
    @Published var failed = false
    @Published var location: CLLocation? = nil
    @Published var locDenied = false
    @Published var myUploads: [String: [Data]] = [:]   // 自己刚传、还在审核的照片（本机显示“审核中”）
    @Published var blockedUIDs: Set<String> = []
    @Published var blockedNames: [String: String] = [:]
    @Published private(set) var pid: String = UserDefaults.standard.string(forKey: "xt.pid") ?? ""
    @Published var keyAuthError: String? = nil
    @Published var inGlobeOverlay = false

    private let ud = UserDefaults.standard
    private var lastRefreshAt: Date? = nil
    static let refreshThrottleSeconds: TimeInterval = 300
    private let lm = CLLocationManager()

    private(set) var uid: String = {
        if let s = UserDefaults.standard.string(forKey: "xt.uid") { return s }
        let s = UUID().uuidString.lowercased(); UserDefaults.standard.set(s, forKey: "xt.uid"); return s
    }()
    private(set) var deviceKey: String = DeviceKeyStore.current()

    static var badKeyErrorMessage: String {
        String(localized: "Device verification failed. Please go to Settings → Contact Us.")
    }

    func reportBadKeyError() {
        keyAuthError = Self.badKeyErrorMessage
    }

    func updatePID(_ newPID: String?) {
        guard let p = newPID?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return }
        if pid != p {
            pid = p
            ud.set(p, forKey: "xt.pid")
        }
    }

    func clearPID() {
        pid = ""
        ud.removeObject(forKey: "xt.pid")
    }

    func isMe(_ id: String) -> Bool {
        guard !id.isEmpty else { return false }
        if id == uid { return true }
        return !pid.isEmpty && id == pid
    }
    // 公开到打卡地球（第一次打卡时问，默认打开）
    var isPublic: Bool {
        get { ud.object(forKey: "xt.gymPublic") as? Bool ?? true }
        set { ud.set(newValue, forKey: "xt.gymPublic"); objectWillChange.send(); reshareToday() }
    }
    // 训练公开档位：1 只公开部位 2 公开动作 3 公开动作和重量（不公开 = isPublic 关掉）
    var shareLevel: Int {
        get { ud.object(forKey: "xt.shareLevel") as? Int ?? 1 }
        set { ud.set(newValue, forKey: "xt.shareLevel"); objectWillChange.send(); reshareToday() }
    }
    var lastGym: GymRef? {
        get { ud.data(forKey: "xt.lastGym").flatMap { try? JSONDecoder().decode(GymRef.self, from: $0) } }
        set { ud.set(try? JSONEncoder().encode(newValue), forKey: "xt.lastGym"); objectWillChange.send() }
    }
    // 没传上去的打卡，下次打开 App 再传
    private var queue: [[String: String]] {
        get { (ud.array(forKey: "xt.gymQueue") as? [[String: String]]) ?? [] }
        set { ud.set(newValue, forKey: "xt.gymQueue") }
    }
    private var sent: Set<String> {
        get { Set(ud.stringArray(forKey: "xt.gymSent") ?? []) }
        set { ud.set(Array(newValue.suffix(300)), forKey: "xt.gymSent") }
    }
    // 地球按钮上的小红点：我常去的健身房本周来的人比上次看时多了
    var seenCount: Int {
        get { ud.integer(forKey: "xt.gymSeen") }
        set { ud.set(newValue, forKey: "xt.gymSeen"); objectWillChange.send() }
    }
    var myGymWeek: Int { guard let g = lastGym, let w = world else { return 0 }; return w.gyms.first { $0.id == g.id }?.checkins ?? 0 }
    var hasNew: Bool { myGymWeek > seenCount && seenCount > 0 }

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if let d = ud.data(forKey: "xt.gymWorld"), let w = try? JSONDecoder().decode(GymWorld.self, from: d) { world = w }
        blockedUIDs = Set(ud.stringArray(forKey: "xt.blockedUIDs") ?? [])
        blockedNames = (ud.dictionary(forKey: "xt.blockedNames") as? [String: String]) ?? [:]
    }

    func isBlocked(_ targetUID: String) -> Bool {
        guard !targetUID.isEmpty, !isMe(targetUID) else { return false }
        return blockedUIDs.contains(targetUID)
    }

    func blockUser(uid targetUID: String, nick: String) {
        guard !targetUID.isEmpty, !isMe(targetUID) else { return }
        blockedUIDs.insert(targetUID)
        if !nick.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blockedNames[targetUID] = nick
        }
        ud.set(Array(blockedUIDs).sorted(), forKey: "xt.blockedUIDs")
        ud.set(blockedNames, forKey: "xt.blockedNames")
        guard FeatureFlags.gymGlobe else { return }
        let myUID = uid
        Task { _ = await GymAPI.report(uid: myUID, targetType: "user", targetId: targetUID, reason: "block") }
    }

    func unblockUser(_ targetUID: String) {
        blockedUIDs.remove(targetUID)
        blockedNames.removeValue(forKey: targetUID)
        ud.set(Array(blockedUIDs).sorted(), forKey: "xt.blockedUIDs")
        ud.set(blockedNames, forKey: "xt.blockedNames")
    }

    func resetIdentityAfterDelete() {
        DeviceKeyStore.delete()
        clearPID()
        let newUID = UUID().uuidString.lowercased()
        uid = newUID
        ud.set(newUID, forKey: "xt.uid")
        deviceKey = DeviceKeyStore.regenerate()
        UGCConsent.agreed = false
        ud.removeObject(forKey: "xt.gymQueue")
        ud.removeObject(forKey: "xt.gymSent")
        ud.removeObject(forKey: "xt.todayWorkout")
        ud.removeObject(forKey: "xt.avatarPending")
        ud.removeObject(forKey: "xt.charPending")
        myUploads = [:]
        AvatarCache.shared.clearMine()
        objectWillChange.send()
    }

    func refresh(force: Bool = false) async {
        guard FeatureFlags.gymGlobe, PrivacyConsent.granted else { return }
        if DemoMode.active { return }
        if !force, let t = lastRefreshAt, Date().timeIntervalSince(t) < Self.refreshThrottleSeconds { return }
        if loading { return }
        loading = true; defer { loading = false }
        BugLog.add("GymStore refresh(force: \(force))")
        if let (w, d) = await GymAPI.world() {
            lastRefreshAt = Date()
            if let existing = world, existing.hasSameContent(as: w) {
                if failed { failed = false }
            } else {
                world = w
                if failed { failed = false }
            }
            ud.set(d, forKey: "xt.gymWorld")
            if seenCount == 0 { seenCount = max(1, myGymWeek) }
        } else {
            if !failed { failed = true }
        }
        await flush()
        if let c = ud.string(forKey: "xt.charPending"), await GymAPI.setChar(uid: uid, char: c) { ud.removeObject(forKey: "xt.charPending") }
        if pid.isEmpty, keyAuthError == nil {
            _ = await GymAPI.setChar(uid: uid, char: LifterChar.mine.rawValue)
        }
        if ud.bool(forKey: "xt.avatarPending"), let jpg = AvatarCache.shared.mineJPG, await GymAPI.avatar(uid: uid, jpg: jpg) { ud.removeObject(forKey: "xt.avatarPending") }
    }

    // 在「我」页换了小人：告诉服务器，地球上马上换（没网就下次打开地球再补）
    // 上传自己的头像照片（失败了下次打开再传）
    func uploadAvatar(_ jpg: Data) {
        guard FeatureFlags.gymGlobe else { return }
        ud.set(true, forKey: "xt.avatarPending")
        Task { if await GymAPI.avatar(uid: uid, jpg: jpg) { ud.removeObject(forKey: "xt.avatarPending") } }
    }
    func setChar(_ c: LifterChar) {
        guard FeatureFlags.gymGlobe else { return }
        ud.set(c.rawValue, forKey: "xt.charPending")
        objectWillChange.send()
        Task { if await GymAPI.setChar(uid: uid, char: c.rawValue) { ud.removeObject(forKey: "xt.charPending"); await refresh(force: true) } }
    }

    func gym(_ id: String) -> GymInfo? { world?.gyms.first { $0.id == id } }

    // MARK: 定位（只用来排附近的健身房，不上传）
    func locate() {
        guard FeatureFlags.gymGlobe, PrivacyConsent.granted else { return }
        if DemoMode.active { return }
        switch lm.authorizationStatus {
        case .notDetermined: lm.requestWhenInUseAuthorization()
        case .denied, .restricted: locDenied = true
        default: lm.requestLocation()
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.locDenied = s == .denied || s == .restricted
            if s == .authorizedWhenInUse || s == .authorizedAlways { self.lm.requestLocation() }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let x = l.last else { return }
        // 国内地图用的是火星坐标：换算一下，和苹果地图上搜到的健身房对得上
        let g = ChinaCoord.toMap(x.coordinate)
        let y = CLLocation(coordinate: g, altitude: x.altitude, horizontalAccuracy: x.horizontalAccuracy, verticalAccuracy: x.verticalAccuracy, timestamp: x.timestamp)
        Task { @MainActor in self.location = y }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {}

    func distance(_ lat: Double, _ lon: Double) -> Double? {
        location.map { $0.distance(from: CLLocation(latitude: lat, longitude: lon)) }
    }
    // 打开训练页时：人在上次那家附近（1.5 公里内）就自动选上
    func suggestion() -> GymRef? {
        guard let g = lastGym, let d = distance(g.lat, g.lon), d < 1500 else { return nil }
        return g
    }

    // MARK: 建健身房 / 打卡 / 传照片
    func ensureID(_ g: GymRef) async -> GymRef? {
        guard FeatureFlags.gymGlobe else { return nil }
        if !g.id.isEmpty { return g }
        guard NickFilter.isValidGymName(g.name) else { return nil }
        let safeNick = NickFilter.isValidNickname(Store.nick) ? Store.nick : String(localized: "Lifter")
        guard let id = await GymAPI.create(g, by: safeNick, uid: uid) else { return nil }
        var r = g; r.id = id; return r
    }

    // 保存训练时调用：公开且已同意社区规则才传；同一次训练只传一次；传不上就排队
    func checkin(workoutID: String, gym: GymRef, parts: [String], date: String) {
        guard FeatureFlags.gymGlobe else { return }
        lastGym = gym
        guard isPublic, UGCConsent.agreed, date == Day.today else { return }
        let key = workoutID + "|" + gym.name + "|" + parts.joined(separator: ",")
        guard !sent.contains(key) else { return }
        var q = queue.filter { $0["w"] != workoutID }
        q.append(["w": workoutID, "key": key, "id": gym.id, "name": gym.name, "city": gym.city, "lat": "\(gym.lat)", "lon": "\(gym.lon)", "parts": parts.joined(separator: ","), "date": date])
        queue = q
        Task { await flush() }
    }

    // 保存训练时：把今天的动作按公开档位传上去（体重从不上传）；隔天的不传
    func shareToday(_ w: Workout) {
        guard FeatureFlags.gymGlobe else { return }
        guard w.date == Day.today, w.gym != nil else { return }
        if let d = try? JSONEncoder().encode(w) { ud.set(d, forKey: "xt.todayWorkout") }
        reshareToday()
    }
    // 改了公开设置：马上按新档位重传（档位降低时服务器会删掉多余的内容）
    func reshareToday() {
        guard FeatureFlags.gymGlobe else { return }
        guard UGCConsent.agreed, let d = ud.data(forKey: "xt.todayWorkout"), let w = try? JSONDecoder().decode(Workout.self, from: d),
              w.date == Day.today, let g = w.gym else { return }
        let level = isPublic ? shareLevel : 1
        let ex = Self.todayEx(w, level: level), uid = uid
        Task {
            // 新建的健身房要等打卡流程拿到 id；拿不到也照样传（gym 为空不影响看）
            let gid = g.id.isEmpty ? (lastGym?.name == g.name ? lastGym?.id ?? "" : "") : g.id
            _ = await GymAPI.shareToday(uid: uid, gym: gid, level: level, ex: ex)
        }
    }
    static func todayEx(_ w: Workout, level: Int) -> [TodayEx] {
        guard level >= 2 else { return [] }
        return w.exercises.filter { !$0.name.isEmpty }.prefix(30).map { x in
            let done = x.sets.filter { !$0.r.isEmpty || (x.isCardio && !$0.min.isEmpty) }
            var top: String? = nil
            if level >= 3 && !done.isEmpty {
                if x.isCardio {
                    let m = done.reduce(0) { $0 + (Double($1.min) ?? 0) }
                    if m > 0 { let ms = "\(Int(m))"; top = String(localized: "\(ms) min") }
                } else if let b = done.max(by: { $0.weight < $1.weight }) {
                    let exLb = WU.lb(for: x.name)
                    let exUnit = WU.symbol(for: x.name)
                    let wDisp = WU.displayString(fromStoredKg: b.w, inLb: exLb)
                    top = b.weight > 0 ? "\(wDisp)\(exUnit) × \(b.r)" : String(localized: "\(b.r) reps")
                }
            }
            return TodayEx(n: x.name, plan: x.isCardio ? 1 : max(x.sets.count, done.count), done: x.isCardio ? (done.isEmpty ? 0 : 1) : done.count, top: top)
        }
    }

    private var flushing = false
    func flush() async {
        guard FeatureFlags.gymGlobe, PrivacyConsent.granted else { return }
        guard !flushing else { return }
        flushing = true; defer { flushing = false }
        for item in queue {
            // 隔天的就不补了（打卡只算当天）
            guard item["date"] == Day.today else { queue = queue.filter { $0 != item }; continue }
            let ref = GymRef(id: item["id"] ?? "", name: item["name"] ?? "", city: item["city"] ?? "", lat: Double(item["lat"] ?? "") ?? 0, lon: Double(item["lon"] ?? "") ?? 0)
            guard let g = await ensureID(ref) else { return }
            if lastGym?.name == g.name && (lastGym?.id ?? "").isEmpty { lastGym = g }
            let parts = (item["parts"] ?? "").split(separator: ",").map(String.init)
            let safeNick = NickFilter.isValidNickname(Store.nick) ? Store.nick : String(localized: "Lifter")
            guard await GymAPI.checkin(gym: g.id, uid: uid, nick: safeNick, parts: parts) else { return }
            queue = queue.filter { $0 != item }
            sent.insert(item["key"] ?? "")
        }
        if !queue.isEmpty { return }
        reshareToday()   // 新建的健身房拿到 id 了，今天的训练也带上
        // 打完卡刷新一下地球
        if let (w, d) = await GymAPI.world() { world = w; ud.set(d, forKey: "xt.gymWorld") }
    }

    func upload(photo: UIImage, gym: String) async -> Bool {
        guard FeatureFlags.gymGlobe else { return false }
        guard let jpg = photo.gymJPEG() else { return false }
        let ok = await GymAPI.photo(gym: gym, uid: uid, jpg: jpg)
        if ok { myUploads[gym, default: []].append(jpg) }
        return ok
    }
}

extension Store {
    // 打卡用的昵称（没起名就叫“健身人”）
    static var nick: String {
        let n = UserDefaults.standard.string(forKey: "xt.nickname") ?? ""
        return n.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Lifter") : n
    }
}

extension UIImage {
    // 裁成正方形（照片都是圆形显示），缩到 1080px，压成 jpg
    func gymJPEG() -> Data? {
        let s = min(size.width, size.height)
        guard s > 0 else { return nil }
        let crop = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s)
        let side = min(1080, s)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let img = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { _ in
            draw(in: CGRect(x: -crop.minX * side / s, y: -crop.minY * side / s, width: size.width * side / s, height: size.height * side / s))
        }
        return img.jpegData(compressionQuality: 0.78)
    }
}

// MARK: - 圆形健身房头像（没有照片就是渐变 + 哑铃）
struct GymAvatar: View {
    var url: String?
    var seed: String
    var size: CGFloat
    var ring = false
    var local: Data? = nil

    static let palettes: [[Color]] = [
        [Color(hex: 0xff7a00), Color(hex: 0xe03131)], [Color(hex: 0x0a84ff), Color(hex: 0x5e5ce6)],
        [Color(hex: 0x2f9e44), Color(hex: 0x94d82d)], [Color(hex: 0x8134af), Color(hex: 0xdd2a7b)],
        [Color(hex: 0x2b2d42), Color(hex: 0x5c677d)], [Color(hex: 0x12b886), Color(hex: 0x1098ad)],
    ]
    static func palette(_ seed: String) -> [Color] { palettes[abs(seed.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 100003 }) % palettes.count] }

    var body: some View {
        let inner = Group {
            if let local, !local.isEmpty {
                CachedDataImage(data: local, cacheKey: "gymAvatar-\(seed)", maxPointSize: max(size, 44)) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    fallback
                }
            } else if FeatureFlags.gymGlobe, let url, let u = URL(string: GymAPI.img(url)) {
                CachedAsyncImage(url: u, maxPointSize: max(size, 60)) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    fallback
                }
            } else { fallback }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        if ring {
            inner.padding(max(2, size * 0.05))
                .background(Circle().fill(Color(.systemBackground)))
                .padding(max(2, size * 0.05))
                .background(Circle().fill(LinearGradient(colors: [Color(hex: 0xf58529), Color(hex: 0xdd2a7b), Color(hex: 0x8134af)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        } else { inner }
    }
    private var fallback: some View {
        ZStack {
            LinearGradient(colors: Self.palette(seed), startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "dumbbell.fill").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white)
        }
    }
}

// 别人的小头像：昵称第一个字 + 按 id 配色
struct PersonDot: View {
    var nick: String
    var uid: String
    var size: CGFloat = 46
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: GymAvatar.palette(uid), startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(nick.first.map(String.init) ?? "X").font(.system(size: size * 0.4, weight: .heavy)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

func fmtDist(_ m: Double) -> String { m < 1000 ? "\(Int(m / 10) * 10) m" : String(format: "%.1f km", m / 1000) }

// GPS 坐标 → 国内地图坐标（GCJ-02）；国外不变
enum ChinaCoord {
    static func inChina(_ c: CLLocationCoordinate2D) -> Bool { c.longitude > 73.66 && c.longitude < 135.05 && c.latitude > 3.86 && c.latitude < 53.55 }
    static func toMap(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard inChina(c) else { return c }
        let a = 6378245.0, ee = 0.00669342162296594323
        let x = c.longitude - 105, y = c.latitude - 35
        var dLat = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        dLat += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        dLat += (20 * sin(y * .pi) + 40 * sin(y / 3 * .pi)) * 2 / 3
        dLat += (160 * sin(y / 12 * .pi) + 320 * sin(y * .pi / 30)) * 2 / 3
        var dLon = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        dLon += (20 * sin(6 * x * .pi) + 20 * sin(2 * x * .pi)) * 2 / 3
        dLon += (20 * sin(x * .pi) + 40 * sin(x / 3 * .pi)) * 2 / 3
        dLon += (150 * sin(x / 12 * .pi) + 300 * sin(x / 30 * .pi)) * 2 / 3
        let rad = c.latitude / 180 * .pi
        var m = sin(rad); m = 1 - ee * m * m
        let sm = sqrt(m)
        dLat = (dLat * 180) / ((a * (1 - ee)) / (m * sm) * .pi)
        dLon = (dLon * 180) / (a / sm * cos(rad) * .pi)
        return CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLon)
    }
}
