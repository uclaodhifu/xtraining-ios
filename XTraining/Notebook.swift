import SwiftUI

// 本子风格（供记录训练页 EntryView / HandPad / GymLocationCard 使用）+ 涨跌计算
enum Paper {
    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let bg = dyn(UIColor(red: 0.984, green: 0.973, blue: 0.945, alpha: 1), UIColor(red: 0.15, green: 0.145, blue: 0.135, alpha: 1))
    static let rule = dyn(UIColor(red: 0.85, green: 0.89, blue: 0.94, alpha: 1), UIColor(white: 1, alpha: 0.09))
    static let margin = dyn(UIColor(red: 0.95, green: 0.65, blue: 0.65, alpha: 1), UIColor(red: 0.75, green: 0.35, blue: 0.35, alpha: 0.8))
    static let ink = dyn(UIColor(red: 0.114, green: 0.227, blue: 0.431, alpha: 1), UIColor(red: 0.62, green: 0.75, blue: 1, alpha: 1))
    static let pencil = dyn(UIColor(red: 0.62, green: 0.6, blue: 0.56, alpha: 1), UIColor(white: 0.58, alpha: 1))
    static func hand(_ size: CGFloat) -> Font { .custom("Noteworthy-Bold", size: size) }
}

enum Tone {
    static let up = Color(.systemGreen)
    static let down = Color(.systemRed)
    static let gold = Color(.systemGreen)
    static let first = Color.secondary

    static func num(_ t: Trend) -> Color {
        switch t {
        case .up: return Color(.systemGreen)
        case .down: return Color(.systemRed)
        default: return Color.primary
        }
    }

    static func fill(_ t: Trend, pr: Bool = false) -> Color {
        if pr { return up.opacity(0.14) }
        switch t {
        case .up: return up.opacity(0.12)
        case .down: return down.opacity(0.12)
        case .same: return Color.primary.opacity(0.05)
        case .none: return .clear
        }
    }

    static func text(_ t: Trend, pr: Bool = false) -> Color {
        if pr { return up }
        switch t {
        case .up: return up
        case .down: return down
        default: return .secondary
        }
    }
}

// 和上次比差多少：重量不同写 ±kg/lb，重量一样写 ±reps，都一样写“持平”
func deltaText(_ a: Exercise, _ b: Exercise?) -> String {
    guard let b else { return String(localized: "First") }
    let inLb = WU.lb(for: a.name)
    let unit = inLb ? "lb" : "kg"
    let d = a.best - b.best
    if abs(d) > 0.001 {
        let dispDiff = ((WU.display(a.best, inLb: inLb) - WU.display(b.best, inLb: inLb)) * 100).rounded() / 100
        let mag = abs(dispDiff) >= 0.01 ? fmtNum(abs(dispDiff)) : WU.deltaText(d, inLb: inLb)
        return (d > 0 ? "+" : "−") + mag + " " + unit
    }
    let ar = a.sets.filter { $0.weight == a.best }.map(\.reps).max() ?? 0
    let br = b.sets.filter { $0.weight == b.best }.map(\.reps).max() ?? 0
    let r = ar - br
    if abs(r) > 0.001 { return (r > 0 ? "+" : "−") + String(localized: "\(fmtNum(abs(r))) reps") }
    return String(localized: "Same")
}

// 一组和上次同一组比（涨跌判断用 kg 原值，差值按该动作显示单位先各自换算再相减）
func setDelta(_ cur: SetRow, _ prev: SetRow?, inLb: Bool = WU.lb) -> (String, Trend)? {
    guard !cur.w.trimmingCharacters(in: .whitespaces).isEmpty || !cur.r.trimmingCharacters(in: .whitespaces).isEmpty else {
        return nil
    }
    guard let w = Double(cur.w), let r = SetRow.total(cur.r) else { return nil }
    guard let p = prev, let pw = Double(p.w) else { return nil }
    let pr = SetRow.total(p.r) ?? 0
    if abs(w - pw) > 0.001 {
        let unit = inLb ? "lb" : "kg"
        let dispDiff = ((WU.display(w, inLb: inLb) - WU.display(pw, inLb: inLb)) * 100).rounded() / 100
        let mag = abs(dispDiff) >= 0.01 ? fmtNum(abs(dispDiff)) : WU.deltaText(w - pw, inLb: inLb)
        return ((w > pw ? "+" : "−") + mag + " " + unit, w > pw ? .up : .down)
    }
    if abs(r - pr) > 0.001 {
        let diff = fmtNum(abs(r - pr))
        let unitText = AppLang.isChinese ? "\(diff)次" : "\(diff) reps"
        return ((r > pr ? "+" : "−") + unitText, r > pr ? .up : .down)
    }
    return nil
}

// 纯文字涨跌提示（无底色方块、无彩色边框、字号 ≥12）
struct DeltaTag: View {
    let text: String
    let t: Trend
    var pr = false
    var body: some View {
        Text(pr ? "PR" : text)
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(pr ? Tone.up : Tone.text(t, pr: false))
    }
}

// 没练：细斜纹灰
struct Stripes: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.primary.opacity(0.03)))
            var p = Path(); var x: CGFloat = -size.height
            while x < size.width {
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 8
            }
            ctx.stroke(p, with: .color(.primary.opacity(0.05)), lineWidth: 2)
        }
    }
}

struct PaperCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.bg, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
    }
}

extension View {
    func paperCard() -> some View { modifier(PaperCard()) }
}
