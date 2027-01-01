import SwiftUI

struct HomeTodoItem: Equatable, Identifiable {
    enum Kind: Equatable {
        case supplement(UUID)
        case protein
        case water
        case steps
    }

    let kind: Kind
    let title: String
    let detail: String
    var id: String
}

/// 首页「今天还差」纯计算逻辑（不直接依赖 SwiftUI，便于单元测试）
enum HomeTodo {
    struct Output: Equatable {
        let items: [HomeTodoItem]
        let completedCount: Int
        let totalCount: Int
    }

    static func items(
        phase: HomePhase,
        waterML: Double,
        waterGoalML: Double = HabitStore.waterGoalML,
        proteinG: Double,
        proteinGoalG: Double,
        steps: Double,
        stepGoal: Double,
        supplements: [Supplement],
        intakeStatuses: [UUID: IntakeLog.Status],
        reminderMinutes: [Supplement.Slot: Int],
        nowMinutes: Int,
        hiddenHabits: Set<HabitKind>,
        dietEnabled: Bool = FeatureFlags.diet,
        healthLabEnabled: Bool = FeatureFlags.healthLab,
        isChinese: Bool = AppLang.isChinese
    ) -> [HomeTodoItem] {
        evaluate(
            phase: phase,
            waterML: waterML,
            waterGoalML: waterGoalML,
            proteinG: proteinG,
            proteinGoalG: proteinGoalG,
            steps: steps,
            stepGoal: stepGoal,
            supplements: supplements,
            intakeStatuses: intakeStatuses,
            reminderMinutes: reminderMinutes,
            nowMinutes: nowMinutes,
            hiddenHabits: hiddenHabits,
            dietEnabled: dietEnabled,
            healthLabEnabled: healthLabEnabled,
            isChinese: isChinese
        ).items
    }

    static func evaluate(
        phase: HomePhase,
        waterML: Double,
        waterGoalML: Double = HabitStore.waterGoalML,
        proteinG: Double,
        proteinGoalG: Double,
        steps: Double,
        stepGoal: Double,
        supplements: [Supplement],
        intakeStatuses: [UUID: IntakeLog.Status],
        reminderMinutes: [Supplement.Slot: Int],
        nowMinutes: Int,
        hiddenHabits: Set<HabitKind>,
        dietEnabled: Bool = FeatureFlags.diet,
        healthLabEnabled: Bool = FeatureFlags.healthLab,
        isChinese: Bool = AppLang.isChinese
    ) -> Output {
        var dueRegularSupps: [HomeTodoItem] = []
        var postWorkoutSupps: [HomeTodoItem] = []
        var completedCount = 0
        var totalCount = 0

        if healthLabEnabled {
            for s in supplements where s.active {
                let status = intakeStatuses[s.id]
                if status == .taken {
                    completedCount += 1
                    totalCount += 1
                    continue
                }
                if status == .skipped {
                    totalCount += 1
                    continue
                }
                if s.slot == .postWorkout {
                    totalCount += 1
                    let detail = isChinese ? "\(s.slot.shortTitle) · \(s.doseText)" : "\(s.slot.shortTitle) · \(s.doseText)"
                    postWorkoutSupps.append(HomeTodoItem(
                        kind: .supplement(s.id),
                        title: s.name,
                        detail: detail,
                        id: "supp-\(s.id.uuidString)"
                    ))
                } else {
                    let slotMin = reminderMinutes[s.slot] ?? defaultMinutes(for: s.slot)
                    if let slotMin, nowMinutes >= slotMin {
                        totalCount += 1
                        let detail = isChinese ? "\(s.slot.shortTitle) · \(s.doseText)" : "\(s.slot.shortTitle) · \(s.doseText)"
                        dueRegularSupps.append(HomeTodoItem(
                            kind: .supplement(s.id),
                            title: s.name,
                            detail: detail,
                            id: "supp-\(s.id.uuidString)"
                        ))
                    }
                }
            }
        }

        var waterItem: HomeTodoItem? = nil
        if !hiddenHabits.contains(.water) {
            totalCount += 1
            if waterML >= waterGoalML {
                completedCount += 1
            } else {
                let cupsLeft = max(1, Int(ceil((waterGoalML - waterML) / 250.0)))
                let title = isChinese ? "喝水 \(cupsLeft) 杯" : "Water · \(cupsLeft) cups"
                let detail = "\(Int(waterML.rounded())) / \(Int(waterGoalML.rounded())) ml"
                waterItem = HomeTodoItem(kind: .water, title: title, detail: detail, id: "water")
            }
        }

        var proteinItem: HomeTodoItem? = nil
        if dietEnabled && !hiddenHabits.contains(.protein) {
            totalCount += 1
            let goal = max(1, proteinGoalG)
            if proteinG >= goal {
                completedCount += 1
            } else {
                let left = max(1, Int((goal - proteinG).rounded()))
                let title = isChinese ? "蛋白质 \(left) g" : "Protein · \(left) g"
                let detail = "\(Int(proteinG.rounded())) / \(Int(goal.rounded())) g"
                proteinItem = HomeTodoItem(kind: .protein, title: title, detail: detail, id: "protein")
            }
        }

        var stepsItem: HomeTodoItem? = nil
        if !hiddenHabits.contains(.steps) {
            totalCount += 1
            let goal = max(1, stepGoal)
            if steps >= goal {
                completedCount += 1
            } else {
                let left = max(1, Int((goal - steps).rounded()))
                let leftStr = Health.formatIntWithCommas(left)
                let title = isChinese ? "步数 \(leftStr) 步" : "\(leftStr) steps left"
                let curStr = Health.formatIntWithCommas(Int(steps.rounded()))
                let goalStr = Health.formatIntWithCommas(Int(goal.rounded()))
                stepsItem = HomeTodoItem(kind: .steps, title: title, detail: "\(curStr) / \(goalStr)", id: "steps")
            }
        }

        var ordered: [HomeTodoItem] = []
        if phase == .after {
            // 练完：练后补剂 → 蛋白质 → 喝水 → 其他到点补剂 → 步数
            ordered.append(contentsOf: postWorkoutSupps)
            if let proteinItem { ordered.append(proteinItem) }
            if let waterItem { ordered.append(waterItem) }
            ordered.append(contentsOf: dueRegularSupps)
            if let stepsItem { ordered.append(stepsItem) }
        } else {
            // 练之前：到点的补剂 → 喝水 → 蛋白质 → 练后补剂 → 步数
            ordered.append(contentsOf: dueRegularSupps)
            if let waterItem { ordered.append(waterItem) }
            if let proteinItem { ordered.append(proteinItem) }
            ordered.append(contentsOf: postWorkoutSupps)
            if let stepsItem { ordered.append(stepsItem) }
        }

        return Output(
            items: Array(ordered.prefix(3)),
            completedCount: completedCount,
            totalCount: totalCount
        )
    }

    private static func defaultMinutes(for slot: Supplement.Slot) -> Int? {
        guard let hm = slot.defaultHourMinute else { return nil }
        return hm.hour * 60 + hm.minute
    }
}

/// 首页「今天还差」卡片：外壳用 HomeChipGroup，行间 0.5pt 分隔线，不套嵌套小卡
struct HomeTodoCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var habits = HabitStore.shared
    @ObservedObject private var health = Health.shared
    @Environment(\.colorScheme) private var scheme

    let phase: HomePhase
    let onOpenDiet: () -> Void
    let onScrollToHabits: () -> Void
    let onShowUndo: (UndoItem, Bool) -> Void
    /// 长按「+ 一杯」选容量时告诉外面一声，免得同时触发整张卡的长按
    var onWaterHold: () -> Void = {}

    @State private var completingIDs: Set<String> = []
    @State private var showWaterPicker = false
    @State private var showCustomWaterAlert = false
    @State private var customWaterText = ""

    private func buildOutput(isZh: Bool) -> HomeTodo.Output {
        let today = Day.today
        let waterML = habits.todayWaterML(day: today)
        let appProtein = store.dietToday.protein
        let proteinG = DemoMode.active
            ? max(appProtein, 116)
            : (appProtein > 0 ? appProtein : habits.healthSnapshot.dietaryProteinG)
        let proteinGoal = max(60, store.dietTarget(on: today).protein)
        let stepsVal = DemoMode.active ? 6820 : (health.todaySteps ?? 0)
        let stepGoal = Double(max(1, health.stepGoal))

        var statuses: [UUID: IntakeLog.Status] = [:]
        for s in store.supplements where s.active {
            if let st = store.intakeStatus(for: s.id, on: today) {
                statuses[s.id] = st
            }
        }
        var reminderMap: [Supplement.Slot: Int] = [:]
        for slot in Supplement.Slot.allCases {
            if let mins = store.supplementReminders.minutes(for: slot) {
                reminderMap[slot] = mins
            }
        }
        let nowComps = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMinutes = DemoMode.active ? 15 * 60 : ((nowComps.hour ?? 12) * 60 + (nowComps.minute ?? 0))

        return HomeTodo.evaluate(
            phase: phase,
            waterML: waterML,
            proteinG: proteinG,
            proteinGoalG: proteinGoal,
            steps: stepsVal,
            stepGoal: stepGoal,
            supplements: store.supplements,
            intakeStatuses: statuses,
            reminderMinutes: reminderMap,
            nowMinutes: nowMinutes,
            hiddenHabits: habits.hidden,
            isChinese: isZh
        )
    }

    var body: some View {
        let isZh = AppLang.isChinese
        let output = buildOutput(isZh: isZh)

        let headerTitle: String = phase == .after
            ? String(localized: "Post-Workout Checklist")
            : String(localized: "Left Today")
        let actionText: String = isZh
            ? "已完成 \(output.completedCount) 项"
            : String(localized: "\(output.completedCount) done")

        HomeChipGroup(
            title: headerTitle,
            actionTitle: actionText,
            action: onScrollToHabits,
            actionIdentifier: "homeTodoHabitsAction"
        ) {
            if output.items.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(HomeChipColor.nutrition)
                    Text(String(localized: "All done for today"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(output.items.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(scheme == .dark ? 0.10 : 0.07))
                                .frame(height: 0.5)
                                .padding(.vertical, 10)
                        }
                        todoRow(item, isZh: isZh)
                    }
                }
            }
        }
        .accessibilityIdentifier("homeTodoCard")
        .sheet(isPresented: $showWaterPicker) {
            WaterQuickPickerSheet(
                lastML: habits.lastWaterML,
                onPick: { ml in
                    showWaterPicker = false
                    logWaterWithUndo(ml: ml)
                },
                onCustom: {
                    showWaterPicker = false
                    customWaterText = ""
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        showCustomWaterAlert = true
                    }
                }
            )
            .presentationDetents([.height(WaterQuickPickerSheet.height)])
        }
        .alert(isZh ? "自定义喝水量" : "Custom Water", isPresented: $showCustomWaterAlert) {
            TextField(isZh ? "输入毫升数（如 350）" : "Milliliters (e.g. 350)", text: $customWaterText)
                .keyboardType(.numberPad)
            Button(isZh ? "取消" : "Cancel", role: .cancel) {}
            Button(isZh ? "记录" : "Log") {
                if let ml = Int(customWaterText.trimmingCharacters(in: .whitespaces)), ml > 0, ml <= 5000 {
                    logWaterWithUndo(ml: ml)
                }
            }
        }
    }

    private func iconAndTint(for kind: HomeTodoItem.Kind) -> (String, Color) {
        switch kind {
        case .water: return ("drop.fill", HomeChipColor.water)
        case .protein: return ("bolt.heart.fill", HomeChipColor.protein)
        case .supplement: return ("pills.fill", HomeChipColor.medication)
        case .steps: return ("figure.walk", HomeChipColor.activity)
        }
    }

    @ViewBuilder
    private func todoRow(_ item: HomeTodoItem, isZh: Bool) -> some View {
        let (symbol, tint) = iconAndTint(for: item.kind)
        let isCompleting = completingIDs.contains(item.id)

        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.opacity(scheme == .dark ? 0.18 : 0.12)))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isCompleting ? Color.secondary : Color.primary)
                    .strikethrough(isCompleting, color: .secondary)
                    .lineLimit(1)
                Text(item.detail)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            switch item.kind {
            case .water:
                capsuleButton(title: String(localized: "+1 Cup"), tint: HomeChipColor.water) {
                    logWaterWithUndo(ml: 250)
                }
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                        Haptic.tap(.medium)
                        onWaterHold()
                        showWaterPicker = true
                    }
                )
                .anchorPreference(key: WaterDropKey.self, value: .center) { [.from: $0] }
                .accessibilityIdentifier("homeTodoWaterButton")

            case .protein:
                capsuleButton(title: String(localized: "Log Meal"), tint: HomeChipColor.nutrition) {
                    Haptic.tap()
                    onOpenDiet()
                }
                .accessibilityIdentifier("homeTodoProteinButton")

            case .supplement(let suppID):
                Button {
                    guard !isCompleting else { return }
                    takeSupplementWithUndo(item: item, supplementID: suppID)
                } label: {
                    ZStack {
                        if isCompleting {
                            Circle().fill(tint)
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        } else {
                            Circle()
                                .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.28 : 0.22), lineWidth: 1.6)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .padding(.vertical, -8)
                .padding(.trailing, -8)
                .accessibilityLabel(isZh ? "打卡 \(item.title)" : "Take \(item.title)")

            case .steps:
                EmptyView()
            }
        }
        .opacity(isCompleting ? 0.65 : 1)
    }

    private func capsuleButton(title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TintPillLabel(title: title, tint: tint, height: 34, fontSize: 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .padding(.vertical, -5)
    }

    private func logWaterWithUndo(ml: Int) {
        let day = Day.today
        // 先把上一杯未撤销的水量写进 Apple 健康，再记新的一杯（延迟写入），避免连续点两杯再撤销时把第二杯也写进健康
        let hit = habits.logWaterWithPendingFlush(ml: ml, day: day)
        if hit { Haptic.success() } else { Haptic.tap(.medium) }
        let msg = AppLang.isChinese ? "已记录喝水 \(ml) ml" : "Logged \(ml) ml water"
        onShowUndo(UndoItem(message: msg) {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                habits.removeWater(ml: ml, day: day)
            }
        }, true)
    }

    private func takeSupplementWithUndo(item: HomeTodoItem, supplementID: UUID) {
        let day = Day.today
        Haptic.tap(.medium)
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
            completingIDs.insert(item.id)
        }
        let msg = AppLang.isChinese ? "已打卡 \(item.title)" : "Logged \(item.title)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.84)) {
                _ = store.setIntake(for: supplementID, status: .taken, on: day)
                completingIDs.remove(item.id)
            }
            onShowUndo(UndoItem(message: msg) {
                withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                    _ = store.setIntake(for: supplementID, status: nil, on: day)
                }
            }, false)
        }
    }
}
