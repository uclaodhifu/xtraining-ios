import Foundation
import CoreGraphics

/// 纯函数：按用户视频里识别出的关节点与四肢比例，计算「你的关节实际受力」曲线与个体发力曲线
enum BodyLeverageAnalyzer {

    enum PrimaryJoint {
        case shoulder, elbow, knee

        var title: String {
            switch self {
            case .shoulder: return String(localized: "Shoulder")
            case .elbow: return String(localized: "Elbow")
            case .knee: return String(localized: "Knee")
            }
        }

        var isLowerBody: Bool { self == .knee }
    }

    static func primaryJoint(for muscle: MuscleProfileKind) -> PrimaryJoint {
        switch muscle {
        case .backRow, .chestPress, .chestFly, .shoulderRaise:
            return .shoulder
        case .bicepsCurl, .tricepsExtension:
            return .elbow
        case .quadExtension, .hamstringCurl, .squatPress:
            return .knee
        }
    }

    /// 关节到「过受力点、沿力方向直线」的垂直距离（关节力臂 d）
    static func momentArm(joint: CGPoint, point: CGPoint, forceDir: CGVector) -> Double {
        let len = hypot(Double(forceDir.dx), Double(forceDir.dy))
        guard len > 1e-9 else { return 0 }
        let ux = Double(forceDir.dx) / len
        let uy = Double(forceDir.dy) / len
        let rx = Double(point.x - joint.x)
        let ry = Double(point.y - joint.y)
        return abs(rx * uy - ry * ux)
    }

    /// 肢体比例标签：上肢小臂/大臂参考 0.80~0.85；下肢小腿/大腿参考 0.95~1.00，偏离超 8% 标「偏长/偏短」
    static func limbRatioLabel(ratio: Double, isLowerBody: Bool) -> String {
        if isLowerBody {
            if ratio < 0.95 * 0.92 { return String(localized: "Shorter shins") }
            if ratio > 1.00 * 1.08 { return String(localized: "Longer shins") }
            return String(localized: "Average shins")
        } else {
            if ratio < 0.80 * 0.92 { return String(localized: "Shorter forearms") }
            if ratio > 0.85 * 1.08 { return String(localized: "Longer forearms") }
            return String(localized: "Average forearms")
        }
    }

    /// 主分析入口：若有效关节点帧占比 < 50% 则返回 nil（退回一般人算法）
    static func analyze(
        input: PhysicsInput,
        machineCurve: [Double],
        romPerFrame: [Double],
        endFrameIndex: Int
    ) -> BodyLeverage? {
        guard input.modality != .selectorizedCam,
              let muscle = input.muscleProfile,
              machineCurve.count == ResistancePhysicsEngine.nodeCount,
              !input.frames.isEmpty,
              romPerFrame.count == input.frames.count else {
            return nil
        }

        let pj = primaryJoint(for: muscle)
        let total = input.frames.count

        // 1. 提取有效帧（同时拿到主关节和远端受力点）
        struct Sample {
            var frameIndex: Int
            var rom: Double
            var joint: CGPoint
            var proximal: CGPoint?
            var mid: CGPoint?
            var distal: CGPoint
            var pose: BodyPose
        }

        var samples: [Sample] = []
        samples.reserveCapacity(total)
        for i in input.frames.indices {
            guard let body = input.frames[i].body else { continue }
            let jPt: CGPoint?
            let dPt: CGPoint?
            let pPt: CGPoint?
            let mPt: CGPoint?
            switch pj {
            case .shoulder:
                jPt = body.shoulder
                dPt = body.wrist
                pPt = body.hip
                mPt = body.elbow
            case .elbow:
                jPt = body.elbow
                dPt = body.wrist
                pPt = body.shoulder
                mPt = body.elbow
            case .knee:
                jPt = body.knee
                dPt = body.ankle
                pPt = body.hip
                mPt = body.knee
            }
            guard let j = jPt, let d = dPt else { continue }
            samples.append(Sample(frameIndex: i, rom: romPerFrame[i], joint: j, proximal: pPt, mid: mPt, distal: d, pose: body))
        }

        // 缺失超过 50% 或样本太少 → 退回旧算法
        let validRatio = Double(samples.count) / Double(max(1, total))
        guard validRatio >= 0.50, samples.count >= 4 else { return nil }

        // 2. 每帧机器力的方向
        var rawDirs: [CGVector] = []
        rawDirs.reserveCapacity(samples.count)
        for idx in samples.indices {
            switch input.modality {
            case .freeWeight:
                rawDirs.append(CGVector(dx: 0, dy: -1))
            case .cablePulley:
                if let c = input.pulley {
                    let v = CGVector(dx: c.x - samples[idx].distal.x, dy: c.y - samples[idx].distal.y)
                    rawDirs.append(normalizeVec(v) ?? CGVector(dx: 0, dy: -1))
                } else {
                    rawDirs.append(CGVector(dx: 0, dy: -1))
                }
            case .plateLoadedLever, .plateLinkage:
                let lo = max(0, idx - 2)
                let hi = min(samples.count - 1, idx + 2)
                let v = CGVector(dx: samples[hi].distal.x - samples[lo].distal.x,
                                 dy: samples[hi].distal.y - samples[lo].distal.y)
                rawDirs.append(normalizeVec(v) ?? CGVector(dx: 0, dy: -1))
            case .selectorizedCam:
                rawDirs.append(CGVector(dx: 0, dy: -1))
            }
        }

        // 挂片模式对力方向做窗口 5 平滑
        let forceDirs: [CGVector]
        if input.modality == .plateLoadedLever || input.modality == .plateLinkage {
            let sx = ResistancePhysicsEngine.movingAverage(rawDirs.map { Double($0.dx) }, window: 5)
            let sy = ResistancePhysicsEngine.movingAverage(rawDirs.map { Double($0.dy) }, window: 5)
            forceDirs = zip(sx, sy).map { normalizeVec(CGVector(dx: $0, dy: $1)) ?? CGVector(dx: 0, dy: -1) }
        } else {
            forceDirs = rawDirs
        }

        // 3. 每帧关节力臂 d(t) 和实际受力 T(t) = R(rom) * d(t)
        var dSeries: [Double] = []
        var torqueSeries: [Double] = []
        var sampleROMs: [Double] = []
        var angleROMs: [Double] = []
        var angleStrengths: [Double] = []

        for idx in samples.indices {
            let s = samples[idx]
            let d = momentArm(joint: s.joint, point: s.distal, forceDir: forceDirs[idx])
            let rVal = interpolate21(machineCurve, atROM: s.rom)
            dSeries.append(d)
            torqueSeries.append(rVal * d)
            sampleROMs.append(s.rom)

            if let angDeg = jointAngleDeg(for: pj, pose: s.pose) {
                angleROMs.append(s.rom)
                angleStrengths.append(strengthByAngle(muscle: muscle, angleDeg: angDeg))
            }
        }

        let rawTorque21 = ResistancePhysicsEngine.resample(rom: sampleROMs, values: torqueSeries)
        let torque21 = ResistancePhysicsEngine.normalize(rawTorque21)

        // 个体发力曲线（若拿到关节角度）
        let personalStrength21: [Double]? = {
            guard angleROMs.count >= 4 else { return nil }
            let rawS = ResistancePhysicsEngine.resample(rom: angleROMs, values: angleStrengths)
            return ResistancePhysicsEngine.normalize(rawS)
        }()

        // 4. 开始 / 结束力臂比
        let startIdx = 0
        let endIdx = samples.indices.min {
            abs(samples[$0].frameIndex - endFrameIndex) < abs(samples[$1].frameIndex - endFrameIndex)
        } ?? (samples.count - 1)

        let dStart = max(dSeries[startIdx], 1e-6)
        let dEnd = dSeries[endIdx]
        let armEndPct = (dEnd / dStart) * 100

        // 5. 四肢比例（全视频中位数）
        var ratios: [Double] = []
        for s in samples {
            if pj.isLowerBody {
                if let hip = s.pose.hip, let knee = s.pose.knee, let ankle = s.pose.ankle {
                    let thigh = hypot(Double(knee.x - hip.x), Double(knee.y - hip.y))
                    let shank = hypot(Double(ankle.x - knee.x), Double(ankle.y - knee.y))
                    if thigh > 1e-5 && shank > 1e-5 { ratios.append(shank / thigh) }
                }
            } else {
                if let sh = s.pose.shoulder, let el = s.pose.elbow, let wr = s.pose.wrist {
                    let upper = hypot(Double(el.x - sh.x), Double(el.y - sh.y))
                    let fore = hypot(Double(wr.x - el.x), Double(wr.y - el.y))
                    if upper > 1e-5 && fore > 1e-5 { ratios.append(fore / upper) }
                }
            }
        }
        let defaultRatio = pj.isLowerBody ? 0.97 : 0.82
        let limbRatio = ResistancePhysicsEngine.median(ratios) ?? defaultRatio
        let ratioLabel = limbRatioLabel(ratio: limbRatio, isLowerBody: pj.isLowerBody)

        // 6. 一句话结论
        let strengthRef = personalStrength21 ?? ResistancePhysicsEngine.muscleCurve(muscle)
        let torquePeakIdx = torque21.indices.max { torque21[$0] < torque21[$1] } ?? 0
        let strengthPeakIdx = strengthRef.indices.max { strengthRef[$0] < strengthRef[$1] } ?? 0
        let torquePeakROM = Double(torquePeakIdx) * 5.0
        let strengthPeakROM = Double(strengthPeakIdx) * 5.0

        let conclusion: String
        if armEndPct < 60 {
            conclusion = String(localized: "At the end, your \(pj.title) moment arm is down to about half — the machine isn't actually hard at the top, so you can pause 1s at peak contraction")
        } else if armEndPct > 140 {
            conclusion = String(localized: "At the end, your \(pj.title) moment arm gets longer, making the top very demanding — slow down near lockout")
        } else if abs(torquePeakROM - strengthPeakROM) <= 15 {
            conclusion = String(localized: "Peak load on your joint lines up right where you're strongest")
        } else {
            conclusion = String(localized: "Peak load on your joint is at the \(romZone(torquePeakROM)), while you're strongest at the \(romZone(strengthPeakROM)) — adjust the seat to bring them closer")
        }

        let snapStart = BodyPoseSnapshot(
            joint: PlanePoint(samples[startIdx].joint),
            proximal: samples[startIdx].proximal.map(PlanePoint.init),
            mid: samples[startIdx].mid.map(PlanePoint.init),
            distal: PlanePoint(samples[startIdx].distal),
            forceDir: PlanePoint(x: Double(forceDirs[startIdx].dx), y: Double(forceDirs[startIdx].dy))
        )
        let snapEnd = BodyPoseSnapshot(
            joint: PlanePoint(samples[endIdx].joint),
            proximal: samples[endIdx].proximal.map(PlanePoint.init),
            mid: samples[endIdx].mid.map(PlanePoint.init),
            distal: PlanePoint(samples[endIdx].distal),
            forceDir: PlanePoint(x: Double(forceDirs[endIdx].dx), y: Double(forceDirs[endIdx].dy))
        )

        return BodyLeverage(
            joint: pj.title,
            isLowerBody: pj.isLowerBody,
            jointTorquePct: torque21,
            personalStrengthPct: personalStrength21,
            armStartPct: 100,
            armEndPct: armEndPct,
            limbRatio: limbRatio,
            limbRatioLabel: ratioLabel,
            keyStart: snapStart,
            keyEnd: snapEnd,
            conclusion: conclusion
        )
    }

    // MARK: - 关节角度与肌力查表

    static func jointAngleDeg(for joint: PrimaryJoint, pose: BodyPose) -> Double? {
        switch joint {
        case .shoulder:
            guard let sh = pose.shoulder, let el = pose.elbow else { return nil }
            let upperArm = CGVector(dx: el.x - sh.x, dy: el.y - sh.y)
            let trunk: CGVector = pose.hip.map { CGVector(dx: $0.x - sh.x, dy: $0.y - sh.y) } ?? CGVector(dx: 0, dy: -1)
            return angleBetween(upperArm, trunk)
        case .elbow:
            guard let sh = pose.shoulder, let el = pose.elbow, let wr = pose.wrist else { return nil }
            return angleBetween(CGVector(dx: sh.x - el.x, dy: sh.y - el.y),
                                CGVector(dx: wr.x - el.x, dy: wr.y - el.y))
        case .knee:
            guard let hip = pose.hip, let kn = pose.knee, let an = pose.ankle else { return nil }
            return angleBetween(CGVector(dx: hip.x - kn.x, dy: hip.y - kn.y),
                                CGVector(dx: an.x - kn.x, dy: an.y - kn.y))
        }
    }

    /// 常见肌力-关节角度查表（返回 0...100）
    static func strengthByAngle(muscle: MuscleProfileKind, angleDeg: Double) -> Double {
        let table: [(Double, Double)]
        switch muscle {
        case .backRow:          // 肩屈曲角越大（手臂前伸/上举）背阔肌拉长越有力
            table = [(0, 48), (30, 65), (60, 86), (90, 100), (135, 92), (180, 75)]
        case .chestPress:       // 肩外展/水平伸展中段偏前最有爆发力
            table = [(0, 62), (30, 88), (60, 100), (90, 92), (120, 74), (160, 55)]
        case .chestFly:
            table = [(0, 52), (30, 76), (60, 96), (90, 100), (120, 88), (160, 70)]
        case .shoulderRaise:    // 侧平举 30°~60° 最强，高举减弱
            table = [(0, 75), (30, 96), (60, 100), (90, 78), (120, 56), (160, 42)]
        case .bicepsCurl:       // 肘角 90° 左右（中段）最强
            table = [(40, 62), (70, 92), (90, 100), (120, 90), (150, 70), (175, 55)]
        case .tricepsExtension: // 肘屈曲拉长位到中段强，伸直略弱
            table = [(45, 95), (75, 100), (105, 92), (135, 76), (170, 58)]
        case .quadExtension:    // 膝角 60°~110°（微屈到中段）最强，完全伸直变弱
            table = [(45, 72), (75, 96), (105, 100), (135, 84), (165, 62), (180, 52)]
        case .hamstringCurl:    // 膝较伸直（拉长位）强，深屈变弱
            table = [(45, 52), (75, 72), (105, 88), (135, 98), (165, 100), (180, 92)]
        case .squatPress:       // 深蹲/腿举：越接近伸直越有力
            table = [(50, 58), (80, 72), (110, 86), (140, 96), (170, 100)]
        }
        return interpolateTable(table, at: angleDeg)
    }

    private static func angleBetween(_ a: CGVector, _ b: CGVector) -> Double? {
        let la = hypot(Double(a.dx), Double(a.dy))
        let lb = hypot(Double(b.dx), Double(b.dy))
        guard la > 1e-6, lb > 1e-6 else { return nil }
        let cosV = max(-1, min(1, (Double(a.dx * b.dx) + Double(a.dy * b.dy)) / (la * lb)))
        return acos(cosV) * 180 / .pi
    }

    private static func normalizeVec(_ v: CGVector) -> CGVector? {
        let len = hypot(Double(v.dx), Double(v.dy))
        guard len > 1e-6 else { return nil }
        return CGVector(dx: v.dx / CGFloat(len), dy: v.dy / CGFloat(len))
    }

    private static func interpolate21(_ curve: [Double], atROM rom: Double) -> Double {
        let clamped = min(100, max(0, rom))
        let pos = clamped / 5.0
        let lo = min(curve.count - 1, max(0, Int(floor(pos))))
        let hi = min(curve.count - 1, lo + 1)
        let frac = pos - Double(lo)
        return curve[lo] + (curve[hi] - curve[lo]) * frac
    }

    private static func interpolateTable(_ pts: [(Double, Double)], at x: Double) -> Double {
        guard let first = pts.first, let last = pts.last else { return 80 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1]
            if x >= a.0 && x <= b.0 {
                let t = (x - a.0) / max(1e-6, b.0 - a.0)
                return a.1 + (b.1 - a.1) * t
            }
        }
        return last.1
    }

    private static func romZone(_ rom: Double) -> String {
        if rom <= 30 { return String(localized: "start") }
        if rom >= 70 { return String(localized: "end") }
        return String(localized: "mid-range")
    }
}
