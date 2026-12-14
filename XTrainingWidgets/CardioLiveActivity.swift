import ActivityKit
import SwiftUI
import WidgetKit

// 有氧训练：灵动岛 + 锁屏。强调色用有氧页的绿色，心率用红色
struct CardioLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CardioActivityAttributes.self) { ctx in
            CardioLockScreenView(attr: ctx.attributes, s: ctx.state)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { ctx in
            let a = ctx.attributes, s = ctx.state
            let green = Color(red: 0.19, green: 0.82, blue: 0.35)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        Image(systemName: a.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(green)
                            .frame(width: 32, height: 32).background(green.opacity(0.18), in: Circle())
                        Text(a.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CardioHeart(bpm: s.bpm, size: 20).padding(.trailing, 4).frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        HStack(alignment: .lastTextBaseline) {
                            CardioClock(s: s, size: 40, color: green, isChinese: a.isChinese)
                            Spacer()
                            CardioStats(s: s, isChinese: a.isChinese)
                        }
                        CardioGoalBar(s: s, color: green, track: .white.opacity(0.14))
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                // 有心率：左 图标+计时，右 心率；没心率：左 图标，右 计时
                HStack(spacing: 4) {
                    Image(systemName: a.symbol).foregroundStyle(s.isPaused ? Color.secondary : green)
                    if s.bpm != nil {
                        CardioClock(s: s, size: 14, color: s.isPaused ? Color.secondary : green, isChinese: a.isChinese, compact: true)
                    }
                }
            } compactTrailing: {
                if let b = s.bpm {
                    HStack(spacing: 2) {
                        Image(systemName: "heart.fill").font(.caption2)
                        Text("\(b)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(.red)
                } else {
                    CardioClock(s: s, size: 14, color: s.isPaused ? Color.secondary : green, isChinese: a.isChinese, compact: true)
                }
            } minimal: {
                Image(systemName: a.symbol).foregroundStyle(green)
            }
        }
    }
}

private struct CardioLockScreenView: View {
    let attr: CardioActivityAttributes
    let s: CardioActivityAttributes.ContentState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let green = scheme == .dark ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color(red: 0.14, green: 0.54, blue: 0.24)
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: attr.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(green)
                    .frame(width: 36, height: 36).background(green.opacity(scheme == .dark ? 0.18 : 0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(attr.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(s.isPaused ? (attr.isChinese ? "X Training · 已暂停" : "X Training · Paused")
                                    : (attr.isChinese ? "X Training · 运动中" : "X Training · Active"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                CardioHeart(bpm: s.bpm, size: 22, unit: attr.isChinese ? "次/分" : "bpm")
            }
            HStack(alignment: .lastTextBaseline) {
                CardioClock(s: s, size: 46, color: s.isPaused ? Color.secondary : green, isChinese: attr.isChinese)
                Spacer()
                CardioStats(s: s, isChinese: attr.isChinese)
            }
            if s.goalMinutes != nil {
                VStack(spacing: 6) {
                    CardioGoalBar(s: s, color: green, track: .primary.opacity(0.1))
                    HStack {
                        Text(attr.isChinese ? "目标 \(s.goalMinutes ?? 0) 分钟" : "Goal \(s.goalMinutes ?? 0) min")
                        Spacer()
                        if let end = s.goalEnd, !s.isPaused, end > Date() {
                            HStack(spacing: 3) {
                                Text(attr.isChinese ? "还剩" : "Left")
                                Text(timerInterval: Date()...end, countsDown: true).monospacedDigit().frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
    }
}

private struct CardioClock: View {
    let s: CardioActivityAttributes.ContentState
    let size: CGFloat
    let color: Color
    let isChinese: Bool
    var compact = false

    var body: some View {
        Group {
            if let p = s.pausedElapsed {
                Text(CardioLiveActivityLogic.clock(p))
            } else {
                Text(timerInterval: s.timerStart...Date.distantFuture, countsDown: false)
            }
        }
        .font(.system(size: size, weight: compact ? .semibold : .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(color)
        .lineLimit(1)
        .frame(maxWidth: compact ? 44 : nil, alignment: .leading)
    }
}

private struct CardioHeart: View {
    let bpm: Int?
    let size: CGFloat
    var unit: String? = nil

    var body: some View {
        if let bpm {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "heart.fill").font(.system(size: size * 0.8))
                Text("\(bpm)").font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
                if let unit { Text(unit).font(.caption2.weight(.semibold)).opacity(0.8) }
            }
            .foregroundStyle(.red)
        }
    }
}

private struct CardioStats: View {
    let s: CardioActivityAttributes.ContentState
    let isChinese: Bool

    var body: some View {
        HStack(spacing: 16) {
            if s.distanceMeters >= 10 {
                stat(CardioLiveActivityLogic.km(s.distanceMeters), isChinese ? "公里" : "km")
            }
            stat("\(s.kcal)", isChinese ? "千卡" : "kcal")
        }
    }

    private func stat(_ v: String, _ unit: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(v).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct CardioGoalBar: View {
    let s: CardioActivityAttributes.ContentState
    let color: Color
    let track: Color

    var body: some View {
        if let end = s.goalEnd, let goal = s.goalMinutes {
            if let p = s.pausedElapsed {
                ProgressView(value: min(1, p / (Double(goal) * 60)))
                    .progressViewStyle(.linear).tint(.secondary)
            } else if end > Date() {
                ProgressView(timerInterval: s.timerStart...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(color)
            } else {
                ProgressView(value: 1).progressViewStyle(.linear).tint(color)
            }
        }
    }
}
