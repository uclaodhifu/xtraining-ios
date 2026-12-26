import SwiftUI

/// 练完小结纯数据模型（可独立测试）
struct WorkoutSummary: Equatable {
    struct Prev: Equatable {
        let date: String
        let sets: Int
        let volumeKg: Double
        let minutes: Int?
    }

    struct Row: Equatable, Identifiable {
        let id: UUID
        let exerciseName: String
        let displayName: String
        let bestText: String
        var bestSet: SetRow? = nil       // 最好那组，写过笔迹就显示原样
        let deltaText: String?
        let trend: Trend
        let isPR: Bool
    }

    let date: String
    let title: String            // 如「胸，练完了」
    let doneSets: Int
    let totalSets: Int
    let volumeKg: Double
    let minutes: Int?
    let prev: Prev?
    let rows: [Row]
    let partLevel: [String: Double]
    let showBackFigure: Bool

    var prCount: Int { rows.filter(\.isPR).count }

    /// 判断点保存时是否弹出小结：今天 + 今天未标记练完 + 至少一组力量或计时动作按统一口径已完成
    static func shouldPresent(workout: Workout, doneDays: [String], today: String = Day.today) -> Bool {
        guard workout.date == today, !doneDays.contains(today) else { return false }
        return AutoRest.effectiveProgress(in: workout.exercises).done > 0
    }

    static func build(
        workout: Workout,
        history: [Workout],
        now: Date = Date(),
        isChinese: Bool = AppLang.isChinese
    ) -> WorkoutSummary {
        let strengthExercises = workout.exercises.filter { !$0.isCardio }
        var doneSets = 0
        var totalSets = 0
        var volumeKg = 0.0
        var partDoneCount: [String: Int] = [:]
        var partLevel: [String: Double] = [:]

        for ex in strengthExercises {
            totalSets += ex.sets.count
            let completed = AutoRest.completedSets(of: ex, in: workout.exercises)
            doneSets += completed.count
            if !ex.isTimed {
                for s in completed {
                    volumeKg += s.weight * s.reps
                }
            }
            if !completed.isEmpty {
                let mainPart = Parts.of(ex.name) ?? workout.parts.first(where: { $0 != "有氧" })
                if let p = mainPart {
                    partDoneCount[p, default: 0] += completed.count
                    partLevel[p] = 1.0
                }
                if let lib = ExerciseLib.find(DataVocab.englishToChineseExercise[ex.name.lowercased()] ?? ex.name) {
                    for ap in lib.assist {
                        partLevel[ap] = max(partLevel[ap] ?? 0, 0.35)
                    }
                }
            }
        }

        let primaryPart: String? = partDoneCount
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .first?.key
            ?? workout.parts.first(where: { $0 != "有氧" })

        let title: String = {
            if let p = primaryPart {
                let name = DataVocab.part(p)
                return isChinese ? "\(name)，练完了" : "\(name), Done"
            }
            return isChinese ? "今天练完了" : "Workout Done"
        }()

        let endSec = now.timeIntervalSince1970
        let minutes = TodayTraining.minutes(startMs: workout.createdAt, endSec: endSec)

        let olderSorted = history
            .filter { $0.id != workout.id && $0.date < workout.date }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }

        let prevSession: Workout? = {
            guard let p = primaryPart else { return nil }
            return olderSorted.first { $0.parts.contains(p) && !$0.exercises(of: p).isEmpty }
        }()

        let prevSummary: Prev? = prevSession.map { pw in
            let pSets = AutoRest.effectiveProgress(in: pw.exercises).done
            let pVol = AutoRest.effectiveVolumeKg(in: pw.exercises)
            let pMins = TodayTraining.minutes(startMs: pw.createdAt, endSec: pw.editedAt)
            return Prev(date: pw.date, sets: pSets, volumeKg: pVol, minutes: pMins)
        }

        var rows: [Row] = []
        for ex in strengthExercises {
            let completed = AutoRest.completedSets(of: ex, in: workout.exercises)
            guard !completed.isEmpty else { continue }
            let exLb = WU.lb(for: ex.name)
            let exUnit = WU.symbol(for: ex.name)
            let prevExSets: [SetRow]? = olderSorted.compactMap { oldW in
                guard let pe = oldW.exercises.first(where: { $0.name == ex.name }) else { return nil }
                let done = AutoRest.completedSets(of: pe, in: oldW.exercises)
                return done.isEmpty ? nil : done
            }.first

            if ex.isTimed {
                let bestSet = completed.max(by: { TimedExercise.seconds(of: $0) < TimedExercise.seconds(of: $1) }) ?? completed[0]
                let bestText = TimedExercise.setLabel(bestSet, inLb: exLb)
                let histBestSec = olderSorted
                    .compactMap { oldW -> Double? in
                        guard let pe = oldW.exercises.first(where: { $0.name == ex.name }) else { return nil }
                        let done = AutoRest.completedSets(of: pe, in: oldW.exercises)
                        let best = TimedExercise.bestSeconds(in: done)
                        return best > 0 ? best : nil
                    }
                    .max()
                if prevExSets == nil {
                    rows.append(Row(
                        id: ex.id,
                        exerciseName: ex.name,
                        displayName: ex.displayName,
                        bestText: bestText,
                        deltaText: isChinese ? "第一次练" : "First time",
                        trend: .none,
                        isPR: false
                    ))
                } else if let d = TimedExercise.deltaDisplay(
                    today: completed,
                    previous: prevExSets,
                    allTimeBestSecondsBeforeToday: histBestSec,
                    isChinese: isChinese
                ) {
                    rows.append(Row(
                        id: ex.id,
                        exerciseName: ex.name,
                        displayName: ex.displayName,
                        bestText: bestText,
                        deltaText: d.isPR ? (isChinese ? "新纪录" : "PR") : d.text,
                        trend: d.trend,
                        isPR: d.isPR
                    ))
                } else {
                    rows.append(Row(
                        id: ex.id,
                        exerciseName: ex.name,
                        displayName: ex.displayName,
                        bestText: bestText,
                        deltaText: isChinese ? "持平" : "Even",
                        trend: .same,
                        isPR: false
                    ))
                }
            } else {
                let bestSet: SetRow = {
                    if let scored = ProgressJudge.best(completed),
                       let match = completed.first(where: { abs($0.weight - scored.weight) < 0.001 && abs($0.reps - scored.reps) < 0.001 }) {
                        return match
                    }
                    return completed.max(by: { $0.weight < $1.weight }) ?? completed[0]
                }()
                let wDisp = WU.displayString(fromStoredKg: bestSet.w, inLb: exLb)
                let bestText: String = {
                    if !wDisp.isEmpty && !bestSet.r.isEmpty {
                        return "\(wDisp) \(exUnit) × \(bestSet.r)"
                    }
                    if !wDisp.isEmpty { return "\(wDisp) \(exUnit)" }
                    return isChinese ? "\(bestSet.r) 次" : "\(bestSet.r) reps"
                }()
                let histBestKg = olderSorted
                    .compactMap { oldW -> Double? in
                        guard let pe = oldW.exercises.first(where: { $0.name == ex.name }) else { return nil }
                        let done = AutoRest.completedSets(of: pe, in: oldW.exercises)
                        let best = Exercise(name: pe.name, sets: done).best
                        return best > 0 ? best : nil
                    }
                    .max()
                if prevExSets == nil {
                    rows.append(Row(
                        id: ex.id,
                        exerciseName: ex.name,
                        displayName: ex.displayName,
                        bestText: bestText,
                        bestSet: bestSet,
                        deltaText: isChinese ? "第一次练" : "First time",
                        trend: .none,
                        isPR: false
                    ))
                } else if let d = TodayTraining.deltaDisplay(
                    today: completed,
                    previous: prevExSets,
                    allTimeBestBeforeToday: histBestKg,
                    inLb: exLb
                ) {
                    let isPR = (d.text == "PR")
                    let trend: Trend = isPR || d.text.hasPrefix("+") || d.text.hasPrefix("↑")
                        ? .up
                        : (d.text.hasPrefix("−") || d.text.hasPrefix("-") || d.text.hasPrefix("↓") ? .down : .same)
                    rows.append(Row(
                        id: ex.id,
                        exerciseName: ex.name,
                        displayName: ex.displayName,
                        bestText: bestText,
                        bestSet: bestSet,
                        deltaText: isPR ? (isChinese ? "新纪录" : "PR") : d.text,
                        trend: trend,
                        isPR: isPR
                    ))
                } else {
                    rows.append(Row(
                        id: ex.id,
                        exerciseName: ex.name,
                        displayName: ex.displayName,
                        bestText: bestText,
                        bestSet: bestSet,
                        deltaText: isChinese ? "持平" : "Even",
                        trend: .same,
                        isPR: false
                    ))
                }
            }
        }

        return WorkoutSummary(
            date: workout.date,
            title: title,
            doneSets: doneSets,
            totalSets: totalSets,
            volumeKg: volumeKg,
            minutes: minutes,
            prev: prevSummary,
            rows: rows,
            partLevel: partLevel,
            showBackFigure: primaryPart == "背"
        )
    }
}

/// 练完小结页（`6-log-new.jpg` 右边）：支持刚练完提交确认和首页只读查看两种模式
struct WorkoutSummaryView: View {
    @Environment(\.colorScheme) private var colorScheme
    let summary: WorkoutSummary
    @Binding var mood: Int?
    @Binding var note: String
    var readOnly: Bool = false
    var onBack: () -> Void
    var onConfirm: () -> Void

    var body: some View {
        let dark = (colorScheme == .dark)
        let isZh = AppLang.isChinese

        VStack(spacing: 0) {
            topBar(dark: dark)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerSection(isZh: isZh)
                    metricsCard(isZh: isZh)
                    if !summary.rows.isEmpty {
                        compareCard(isZh: isZh)
                    }
                    if !readOnly || mood != nil || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        feelingCard(dark: dark, isZh: isZh)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)

            bottomActionButton
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PageBackground())
        .onAppear {
            if !readOnly && summary.prCount > 0 {
                Haptic.success()
            }
        }
        .accessibilityIdentifier("workoutSummaryView")
    }

    private func topBar(dark: Bool) -> some View {
        HStack {
            Button {
                Haptic.tap()
                onBack()
            } label: {
                Text(readOnly ? String(localized: "Edit") : String(localized: "Back to Edit"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(
                        Capsule()
                            .fill(dark ? Theme.darkCardBase : Color.white)
                            .overlay(
                                Capsule().strokeBorder(Color.primary.opacity(dark ? 0.14 : 0.08), lineWidth: 0.5)
                            )
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("summaryBackButton")

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func headerSection(isZh: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                DrawnX(animated: !readOnly)
                    .frame(width: 58, height: 57)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                Text(summary.title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                let subLine: String = {
                    let d = Day.label(summary.date)
                    if summary.prCount > 0 {
                        let prStr = isZh ? "\(summary.prCount) 个新纪录" : "\(summary.prCount) new PR"
                        return "\(d) · \(prStr)"
                    }
                    return d
                }()
                Text(subLine)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(summary.prCount > 0 ? ProgressColor.up : Color.secondary)
            }

            Spacer(minLength: 8)

            BodyFigure(back: summary.showBackFigure) { part in
                summary.partLevel[part] ?? 0
            }
            .frame(width: 68, height: 126)
        }
        .padding(.horizontal, 4)
    }

    private func metricsCard(isZh: Bool) -> some View {
        let volDisp = Int(WU.display(summary.volumeKg).rounded())
        let volStr = NumberFormatter.localizedString(from: NSNumber(value: volDisp), number: .decimal)
        let setsMain = summary.doneSets < summary.totalSets
            ? "\(summary.doneSets) / \(summary.totalSets)"
            : "\(summary.doneSets)"

        let setsSub: String? = summary.prev.map { p in
            let diff = summary.doneSets - p.sets
            if diff == 0 { return isZh ? "和上次一样" : "Same as last" }
            if diff > 0 { return isZh ? "多 \(diff) 组" : "+\(diff) sets" }
            return isZh ? "少 \(abs(diff)) 组" : "−\(abs(diff)) sets"
        }

        let volSub: (String, Color)? = summary.prev.flatMap { p in
            guard p.volumeKg > 0 || summary.volumeKg > 0 else { return nil }
            let diff = Int((WU.display(summary.volumeKg) - WU.display(p.volumeKg)).rounded())
            if diff == 0 { return (isZh ? "和上次一样" : "Same as last", Color.secondary) }
            let numStr = NumberFormatter.localizedString(from: NSNumber(value: abs(diff)), number: .decimal)
            if diff > 0 { return (isZh ? "多 \(numStr)" : "+\(numStr)", ProgressColor.up) }
            return (isZh ? "少 \(numStr)" : "−\(numStr)", ProgressColor.down)
        }

        let minSub: String? = summary.prev?.minutes.map { pm in
            isZh ? "上次 \(pm)" : "Last \(pm)m"
        }

        return GlassCard(cornerRadius: 28, padding: 16) {
            HStack(alignment: .top, spacing: 12) {
                metricColumn(
                    value: setsMain,
                    unit: isZh ? "组" : "sets",
                    sub: setsSub,
                    subColor: Color.secondary
                )

                if summary.volumeKg > 0 {
                    metricColumn(
                        value: volStr,
                        unit: WU.unit,
                        sub: volSub?.0,
                        subColor: volSub?.1 ?? Color.secondary
                    )
                }

                if let mins = summary.minutes {
                    metricColumn(
                        value: "\(mins)",
                        unit: isZh ? "分钟" : "min",
                        sub: minSub,
                        subColor: Color.secondary
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func metricColumn(value: String, unit: String, sub: String?, subColor: Color) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(unit)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.secondary)
            }
            if let sub {
                Text(sub)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(subColor)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func compareCard(isZh: Bool) -> some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(String(localized: "Compared to Last Time"))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    Spacer()
                    if let pd = summary.prev?.date {
                        Text(Day.label(pd))
                            .font(.system(size: 13))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .padding(.bottom, 12)

                ForEach(Array(summary.rows.enumerated()), id: \.element.id) { idx, row in
                    if idx > 0 {
                        GlassDivider().padding(.vertical, 10)
                    }
                    HStack(spacing: 12) {
                        summaryThumb(for: row.exerciseName)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.displayName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                if let s = row.bestSet, InkStore.has(s.inkW) != nil || InkStore.has(s.inkR) != nil {
                                    SetInkLabel(s: s, h: 26, font: .system(size: 15, weight: .semibold), inLb: WU.lb(for: row.exerciseName))
                                        .foregroundStyle(Color.primary)
                                        .accessibilityHidden(true)
                                }
                                Text(isZh ? "最好一组 \(row.bestText)" : "Best \(row.bestText)")
                            }
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if let dt = row.deltaText {
                            Text(dt)
                                .font(.system(size: 15, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(
                                    row.isPR || row.trend == .up
                                        ? ProgressColor.up
                                        : (row.trend == .down ? ProgressColor.down : Color.secondary)
                                )
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func summaryThumb(for name: String) -> some View {
        ExercisePoster(name: name)
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func feelingCard(dark: Bool, isZh: Bool) -> some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(String(localized: "How did the workout feel?"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.primary)

                HStack(spacing: 8) {
                    ForEach(Parts.moods.indices, id: \.self) { i in
                        let selected = (mood == i)
                        Button {
                            guard !readOnly else { return }
                            Haptic.tap()
                            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                                mood = selected ? nil : i
                            }
                        } label: {
                            Text(Parts.moods[i])
                                .font(.system(size: 14, weight: selected ? .semibold : .medium))
                                .foregroundStyle(
                                    selected
                                        ? (Skin.current == .x ? Color(.systemBackground) : Color.white)
                                        : Color.secondary
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    Capsule().fill(
                                        selected
                                            ? Theme.accent
                                            : Color.primary.opacity(dark ? 0.10 : 0.06)
                                    )
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(readOnly)
                    }
                }

                if readOnly {
                    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        Text(trimmed)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.secondary)
                            .padding(.top, 2)
                    }
                } else {
                    TextField(String(localized: "Add a note (optional)"), text: $note, axis: .vertical)
                        .font(.system(size: 15))
                        .lineLimit(2...4)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.primary.opacity(dark ? 0.08 : 0.05))
                        )
                }
            }
        }
    }

    private var bottomActionButton: some View {
        Button {
            Haptic.tap(.medium)
            onConfirm()
        } label: {
            Text(readOnly ? String(localized: "Close") : String(localized: "Done"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Capsule().fill(Theme.accent))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .accessibilityIdentifier("summaryConfirmButton")
    }
}

/// 练完了：X 自己画出来。先沿轮廓走一圈，再填上颜色
struct DrawnX: View {
    var animated = true
    @State private var drawn: CGFloat = 0
    @State private var filled = false

    private struct XShape: Shape {
        func path(in rect: CGRect) -> Path { SplashXGeometry.unitXPath(in: rect) }
    }

    var body: some View {
        ZStack {
            XShape().fill(Theme.heroXGradient).opacity(filled ? 1 : 0)
            XShape()
                .trim(from: 0, to: drawn)
                .stroke(Theme.heroXGradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
        .onAppear {
            guard drawn == 0 else { return }
            guard animated, !Motion.reduce, !DemoMode.active else {
                drawn = 1
                filled = true
                return
            }
            withAnimation(.easeInOut(duration: 0.75).delay(0.15)) { drawn = 1 }
            withAnimation(.easeOut(duration: 0.3).delay(0.75)) { filled = true }
        }
    }
}
