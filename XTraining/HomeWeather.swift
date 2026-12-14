import CoreLocation
import SwiftUI
import WeatherKit

// MARK: - 户外天气结论纯规则（可单测，只针对户外训练；室内力量不受影响）

struct OutdoorVerdict: Equatable, Codable {
    let suitable: Bool
    let title: String
    let subtitle: String
}

struct HourlyWeatherPoint: Identifiable, Equatable, Codable {
    let id: String
    let date: Date
    let tempC: Double
    let apparentTempC: Double
    let precipProb: Double      // 0...1
    let windSpeedMPS: Double
    let uvIndex: Int
    let isStormOrSnow: Bool
    let symbolName: String

    var hourLabel: String {
        let f = DateFormatter()
        f.dateFormat = "HH:00"
        return f.string(from: date)
    }
}

enum OutdoorWeatherRule {
    static func evaluate(
        precipProb: Double,
        isSevereStormOrSnow: Bool,
        apparentTempC: Double,
        windSpeedMPS: Double,
        uvIndex: Int,
        isChinese: Bool = AppLang.isChinese
    ) -> OutdoorVerdict {
        if precipProb >= 0.5 || isSevereStormOrSnow {
            return OutdoorVerdict(
                suitable: false,
                title: isChinese ? "雨 · 室内练" : "Rain · Train Indoors",
                subtitle: isChinese ? "降水概率较高或有恶劣天气，户外有氧建议改在室内" : "High chance of rain or storm; indoor cardio recommended"
            )
        }
        if apparentTempC >= 33 {
            return OutdoorVerdict(
                suitable: false,
                title: isChinese ? "太热 · 早晚练" : "Hot · Morning/Evening",
                subtitle: isChinese ? "体感温度较高，户外运动请避开正午并注意补水" : "High heat index; train early or late and stay hydrated"
            )
        }
        if apparentTempC <= 0 {
            return OutdoorVerdict(
                suitable: false,
                title: isChinese ? "太冷 · 室内练" : "Cold · Train Indoors",
                subtitle: isChinese ? "体感偏冷，户外跑步注意保暖或改在室内" : "Freezing feels-like temperature; warm up indoors"
            )
        }
        if windSpeedMPS >= 10 {
            return OutdoorVerdict(
                suitable: false,
                title: isChinese ? "风大 · 室内练" : "Windy · Train Indoors",
                subtitle: isChinese ? "室外风力较大，户外跑步阻力大建议转室内" : "Strong wind outdoors; indoor session recommended"
            )
        }
        if uvIndex >= 8 {
            return OutdoorVerdict(
                suitable: false,
                title: isChinese ? "紫外线强 · 避开中午" : "High UV · Avoid Midday",
                subtitle: isChinese ? "紫外线很强，户外训练建议防晒或移至早晚" : "Very high UV index; avoid direct midday sun"
            )
        }
        return OutdoorVerdict(
            suitable: true,
            title: isChinese ? "适合户外" : "Great for Outdoors",
            subtitle: isChinese ? "温度和风力舒适，适合户外跑步、骑行或散步" : "Comfortable conditions for outdoor cardio"
        )
    }

    static func isHourSuitable(_ h: HourlyWeatherPoint) -> Bool {
        evaluate(
            precipProb: h.precipProb,
            isSevereStormOrSnow: h.isStormOrSnow,
            apparentTempC: h.apparentTempC,
            windSpeedMPS: h.windSpeedMPS,
            uvIndex: h.uvIndex
        ).suitable
    }

    /// 找出连续 ≥ 2 小时都适合户外的最佳时段（取最长连续段；同样长取最早段）
    static func bestOutdoorWindow(
        from hours: [HourlyWeatherPoint],
        calendar: Calendar = .current
    ) -> (start: Date, end: Date)? {
        guard hours.count >= 2 else { return nil }
        var bestRange: (Int, Int)? = nil
        var curStart: Int? = nil

        for idx in hours.indices {
            if isHourSuitable(hours[idx]) {
                if curStart == nil { curStart = idx }
            } else {
                if let s = curStart {
                    let len = idx - s
                    if len >= 2 {
                        if let b = bestRange {
                            if len > (b.1 - b.0) { bestRange = (s, idx) }
                        } else {
                            bestRange = (s, idx)
                        }
                    }
                    curStart = nil
                }
            }
        }
        if let s = curStart {
            let len = hours.count - s
            if len >= 2 {
                if let b = bestRange {
                    if len > (b.1 - b.0) { bestRange = (s, hours.count) }
                } else {
                    bestRange = (s, hours.count)
                }
            }
        }

        guard let range = bestRange else { return nil }
        let startDate = hours[range.0].date
        let lastDate = hours[range.1 - 1].date
        let endDate = calendar.date(byAdding: .hour, value: 1, to: lastDate) ?? lastDate.addingTimeInterval(3600)
        return (startDate, endDate)
    }

    static func formatWindow(_ window: (start: Date, end: Date)) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:00"
        return "\(f.string(from: window.start)) – \(f.string(from: window.end))"
    }
}

struct HomeWeatherSnapshot: Codable, Equatable {
    let tempC: Double
    let apparentTempC: Double
    let precipProb: Double
    let windSpeedMPS: Double
    let uvIndex: Int
    let isStormOrSnow: Bool
    let symbolName: String
    let hourly: [HourlyWeatherPoint]
    let legalURLString: String?
    let updatedAt: Date

    var verdict: OutdoorVerdict {
        OutdoorWeatherRule.evaluate(
            precipProb: precipProb,
            isSevereStormOrSnow: isStormOrSnow,
            apparentTempC: apparentTempC,
            windSpeedMPS: windSpeedMPS,
            uvIndex: uvIndex
        )
    }

    var legalURL: URL {
        legalURLString.flatMap(URL.init(string:))
            ?? URL(string: "https://weatherkit.apple.com/legal-attribution.html")!
    }
}

// MARK: - WeatherKit + 大致定位缓存管理（每 30 分钟最多请求一次）

@MainActor
final class HomeWeatherStore: NSObject, ObservableObject {
    static let shared = HomeWeatherStore()
    static let enabledKey = "xt.showHomeWeather"
    static let cacheKey = "xt.homeWeatherCache.v1"
    static let throttleSeconds: TimeInterval = 30 * 60

    @Published var snapshot: HomeWeatherSnapshot? = nil
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var isLoading = false
    @Published var lastErrorMessage: String? = nil

    private let defaults: UserDefaults
    private let locationManagerEnabled: Bool
    private let locationManager = CLLocationManager()
    private var locationContinuation: CheckedContinuation<CLLocation?, Never>? = nil
    private var requestedAuthThisSession = false

    init(defaults: UserDefaults = .standard, startLocationManager: Bool = true) {
        self.defaults = defaults
        self.locationManagerEnabled = startLocationManager
        super.init()
        if startLocationManager {
            locationManager.delegate = self
            locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
            authorizationStatus = locationManager.authorizationStatus
        }
        loadCache()
    }

    var isEnabled: Bool {
        defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    var hasLocationPermission: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isLocationDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var shouldShowCapsule: Bool {
        guard FeatureFlags.homeTopWeatherMood else { return false }
        if DemoMode.active { return true }
        return isEnabled && hasLocationPermission && snapshot != nil
    }

    /// 开关打开但尚无天气数据时显示同尺寸「--°」占位胶囊（不整颗消失）
    var shouldShowPlaceholder: Bool {
        guard FeatureFlags.homeTopWeatherMood else { return false }
        if DemoMode.active { return false }
        return isEnabled && !shouldShowCapsule
    }

    func activeSnapshot(for scheme: ColorScheme) -> HomeWeatherSnapshot? {
        if DemoMode.active {
            return Self.demoSnapshot(dark: scheme == .dark)
        }
        return snapshot
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.enabledKey)
        objectWillChange.send()
        if enabled {
            requestPermissionAndRefresh()
        }
    }

    func requestPermissionAndRefresh() {
        guard locationManagerEnabled else { return }
        let currentStatus = locationManager.authorizationStatus
        if authorizationStatus != currentStatus {
            authorizationStatus = currentStatus
        }
        switch authorizationStatus {
        case .notDetermined:
            requestedAuthThisSession = true
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            Task { await refresh(force: true) }
        default:
            break
        }
    }

    func refreshIfNeeded(force: Bool = false) async {
        guard FeatureFlags.homeTopWeatherMood else { return }
        let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if DemoMode.active || isUnitTest { return }
        guard isEnabled else { return }
        let currentStatus = locationManager.authorizationStatus
        if authorizationStatus != currentStatus {
            authorizationStatus = currentStatus
        }
        if authorizationStatus == .notDetermined {
            if !requestedAuthThisSession {
                requestedAuthThisSession = true
                locationManager.requestWhenInUseAuthorization()
            }
            return
        }
        guard hasLocationPermission else { return }
        if !force, let snap = snapshot, Date().timeIntervalSince(snap.updatedAt) < Self.throttleSeconds {
            return
        }
        await refresh(force: force)
    }

    private func refresh(force: Bool) async {
        guard !isLoading else { return }
        if !force, let snap = snapshot, Date().timeIntervalSince(snap.updatedAt) < Self.throttleSeconds {
            return
        }
        isLoading = true
        defer { isLoading = false }

        guard let location = await fetchCoarseLocation() else {
            BugLog.add("weather: location unavailable")
            return
        }
        do {
            let service = WeatherService.shared
            let weather = try await service.weather(for: location)
            let attribution = try? await service.attribution
            let current = weather.currentWeather
            let now = Date()
            let next12 = weather.hourlyForecast.forecast
                .filter { $0.date >= now.addingTimeInterval(-1800) }
                .prefix(12)
                .map { h in
                    HourlyWeatherPoint(
                        id: "\(Int(h.date.timeIntervalSince1970))",
                        date: h.date,
                        tempC: h.temperature.converted(to: .celsius).value,
                        apparentTempC: h.apparentTemperature.converted(to: .celsius).value,
                        precipProb: h.precipitationChance,
                        windSpeedMPS: h.wind.speed.converted(to: .metersPerSecond).value,
                        uvIndex: h.uvIndex.value,
                        isStormOrSnow: Self.isStormOrSnow(h.condition),
                        symbolName: h.symbolName
                    )
                }

            let curPrecip = next12.first?.precipProb ?? 0
            let snap = HomeWeatherSnapshot(
                tempC: current.temperature.converted(to: .celsius).value,
                apparentTempC: current.apparentTemperature.converted(to: .celsius).value,
                precipProb: curPrecip,
                windSpeedMPS: current.wind.speed.converted(to: .metersPerSecond).value,
                uvIndex: current.uvIndex.value,
                isStormOrSnow: Self.isStormOrSnow(current.condition),
                symbolName: current.symbolName,
                hourly: Array(next12),
                legalURLString: attribution?.legalPageURL.absoluteString,
                updatedAt: Date()
            )
            snapshot = snap
            lastErrorMessage = nil
            saveCache(snap)
        } catch {
            lastErrorMessage = error.localizedDescription
            BugLog.add("weather: \(error)")
        }
    }

    private static func isStormOrSnow(_ condition: WeatherCondition) -> Bool {
        switch condition {
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms,
             .snow, .heavySnow, .flurries, .blizzard, .blowingSnow, .sleet, .freezingRain, .hail, .wintryMix, .tropicalStorm, .hurricane:
            return true
        default:
            return false
        }
    }

    private func fetchCoarseLocation() async -> CLLocation? {
        if let cached = locationManager.location, Date().timeIntervalSince(cached.timestamp) < 1800 {
            return cached
        }
        return await withCheckedContinuation { cont in
            self.locationContinuation = cont
            self.locationManager.requestLocation()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                if let pending = self?.locationContinuation {
                    self?.locationContinuation = nil
                    pending.resume(returning: self?.locationManager.location)
                }
            }
        }
    }

    private func loadCache() {
        guard let data = defaults.data(forKey: Self.cacheKey),
              let decoded = try? JSONDecoder().decode(HomeWeatherSnapshot.self, from: data) else { return }
        snapshot = decoded
    }

    private func saveCache(_ snap: HomeWeatherSnapshot) {
        if let data = try? JSONEncoder().encode(snap) {
            defaults.set(data, forKey: Self.cacheKey)
        }
    }

    static func demoSnapshot(dark: Bool) -> HomeWeatherSnapshot {
        let base = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Day.nowDate) ?? Date()
        if dark {
            let hours = (0..<10).map { i -> HourlyWeatherPoint in
                let d = base.addingTimeInterval(Double(i) * 3600)
                let rain = i < 5 ? 0.72 : 0.20
                return HourlyWeatherPoint(
                    id: "demo-d-\(i)",
                    date: d,
                    tempC: Double(9 + min(i, 4)),
                    apparentTempC: Double(8 + min(i, 4)),
                    precipProb: rain,
                    windSpeedMPS: 4.5,
                    uvIndex: 2,
                    isStormOrSnow: false,
                    symbolName: rain >= 0.5 ? "cloud.rain.fill" : "cloud.fill"
                )
            }
            return HomeWeatherSnapshot(
                tempC: 9,
                apparentTempC: 8,
                precipProb: 0.72,
                windSpeedMPS: 4.5,
                uvIndex: 2,
                isStormOrSnow: false,
                symbolName: "cloud.rain.fill",
                hourly: hours,
                legalURLString: "https://weatherkit.apple.com/legal-attribution.html",
                updatedAt: Date()
            )
        } else {
            let hours = (0..<10).map { i -> HourlyWeatherPoint in
                let d = base.addingTimeInterval(Double(i) * 3600)
                return HourlyWeatherPoint(
                    id: "demo-l-\(i)",
                    date: d,
                    tempC: Double(16 + min(i, 4)),
                    apparentTempC: Double(17 + min(i, 4)),
                    precipProb: 0.08,
                    windSpeedMPS: 2.8,
                    uvIndex: i == 3 ? 6 : 4,
                    isStormOrSnow: false,
                    symbolName: i < 7 ? "sun.max.fill" : "cloud.sun.fill"
                )
            }
            return HomeWeatherSnapshot(
                tempC: 18,
                apparentTempC: 18,
                precipProb: 0.08,
                windSpeedMPS: 2.8,
                uvIndex: 4,
                isStormOrSnow: false,
                symbolName: "sun.max.fill",
                hourly: hours,
                legalURLString: "https://weatherkit.apple.com/legal-attribution.html",
                updatedAt: Date()
            )
        }
    }
}

extension HomeWeatherStore: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if self.authorizationStatus != status {
                self.authorizationStatus = status
            }
            let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            if !isUnitTest && self.hasLocationPermission && self.isEnabled {
                await self.refresh(force: true)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in
            if let cont = self.locationContinuation {
                self.locationContinuation = nil
                cont.resume(returning: loc)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            BugLog.add("weather location: \(error)")
            if let cont = self.locationContinuation {
                self.locationContinuation = nil
                cont.resume(returning: nil)
            }
        }
    }
}

// MARK: - 首页右上角天气胶囊（40pt 高，图标 + 温度 + 右上角绿/黄状态圆点）

struct HomeWeatherCapsule: View {
    @Environment(\.colorScheme) private var scheme
    let snapshot: HomeWeatherSnapshot
    let action: () -> Void

    var body: some View {
        let verdict = snapshot.verdict
        let tempInt = Int(snapshot.tempC.rounded())

        Button {
            Haptic.tap()
            action()
        } label: {
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 5) {
                    Image(systemName: snapshot.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 15, weight: .semibold))
                    Text("\(tempInt)°")
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .glassSurface(in: Capsule(), interactive: true)

                Circle()
                    .fill(verdict.suitable ? Color(hex: 0x30D158) : Color(hex: 0xFFD60A))
                    .frame(width: 7, height: 7)
                    .overlay(
                        Circle()
                            .strokeBorder(scheme == .dark ? Color.black : Color.white, lineWidth: 1.2)
                    )
                    .offset(x: -5, y: 5)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeWeatherCapsule")
        .accessibilityLabel("\(tempInt)° \(verdict.title)")
    }
}

/// 无定位权限 / 正在加载 / 拉取失败时的同尺寸「--°」兜底占位胶囊
struct HomeWeatherPlaceholderCapsule: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "cloud.sun")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Text("--°")
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .glassSurface(in: Capsule(), interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeWeatherPlaceholderCapsule")
        .accessibilityLabel(AppLang.isChinese ? "天气暂未获取，点击重试或去设置" : "Weather unavailable, tap to retry or open Settings")
    }
}

// MARK: - 天气半屏详情（结论 + 逐小时温度/降水 + 最佳户外时段 + Apple Weather 法律归属）

struct WeatherDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let snapshot: HomeWeatherSnapshot

    var body: some View {
        let verdict = snapshot.verdict
        let bestWindow = OutdoorWeatherRule.bestOutdoorWindow(from: snapshot.hourly)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 户外结论卡
                    GlassCard(cornerRadius: 24, padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: snapshot.symbolName)
                                    .symbolRenderingMode(.multicolor)
                                    .font(.system(size: 32, weight: .semibold))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(verdict.suitable ? Color(hex: 0x30D158) : Color(hex: 0xFFD60A))
                                            .frame(width: 8, height: 8)
                                        Text(verdict.title)
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundStyle(.primary)
                                    }
                                    Text(
                                        AppLang.isChinese
                                            ? "当前 \(Int(snapshot.tempC.rounded()))° · 体感 \(Int(snapshot.apparentTempC.rounded()))° · 降水 \(Int((snapshot.precipProb * 100).rounded()))%"
                                            : "Now \(Int(snapshot.tempC.rounded()))° · Feels \(Int(snapshot.apparentTempC.rounded()))° · Rain \(Int((snapshot.precipProb * 100).rounded()))%"
                                    )
                                    .font(.system(size: 13))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                }
                            }
                            Text(verdict.subtitle)
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 最适合户外的时段
                    GlassCard(cornerRadius: 20, padding: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AppLang.isChinese ? "最适合户外的时段" : "Best Window for Outdoors")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                if let bestWindow {
                                    Text(OutdoorWeatherRule.formatWindow(bestWindow))
                                        .font(.system(size: 20, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(Color(hex: 0x30D158))
                                } else {
                                    Text(AppLang.isChinese ? "今日建议选择室内训练" : "Indoor training recommended today")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.primary)
                                }
                            }
                            Spacer()
                            Image(systemName: bestWindow != nil ? "figure.run" : "dumbbell.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(bestWindow != nil ? Color(hex: 0x30D158) : .secondary)
                        }
                    }

                    // 今日逐小时温度 / 降水
                    if !snapshot.hourly.isEmpty {
                        GlassCard(cornerRadius: 20, padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(AppLang.isChinese ? "今日逐小时预报" : "Hourly Forecast")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(snapshot.hourly) { h in
                                            let ok = OutdoorWeatherRule.isHourSuitable(h)
                                            VStack(spacing: 6) {
                                                Text(h.hourLabel)
                                                    .font(.system(size: 12, weight: .medium))
                                                    .monospacedDigit()
                                                    .foregroundStyle(.secondary)
                                                Image(systemName: h.symbolName)
                                                    .symbolRenderingMode(.multicolor)
                                                    .font(.system(size: 18))
                                                Text("\(Int(h.tempC.rounded()))°")
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .monospacedDigit()
                                                Text("\(Int((h.precipProb * 100).rounded()))%")
                                                    .font(.system(size: 12))
                                                    .monospacedDigit()
                                                    .foregroundStyle(h.precipProb >= 0.5 ? Color.blue : .secondary)
                                                Circle()
                                                    .fill(ok ? Color(hex: 0x30D158) : Color(hex: 0xFFD60A))
                                                    .frame(width: 6, height: 6)
                                            }
                                            .frame(width: 48)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // WeatherKit 合规必需：Apple Weather 标志与法律归属链接
                    HStack(spacing: 8) {
                        Text(verbatim: " Weather")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Link(AppLang.isChinese ? "数据来源与法律声明" : "Legal Attribution", destination: snapshot.legalURL)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 4)
                }
                .padding(16)
            }
            .background(PageBackground(showGlow: false))
            .navigationTitle(AppLang.isChinese ? "户外天气" : "Outdoor Weather")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }
}
