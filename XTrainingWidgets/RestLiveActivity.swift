import ActivityKit
import SwiftUI
import WidgetKit

@main
struct XTrainingWidgets: WidgetBundle {
    var body: some Widget {
        RestLiveActivity()
        CardioLiveActivity()
    }
}

// 力量训练组间休息：灵动岛 + 锁屏（哑铃+组数 / 强调色圆环倒数 / 下一组重量 / +30秒与跳过 LiveActivityIntent / 右上角保留心率与恢复线）
struct RestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestAttributes.self) { ctx in
            RestLockScreenCardView(s: ctx.state)
                .activityBackgroundTint(LiveActivityPalette.cardBG.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let s = ctx.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RestIslandHeaderLeadingView(s: s)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestIslandHeaderTrailingView(s: s)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    RestIslandBottomView(s: s)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                }
            } compactLeading: {
                RestIslandCompactLeadingView(s: s)
            } compactTrailing: {
                RestIslandCompactTrailingView(s: s)
            } minimal: {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(LiveActivityPalette.accent)
            }
            .keylineTint(LiveActivityPalette.accent)
        }
    }
}
