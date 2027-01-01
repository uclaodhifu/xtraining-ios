import SwiftUI

// MARK: - 5. 饮食目标页（对照 diet-v4-goal.png：训练日/休息日分开 + 本周 7 柱图 + 四档目标 + 蛋白/碳水脂肪）

struct DietGoalView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var draft: DietGoal = DietGoal()
    @State private var initialized = false
    @State private var editingTarget: EditTarget? = nil
    @State private var editInputText: String = ""

    private enum EditTarget: Identifiable {
        case baseKcal
        case tier(DietTrainingTier)
        case protein
        case carbFat

        var id: String {
            switch self {
            case .baseKcal: return "base"
            case .tier(let t): return "tier_\(t.rawValue)"
            case .protein: return "protein"
            case .carbFat: return "carbFat"
            }
        }
    }

    private struct WeekBarDay: Identifiable {
        let id: String
        let day: String
        let weekdayLabel: String
        let kcal: Double
        let isTraining: Bool
        let isToday: Bool
    }

    private var weekDays: [WeekBarDay] {
        let todayStr = store.todayProvider()
        let todayDate = Day.date(todayStr)
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        let weekStart = cal.dateInterval(of: .weekOfYear, for: todayDate)?.start ?? todayDate
        let zhLabels = ["一", "二", "三", "四", "五", "六", "日"]
        let enLabels = ["M", "T", "W", "T", "F", "S", "S"]

        return (0..<7).map { offset in
            let d = cal.date(byAdding: .day, value: offset, to: weekStart) ?? todayDate
            let dayStr = Day.str(d)
            let parts = store.trainingParts(on: dayStr)
            let tier = DietTrainingTier.tier(for: parts)
            let kcal = draft.splitByTraining ? draft.kcal(for: tier) : draft.kcal
            return WeekBarDay(
                id: dayStr,
                day: dayStr,
                weekdayLabel: AppLang.isChinese ? zhLabels[offset] : enLabels[offset],
                kcal: kcal,
                isTraining: tier != .rest,
                isToday: dayStr == todayStr
            )
        }
    }

    private var weeklyAverageKcal: Int {
        guard draft.splitByTraining else { return Int(draft.kcal.rounded()) }
        let anchor = store.todayProvider()
        var sum = 0.0
        for back in 0..<28 {
            let d = Day.add(anchor, -back)
            let tier = DietTrainingTier.tier(for: store.trainingParts(on: d))
            sum += draft.kcal(for: tier)
        }
        return Int((sum / 28.0).rounded())
    }

    private var effectiveProtein: Int {
        Int(draft.effectiveProteinGoal(latestWeightKg: store.latestWeightKg).rounded())
    }

    private var proteinFormulaSubtitle: String {
        if let manual = draft.protein, manual > 0 {
            return AppLang.isChinese ? "已手动设定，每天一样" : "Manual target, same every day"
        }
        if let kg = store.latestWeightKg, kg > 0 {
            let kgStr = kg == kg.rounded() ? "\(Int(kg.rounded()))" : DietFmt.oneDecimal(kg)
            return AppLang.isChinese ? "体重 \(kgStr) kg × 1.6，每天一样" : "\(kgStr) kg × 1.6, same daily"
        }
        return AppLang.isChinese ? "默认 120 g，每天一样" : "Default 120 g, same daily"
    }

    private var carbFatValueLabel: String {
        if draft.carb == nil && draft.fat == nil {
            return AppLang.isChinese ? "自动" : "Auto"
        }
        let cStr = draft.carb.map { "\(Int($0.rounded()))" } ?? (AppLang.isChinese ? "自动" : "Auto")
        let fStr = draft.fat.map { "\(Int($0.rounded()))" } ?? (AppLang.isChinese ? "自动" : "Auto")
        return AppLang.isChinese ? "碳 \(cStr) · 脂 \(fStr)" : "C \(cStr) · F \(fStr)"
    }

    var body: some View {
        ZStack {
            DietAmbientBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    topBar
                    headerBlock
                    splitToggleCard

                    if draft.splitByTraining {
                        weeklyChartCard
                        tierListCard
                    } else {
                        singleKcalCard
                    }

                    macrosCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 36)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .trackPerfPage("饮食-目标")
        .onAppear {
            guard !initialized else { return }
            initialized = true
            draft = store.dietGoal
            if draft.splitByTraining {
                draft.populateSplitDefaultsIfNeeded()
            }
        }
        .sheet(item: $editingTarget) { target in
            DietGoalValueEditorSheet(
                draft: $draft,
                mode: editorMode(for: target),
                latestWeightKg: store.latestWeightKg
            )
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - 顶栏与标题

    private var topBar: some View {
        HStack {
            GlassCircleButton(systemName: "chevron.left", size: 40, iconSize: 16) {
                Haptic.tap()
                dismiss()
            }
            .accessibilityIdentifier("dietGoalBackButton")

            Spacer()

            GlassCapsuleButton(
                AppLang.isChinese ? "完成" : "Done",
                tint: HomeChipColor.nutrition,
                weight: .semibold,
                height: 40,
                horizontalPadding: 18
            ) {
                Haptic.success()
                store.dietGoal = draft
                dismiss()
            }
            .accessibilityIdentifier("dietGoalDoneButton")
        }
    }

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: AppLang.isChinese
                ? "一周平均 \(weeklyAverageKcal) kcal"
                : "Weekly avg \(weeklyAverageKcal) kcal")
            .font(.system(size: 14, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)

            Text(AppLang.isChinese ? "饮食目标" : "Diet Goals")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.primary)
        }
        .padding(.top, 2)
    }

    // MARK: - 训练日/休息日分开开关卡

    private var splitToggleCard: some View {
        DietCard(cornerRadius: 28, padding: 18) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLang.isChinese ? "训练日和休息日分开" : "Split Training & Rest Days")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(AppLang.isChinese ? "按当天练的部位自动加减" : "Auto-adjust calories by body parts trained")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(
                    get: { draft.splitByTraining },
                    set: { enabled in
                        Haptic.tap()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
                            draft.splitByTraining = enabled
                            if enabled {
                                draft.populateSplitDefaultsIfNeeded()
                            }
                        }
                    }
                ))
                .labelsHidden()
                .tint(HomeChipColor.nutrition)
                .accessibilityIdentifier("dietGoalSplitToggle")
            }
        }
    }

    // MARK: - 本周 7 柱图卡

    private var weeklyChartCard: some View {
        let days = weekDays
        let maxK = max(1, days.map(\.kcal).max() ?? 2500)
        let minK = days.map(\.kcal).min() ?? 1800
        let span = max(400, maxK - minK * 0.72)

        return DietCard(cornerRadius: 28, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(AppLang.isChinese ? "本周" : "This Week")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(verbatim: "kcal")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(days) { item in
                        let ratio = max(0.35, min(1.0, (item.kcal - minK * 0.72) / span))
                        let barH = CGFloat(ratio) * 102
                        VStack(spacing: 6) {
                            Text(verbatim: "\(Int(item.kcal.rounded()))")
                                .font(.system(size: 12, weight: item.isToday ? .bold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(item.isToday ? .primary : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(
                                        item.isTraining
                                            ? AnyShapeStyle(DietPalette.barGradient(scheme))
                                            : AnyShapeStyle(scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                                    )
                                    .frame(height: barH)
                            }
                            .padding(item.isToday ? 3 : 0)
                            .overlay {
                                if item.isToday {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(HomeChipColor.nutrition, lineWidth: 2)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 110, alignment: .bottom)

                            Text(item.weekdayLabel)
                                .font(.system(size: 13, weight: item.isToday ? .bold : .medium))
                                .foregroundStyle(item.isToday ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    // MARK: - 四档热量卡

    private var tierListCard: some View {
        let tiers: [DietTrainingTier] = [.legBack, .upper, .cardio, .rest]
        return DietCard(cornerRadius: 28, padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(tiers.enumerated()), id: \.element.rawValue) { idx, tier in
                    if idx > 0 { GlassDivider(inset: 18) }
                    Button {
                        Haptic.tap()
                        editingTarget = .tier(tier)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tier.title)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.primary)
                                if let sub = tier.subtitle {
                                    Text(sub)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(verbatim: "\(Int(draft.kcal(for: tier).rounded()))")
                                    .font(.system(size: 19, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Text(verbatim: "kcal")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dietGoalTier_\(tier.rawValue)")
                }
            }
        }
    }

    // MARK: - 未分开时的单热量目标卡

    private var singleKcalCard: some View {
        DietCard(cornerRadius: 28, padding: 0) {
            Button {
                Haptic.tap()
                editingTarget = .baseKcal
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppLang.isChinese ? "每日热量目标" : "Daily Calorie Target")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(AppLang.isChinese ? "每天使用同一热量目标" : "Same target every day")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: "\(Int(draft.kcal.rounded()))")
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Text(verbatim: "kcal")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 蛋白质 & 碳水脂肪卡

    private var macrosCard: some View {
        DietCard(cornerRadius: 28, padding: 0) {
            VStack(spacing: 0) {
                Button {
                    Haptic.tap()
                    editingTarget = .protein
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppLang.isChinese ? "蛋白质" : "Protein")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(proteinFormulaSubtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(effectiveProtein)")
                                .font(.system(size: 19, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                            Text(verbatim: "g")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                GlassDivider(inset: 18)

                Button {
                    Haptic.tap()
                    editingTarget = .carbFat
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppLang.isChinese ? "碳水、脂肪" : "Carbs & Fat")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(AppLang.isChinese ? "跟着当天热量变" : "Scales with daily calories")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(carbFatValueLabel)
                            .font(.system(size: 16, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func editorMode(for target: EditTarget) -> DietGoalValueEditorSheet.Mode {
        switch target {
        case .baseKcal: return .baseKcal
        case .tier(let t): return .tier(t)
        case .protein: return .protein
        case .carbFat: return .carbFat
        }
    }
}

// MARK: - 目标数字编辑弹窗

private struct DietGoalValueEditorSheet: View {
    enum Mode {
        case baseKcal
        case tier(DietTrainingTier)
        case protein
        case carbFat
    }

    @Environment(\.dismiss) private var dismiss
    @Binding var draft: DietGoal
    let mode: Mode
    let latestWeightKg: Double?

    @State private var primaryText: String = ""
    @State private var secondaryText: String = ""
    @FocusState private var focused: Bool

    private var title: String {
        switch mode {
        case .baseKcal: return AppLang.isChinese ? "每日热量目标" : "Daily Calories"
        case .tier(let t): return t.title
        case .protein: return AppLang.isChinese ? "蛋白质目标" : "Protein Target"
        case .carbFat: return AppLang.isChinese ? "碳水、脂肪" : "Carbs & Fat"
        }
    }

    var body: some View {
        ZStack {
            DietAmbientBackground()
            VStack(spacing: 16) {
                HStack {
                    GlassCircleButton(systemName: "xmark", size: 38, iconSize: 14) { dismiss() }
                    Spacer()
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Color.clear.frame(width: 38, height: 38)
                }

                DietCard(cornerRadius: 24, padding: 0) {
                    VStack(spacing: 0) {
                        switch mode {
                        case .baseKcal, .tier:
                            numberRow(
                                label: AppLang.isChinese ? "目标热量" : "Target",
                                unit: "kcal",
                                placeholder: "2200",
                                text: $primaryText
                            )
                            .focused($focused)
                        case .protein:
                            numberRow(
                                label: AppLang.isChinese ? "每天蛋白质（留空自动）" : "Daily Protein (blank = auto)",
                                unit: "g",
                                placeholder: "\(Int(DietGoal().effectiveProteinGoal(latestWeightKg: latestWeightKg).rounded()))",
                                text: $primaryText
                            )
                            .focused($focused)
                        case .carbFat:
                            numberRow(
                                label: AppLang.isChinese ? "碳水（留空自动）" : "Carbs (blank = auto)",
                                unit: "g",
                                placeholder: AppLang.isChinese ? "自动" : "Auto",
                                text: $primaryText
                            )
                            .focused($focused)
                            GlassDivider(inset: 16)
                            numberRow(
                                label: AppLang.isChinese ? "脂肪（留空自动）" : "Fat (blank = auto)",
                                unit: "g",
                                placeholder: AppLang.isChinese ? "自动" : "Auto",
                                text: $secondaryText
                            )
                        }
                    }
                }

                if case .protein = mode {
                    Button {
                        Haptic.tap()
                        draft.protein = nil
                        dismiss()
                    } label: {
                        Text(AppLang.isChinese ? "恢复自动（按体重 × 1.6）" : "Reset to Auto (weight × 1.6)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(HomeChipColor.nutrition)
                    }
                    .buttonStyle(.plain)
                } else if case .carbFat = mode {
                    Button {
                        Haptic.tap()
                        draft.carb = nil
                        draft.fat = nil
                        dismiss()
                    } label: {
                        Text(AppLang.isChinese ? "全部恢复自动（脂肪 25%，其余给碳水）" : "Reset Both to Auto")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(HomeChipColor.nutrition)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                DietAccentPillButton(title: AppLang.isChinese ? "保存" : "Save") {
                    applyAndDismiss()
                }
            }
            .padding(16)
        }
        .onAppear {
            switch mode {
            case .baseKcal:
                primaryText = "\(Int(draft.kcal.rounded()))"
            case .tier(let t):
                primaryText = "\(Int(draft.kcal(for: t).rounded()))"
            case .protein:
                primaryText = draft.protein.map { "\(Int($0.rounded()))" } ?? ""
            case .carbFat:
                primaryText = draft.carb.map { "\(Int($0.rounded()))" } ?? ""
                secondaryText = draft.fat.map { "\(Int($0.rounded()))" } ?? ""
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { focused = true }
        }
    }

    private func numberRow(label: String, unit: String, placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(.primary)
            Spacer()
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 18, weight: .semibold))
                .monospacedDigit()
                .frame(width: 96)
            Text(unit)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
    }

    private func applyAndDismiss() {
        Haptic.success()
        switch mode {
        case .baseKcal:
            if let v = DietNumberParse.parse(primaryText), v >= 800 {
                draft.kcal = v.rounded()
            }
        case .tier(let t):
            if let v = DietNumberParse.parse(primaryText), v >= 800 {
                draft.setKcal(v, for: t)
            }
        case .protein:
            let trimmed = primaryText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                draft.protein = nil
            } else if let v = DietNumberParse.parse(trimmed), v > 0 {
                draft.protein = v.rounded()
            }
        case .carbFat:
            let cTrim = primaryText.trimmingCharacters(in: .whitespacesAndNewlines)
            let fTrim = secondaryText.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.carb = cTrim.isEmpty ? nil : DietNumberParse.parse(cTrim).map { max(0, $0.rounded()) }
            draft.fat = fTrim.isEmpty ? nil : DietNumberParse.parse(fTrim).map { max(0, $0.rounded()) }
        }
        dismiss()
    }
}
