import SwiftUI

// 保留基础色调辅助与涨跌计算（已按 specs/ui-rules.md 去除彩色底块与 emoji，字号 ≥12）
enum Paper {
    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let bg = dyn(UIColor(red: 0.957, green: 0.953, blue: 0.969, alpha: 1), UIColor(white: 0.08, alpha: 1))
    static let rule = dyn(UIColor(white: 0, alpha: 0.07), UIColor(white: 1, alpha: 0.09))
    static let margin = dyn(UIColor(white: 0, alpha: 0.08), UIColor(white: 1, alpha: 0.10))
    static let ink = dyn(.label, .label)
    static let pencil = dyn(.secondaryLabel, .secondaryLabel)
    static func hand(_ size: CGFloat) -> Font { .system(size: max(12, size), weight: .semibold) }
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
    let d = a.best - b.best
    if abs(d) > 0.001 { return (d > 0 ? "+" : "−") + WU.deltaText(d) + " " + WU.s }
    let ar = a.sets.filter { $0.weight == a.best }.map(\.reps).max() ?? 0
    let br = b.sets.filter { $0.weight == b.best }.map(\.reps).max() ?? 0
    let r = ar - br
    if abs(r) > 0.001 { return (r > 0 ? "+" : "−") + String(localized: "\(fmtNum(abs(r))) reps") }
    return String(localized: "Same")
}

// 一组和上次同一组比
func setDelta(_ cur: SetRow, _ prev: SetRow?) -> (String, Trend)? {
    guard !cur.w.trimmingCharacters(in: .whitespaces).isEmpty || !cur.r.trimmingCharacters(in: .whitespaces).isEmpty else {
        return nil
    }
    guard let w = Double(cur.w), let r = SetRow.total(cur.r) else { return nil }
    guard let p = prev, let pw = Double(p.w) else { return nil }
    let pr = SetRow.total(p.r) ?? 0
    if abs(w - pw) > 0.001 {
        return ((w > pw ? "+" : "−") + WU.deltaText(w - pw) + " " + WU.s, w > pw ? .up : .down)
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
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(in: shape)
    }
}

extension View {
    func paperCard() -> some View { modifier(PaperCard()) }
}
