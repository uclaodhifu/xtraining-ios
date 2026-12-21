import Foundation

// MARK: - 首页「今日处方」纯本地规则引擎（动作、组数、次数、重量全部由本地规则计算，不让模型决定数字）

struct RxLine: Equatable, Identifiable {
    var id: String { name }
    var name: String
    var displayName: String
    var sets: Int
    var reps: String
    var targetWeightKg: Double?
    var deltaKg: Double?
    var isLb: Bool
    var unitSymbol: String
}

enum CoachRx {
    static func cacheKey(for date: String) -> String { "xt.coach.rx.\(date)" }

    /// 纯函数：根据快照计算今日每个动作的组数、次数与建议重量
    /// 规则：
    /// - 动作和组次优先取模板（PrepStore 今日 / Cycle 今日模板），否则按今日分化部位默认动作
    /// - 重量 = 上次同动作工作组重量：
    ///   - 恢复「好」且上次每组都做满目标次数 → 加一档（杠铃 2.5kg、哑铃/器械按 plateCfg 最小档，默认 2.5kg）
    ///   - 恢复「一般」（或未知）→ 持平
    ///   - 恢复「差」→ 减约 5% 并取整到最小档
    ///   - 没历史的动作只显示组 × 次，不写重量
    static func prescribe(snapshot: CoachSnapshot) -> [RxLine] {
        let plannedExercises = resolveTodayExercises(from: snapshot)
        guard !plannedExercises.isEmpty else { return [] }

        let recovery = CoachRecoveryLevel.evaluate(snapshot.recovery)
        let liftsByName = Dictionary(uniqueKeysWithValues: snapshot.lifts.map { ($0.name, $0) })

        return plannedExercises.map { ex in
            let canonical = ex.name
            let lift = liftsByName[canonical]
            let isLb = lift?.isLb ?? WU.lb(for: canonical)
            let unitSym = lift?.unitSymbol ?? WU.symbol(for: canonical)

            guard let lift else {
                return RxLine(
                    name: canonical,
                    displayName: DataVocab.exercise(canonical),
                    sets: ex.sets,
                    reps: ex.reps,
                    targetWeightKg: nil,
                    deltaKg: nil,
                    isLb: isLb,
                    unitSymbol: unitSym
                )
            }

            let working = ProgressJudge.workingSets(lift.lastSets).filter { $0.weight > 0 }
            let candidates = working.isEmpty ? lift.lastSets.filter { $0.weight > 0 } : working
            guard !candidates.isEmpty, let lastWeight = candidates.map(\.weight).max(), lastWeight > 0 else {
                return RxLine(
                    name: canonical,
                    displayName: DataVocab.exercise(canonical),
                    sets: ex.sets,
                    reps: ex.reps,
                    targetWeightKg: nil,
                    deltaKg: nil,
                    isLb: isLb,
                    unitSymbol: unitSym
                )
            }

            let stepKg = incrementStepKg(for: canonical, plateCfg: lift.plateCfg)
            let targetReps = parseTargetReps(ex.reps)
            let hitAllSets = !candidates.isEmpty && candidates.allSatisfy { $0.reps >= Double(targetReps) }

            let nextWeight: Double
            switch recovery {
            case .good:
                nextWeight = hitAllSets ? (lastWeight + stepKg) : lastWeight
            case .fair, .unknown:
                nextWeight = lastWeight
            case .poor:
                let rawReduced = lastWeight * 0.95
                var rounded = (rawReduced / stepKg).rounded() * stepKg
                if rounded >= lastWeight {
                    rounded = max(stepKg, lastWeight - stepKg)
                }
                nextWeight = max(stepKg, rounded)
            }

            let cleanNext = (nextWeight * 100).rounded() / 100
            let delta = ((cleanNext - lastWeight) * 100).rounded() / 100
            return RxLine(
                name: canonical,
                displayName: DataVocab.exercise(canonical),
                sets: ex.sets,
                reps: ex.reps,
                targetWeightKg: cleanNext,
                deltaKg: delta,
                isLb: isLb,
                unitSymbol: unitSym
            )
        }
    }

    private struct PlannedEx {
        let name: String
        let sets: Int
        let reps: String
    }

    private static func resolveTodayExercises(from s: CoachSnapshot) -> [PlannedEx] {
        // 1. 优先取 PrepStore.shared.plan 当天模板
        if !s.plan.prepPlan.days.isEmpty {
            let idx = min(max(0, s.plan.prepPlan.next), s.plan.prepPlan.days.count - 1)
            let day = s.plan.prepPlan.days[idx]
            let list = day.exercises
                .filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.cardio }
                .prefix(6)
                .map { ex in
                    let setCount = max(1, ex.rows?.count ?? ex.sets)
                    let repStr = ex.reps.trimmingCharacters(in: .whitespacesAndNewlines)
                    return PlannedEx(name: ex.name, sets: setCount, reps: repStr.isEmpty ? "8-12" : repStr)
                }
            if !list.isEmpty { return list }
        }

        // 2. 其次取分化周期今日模板
        if let idx = s.today.cycleDayIndex, let tpl = s.plan.cycleTemplates[idx], !tpl.isEmpty {
            let list = tpl
                .filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.cardio }
                .prefix(6)
                .map { ex in
                    let setCount = max(1, ex.rows?.count ?? ex.sets)
                    let repStr = ex.reps.trimmingCharacters(in: .whitespacesAndNewlines)
                    return PlannedEx(name: ex.name, sets: setCount, reps: repStr.isEmpty ? "8-12" : repStr)
                }
            if !list.isEmpty { return list }
        }

        // 3. 休息日无模板不出动作
        if s.today.isRestDay && s.today.plannedParts.isEmpty {
            return []
        }

        // 4. 按今日计划部位取常用动作（最多 4 个）
        let parts = s.today.plannedParts.filter { $0 != "有氧" }
        guard !parts.isEmpty else { return [] }
        var seen = Set<String>()
        var names: [String] = []
        for p in parts {
            for ex in (Parts.library[p] ?? []) where seen.insert(ex).inserted {
                names.append(ex)
                if names.count >= 4 { break }
            }
            if names.count >= 4 { break }
        }
        return names.map { PlannedEx(name: $0, sets: 3, reps: defaultReps(for: $0)) }
    }

    static func incrementStepKg(for exerciseName: String, plateCfg: PlateCfg?) -> Double {
        let _ = exerciseName
        if let cfg = plateCfg, cfg.kg > 0 {
            return cfg.kg
        }
        return 2.5
    }

    static func parseTargetReps(_ repsText: String) -> Int {
        let trimmed = repsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 8 }
        // 范围如 "8-12" / "8–12" 取上限（双进阶：做满上限才加重）
        let nums = trimmed
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap(Int.init)
            .filter { $0 > 0 }
        return nums.last ?? 8
    }

    private static func defaultReps(for name: String) -> String {
        let compounds = ["深蹲", "卧推", "硬拉", "罗马尼亚硬拉", "推举", "杠铃划船", "引体向上"]
        if compounds.contains(name) { return "6" }
        return "10"
    }

    // MARK: - 按处方列表生成一次训练（复用 Cycle.workout 统一构建逻辑）

    static func buildWorkout(from lines: [RxLine], parts: [String]) -> Workout {
        let prepExs: [PrepEx] = lines.map { line in
            let wStr = line.targetWeightKg.map { WU.storeKgString($0) } ?? ""
            let rStr = String(parseTargetReps(line.reps))
            let rows = (0..<max(1, line.sets)).map { _ in SetRow(w: wStr, r: rStr) }
            var ex = PrepEx(name: line.name, sets: max(1, line.sets), reps: line.reps)
            ex.rows = rows
            return ex
        }
        return Cycle.workout(from: prepExs, parts: parts)
    }

    // MARK: - 每日解读文案缓存（xt.coach.rx.<yyyy-MM-dd>）

    static func loadCachedText(for date: String, defaults: UserDefaults = .standard) -> String? {
        guard let raw = defaults.string(forKey: cacheKey(for: date))?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    static func saveCachedText(_ text: String, for date: String, defaults: UserDefaults = .standard) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: cacheKey(for: date))
        } else {
            defaults.set(trimmed, forKey: cacheKey(for: date))
        }
    }

    /// 解析模型返回的 {"text": "..."}（兼容带 ```json 围栏的回复）
    static func parseTextJSON(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let firstNL = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: firstNL)...])
            }
            if let endFence = s.range(of: "```", options: .backwards) {
                s = String(s[..<endFence.lowerBound])
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}") {
            let slice = String(s[start...end])
            if let data = slice.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let txt = (obj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !txt.isEmpty {
                return txt
            }
        }
        return nil
    }

    /// 后台调用一次非流式请求（15 秒超时），只让模型返回 {"text": "..."} 解释文案，不改动本地算好的重量和组次
    static func generateCommentary(
        snapshot: CoachSnapshot,
        lines: [RxLine],
        config: CoachConfig = .load(),
        isChinese: Bool = AppLang.isChinese
    ) async -> String? {
        guard config.ready else { return nil }
        let profile = CoachSnapshot.render(snapshot, budget: 1800)
        let rxSummary = lines.map { line -> String in
            let wText: String
            if let w = line.targetWeightKg {
                let dText: String
                if let d = line.deltaKg, abs(d) >= 0.01 {
                    let sign = d > 0 ? "+" : "-"
                    dText = "(\(sign)\(WU.deltaText(d, inLb: line.isLb)))"
                } else {
                    dText = isChinese ? "(持平)" : "(same)"
                }
                wText = " · \(WU.displayText(w, inLb: line.isLb))\(line.unitSymbol) \(dText)"
            } else {
                wText = ""
            }
            return "\(line.displayName) \(line.sets)×\(line.reps)\(wText)"
        }.joined(separator: isChinese ? "；" : "; ")

        let sys = isChinese
            ? "你是 X Training 的运动科学教练「大队长」。请根据用户今日数据与本地已经算好的训练处方，用 2-3 句干脆利落的中文说明今天为什么这样安排（例如结合昨晚睡眠/HRV、近期容量或饮食）。严禁修改任何重量、组数或次数数字。只输出合法 JSON：{\"text\":\"...\"}，不要输出多余文字。"
            : "You are Coach in X Training. Given the user's snapshot and locally prescribed workout, write 2-3 concise sentences explaining today's strategy (referencing sleep/HRV, volume, or diet when available). Do NOT change any prescribed weights, sets, or reps. Reply ONLY with valid JSON: {\"text\":\"...\"}."

        let profileBlock = profile.map { "- \($0.0): \($0.1)" }.joined(separator: "\n")
        let userPrompt = """
        \(profileBlock)
        - \(isChinese ? "今日处方（已按本地规则算好）" : "Today's Prescription"): \(rxSummary.isEmpty ? (isChinese ? "休息恢复日" : "Rest / Recovery Day") : rxSummary)
        """

        do {
            let reply = try await CoachClient.complete(config: config, system: sys, user: userPrompt, timeout: 15)
            return parseTextJSON(reply)
        } catch {
            return nil
        }
    }
}
