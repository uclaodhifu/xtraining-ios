import SwiftUI
import UIKit

/// 计时类力量动作（平板支撑、靠墙静蹲、悬挂等）：秒数直接存在 `SetRow.r` 中，不加新字段以保持兼容
enum TimedExercise {
    static let key = "xt.timedMap"     // { 动作名: true/false }，用户自己改过的优先
    static var custom: [String: Bool] = (UserDefaults.standard.dictionary(forKey: key) as? [String: Bool]) ?? [:]

    static func setCustom(_ name: String, _ on: Bool) {
        custom[name] = on
        UserDefaults.standard.set(custom, forKey: key)
    }

    static func clearCustom(for name: String) {
        custom.removeValue(forKey: name)
        UserDefaults.standard.set(custom, forKey: key)
    }

    static func isTimed(_ name: String) -> Bool {
        if let v = custom[name] { return v }
        if Parts.of(name) == "有氧" { return false }
        let n = name.lowercased()
        let no = ["举腿", "leg raise", "knee raise", "划船", "row", "俯卧撑", "push-up", "pushup"]
        if no.contains(where: { n.contains($0) }) { return false }
        let yes = ["平板支撑", "侧平板", "靠墙静蹲", "靠墙蹲", "悬挂", "死虫静止", "空心支撑",
                   "plank", "wall sit", "dead hang", "hollow hold", "l-sit"]
        return yes.contains { n.contains($0) }
    }

    /// 65 → "1:05"
    static func text(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// 取一组的秒数（存在 `r` 中）
    static func seconds(of set: SetRow) -> Double {
        SetRow.total(set.r) ?? 0
    }

    /// 取一组列表里最长的秒数
    static func bestSeconds(in sets: [SetRow]) -> Double {
        sets.filter { $0.normalizedTag != "W" }.map(seconds(of:)).max()
            ?? sets.map(seconds(of:)).max()
            ?? 0
    }

    /// 列表/日志单组显示：无负重「1:05」，负重「20kg · 1:05」
    static func setLabel(_ s: SetRow, inLb: Bool = WU.lb) -> String {
        let sec = seconds(of: s)
        let wDisp = WU.displayString(fromStoredKg: s.w, inLb: inLb)
        let unit = inLb ? "lb" : "kg"
        if sec <= 0 {
            return wDisp.isEmpty ? "—" : "\(wDisp)\(unit)"
        }
        let dur = text(sec)
        return wDisp.isEmpty ? dur : "\(wDisp)\(unit) · \(dur)"
    }

    /// 休息条 / 锁屏 / 语音文案：「60 秒」或「20 kg · 60 秒」（英文 `60 s` / `20 kg · 60 s`）
    static func restDisplay(seconds: Int, weightDisplay: String?, isChinese: Bool = AppLang.isChinese) -> String {
        let dur = isChinese ? "\(seconds) 秒" : "\(seconds) s"
        if let w = weightDisplay, !w.isEmpty {
            return "\(w) · \(dur)"
        }
        return dur
    }

    /// 单组差值文本（如 "+5 秒" / "−5 秒" / "="）
    static func setDelta(current: SetRow, previous: SetRow?, isChinese: Bool = AppLang.isChinese) -> (text: String, trend: Trend)? {
        guard current.normalizedTag == nil,
              let previous,
              previous.normalizedTag == nil else { return nil }
        let cur = seconds(of: current)
        let prev = seconds(of: previous)
        guard cur > 0, prev > 0 else { return nil }
        let diff = Int((cur - prev).rounded())
        if diff > 0 {
            return (isChinese ? "+\(diff) 秒" : "+\(diff)s", .up)
        }
        if diff < 0 {
            return (isChinese ? "−\(abs(diff)) 秒" : "−\(abs(diff))s", .down)
        }
        return ("=", .same)
    }

    /// 动作级对比（今日最长 vs 上次最长 / 历史最长）：超过历史最长写「PR」，否则「+5 秒」/「−5 秒」
    static func deltaDisplay(
        today: [SetRow],
        previous: [SetRow]?,
        allTimeBestSecondsBeforeToday: Double?,
        isChinese: Bool = AppLang.isChinese
    ) -> (text: String, trend: Trend, isPR: Bool)? {
        let cur = bestSeconds(in: today)
        guard cur > 0 else { return nil }
        if let histBest = allTimeBestSecondsBeforeToday, histBest > 0, cur > histBest + 0.5 {
            return ("PR", .up, true)
        }
        guard let previous else { return nil }
        let prev = bestSeconds(in: previous)
        guard prev > 0 else { return nil }
        let diff = Int((cur - prev).rounded())
        if diff > 0 {
            return (isChinese ? "+\(diff) 秒" : "+\(diff)s", .up, false)
        }
        if diff < 0 {
            return (isChinese ? "−\(abs(diff)) 秒" : "−\(abs(diff))s", .down, false)
        }
        return nil
    }

    /// 计时动作目标秒数顺序：本组已填 → 上次同一组 → 这次的上一组 → 60 秒
    static func resolvedTargetSeconds(at index: Int, in sets: [SetRow], prevSet: SetRow?) -> Int {
        if sets.indices.contains(index) {
            let cur = Int(seconds(of: sets[index]).rounded())
            if cur > 0 { return cur }
        }
        if let prevSet {
            let pv = Int(seconds(of: prevSet).rounded())
            if pv > 0 { return pv }
        }
        if index > 0 {
            let upper = min(index, sets.count)
            for i in stride(from: upper - 1, through: 0, by: -1) {
                let prevCur = Int(seconds(of: sets[i]).rounded())
                if prevCur > 0 { return prevCur }
            }
        }
        return 60
    }

    /// 未打勾的计时组：只有用户在本次记录中亲手输入过有效秒数才显示打勾按钮，其余（含预填秒数）一律显示播放按钮
    static func showsCheckInsteadOfPlay(set: SetRow, isRunning: Bool, typedTimedSets: Set<UUID>) -> Bool {
        !set.isDone && !isRunning && typedTimedSets.contains(set.id) && seconds(of: set) > 0
    }
}

extension Exercise {
    var isTimed: Bool { TimedExercise.isTimed(name) }
}

/// 记录页中正在计时的单组状态（秒数永远按 `Date().timeIntervalSince(startedAt)` 计算，锁屏/切后台不漂移）
struct TimedRun: Equatable {
    let exID: UUID
    let setID: UUID
    let startedAt: Date
    let target: Int
}

/// 计时动作的组列表与大圆环计时器（`6-log-new.jpg` 中间）
struct TimedSetsView: View {
    @Environment(\.colorScheme) private var colorScheme
    let exercise: Exercise
    let prevExercise: Exercise?
    let exLb: Bool
    let exUnit: String
    let inputMode: Int
    let currentSetID: UUID?
    let activeTimedRun: TimedRun?
    let typedTimedSets: Set<UUID>
    let writingCell: WriteCell?
    let swipeEnabled: Bool
    @Binding var openSwipeID: UUID?
    let onStartTimer: (SetRow, Int) -> Void
    let onStopTimer: () -> Void
    let onResetTimer: () -> Void
    let onToggleDone: (SetRow, String) -> Void
    let onCycleTag: (SetRow) -> Void
    let onDurationChange: (SetRow, String) -> Void
    let onTapDurationCell: (SetRow) -> Void
    let onDoneDurationCell: (SetRow) -> Void
    let onDeleteSet: (SetRow) -> Void

    @State private var targetHitSetID: UUID? = nil

    private var runForThisExercise: TimedRun? {
        guard let run = activeTimedRun, run.exID == exercise.id else { return nil }
        return run
    }

    var body: some View {
        let isZh = AppLang.isChinese
        let dark = (colorScheme == .dark)
        let lastSets = prevExercise?.sets

        VStack(spacing: 12) {
            if let run = runForThisExercise {
                timerRingCard(run: run, dark: dark, isZh: isZh)
                    .transition(Motion.reduce ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(isZh ? "组" : "Set")
                        .frame(width: 28, alignment: .center)
                    Text(isZh ? "上次" : "Last")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(String(localized: "Duration"))
                        .frame(width: 96, alignment: .center)
                    Color.clear
                        .frame(width: 44, height: 1)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.secondary)
                .padding(.horizontal, 6)
                .padding(.bottom, 2)

                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { si, s in
                    let ps = ProgressJudge.alignedPrevious(at: si, in: exercise.sets, previous: lastSets)
                    let labelStr = SetRow.displayLabel(at: si, in: exercise.sets)
                    let isRunningThis = (activeTimedRun?.exID == exercise.id && activeTimedRun?.setID == s.id)
                    let targetSec = TimedExercise.resolvedTargetSeconds(at: si, in: exercise.sets, prevSet: ps)
                    let secHint = "\(targetSec)"

                    timedRow(
                        index: si,
                        set: s,
                        prevSet: ps,
                        label: labelStr,
                        secHint: secHint,
                        targetSec: targetSec,
                        isRunning: isRunningThis,
                        isCurrent: currentSetID == s.id,
                        dark: dark,
                        isZh: isZh
                    )
                    .swipeToDelete(
                        id: s.id,
                        openID: $openSwipeID,
                        enabled: swipeEnabled && !isRunningThis,
                        actionLabel: String(localized: "Delete this set")
                    ) {
                        onDeleteSet(s)
                    }
                    .id(s.id)
                }
            }
        }
        .animation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.84), value: runForThisExercise?.setID)
        .onChange(of: activeTimedRun?.startedAt) { _, _ in
            targetHitSetID = nil
        }
    }

    @ViewBuilder
    private func timerRingCard(run: TimedRun, dark: Bool, isZh: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let elapsed = max(0, ctx.date.timeIntervalSince(run.startedAt))
            let elapsedSec = Int(elapsed.rounded(.down))
            let target = max(1, run.target)
            let progress = min(1.0, elapsed / Double(target))
            let reached = elapsedSec >= target

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(dark ? 0.12 : 0.08), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: max(0.01, progress))
                        .stroke(
                            Theme.accent,
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(Motion.reduce ? nil : .linear(duration: 0.9), value: progress)

                    VStack(spacing: 4) {
                        Text(TimedExercise.text(Double(elapsedSec)))
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(Color.primary)
                        Text(String(localized: "Goal \(TimedExercise.text(Double(target)))"))
                            .font(.system(size: 14, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(reached ? Theme.accent : Color.secondary)
                    }
                }
                .frame(width: 200, height: 200)
                .onChange(of: reached) { _, hit in
                    if hit, targetHitSetID != run.setID {
                        targetHitSetID = run.setID
                        Haptic.success()
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        Haptic.tap()
                        targetHitSetID = nil
                        onResetTimer()
                    } label: {
                        Text(String(localized: "Reset"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                            .background(Capsule().fill(Color.primary.opacity(dark ? 0.12 : 0.07)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("timedResetButton")

                    Button {
                        Haptic.tap(.medium)
                        onStopTimer()
                    } label: {
                        Text(String(localized: "Stop & Log"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Skin.current == .x ? Color(.systemBackground) : Color.white)
                            .padding(.horizontal, 24)
                            .frame(height: 44)
                            .background(Capsule().fill(Theme.accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("timedStopAndLogButton")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityIdentifier("timedRingCard")
        }
    }

    @ViewBuilder
    private func timedRow(
        index: Int,
        set: SetRow,
        prevSet: SetRow?,
        label: String,
        secHint: String,
        targetSec: Int,
        isRunning: Bool,
        isCurrent: Bool,
        dark: Bool,
        isZh: Bool
    ) -> some View {
        let isDone = set.isDone
        let normalizedTag = set.normalizedTag
        let rowShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let prevText: String = {
            guard let prevSet else { return "—" }
            let sec = TimedExercise.seconds(of: prevSet)
            return sec > 0 ? TimedExercise.text(sec) : "—"
        }()
        let delta = TimedExercise.setDelta(current: set, previous: prevSet, isChinese: isZh)
        let weightText: String? = {
            let wDisp = WU.displayString(fromStoredKg: set.w, inLb: exLb)
            return wDisp.isEmpty ? nil : "\(wDisp) \(exUnit)"
        }()
        let activeCell = writingCell == WriteCell(ex: exercise.id, set: set.id, weight: false)

        HStack(spacing: 6) {
            Button {
                onCycleTag(set)
            } label: {
                Text(label)
                    .font(.system(size: normalizedTag != nil ? 13 : 14, weight: normalizedTag != nil ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(
                        normalizedTag == "D"
                            ? Theme.accent
                            : (normalizedTag == "W" ? Color.primary : Color.secondary)
                    )
                    .frame(width: 28, height: 28)
                    .background {
                        if normalizedTag == "W" {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(dark ? 0.14 : 0.08))
                        } else if normalizedTag == "D" {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Theme.accent.opacity(dark ? 0.18 : 0.12))
                        }
                    }
                    .frame(width: 28, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(prevText)
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)

            durationCell(
                index: index,
                set: set,
                secHint: secHint,
                weightText: weightText,
                delta: delta,
                isRunning: isRunning,
                isDone: isDone,
                active: activeCell,
                dark: dark
            )
            .frame(width: 96)

            let manualFilled = TimedExercise.showsCheckInsteadOfPlay(
                set: set,
                isRunning: isRunning,
                typedTimedSets: typedTimedSets
            )
            Button {
                if isRunning {
                    Haptic.tap(.medium)
                    onStopTimer()
                } else if isDone || manualFilled {
                    onToggleDone(set, secHint)
                } else {
                    Haptic.tap(.medium)
                    onStartTimer(set, targetSec)
                }
            } label: {
                ZStack {
                    if isRunning {
                        Circle().fill(Theme.accent)
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.white)
                    } else if isDone {
                        Circle().fill(Color(.systemGreen))
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                    } else if manualFilled {
                        Circle().fill(Color.primary.opacity(dark ? 0.12 : 0.08))
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(isCurrent ? Theme.accent : Color.secondary)
                    } else {
                        Circle().fill(Color.primary.opacity(dark ? 0.12 : 0.08))
                        Image(systemName: "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(isCurrent ? Theme.accent : Color.secondary)
                            .offset(x: 1)
                    }
                }
                .frame(width: 30, height: 30)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(
                isRunning
                    ? String(localized: "Stop & Log")
                    : (isDone
                        ? (isZh ? "取消本组完成" : "Uncheck set")
                        : (manualFilled
                            ? (isZh ? "打勾完成本组" : "Mark set complete")
                            : String(localized: "Start timer")))
            )
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .background {
            if isDone && normalizedTag == nil {
                rowShape.fill(ProgressColor.up.opacity(dark ? 0.22 : 0.14))
            } else if isDone {
                rowShape.fill(Color.primary.opacity(dark ? 0.06 : 0.04))
            } else if isRunning || isCurrent {
                rowShape.fill(Theme.accent.opacity(dark ? 0.08 : 0.04))
            }
        }
        .overlay {
            if isRunning || (isCurrent && !isDone) {
                rowShape.strokeBorder(Theme.accent, lineWidth: 1.5)
            }
        }
        .clipShape(rowShape)
        .contextMenu {
            Button {
                onCycleTag(set)
            } label: {
                Label(isZh ? "切换热身(W) / 递减(D)" : "Cycle Warm-up (W) / Drop (D)", systemImage: "tag")
            }
            if !isDone && !isRunning {
                Button {
                    onToggleDone(set, secHint)
                } label: {
                    Label(isZh ? "直接打勾完成" : "Mark Complete", systemImage: "checkmark.circle")
                }
            }
            Button("Delete Set", role: .destructive) {
                onDeleteSet(set)
            }
        }
    }

    @ViewBuilder
    private func durationCell(
        index: Int,
        set: SetRow,
        secHint: String,
        weightText: String?,
        delta: (text: String, trend: Trend)?,
        isRunning: Bool,
        isDone: Bool,
        active: Bool,
        dark: Bool
    ) -> some View {
        let cellShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let sec = TimedExercise.seconds(of: set)
        let secLabel = String(localized: "\(exercise.displayName) · Set \(index + 1) · \(String(localized: "Seconds"))")

        if isRunning, let run = activeTimedRun {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let elapsed = max(0, Int(ctx.date.timeIntervalSince(run.startedAt).rounded(.down)))
                VStack(spacing: 1) {
                    Text(TimedExercise.text(Double(elapsed)))
                        .font(.system(size: 17, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Theme.accent)
                    if let weightText {
                        Text(weightText)
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        } else if isDone && !active && sec > 0 {
            Button {
                onTapDurationCell(set)
            } label: {
                VStack(spacing: 1) {
                    Text(TimedExercise.text(sec))
                        .font(.system(size: 17, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(set.normalizedTag == nil ? Color.primary : ProgressColor.muted)
                    if let delta {
                        Text(verbatim: delta.text)
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(ProgressColor.trend(delta.trend))
                    } else if let weightText {
                        Text(weightText)
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 2) {
                ZStack {
                    if inputMode == 2 {
                        NumField(
                            value: Binding(get: { set.r }, set: { onDurationChange(set, $0) }),
                            decimal: false,
                            label: secLabel,
                            font: .monospacedDigitSystemFont(ofSize: 16, weight: .semibold),
                            color: .label,
                            allowPlus: false,
                            onDone: { onDoneDurationCell(set) }
                        )
                        .overlay {
                            if set.r.isEmpty {
                                Text(TimedExercise.text(Double(secHint) ?? 60))
                                    .font(.system(size: 16, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.secondary.opacity(0.55))
                                    .allowsHitTesting(false)
                            }
                        }
                    } else {
                        Button {
                            onTapDurationCell(set)
                        } label: {
                            Group {
                                if sec > 0 {
                                    Text(TimedExercise.text(sec))
                                        .foregroundStyle(Color.primary)
                                } else {
                                    Text(TimedExercise.text(Double(secHint) ?? 60))
                                        .foregroundStyle(Color.secondary.opacity(0.55))
                                }
                            }
                            .font(.system(size: 16, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 36)
                .background(cellShape.fill(Color.primary.opacity(dark ? 0.09 : 0.06)))
                .overlay(cellShape.strokeBorder(active ? Theme.accent : Color.clear, lineWidth: active ? 1.5 : 0))

                if let weightText {
                    Text(weightText)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}
