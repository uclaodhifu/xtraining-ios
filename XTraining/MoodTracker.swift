import HealthKit
import SwiftUI

// MARK: - 今日心情（5 档，iOS 18+ 写入 Apple Health HKStateOfMind，iOS 17 本地持久化）

enum MoodLevel: Int, CaseIterable, Codable, Identifiable {
    case veryBad = 1
    case bad = 2
    case neutral = 3
    case good = 4
    case great = 5

    var id: Int { rawValue }

    /// 对应 Apple Health HKStateOfMind valence (-1.0 ... +1.0)
    var valence: Double {
        switch self {
        case .veryBad: return -1.0
        case .bad: return -0.5
        case .neutral: return 0.0
        case .good: return 0.5
        case .great: return 1.0
        }
    }

    static func from(valence: Double) -> MoodLevel {
        if valence <= -0.75 { return .veryBad }
        if valence <= -0.25 { return .bad }
        if valence < 0.25 { return .neutral }
        if valence < 0.75 { return .good }
        return .great
    }

    var label: String {
        switch self {
        case .veryBad: return AppLang.isChinese ? "很差" : "Very Low"
        case .bad: return AppLang.isChinese ? "不太好" : "Low"
        case .neutral: return AppLang.isChinese ? "一般" : "Okay"
        case .good: return AppLang.isChinese ? "不错" : "Good"
        case .great: return AppLang.isChinese ? "很好" : "Great"
        }
    }

    var color: Color {
        switch self {
        case .veryBad: return Color(hex: 0xFF3B30)
        case .bad: return Color(hex: 0xFF9500)
        case .neutral: return Color(hex: 0x8E8E93)
        case .good: return Color(hex: 0x64D26D)
        case .great: return Color(hex: 0x30D158)
        }
    }
}

struct MoodEntry: Codable, Equatable {
    let day: String
    var level: MoodLevel
    var tags: [String]
    var updatedAt: Date
    var fromHealthKit: Bool = false
}

enum MoodTag: String, CaseIterable, Identifiable {
    case tired, stressed, sleptWell, excited, focused, sore, calm, energetic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tired: return AppLang.isChinese ? "累" : "Tired"
        case .stressed: return AppLang.isChinese ? "压力大" : "Stressed"
        case .sleptWell: return AppLang.isChinese ? "睡得好" : "Slept Well"
        case .excited: return AppLang.isChinese ? "兴奋" : "Excited"
        case .focused: return AppLang.isChinese ? "专注" : "Focused"
        case .sore: return AppLang.isChinese ? "酸痛" : "Sore"
        case .calm: return AppLang.isChinese ? "平静" : "Calm"
        case .energetic: return AppLang.isChinese ? "精力足" : "Energized"
        }
    }
}

// MARK: - 身体状态参考（仅根据昨晚睡眠、HRV、静息心率对比近 30 天均值，只做参考不改用户选的心情）

enum BodyRecoveryStatus: Equatable {
    case good
    case normal
    case tired
    case unknown

    var title: String {
        switch self {
        case .good: return AppLang.isChinese ? "恢复好" : "Well Recovered"
        case .normal: return AppLang.isChinese ? "一般" : "Moderate"
        case .tired: return AppLang.isChinese ? "偏累" : "Fatigued"
        case .unknown: return AppLang.isChinese ? "暂无参考" : "No Data"
        }
    }

    var color: Color {
        switch self {
        case .good: return Color(hex: 0x30D158)
        case .normal: return Color(hex: 0xFFD60A)
        case .tired: return Color(hex: 0xFF9F0A)
        case .unknown: return .secondary
        }
    }

    static func evaluate(
        sleepMinutes: Double?,
        avgSleepMinutes: Double?,
        hrvMS: Double?,
        avgHRVMS: Double?,
        rhrBPM: Double?,
        avgRHRBPM: Double?
    ) -> BodyRecoveryStatus {
        var score = 0
        var count = 0

        if let s = sleepMinutes, let avg = avgSleepMinutes, avg > 0 {
            count += 1
            let diff = s - avg
            if diff >= 20 { score += 1 }
            else if diff <= -35 { score -= 1 }
        }
        if let h = hrvMS, let avg = avgHRVMS, avg > 0 {
            count += 1
            let ratio = h / avg
            if ratio >= 1.06 { score += 1 }
            else if ratio <= 0.90 { score -= 1 }
        }
        if let r = rhrBPM, let avg = avgRHRBPM, avg > 0 {
            count += 1
            let diff = r - avg
            if diff <= -2.0 { score += 1 }
            else if diff >= 3.0 { score -= 1 }
        }

        guard count > 0 else { return .unknown }
        if score >= 1 { return .good }
        if score <= -1 { return .tired }
        return .normal
    }
}

@MainActor
final class MoodStore: ObservableObject {
    static let shared = MoodStore()
    static let storageKey = "xt.moodByDay.v1"

    @Published private(set) var entriesByDay: [String: MoodEntry] = [:]
    @Published var recoveryStatus: BodyRecoveryStatus = .unknown
    @Published var recoveryDetail: String = ""

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadLocal()
    }

    func entry(on day: String) -> MoodEntry? {
        entriesByDay[day]
    }

    func todayEntry(for scheme: ColorScheme? = nil) -> MoodEntry? {
        if DemoMode.active {
            // 效果图约定：白天已记心情（很好），夜间未记心情（灰色虚线圆）
            if scheme == .dark { return nil }
            return MoodEntry(day: Day.today, level: .great, tags: [MoodTag.sleptWell.rawValue], updatedAt: Date())
        }
        return entriesByDay[Day.today]
    }

    func record(level: MoodLevel, tags: [String] = [], on day: String = Day.today, syncHealth: Bool = true) {
        let entry = MoodEntry(day: day, level: level, tags: tags, updatedAt: Date(), fromHealthKit: false)
        entriesByDay[day] = entry
        saveLocal()
        if syncHealth, day == Day.today, !DemoMode.active {
            Task {
                await Health.shared.saveDailyMood(valence: level.valence, date: Date())
            }
        }
    }

    /// 上次从 Apple 健康刷新心情/恢复状态的时间；10 分钟内切回首页不重复读，避免无谓重绘
    private var lastHealthRefreshAt: Date?
    static let healthRefreshThrottleSeconds: TimeInterval = 600

    func refreshTodayFromHealthIfNeeded(force: Bool = false) async {
        if !force, !DemoMode.active, let last = lastHealthRefreshAt,
           Date().timeIntervalSince(last) < Self.healthRefreshThrottleSeconds {
            return
        }
        lastHealthRefreshAt = Date()
        guard !DemoMode.active else {
            recoveryStatus = .good
            recoveryDetail = AppLang.isChinese ? "昨晚睡眠 7h33m · HRV 正常 · 静息心率平稳" : "Sleep 7h33m · Normal HRV · Steady RHR"
            return
        }
        if let hkValence = await Health.shared.fetchTodayDailyMoodValence() {
            let level = MoodLevel.from(valence: hkValence)
            if entriesByDay[Day.today] == nil {
                entriesByDay[Day.today] = MoodEntry(
                    day: Day.today,
                    level: level,
                    tags: [],
                    updatedAt: Date(),
                    fromHealthKit: true
                )
                saveLocal()
            }
        }
        await refreshRecoveryReference()
    }

    func refreshRecoveryReference() async {
        guard Health.shared.connected else {
            recoveryStatus = .unknown
            recoveryDetail = ""
            return
        }
        let metrics = await Health.shared.fetchRecoveryBaseline()
        let nextStatus = BodyRecoveryStatus.evaluate(
            sleepMinutes: metrics.lastSleepMin,
            avgSleepMinutes: metrics.avg30SleepMin,
            hrvMS: metrics.latestHRV,
            avgHRVMS: metrics.avg30HRV,
            rhrBPM: metrics.latestRHR,
            avgRHRBPM: metrics.avg30RHR
        )
        var parts: [String] = []
        if let s = metrics.lastSleepMin, s > 0 {
            let h = Int(s) / 60, m = Int(s) % 60
            parts.append(AppLang.isChinese ? "睡眠 \(h)h\(m)m" : "Sleep \(h)h\(m)m")
        }
        if let hrv = metrics.latestHRV, hrv > 0 {
            parts.append("HRV \(Int(hrv.rounded()))ms")
        }
        if let rhr = metrics.latestRHR, rhr > 0 {
            parts.append(AppLang.isChinese ? "静息 \(Int(rhr.rounded()))" : "RHR \(Int(rhr.rounded()))")
        }
        let nextDetail = parts.joined(separator: " · ")
        // 值没变就不写 @Published，避免首页整页重绘
        if recoveryStatus != nextStatus { recoveryStatus = nextStatus }
        if recoveryDetail != nextDetail { recoveryDetail = nextDetail }
    }

    func clearForTesting() {
        entriesByDay = [:]
        defaults.removeObject(forKey: Self.storageKey)
    }

    private func loadLocal() {
        guard let data = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([String: MoodEntry].self, from: data) else { return }
        entriesByDay = decoded
    }

    private func saveLocal() {
        if let data = try? JSONEncoder().encode(entriesByDay) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 简洁表情脸图标（无 emoji，精准呈现 5 档与未记录平嘴脸）

struct MoodFaceIcon: View {
    let level: MoodLevel?
    var color: Color
    var size: CGFloat = 20

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let stroke = max(1.6, w * 0.09)
            let circleRect = CGRect(x: stroke, y: stroke, width: w - stroke * 2, height: h - stroke * 2)
            ctx.stroke(Path(ellipseIn: circleRect), with: .color(color), lineWidth: stroke)

            let eyeR = max(1.1, w * 0.065)
            let leftEye = CGRect(x: w * 0.34 - eyeR, y: h * 0.38 - eyeR, width: eyeR * 2, height: eyeR * 2)
            let rightEye = CGRect(x: w * 0.66 - eyeR, y: h * 0.38 - eyeR, width: eyeR * 2, height: eyeR * 2)
            ctx.fill(Path(ellipseIn: leftEye), with: .color(color))
            ctx.fill(Path(ellipseIn: rightEye), with: .color(color))

            var mouth = Path()
            let my = h * 0.63
            switch level {
            case .great:
                mouth.move(to: CGPoint(x: w * 0.30, y: my - h * 0.03))
                mouth.addQuadCurve(to: CGPoint(x: w * 0.70, y: my - h * 0.03), control: CGPoint(x: w * 0.50, y: my + h * 0.19))
            case .good:
                mouth.move(to: CGPoint(x: w * 0.33, y: my))
                mouth.addQuadCurve(to: CGPoint(x: w * 0.67, y: my), control: CGPoint(x: w * 0.50, y: my + h * 0.13))
            case .neutral, .none:
                mouth.move(to: CGPoint(x: w * 0.34, y: my + h * 0.02))
                mouth.addLine(to: CGPoint(x: w * 0.66, y: my + h * 0.02))
            case .bad:
                mouth.move(to: CGPoint(x: w * 0.34, y: my + h * 0.06))
                mouth.addQuadCurve(to: CGPoint(x: w * 0.66, y: my + h * 0.06), control: CGPoint(x: w * 0.50, y: my - h * 0.06))
            case .veryBad:
                mouth.move(to: CGPoint(x: w * 0.31, y: my + h * 0.10))
                mouth.addQuadCurve(to: CGPoint(x: w * 0.69, y: my + h * 0.10), control: CGPoint(x: w * 0.50, y: my - h * 0.10))
            }
            ctx.stroke(mouth, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 首页右上角今日心情圆形按钮（40×40）

struct HomeMoodButton: View {
    @Environment(\.colorScheme) private var scheme
    let entry: MoodEntry?
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            ZStack {
                if let entry {
                    Circle()
                        .fill(entry.level.color.opacity(scheme == .dark ? 0.22 : 0.14))
                        .overlay(
                            Circle()
                                .strokeBorder(entry.level.color.opacity(0.65), lineWidth: 1.5)
                        )
                    MoodFaceIcon(level: entry.level, color: entry.level.color, size: 20)
                } else {
                    Circle()
                        .fill(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.03))
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    Color.secondary.opacity(0.55),
                                    style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])
                                )
                        )
                    MoodFaceIcon(level: nil, color: .secondary, size: 20)
                }
            }
            .frame(width: 40, height: 40)
            .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeMoodButton")
        .accessibilityLabel(entry?.level.label ?? (AppLang.isChinese ? "记录今日心情" : "Log Today's Mood"))
    }
}

// MARK: - 心情半屏选择器

struct MoodPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var moodStore = MoodStore.shared
    @State private var selectedLevel: MoodLevel?
    @State private var selectedTags: Set<String>

    init() {
        let cur = MoodStore.shared.entry(on: Day.today)
        _selectedLevel = State(initialValue: cur?.level)
        _selectedTags = State(initialValue: Set(cur?.tags ?? []))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(AppLang.isChinese ? "今天感觉怎么样？" : "How do you feel today?")
                        .font(.system(size: 20, weight: .bold))

                    HStack(spacing: 8) {
                        ForEach(MoodLevel.allCases) { level in
                            let isSelected = selectedLevel == level
                            Button {
                                Haptic.tap()
                                selectedLevel = level
                                moodStore.record(level: level, tags: Array(selectedTags))
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(level.color.opacity(isSelected ? 0.22 : 0.10))
                                            .frame(width: 48, height: 48)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(isSelected ? level.color : .clear, lineWidth: 2)
                                            )
                                        MoodFaceIcon(level: level, color: level.color, size: 26)
                                    }
                                    Text(level.label)
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? level.color : .secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(AppLang.isChinese ? "顺手选个标签（可选）" : "Tags (Optional)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(MoodTag.allCases) { tag in
                            let active = selectedTags.contains(tag.rawValue)
                            Button {
                                Haptic.tap()
                                if active { selectedTags.remove(tag.rawValue) }
                                else { selectedTags.insert(tag.rawValue) }
                                if let lvl = selectedLevel {
                                    moodStore.record(level: lvl, tags: Array(selectedTags))
                                }
                            } label: {
                                Text(tag.title)
                                    .font(.system(size: 14, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule()
                                            .fill(active ? Theme.accent : Color(.tertiarySystemFill))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 身体状态参考行（仅作参考，不改用户选的心情）
                GlassCard(cornerRadius: 18, padding: 14) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(moodStore.recoveryStatus.color)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(AppLang.isChinese ? "身体状态参考" : "Body Recovery Ref")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(moodStore.recoveryStatus.title)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(moodStore.recoveryStatus.color)
                            }
                            Text(
                                moodStore.recoveryDetail.isEmpty
                                    ? (AppLang.isChinese ? "连接苹果健康后结合睡眠、HRV 和静息心率提供参考" : "Uses sleep, HRV, and RHR vs 30d average for reference")
                                    : moodStore.recoveryDetail
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                        Spacer()
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .background(PageBackground(showGlow: false))
            .navigationTitle(AppLang.isChinese ? "今日心情" : "Today's Mood")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "完成" : "Done") { dismiss() }
                }
            }
            .task {
                await moodStore.refreshTodayFromHealthIfNeeded(force: true)
            }
        }
    }
}
