import SwiftUI
import UIKit

/// DemoMode 专用灵动岛收起态 / 展开态 / 锁屏态预览页（复用 Shared/LiveActivityCardViews.swift 真实小组件视图）
struct LiveActivityShowcaseView: View {
    enum Kind {
        case cardio
        case rest
        case lockMusicRest
        case lockMusicSet
    }

    @Environment(\.colorScheme) private var colorScheme
    let kind: Kind

    private var isZh: Bool { AppLang.isChinese }

    private var previewArtworkContext: (baseURL: URL, fileName: String?) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("xt-lock-preview", isDirectory: true)
        let cover = Self.makeSampleAlbumCover()
        let file = RestArtworkStore.saveArtwork(cover, trackID: "demo-midnight-engine", baseURL: base)
        return (base, file)
    }

    private static func makeSampleAlbumCover() -> UIImage {
        let size = CGSize(width: 240, height: 240)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.96, green: 0.22, blue: 0.48, alpha: 1).cgColor,
                UIColor(red: 0.50, green: 0.16, blue: 0.88, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.09, blue: 0.22, alpha: 1).cgColor,
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 240, y: 240), options: [])
            }
            // 唱片光环与中心圆，明确区分真实图片与默认音符色块
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.26).cgColor)
            cg.setLineWidth(6)
            cg.strokeEllipse(in: CGRect(x: 36, y: 36, width: 168, height: 168))
            cg.setFillColor(UIColor.white.withAlphaComponent(0.18).cgColor)
            cg.fillEllipse(in: CGRect(x: 76, y: 76, width: 88, height: 88))
            cg.setFillColor(UIColor(red: 0.12, green: 0.10, blue: 0.20, alpha: 1).cgColor)
            cg.fillEllipse(in: CGRect(x: 102, y: 102, width: 36, height: 36))
        }
    }

    var body: some View {
        let now = Date()
        VStack(spacing: 24) {
            Text(headerTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 12)

            switch kind {
            case .cardio:
                cardioShowcase(now: now)
            case .rest:
                restLegacyShowcase(now: now)
            case .lockMusicRest:
                lockMusicShowcase(now: now, inSet: false)
            case .lockMusicSet:
                lockMusicShowcase(now: now, inSet: true)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PageBackground())
    }

    private var headerTitle: String {
        switch kind {
        case .cardio:
            return isZh ? "有氧灵动岛 · 收起与展开预览" : "Cardio Live Activity Preview"
        case .rest:
            return isZh ? "力量组间休息灵动岛 · 收起与展开预览" : "Rest Live Activity Preview"
        case .lockMusicRest:
            return isZh ? "锁屏训练音乐卡 · 休息中" : "Lock Screen Music Card · Resting"
        case .lockMusicSet:
            return isZh ? "锁屏训练音乐卡 · 做组中" : "Lock Screen Music Card · In Set"
        }
    }

    @ViewBuilder
    private func cardioShowcase(now: Date) -> some View {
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
    }

    @ViewBuilder
    private func restLegacyShowcase(now: Date) -> some View {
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

    @ViewBuilder
    private func lockMusicShowcase(now: Date, inSet: Bool) -> some View {
        let art = previewArtworkContext
        let music = RestMusicState(
            title: "Midnight Engine",
            artist: "Neon Rail",
            isPlaying: true,
            tintHex: 0xE5337A,
            hadPR: true,
            elapsed: 78,
            duration: 214,
            sampledAt: now,
            artworkFile: art.fileName
        )
        let state = RestAttributes.ContentState(
            start: now.addingTimeInterval(-36),
            end: now.addingTimeInterval(84),
            exercise: isZh ? "深蹲" : "Squat",
            bpm: nil,
            line: nil,
            setIndex: 2,
            setTotal: 4,
            nextWeight: "102.5 kg",
            nextReps: 8,
            isChinese: isZh,
            daySetsDone: 7,
            daySetsTotal: 22,
            music: music,
            phase: inSet ? "set" : "rest",
            setStartedAt: inSet ? now.addingTimeInterval(-42) : nil,
            workoutStartedAt: now.addingTimeInterval(-38 * 60)
        )

        VStack(spacing: 8) {
            Text(isZh ? "灵动岛收起态" : "Dynamic Island Compact")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 0) {
                RestIslandCompactLeadingView(s: state, artworkBaseURL: art.baseURL)
                Spacer(minLength: 20)
                RestIslandCompactTrailingView(s: state, renderStaticRingForPreview: true)
            }
            .padding(.horizontal, 14)
            .frame(width: 264, height: 40)
            .background(Color.black, in: Capsule())
            .environment(\.colorScheme, .dark)
        }

        VStack(spacing: 8) {
            Text(inSet
                 ? (isZh ? "锁屏卡 · 做组中（真实封面）" : "Lock Screen · In Set (Real Artwork)")
                 : (isZh ? "锁屏卡 · 休息中（真实封面）" : "Lock Screen · Resting (Real Artwork)"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            RestLockScreenCardView(s: state, artworkBaseURL: art.baseURL)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(RestLockPalette.background)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.5)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.12), radius: 20, y: 8)
        }
    }
}
