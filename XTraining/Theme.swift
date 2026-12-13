import SwiftUI
import UIKit

// 首页「身体数据」小卡固定配色（PR2 新配色：白天淡色卡 + 鲜明图标/单位，夜间纯黑底 + #1C1C1E 深灰卡 + 鲜艳色）
enum TileColor {
    static func dynamic(light: UInt, dark: UInt) -> UIColor {
        UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        }
    }

    static let weightUIColor = dynamic(light: 0x1F9D68, dark: 0x30D158)
    static let volumeUIColor = dynamic(light: 0x79A81E, dark: 0xFFD60A)
    static let prUIColor = dynamic(light: 0xE57A1F, dark: 0xFF9F0A)
    static let streakUIColor = dynamic(light: 0xF07C00, dark: 0xFF9F0A)
    static let supplementPendingUIColor = dynamic(light: 0x2E7CF6, dark: 0x64D2FF)
    static let supplementDoneUIColor = dynamic(light: 0x1F9D68, dark: 0x30D158)
    static let sleepUIColor = dynamic(light: 0x6E56CF, dark: 0xBF5AF2)
    static let stepsUIColor = dynamic(light: 0xE57A1F, dark: 0xFF9F0A)
    static let dietUIColor = dynamic(light: 0x2E7CF6, dark: 0x64D2FF)

    static var weight: Color { Color(uiColor: weightUIColor) }
    static var volume: Color { Color(uiColor: volumeUIColor) }
    static var pr: Color { Color(uiColor: prUIColor) }
    static var streak: Color { Color(uiColor: streakUIColor) }
    static var supplementPending: Color { Color(uiColor: supplementPendingUIColor) }
    static var supplementDone: Color { Color(uiColor: supplementDoneUIColor) }
    static var sleep: Color { Color(uiColor: sleepUIColor) }
    static var steps: Color { Color(uiColor: stepsUIColor) }
    static var diet: Color { Color(uiColor: dietUIColor) }

    // 首页四张核心数据卡淡色底（白天淡色，夜间统一深灰 #1C1C1E）
    enum SurfaceKind {
        case weight, volume, pr, supplements, streak, sleep, steps, diet
    }

    static func surfaceUIColor(_ kind: SurfaceKind) -> UIColor {
        let lightHex: UInt
        switch kind {
        case .weight: lightHex = 0xE2F3EC       // 薄荷淡底
        case .volume: lightHex = 0xEDF5D9       // 浅黄绿淡底
        case .pr: lightHex = 0xFCECE1           // 蜜桃淡底
        case .supplements: lightHex = 0xE8EEF9  // 雾蓝淡底
        case .streak: lightHex = 0xFDF1DF       // 暖杏淡底
        case .sleep: lightHex = 0xEFEAFF        // 淡紫底
        case .steps: lightHex = 0xFDF0E2        // 浅橙底
        case .diet: lightHex = 0xE7F2FB         // 浅蓝底
        }
        return dynamic(light: lightHex, dark: 0x1C1C1E)
    }

    static func surface(_ kind: SurfaceKind) -> Color {
        Color(uiColor: surfaceUIColor(kind))
    }
}

// 全局唯一强调色与页面底色定义（specs/ui-rules.md + PR2 新配色）
enum Theme {
    static var accent: Color { Skin.current.accent }

    static func bg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : Color(hex: 0xF4F3F7)
    }

    /// 顶部环境光：白天淡薄荷（左上）+ 淡奶油（右上）；夜间纯黑底上的微弱环境晕染
    static func ambientGlowMint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x224A38).opacity(0.24) : Color(hex: 0xBFEAD9).opacity(0.55)
    }

    static func ambientGlowCream(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x5C1D2E).opacity(0.26) : Color(hex: 0xFCE6D2).opacity(0.55)
    }

    /// 夜间深灰卡片基准色 #1C1C1E
    static let darkCardBase = Color(hex: 0x1C1C1E)

    /// 底栏选中胶囊颜色：白天纯黑底白字，夜间纯白底黑字
    static func tabSelectedFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : .black
    }

    static func tabSelectedInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }

    // 品牌时刻唯一渐变（首页渐变 X 大卡：橙 → 粉 → 紫）
    static let heroXGradient = LinearGradient(
        colors: [Color(hex: 0xFF7A2F), Color(hex: 0xF43F6E), Color(hex: 0x9B2C9B)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// 配色主题（和白天/夜间分开选）
enum Skin: String, CaseIterable, Identifiable {
    case ins, x, tiktok, sunset, mint, ocean
    var id: String { rawValue }
    var name: String {
        switch self {
        case .ins: return String(localized: "Neon")
        case .x: return String(localized: "Mono")
        case .tiktok: return String(localized: "Electric")
        case .sunset: return String(localized: "Sunset")
        case .mint: return String(localized: "Mint")
        case .ocean: return String(localized: "Ocean")
        }
    }
    var colors: [Color] {
        switch self {
        case .ins: return [Color(hex: 0xff7a2f), Color(hex: 0xf43f6e), Color(hex: 0x9b2c9b)]
        case .x: return [Color(.label), Color(.label).opacity(0.8)]
        case .tiktok: return [Color(hex: 0x25f4ee), Color(hex: 0xfe2c55)]
        case .sunset: return [Color(hex: 0xffb347), Color(hex: 0xff5e3a)]
        case .mint: return [Color(hex: 0x5be7a9), Color(hex: 0x00a37a)]
        case .ocean: return [Color(hex: 0x5ac8fa), Color(hex: 0x3a5bff)]
        }
    }
    var accent: Color {
        switch self {
        case .ins: return Color(hex: 0xf43f6e)
        case .x: return Color(hex: 0x1d9bf0)
        case .tiktok: return Color(hex: 0xfe2c55)
        case .sunset: return Color(hex: 0xff5e3a)
        case .mint: return Color(hex: 0x00a37a)
        case .ocean: return Color(hex: 0x3a5bff)
        }
    }
    var ink: Color { self == .x ? Color(.systemBackground) : .white }
    var blobs: [Color] {
        switch self {
        case .ins: return [Color(hex: 0xff7a2f), Color(hex: 0xf43f6e), Color(hex: 0x9b2c9b)]
        case .x: return [Color.gray, Color.gray, Color(hex: 0x1d9bf0)]
        case .tiktok: return [Color(hex: 0x25f4ee), Color(hex: 0xfe2c55), Color(hex: 0x25f4ee)]
        case .sunset: return [Color(hex: 0xffb347), Color(hex: 0xff5e3a), Color(hex: 0xffd166)]
        case .mint: return [Color(hex: 0x5be7a9), Color(hex: 0x00a37a), Color(hex: 0x5ac8fa)]
        case .ocean: return [Color(hex: 0x5ac8fa), Color(hex: 0x3a5bff), Color(hex: 0xaf52de)]
        }
    }
    var swatch: LinearGradient { LinearGradient(colors: colors, startPoint: .bottomLeading, endPoint: .topTrailing) }
    static var current: Skin { Skin(rawValue: UserDefaults.standard.string(forKey: "skin") ?? "") ?? .ins }
}

// 兼容旧配置保留（无装饰性循环动画）
enum BadgeFX { case bounce, pulse, wave, spin, beat, float, shake }

struct BadgeDef: Identifiable {
    let id: String
    let label: String
    let symbol: String
    let color: Color
    let fx: BadgeFX
}

enum Badges {
    static var all: [BadgeDef] { [
        BadgeDef(id: "fire", label: String(localized: "Fire"), symbol: "flame.fill", color: .secondary, fx: .bounce),
        BadgeDef(id: "bolt", label: String(localized: "Bolt"), symbol: "bolt.fill", color: .secondary, fx: .pulse),
        BadgeDef(id: "bell", label: String(localized: "Iron"), symbol: "dumbbell.fill", color: .secondary, fx: .shake),
        BadgeDef(id: "heart", label: String(localized: "Pulse"), symbol: "heart.fill", color: .secondary, fx: .beat),
        BadgeDef(id: "star", label: String(localized: "Star"), symbol: "star.fill", color: .secondary, fx: .spin),
        BadgeDef(id: "crown", label: String(localized: "Crown"), symbol: "crown.fill", color: .secondary, fx: .float),
        BadgeDef(id: "cup", label: String(localized: "Trophy"), symbol: "trophy.fill", color: .secondary, fx: .bounce),
        BadgeDef(id: "drop", label: String(localized: "Sweat"), symbol: "drop.fill", color: .secondary, fx: .float),
        BadgeDef(id: "run", label: String(localized: "Sprint"), symbol: "figure.run", color: .secondary, fx: .shake),
        BadgeDef(id: "muscle", label: String(localized: "Power"), symbol: "figure.strengthtraining.traditional", color: .secondary, fx: .bounce),
        BadgeDef(id: "spark", label: String(localized: "Spark"), symbol: "sparkles", color: .secondary, fx: .pulse),
        BadgeDef(id: "gem", label: String(localized: "Gem"), symbol: "diamond.fill", color: .secondary, fx: .spin),
        BadgeDef(id: "wave", label: String(localized: "Rhythm"), symbol: "waveform", color: .secondary, fx: .wave),
        BadgeDef(id: "zz", label: String(localized: "Rest"), symbol: "moon.zzz.fill", color: .secondary, fx: .float),
    ] }
    static func find(_ id: String) -> BadgeDef? { all.first { $0.id == id } }
}

struct BadgeView: View {
    let id: String
    var size: CGFloat = 22
    var body: some View {
        if let b = Badges.find(id) {
            Image(systemName: b.symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

// 默认的 X TRAINING 字标（静态干净，无装饰性闪烁）
struct XLogo: View {
    var size: CGFloat = 28
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: "X")
                .font(.system(size: size * 1.12, weight: .black))
                .italic()
                .foregroundStyle(Theme.heroXGradient)
            Text(verbatim: "TRAINING")
                .font(.system(size: size * 0.82, weight: .heavy))
                .kerning(1.2)
                .foregroundStyle(.primary)
        }
    }
}

// 完成训练时的轻量反馈层
struct Confetti: View {
    let start = Date()
    private let bits: [(x: Double, speed: Double, spin: Double, size: Double, delay: Double)] = (0..<48).map { _ in
        (Double.random(in: 0...1), Double.random(in: 260...480), Double.random(in: -5...5), Double.random(in: 6...10), Double.random(in: 0...0.4))
    }
    var body: some View {
        TimelineView(.animation) { ctx in
            Canvas { g, size in
                let t = ctx.date.timeIntervalSince(start)
                for b in bits {
                    let tt = t - b.delay
                    guard tt > 0 else { continue }
                    let y = -20 + b.speed * tt + 120 * tt * tt
                    guard y < size.height + 20 else { continue }
                    let x = b.x * size.width + sin(tt * 3 + b.spin) * 20
                    var gg = g
                    gg.translateBy(x: x, y: y)
                    gg.rotate(by: .radians(tt * b.spin))
                    gg.fill(Path(CGRect(x: -b.size / 2, y: -b.size / 4, width: b.size, height: b.size / 2)), with: .color(Theme.accent))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}
