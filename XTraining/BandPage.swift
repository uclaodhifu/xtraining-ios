import HealthKit
import SwiftUI

// 手环和手表：说清楚现在读到了什么、从哪来，没读到怎么打开。
// 小米手环走「小米运动健康」写进 Apple 健康；训练时的实时心率走蓝牙心率广播。

/// 静息心率：Apple 手表会直接写；小米这类手环通常只写普通心率，就从每天最低的那一段估出来
struct RestingEstimate: Equatable {
    var latest: Double
    var baseline: Double
    var estimated: Bool

    /// 一天至少 10 个读数、分布在 4 个不同的小时才估，免得只有训练心率时算出个很高的「静息」
    static func daily(_ samples: [(date: Date, bpm: Double)], calendar: Calendar = .current) -> [(day: String, bpm: Double)] {
        Dictionary(grouping: samples.filter { $0.bpm >= 30 && $0.bpm <= 220 }) { Day.str($0.date) }
            .compactMap { day, list -> (day: String, bpm: Double)? in
                guard list.count >= 10, Set(list.map { calendar.component(.hour, from: $0.date) }).count >= 4 else { return nil }
                let low = list.map(\.bpm).sorted().prefix(max(3, list.count / 10))
                return (day, low.reduce(0, +) / Double(low.count))
            }
            .sorted { $0.day < $1.day }
    }

    /// 最近一天要是今天或昨天，再早的不能代表现在的状态
    static func make(_ days: [(day: String, bpm: Double)], today: String, estimated: Bool) -> RestingEstimate? {
        guard let last = days.last, (0...1).contains(Day.between(last.day, today)) else { return nil }
        return RestingEstimate(latest: last.bpm, baseline: days.reduce(0) { $0 + $1.bpm } / Double(days.count), estimated: estimated)
    }
}

struct HealthSourceStatus: Equatable {
    var source: String
    var at: Date
}

extension Health {
    func restingForReadiness() async -> RestingEstimate? {
        guard connected, available else { return nil }
        let today = Day.today
        let direct = await resting(days: 30).map { (day: $0.0, bpm: $0.1) }
        if let hit = RestingEstimate.make(direct, today: today, estimated: false) { return hit }
        // 手环一天能写上千条，只看 14 天，整段放后台算
        let store = hk
        return await Task.detached(priority: .userInitiated) {
            let start = Calendar.current.startOfDay(for: Date().addingTimeInterval(-14 * 86400))
            let q = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            let unit = HKUnit.count().unitDivided(by: .minute())
            let samples = ((try? await q.result(for: store)) ?? []).map { (date: $0.startDate, bpm: $0.quantity.doubleValue(for: unit)) }
            return RestingEstimate.make(RestingEstimate.daily(samples), today: today, estimated: true)
        }.value
    }

    /// 最近 7 天最新一条的来源和时间
    func latestSource(_ type: HKSampleType) async -> HealthSourceStatus? {
        guard connected, available else { return nil }
        let q = HKSampleQueryDescriptor(
            predicates: [.sample(type: type, predicate: HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-7 * 86400), end: nil))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1
        )
        guard let s = try? await q.result(for: hk).first else { return nil }
        return HealthSourceStatus(source: s.sourceRevision.source.name, at: s.endDate)
    }
}

struct BandPage: View {
    @ObservedObject private var health = Health.shared
    @ObservedObject private var live = HeartLive.shared
    @Environment(\.scenePhase) private var phase
    @State private var heart: HealthSourceStatus? = nil
    @State private var sleep: HealthSourceStatus? = nil
    @State private var steps: HealthSourceStatus? = nil
    @State private var loaded = false

    var body: some View {
        let zh = AppLang.isChinese
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(title: zh ? "现在读到的" : "What we can read")
                        row(zh ? "心率" : "Heart rate", heart)
                        GlassDivider()
                        row(zh ? "睡眠" : "Sleep", sleep)
                        GlassDivider()
                        row(zh ? "步数" : "Steps", steps)
                    }
                }
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        CardTitle(title: zh ? "小米手环" : "Xiaomi band")
                        step(1, zh ? "打开「小米运动健康」，点「我的」，进「第三方数据」" : "Open Mi Fitness, tap Profile, then Third-party data")
                        step(2, zh ? "打开「健康」，把心率、睡眠、步数都勾上" : "Turn on Health and select heart rate, sleep and steps")
                        step(3, zh ? "在小米运动健康里下拉同步一次，再回到这里" : "Pull down in Mi Fitness to sync, then come back here")
                        Text(verbatim: zh ? "手环没给静息心率时，状态分用每天最低的那段心率估算。" : "Without a resting heart rate, your score uses each day's lowest readings.")
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GlassCard(cornerRadius: 28, padding: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(get: { live.bleOn }, set: { live.setBLE($0) })) {
                            Text(verbatim: zh ? "训练时读手环实时心率" : "Live band heart rate while training")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .accessibilityIdentifier("bandBLEToggle")
                        Text(verbatim: live.bleOn ? live.bleStatus : (zh ? "先在手环上打开「心率广播」，再打开这个开关。" : "Turn on heart rate broadcast on the band first."))
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                if !health.connected {
                    Button { Haptic.tap(); Task { _ = await health.connect(); await load() } } label: {
                        PrimaryPillLabel(title: zh ? "连接 Apple 健康" : "Connect Apple Health")
                    }
                    .buttonStyle(PressScale())
                }
            }
            .padding(16)
        }
        .background(PageBackground())
        .navigationTitle(Text(verbatim: zh ? "手环和手表" : "Bands & Watches"))
        .navigationBarTitleDisplayMode(.inline)
        .toggleStyle(GreenSwitch())
        .task(id: phase) { if phase == .active { await load() } }
    }

    private func load() async {
        if DemoMode.active {
            let band = AppLang.isChinese ? "小米运动健康" : "Mi Fitness"
            heart = HealthSourceStatus(source: band, at: Date().addingTimeInterval(-600))
            sleep = HealthSourceStatus(source: band, at: Date().addingTimeInterval(-7200))
            steps = HealthSourceStatus(source: "iPhone", at: Date().addingTimeInterval(-300))
            loaded = true
            return
        }
        heart = await health.latestSource(HKQuantityType(.heartRate))
        sleep = await health.latestSource(HKCategoryType(.sleepAnalysis))
        steps = await health.latestSource(HKQuantityType(.stepCount))
        loaded = true
    }

    private func row(_ title: String, _ s: HealthSourceStatus?) -> some View {
        HStack {
            Text(verbatim: title).font(.system(size: 17))
            Spacer(minLength: 12)
            if let s {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: s.source).font(.system(size: 15, weight: .medium)).lineLimit(1)
                    Text(s.at, format: .relative(presentation: .named)).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            } else {
                Text(verbatim: loaded ? (AppLang.isChinese ? "没读到" : "Nothing yet") : "…")
                    .font(.system(size: 15)).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(n)").font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(.secondary).frame(width: 16)
            Text(verbatim: text).font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
