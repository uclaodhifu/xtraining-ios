import ActivityKit
import SwiftUI
import WidgetKit

// 有氧训练：灵动岛 + 锁屏（支持收起黄色进度环/计时/心率、展开大计时/距离配速/进度条/暂停结束 LiveActivityIntent）
struct CardioLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CardioActivityAttributes.self) { ctx in
            CardioLockScreenCardView(attr: ctx.attributes, s: ctx.state)
                .activityBackgroundTint(LiveActivityPalette.cardBG.opacity(0.92))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let a = ctx.attributes, s = ctx.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CardioIslandHeaderLeadingView(attr: a, s: s)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CardioIslandHeaderTrailingView(s: s)
                        .padding(.trailing, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    CardioIslandBottomView(attr: a, s: s)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                }
            } compactLeading: {
                CardioIslandCompactLeadingView(attr: a, s: s)
            } compactTrailing: {
                CardioIslandCompactTrailingView(s: s)
            } minimal: {
                Image(systemName: a.symbol)
                    .foregroundStyle(s.isPaused ? Color.secondary : LiveActivityPalette.yellow)
            }
            .keylineTint(LiveActivityPalette.accent)
        }
    }
}
