import SwiftUI

// MARK: - 首页「开始训练」二级页（效果图 home-hero-start.png 第 2/4 台）
// 首页顶部只留品牌 X 大卡 + 白色「开始训练」按钮；点开进这里：
// 上面是「我的训练」所有训练日（点一个就选那天），下面是那天的全部动作，底部强调色「开始 · 腿」+ 四个灰色小胶囊。
// 数据和动作全部来自 HomeView 组装好的 HeroCardView（同一套状态，选哪天首页大卡也跟着变）。

/// 开始训练第二页选中那天的概览数据（主辅肌群、组数、时长，纯逻辑可单测）
struct StartTrainingOverview: Equatable {
    let primaryParts: [String]
    let assistParts: [String]
    let partLevel: [String: Double]
    let exerciseCount: Int
    let totalSets: Int
    let estimatedMinutes: Int

    static func build(
        chosenParts: [String],
        items: [IdeaRowItem],
        fallbackTotalSets: Int? = nil
    ) -> StartTrainingOverview {
        var level: [String: Double] = [:]
        var primarySet = Set<String>()
        for p in chosenParts where p != "有氧" {
            primarySet.insert(p)
            level[p] = 1.0
        }
        var assistSet = Set<String>()
        var setsSum = 0

        for item in items {
            let lookup = item.rawName.isEmpty ? item.displayName : item.rawName
            if let lib = ExerciseLib.find(lookup) {
                if primarySet.isEmpty, lib.part != "有氧" {
                    primarySet.insert(lib.part)
                    level[lib.part] = 1.0
                }
                for ap in lib.assist where !primarySet.contains(ap) {
                    assistSet.insert(ap)
                    level[ap] = max(level[ap] ?? 0, 0.35)
                }
            } else if primarySet.isEmpty, let p = Parts.of(lookup), p != "有氧" {
                primarySet.insert(p)
                level[p] = 1.0
            }
            setsSum += item.setCount ?? 0
        }

        let totalSets = setsSum > 0 ? setsSum : (fallbackTotalSets ?? items.count * 3)
        let orderedPrimary = Parts.all.filter { primarySet.contains($0) }
        let orderedAssist = Parts.all.filter { assistSet.contains($0) }
        return StartTrainingOverview(
            primaryParts: orderedPrimary,
            assistParts: orderedAssist,
            partLevel: level,
            exerciseCount: items.count,
            totalSets: totalSets,
            estimatedMinutes: max(15, totalSets * 4)
        )
    }
}

struct StartTrainingView: View {
    let card: HeroCardView
    let onEditCycle: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showManualParts = false
    @State private var infoEx: LibEx? = nil

    private var banner: HeroTopBannerView { card.banner }
    private var showingParts: Bool { !card.templateMode || showManualParts || card.manualPicked }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if card.cycleOn {
                    dayStripCard
                } else {
                    partsCard
                }
                if !card.chosenParts.isEmpty || !card.ideaItems.isEmpty {
                    overviewCard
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
        .sheet(item: $infoEx) { ex in
            ExerciseInfoSheet(ex: ex)
        }
        .trackPerfPage("开始训练")
    }

    // MARK: 我的训练：一排紧凑小格（超过 4 天可横向滚动）

    private var gridIndices: [Int] {
        card.orderedCycleIndices.filter { $0 >= 0 && $0 < card.cycleSteps.count }.sorted()
    }

    private var dayStripCard: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(String(localized: "Pick a day, then tap Start below"))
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
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -10)
                    .accessibilityIdentifier("homeToggleManualPartsButton")
                }
            }

            if gridIndices.count <= 4 {
                HStack(spacing: 8) {
                    ForEach(gridIndices, id: \.self) { k in
                        dayCell(k, fixedWidth: nil)
                    }
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(gridIndices, id: \.self) { k in
                                dayCell(k, fixedWidth: 88)
                                    .id(k)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .onAppear {
                        if gridIndices.contains(card.cycleIndex) {
                            proxy.scrollTo(card.cycleIndex, anchor: .center)
                        }
                    }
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

    private func dayCell(_ k: Int, fixedWidth: CGFloat?) -> some View {
        let dark = (colorScheme == .dark)
        let on = (k == card.cycleIndex)
        let isToday = (card.todayCycleIndex == k)
        let steps = card.cycleSteps[k]
        let dayLabel = card.cycleWeekly
            ? Cycle.weekdayName(k, isChinese: card.isChinese)
            : (card.isChinese ? "第\(k + 1)天" : "Day \(k + 1)")
        let partTitle = steps.isEmpty
            ? String(localized: "Rest Day")
            : HomeView.partNamesJoined(steps, separator: "·", isChinese: card.isChinese)
        let cellShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return Button {
            Haptic.tap()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                showManualParts = false
                card.onSelectCycle(k)
            }
        } label: {
            VStack(alignment: .center, spacing: 4) {
                HStack(spacing: 3) {
                    Text(dayLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(on ? Theme.accent : Color.secondary)
                    if isToday {
                        Circle()
                            .fill(on ? Theme.accent : Color.secondary)
                            .frame(width: 5, height: 5)
                    }
                }
                .lineLimit(1)

                Text(partTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(on ? Theme.accent : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
            .frame(width: fixedWidth, height: 60)
            .background {
                cellShape
                    .fill(on ? Theme.accent.opacity(dark ? 0.16 : 0.08) : HomeChipColor.surface)
                    .overlay(
                        cellShape.strokeBorder(
                            on ? Theme.accent : Color.primary.opacity(dark ? 0.08 : 0.05),
                            lineWidth: on ? 1.8 : 0.5
                        )
                    )
            }
            .contentShape(cellShape)
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("cycleDayCard_\(k)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 选中那天的概览（左侧部位+组数+时长+主辅肌群，右侧正背面双肌群图）

    private var overviewCard: some View {
        let isZh = card.isChinese
        let fallbackSets = card.cycleDaySummaries[card.cycleIndex]?.sets
        let ov = StartTrainingOverview.build(
            chosenParts: card.chosenParts,
            items: card.ideaItems,
            fallbackTotalSets: (fallbackSets ?? 0) > 0 ? fallbackSets : nil
        )
        let titleText = card.chosenParts.isEmpty
            ? String(localized: "Rest Day")
            : HomeView.partNamesJoined(card.chosenParts, separator: " + ", isChinese: isZh)
        let primaryText = ov.primaryParts.isEmpty
            ? "—"
            : HomeView.partNamesJoined(ov.primaryParts, separator: "、", isChinese: isZh)
        let assistText = ov.assistParts.isEmpty
            ? nil
            : HomeView.partNamesJoined(ov.assistParts, separator: "、", isChinese: isZh)

        return GlassCard(cornerRadius: 28, padding: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(titleText)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if ov.exerciseCount > 0 {
                        Text(
                            isZh
                                ? "\(ov.exerciseCount) 个动作 · \(ov.totalSets) 组 · 约 \(ov.estimatedMinutes) 分钟"
                                : "\(ov.exerciseCount) exercises · \(ov.totalSets) sets · ~\(ov.estimatedMinutes) min"
                        )
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(String(localized: "Primary"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                            Text(primaryText)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let assistText {
                            HStack(spacing: 6) {
                                Text(String(localized: "Secondary"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(assistText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    BodyFigure(back: false) { p in ov.partLevel[p] ?? 0 }
                        .frame(width: 44, height: 84)
                    BodyFigure(back: true) { p in ov.partLevel[p] ?? 0 }
                        .frame(width: 44, height: 84)
                }
            }
        }
        .accessibilityIdentifier("startTrainingOverviewCard")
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
                exerciseRow(item)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidCardSurface(in: shape)
        .accessibilityIdentifier("startTrainingExerciseList")
    }

    /// 开始训练页动作行右侧文案：计时动作目标显示时长，没练过的动作显示「还没练过」
    static func exerciseRightCopy(
        for item: IdeaRowItem,
        isChinese: Bool = AppLang.isChinese
    ) -> (target: String?, last: String) {
        let lookupName = item.rawName.isEmpty ? item.displayName : item.rawName
        let isTimed = TimedExercise.isTimed(lookupName)
        let isCardio = Parts.of(lookupName) == "有氧"

        let targetLine: String? = item.targetReps.flatMap { raw -> String? in
            let reps = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reps.isEmpty else { return nil }
            if isTimed {
                if let sec = SetRow.total(reps), sec > 0 {
                    return TimedExercise.text(sec)
                }
                return reps
            }
            return isChinese ? "\(reps) 次" : "\(reps) reps"
        }

        let lastLine: String = {
            if let lastOnly = item.lastOnlyText, !lastOnly.isEmpty {
                return lastOnly
            }
            if isCardio, let last = item.lastText, !last.isEmpty {
                return last
            }
            return isChinese ? "还没练过" : String(localized: "Not trained yet")
        }()

        return (targetLine, lastLine)
    }

    @ViewBuilder
    private func exerciseRow(_ item: IdeaRowItem) -> some View {
        let isZh = card.isChinese
        let lookupName = item.rawName.isEmpty ? item.displayName : item.rawName
        let lib = ExerciseLib.find(lookupName)
        let partName: String? = (lib?.part ?? Parts.of(lookupName)).map { DataVocab.part($0) }
        let equipName: String? = lib.map { isZh ? $0.equip : $0.enEquip }
        let setsTag: String? = item.setCount.map { isZh ? "\($0) 组" : "\($0) sets" }
        let tags: [String] = [setsTag, partName, equipName].compactMap { $0 }.filter { !$0.isEmpty }
        let rightCopy = Self.exerciseRightCopy(for: item, isChinese: isZh)
        let targetLine = rightCopy.target
        let lastLine = rightCopy.last

        Button {
            if let lib {
                Haptic.tap()
                infoEx = lib
            }
        } label: {
            HStack(spacing: 12) {
                if let lib, let motion = ExerciseMotionLib.motion(for: lib) {
                    ExerciseThumb(motion: motion)
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    let initial = (lib?.part ?? Parts.of(lookupName))
                        .map { String(DataVocab.part($0).prefix(1)) }
                        ?? String(item.displayName.prefix(1))
                    Text(initial)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 54, height: 54)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(HomeChipColor.surface))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if !tags.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(tags, id: \.self) { t in
                                Text(t)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(HomeChipColor.surface))
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 3) {
                    if let targetLine {
                        Text(targetLine)
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(lastLine)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(lib == nil)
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
