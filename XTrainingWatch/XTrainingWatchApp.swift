import HealthKit
import SwiftUI
import WatchKit

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        Task { @MainActor in
            let mgr = WatchWorkoutManager.shared
            #if DEBUG
            // 商店截图用的示例数据，正式包里没有这段
            if ProcessInfo.processInfo.environment["XT_WATCH_SHOT"] == "live" { mgr.showDemo() }
            #else
            _ = mgr
            #endif
        }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            WatchWorkoutManager.shared.start(configuration: workoutConfiguration)
        }
    }
}

@main
struct XTrainingWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            WatchCardioRootView()
        }
    }
}

private struct WatchCardioRootView: View {
    @ObservedObject private var mgr = WatchWorkoutManager.shared

    private var isZh: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
    }

    var body: some View {
        if mgr.isRunning {
            WatchLiveMetricsView(mgr: mgr, isZh: isZh)
        } else {
            WatchIdlePickerView(mgr: mgr, isZh: isZh)
        }
    }
}

private struct WatchLiveMetricsView: View {
    @ObservedObject var mgr: WatchWorkoutManager
    let isZh: Bool

    private var activeZone: CardioHRZone? {
        mgr.heartRateBPM.map { CardioHRZone.zone(forBPM: $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(mgr.sport.title(isChinese: isZh))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                        .lineLimit(1)
                    Spacer()
                }

                // 黄色大号计时（对应 watch-cardio.png 中间手表效果）
                Text(CardioMetricsFormatter.elapsedWatch(mgr.elapsedSeconds))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                // 心率
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(mgr.heartRateBPM.map(String.init) ?? "--")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 0.96, green: 0.25, blue: 0.37))
                    Text("BPM")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 0.96, green: 0.25, blue: 0.37))
                }

                // 距离 + 卡路里
                HStack(spacing: 4) {
                    Text(String(format: "%.2f", mgr.distanceMeters / 1000.0))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(isZh ? "公里" : "km")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                }

                HStack(spacing: 4) {
                    Text("\(Int(mgr.activeEnergyKcal.rounded()))")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(isZh ? "千卡" : "kcal")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                }

                // 心率 5 区间色条
                HStack(spacing: 3) {
                    ForEach(CardioHRZone.allCases, id: \.rawValue) { z in
                        let isCur = activeZone == z
                        Capsule()
                            .fill(watchZoneColor(z).opacity(isCur ? 1.0 : 0.32))
                            .frame(height: isCur ? 6 : 4)
                    }
                }
                .padding(.top, 4)

                // 暂停 / 结束按钮
                HStack(spacing: 8) {
                    Button {
                        mgr.togglePause()
                    } label: {
                        Image(systemName: mgr.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.yellow)

                    Button(role: .destructive) {
                        mgr.end()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.red)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 6)
        }
        .background(Color.black)
    }

    private func watchZoneColor(_ z: CardioHRZone) -> Color {
        switch z {
        case .zone1: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .zone2: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .zone3: return Color(red: 1.0, green: 0.84, blue: 0.04)
        case .zone4: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .zone5: return Color(red: 1.0, green: 0.23, blue: 0.19)
        }
    }
}

private struct WatchIdlePickerView: View {
    @ObservedObject var mgr: WatchWorkoutManager
    let isZh: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(isZh ? "X Training 有氧" : "X Training Cardio")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.bottom, 2)

                ForEach(CardioSportKind.allCases) { sport in
                    Button {
                        mgr.start(sport: sport)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: sport.symbolName)
                                .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                            Text(sport.title(isChinese: isZh))
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
