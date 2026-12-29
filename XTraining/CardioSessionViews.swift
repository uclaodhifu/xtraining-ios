import SwiftUI

// MARK: - 心率五区间条（单强调色规则：当前区间使用 Theme.accent，其余静默灰）

struct CardioHRZoneBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let activeZone: CardioHRZone?

    var body: some View {
        let dark = colorScheme == .dark
        HStack(spacing: 6) {
            ForEach(CardioHRZone.allCases, id: \.rawValue) { z in
                let isCurrent = activeZone == z
                Capsule()
                    .fill(isCurrent ? Theme.accent : Color.primary.opacity(dark ? 0.14 : 0.10))
                    .frame(height: isCurrent ? 7 : 5)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: activeZone)
    }
}

// MARK: - 有氧开始页（自由 / 目标 / 间歇 + 上次使用大卡 + 2 列项目网格 + 卡片放大转场 + 3-2-1 圆环倒数）

struct CardioWorkoutListView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: CardioController = .shared

    var onManualLog: (() -> Void)? = nil
    var demoCountdown: Bool = false

    @Namespace private var modeNS
    @Namespace private var zoomNS

    @State private var cardsAppeared: Bool = DemoMode.active || Motion.reduce
    @State private var pressedSport: CardioSportKind? = nil
    @State private var countdownSport: CardioSportKind? = nil
    @State private var countdownStep: Int = 3       // 3 -> 2 -> 1 -> 0（「开始」）
    @State private var countdownRingProgress: Double = 1.0
    @State private var countdownTask: Task<Void, Never>? = nil
    @State private var showLive = false

    private let goalOptions: [Int] = [15, 20, 30, 45, 60, 90]
    private var isZh: Bool { AppLang.isChinese }
    private var dark: Bool { colorScheme == .dark }

    private var otherSports: [CardioSportKind] {
        CardioSportKind.allCases.filter { $0 != controller.lastUsedSport }
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                        .task {
                            if FeatureFlags.homeTopWeatherMood { await HomeWeatherStore.shared.refreshIfNeeded() }
                        }
                    if FeatureFlags.homeTopWeatherMood { CardioWeatherRow() }
                    modeSegmentedControl
                    if controller.cardioMode == .intervals {
                        intervalConfigCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    recentHeroCard(controller.lastUsedSport)
                        .staggerCardEntrance(appeared: cardsAppeared, index: 0)

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(Array(otherSports.enumerated()), id: \.element.id) { idx, item in
                            sportGridCard(item)
                                .staggerCardEntrance(appeared: cardsAppeared, index: idx + 1)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) {
                if countdownSport == nil && (onManualLog != nil || DemoMode.active) {
                    VStack(spacing: 0) {
                        GlassDivider()
                        Button {
                            Haptic.tap(.light)
                            dismiss()
                            onManualLog?()
                        } label: {
                            Text(isZh ? "手动记一条（直接填分钟）" : "Log Manually (Enter Minutes)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .accessibilityIdentifier("cardioManualLogButton")
                    }
                    .background(Theme.bg(colorScheme).ignoresSafeArea(edges: .bottom))
                }
            }
            .opacity(countdownSport == nil ? 1 : 0)
            .allowsHitTesting(countdownSport == nil)

            if let sport = countdownSport {
                CardioCountdownOverlay(
                    sport: sport,
                    step: countdownStep,
                    ringProgress: countdownRingProgress,
                    zoomNamespace: zoomNS,
                    onSkip: { skipCountdownAndStart(sport: sport) },
                    onCancel: cancelCountdown
                )
                .zIndex(10)
                .transition(.opacity)
            }
        }
        .background(PageBackground())
        .fullScreenCover(isPresented: $showLive, onDismiss: {
            if !controller.isActive {
                dismiss()
            }
        }) {
            CardioLiveView(controller: controller)
        }
        .onAppear {
            if controller.isActive && !DemoMode.active && !showLive {
                showLive = true
                return
            }
            if demoCountdown {
                countdownSport = controller.lastUsedSport
                countdownStep = 2
                countdownRingProgress = 0.62
                cardsAppeared = true
                return
            }
            if !cardsAppeared {
                DispatchQueue.main.async {
                    cardsAppeared = true
                }
            }
        }
        .onDisappear {
            countdownTask?.cancel()
            countdownTask = nil
        }
    }

    // MARK: - 顶部标题栏 + 设备选择 + 关闭按钮

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(isZh ? "有氧" : "Cardio")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            devicePickerPill

            GlassCircleButton(systemName: "xmark", size: 36, iconSize: 14, weight: .bold, tint: .secondary) {
                Haptic.tap(.light)
                dismiss()
            }
            .accessibilityLabel(isZh ? "关闭" : "Close")
            .accessibilityIdentifier("cardioCloseButton")
        }
        .padding(.top, 4)
    }

    private var devicePickerPill: some View {
        let mode = controller.effectiveDeviceMode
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
                    .opacity(0.6)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .glassSurface(in: Capsule(), interactive: true)
        }
        .tint(.primary)
        .accessibilityIdentifier("cardioDeviceStatusPill")
    }

    // MARK: - 顶部分段控件：自由 / 目标 / 间歇（不显示计划）

    private var modeSegmentedControl: some View {
        HStack(spacing: 4) {
            ForEach(CardioMode.allCases) { mode in
                let selected = controller.cardioMode == mode
                Button {
                    guard controller.cardioMode != mode else { return }
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                        controller.setCardioMode(mode)
                    }
                } label: {
                    Text(mode.title(isChinese: isZh))
                        .font(.system(size: 14, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(dark ? Color.white.opacity(0.16) : Color.white)
                                    .shadow(color: dark ? .clear : Color.black.opacity(0.06), radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "cardioModePill", in: modeNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("cardioMode_\(mode.rawValue)")
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
        )
        .sensoryFeedback(.selection, trigger: controller.cardioMode)
    }

    // MARK: - 间歇配置条（快 X 分 + 慢 Y 分 × N 轮，默认 1 + 2 × 6）

    private var intervalConfigCard: some View {
        let cfg = controller.intervalConfig
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: 12) {
            HStack(spacing: 0) {
                intervalStepperColumn(
                    title: isZh ? "快跑" : "Fast",
                    valueText: isZh ? "\(cfg.fastMinutes) 分" : "\(cfg.fastMinutes)m",
                    canDec: cfg.fastMinutes > 1,
                    canInc: cfg.fastMinutes < 15,
                    onDec: {
                        Haptic.tap(.light)
                        controller.setIntervalConfig(CardioIntervalConfig(fastMinutes: cfg.fastMinutes - 1, slowMinutes: cfg.slowMinutes, rounds: cfg.rounds))
                    },
                    onInc: {
                        Haptic.tap(.light)
                        controller.setIntervalConfig(CardioIntervalConfig(fastMinutes: cfg.fastMinutes + 1, slowMinutes: cfg.slowMinutes, rounds: cfg.rounds))
                    }
                )
                intervalStepperColumn(
                    title: isZh ? "慢跑" : "Slow",
                    valueText: isZh ? "\(cfg.slowMinutes) 分" : "\(cfg.slowMinutes)m",
                    canDec: cfg.slowMinutes > 1,
                    canInc: cfg.slowMinutes < 15,
                    onDec: {
                        Haptic.tap(.light)
                        controller.setIntervalConfig(CardioIntervalConfig(fastMinutes: cfg.fastMinutes, slowMinutes: cfg.slowMinutes - 1, rounds: cfg.rounds))
                    },
                    onInc: {
                        Haptic.tap(.light)
                        controller.setIntervalConfig(CardioIntervalConfig(fastMinutes: cfg.fastMinutes, slowMinutes: cfg.slowMinutes + 1, rounds: cfg.rounds))
                    }
                )
                intervalStepperColumn(
                    title: isZh ? "轮数" : "Rounds",
                    valueText: isZh ? "\(cfg.rounds) 轮" : "×\(cfg.rounds)",
                    canDec: cfg.rounds > 1,
                    canInc: cfg.rounds < 20,
                    onDec: {
                        Haptic.tap(.light)
                        controller.setIntervalConfig(CardioIntervalConfig(fastMinutes: cfg.fastMinutes, slowMinutes: cfg.slowMinutes, rounds: cfg.rounds - 1))
                    },
                    onInc: {
                        Haptic.tap(.light)
                        controller.setIntervalConfig(CardioIntervalConfig(fastMinutes: cfg.fastMinutes, slowMinutes: cfg.slowMinutes, rounds: cfg.rounds + 1))
                    }
                )
            }

            GlassDivider()

            HStack {
                Text(cfg.summaryText(isChinese: isZh))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Text(isZh ? "共 \(cfg.totalMinutes) 分钟" : "Total \(cfg.totalMinutes) min")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .padding(16)
        .solidCardSurface(in: shape)
        .accessibilityIdentifier("cardioIntervalConfigCard")
    }

    private func intervalStepperColumn(
        title: String,
        valueText: String,
        canDec: Bool,
        canInc: Bool,
        onDec: @escaping () -> Void,
        onInc: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button(action: onDec) {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(canDec ? 1.0 : 0.28))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.primary.opacity(dark ? 0.10 : 0.06)))
                }
                .buttonStyle(.plain)
                .disabled(!canDec)

                Text(valueText)
                    .font(.system(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .frame(minWidth: 36)

                Button(action: onInc) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(canInc ? 1.0 : 0.28))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.primary.opacity(dark ? 0.10 : 0.06)))
                }
                .buttonStyle(.plain)
                .disabled(!canInc)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 上次使用大卡（单色图标 + 标题 + 上次记录 + 右上目标菜单 + 右下强调色 ▶ 按钮）

    private func recentHeroCard(_ item: CardioSportKind) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let summary = lastSummaryText(for: item, isHero: true)
        let isPressed = pressedSport == item

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.accent)

                Spacer()

                heroModeBadge(for: item)
            }

            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.title(isChinese: isZh))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(summary)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 8)

                Button {
                    triggerCardLaunch(for: item)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                        .offset(x: 1.5)
                        .frame(width: 54, height: 54)
                        .background(Circle().fill(Theme.accent))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("cardioHeroPlayButton")
                .accessibilityLabel(isZh ? "开始 \(item.title(isChinese: true))" : "Start \(item.title(isChinese: false))")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: shape)
        .contentShape(shape)
        .scaleEffect(isPressed ? 0.96 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isPressed)
        .matchedGeometryEffect(id: "cardioZoom_\(item.rawValue)", in: zoomNS, isSource: countdownSport != item)
        .onTapGesture {
            triggerCardLaunch(for: item)
        }
        .accessibilityIdentifier("cardioRecentCard_\(item.rawValue)")
    }

    @ViewBuilder
    private func heroModeBadge(for item: CardioSportKind) -> some View {
        switch controller.cardioMode {
        case .open:
            Text(isZh ? "自由计时" : "Open Goal")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        case .goal:
            let goal = controller.resolvedGoal(for: item, in: .goal) ?? 30
            Menu {
                ForEach(goalOptions, id: \.self) { opt in
                    Button {
                        Haptic.tap(.light)
                        controller.setGoal(opt, for: item)
                    } label: {
                        let label = isZh ? "目标 \(opt) 分钟" : "\(opt) min goal"
                        if goal == opt {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Text(label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(isZh ? "目标 \(goal) 分钟" : "Goal \(goal) min")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityIdentifier("cardioHeroGoalMenu")
        case .intervals:
            let cfg = controller.intervalConfig
            Text(isZh ? "\(cfg.rounds) 轮 · \(cfg.totalMinutes) 分钟" : "\(cfg.rounds) rounds · \(cfg.totalMinutes)m")
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 其余项目 2 列网格（纯单色 SF Symbols，无彩色图标块）

    private func sportGridCard(_ item: CardioSportKind) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let summary = lastSummaryText(for: item, isHero: false)
        let isPressed = pressedSport == item

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                if controller.cardioMode == .goal {
                    gridGoalMenu(for: item)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title(isChinese: isZh))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(summary)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .solidCardSurface(in: shape)
        .contentShape(shape)
        .scaleEffect(isPressed ? 0.96 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isPressed)
        .matchedGeometryEffect(id: "cardioZoom_\(item.rawValue)", in: zoomNS, isSource: countdownSport != item)
        .onTapGesture {
            triggerCardLaunch(for: item)
        }
        .accessibilityIdentifier("cardioSportCard_\(item.rawValue)")
    }

    private func gridGoalMenu(for item: CardioSportKind) -> some View {
        let current = controller.goal(for: item)
        return Menu {
            ForEach(goalOptions, id: \.self) { opt in
                Button {
                    Haptic.tap(.light)
                    controller.setGoal(opt, for: item)
                } label: {
                    let label = isZh ? "目标 \(opt) 分钟" : "\(opt) min goal"
                    if current == opt {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Text(label)
                    }
                }
            }
        } label: {
            if let current {
                Text(isZh ? "\(current) 分钟" : "\(current)m")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            } else {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
        }
        .tint(.primary)
        .accessibilityLabel(isZh ? "设置目标时长" : "Set Goal")
    }

    private func lastSummaryText(for item: CardioSportKind, isHero: Bool) -> String {
        if let real = CardioHistoryHelper.lastSummary(for: item, workouts: store.workouts, isChinese: isZh, isHero: isHero) {
            return real
        }
        if DemoMode.active, let demo = CardioHistoryHelper.demoSummary(for: item, isChinese: isZh, isHero: isHero) {
            return demo
        }
        return item.subtitle(isChinese: isZh)
    }

    // MARK: - 按下缩放到 0.96 回弹 + 轻震 + 卡片放大转场 + 3-2-1 圆环倒数

    private func triggerCardLaunch(for sport: CardioSportKind) {
        guard countdownSport == nil else { return }
        Haptic.tap(.light)
        if Motion.reduce {
            beginCountdown(for: sport)
            return
        }
        pressedSport = sport
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            pressedSport = nil
            beginCountdown(for: sport)
        }
    }

    /// Apple 体能训练式倒数：每个数字 1 秒，圆环在这 1 秒内从 0 顺时针走满（先快后慢），
    /// 数字用弹簧缩放 + 淡入淡出替换；走完 3-2-1 显示「开始」后进入实时页。
    private func beginCountdown(for sport: CardioSportKind) {
        guard countdownSport == nil else { return }
        countdownTask?.cancel()
        countdownStep = 3
        countdownRingProgress = 0

        withAnimation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.44, dampingFraction: 0.86)) {
            countdownSport = sport
        }

        countdownTask = Task { @MainActor in
            let stepSeconds: Double = Motion.reduce ? 0.5 : 1.0
            for step in [3, 2, 1] {
                guard !Task.isCancelled else { return }
                if step != 3 {
                    Haptic.tap(.light)
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                        countdownStep = step
                    }
                }
                // 圆环归零（无动画）后在本秒内走满
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) { countdownRingProgress = 0 }
                withAnimation(.easeOut(duration: stepSeconds * 0.92)) {
                    countdownRingProgress = 1
                }
                try? await Task.sleep(nanoseconds: UInt64(stepSeconds * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            Haptic.success()
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                countdownStep = 0
            }
            try? await Task.sleep(nanoseconds: Motion.reduce ? 180_000_000 : 450_000_000)
            guard !Task.isCancelled else { return }
            await launchLiveSession(sport: sport)
        }
    }

    private func skipCountdownAndStart(sport: CardioSportKind) {
        countdownTask?.cancel()
        countdownTask = nil
        Haptic.success()
        Task { @MainActor in
            await launchLiveSession(sport: sport)
        }
    }

    private func launchLiveSession(sport: CardioSportKind) async {
        let mode = controller.cardioMode
        let chosenGoal = controller.resolvedGoal(for: sport, in: mode)
        await controller.startSession(
            sport: sport,
            deviceMode: controller.effectiveDeviceMode,
            goalMinutes: chosenGoal,
            mode: mode,
            intervalConfig: mode == .intervals ? controller.intervalConfig : nil
        )
        countdownSport = nil
        showLive = true
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        Haptic.tap(.light)
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            countdownSport = nil
        }
    }
}

// MARK: - 错开弹簧入场修饰符（每张卡晚 0.06s，从下 24pt 弹入）

private struct StaggerCardEntranceModifier: ViewModifier {
    let appeared: Bool
    let index: Int

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : (Motion.reduce ? 0 : 24))
            .animation(
                Motion.reduce
                    ? .easeOut(duration: 0.15)
                    : .spring(response: 0.45, dampingFraction: 0.75).delay(Double(min(index, 10)) * 0.06),
                value: appeared
            )
    }
}

private extension View {
    func staggerCardEntrance(appeared: Bool, index: Int) -> some View {
        modifier(StaggerCardEntranceModifier(appeared: appeared, index: index))
    }
}

// MARK: - 全屏 3-2-1 倒数层（参考 Apple 体能训练：纯底色 + 单圆环每秒走满 + 大号圆体数字，白天/夜间，轻点跳过）

private struct CardioCountdownOverlay: View {
    @Environment(\.colorScheme) private var colorScheme
    let sport: CardioSportKind
    let step: Int           // 3, 2, 1, 0（「开始」）
    let ringProgress: Double
    let zoomNamespace: Namespace.ID
    let onSkip: () -> Void
    let onCancel: () -> Void

    private var isZh: Bool { AppLang.isChinese }
    private var dark: Bool { colorScheme == .dark }
    private let diameter: CGFloat = 232
    private let lineWidth: CGFloat = 20

    private var numberTransition: AnyTransition {
        if Motion.reduce { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.5).combined(with: .opacity),
            removal: .scale(scale: 1.25).combined(with: .opacity)
        )
    }

    var body: some View {
        ZStack {
            Theme.bg(colorScheme)
                .ignoresSafeArea()
                .matchedGeometryEffect(id: "cardioZoom_\(sport.rawValue)", in: zoomNamespace)

            VStack(spacing: 32) {
                Spacer()

                ZStack {
                    Circle()
                        .stroke(Theme.accent.opacity(dark ? 0.24 : 0.16), lineWidth: lineWidth)

                    Circle()
                        .trim(from: 0, to: CGFloat(step == 0 ? 1 : max(0, min(1, ringProgress))))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .opacity(step == 0 ? 0 : 1)
                        .scaleEffect(step == 0 && !Motion.reduce ? 1.12 : 1)

                    ZStack {
                        if step > 0 {
                            Text("\(step)")
                                .font(.system(size: 104, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .id(step)
                                .transition(numberTransition)
                        } else {
                            Text(isZh ? "开始" : "Go")
                                .font(.system(size: 52, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.accent)
                                .id(0)
                                .transition(numberTransition)
                        }
                    }
                }
                .frame(width: diameter, height: diameter)

                VStack(spacing: 8) {
                    Text(sport.title(isChinese: isZh))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(isZh ? "轻点屏幕跳过" : "Tap to skip")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(action: onCancel) {
                    Text(isZh ? "取消" : "Cancel")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 28)
                        .frame(height: 44)
                        .background(Capsule().fill(Color.primary.opacity(dark ? 0.12 : 0.07)))
                }
                .buttonStyle(PressScale())
                .padding(.bottom, 32)
            }
            .padding(.horizontal, 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSkip()
        }
        .accessibilityIdentifier("cardioCountdownOverlay")
    }
}

// MARK: - 实时有氧目标圆环（直径 250pt，线宽 16，5 分钟刻度，末端小白点，间歇双环，100% 闪烁）

private struct CardioTargetRingView: View {
    @Environment(\.colorScheme) private var colorScheme
    let elapsedSeconds: TimeInterval
    let goalMinutes: Int?
    let intervalPhase: CardioIntervalPhase?
    let metrics: CardioRingMetrics
    let isChinese: Bool
    let flashPulse: Bool

    private let diameter: CGFloat = 250
    private let lineWidth: CGFloat = 16
    private var dark: Bool { colorScheme == .dark }

    private var goalHeaderText: String {
        if let phase = intervalPhase {
            return phase.label(isChinese: isChinese)
        }
        if let goal = goalMinutes, goal > 0 {
            return isChinese
                ? String(format: "目标 %02d:00", goal)
                : String(format: "Goal %02d:00", goal)
        }
        return isChinese ? "自由计时" : "Open Goal"
    }

    private var remainingLabel: String? {
        guard let rem = metrics.remainingSeconds else { return nil }
        if metrics.goalReached {
            return isChinese ? "已完成目标" : "Goal Reached"
        }
        if let phase = intervalPhase {
            let segRem = CardioMetricsFormatter.remainingMMSS(phase.segmentRemainingSeconds)
            return isChinese ? "本段还剩 \(segRem)" : "\(segRem) left"
        }
        let formatted = CardioMetricsFormatter.remainingMMSS(rem)
        return isChinese ? "还剩 \(formatted)" : "\(formatted) left"
    }

    var body: some View {
        let radius = diameter / 2
        let progress = CGFloat(max(0, min(1, metrics.outerProgress)))
        let tipAngle = Double(progress) * 2.0 * .pi - .pi / 2.0
        let dotX = CGFloat(cos(tipAngle)) * radius
        let dotY = CGFloat(sin(tipAngle)) * radius

        ZStack {
            // 每 5 分钟一道短刻度（均布于圆环外侧边缘）
            ForEach(0..<metrics.tickCount, id: \.self) { idx in
                let deg = Double(idx) / Double(max(1, metrics.tickCount)) * 360.0
                Capsule()
                    .fill(Color.primary.opacity(dark ? 0.26 : 0.22))
                    .frame(width: 1.5, height: 8)
                    .offset(y: -(radius + lineWidth / 2 + 2))
                    .rotationEffect(.degrees(deg))
            }

            // 底环（12–16% 灰）
            Circle()
                .stroke(
                    Color.primary.opacity(dark ? 0.14 : 0.12),
                    lineWidth: lineWidth
                )

            // 强调色进度弧（圆头）
            Circle()
                .trim(from: 0, to: max(0.001, progress))
                .stroke(
                    Theme.accent,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.22), value: progress)

            // 100% 达标闪光环
            Circle()
                .stroke(Color.white.opacity(flashPulse ? 0.72 : 0), lineWidth: lineWidth + 4)
                .scaleEffect(flashPulse ? 1.04 : 1.0)
                .animation(.easeOut(duration: 0.55), value: flashPulse)

            // 弧线末端白色小圆点
            Circle()
                .fill(Color.white)
                .frame(width: 8, height: 8)
                .offset(x: dotX, y: dotY)
                .animation(.linear(duration: 0.22), value: progress)

            // 间歇模式：细内环表示当前这一段进度
            if let inner = metrics.innerProgress {
                let innerProgress = CGFloat(max(0.001, min(1, inner)))
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(dark ? 0.10 : 0.08), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: innerProgress)
                        .stroke(
                            Theme.accent.opacity(0.75),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.22), value: innerProgress)
                }
                .frame(width: diameter - 38, height: diameter - 38)
            }

            // 环中间信息：目标/间歇段 -> 大计时 -> 百分比 -> 剩余时间
            VStack(spacing: 4) {
                Text(goalHeaderText)
                    .font(.system(size: 13, weight: intervalPhase != nil ? .semibold : .medium))
                    .foregroundStyle(intervalPhase != nil ? Theme.accent : Color.secondary)
                    .monospacedDigit()
                    .lineLimit(1)

                // 读秒：分:秒 只在整秒变化时轻轻滚动；十分位直接连续刷新不做动画（避免 0.1 秒一跳的抖动）
                let timerText = CardioMetricsFormatter.elapsedTenths(elapsedSeconds)
                let dot = timerText.lastIndex(of: ".") ?? timerText.endIndex
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(String(timerText[..<dot]))
                        .contentTransition(.numericText())
                        .animation(Motion.reduce ? nil : .smooth(duration: 0.32), value: Int(elapsedSeconds))
                    Text(String(timerText[dot...]))
                        .transaction { $0.animation = nil }
                }
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(dark ? Color(hex: 0xFFD60A) : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(timerText)
                .accessibilityIdentifier("cardioLiveTimerText")

                if let pct = metrics.percentInt {
                    Text("\(pct)%")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 2)
                }

                if let rem = remainingLabel {
                    Text(rem)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 28)
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(flashPulse ? 1.03 : 1.0)
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: flashPulse)
        .padding(.vertical, 16)
        .accessibilityIdentifier("cardioTargetRing")
    }
}

// MARK: - 实时有氧计时页（目标圆环 + 心率/距离/配速/千卡 + 暂停/结束）

struct CardioLiveView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: CardioController = .shared

    @State private var confirmStop = false
    @State private var saving = false
    @State private var pageAppeared: Bool = DemoMode.active || Motion.reduce
    @State private var pauseBtnAppeared: Bool = DemoMode.active || Motion.reduce
    @State private var endBtnAppeared: Bool = DemoMode.active || Motion.reduce
    @State private var heartBeat = false
    @State private var ringFlash = false

    private var isZh: Bool { AppLang.isChinese }
    private var dark: Bool { colorScheme == .dark }

    private var activeZone: CardioHRZone? {
        guard let bpm = controller.currentBPM else { return nil }
        return CardioHRZone.zone(forBPM: bpm)
    }

    private var heartBeatPeriod: Double {
        let bpm = Double(max(45, min(210, controller.currentBPM ?? 72)))
        return 60.0 / bpm
    }

    var body: some View {
        ZStack {
            Theme.bg(colorScheme).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                // 顶部：单色运动图标 + 运动名 · 模式/暂停
                HStack(spacing: 6) {
                    Image(systemName: controller.sport.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text("\(controller.sport.title(isChinese: isZh)) · \(controller.isPaused ? (isZh ? "已暂停" : "Paused") : controller.activeMode.title(isChinese: isZh))")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.top, 8)
                .padding(.bottom, 12)

                if controller.hrDisconnectWarning {
                    warningBanner(
                        icon: "heart.slash.fill",
                        text: isZh ? "心率已断连超过 10 秒，请检查手环心率广播或手表佩戴" : "Heart rate signal lost for >10s — check band broadcast or watch fit"
                    )
                    .padding(.bottom, 8)
                } else if let banner = controller.statusBanner, !banner.isEmpty {
                    warningBanner(icon: "info.circle.fill", text: banner)
                        .padding(.bottom, 8)
                }

                // 顶部核心圆环
                HStack {
                    Spacer()
                    CardioTargetRingView(
                        elapsedSeconds: controller.elapsedSeconds,
                        goalMinutes: controller.goalMinutes,
                        intervalPhase: controller.currentIntervalPhase,
                        metrics: controller.ringMetrics,
                        isChinese: isZh,
                        flashPulse: ringFlash
                    )
                    Spacer()
                }
                .padding(.bottom, 12)

                GlassDivider()

                // 1. 心率 + 5 段心率区间条
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(controller.currentBPM != nil ? Theme.accent : Color.secondary.opacity(0.45))
                                .scaleEffect(heartBeat ? 1.06 : 1.0)
                                .animation(.easeInOut(duration: 0.16), value: heartBeat)

                            Text(controller.currentBPM.map(String.init) ?? "--")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .animation(.snappy(duration: 0.25), value: controller.currentBPM)
                                .foregroundStyle(controller.currentBPM != nil ? Theme.accent : Color.secondary)

                            Text("BPM")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(
                            activeZone.map { z in
                                isZh ? "心率 · \(z.rawValue) 区" : "HR · Zone \(z.rawValue)"
                            } ?? (isZh ? "心率 · 等待信号" : "HR · Waiting")
                        )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    }

                    CardioHRZoneBar(activeZone: activeZone)
                }
                .padding(.vertical, 14)

                GlassDivider()

                // 2. 距离
                metricListRow(
                    value: String(format: "%.2f", controller.distanceMeters / 1000.0),
                    unit: isZh ? "公里" : "km",
                    label: isZh ? "距离" : "Distance",
                    animKey: Int(controller.distanceMeters / 10)
                )

                GlassDivider()

                // 3. 配速
                let pace = CardioMetricsFormatter.paceString(
                    distanceMeters: controller.distanceMeters,
                    elapsedSeconds: controller.elapsedSeconds
                )
                metricListRow(
                    value: pace,
                    unit: isZh ? "/公里" : "/km",
                    label: isZh ? "当前配速" : "Pace",
                    animKey: pace
                )

                GlassDivider()

                // 4. 活动消耗（千卡）
                let kcalInt = Int(controller.activeEnergyKcal.rounded())
                metricListRow(
                    value: "\(kcalInt)",
                    unit: isZh ? "千卡" : "kcal",
                    label: isZh ? "活动消耗" : "Active Energy",
                    animKey: kcalInt
                )

                Spacer(minLength: 12)

                // 底部两个胶囊按钮：暂停（玻璃/灰）+ 结束（强调色），间隔 0.08s 从底部弹起
                HStack(spacing: 12) {
                    Button {
                        controller.togglePause()
                    } label: {
                        Text(controller.isPaused ? (isZh ? "继续" : "Resume") : (isZh ? "暂停" : "Pause"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(
                                Capsule()
                                    .fill(dark ? Theme.darkCardBase : Color.black.opacity(0.08))
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.primary.opacity(dark ? 0.12 : 0.06), lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("cardioPauseResumeButton")
                    .offset(y: pauseBtnAppeared ? 0 : 32)
                    .opacity(pauseBtnAppeared ? 1 : 0)

                    Button {
                        Haptic.tap(.medium)
                        confirmStop = true
                    } label: {
                        Text(isZh ? "结束" : "End")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : .white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(Capsule().fill(Theme.accent))
                    }
                    .buttonStyle(PressScale())
                    .disabled(saving)
                    .accessibilityIdentifier("cardioEndButton")
                    .offset(y: endBtnAppeared ? 0 : 32)
                    .opacity(endBtnAppeared ? 1 : 0)
                }
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 16)
            .offset(y: pageAppeared ? 0 : 30)
            .opacity(pageAppeared ? 1 : 0)
        }
        .sensoryFeedback(.impact, trigger: controller.intervalSegmentIndex)
        .onChange(of: controller.goalReachedFired) { _, reached in
            guard reached, !Motion.reduce else { return }
            ringFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                ringFlash = false
            }
        }
        .onAppear {
            guard !pageAppeared else { return }
            withAnimation(.spring(response: 0.48, dampingFraction: 0.80)) {
                pageAppeared = true
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.76).delay(0.08)) {
                pauseBtnAppeared = true
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.76).delay(0.16)) {
                endBtnAppeared = true
            }
        }
        .task(id: "\(controller.currentBPM ?? 0)-\(controller.isPaused)") {
            guard !Motion.reduce, !DemoMode.active, controller.currentBPM != nil, !controller.isPaused else {
                heartBeat = false
                return
            }
            while !Task.isCancelled {
                heartBeat = true
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { break }
                heartBeat = false
                let restMs = max(180, Int((heartBeatPeriod * 1000).rounded()) - 160)
                try? await Task.sleep(for: .milliseconds(restMs))
            }
        }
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

    private func metricListRow<V: Equatable>(value: String, unit: String, label: String, animKey: V) -> some View {
        HStack(alignment: .firstTextBaseline) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.25), value: animKey)
                    .foregroundStyle(.primary)
                Text(unit)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 14)
    }

    private func warningBanner(icon: String, text: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: shape)
    }
}

/// 有氧页顶上的户外天气（原来在首页右上角）：能不能出去跑一眼看到
private struct CardioWeatherRow: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var weather = HomeWeatherStore.shared
    @State private var showSheet = false
    @State private var showDenied = false

    var body: some View {
        Group {
            if weather.shouldShowCapsule, let snap = weather.activeSnapshot(for: scheme) {
                HomeWeatherCapsule(snapshot: snap) { showSheet = true }
            } else if weather.shouldShowPlaceholder {
                HomeWeatherPlaceholderCapsule(isLoading: weather.isLoading) {
                    if weather.isLocationDenied {
                        showDenied = true
                    } else if weather.authorizationStatus == .notDetermined {
                        weather.requestPermissionAndRefresh()
                    } else {
                        Task { await weather.refreshIfNeeded(force: true) }
                    }
                }
            }
        }
        .sheet(isPresented: $showSheet) {
            if let snap = weather.activeSnapshot(for: scheme) {
                WeatherDetailSheet(snapshot: snap).presentationDetents([.medium, .large])
            }
        }
        .alert(AppLang.isChinese ? "需要定位权限" : "Location Permission Needed", isPresented: $showDenied) {
            Button(AppLang.isChinese ? "去设置" : "Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button(AppLang.isChinese ? "取消" : "Cancel", role: .cancel) {}
        } message: {
            Text(AppLang.isChinese
                 ? "开启「使用 App 期间」大致定位后，有氧页才能显示当地户外天气。"
                 : "Allow approximate location while using the app to show local outdoor workout weather.")
        }
    }
}
