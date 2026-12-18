import SwiftUI

/// DemoMode 专用灵动岛收起态 / 展开态 / 锁屏态预览页（复用 Shared/LiveActivityCardViews.swift 真实小组件视图）
struct LiveActivityShowcaseView: View {
    enum Kind {
        case cardio
        case rest
    }

    @Environment(\.colorScheme) private var colorScheme
    let kind: Kind

    private var isZh: Bool { AppLang.isChinese }

    var body: some View {
        let now = Date()
        VStack(spacing: 24) {
            Text(kind == .cardio
                 ? (isZh ? "有氧灵动岛 · 收起与展开预览" : "Cardio Live Activity Preview")
                 : (isZh ? "力量组间休息灵动岛 · 收起与展开预览" : "Rest Live Activity Preview"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 12)

            if kind == .cardio {
                let attr = CardioActivityAttributes(
                    sportRaw: CardioSportKind.outdoorRun.rawValue,
                    title: CardioSportKind.outdoorRun.title(isChinese: isZh),
                    symbol: CardioSportKind.outdoorRun.symbolName,
                    isChinese: isZh
                )
                let state = CardioLiveActivityLogic.makeState(
                    elapsed: 12 * 60 + 39,
                    isPaused: false,
                    bpm: 144,
                    hrDisconnected: false,
                    distanceMeters: 2260,
                    kcal: 148,
                    goalMinutes: 30,
                    now: now
                )

                // 1. 灵动岛收起态
                VStack(spacing: 8) {
                    Text(isZh ? "收起态（Compact）" : "Compact")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 0) {
                        CardioIslandCompactLeadingView(attr: attr, s: state, renderStaticRingForPreview: true)
                        Spacer(minLength: 28)
                        CardioIslandCompactTrailingView(s: state)
                    }
                    .padding(.horizontal, 14)
                    .frame(width: 240, height: 38)
                    .background(Color.black, in: Capsule())
                    .environment(\.colorScheme, .dark)
                }

                // 2. 灵动岛展开态 / 锁屏态
                VStack(spacing: 8) {
                    Text(isZh ? "展开态 / 锁屏态（Expanded & Lock Screen）" : "Expanded & Lock Screen")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    CardioLockScreenCardView(attr: attr, s: state)
                        .background(
                            RoundedRectangle(cornerRadius: 36, style: .continuous)
                                .fill(Color.black)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 36, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                        )
                        .environment(\.colorScheme, .dark)
                }
            } else {
                let state = RestAttributes.ContentState(
                    start: now.addingTimeInterval(-36),
                    end: now.addingTimeInterval(84),
                    exercise: isZh ? "杠铃卧推" : "Barbell Bench Press",
                    bpm: 132,
                    line: 115,
                    setIndex: 3,
                    setTotal: 5,
                    nextWeight: "80 kg",
                    nextReps: 8,
                    isChinese: isZh
                )

                // 1. 灵动岛收起态
                VStack(spacing: 8) {
                    Text(isZh ? "收起态（Compact）" : "Compact")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 0) {
                        RestIslandCompactLeadingView(s: state)
                        Spacer(minLength: 28)
                        RestIslandCompactTrailingView(s: state, renderStaticRingForPreview: true)
                    }
                    .padding(.horizontal, 14)
                    .frame(width: 240, height: 38)
                    .background(Color.black, in: Capsule())
                    .environment(\.colorScheme, .dark)
                }

                // 2. 灵动岛展开态 / 锁屏态
                VStack(spacing: 8) {
                    Text(isZh ? "展开态 / 锁屏态（Expanded & Lock Screen）" : "Expanded & Lock Screen")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    RestLockScreenCardView(s: state)
                        .background(
                            RoundedRectangle(cornerRadius: 36, style: .continuous)
                                .fill(Color.black)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 36, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                        )
                        .environment(\.colorScheme, .dark)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PageBackground())
    }
}
