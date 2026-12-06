import SwiftUI

// 本子风格 + 涨跌配色（11-26 方案）
// 部位色只用在标题和小圆点；格子底色专门表示涨跌：进步浅绿、退步浅红、持平浅灰、新纪录金色、没练斜纹灰
enum Paper {
    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let bg = dyn(UIColor(red: 0.984, green: 0.973, blue: 0.945, alpha: 1), UIColor(red: 0.15, green: 0.145, blue: 0.135, alpha: 1))
    static let rule = dyn(UIColor(red: 0.85, green: 0.89, blue: 0.94, alpha: 1), UIColor(white: 1, alpha: 0.09))
    static let margin = dyn(UIColor(red: 0.95, green: 0.65, blue: 0.65, alpha: 1), UIColor(red: 0.75, green: 0.35, blue: 0.35, alpha: 0.8))
    static let ink = dyn(UIColor(red: 0.114, green: 0.227, blue: 0.431, alpha: 1), UIColor(red: 0.62, green: 0.75, blue: 1, alpha: 1))
    static let pencil = dyn(UIColor(red: 0.62, green: 0.6, blue: 0.56, alpha: 1), UIColor(white: 0.58, alpha: 1))
    // iOS 自带的手写风字体，只用来写数字
    static func hand(_ size: CGFloat) -> Font { .custom("Noteworthy-Bold", size: size) }
}

enum Tone {
    static let up = Color(hex: 0x2f9e44), down = Color(hex: 0xe03131), gold = Color(hex: 0xf5a700)
    static let first = Color(hex: 0x339af0)   // 首次：蓝
    // 记录页今天的数字：涨绿跌红，夜间用亮一点的颜色
    static func num(_ t: Trend) -> Color {
        Color(UIColor { tc in
            let dark = tc.userInterfaceStyle == .dark
            switch t {
            case .up: return UIColor(Color(hex: dark ? 0x8ce99a : 0x2f9e44))
            case .down: return UIColor(Color(hex: dark ? 0xffa8a8 : 0xe03131))
            default: return UIColor(Paper.ink)
            }
        })
    }
    static func fill(_ t: Trend, pr: Bool = false) -> Color {
        if pr { return gold.opacity(0.22) }
        switch t {
        case .up: return up.opacity(0.14)
        case .down: return down.opacity(0.12)
        case .same: return Color.primary.opacity(0.06)
        case .none: return .clear
        }
    }
    static func text(_ t: Trend, pr: Bool = false) -> Color {
        if pr { return Color(hex: 0xb07800) }
        switch t { case .up: return up; case .down: return down; default: return .primary }
    }
}

// 和上次比差多少：重量不同写 ±kg/lb，重量一样写 ±reps，都一样写“持平”
func deltaText(_ a: Exercise, _ b: Exercise?) -> String {
    guard let b else { return String(localized: "First") }
    let d = a.best - b.best
    if abs(d) > 0.001 { return (d > 0 ? "+" : "−") + WU.deltaText(d) + WU.s }
    let ar = a.sets.filter { $0.weight == a.best }.map(\.reps).max() ?? 0
    let br = b.sets.filter { $0.weight == b.best }.map(\.reps).max() ?? 0
    let r = ar - br
    if abs(r) > 0.001 { return (r > 0 ? "+" : "−") + String(localized: "\(fmtNum(abs(r))) reps") }
    return String(localized: "Same")
}

// 一组和上次同一组比
func setDelta(_ cur: SetRow, _ prev: SetRow?) -> (String, Trend)? {
    guard let w = Double(cur.w), let r = SetRow.total(cur.r) else { return nil }
    guard let p = prev, let pw = Double(p.w) else { return (String(localized: "First"), .up) }
    let pr = SetRow.total(p.r) ?? 0
    if abs(w - pw) > 0.001 { return ((w > pw ? "+" : "−") + WU.deltaText(w - pw) + WU.s, w > pw ? .up : .down) }
    if abs(r - pr) > 0.001 { return ((r > pr ? "+" : "−") + String(localized: "\(fmtNum(abs(r - pr))) reps"), r > pr ? .up : .down) }
    return (String(localized: "Same"), .same)
}

struct DeltaTag: View {
    let text: String
    let t: Trend
    var pr = false
    var body: some View {
        let isFirst = text == String(localized: "First")
        Text(pr ? String(localized: "★ PR") : (t == .same ? "= " + text : text))
            .font(.system(size: 11, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(isFirst && !pr ? Tone.first : Tone.text(t, pr: pr))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(pr ? Tone.gold.opacity(0.25) : isFirst ? Tone.first.opacity(0.14) : (t == .same ? Color.primary.opacity(0.07) : Tone.fill(t))))
    }
}

// 没练：斜纹灰，和“空着”区分开
struct Stripes: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.primary.opacity(0.035)))
            var p = Path(); var x: CGFloat = -size.height
            while x < size.width { p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0)); x += 8 }
            ctx.stroke(p, with: .color(.primary.opacity(0.06)), lineWidth: 3)
        }
    }
}

// 本子纸的卡片：和动作卡片同一个米白底，整页颜色统一
struct PaperCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content.padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.bg, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
    }
}
extension View { func paperCard() -> some View { modifier(PaperCard()) } }
