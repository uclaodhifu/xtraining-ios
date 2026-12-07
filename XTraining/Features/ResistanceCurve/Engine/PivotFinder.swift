import Foundation
import CoreGraphics

/// 最小二乘圆拟合结果：用于从挂片 / 手腕轨迹自动找转轴
struct PivotGuess: Codable, Hashable {
    var center: PlanePoint
    var radius: Double
    var rmsError: Double
    var arcDeg: Double

    var cgCenter: CGPoint { center.cgPoint }

    /// 误差 ≤ 8% 半径且弧长 ≥ 12° 才认为是圆弧
    var isArc: Bool {
        radius > 1e-6 && (rmsError / radius) <= 0.08 && arcDeg >= 12
    }
}

/// 根据挂片与手腕轨迹的圆拟合结果判断器械运动学类型
enum MachineKinematics: String, Codable, Hashable {
    case singlePivot     // 挂片和手绕同一转轴
    case multiLink       // 挂片和手各走圆弧，但圆心不同
    case slideOrComplex  // 手的轨迹不是圆弧（带滑轨 / 复杂连杆）
    case complexLinkage  // 挂片轨迹不是圆弧（六连杆等复杂连杆）

    var title: String {
        switch self {
        case .singlePivot: return String(localized: "Single Pivot")
        case .multiLink: return String(localized: "Multi-Link")
        case .slideOrComplex: return String(localized: "Sliding Rail")
        case .complexLinkage: return String(localized: "Complex Linkage")
        }
    }
}

/// 纯函数：Kåsa 最小二乘圆拟合 + Gauss-Newton 精修，并判断器械类型
enum PivotFinder {
    static func fitCircle(_ points: [CGPoint]) -> PivotGuess? {
        guard points.count >= 5 else { return nil }

        // 先去均值，提高数值稳定性
        let n = Double(points.count)
        let mx = points.reduce(0.0) { $0 + Double($1.x) } / n
        let my = points.reduce(0.0) { $0 + Double($1.y) } / n
        let xs = points.map { Double($0.x) - mx }
        let ys = points.map { Double($0.y) - my }

        // Kåsa 法：解 (x - cx)^2 + (y - cy)^2 = r^2  =>  a*x + b*y + c = x^2 + y^2
        var sxx = 0.0, sxy = 0.0, syy = 0.0
        var sxz = 0.0, syz = 0.0, sz = 0.0
        for i in 0..<points.count {
            let x = xs[i], y = ys[i], z = x * x + y * y
            sxx += x * x
            sxy += x * y
            syy += y * y
            sxz += x * z
            syz += y * z
            sz += z
        }

        guard let sol = solve3x3(
            [sxx, sxy, 0,
             sxy, syy, 0,
             0,   0,   n],
            [sxz, syz, sz]
        ) else { return nil }

        var cx = sol[0] * 0.5
        var cy = sol[1] * 0.5
        let r2 = sol[2] + cx * cx + cy * cy
        guard r2 > 1e-10 else { return nil }
        var r = sqrt(r2)

        // 2 步 Gauss-Newton 几何误差精修
        for _ in 0..<2 {
            var h00 = 0.0, h01 = 0.0, h02 = 0.0
            var h11 = 0.0, h12 = 0.0, h22 = 0.0
            var g0 = 0.0, g1 = 0.0, g2 = 0.0
            for i in 0..<points.count {
                let dx = xs[i] - cx
                let dy = ys[i] - cy
                let d = hypot(dx, dy)
                guard d > 1e-9 else { continue }
                let e = d - r
                let j0 = -dx / d
                let j1 = -dy / d
                let j2 = -1.0
                h00 += j0 * j0; h01 += j0 * j1; h02 += j0 * j2
                h11 += j1 * j1; h12 += j1 * j2; h22 += j2 * j2
                g0 += j0 * e; g1 += j1 * e; g2 += j2 * e
            }
            if let step = solve3x3(
                [h00, h01, h02,
                 h01, h11, h12,
                 h02, h12, h22],
                [-g0, -g1, -g2]
            ), step.allSatisfy({ $0.isFinite }) {
                cx += step[0]
                cy += step[1]
                r = max(1e-6, r + step[2])
            }
        }

        let center = CGPoint(x: cx + mx, y: cy + my)
        var sumSq = 0.0
        var prevA: Double? = nil
        var minA = Double.infinity
        var maxA = -Double.infinity
        for p in points {
            let dx = Double(p.x - center.x)
            let dy = Double(p.y - center.y)
            let d = hypot(dx, dy)
            let err = d - r
            sumSq += err * err
            let rawA = atan2(dy, dx)
            let unwrapped = prevA.map { LeverAngleFuser.unwrap(rawA, near: $0) } ?? rawA
            prevA = unwrapped
            minA = min(minA, unwrapped)
            maxA = max(maxA, unwrapped)
        }

        let rms = sqrt(sumSq / n)
        let arcDeg = (maxA - minA) * 180 / .pi
        return PivotGuess(center: PlanePoint(center), radius: r, rmsError: rms, arcDeg: arcDeg)
    }

    static func classify(plate: PivotGuess?, hand: PivotGuess?) -> MachineKinematics {
        let plateIsArc = plate?.isArc == true
        let handIsArc = hand?.isArc == true
        if plateIsArc && handIsArc, let p = plate, let h = hand {
            let dist = hypot(p.center.x - h.center.x, p.center.y - h.center.y)
            let minR = min(p.radius, h.radius)
            if dist < 0.15 * minR {
                return .singlePivot
            }
            return .multiLink
        }
        if !handIsArc {
            return .slideOrComplex
        }
        return .complexLinkage
    }

    private static func solve3x3(_ m: [Double], _ b: [Double]) -> [Double]? {
        var a = [
            [m[0], m[1], m[2], b[0]],
            [m[3], m[4], m[5], b[1]],
            [m[6], m[7], m[8], b[2]],
        ]
        for col in 0..<3 {
            var pivot = col
            for row in (col + 1)..<3 where abs(a[row][col]) > abs(a[pivot][col]) {
                pivot = row
            }
            guard abs(a[pivot][col]) > 1e-12 else { return nil }
            if pivot != col { a.swapAt(col, pivot) }
            let div = a[col][col]
            for k in col..<4 { a[col][k] /= div }
            for row in 0..<3 where row != col {
                let factor = a[row][col]
                for k in col..<4 { a[row][k] -= factor * a[col][k] }
            }
        }
        return [a[0][3], a[1][3], a[2][3]]
    }
}
