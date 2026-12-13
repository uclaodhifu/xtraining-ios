import SwiftUI

// MARK: - 心率五区间条（复用在手机实时页）

struct CardioHRZoneBar: View {
    let activeZone: CardioHRZone?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(CardioHRZone.allCases, id: \.rawValue) { z in
                let isCurrent = activeZone == z
                Capsule()
                    .fill(Color(hex: z.colorHex).opacity(isCurrent ? 1.0 : 0.32))
                    .frame(height: isCurrent ? 7 : 5)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: activeZone)
    }
}

// MARK: - 有氧启动半屏面板（对应 watch-cardio.png 左侧）

struct CardioSetupSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var controller = CardioController.shared

    @State private var selectedSport: CardioSportKind = .outdoorRun
    @State private var selectedMode: CardioDeviceMode = .appleWatch
    @State private var goalMinutes: Int = 30
    @State private var launching = false

    let onStarted: () -> Void
    var onManualLog: (() -> Void)? = nil

    private let goalOptions = [15, 20, 30, 45, 60, 90]
    private var isZh: Bool { AppLang.isChinese }
    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 顶部：标题 + Apple Watch 连接状态胶囊
            HStack(alignment: .center) {
                Text(isZh ? "有氧" : "Cardio")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.primary)
                Spacer()
                watchStatusPill
            }
            .padding(.top, 8)

            // 2×2 运动类型网格
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(CardioSportKind.allCases) { item in
                    sportTile(item)
                }
            }

            // 三段设备选择：Apple Watch / 小米手环 / 只用手机
            HStack(spacing: 8) {
                ForEach(CardioDeviceMode.allCases) { mode in
                    deviceSegment(mode)
                }
            }

            if selectedMode == .xiaomiBand {
                Text(isZh
                     ? "提示：在小米手环开启「心率广播」，App 通过蓝牙实时读取心率，结束后自动合并去重苹果健康记录。"
                     : "Tip: Turn on HR Broadcast on your Mi Band. Live HR connects via Bluetooth and deduplicates Apple Health records.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 目标时长选择行
            Menu {
                ForEach(goalOptions, id: \.self) { m in
                    Button {
                        Haptic.tap(.light)
                        goalMinutes = m
                    } label: {
                        if goalMinutes == m {
                            Label(isZh ? "\(m) 分钟" : "\(m) min", systemImage: "checkmark")
                        } else {
                            Text(isZh ? "\(m) 分钟" : "\(m) min")
                        }
                    }
                }
            } label: {
                HStack {
                    Text(isZh ? "目标" : "Goal")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 4) {
                        Text(isZh ? "\(goalMinutes) 分钟" : "\(goalMinutes) min")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(dark ? Theme.darkCardBase : Color(hex: 0xF4F5F7))
                )
            }

            // 绿色主操作按钮
            Button {
                guard !launching else { return }
                launching = true
                Haptic.tap(.medium)
                Task {
                    await controller.startSession(sport: selectedSport, deviceMode: selectedMode, goalMinutes: goalMinutes)
                    launching = false
                    dismiss()
                    onStarted()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .black))
                    Text(selectedMode.startButtonTitle(isChinese: isZh))
                        .font(.system(size: 17, weight: .bold))
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Capsule().fill(Color(hex: 0x28CD41)))
            }
            .buttonStyle(PressScale())
            .disabled(launching)

            // 底部说明 + 手动记录入口
            VStack(spacing: 6) {
                Text(footerHint)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let onManualLog {
                    Button {
                        Haptic.tap(.light)
                        dismiss()
                        onManualLog()
                    } label: {
                        Text(isZh ? "改用手动记录有氧时长" : "Log cardio manually instead")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(dark ? Color(hex: 0x111114) : Color(.systemBackground))
        .onAppear {
            if !controller.isWatchConnected && !DemoMode.active {
                // 未连接手表时仍允许用户点选 Apple Watch 查看提示，但默认保持可切换
                selectedMode = .appleWatch
            }
        }
    }

    private var watchStatusPill: some View {
        let connected = controller.isWatchConnected
        return HStack(spacing: 5) {
            Image(systemName: "applewatch")
                .font(.system(size: 12, weight: .semibold))
            Text(connected
                 ? (isZh ? "Apple Watch 已连接" : "Watch Connected")
                 : (isZh ? "Apple Watch 未连接" : "Watch Not Paired"))
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(connected ? Color(hex: 0x22A846) : .secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(connected ? Color(hex: 0x30D158).opacity(dark ? 0.18 : 0.12) : (dark ? Color.white.opacity(0.08) : Color(hex: 0xF0F1F3)))
        )
    }

    private func sportTile(_ item: CardioSportKind) -> some View {
        let isSelected = selectedSport == item
        return Button {
            Haptic.tap(.light)
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedSport = item
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x28CD41))
                Spacer(minLength: 4)
                Text(item.title(isChinese: isZh))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(item.subtitle(isChinese: isZh))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        isSelected
                            ? Color(hex: 0x30D158).opacity(dark ? 0.16 : 0.10)
                            : (dark ? Theme.darkCardBase : Color(hex: 0xF4F5F7))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isSelected ? Color(hex: 0x28CD41) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func deviceSegment(_ mode: CardioDeviceMode) -> some View {
        let isSelected = selectedMode == mode
        let bg: Color = isSelected
            ? (dark ? .white : Color(hex: 0x0B0B0E))
            : (dark ? Theme.darkCardBase : Color(hex: 0xF4F5F7))
        let fg: Color = isSelected
            ? (dark ? .black : .white)
            : .primary
        let subFg: Color = isSelected
            ? (dark ? .black.opacity(0.65) : .white.opacity(0.70))
            : .secondary

        return Button {
            Haptic.tap(.light)
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedMode = mode
            }
        } label: {
            VStack(spacing: 2) {
                Text(mode.title(isChinese: isZh))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(mode.subtitle(isChinese: isZh))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(subFg)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(bg)
            )
        }
        .buttonStyle(.plain)
    }

    private var footerHint: String {
        switch selectedMode {
        case .appleWatch:
            return isZh ? "手表会自动亮起开始计时 · 没戴手表就用手机计时" : "Your Watch starts automatically · falls back to phone timer if unavailable"
        case .xiaomiBand:
            return isZh ? "手环开启「心率广播」即可蓝牙直连实时心率" : "Enable HR Broadcast on your band for live Bluetooth heart rate"
        case .phoneOnly:
            return isZh ? "手机独立计时并自动汇总步数与距离，结束后写入苹果健康" : "Tracks time and HealthKit distance on iPhone, saved to Apple Health"
        }
    }
}

// MARK: - 实时有氧监控页（对应 watch-cardio.png 右侧）

struct CardioLiveView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var controller = CardioController.shared

    @State private var confirmStop = false
    @State private var saving = false

    private var isZh: Bool { AppLang.isChinese }

    private var activeZone: CardioHRZone? {
        guard let bpm = controller.currentBPM else { return nil }
        return CardioHRZone.zone(forBPM: bpm)
    }

    var body: some View {
        ZStack {
            // 深黑运动驾驶舱底色 + 右上微弱红光晕（匹配 watch-cardio.png 右侧）
            Color(hex: 0x050507).ignoresSafeArea()
            RadialGradient(
                colors: [Color(hex: 0xFF2D55).opacity(0.18), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                // 顶部状态条
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.isPaused ? Color(hex: 0xFFD60A) : Color(hex: 0x30D158))
                        .frame(width: 8, height: 8)
                    Text("\(controller.sport.title(isChinese: isZh)) · \(controller.isPaused ? (isZh ? "已暂停" : "Paused") : controller.deviceMode.liveStatusLabel(isChinese: isZh))")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.top, 12)

                // 回退提示 / 心率 10 秒断连提示横幅
                if controller.hrDisconnectWarning {
                    warningBanner(
                        icon: "heart.slash.fill",
                        text: isZh ? "心率已断连超过 10 秒，请检查手环心率广播或手表佩戴" : "Heart rate signal lost for >10s — check band broadcast or watch fit"
                    )
                } else if let banner = controller.statusBanner, !banner.isEmpty {
                    warningBanner(icon: "info.circle.fill", text: banner)
                }

                // 超大计时数字
                Text(CardioMetricsFormatter.elapsedMMSS(controller.elapsedSeconds))
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.vertical, 4)

                // 2×2 核心指标卡
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    // 1. 心率 + 5 区间条
                    metricCard {
                        Text(controller.currentBPM.map(String.init) ?? "--")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(controller.currentBPM != nil ? Color(hex: 0xF43F5E) : .white.opacity(0.4))
                        Text(
                            activeZone.map { "\(isZh ? "心率" : "HR") · \($0.label(isChinese: isZh))" }
                                ?? (isZh ? "心率 · 等待信号" : "HR · Waiting")
                        )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        Spacer(minLength: 8)
                        CardioHRZoneBar(activeZone: activeZone)
                    }

                    // 2. 距离与配速
                    metricCard {
                        let km = controller.distanceMeters / 1000.0
                        Text(String(format: "%.2f", km))
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        let pace = CardioMetricsFormatter.paceString(distanceMeters: controller.distanceMeters, elapsedSeconds: controller.elapsedSeconds)
                        Text(isZh ? "公里 · 配速 \(pace)" : "km · Pace \(pace)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }

                    // 3. 活动千卡
                    metricCard {
                        Text("\(Int(controller.activeEnergyKcal.rounded()))")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(isZh ? "千卡" : "kcal")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer(minLength: 0)
                    }

                    // 4. 目标倒计时
                    metricCard {
                        Text("\(controller.goalMinutes)")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(CardioMetricsFormatter.remainingGoalString(
                            elapsedSeconds: controller.elapsedSeconds,
                            goalMinutes: controller.goalMinutes,
                            isChinese: isZh
                        ))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                    }
                }

                Spacer(minLength: 16)

                // 暂停 + 结束控制按钮
                HStack(spacing: 24) {
                    Spacer()
                    Button {
                        controller.togglePause()
                    } label: {
                        Image(systemName: controller.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(controller.isPaused ? Color(hex: 0x30D158) : Color(hex: 0xFFD60A))
                            .frame(width: 72, height: 72)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(controller.isPaused ? "Resume" : "Pause")

                    Button {
                        Haptic.tap(.medium)
                        confirmStop = true
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(Circle().fill(Color(hex: 0xFF3B30)))
                    }
                    .buttonStyle(PressScale())
                    .disabled(saving)
                    .accessibilityLabel("End Cardio")
                    Spacer()
                }

                Text(isZh
                     ? "在手机或手表上都能暂停、结束 · 结束后自动存进今天的训练和苹果健康"
                     : "Pause or end on iPhone or Watch · saves to today's log & Apple Health")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 20)
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(
            isZh ? "结束本次有氧并保存？" : "End and save this cardio session?",
            isPresented: $confirmStop,
            titleVisibility: .visible
        ) {
            Button(isZh ? "结束并保存" : "End & Save", role: .destructive) {
                saving = true
                Task {
                    await controller.finishAndSave(store: store)
                    saving = false
                    dismiss()
                }
            }
            Button(isZh ? "继续训练" : "Keep Going", role: .cancel) {}
        }
    }

    private func metricCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(hex: 0x16161A))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
        )
    }

    private func warningBanner(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: 0xFFD60A))
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: 0xFF9F0A).opacity(0.20))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(hex: 0xFF9F0A).opacity(0.45), lineWidth: 0.8)
        )
    }
}
