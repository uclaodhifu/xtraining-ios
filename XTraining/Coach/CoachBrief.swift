import Foundation

// MARK: - 每天晨报（全部数字本地纯函数计算，AI 仅生成 ≤30 字标题，失败/无密钥用本地模板）

struct CoachBriefTodo: Codable, Equatable, Identifiable {
    var id: String           // "workout" / "protein" / "supplements"
    var title: String
    var valueText: String
    var progress: Double     // 0.0 ... 1.0
    var isAccent: Bool
}

struct CoachBriefAlert: Codable, Equatable, Identifiable {
    enum DotColor: String, Codable, Equatable {
        case red
        case pink
        case green
        case orange
        case gray
    }

    var id: String
    var dot: DotColor
    var text: String
    var linkedApprovalID: UUID? = nil
}

struct CoachBrief: Codable, Equatable {
    var date: String
    var headerLine: String
    var recoveryScore: Int?           // 0–100；三项均缺为 nil
    var recoveryColor: String         // "green" / "orange" / "red" / "none"
    var recoveryLevel: String         // "good" / "fair" / "poor" / "unknown"
    var recoverySubtitle: String      // 如 "睡眠 5h12 · HRV 比平时低 18%" 或 "没有睡眠数据"
    var todos: [CoachBriefTodo]
    var alerts: [CoachBriefAlert]
    var aiTitle: String? = nil
    var fallbackTitle: String
    var generatedApproval: CoachApproval? = nil

    var displayTitle: String {
        if let ai = aiTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !ai.isEmpty {
            return ai
        }
        return fallbackTitle
    }

    var oneLineSummary: String {
        let scorePart = recoveryScore.map { "恢复分\($0)" } ?? "无恢复分"
        return "\(headerLine)｜\(scorePart)｜\(displayTitle)"
    }

    // MARK: - 纯函数：恢复分（40/40/20 加权，缺项重新归一）

    static func computeRecoveryScore(_ r: CoachSnapshot.Recovery?) -> Int? {
        guard let r else { return nil }
        var weightedSum = 0.0
        var totalWeight = 0.0

        // 1. 睡眠 / 30 天均值（权重 40）
        if let s = r.lastSleepMin, let avg = r.avg30SleepMin, s > 0, avg > 0 {
            let ratio = s / avg
            let sub: Double
            if ratio >= 1.0 {
                sub = min(100.0, 85.0 + (ratio - 1.0) * 50.0)
            } else {
                sub = max(0.0, 85.0 - (1.0 - ratio) * 130.0)
            }
            weightedSum += sub * 40.0
            totalWeight += 40.0
        }

        // 2. HRV / 30 天均值（权重 40）
        if let h = r.latestHRV, let avg = r.avg30HRV, h > 0, avg > 0 {
            let ratio = h / avg
            let sub: Double
            if ratio >= 1.0 {
                sub = min(100.0, 85.0 + (ratio - 1.0) * 75.0)
            } else {
                sub = max(0.0, 85.0 - (1.0 - ratio) * 130.0)
            }
            weightedSum += sub * 40.0
            totalWeight += 40.0
        }

        // 3. 静息心率 / 30 天均值（权重 20，越低越好）
        if let rhr = r.latestRHR, let avg = r.avg30RHR, rhr > 0, avg > 0 {
            let diffRatio = (rhr - avg) / avg
            let sub: Double
            if diffRatio <= 0 {
                sub = min(100.0, 85.0 + (-diffRatio) * 100.0)
            } else {
                sub = max(0.0, 85.0 - diffRatio * 250.0)
            }
            weightedSum += sub * 20.0
            totalWeight += 20.0
        }

        guard totalWeight > 0 else { return nil }
        let normalized = (weightedSum / totalWeight).rounded()
        return max(0, min(100, Int(normalized)))
    }

    static func recoveryColorName(for score: Int?) -> String {
        guard let score else { return "none" }
        if score >= 75 { return "green" }
        if score >= 50 { return "orange" }
        return "red"
    }

    // MARK: - 纯函数：从快照生成当天晨报

    static func make(
        snapshot: CoachSnapshot,
        includeDiet: Bool = FeatureFlags.diet,
        includeHealthLab: Bool = FeatureFlags.healthLab,
        isChinese: Bool = AppLang.isChinese
    ) -> CoachBrief {
        let today = snapshot.today.date
        let rxLines = CoachRx.prescribe(snapshot: snapshot)

        // 顶部小标题：「晨报 · 周一 · 腿日 2/4」
        let headerLine = buildHeaderLine(snapshot: snapshot, isChinese: isChinese)

        // 恢复分与副标题
        let score = computeRecoveryScore(snapshot.recovery)
        let colorName = recoveryColorName(for: score)
        let level = CoachRecoveryLevel.evaluate(snapshot.recovery)
        let subtitle = buildRecoverySubtitle(snapshot.recovery, hasScore: score != nil, isChinese: isChinese)

        // 三件待办（按开关决定是否显示）
        var todos: [CoachBriefTodo] = []

        // 1) 训练待办
        let loggedStrengthCount: Int = {
            var doneNames = Set<String>()
            for w in snapshot.today.workouts {
                for x in w.exercises where !x.isCardio {
                    if x.sets.contains(where: { !$0.r.isEmpty }) {
                        doneNames.insert(x.name)
                    }
                }
            }
            return doneNames.count
        }()
        let rxTotal = rxLines.count
        if snapshot.today.isRestDay && rxTotal == 0 {
            todos.append(CoachBriefTodo(
                id: "workout",
                title: isChinese ? "训练" : String(localized: "Workout"),
                valueText: isChinese ? "休息日" : String(localized: "Rest Day"),
                progress: 1.0,
                isAccent: false
            ))
        } else {
            let denom = max(rxTotal, loggedStrengthCount)
            let shownDone = min(loggedStrengthCount, denom)
            let progress = denom > 0 ? min(1.0, Double(shownDone) / Double(denom)) : 0
            todos.append(CoachBriefTodo(
                id: "workout",
                title: isChinese ? "训练" : String(localized: "Workout"),
                valueText: isChinese ? "\(shownDone)/\(denom) 动作" : "\(shownDone)/\(denom) ex",
                progress: progress,
                isAccent: shownDone > 0
            ))
        }

        // 2) 蛋白质待办（仅 diet 开时）
        if includeDiet, let diet = snapshot.diet, diet.target.protein > 0 {
            let eaten = Int(diet.today.protein.rounded())
            let goal = Int(diet.target.protein.rounded())
            let prog = min(1.0, max(0.0, diet.today.protein / diet.target.protein))
            todos.append(CoachBriefTodo(
                id: "protein",
                title: isChinese ? "蛋白质" : String(localized: "Protein"),
                valueText: "\(eaten)/\(goal)g",
                progress: prog,
                isAccent: true
            ))
        }

        // 3) 补剂待办（仅 healthLab 开时）
        if includeHealthLab, let h = snapshot.health, h.totalActiveCount > 0 {
            let prog = min(1.0, max(0.0, Double(h.takenTodayCount) / Double(h.totalActiveCount)))
            todos.append(CoachBriefTodo(
                id: "supplements",
                title: isChinese ? "补剂" : String(localized: "Supplements"),
                valueText: "\(h.takenTodayCount)/\(h.totalActiveCount)",
                progress: prog,
                isAccent: true
            ))
        }

        // 要注意的事（严格按优先级取前 3 条）
        var alerts: [CoachBriefAlert] = []
        var generatedApproval: CoachApproval? = nil

        // 优先级 1：伤病相关（红）
        let trimmedInjury = snapshot.injury.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedInjury.isEmpty {
            let shortInjury = String(trimmedInjury.prefix(24))
            alerts.append(CoachBriefAlert(
                id: "injury",
                dot: .red,
                text: isChinese
                    ? "伤病提醒：\(shortInjury)，避开痛点"
                    : "Injury note: \(shortInjury) — keep sets pain-free"
            ))
        }

        // 优先级 2：近 7 天蛋白未达标天数 ≥3（粉）
        if includeDiet, let diet = snapshot.diet, diet.proteinMissedDays7d >= 3 {
            let deficit = max(1, Int(diet.avgProteinDeficit7d.rounded()))
            alerts.append(CoachBriefAlert(
                id: "protein_missed",
                dot: .pink,
                text: isChinese
                    ? "这周蛋白质 \(diet.proteinMissedDays7d) 天没达标，平均差 \(deficit)g"
                    : "Protein missed target \(diet.proteinMissedDays7d)d this week (avg -\(deficit)g)"
            ))
        }

        // 优先级 3：主项 e1RM 连续 ≥6 周不涨（绿，带「我想调一下你的计划 ↓」+ 生成确认卡）
        if let plateau = detectSixWeekPlateau(in: snapshot.lifts) {
            let approval = makePlateauApproval(
                lift: plateau.lift,
                weeks: plateau.weeks,
                snapshot: snapshot,
                isChinese: isChinese
            )
            generatedApproval = approval
            alerts.append(CoachBriefAlert(
                id: "plateau_\(plateau.lift.name)",
                dot: .green,
                text: isChinese
                    ? "\(plateau.lift.displayName) \(plateau.weeks) 周没涨，我想调一下你的计划 ↓"
                    : "\(plateau.lift.displayName) stalled for \(plateau.weeks)w — let me adjust your plan ↓",
                linkedApprovalID: approval.id
            ))
        }

        // 优先级 4：某部位本周组数 <10 且已过周四（橙）
        let weekdayIdx = Cycle.weekdayIndex(today) // 周一=0 ... 周四=3, 周五=4, 周六=5, 周日=6
        if weekdayIdx >= 4 {
            let currentMonday = CoachSnapshot.weekStartMonday(for: today)
            let thisWeekByPart = snapshot.volumeWeekly.first(where: { $0.weekStart == currentMonday })?.byPart
                ?? snapshot.volume7d.byPart
            let coreParts = ["胸", "背", "腿"]
            if let lowPart = coreParts
                .map({ ($0, thisWeekByPart[$0] ?? 0) })
                .filter({ $0.1 < 10 })
                .min(by: { $0.1 < $1.1 }) {
                let pDisp = Parts.display(lowPart.0)
                alerts.append(CoachBriefAlert(
                    id: "low_volume_\(lowPart.0)",
                    dot: .orange,
                    text: isChinese
                        ? "本周\(pDisp)只有 \(lowPart.1) 组，周末可以补一节"
                        : "\(pDisp) has only \(lowPart.1) sets this week — consider adding a session"
                ))
            }
        }

        // 优先级 5：连续 ≥2 天没练（灰）
        if !snapshot.today.isRestDay && snapshot.volume7d.daysSinceLastWorkout >= 2 {
            let d = snapshot.volume7d.daysSinceLastWorkout
            alerts.append(CoachBriefAlert(
                id: "inactive",
                dot: .gray,
                text: isChinese
                    ? "已经连续 \(d) 天没练了，今天热身动起来"
                    : "\(d) days since your last workout — get a light session in today"
            ))
        }

        let topAlerts = Array(alerts.prefix(3))
        if let ga = generatedApproval, !topAlerts.contains(where: { $0.linkedApprovalID == ga.id }) {
            generatedApproval = nil
        }

        let fallback = buildFallbackTitle(
            snapshot: snapshot,
            rxLines: rxLines,
            alertCount: topAlerts.count,
            isChinese: isChinese
        )

        return CoachBrief(
            date: today,
            headerLine: headerLine,
            recoveryScore: score,
            recoveryColor: colorName,
            recoveryLevel: level.rawValue,
            recoverySubtitle: subtitle,
            todos: todos,
            alerts: topAlerts,
            aiTitle: nil,
            fallbackTitle: fallback,
            generatedApproval: generatedApproval
        )
    }

    // MARK: - 连续 ≥6 周 e1RM 停滞检测与确认卡生成

    struct PlateauHit {
        let lift: CoachSnapshot.LiftTrend
        let weeks: Int
    }

    static func detectSixWeekPlateau(in lifts: [CoachSnapshot.LiftTrend]) -> PlateauHit? {
        for lift in lifts {
            let series = lift.weeklyBest.sorted { $0.weekStart < $1.weekStart }
            guard series.count >= 6 else { continue }
            guard let latest = series.last?.estimated1RM, latest > 0 else { continue }
            let tol = max(1.0, latest * 0.015)

            // 从最新一周往前连续统计「未明显低于当前值」或「波动在容差内未创新高」的周数
            var stalledWeeks = 1
            for wb in series.dropLast().reversed() {
                if latest <= wb.estimated1RM + tol {
                    stalledWeeks += 1
                } else {
                    break
                }
            }
            if stalledWeeks >= 6 {
                return PlateauHit(lift: lift, weeks: stalledWeeks)
            }
        }
        return nil
    }

    private static func makePlateauApproval(
        lift: CoachSnapshot.LiftTrend,
        weeks: Int,
        snapshot: CoachSnapshot,
        isChinese: Bool
    ) -> CoachApproval {
        let part = Parts.of(lift.name) ?? "胸"
        let partSets = snapshot.volume7d.byPart[part] ?? 0
        let accessory: [CoachTemplateExerciseSpec] = {
            switch part {
            case "胸":
                return [
                    CoachTemplateExerciseSpec(name: "上斜卧推", sets: 4, reps: "8-10"),
                    CoachTemplateExerciseSpec(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
                ]
            case "背":
                return [
                    CoachTemplateExerciseSpec(name: "高位下拉", sets: 4, reps: "8-10"),
                    CoachTemplateExerciseSpec(name: "坐姿划船", sets: 3, reps: "10-12"),
                ]
            case "腿":
                return [
                    CoachTemplateExerciseSpec(name: "腿举", sets: 4, reps: "10-12"),
                    CoachTemplateExerciseSpec(name: "罗马尼亚硬拉", sets: 3, reps: "8-10"),
                ]
            default:
                return [
                    CoachTemplateExerciseSpec(name: lift.name, sets: 4, reps: "6-8"),
                ]
            }
        }()
        let partDisp = Parts.display(part)
        let summary = isChinese
            ? (partSets > 0 ? "\(partDisp)每周只有 \(partSets) 组，周四加一节\(partDisp)：" : "\(lift.displayName) \(weeks) 周没涨，周四加一节辅助强化：")
            : "\(lift.displayName) stalled for \(weeks)w — add an extra \(partDisp) block on Thu:"
        let draft = CoachApprovalDraft.editTemplate(
            summary: summary,
            days: [CoachTemplateDayEdit(day: "thu", title: isChinese ? "周四 · \(partDisp)" : "Thu · \(partDisp)", exercises: accessory)]
        )
        return CoachApprovalEngine.buildApproval(
            from: draft,
            currentPlan: snapshot.plan.prepPlan,
            currentDietGoal: DietGoal(),
            isChinese: isChinese
        )
    }

    // MARK: - 文案组装辅助

    private static func buildHeaderLine(snapshot: CoachSnapshot, isChinese: Bool) -> String {
        let wdIdx = Cycle.weekdayIndex(snapshot.today.date)
        let wd = Cycle.weekdayName(wdIdx, isChinese: isChinese)
        var pieces: [String] = [isChinese ? "晨报" : String(localized: "Morning Brief"), wd]
        if snapshot.today.isRestDay {
            pieces.append(isChinese ? "休息日" : String(localized: "Rest Day"))
        } else if snapshot.today.cycleOn, let idx = snapshot.today.cycleDayIndex, snapshot.today.cycleTotalDays > 0 {
            let name = Cycle.name(snapshot.today.cycleStepParts)
            pieces.append(isChinese ? "\(name)日 \(idx + 1)/\(snapshot.today.cycleTotalDays)" : "\(name) \(idx + 1)/\(snapshot.today.cycleTotalDays)")
        } else if !snapshot.today.plannedParts.isEmpty {
            let p = DataVocab.partsJoined(snapshot.today.plannedParts, separator: "+")
            pieces.append(isChinese ? "\(p)日" : p)
        }
        return pieces.joined(separator: " · ")
    }

    private static func buildRecoverySubtitle(_ r: CoachSnapshot.Recovery?, hasScore: Bool, isChinese: Bool) -> String {
        guard hasScore, let r else {
            return isChinese ? "没有睡眠数据" : String(localized: "No sleep data")
        }
        var parts: [String] = []
        if let s = r.lastSleepMin, s > 0 {
            let total = Int(s.rounded())
            let h = total / 60, m = total % 60
            let hm = String(format: "%dh%02d", h, m)
            parts.append(isChinese ? "睡眠 \(hm)" : "Sleep \(hm)")
        }
        if let hrv = r.latestHRV, let avg = r.avg30HRV, hrv > 0, avg > 0 {
            let pct = Int(((hrv - avg) / avg * 100).rounded())
            if pct < 0 {
                parts.append(isChinese ? "HRV 比平时低 \(abs(pct))%" : "HRV \(abs(pct))% below avg")
            } else if pct > 0 {
                parts.append(isChinese ? "HRV 比平时高 \(pct)%" : "HRV \(pct)% above avg")
            } else {
                parts.append(isChinese ? "HRV 与平时持平" : "HRV on baseline")
            }
        } else if let rhr = r.latestRHR, let avg = r.avg30RHR, rhr > 0, avg > 0 {
            let diff = Int((rhr - avg).rounded())
            if diff > 0 {
                parts.append(isChinese ? "静息心率偏高 +\(diff)" : "RHR +\(diff) bpm")
            } else {
                parts.append(isChinese ? "静息心率 \(Int(rhr.rounded()))" : "RHR \(Int(rhr.rounded()))")
            }
        }
        if parts.isEmpty {
            return isChinese ? "没有睡眠数据" : String(localized: "No sleep data")
        }
        return parts.joined(separator: " · ")
    }

    private static func buildFallbackTitle(
        snapshot: CoachSnapshot,
        rxLines: [RxLine],
        alertCount: Int,
        isChinese: Bool
    ) -> String {
        let extraZh = alertCount > 0 ? "还有 \(alertCount) 件事。" : ""
        let extraEn = alertCount > 0 ? " \(alertCount) more note\(alertCount == 1 ? "" : "s")." : ""

        if snapshot.today.isRestDay && rxLines.isEmpty {
            return isChinese ? "今天休息日，好好恢复。\(extraZh)" : "Rest day today—focus on recovery.\(extraEn)"
        }

        let partText: String = {
            if !snapshot.today.plannedParts.isEmpty {
                return DataVocab.partsJoined(snapshot.today.plannedParts, separator: "+")
            }
            if let first = rxLines.first, let p = Parts.of(first.name) {
                return Parts.display(p)
            }
            return isChinese ? "力量" : "strength"
        }()

        let firstAdjustment: String = {
            guard let first = rxLines.first else {
                return isChinese ? "按计划稳步推进" : "stay steady on plan"
            }
            if let delta = first.deltaKg, abs(delta) >= 0.01 {
                let dStr = WU.deltaText(delta, inLb: first.isLb) + first.unitSymbol
                if delta > 0 {
                    return isChinese ? "\(first.displayName)加 \(dStr)" : "\(first.displayName) +\(dStr)"
                }
                return isChinese ? "\(first.displayName)减 \(dStr)" : "\(first.displayName) -\(dStr)"
            }
            return isChinese ? "\(first.displayName)重量持平" : "hold \(first.displayName) weight"
        }()

        if isChinese {
            return "今天练\(partText)，\(firstAdjustment)。\(extraZh)"
        }
        return "Train \(partText) today, \(firstAdjustment).\(extraEn)"
    }

    // MARK: - AI 标题（按日期缓存，非流式 ≤30 字，不许改数字）

    static func titleCacheKey(for date: String) -> String { "xt.coach.brief.title.\(date)" }

    static func loadCachedTitle(for date: String, defaults: UserDefaults = .standard) -> String? {
        guard let raw = defaults.string(forKey: titleCacheKey(for: date))?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    static func saveCachedTitle(_ title: String, for date: String, defaults: UserDefaults = .standard) {
        let cleaned = sanitizeTitle(title)
        if cleaned.isEmpty {
            defaults.removeObject(forKey: titleCacheKey(for: date))
        } else {
            defaults.set(cleaned, forKey: titleCacheKey(for: date))
        }
    }

    static func sanitizeTitle(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”「」")))
        if let jsonTitle = CoachRx.parseTextJSON(s) {
            s = jsonTitle
        }
        if s.count > 30 {
            s = String(s.prefix(30))
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func generateAITitle(
        brief: CoachBrief,
        config: CoachConfig = .load(),
        isChinese: Bool = AppLang.isChinese
    ) async -> String? {
        guard config.ready else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(brief),
              let jsonStr = String(data: data, encoding: .utf8) else {
            return nil
        }

        let sys = isChinese
            ? "你是 X Training 私人教练「大队长」。根据下方晨报 JSON，写一句不超过 30 字的中文标题（例如：恢复一般，今天练腿不冲重量）。严禁改动任何数字。只输出标题本身，不要引号、前缀或多余解释。"
            : "You are Coach in X Training. Write a single concise headline (max 30 characters if possible, short and punchy) summarizing the morning brief JSON. Never alter any numbers. Reply with ONLY the headline text, no quotes."

        do {
            let reply = try await CoachClient.complete(config: config, system: sys, user: jsonStr, timeout: 12)
            let cleaned = sanitizeTitle(reply)
            return cleaned.isEmpty ? nil : cleaned
        } catch {
            return nil
        }
    }
}
