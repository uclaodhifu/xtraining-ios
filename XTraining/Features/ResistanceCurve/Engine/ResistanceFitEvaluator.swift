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
            return t.isEmpty ? "目标肌群" : t
        }()
        let body = r.bodyLeverage
        let basisLabel = body != nil ? "按你的身材" : "按一般人"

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
            forceTitle = "发力对得上"
        } else if forceScore >= 60 {
            forceMark = .warn
            forceTitle = "发力一般"
        } else {
            forceMark = .fail
            forceTitle = "发力对不上"
        }
        let bodyPrefix = body.map { $0.isLowerBody ? "按你的腿长算，" : "按你的臂长算，" } ?? ""
        let forceDetail: String
        if forceMark == .pass && (r.curvePattern == .descending || startPct >= endPct) {
            forceDetail = "\(bodyPrefix)开始时（\(muscleLabel)拉长）最重，正是你最有力的地方"
        } else if forceMark == .fail && endPct > startPct {
            forceDetail = "\(bodyPrefix)开始时（\(muscleLabel)最有力）最轻，结束时最重"
        } else {
            forceDetail = "\(bodyPrefix)开始阻力 \(startPct)%，结束阻力 \(endPct)%"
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
            peakTitle = "顶端不过载"
            peakDetail = "结束时\(body.joint)的力臂只剩 \(Int(body.armEndPct.rounded()))%"
        } else if let body, body.armEndPct > 140 {
            peakScore = 40
            peakMark = .fail
            peakTitle = "顶端过载"
            peakDetail = "结束时\(body.joint)的力臂变长到 \(Int(body.armEndPct.rounded()))%，顶端会特别吃力"
        } else if let warn = r.peakWarning {
            if warn.contains("顶峰位过载") {
                peakScore = 40
                peakMark = .fail
                peakTitle = "顶端过载"
                peakDetail = "快做完时阻力比你能出的力大，容易做不完整"
            } else {
                peakScore = 60
                peakMark = .warn
                peakTitle = "顶端偏轻"
                peakDetail = "结束时阻力只剩 \(endPct)%，顶峰收缩练得少"
            }
        } else {
            peakScore = 100
            peakMark = .pass
            peakTitle = "顶端不过载"
            peakDetail = "快做完时阻力合适，不会借力或发虚"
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
                title: "按型号典型曲线",
                detail: "插片器械按型号曲线估算，不测个人动作幅度"
            ))
        } else if r.modality == .plateLinkage {
            if let ratio = r.handTravelRatio {
                if ratio >= 0.8 {
                    romScore = 100
                    romMark = .pass
                    reasons.append(ResistanceFit.Reason(mark: .pass, title: "幅度用满了", detail: "手走了一个手臂长左右"))
                } else if ratio >= 0.5 {
                    romScore = 70
                    romMark = .warn
                    reasons.append(ResistanceFit.Reason(mark: .warn, title: "幅度一般", detail: "手走了大半个手臂长，还能再做完整一点"))
                } else {
                    romScore = 40
                    romMark = .fail
                    reasons.append(ResistanceFit.Reason(mark: .fail, title: "幅度偏小", detail: "手只走了半个手臂长，座椅可能太高或太靠后"))
                }
            }
        } else if let deg = r.rotationDeg {
            let n = Int(deg.rounded())
            let part = r.modality == .plateLoadedLever ? "杠杆" : "手臂"
            if deg >= 40 {
                romScore = 100
                romMark = .pass
                reasons.append(ResistanceFit.Reason(mark: .pass, title: "幅度用满了", detail: "\(part)转了 \(n)°"))
            } else if deg >= 25 {
                romScore = 70
                romMark = .warn
                reasons.append(ResistanceFit.Reason(mark: .warn, title: "幅度一般", detail: "\(part)转了 \(n)°，还能再做完整一点"))
            } else {
                romScore = 40
                romMark = .fail
                reasons.append(ResistanceFit.Reason(mark: .fail, title: "幅度偏小", detail: "只转了 \(n)°，座椅可能太高或太靠后"))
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
            headline = "合适"
        } else if score >= 55 {
            level = .ok
            headline = "一般合适"
        } else {
            level = .poor
            headline = "不太合适"
        }

        let failCount = reasons.filter { $0.mark == .fail }.count
        let warnCount = reasons.filter { $0.mark == .warn }.count
        let issueCount = failCount + warnCount
        let subline: String
        if failCount >= 2 {
            subline = "两处对不上"
        } else if issueCount >= 2 {
            subline = "能练，但有两处可以调"
        } else if issueCount == 1 {
            subline = "能练，但有一处可以调"
        } else {
            subline = "很搭"
        }

        // 怎么调（按优先级取前两条）
        var tips: [String] = []
        if romMark == .fail {
            tips.append("座椅调低一档或坐近一点，让手柄和\(bodyPartName(muscleTitle))同高")
        }
        if forceMark == .fail {
            tips.append("拉长位不够，可以配一个开始时更重的动作")
        }
        if peakMark == .warn {
            tips.append("在顶端停 1 秒")
        }
        if peakMark == .fail {
            tips.append("减一点重量，快到顶时放慢")
        }
        let tip = tips.isEmpty ? "保持现在的座椅和站位就好" : tips.prefix(2).joined(separator: "；")

        return ResistanceFit(
            score: score,
            level: level,
            headline: headline,
            subline: subline,
            basisLabel: basisLabel,
            reasons: reasons,
            tip: tip
        )
    }

    private static func bodyPartName(_ muscleTitle: String?) -> String {
        guard let t = muscleTitle else { return "关节" }
        if t.contains("胸") || t.contains("背") { return "胸口" }
        if t.contains("腿") || t.contains("股") || t.contains("臀") { return "膝盖" }
        return "关节"
    }
}
