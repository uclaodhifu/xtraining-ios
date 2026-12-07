import Foundation

/// 「你和这台机器合不合适」的评估结果
struct ResistanceFit: Equatable {
    enum Level { case good, ok, poor }          // 合适 / 一般合适 / 不太合适
    enum Mark { case pass, warn, fail }         // ✓ / ! / ✕
    struct Reason: Equatable {
        var mark: Mark
        var title: String
        var detail: String
    }

    var score: Int                              // 0...100
    var level: Level
    var headline: String                        // "合适" / "一般合适" / "不太合适"
    var subline: String                         // "很搭" / "能练，但有一处可以调" / "能练，但有两处可以调" / "两处对不上"
    var basisLabel: String                      // "按你的身材" / "按一般人"
    var isPersonal: Bool = false
    var reasons: [Reason]                       // 发力、顶端、幅度
    var tip: String                             // 怎么调
}

/// 纯函数：根据阻力曲线分析结果，判断用户和这台机器合不合适
enum ResistanceFitEvaluator {
    static func evaluate(_ r: ResistanceAnalysisResult, muscleTitle: String?) -> ResistanceFit? {
        // 看不清或没选练哪块肌肉，不出合适度分数
        guard r.trackingQualityNote == nil else { return nil }
        guard let rawMatch = r.lengthenedMatch else { return nil }

        let startPct = Int((r.startResistancePct ?? r.points.first?.resistancePct ?? 0).rounded())
        let endPct = Int((r.endResistancePct ?? r.points.last?.resistancePct ?? 0).rounded())
        let muscleLabel: String = {
            let t = muscleTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? String(localized: "target muscle") : t
        }()
        let body = r.bodyLeverage
        let basisLabel = body != nil ? String(localized: "Based on your body") : String(localized: "General average")

        // 1. 发力分（有 bodyLeverage 时改用个人关节实际受力 × 个体发力曲线算匹配度）
        let effectiveMatch: Double
        if let body, body.jointTorquePct.count == ResistancePhysicsEngine.nodeCount {
            let muscleRef: [Double]
            if let personal = body.personalStrengthPct, personal.count == ResistancePhysicsEngine.nodeCount {
                muscleRef = personal
            } else {
                let pts = r.points.compactMap(\.muscleForcePct)
                muscleRef = pts.count == ResistancePhysicsEngine.nodeCount ? pts : Array(repeating: 100, count: ResistancePhysicsEngine.nodeCount)
            }
            effectiveMatch = ResistancePhysicsEngine.compare(resistance: body.jointTorquePct, muscle: muscleRef).lengthenedMatch
        } else {
            effectiveMatch = rawMatch
        }

        let forceScore = min(100.0, max(0.0, effectiveMatch))
        let forceMark: ResistanceFit.Mark
        let forceTitle: String
        if forceScore >= 80 {
            forceMark = .pass
            forceTitle = String(localized: "Strength match")
        } else if forceScore >= 60 {
            forceMark = .warn
            forceTitle = String(localized: "Moderate match")
        } else {
            forceMark = .fail
            forceTitle = String(localized: "Strength mismatch")
        }
        let forceDetail: String
        if forceMark == .pass && (r.curvePattern == .descending || startPct >= endPct) {
            if let body {
                forceDetail = body.isLowerBody
                    ? String(localized: "Based on your leg length, heaviest at the start (\(muscleLabel) stretched), right where you're strongest")
                    : String(localized: "Based on your arm length, heaviest at the start (\(muscleLabel) stretched), right where you're strongest")
            } else {
                forceDetail = String(localized: "Heaviest at the start (\(muscleLabel) stretched), right where you're strongest")
            }
        } else if forceMark == .fail && endPct > startPct {
            if let body {
                forceDetail = body.isLowerBody
                    ? String(localized: "Based on your leg length, lightest at the start (\(muscleLabel) strongest) and heaviest at the end")
                    : String(localized: "Based on your arm length, lightest at the start (\(muscleLabel) strongest) and heaviest at the end")
            } else {
                forceDetail = String(localized: "Lightest at the start (\(muscleLabel) strongest) and heaviest at the end")
            }
        } else {
            if let body {
                forceDetail = body.isLowerBody
                    ? String(localized: "Based on your leg length, start resistance \(startPct)%, end resistance \(endPct)%")
                    : String(localized: "Based on your arm length, start resistance \(startPct)%, end resistance \(endPct)%")
            } else {
                forceDetail = String(localized: "Start resistance \(startPct)%, end resistance \(endPct)%")
            }
        }
        let forceReason = ResistanceFit.Reason(mark: forceMark, title: forceTitle, detail: forceDetail)

        // 2. 顶端分（有 bodyLeverage 时优先看 armEndPct：< 60% 不过载，> 140% 过载）
        let peakScore: Double
        let peakMark: ResistanceFit.Mark
        let peakTitle: String
        let peakDetail: String
        if let body, body.armEndPct < 60 {
            peakScore = 100
            peakMark = .pass
            peakTitle = String(localized: "No top overload")
            peakDetail = String(localized: "At the end, your \(body.joint) moment arm is down to \(Int(body.armEndPct.rounded()))%")
        } else if let body, body.armEndPct > 140 {
            peakScore = 40
            peakMark = .fail
            peakTitle = String(localized: "Top overload")
            peakDetail = String(localized: "At the end, your \(body.joint) moment arm lengthens to \(Int(body.armEndPct.rounded()))%, making the top very demanding")
        } else if let warn = r.peakWarning {
            if warn.contains("顶峰位过载") || warn.localizedCaseInsensitiveContains("overload") {
                peakScore = 40
                peakMark = .fail
                peakTitle = String(localized: "Top overload")
                peakDetail = String(localized: "Resistance exceeds your strength near lockout, making full reps hard to complete")
            } else {
                peakScore = 60
                peakMark = .warn
                peakTitle = String(localized: "Light at top")
                peakDetail = String(localized: "Resistance drops to \(endPct)% at the end, leaving less peak contraction")
            }
        } else {
            peakScore = 100
            peakMark = .pass
            peakTitle = String(localized: "No top overload")
            peakDetail = String(localized: "Balanced resistance near lockout — neither too heavy nor too light")
        }
        let peakReason = ResistanceFit.Reason(mark: peakMark, title: peakTitle, detail: peakDetail)

        // 3. 幅度分（只把 selectorizedCam 当插片凸轮；多连杆用 handTravelRatio）
        let isCam = r.modality == .selectorizedCam
        var reasons: [ResistanceFit.Reason] = [forceReason, peakReason]
        var romScore: Double? = nil
        var romMark: ResistanceFit.Mark = .pass

        if isCam {
            romMark = .pass
            reasons.append(ResistanceFit.Reason(
                mark: .pass,
                title: String(localized: "Typical model curve"),
                detail: String(localized: "Selectorized machines use typical model curves and don't measure personal ROM")
            ))
        } else if r.modality == .plateLinkage {
            if let ratio = r.handTravelRatio {
                if ratio >= 0.8 {
                    romScore = 100
                    romMark = .pass
                    reasons.append(ResistanceFit.Reason(mark: .pass, title: String(localized: "Full range of motion"), detail: String(localized: "Hand traveled about one full arm length")))
                } else if ratio >= 0.5 {
                    romScore = 70
                    romMark = .warn
                    reasons.append(ResistanceFit.Reason(mark: .warn, title: String(localized: "Moderate range of motion"), detail: String(localized: "Hand traveled most of an arm length — could extend a bit further")))
                } else {
                    romScore = 40
                    romMark = .fail
                    reasons.append(ResistanceFit.Reason(mark: .fail, title: String(localized: "Limited range of motion"), detail: String(localized: "Hand traveled only half an arm length — seat may be too high or too far back")))
                }
            }
        } else if let deg = r.rotationDeg {
            let n = Int(deg.rounded())
            let part = r.modality == .plateLoadedLever ? String(localized: "Lever") : String(localized: "Arm")
            if deg >= 40 {
                romScore = 100
                romMark = .pass
                reasons.append(ResistanceFit.Reason(mark: .pass, title: String(localized: "Full range of motion"), detail: String(localized: "\(part) rotated \(n)°")))
            } else if deg >= 25 {
                romScore = 70
                romMark = .warn
                reasons.append(ResistanceFit.Reason(mark: .warn, title: String(localized: "Moderate range of motion"), detail: String(localized: "\(part) rotated \(n)° — could go a bit deeper")))
            } else {
                romScore = 40
                romMark = .fail
                reasons.append(ResistanceFit.Reason(mark: .fail, title: String(localized: "Limited range of motion"), detail: String(localized: "Rotated only \(n)° — seat may be too high or too far back")))
            }
        }

        // 总分
        let rawScore: Double
        if let rom = romScore {
            rawScore = forceScore * 0.5 + peakScore * 0.2 + rom * 0.3
        } else {
            rawScore = forceScore * 0.7 + peakScore * 0.3
        }
        let score = min(100, max(0, Int(rawScore.rounded())))

        // 结论
        let level: ResistanceFit.Level
        let headline: String
        if score >= 75 {
            level = .good
            headline = String(localized: "Good fit")
        } else if score >= 55 {
            level = .ok
            headline = String(localized: "Fair fit")
        } else {
            level = .poor
            headline = String(localized: "Poor fit")
        }

        let failCount = reasons.filter { $0.mark == .fail }.count
        let warnCount = reasons.filter { $0.mark == .warn }.count
        let issueCount = failCount + warnCount
        let subline: String
        if failCount >= 2 {
            subline = String(localized: "2 mismatches")
        } else if issueCount >= 2 {
            subline = String(localized: "Workable, 2 areas to tweak")
        } else if issueCount == 1 {
            subline = String(localized: "Workable, 1 area to tweak")
        } else {
            subline = String(localized: "Great match")
        }

        // 怎么调（按优先级取前两条）
        var tips: [String] = []
        if romMark == .fail {
            tips.append(String(localized: "Lower the seat one notch or sit closer so the handles align with your \(bodyPartName(muscleTitle))"))
        }
        if forceMark == .fail {
            tips.append(String(localized: "Not enough lengthened-position tension; pair with an exercise heavier at the start"))
        }
        if peakMark == .warn {
            tips.append(String(localized: "Pause 1s at the top"))
        }
        if peakMark == .fail {
            tips.append(String(localized: "Lower the weight slightly and slow down near the top"))
        }
        let tip = tips.isEmpty
            ? String(localized: "Keep your current seat and stance")
            : tips.prefix(2).joined(separator: AppLang.isChinese ? "；" : "; ")

        return ResistanceFit(
            score: score,
            level: level,
            headline: headline,
            subline: subline,
            basisLabel: basisLabel,
            isPersonal: body != nil,
            reasons: reasons,
            tip: tip
        )
    }

    private static func bodyPartName(_ muscleTitle: String?) -> String {
        guard let t = muscleTitle else { return String(localized: "joint") }
        let lower = t.lowercased()
        if t.contains("胸") || t.contains("背") || lower.contains("chest") || lower.contains("pec") || lower.contains("lat") || lower.contains("back") {
            return String(localized: "chest")
        }
        if t.contains("腿") || t.contains("股") || t.contains("臀") || lower.contains("quad") || lower.contains("hamstring") || lower.contains("glute") || lower.contains("leg") {
            return String(localized: "knee")
        }
        return String(localized: "joint")
    }
}
