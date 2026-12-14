import SwiftUI

// MARK: - 心率五区间条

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

// MARK: - Apple「体能训练」风格全屏有氧运动列表（点卡片直接 3·2·1 倒数开练）

struct CardioWorkoutListView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: CardioController = .shared

    var onManualLog: (() -> Void)? = nil

    @State private var countdownSport: CardioSportKind? = nil
    @State private var countdownValue: Int = 3
    @State private var countdownTask: Task<Void, Never>? = nil
    @State private var showLive = false

    private let goalOptions: [Int?] = [nil, 15, 20, 30, 45, 60, 90]
    private var isZh: Bool { AppLang.isChinese }
    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 顶部：大标题 + 右上角设备状态切换胶囊
                    HStack(alignment: .center, spacing: 12) {
                        Text(isZh ? "有氧" : "Cardio")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.primary)
                        Spacer()
                        devicePickerPill
                    }
                    .padding(.top, 4)

                    // 最近使用：一张大卡
                    VStack(alignment: .leading, spacing: 10) {
                        Text(isZh ? "最近" : "Recent")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                        recentHeroCard(controller.lastUsedSport)
                    }

                    // 全部运动：两列网格（13 种）
                    VStack(alignment: .leading, spacing: 10) {
                        Text(isZh ? "全部运动" : "All Workouts")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                            spacing: 12
                        ) {
                            ForEach(CardioSportKind.allCases) { item in
                                sportGridCard(item)
                            }
                        }
                    }

                    // 底部手动记录入口
                    if let onManualLog {
                        Button {
                            Haptic.tap(.light)
                            dismiss()
                            onManualLog()
                        } label: {
                            Text(isZh ? "改用手动记录有氧时长" : "Log cardio manually instead")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background(PageBackground())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Haptic.tap(.light)
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(isZh ? "关闭" : "Close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .overlay {
            if let sport = countdownSport {
                CardioCountdownOverlay(
                    sport: sport,
                    value: countdownValue,
                    onCancel: cancelCountdown
                )
                .transition(.opacity)
            }
        }
        .fullScreenCover(isPresented: $showLive, onDismiss: {
            if !controller.isActive {
                dismiss()
            }
        }) {
            CardioLiveView(controller: controller)
        }
        .onAppear {
            // 防重入：如果已经有有氧在计时，直接回到计时页，不开第二个
            if controller.isActive && !DemoMode.active && !showLive {
                showLive = true
            }
        }
        .onDisappear {
            countdownTask?.cancel()
            countdownTask = nil
        }
    }

    // MARK: - 右上角设备状态胶囊（点击切换并记住选择）

    private var devicePickerPill: some View {
        let mode = controller.effectiveDeviceMode
        let isWatchGreen = (mode == .appleWatch && controller.isWatchConnected)

        return Menu {
            ForEach(CardioDeviceMode.allCases) { option in
                Button {
                    Haptic.tap(.light)
                    controller.selectDeviceMode(option)
                } label: {
                    let label = "\(option.title(isChinese: isZh)) · \(option.subtitle(isChinese: isZh))"
                    if mode == option {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Label(label, systemImage: option.pillSymbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: mode.pillSymbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(mode.pillLabel(isWatchConnected: controller.isWatchConnected, isChinese: isZh))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.65)
            }
            .foregroundStyle(isWatchGreen ? Color(hex: 0x22A846) : .primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                Capsule()
                    .fill(
                        isWatchGreen
                            ? Color(hex: 0x30D158).opacity(dark ? 0.18 : 0.13)
                            : (dark ? Theme.darkCardBase : Color.white)
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isWatchGreen ? Color(hex: 0x30D158).opacity(0.35) : Color.primary.opacity(dark ? 0.12 : 0.08),
                        lineWidth: 0.7
                    )
            )
        }
        .tint(.primary)
        .accessibilityIdentifier("cardioDeviceStatusPill")
    }

    // MARK: - 顶部「最近」大卡

    private func recentHeroCard(_ item: CardioSportKind) -> some View {
        let goal = controller.goal(for: item)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return ZStack(alignment: .topTrailing) {
            Button {
                beginCountdown(for: item)
            } label: {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(hex: 0x30D158).opacity(dark ? 0.20 : 0.14))
                        .frame(width: 56, height: 56)
                        .overlay(
                            Image(systemName: item.symbolName)
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(Color(hex: 0x28CD41))
                        )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title(isChinese: isZh))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(item.subtitle(isChinese: isZh))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                            if let goal {
                                Text("· \(isZh ? "目标 \(goal) 分钟" : "Goal \(goal)m")")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color(hex: 0x28CD41))
                            }
                        }
                    }

                    Spacer(minLength: 36)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    shape.fill(dark ? Theme.darkCardBase : Color.white)
                )
                .overlay(
                    shape.strokeBorder(Color(hex: 0x30D158).opacity(dark ? 0.40 : 0.35), lineWidth: 1.2)
                )
                .shadow(color: dark ? .clear : Color.black.opacity(0.05), radius: 10, y: 4)
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("cardioRecentCard_\(item.rawValue)")

            goalMenuButton(for: item)
                .padding(12)
        }
    }

    // MARK: - 全部运动两列卡片

    private func sportGridCard(_ item: CardioSportKind) -> some View {
        let goal = controller.goal(for: item)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return ZStack(alignment: .topTrailing) {
            Button {
                beginCountdown(for: item)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Circle()
                        .fill(Color(hex: 0x30D158).opacity(dark ? 0.18 : 0.12))
                        .frame(width: 44, height: 44)
                        .overlay(
                            Image(systemName: item.symbolName)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(Color(hex: 0x28CD41))
                        )

                    Spacer(minLength: 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title(isChinese: isZh))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        HStack(spacing: 4) {
                            Text(item.subtitle(isChinese: isZh))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let goal {
                                Text("· \(goal)\(isZh ? "分" : "m")")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color(hex: 0x28CD41))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
                .background(
                    shape.fill(dark ? Theme.darkCardBase : Color.white)
                )
                .overlay(
                    shape.strokeBorder(Color.primary.opacity(dark ? 0.08 : 0.06), lineWidth: 0.7)
                )
                .shadow(color: dark ? .clear : Color.black.opacity(0.04), radius: 8, y: 3)
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("cardioSportCard_\(item.rawValue)")

            goalMenuButton(for: item)
                .padding(10)
        }
    }

    // MARK: - 卡片右上角「···」目标菜单

    private func goalMenuButton(for item: CardioSportKind) -> some View {
        let current = controller.goal(for: item)
        return Menu {
            ForEach(goalOptions, id: \.self) { opt in
                Button {
                    Haptic.tap(.light)
                    controller.setGoal(opt, for: item)
                } label: {
                    let title: String = {
                        if let opt {
                            return isZh ? "目标 \(opt) 分钟" : "\(opt) min goal"
                        }
                        return isZh ? "不设目标" : "Open Goal"
                    }()
                    if current == opt {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(dark ? 0.10 : 0.06))
                )
        }
        .tint(.primary)
        .accessibilityLabel(isZh ? "设置目标时长" : "Set Goal")
    }

    // MARK: - 3·2·1 倒数并直接开始

    private func beginCountdown(for sport: CardioSportKind) {
        guard countdownSport == nil else { return }
        countdownTask?.cancel()
        countdownValue = 3
        withAnimation(.easeOut(duration: 0.18)) {
            countdownSport = sport
        }
        Haptic.tap(.medium)

        countdownTask = Task { @MainActor in
            let stepNs: UInt64 = Motion.reduce ? 500_000_000 : 750_000_000
            for next in [2, 1] {
                try? await Task.sleep(nanoseconds: stepNs)
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                    countdownValue = next
                }
                Haptic.tap(.medium)
            }
            try? await Task.sleep(nanoseconds: stepNs)
            guard !Task.isCancelled else { return }
            Haptic.success()
            let chosenGoal = controller.goal(for: sport)
            await controller.startSession(
                sport: sport,
                deviceMode: controller.effectiveDeviceMode,
                goalMinutes: chosenGoal
            )
            countdownSport = nil
            showLive = true
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        withAnimation(.easeOut(duration: 0.15)) {
            countdownSport = nil
        }
    }
}

// MARK: - 全屏 3·2·1 倒数层

private struct CardioCountdownOverlay: View {
    let sport: CardioSportKind
    let value: Int
    let onCancel: () -> Void

    private var isZh: Bool { AppLang.isChinese }

    var body: some View {
        ZStack {
            Color(hex: 0x050507).opacity(0.96).ignoresSafeArea()
            RadialGradient(
                colors: [Color(hex: 0x30D158).opacity(0.22), Color.clear],
                center: .center,
                startRadius: 24,
                endRadius: 260
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                HStack(spacing: 8) {
                    Image(systemName: sport.symbolName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x30D158))
                    Text(sport.title(isChinese: isZh))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color(hex: 0x30D158))
                }

                Text("\(value)")
                    .font(.system(size: 136, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0xFFD60A))
                    .id(value)
                    .transition(Motion.reduce ? .opacity : .scale(scale: 0.65).combined(with: .opacity))

                Spacer()

                Button(action: onCancel) {
                    Text(isZh ? "取消" : "Cancel")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.horizontal, 28)
                        .frame(height: 44)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(PressScale())
                .padding(.bottom, 32)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 实时有氧计时页（顶部绿色运动名 + 大号黄色等宽计时 + 4 格指标 + 黄/红双圆钮）

struct CardioLiveView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: CardioController = .shared

    @State private var confirmStop = false
    @State private var saving = false

    private var isZh: Bool { AppLang.isChinese }

    private var activeZone: CardioHRZone? {
        guard let bpm = controller.currentBPM else { return nil }
        return CardioHRZone.zone(forBPM: bpm)
    }

    var body: some View {
        ZStack {
            Color(hex: 0x050507).ignoresSafeArea()
            RadialGradient(
                colors: [Color(hex: 0x30D158).opacity(0.16), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                // 顶部：绿色圆点 + 绿色运动名 + 设备/暂停状态
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.isPaused ? Color(hex: 0xFFD60A) : Color(hex: 0x30D158))
                        .frame(width: 8, height: 8)
                    Text(controller.sport.title(isChinese: isZh))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(hex: 0x30D158))
                        .lineLimit(1)
                    Text("· \(controller.isPaused ? (isZh ? "已暂停" : "Paused") : controller.deviceMode.liveStatusLabel(isChinese: isZh))")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.top, 12)

                // 心率 10 秒断连或手表回退提示横幅
                if controller.hrDisconnectWarning {
                    warningBanner(
                        icon: "heart.slash.fill",
                        text: isZh ? "心率已断连超过 10 秒，请检查手环心率广播或手表佩戴" : "Heart rate signal lost for >10s — check band broadcast or watch fit"
                    )
                } else if let banner = controller.statusBanner, !banner.isEmpty {
                    warningBanner(icon: "info.circle.fill", text: banner)
                }

                // 大号黄色等宽计时
                Text(CardioMetricsFormatter.elapsedMMSS(controller.elapsedSeconds))
                    .font(.system(size: 68, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0xFFD60A))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("cardioLiveTimerText")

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

                    // 4. 设了目标显示目标倒计时，未设目标显示平均心率 / 步数
                    metricCard {
                        if let goal = controller.goalMinutes {
                            Text("\(goal)")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                            Text(CardioMetricsFormatter.remainingGoalString(
                                elapsedSeconds: controller.elapsedSeconds,
                                goalMinutes: goal,
                                isChinese: isZh
                            ))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        } else if let avg = controller.averageBPM {
                            Text("\(avg)")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                            Text(isZh ? "平均心率 · bpm" : "Avg HR · bpm")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        } else {
                            Text(controller.sessionSteps > 0 ? "\(controller.sessionSteps)" : "--")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                            Text(isZh ? "本次步数" : "Steps")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }

                Spacer(minLength: 16)

                // 底部两个大圆按钮：暂停/继续（黄）+ 结束（红）
                HStack(spacing: 32) {
                    Spacer()
                    VStack(spacing: 8) {
                        Button {
                            controller.togglePause()
                        } label: {
                            Image(systemName: controller.isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 74, height: 74)
                                .background(Circle().fill(Color(hex: 0xFFD60A)))
                        }
                        .buttonStyle(PressScale())
                        .accessibilityIdentifier("cardioPauseResumeButton")
                        Text(controller.isPaused ? (isZh ? "继续" : "Resume") : (isZh ? "暂停" : "Pause"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }

                    VStack(spacing: 8) {
                        Button {
                            Haptic.tap(.medium)
                            confirmStop = true
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 74, height: 74)
                                .background(Circle().fill(Color(hex: 0xFF3B30)))
                        }
                        .buttonStyle(PressScale())
                        .disabled(saving)
                        .accessibilityIdentifier("cardioEndButton")
                        Text(isZh ? "结束" : "End")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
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
            Button(isZh ? "放弃本次（不保存）" : "Discard Workout", role: .destructive) {
                controller.discardSession(reason: "liveView-discard")
                dismiss()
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
