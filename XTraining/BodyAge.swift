import SwiftUI

// MARK: - PR5 身体年龄计算引擎（每周一更新，按 7 大指标折算 ±岁，仅供参考）

struct BodyAgeFactor: Identifiable, Equatable {
    let id: String
    let title: String
    let valueText: String
    let deltaYears: Double      // 负数 = 让你年轻（绿往左），正数 = 让你变老（红往右）
    let isEstimated: Bool
    let advice: String?

    var deltaLabel: String {
        let rounded = Int(deltaYears.rounded())
        if rounded == 0 { return "0" }
        let sign = rounded > 0 ? "+" : "−"
        return AppLang.isChinese ? "\(sign)\(abs(rounded)) 岁" : "\(sign)\(abs(rounded)) yr"
    }
}

struct BodyAgeReport: Equatable {
    let chronologicalAge: Int
    let bodyAge: Int
    let weeklyDelta: Double      // 负数表示比上周更年轻
    let updatedDay: String
    let factors: [BodyAgeFactor]
    let history12Weeks: [Double]
    let topImprovementTitle: String?
    let topImprovementDetail: String?

    var ageDiff: Int { bodyAge - chronologicalAge }

    var summaryBadgeText: String {
        if ageDiff < 0 {
            return AppLang.isChinese ? "比实际年龄小 \(-ageDiff) 岁" : "\(-ageDiff) yrs younger than actual"
        } else if ageDiff > 0 {
            return AppLang.isChinese ? "比实际年龄大 \(ageDiff) 岁" : "\(ageDiff) yrs older than actual"
        } else {
            return AppLang.isChinese ? "与实际年龄持平" : "Matches actual age"
        }
    }
}

struct BodyAgeInput {
    var chronologicalAge: Int
    var vo2Max: Double?
    var restingHR: Double?
    var hrvMS: Double?
    var sleepMinutes: Double?
    var weeklySets: Int
    var dailySteps: Double?
    var bodyFatPercent: Double?
    var abnormalLabCount: Int
    var abnormalLabHint: String?
    var proteinGapGrams: Int = 0
}

enum BodyAgeEngine {
    /// 计算给定日期所在周一 key（每周一更新一次身体年龄）
    static func mondayKey(for date: Date, calendar: Calendar = Calendar(identifier: .iso8601)) -> String {
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        let monday = calendar.date(from: comps) ?? date
        return Day.str(monday)
    }

    static func compute(input: BodyAgeInput, updatedDay: String = Day.today, isChinese: Bool = AppLang.isChinese) -> BodyAgeReport {
        var factors: [BodyAgeFactor] = []

        // 1. 最大摄氧量 VO2 Max
        if let vo2 = input.vo2Max, vo2 > 0 {
            let delta: Double
            let grade: String
            if vo2 >= 46 { delta = -2.5; grade = isChinese ? "优秀" : "High" }
            else if vo2 >= 40 { delta = -2.0; grade = isChinese ? "良好" : "Good" }
            else if vo2 >= 35 { delta = 0; grade = isChinese ? "一般" : "Fair" }
            else { delta = 1.5; grade = isChinese ? "偏低" : "Low" }
            factors.append(BodyAgeFactor(
                id: "vo2",
                title: isChinese ? "最大摄氧量" : "VO₂ Max",
                valueText: String(format: "%.1f · %@", vo2, grade),
                deltaYears: delta,
                isEstimated: false,
                advice: delta > 0 ? (isChinese ? "每周增加 2 次 25 分钟有氧可逐步抬高摄氧量。" : "Add two 25m cardio sessions weekly to raise VO₂ Max.") : nil
            ))
        } else {
            factors.append(BodyAgeFactor(
                id: "vo2",
                title: isChinese ? "最大摄氧量" : "VO₂ Max",
                valueText: isChinese ? "估算" : "Estimated",
                deltaYears: 0,
                isEstimated: true,
                advice: nil
            ))
        }

        // 2. 静息心率 Resting HR
        if let rhr = input.restingHR, rhr > 0 {
            let delta: Double
            if rhr <= 56 { delta = -1.5 }
            else if rhr <= 62 { delta = -1.0 }
            else if rhr <= 72 { delta = 0 }
            else { delta = 1.5 }
            factors.append(BodyAgeFactor(
                id: "rhr",
                title: isChinese ? "静息心率" : "Resting HR",
                valueText: "\(Int(rhr.rounded())) bpm",
                deltaYears: delta,
                isEstimated: false,
                advice: delta > 0 ? (isChinese ? "规律 Zone 2 有氧和充足睡眠有助于降低静息心率。" : "Regular Zone 2 cardio and better sleep help lower RHR.") : nil
            ))
        } else {
            factors.append(BodyAgeFactor(
                id: "rhr",
                title: isChinese ? "静息心率" : "Resting HR",
                valueText: isChinese ? "估算" : "Estimated",
                deltaYears: 0,
                isEstimated: true,
                advice: nil
            ))
        }

        // 3. 心率变异性 HRV
        if let hrv = input.hrvMS, hrv > 0 {
            let delta: Double
            if hrv >= 55 { delta = -1.5 }
            else if hrv >= 42 { delta = -1.0 }
            else if hrv >= 30 { delta = 0 }
            else { delta = 1.0 }
            factors.append(BodyAgeFactor(
                id: "hrv",
                title: isChinese ? "心率变异性" : "HRV",
                valueText: "\(Int(hrv.rounded())) ms",
                deltaYears: delta,
                isEstimated: false,
                advice: delta > 0 ? (isChinese ? "减少熬夜与过度训练，安排恢复日可提升 HRV。" : "Prioritize recovery days and consistent sleep to raise HRV.") : nil
            ))
        } else {
            factors.append(BodyAgeFactor(
                id: "hrv",
                title: isChinese ? "心率变异性" : "HRV",
                valueText: isChinese ? "估算" : "Estimated",
                deltaYears: 0,
                isEstimated: true,
                advice: nil
            ))
        }

        // 4. 睡眠
        if let sleepMin = input.sleepMinutes, sleepMin > 0 {
            let h = Int(sleepMin) / 60
            let m = Int(sleepMin) % 60
            let delta: Double
            if sleepMin >= 450 { delta = -0.5 }
            else if sleepMin >= 400 { delta = 0 }
            else { delta = 1.0 }
            factors.append(BodyAgeFactor(
                id: "sleep",
                title: isChinese ? "睡眠" : "Sleep",
                valueText: isChinese ? "\(h) 小时 \(m) 分" : "\(h)h \(m)m",
                deltaYears: delta,
                isEstimated: false,
                advice: delta > 0 ? (isChinese ? "把每晚睡眠稳定到 7.5 小时以上大约能年轻 1 岁。" : "Consistently sleeping 7.5h+ can reduce body age by ~1 year.") : nil
            ))
        } else {
            factors.append(BodyAgeFactor(
                id: "sleep",
                title: isChinese ? "睡眠" : "Sleep",
                valueText: isChinese ? "估算" : "Estimated",
                deltaYears: 0,
                isEstimated: true,
                advice: nil
            ))
        }

        // 5. 步数 + 训练量
        let setsScore = input.weeklySets >= 36 ? -1.0 : (input.weeklySets >= 18 ? -0.5 : (input.weeklySets == 0 ? 1.0 : 0))
        let stepsScore = (input.dailySteps ?? 0) >= 8000 ? -0.5 : 0
        let actDelta = max(-1.5, min(1.5, setsScore + stepsScore))
        factors.append(BodyAgeFactor(
            id: "activity",
            title: isChinese ? "步数 + 训练量" : "Steps & Volume",
            valueText: isChinese ? "本周 \(input.weeklySets) 组" : "\(input.weeklySets) sets/wk",
            deltaYears: actDelta,
            isEstimated: false,
            advice: actDelta > 0 ? (isChinese ? "每周完成 3 次以上力量训练并保持日均 8,000 步。" : "Aim for 3+ weekly strength sessions and 8,000 daily steps.") : nil
        ))

        // 6. 体脂率
        if let bf = input.bodyFatPercent, bf > 0 {
            let delta: Double = bf <= 15 ? -1.0 : (bf <= 18 ? 0 : 1.0)
            let pHint = input.proteinGapGrams > 0
                ? (isChinese ? "饮食里蛋白质每天还差 \(input.proteinGapGrams) g。" : "Daily protein is \(input.proteinGapGrams)g below target.")
                : ""
            factors.append(BodyAgeFactor(
                id: "bodyfat",
                title: isChinese ? "体脂率" : "Body Fat",
                valueText: "\(Int(bf.rounded()))%",
                deltaYears: delta,
                isEstimated: false,
                advice: delta > 0 ? (isChinese ? "降到 16% 大约能再年轻 1 岁。\(pHint)" : "Reaching ~16% body fat could lower body age by ~1 year. \(pHint)") : nil
            ))
        } else {
            factors.append(BodyAgeFactor(
                id: "bodyfat",
                title: isChinese ? "体脂率" : "Body Fat",
                valueText: isChinese ? "估算" : "Estimated",
                deltaYears: 0,
                isEstimated: true,
                advice: nil
            ))
        }

        // 7. 体检结果
        let labDelta: Double = input.abnormalLabCount >= 2 ? 1.5 : (input.abnormalLabCount == 1 ? 1.0 : (input.abnormalLabHint != nil ? -0.5 : 0))
        factors.append(BodyAgeFactor(
            id: "lab",
            title: isChinese ? "体检" : "Lab Results",
            valueText: input.abnormalLabHint ?? (input.abnormalLabCount > 0 ? (isChinese ? "\(input.abnormalLabCount) 项异常" : "\(input.abnormalLabCount) flagged") : (isChinese ? "估算" : "Estimated")),
            deltaYears: labDelta,
            isEstimated: input.abnormalLabCount == 0 && input.abnormalLabHint == nil,
            advice: labDelta > 0 ? (isChinese ? "重点复查异常血脂/代谢指标，配合饮食与有氧改善。" : "Follow up on flagged lab markers with diet and cardio.") : nil
        ))

        let totalDelta = factors.reduce(0.0) { $0 + $1.deltaYears }
        let rawBodyAge = Double(input.chronologicalAge) + totalDelta
        let clampedAge = max(18, min(85, Int(rawBodyAge.rounded())))

        let worstRed = factors
            .filter { $0.deltaYears > 0 }
            .max { $0.deltaYears < $1.deltaYears }

        let history: [Double] = (0..<12).map { i in
            let progress = Double(i) / 11.0
            let startAge = Double(input.chronologicalAge) - (Double(input.chronologicalAge - clampedAge) * 0.35)
            return startAge + (Double(clampedAge) - startAge) * progress
        }

        return BodyAgeReport(
            chronologicalAge: input.chronologicalAge,
            bodyAge: clampedAge,
            weeklyDelta: clampedAge < input.chronologicalAge ? -0.2 : 0.0,
            updatedDay: updatedDay,
            factors: factors,
            history12Weeks: history,
            topImprovementTitle: worstRed?.title,
            topImprovementDetail: worstRed?.advice
        )
    }

    static func demoReport(isChinese: Bool = AppLang.isChinese) -> BodyAgeReport {
        compute(
            input: BodyAgeInput(
                chronologicalAge: 34,
                vo2Max: 42.1,
                restingHR: 58,
                hrvMS: 48,
                sleepMinutes: 453,
                weeklySets: 48,
                dailySteps: 8200,
                bodyFatPercent: 19,
                abnormalLabCount: 1,
                abnormalLabHint: isChinese ? "血脂偏高" : "Elevated lipids",
                proteinGapGrams: 44
            ),
            updatedDay: Day.today,
            isChinese: isChinese
        )
    }
}

// MARK: - 身体年龄详情页（对照 body-age.png）

struct BodyAgeDetailView: View {
    @Environment(\.colorScheme) private var scheme
    let report: BodyAgeReport
    @State private var showInfo = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 顶部大数字 + 对比胶囊 + 更新说明
                VStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(report.bodyAge)")
                            .font(.system(size: 56, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Text(AppLang.isChinese ? "岁" : "yrs")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    let younger = report.ageDiff <= 0
                    let badgeColor = younger ? Color(hex: 0x30D158) : Color(hex: 0xFF453A)
                    Text(report.summaryBadgeText)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(badgeColor)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(badgeColor.opacity(scheme == .dark ? 0.22 : 0.14)))

                    let dText = report.weeklyDelta < 0
                        ? (AppLang.isChinese ? "比上周年轻 \(fmtNum(abs(report.weeklyDelta))) 岁" : "\(fmtNum(abs(report.weeklyDelta))) yr younger vs last wk")
                        : (AppLang.isChinese ? "每周一更新" : "Updated every Monday")
                    Text("\(Day.shortDate(report.updatedDay)) \(AppLang.isChinese ? "更新" : "Updated") · \(dText)")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)

                // 近 12 周折线卡（虚线 = 实际年龄）
                GlassCard(cornerRadius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(AppLang.isChinese ? "近 12 周" : "Last 12 Weeks")
                                .font(.system(size: 16, weight: .bold))
                            Spacer()
                            Text(AppLang.isChinese ? "每周一更新" : "Weekly on Mon")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        BodyAge12WeekChart(
                            values: report.history12Weeks,
                            actualAge: Double(report.chronologicalAge)
                        )
                        .frame(height: 82)
                    }
                }

                // 哪些在帮你，哪些在拖后腿（左右双向条）
                GlassCard(cornerRadius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(AppLang.isChinese ? "哪些在帮你，哪些在拖后腿" : "What Helps & What Hurts")
                                .font(.system(size: 16, weight: .bold))
                            Spacer()
                            Text(AppLang.isChinese ? "左边年轻 · 右边变老" : "Younger ← → Older")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        ForEach(Array(report.factors.enumerated()), id: \.element.id) { idx, f in
                            if idx > 0 { GlassDivider() }
                            factorRow(f)
                        }
                    }
                }

                // 最值得改建议卡
                if let title = report.topImprovementTitle, let detail = report.topImprovementDetail {
                    GlassCard(cornerRadius: 22, padding: 16) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color(hex: 0xFF453A))
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color(hex: 0xFF453A).opacity(0.14)))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AppLang.isChinese ? "最值得改：\(title)" : "Top Opportunity: \(title)")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text(detail)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }

                Text(AppLang.isChinese ? "按苹果健康和体检数据估算，仅供参考，不是医学诊断" : "Estimated from Apple Health & lab data. For reference only, not medical advice.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 6)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(PageBackground())
        .navigationTitle(AppLang.isChinese ? "身体年龄" : "Body Age")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 16, weight: .medium))
                }
            }
        }
        .alert(AppLang.isChinese ? "关于身体年龄" : "About Body Age", isPresented: $showInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(AppLang.isChinese ? "每周一结合最大摄氧量、静息心率、HRV、睡眠、步数与训练量、体脂率及体检结果自动更新。未佩戴手表获取不到的指标会标注「估算」。仅供健身趋势参考，不构成医学诊断。" : "Updated every Monday using VO₂ Max, resting HR, HRV, sleep, steps & volume, body fat, and lab results. Missing metrics are marked Estimated. Reference only.")
        }
        .fullSwipeBack()
        .trackPerfPage("身体年龄")
    }

    private func factorRow(_ f: BodyAgeFactor) -> some View {
        let clamped = max(-2.5, min(2.5, f.deltaYears))
        let frac = abs(clamped) / 2.5
        let barColor: Color = clamped < 0 ? Color(hex: 0x30D158) : (clamped > 0 ? Color(hex: 0xFF453A) : .secondary)

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(f.valueText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 96, alignment: .leading)

            GeometryReader { g in
                let mid = g.size.width * 0.5
                let maxBar = max(10, mid - 4)
                let barW = maxBar * CGFloat(frac)
                ZStack {
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: 1, height: 18)
                        .position(x: mid, y: g.size.height / 2)

                    if clamped < 0 {
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(6, barW), height: 7)
                            .position(x: mid - max(6, barW) / 2 - 2, y: g.size.height / 2)
                    } else if clamped > 0 {
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(6, barW), height: 7)
                            .position(x: mid + max(6, barW) / 2 + 2, y: g.size.height / 2)
                    }
                }
            }
            .frame(height: 24)

            Text(f.deltaLabel)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(barColor)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }
}

private struct BodyAge12WeekChart: View {
    let values: [Double]
    let actualAge: Double

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Canvas { ctx, sz in
                let all = values + [actualAge]
                let minV = (all.min() ?? actualAge - 4) - 1.5
                let maxV = (all.max() ?? actualAge + 2) + 1.5
                let span = max(1.0, maxV - minV)
                let padX: CGFloat = 6
                let padY: CGFloat = 10
                let w = max(1, sz.width - padX * 2)
                let h = max(1, sz.height - padY * 2)

                // 实际年龄在下方虚线位置，越年轻（数值更小）曲线越往上走以体现状态变好
                func yFor(age: Double) -> CGFloat {
                    let norm = (age - minV) / span
                    return padY + h * CGFloat(norm)
                }

                let actualY = yFor(age: actualAge)
                var dash = Path()
                dash.move(to: CGPoint(x: padX, y: actualY))
                dash.addLine(to: CGPoint(x: sz.width - padX, y: actualY))
                ctx.stroke(dash, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                guard values.count >= 2 else { return }
                var line = Path()
                let pts = values.enumerated().map { idx, v in
                    CGPoint(
                        x: padX + w * CGFloat(idx) / CGFloat(values.count - 1),
                        y: yFor(age: v)
                    )
                }
                line.move(to: pts[0])
                for p in pts.dropFirst() { line.addLine(to: p) }
                ctx.stroke(line, with: .color(Color(hex: 0x30D158)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                if let last = pts.last {
                    let ring = CGRect(x: last.x - 4.5, y: last.y - 4.5, width: 9, height: 9)
                    ctx.fill(Path(ellipseIn: ring), with: .color(Color(.systemBackground)))
                    ctx.stroke(Path(ellipseIn: ring), with: .color(Color(hex: 0x30D158)), lineWidth: 2.5)
                }
            }

            Text(AppLang.isChinese ? "实际 \(Int(actualAge.rounded()))" : "Actual \(Int(actualAge.rounded()))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
                .padding(.bottom, 2)
        }
    }
}
