import SwiftUI

// MARK: - 首页「开始训练」二级页（效果图 home-hero-start.png 第 2/4 台）
// 首页顶部只留品牌 X 大卡 + 白色「开始训练」按钮；点开进这里：
// 上面是「我的训练」所有训练日（点一个就选那天），下面是那天的全部动作，底部强调色「开始 · 腿」+ 四个灰色小胶囊。
// 数据和动作全部来自 HomeView 组装好的 HeroCardView（同一套状态，选哪天首页大卡也跟着变）。

struct StartTrainingView: View {
    let card: HeroCardView
    let onEditCycle: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showManualParts = false

    private var banner: HeroTopBannerView { card.banner }
    private var showingParts: Bool { !card.templateMode || showManualParts || card.manualPicked }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if card.cycleOn {
                    dayGridCard
                } else {
                    partsCard
                }
                if !card.ideaItems.isEmpty {
                    exerciseCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
        }
        .background(PageBackground())
        .navigationTitle(String(localized: "Start Workout"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(String(localized: "Edit")) {
                    Haptic.tap()
                    onEditCycle()
                }
                .foregroundStyle(Theme.accent)
                .accessibilityIdentifier("startTrainingEditCycleButton")
            }
        }
        .trackPerfPage("开始训练")
    }

    // MARK: 我的训练：两列训练日卡片

    private var gridIndices: [Int] {
        // 按计划原顺序排（周一 → 周日 / 第 1 天 → 第 N 天）
        card.orderedCycleIndices.filter { $0 >= 0 && $0 < card.cycleSteps.count }.sorted()
    }

    private var dayGridCard: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(String(localized: "My Workouts (tap one to train)"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if card.templateMode {
                    Button {
                        Haptic.tap()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                            showManualParts.toggle()
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(showingParts ? String(localized: "Hide Parts") : String(localized: "Pick Parts"))
                            Image(systemName: showingParts ? "chevron.up" : "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(showingParts ? Theme.accent : Color.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeToggleManualPartsButton")
                }
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                ForEach(gridIndices, id: \.self) { k in
                    dayCell(k)
                }
            }

            if showingParts {
                PartChips(parts: Parts.all, selected: chosenBinding)
            }
            if !card.templateMode {
                FlowRow(items: card.restItems)
                    .equatable()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: shape)
    }

    private func dayCell(_ k: Int) -> some View {
        let dark = (colorScheme == .dark)
        let on = (k == card.cycleIndex)
        let isToday = (card.todayCycleIndex == k)
        let steps = card.cycleSteps[k]
        let dayLabel = card.cycleWeekly
            ? Cycle.weekdayName(k, isChinese: card.isChinese)
            : (card.isChinese ? "第\(k + 1)天" : "Day \(k + 1)")
        let label = isToday ? String(localized: "\(dayLabel) · Today") : dayLabel
        let partTitle = steps.isEmpty
            ? String(localized: "Rest Day")
            : HomeView.partNamesJoined(steps, separator: " + ", isChinese: card.isChinese)
        let subText: String = {
            if let sum = card.cycleDaySummaries[k], sum.exercises > 0 {
                return String(localized: "\(sum.exercises) exercises · \(sum.sets) sets")
            }
            if let ago = card.cycleDaySummaries[k]?.lastAgo {
                return card.isChinese ? "上次 \(ago)" : "Last \(ago)"
            }
            return String(localized: "Tap to train")
        }()
        let cellShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return Button {
            Haptic.tap()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                showManualParts = false
                card.onSelectCycle(k)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text(label)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    ZStack {
                        if on {
                            Circle().fill(Theme.accent)
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : Color.white)
                        } else {
                            Circle().strokeBorder(Color.primary.opacity(dark ? 0.22 : 0.16), lineWidth: 1.2)
                        }
                    }
                    .frame(width: 22, height: 22)
                }
                .foregroundStyle(on ? Theme.accent : Color.secondary)

                Text(partTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(subText)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                cellShape
                    .fill(on ? Theme.accent.opacity(dark ? 0.14 : 0.08) : Color(.tertiarySystemFill))
                    .overlay(
                        cellShape.strokeBorder(
                            on ? Theme.accent : Color.primary.opacity(dark ? 0.08 : 0.05),
                            lineWidth: on ? 1.5 : 0.5
                        )
                    )
            }
            .contentShape(cellShape)
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("cycleDayCard_\(k)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 没开分化周期：选部位

    private var partsCard: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Pick Parts"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            PartChips(parts: Parts.all, selected: chosenBinding)
            FlowRow(items: card.restItems)
                .equatable()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: shape)
    }

    private var chosenBinding: Binding<[String]> {
        Binding(get: { card.chosenParts }, set: { card.onChangeChosen($0) })
    }

    // MARK: 那天的全部动作

    private var exerciseCard: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let partsText = HomeView.partNamesJoined(card.chosenParts, separator: " + ", isChinese: card.isChinese)
        let title: String = {
            if card.templateMode, !card.templateDayLabel.isEmpty {
                return partsText.isEmpty ? card.templateDayLabel : "\(card.templateDayLabel) · \(partsText)"
            }
            return partsText
        }()
        let countText: String? = {
            guard card.templateMode, let sum = card.cycleDaySummaries[card.cycleIndex], sum.exercises > 0 else { return nil }
            return String(localized: "\(sum.exercises) exercises · \(sum.sets) sets")
        }()

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let countText {
                    Text(countText)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.bottom, 4)

            ForEach(card.ideaItems) { item in
                GlassDivider()
                HStack(spacing: 8) {
                    Text(item.displayName)
                        .font(.system(size: 17))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 8)
                    Text(item.lastText ?? String(localized: "Not trained yet"))
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.vertical, 12)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: shape)
        .accessibilityIdentifier("startTrainingExerciseList")
    }

    // MARK: 底部：强调色主按钮 + 四个灰色小胶囊

    private var bottomBar: some View {
        VStack(spacing: 12) {
            AccentCapsuleButton(
                title: banner.buttonTitle,
                systemImage: banner.isDoneGlass ? "checkmark" : (banner.restGlass ? nil : "play.fill"),
                height: 56
            ) {
                // 「照常训练」只是取消今天休息，留在这一页；其余都会打开记录页，先退回首页
                let staysHere = banner.restGlass && !banner.isDoneGlass
                banner.onStartTap()
                if !staysHere { dismiss() }
            }
            .accessibilityIdentifier("startTrainingPrimaryButton")

            HStack(spacing: 8) {
                statusCapsule
                if FeatureFlags.cardioWatch {
                    StartTrainingCardioCapsule(onTap: card.onOpenCardio)
                }
                StartTrainingCapsule(
                    title: card.cycleOn ? String(localized: "Split Cycle") : String(localized: "+ Cycle"),
                    action: card.onShowCycle
                )
                .accessibilityIdentifier("startTrainingCycleButton")
                StartTrainingPrepCapsule(onTap: card.onShowPrep)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var statusCapsule: some View {
        if !card.trained {
            StartTrainingCapsule(
                title: card.isRest ? String(localized: "Train Anyway") : String(localized: "Rest Today"),
                systemImage: card.isRest ? "figure.strengthtraining.traditional" : "moon.zzz",
                action: card.onToggleRest
            )
            .accessibilityIdentifier("homeRestToggleButton")
        } else if !card.isDone {
            StartTrainingCapsule(
                title: String(localized: "Finish · \(card.setCount) sets"),
                systemImage: "checkmark",
                action: {
                    card.onFinishWorkout()
                    dismiss()
                }
            )
            .accessibilityIdentifier("homeFinishWorkoutButton")
        } else {
            StartTrainingCapsule(
                title: String(localized: "Keep Training"),
                systemImage: "arrow.uturn.backward",
                action: card.onKeepTraining
            )
            .accessibilityIdentifier("homeKeepTrainingButton")
        }
    }
}

// MARK: - 底部灰色小胶囊（四个等宽）

private struct StartTrainingCapsuleLabel: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    var systemImage: String? = nil
    var highlighted: Bool = false
    var dot: Bool = false

    var body: some View {
        let dark = (colorScheme == .dark)
        HStack(spacing: 4) {
            if dot {
                Circle().fill(Theme.accent).frame(width: 7, height: 7)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(highlighted ? Theme.accent : Color.primary)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(
            Capsule()
                .fill(
                    highlighted
                        ? Theme.accent.opacity(dark ? 0.16 : 0.10)
                        : (dark ? Color.white.opacity(0.10) : Color.white)
                )
                .overlay(
                    Capsule().strokeBorder(
                        highlighted
                            ? Theme.accent.opacity(dark ? 0.42 : 0.30)
                            : (dark ? Color.white.opacity(0.14) : Color.black.opacity(0.06)),
                        lineWidth: 0.5
                    )
                )
        )
        .contentShape(Capsule())
    }
}

private struct StartTrainingCapsule: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            StartTrainingCapsuleLabel(title: title, systemImage: systemImage)
        }
        .buttonStyle(PressScale())
    }
}

/// 「有氧」：计时中显示强调色圆点 + 「有氧计时中」，点了直接回计时页
private struct StartTrainingCardioCapsule: View {
    @ObservedObject private var cardio = CardioController.shared
    let onTap: () -> Void

    var body: some View {
        let active = cardio.isActive
        Button {
            Haptic.tap()
            onTap()
        } label: {
            StartTrainingCapsuleLabel(
                title: active ? String(localized: "Cardio Live") : String(localized: "Cardio"),
                highlighted: active,
                dot: active
            )
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("homeCardioQuickButton")
    }
}

/// 「备赛」：独立观察 PrepStore，有比赛日期时显示倒数天数
private struct StartTrainingPrepCapsule: View {
    @ObservedObject private var prep = PrepStore.shared
    let onTap: () -> Void

    var body: some View {
        let title = prep.daysLeft.map { $0 >= 0 ? String(localized: "Prep \($0)d") : String(localized: "Prep") }
            ?? (prep.active ? String(localized: "Prep") : String(localized: "+ Prep"))
        Button {
            Haptic.tap()
            onTap()
        } label: {
            StartTrainingCapsuleLabel(title: title)
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("startTrainingPrepButton")
    }
}
