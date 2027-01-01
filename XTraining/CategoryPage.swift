import SwiftUI

// 身体页点进去的二级页面共用的样子（specs/ui-rules.md 第 24 条）：
// 顶上一个本类颜色的大图形 → 一句结论 → 灰色说明 → 下面白卡片。整页只用自己那一类的颜色。

private struct CategoryTintKey: EnvironmentKey { static let defaultValue: Color? = nil }

extension EnvironmentValues {
    /// 这一页是哪一类；主按钮会跟着换成这个颜色，没有就是平时的强调色
    var categoryTint: Color? {
        get { self[CategoryTintKey.self] }
        set { self[CategoryTintKey.self] = newValue }
    }
}

extension View {
    func categoryPage(_ tint: Color) -> some View {
        background(CategoryGlow(tint: tint))
            .tint(tint)
            .environment(\.categoryTint, tint)
    }
}

/// 大圆环：进页面时长到位，只走一次
struct HeroRing<Center: View>: View {
    @Environment(\.colorScheme) private var scheme
    let progress: Double
    let tint: Color
    @ViewBuilder var center: Center
    @State private var grown = DemoMode.active || Motion.reduce

    static var size: CGFloat { 206 }
    static var line: CGFloat { 28 }

    var body: some View {
        let v = grown ? min(1, max(0, progress)) : 0
        ZStack {
            Circle().stroke(tint.opacity(scheme == .dark ? 0.24 : 0.17), lineWidth: Self.line)
            Circle()
                .trim(from: 0, to: v)
                .stroke(tint, style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(v > 0.004 ? 1 : 0)
                .animation(Motion.reduce ? nil : .spring(response: 0.9, dampingFraction: 0.9), value: v)
            center.padding(.horizontal, Self.line + 6)
        }
        .padding(Self.line / 2)
        .frame(width: Self.size, height: Self.size)
        .onAppear { if !grown { grown = true } }
    }
}

/// 一样一段的圆环（补剂）：吃一样亮一段
struct HeroSegmentRing<Center: View>: View {
    @Environment(\.colorScheme) private var scheme
    let done: Int
    let total: Int
    let tint: Color
    @ViewBuilder var center: Center
    @State private var grown = DemoMode.active || Motion.reduce

    var body: some View {
        let n = max(1, total)
        let line: CGFloat = 26
        // 圆头会多出半个线宽，段和段之间留出来
        let gap = n == 1 ? 0 : 0.062
        ZStack {
            ForEach(0..<n, id: \.self) { i in
                let a = Double(i) / Double(n) + gap / 2
                let b = Double(i + 1) / Double(n) - gap / 2
                let on = grown && i < done
                Circle()
                    .trim(from: a, to: max(a + 0.001, b))
                    .stroke(tint.opacity(scheme == .dark ? 0.24 : 0.17), style: StrokeStyle(lineWidth: line, lineCap: .round))
                Circle()
                    .trim(from: a, to: on ? max(a + 0.001, b) : a + 0.001)
                    .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .opacity(on ? 1 : 0)
                    .animation(Motion.reduce ? nil : .spring(response: 0.35, dampingFraction: 0.8).delay(Double(i) * 0.06), value: on)
            }
            .rotationEffect(.degrees(-90))
            center.padding(.horizontal, line + 6)
        }
        .padding(line / 2)
        .frame(width: 206, height: 206)
        .onAppear { if !grown { grown = true } }
    }
}

/// 大圆环中间的数字：圆体大数字 + 下面一行灰字
struct HeroNumber: View {
    let value: String
    var total: String? = nil
    let caption: String

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: value)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                if let total {
                    Text(verbatim: "/\(total)")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .contentTransition(.numericText())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(verbatim: caption)
                .font(.system(size: 14))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

/// 一句结论 + 灰色说明
struct HeroText: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
                .font(.system(size: 26, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.system(size: 16))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }
}

/// 二级页面顶上的结论怎么说。只按数据说话，没数据就说怎么开始
enum HeroCopy {
    struct Line: Equatable {
        let title: String
        var detail: String? = nil
    }

    static func diet(eaten: Nutrition, target: DietDayTarget, isChinese zh: Bool = AppLang.isChinese) -> Line {
        guard eaten.kcal > 0 else {
            return Line(title: zh ? "还没记吃的" : "Nothing logged yet", detail: zh ? "点下面的食物就能记。" : "Tap a food below to log it.")
        }
        let over = Int((eaten.kcal - target.kcal).rounded())
        let pLeft = Int((target.protein - eaten.protein).rounded())
        if over > 0 {
            return Line(
                title: zh ? "今天超出 \(over) kcal" : "\(over) kcal over",
                detail: pLeft > 0 ? (zh ? "蛋白还差 \(pLeft) g。" : "\(pLeft) g of protein to go.") : (zh ? "蛋白吃够了。" : "Protein goal met.")
            )
        }
        if pLeft > 0 {
            return Line(
                title: zh ? "蛋白还差 \(pLeft) g" : "\(pLeft) g of protein to go",
                detail: zh ? "已经吃了 \(Int(eaten.kcal.rounded())) kcal。" : "\(Int(eaten.kcal.rounded())) kcal eaten so far."
            )
        }
        return Line(title: zh ? "蛋白吃够了" : "Protein goal met", detail: zh ? "还能吃 \(-over) kcal。" : "\(-over) kcal left.")
    }

    /// left：还没处理的名字，按时段排好
    static func supplements(taken: Int, total: Int, left: [(slot: String, name: String)], isChinese zh: Bool = AppLang.isChinese) -> Line {
        guard !left.isEmpty else {
            return taken >= total
                ? Line(title: zh ? "今天都吃完了" : "All taken today")
                : Line(title: zh ? "今天都处理好了" : "All handled today", detail: zh ? "跳过了 \(total - taken) 样。" : "\(total - taken) skipped.")
        }
        let next = left.prefix(2).map { zh ? "\($0.slot)吃\($0.name)" : "\($0.slot): \($0.name)" }
        return Line(
            title: zh ? "还差 \(left.count) 样" : "\(left.count) left",
            detail: next.joined(separator: zh ? "，" : ", ") + (zh ? "。" : ".")
        )
    }

    /// last / previous：昨晚和前一晚睡了多少分钟
    static func sleep(lastMin: Double?, previousMin: Double?, goalMin: Double, isChinese zh: Bool = AppLang.isChinese) -> Line {
        guard let last = lastMin, last > 0 else {
            return Line(title: zh ? "昨晚没有睡眠数据" : "No sleep data last night", detail: zh ? "戴着手表或手环睡觉就有了。" : "Wear your watch or band to bed.")
        }
        func t(_ m: Double) -> String { SleepTile.formatDuration(m * 60, isChinese: zh) }
        let gap = goalMin - last
        let detail = gap > 5
            ? (zh ? "离 \(t(goalMin)) 的目标还差 \(t(gap))。" : "\(t(gap)) short of your \(t(goalMin)) goal.")
            : (zh ? "睡够了 \(t(goalMin)) 的目标。" : "You hit your \(t(goalMin)) goal.")
        guard let prev = previousMin, prev > 0 else {
            return Line(title: gap > 5 ? (zh ? "昨晚睡得不够" : "Short on sleep") : (zh ? "昨晚睡够了" : "Slept enough"), detail: detail)
        }
        let d = last - prev
        let title: String
        if abs(d) < 10 {
            title = zh ? "和前一晚差不多" : "About the same as the night before"
        } else if d > 0 {
            title = zh ? "比前一晚多睡 \(t(d))" : "\(t(d)) more than the night before"
        } else {
            title = zh ? "比前一晚少睡 \(t(-d))" : "\(t(-d)) less than the night before"
        }
        return Line(title: title, detail: detail)
    }

    static func steps(today: Double, goal: Int, isChinese zh: Bool = AppLang.isChinese) -> Line {
        let left = goal - Int(today.rounded())
        guard left > 0 else {
            return Line(title: zh ? "今天走够了" : "Goal reached", detail: zh ? "多走了 \(Health.formatIntWithCommas(-left)) 步。" : "\(Health.formatIntWithCommas(-left)) steps past your goal.")
        }
        // 按平常走路一分钟 100 步左右估
        let min = max(1, Int((Double(left) / 100).rounded(.up)))
        return Line(
            title: zh ? "再走 \(Health.formatIntWithCommas(left)) 步达标" : "\(Health.formatIntWithCommas(left)) steps to go",
            detail: zh ? "大约走 \(min) 分钟。" : "About \(min) minutes of walking."
        )
    }

    /// 体重：和 30 天前比
    static func weight(last: Double?, base: Double?, days: Int, isChinese zh: Bool = AppLang.isChinese) -> Line {
        guard let last else {
            return Line(title: zh ? "还没记过体重" : "No weight logged yet", detail: zh ? "早上起床空腹称最准。" : "Weigh in the morning, before eating.")
        }
        guard let base, days > 0 else {
            return Line(title: zh ? "记下第一次了" : "First entry saved", detail: zh ? "多记几次就能看出趋势。" : "Log a few more to see a trend.")
        }
        let d = ((last - base) * 10).rounded() / 10
        guard abs(d) >= 0.1 else {
            return Line(title: zh ? "\(days) 天没什么变化" : "Steady over \(days) days")
        }
        let perWeek = abs(d) / Double(days) * 7
        var detail: String? = nil
        if days >= 7 {
            let rate = fmtNum((perWeek * 10).rounded() / 10)
            detail = d < 0 && perWeek > last * 0.01
                ? (zh ? "平均每周掉 \(rate) kg，有点快，慢一点更能保住力量。" : "About \(rate) kg a week. Going slower helps keep strength.")
                : (zh ? "平均每周 \(rate) kg。" : "About \(rate) kg a week.")
        }
        return Line(
            title: d < 0
                ? (zh ? "\(days) 天轻了 \(fmtNum(-d)) kg" : "Down \(fmtNum(-d)) kg in \(days) days")
                : (zh ? "\(days) 天重了 \(fmtNum(d)) kg" : "Up \(fmtNum(d)) kg in \(days) days"),
            detail: detail
        )
    }
}
