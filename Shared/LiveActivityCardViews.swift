import ActivityKit
import AppIntents
import SwiftUI
import UIKit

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
    var artworkBaseURL: URL? = nil

    /// 有歌时按样图显示「下一组/总组数」；没歌时保持原来的「当前组/总组数」
    private var setText: String? {
        if s.music != nil || s.isInSet { return s.compactSetText }
        guard let idx = s.setIndex, let total = s.setTotal, total > 0 else { return nil }
        return "\(idx)/\(total)"
    }

    var body: some View {
        HStack(spacing: 6) {
            if let m = s.music {
                MusicCoverTile(music: m, size: 24, radius: 6, artworkBaseURL: artworkBaseURL)
                let exTitle = s.displayExerciseName
                if !exTitle.isEmpty {
                    Text(exTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: 64, alignment: .leading)
                }
            } else {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            if let text = setText {
                Text(text)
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
            if s.music?.isPlaying == true {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(s.isInSet ? Color.white : LiveActivityPalette.accent)
            } else if s.isInSet {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            } else if renderStaticRingForPreview {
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

            if s.isInSet {
                Text(timerInterval: s.setElapsedInterval, countsDown: false)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: 46, alignment: .trailing)
            } else {
                Text(timerInterval: s.start...s.end, countsDown: true)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LiveActivityPalette.accent)
                    .lineLimit(1)
                    .frame(maxWidth: 42, alignment: .trailing)
            }
        }
    }
}

struct RestIslandHeaderLeadingView: View {
    let s: RestAttributes.ContentState

    private var zh: Bool { s.isChinese ?? true }

    private var subtitle: String? {
        if s.isInSet, let current = s.nextSetIndex, let total = s.effectiveSetTotal, total > 0 {
            return zh ? "第 \(current) 组进行中 · 共 \(total) 组" : "Set \(current) of \(total) in progress"
        }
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
                let exTitle = s.isInSet ? s.displayExerciseName : s.exercise
                Text(exTitle.isEmpty ? (zh ? "力量训练" : "Strength") : exTitle)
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
            Text(s.isInSet ? (zh ? "做组中" : "In Set") : (zh ? "组间休息" : "Rest"))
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
                if s.isInSet {
                    Text(timerInterval: s.setElapsedInterval, countsDown: false)
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(timerInterval: s.start...s.end, countsDown: true)
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(LiveActivityPalette.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 8)

                if let nextText = s.nextSetWithExerciseText {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(s.isInSet ? (zh ? "本组目标" : "This Set") : (zh ? "下一组" : "Next Set"))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.60))
                        Text(nextText)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }

            if s.isInSet {
                Button(intent: FinishSetIntent()) {
                    Text(zh ? "完成这组 · 开始休息" : "Finish Set · Start Rest")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(LiveActivityPalette.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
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
}

// MARK: - 锁屏训练音乐卡（music-lock.png）：上半部分组间休息倒计时，下半部分正在放的歌，暂停 / 切歌不用解锁

/// 白天 / 夜间两套颜色（锁屏跟系统外观走）
struct RestLockPalette {
    let scheme: ColorScheme
    var dark: Bool { scheme == .dark }
    var primary: Color { dark ? .white : .black }
    var secondary: Color { dark ? Color.white.opacity(0.62) : Color.black.opacity(0.55) }
    var track: Color { dark ? Color.white.opacity(0.16) : Color.black.opacity(0.10) }
    var softButton: Color { dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08) }
    var divider: Color { dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08) }

    /// activityBackgroundTint 只能给一个颜色，用动态 UIColor 跟系统外观切换
    static let background = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 0.94)
            : UIColor(red: 0.97, green: 0.97, blue: 0.99, alpha: 0.94)
    })
}

/// 封面块：优先读取 App Group 里的真实专辑封面（120×120 JPEG），读不到时退回专辑主色渐变块
struct MusicCoverTile: View {
    let music: RestMusicState
    var size: CGFloat = 48
    var radius: CGFloat = 10
    var artworkBaseURL: URL? = nil

    var body: some View {
        if let uiImage = RestArtworkStore.loadArtwork(fileName: music.artworkFile, baseURL: artworkBaseURL) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            let c = music.tintRGB
            let base = Color(red: c.r, green: c.g, blue: c.b)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [base, base.opacity(0.75), Color(red: 0.62, green: 0.25, blue: 0.95)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.34, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                )
        }
    }
}

struct RestLockScreenCardView: View {
    let s: RestAttributes.ContentState
    var artworkBaseURL: URL? = nil
    @Environment(\.colorScheme) private var scheme

    private var zh: Bool { s.isChinese ?? true }
    private var p: RestLockPalette { RestLockPalette(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if s.isInSet {
                ProgressView(value: s.setProgressFraction)
                    .progressViewStyle(.linear)
                    .tint(LiveActivityPalette.accent)
            } else {
                ProgressView(timerInterval: s.start...s.end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(LiveActivityPalette.accent)
            }

            HStack(spacing: 6) {
                Text(s.bottomLeftText())
                    .monospacedDigit()
                if let b = s.bpm {
                    Image(systemName: "heart.fill").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(LiveActivityPalette.accent)
                    Text("\(b)" + (s.line.map { "→\($0)" } ?? ""))
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                if let day = s.dayProgressText {
                    Text(day).monospacedDigit()
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(p.secondary)
            .lineLimit(1)

            if s.isInSet {
                Button(intent: FinishSetIntent()) {
                    Text(zh ? "完成这组 · 开始休息" : "Finish Set · Start Rest")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(LiveActivityPalette.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 8) {
                    Button(intent: AddRestTimeIntent(seconds: 15)) {
                        Text(zh ? "+15 秒" : "+15s")
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(p.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(p.softButton, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(intent: SkipRestIntent()) {
                        Text(zh ? "完成这组" : "Done Resting")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(LiveActivityPalette.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let m = s.music {
                Rectangle().fill(p.divider).frame(height: 0.5)
                RestLockMusicRow(music: m, zh: zh, palette: p, artworkBaseURL: artworkBaseURL)
            }
        }
        .padding(16)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("X")
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(p.dark ? 0.14 : 0), lineWidth: 0.5)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(s.lockTitle)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(p.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let sub = s.lockSubtitle {
                    Text(sub)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(p.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if s.isInSet {
                Text(timerInterval: s.setElapsedInterval, countsDown: false)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(p.primary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .frame(maxWidth: 96, alignment: .trailing)
            } else {
                Text(timerInterval: s.start...s.end, countsDown: true)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LiveActivityPalette.accent)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .frame(maxWidth: 96, alignment: .trailing)
            }
        }
    }
}

struct RestLockMusicRow: View {
    let music: RestMusicState
    let zh: Bool
    let palette: RestLockPalette
    var artworkBaseURL: URL? = nil

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                MusicCoverTile(music: music, size: 48, radius: 10, artworkBaseURL: artworkBaseURL)
                VStack(alignment: .leading, spacing: 3) {
                    Text(music.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.primary)
                        .lineLimit(1)
                    Text(music.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                    if music.hadPR {
                        Text(zh ? "上次听它破了 PR" : "You hit a PR to this")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(LiveActivityPalette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(LiveActivityPalette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    progress
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    Button(intent: SkipWorkoutMusicIntent(direction: -1)) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.primary)
                            .frame(width: 30, height: 40)
                    }
                    .buttonStyle(.plain)
                    Button(intent: ToggleWorkoutMusicIntent()) {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(palette.primary)
                            .frame(width: 44, height: 44)
                            .background(palette.softButton, in: Circle())
                    }
                    .buttonStyle(.plain)
                    Button(intent: SkipWorkoutMusicIntent(direction: 1)) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.primary)
                            .frame(width: 30, height: 40)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 3) {
                Image(systemName: "music.note").font(.system(size: 11, weight: .semibold))
                Text("Apple Music").font(.system(size: 12))
            }
            .foregroundStyle(palette.secondary)
        }
    }

    @ViewBuilder
    private var progress: some View {
        Group {
            if let range = music.playbackInterval {
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: music.staticProgress)
            }
        }
        .progressViewStyle(.linear)
        .tint(palette.primary)
        .frame(maxWidth: 150)
    }
}
