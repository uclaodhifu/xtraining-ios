import Foundation
import CoreGraphics

/// 四连杆 5 个几何点（开始帧，引擎坐标，y 朝上）
struct FourBarGeometry: Codable, Hashable {
    var handlePivot: PlanePoint   // ① 手柄杆转轴 O1
    var platePivot: PlanePoint    // ② 挂片杆转轴 O2
    var handleJoint: PlanePoint   // ③ 连杆在手柄杆上的接头 A0
    var plateJoint: PlanePoint    // ④ 连杆在挂片杆上的接头 B0
    var plateCenter: PlanePoint   // ⑤ 挂片中心 W0
}

struct FourBarSolution: Equatable {
    var rawCurve: [Double]        // 21 点未归一化阻力
    var solvedRatio: Double       // 闭合方程有解的帧占比
    var fallbackNote: String?     // 无解帧 > 20% 时的退回提示
}

/// 纯静力学四连杆求解器（不受动作快慢影响）
enum FourBarSolver {
    /// 给定手柄杆相对起点的转角 deltaRad 与手腕位置，求手上的静力学阻力（单位挂片重量 W = 1）
    static func handForce(
        geometry g: FourBarGeometry,
        handleDeltaRad: Double,
        handPoint: CGPoint,
        handVelocity: CGVector? = nil
    ) -> Double? {
        let o1 = g.handlePivot.cgPoint
        let o2 = g.platePivot.cgPoint
        let a0 = g.handleJoint.cgPoint
        let b0 = g.plateJoint.cgPoint
        let w0 = g.plateCenter.cgPoint

        let l1 = hypot(Double(a0.x - o1.x), Double(a0.y - o1.y))
        let l2 = hypot(Double(b0.x - o2.x), Double(b0.y - o2.y))
        let lc = hypot(Double(b0.x - a0.x), Double(b0.y - a0.y))
        let rW = hypot(Double(w0.x - o2.x), Double(w0.y - o2.y))
        let rHand = hypot(Double(handPoint.x - o1.x), Double(handPoint.y - o1.y))
        guard l1 > 1e-6, l2 > 1e-6, lc > 1e-6, rW > 1e-6, rHand > 1e-6 else { return nil }

        // 初始装配分支符号，确保求解时始终留在同一连续分支
        let initCross = Double((b0.x - a0.x) * (o2.y - a0.y) - (b0.y - a0.y) * (o2.x - a0.x))
        let branchSign: Double = initCross >= 0 ? 1 : -1

        // 旋转 ③ 到新位置 A
        let a0Ang = atan2(Double(a0.y - o1.y), Double(a0.x - o1.x))
        let a = CGPoint(x: o1.x + CGFloat(l1 * cos(a0Ang + handleDeltaRad)),
                        y: o1.y + CGFloat(l1 * sin(a0Ang + handleDeltaRad)))

        // 求圆 (A, lc) 与圆 (O2, l2) 的交点 B
        guard let b = circleIntersection(c1: a, r1: lc, c2: o2, r2: l2, branchSign: branchSign) else {
            return nil
        }

        // 挂片杆转角 -> 挂片新位置 W
        let b0Ang = atan2(Double(b0.y - o2.y), Double(b0.x - o2.x))
        let bAng = atan2(Double(b.y - o2.y), Double(b.x - o2.x))
        let plateDelta = LeverAngleFuser.shortestDelta(from: b0Ang, to: bAng)
        let w0Ang = atan2(Double(w0.y - o2.y), Double(w0.x - o2.x))
        let w = CGPoint(x: o2.x + CGFloat(rW * cos(w0Ang + plateDelta)),
                        y: o2.y + CGFloat(rW * sin(w0Ang + plateDelta)))

        // 挂片力矩 Tp = W * |Wx - O2x|（重力竖直向下，W = 1）
        let tp = abs(Double(w.x - o2.x))

        // 连杆力 F = Tp / d(O2, AB)
        let d2 = pointToLineDistance(o2, lineA: a, lineB: b)
        guard d2 > 1e-6 else { return nil }
        let couplerForce = tp / d2

        // 手柄杆力矩 Th = F * d(O1, AB)
        let d1 = pointToLineDistance(o1, lineA: a, lineB: b)
        let th = couplerForce * d1

        // 手上的阻力 = Th / (rHand * cos α)
        var cosAlpha = 1.0
        if let vel = handVelocity {
            let vm = hypot(Double(vel.dx), Double(vel.dy))
            if vm > 1e-6 {
                let tx = -Double(handPoint.y - o1.y) / rHand
                let ty = Double(handPoint.x - o1.x) / rHand
                let dot = abs((Double(vel.dx) / vm) * tx + (Double(vel.dy) / vm) * ty)
                cosAlpha = max(0.25, min(1.0, dot))
            }
        }

        return th / (rHand * cosAlpha)
    }

    /// 对整段发力帧求解四连杆阻力并重采样成 21 个 ROM 节点
    static func solve(
        geometry g: FourBarGeometry,
        frames: [TrackedFrame],
        concentricIndices: [Int],
        romPerFrame: [Double]
    ) -> FourBarSolution {
        let o1 = g.handlePivot.cgPoint
        guard let firstHand = frames.compactMap(\.hand).first else {
            return FourBarSolution(rawCurve: [], solvedRatio: 0, fallbackNote: String(localized: "This doesn't look like a four-bar linkage; switched to plate lift ÷ hand travel"))
        }
        let h0Ang = atan2(Double(firstHand.y - o1.y), Double(firstHand.x - o1.x))

        var solvedROM: [Double] = []
        var solvedVal: [Double] = []
        var prevAng = h0Ang
        var total = 0

        for idx in concentricIndices {
            guard idx < frames.count, idx < romPerFrame.count, let h = frames[idx].hand else { continue }
            total += 1
            let rawA = atan2(Double(h.y - o1.y), Double(h.x - o1.x))
            let unwrapped = LeverAngleFuser.unwrap(rawA, near: prevAng)
            prevAng = unwrapped
            let delta = unwrapped - h0Ang

            var vel: CGVector? = nil
            if idx > 0, idx + 1 < frames.count, let hp = frames[idx - 1].hand, let hn = frames[idx + 1].hand {
                vel = CGVector(dx: hn.x - hp.x, dy: hn.y - hp.y)
            }

            if let f = handForce(geometry: g, handleDeltaRad: delta, handPoint: h, handVelocity: vel), f.isFinite {
                solvedROM.append(romPerFrame[idx])
                solvedVal.append(f)
            }
        }

        let ratio = total > 0 ? Double(solvedVal.count) / Double(total) : 0
        if ratio < 0.80 || solvedVal.count < 4 {
            return FourBarSolution(
                rawCurve: [],
                solvedRatio: ratio,
                fallbackNote: String(localized: "This doesn't look like a four-bar linkage; switched to plate lift ÷ hand travel")
            )
        }

        let curve = ResistancePhysicsEngine.resample(rom: solvedROM, values: solvedVal)
        return FourBarSolution(rawCurve: curve, solvedRatio: ratio, fallbackNote: nil)
    }

    /// 两圆交点（无解返回 nil）
    static func circleIntersection(c1: CGPoint, r1: Double, c2: CGPoint, r2: Double, branchSign: Double) -> CGPoint? {
        let dx = Double(c2.x - c1.x)
        let dy = Double(c2.y - c1.y)
        let d = hypot(dx, dy)
        guard d > 1e-9, d <= r1 + r2 + 1e-9, d >= abs(r1 - r2) - 1e-9 else { return nil }

        let a = (r1 * r1 - r2 * r2 + d * d) / (2 * d)
        let h2 = max(0, r1 * r1 - a * a)
        let h = sqrt(h2)
        let xm = Double(c1.x) + a * dx / d
        let ym = Double(c1.y) + a * dy / d

        let p1 = CGPoint(x: xm + h * (-dy / d), y: ym + h * (dx / d))
        let p2 = CGPoint(x: xm - h * (-dy / d), y: ym - h * (dx / d))

        let cross1 = Double((p1.x - c1.x) * (c2.y - c1.y) - (p1.y - c1.y) * (c2.x - c1.x))
        return (cross1 * branchSign >= 0) ? p1 : p2
    }

    static func pointToLineDistance(_ p: CGPoint, lineA a: CGPoint, lineB b: CGPoint) -> Double {
        let dx = Double(b.x - a.x)
        let dy = Double(b.y - a.y)
        let len = hypot(dx, dy)
        guard len > 1e-9 else { return 0 }
        return abs(dx * Double(a.y - p.y) - Double(a.x - p.x) * dy) / len
    }
}
