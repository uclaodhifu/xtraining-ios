import ActivityKit
import AppIntents
import SwiftUI

// 灵动岛与锁屏共享配色（严格单一强调色 #FF2D55 + 计时黄 #FFD60A）
enum LiveActivityPalette {
    static let accent = Color(red: 1.0, green: 0.176, blue: 0.333)   // #FF2D55
    static let yellow = Color(red: 1.0, green: 0.839, blue: 0.039)   // #FFD60A
    static let cardBG = Color(red: 0.055, green: 0.055, blue: 0.065)
}

// MARK: - 有氧灵动岛 & 锁屏共享子视图

struct CardioIslandCompactLeadingView: View {
    let attr: CardioActivityAttributes
    let s: CardioActivityAttributes.ContentState
    var renderStaticRingForPreview: Bool = false

    var body: some View {
        let tint: Color = s.isPaused ? .secondary : LiveActivityPalette.yellow
        HStack(spacing: 5) {
            if let end = s.goalEnd, let goal = s.goalMinutes, goal > 0 {
                if renderStaticRingForPreview {
                    let elapsed = s.pausedElapsed ?? max(0, Date().timeIntervalSince(s.timerStart))
                    let frac = min(1.0, max(0.0, elapsed / Double(goal * 60)))
                    ZStack {
                        Circle()
                            .stroke(tint.opacity(0.26), lineWidth: 2.2)
                        Circle()
                            .trim(from: 0, to: max(0.02, frac))
                            .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: attr.symbol)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(tint)
                    }
                    .frame(width: 22, height: 22)
                } else {
                    ZStack {
                        if let p = s.pausedElapsed {
                            ProgressView(value: min(1.0, max(0.0, p / Double(goal * 60)))) {
                                EmptyView()
                            } currentValueLabel: {
                                Image(systemName: attr.symbol)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .progressViewStyle(.circular)
                            .tint(.secondary)
                        } else if end > Date() {
                            ProgressView(timerInterval: s.timerStart...end, countsDown: false) {
                                EmptyView()
                            } currentValueLabel: {
                                Image(systemName: attr.symbol)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(LiveActivityPalette.yellow)
                            }
                            .progressViewStyle(.circular)
                            .tint(LiveActivityPalette.yellow)
                        } else {
                            ProgressView(value: 1.0) {
                                EmptyView()
                            } currentValueLabel: {
                                Image(systemName: attr.symbol)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(LiveActivityPalette.yellow)
                            }
                            .progressViewStyle(.circular)
                            .tint(LiveActivityPalette.yellow)
                        }
                    }
                    .frame(width: 22, height: 22)
                }
            } else {
                Image(systemName: attr.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }

            Group {
                if let p = s.pausedElapsed {
                    Text(CardioLiveActivityLogic.clock(p))
                } else {
                    Text(s.timerStart, style: .timer)
                }
            }
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .frame(maxWidth: 46, alignment: .leading)
        }
    }
}

struct CardioIslandCompactTrailingView: View {
    let s: CardioActivityAttributes.ContentState

    var body: some View {
        if let b = s.bpm {
            HStack(spacing: 3) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("\(b)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(LiveActivityPalette.accent)
        } else {
            HStack(spacing: 2) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text("\(s.kcal)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(.secondary)
        }
    }
}

struct CardioIslandHeaderLeadingView: View {
    let attr: CardioActivityAttributes
    let s: CardioActivityAttributes.ContentState

    private var subtitle: String {
        if s.isPaused {
            return attr.isChinese ? "X Training · 已暂停" : "X Training · Paused"
        }
        if let g = s.goalMinutes, g > 0 {
            return attr.isChinese ? "X Training · 目标 \(g) 分钟" : "X Training · Goal \(g) min"
        }
        return attr.isChinese ? "X Training · 自由计时" : "X Training · Open"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: attr.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LiveActivityPalette.accent)
                .frame(width: 34, height: 34)
                .background(LiveActivityPalette.accent.opacity(0.20), in: Circle())

            VStack(alignment: .leading, spacing: 1) {
                Text(attr.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.60))
                    .lineLimit(1)
            }
        }
    }
}

struct CardioIslandHeaderTrailingView: View {
    let s: CardioActivityAttributes.ContentState

    var body: some View {
        if let bpm = s.bpm {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(LiveActivityPalette.accent)
                Text("\(bpm)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(LiveActivityPalette.accent)
                Text("BPM")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.62))
            }
        }
    }
}

struct CardioIslandBottomView: View {
    let attr: CardioActivityAttributes
    let s: CardioActivityAttributes.ContentState

    private var distanceSubtext: String {
        let unit = attr.isChinese ? "公里" : "km"
        if let pace = s.paceText, !pace.isEmpty {
            return "\(unit) · \(pace)"
        }
        return unit
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Group {
                    if let p = s.pausedElapsed {
                        Text(CardioLiveActivityLogic.clock(p))
                    } else {
                        Text(s.timerStart, style: .timer)
                    }
                }
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(s.isPaused ? Color.white.opacity(0.65) : LiveActivityPalette.yellow)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    if s.distanceMeters >= 10 {
                        Text(CardioLiveActivityLogic.km(s.distanceMeters))
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(distanceSubtext)
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.60))
                            .lineLimit(1)
                    } else {
                        Text("\(s.kcal)")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text(attr.isChinese ? "千卡" : "kcal")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.60))
                    }
                }
            }

            HStack(spacing: 10) {
                cardioProgressBar
                    .frame(maxWidth: .infinity)

                HStack(spacing: 8) {
                    Button(intent: PauseResumeCardioIntent()) {
                        Image(systemName: s.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(intent: EndCardioIntent()) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(LiveActivityPalette.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var cardioProgressBar: some View {
        if let end = s.goalEnd, let goal = s.goalMinutes, goal > 0 {
            if let p = s.pausedElapsed {
                ProgressView(value: min(1.0, max(0.0, p / Double(goal * 60))))
                    .progressViewStyle(.linear)
                    .tint(Color.white.opacity(0.45))
            } else if end > Date() {
                ProgressView(timerInterval: s.timerStart...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(LiveActivityPalette.accent)
            } else {
                ProgressView(value: 1.0)
                    .progressViewStyle(.linear)
                    .tint(LiveActivityPalette.accent)
            }
        } else {
            Text(attr.isChinese ? "\(s.kcal) 千卡" : "\(s.kcal) kcal")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct CardioLockScreenCardView: View {
    let attr: CardioActivityAttributes
    let s: CardioActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                CardioIslandHeaderLeadingView(attr: attr, s: s)
                Spacer(minLength: 8)
                CardioIslandHeaderTrailingView(s: s)
            }
            CardioIslandBottomView(attr: attr, s: s)
        }
        .padding(16)
    }
}

// MARK: - 力量训练组间休息灵动岛 & 锁屏共享子视图

struct RestIslandCompactLeadingView: View {
    let s: RestAttributes.ContentState

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
            if let idx = s.setIndex, let total = s.setTotal, total > 0 {
                Text("\(idx)/\(total)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
    }
}

struct RestIslandCompactTrailingView: View {
    let s: RestAttributes.ContentState
    var renderStaticRingForPreview: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if renderStaticRingForPreview {
                let total = max(1, s.end.timeIntervalSince(s.start))
                let rem = max(0, s.end.timeIntervalSinceNow)
                let frac = min(1.0, max(0.0, rem / total))
                ZStack {
                    Circle()
                        .stroke(LiveActivityPalette.accent.opacity(0.24), lineWidth: 2.2)
                    Circle()
                        .trim(from: 0, to: max(0.02, frac))
                        .stroke(LiveActivityPalette.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 16, height: 16)
            } else {
                ProgressView(timerInterval: s.start...s.end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
                .tint(LiveActivityPalette.accent)
                .frame(width: 16, height: 16)
            }

            Text(timerInterval: s.start...s.end, countsDown: true)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(LiveActivityPalette.accent)
                .lineLimit(1)
                .frame(maxWidth: 42, alignment: .trailing)
        }
    }
}

struct RestIslandHeaderLeadingView: View {
    let s: RestAttributes.ContentState

    private var zh: Bool { s.isChinese ?? true }

    private var subtitle: String? {
        if let idx = s.setIndex, let total = s.setTotal, total > 0 {
            return zh ? "第 \(idx) 组 · 共 \(total) 组" : "Set \(idx) of \(total)"
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(LiveActivityPalette.accent)
                .frame(width: 34, height: 34)
                .background(LiveActivityPalette.accent.opacity(0.20), in: Circle())

            VStack(alignment: .leading, spacing: 1) {
                Text(s.exercise.isEmpty ? (zh ? "力量训练" : "Strength") : s.exercise)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let sub = subtitle {
                    Text(sub)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .lineLimit(1)
                }
            }
        }
    }
}

struct RestIslandHeaderTrailingView: View {
    let s: RestAttributes.ContentState

    private var zh: Bool { s.isChinese ?? true }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(zh ? "组间休息" : "Rest")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.62))

            if let b = s.bpm {
                HStack(spacing: 3) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("\(b)" + (s.line.map { "→\($0)" } ?? ""))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(LiveActivityPalette.accent)
            }
        }
    }
}

struct RestIslandBottomView: View {
    let s: RestAttributes.ContentState

    private var zh: Bool { s.isChinese ?? true }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(timerInterval: s.start...s.end, countsDown: true)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .foregroundStyle(LiveActivityPalette.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 8)

                if let nextText = s.nextSetText {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(zh ? "下一组" : "Next Set")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.60))
                        Text(nextText)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 8) {
                ProgressView(timerInterval: s.start...s.end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(LiveActivityPalette.accent)
                .frame(maxWidth: .infinity)

                Button(intent: AddRestTimeIntent(seconds: 30)) {
                    Text(zh ? "+30 秒" : "+30s")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Color.white.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: SkipRestIntent()) {
                    Text(zh ? "跳过" : "Skip")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(LiveActivityPalette.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct RestLockScreenCardView: View {
    let s: RestAttributes.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                RestIslandHeaderLeadingView(s: s)
                Spacer(minLength: 8)
                RestIslandHeaderTrailingView(s: s)
            }
            RestIslandBottomView(s: s)
        }
        .padding(16)
    }
}
