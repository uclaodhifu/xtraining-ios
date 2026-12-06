import Foundation
import AVFoundation
import CoreGraphics
import CoreImage
import Vision

/// 识别出的刚体杆角色
enum LinkageRole: String, Codable, Hashable {
    case handleArm  // 手柄杆（离手腕最近）
    case plateArm   // 挂片杆（包含挂片或离中心最远且竖直位移最大）
    case coupler    // 连杆（转轴离散度大，两头都在动）
    case other      // 其他杆

    var title: String {
        switch self {
        case .handleArm: return String(localized: "Handle Arm")
        case .plateArm: return String(localized: "Plate Arm")
        case .coupler: return String(localized: "Coupler Link")
        case .other: return String(localized: "Other Link")
        }
    }
}

/// AI 连杆识别得出的器械结构类型
enum DetectedLinkageKind: String, Codable, Hashable {
    case singlePivot
    case fourBar
    case complex
    case unrecognized

    var title: String {
        switch self {
        case .singlePivot: return String(localized: "Single Pivot")
        case .fourBar: return String(localized: "Four-Bar Linkage")
        case .complex: return String(localized: "Complex Linkage (6-bar, etc.)")
        case .unrecognized: return String(localized: "Unrecognized")
        }
    }
}

/// 单帧对中 RANSAC 分割出的一根刚体运动（保留供纯函数单测兼容）
struct RigidMotion: Equatable {
    var omega: Double          // 角速度（rad/帧）
    var center: CGPoint        // 瞬时转动中心 c（像素坐标）
    var inlierIndices: [Int]   // 属于这根杆的运动点下标
    var centroid: CGPoint      // 内点空间质心（像素坐标）
    var meanResidual: Double   // 内点平均残差（像素）
}

/// 开始→结束大位移有限转动模型（p1 = R(θ)·(p0 - c) + c）
struct FiniteRotationMotion: Equatable {
    var theta: Double            // 旋转角（rad）
    var center: CGPoint          // 转动中心 c（像素坐标）
    var inlierIndices: [Int]     // 内点下标
    var centroidStart: CGPoint   // 开始帧内点质心
    var centroidEnd: CGPoint     // 结束帧内点质心
    var meanResidual: Double     // 内点平均残差（像素）
    var pivotSpreadRatio: Double // 中间轨迹圆拟合圆心离散度 / 短边
    var isFixedPivot: Bool       // 离散度 < 3% 且转轴有效
    var isPivotValid: Bool       // 转轴不能落在内点凸包内部且贴近内点
    var confidence: Int          // 0...95
}

/// 单条光流位移向量（Vision 归一化坐标，供「看一下 AI 怎么找的」叠加箭头）
struct FlowVectorVision: Equatable, Hashable {
    var start: CGPoint
    var end: CGPoint
}

/// 跨帧合并后的一根杆
struct DetectedLink: Identifiable, Equatable {
    var id: Int
    var role: LinkageRole
    var isFixedPivot: Bool
    var pivotVision: CGPoint
    var pivotSpreadRatio: Double
    var confidence: Int                   // 0...95
    var samplePointsVision: [CGPoint]
    var flowVectorsVision: [FlowVectorVision] = []
    var startLineEndVision: CGPoint?
    var endLineEndVision: CGPoint?
    var thetaRad: Double = 0
}

/// 两根相邻杆之间的接头
struct DetectedJoint: Identifiable, Equatable {
    var id: Int
    var linkA: Int
    var linkB: Int
    var pointVision: CGPoint
}

/// 多帧刚体聚类后的纯函数汇总（便于单元测试）
struct MultiFrameLinkageSummary: Equatable {
    struct TrackedBody: Equatable {
        var id: Int
        var isFixedPivot: Bool
        var pivotCenter: CGPoint
        var pivotSpreadRatio: Double
        var centroid: CGPoint
        var confidence: Int
        var role: LinkageRole
    }

    var kind: DetectedLinkageKind
    var bodies: [TrackedBody]
    var chosenAlgorithm: AILinkageResult.ChosenAlgorithm
}

/// 端到端纯函数分割输出结果（便于单元测试直接验证一致性、种子约束与噪声兜底）
struct FiniteLinkageAnalysis: Equatable {
    var kind: DetectedLinkageKind
    var links: [DetectedLink]
    var joints: [DetectedJoint]
    var plateCenterVision: CGPoint?
    var plateEndVision: CGPoint?
    var handlePivotVision: CGPoint?
    var platePivotVision: CGPoint?
    var handleJointVision: CGPoint?
    var plateJointVision: CGPoint?
    var chosenAlgorithm: AILinkageResult.ChosenAlgorithm
    var unrecognizedMessage: String?
    var linkInlierIndices: [[Int]]
}

/// AI 连杆识别完整结果（传给确认页和物理引擎）
struct AILinkageResult: Equatable {
    enum ChosenAlgorithm: String, Codable, Hashable {
        case lever
        case fourBar
        case dyDs
    }

    var kind: DetectedLinkageKind
    var links: [DetectedLink]
    var joints: [DetectedJoint]
    var plateCenterVision: CGPoint?
    var plateEndVision: CGPoint? = nil
    var handlePivotVision: CGPoint?
    var platePivotVision: CGPoint?
    var handleJointVision: CGPoint?
    var plateJointVision: CGPoint?
    var startImage: CGImage?
    var endImage: CGImage?
    var endTime: Double
    var chosenAlgorithm: ChosenAlgorithm
    var warningMessages: [String] = []
    var unrecognizedMessage: String? = nil

    static func == (lhs: AILinkageResult, rhs: AILinkageResult) -> Bool {
        lhs.kind == rhs.kind &&
        lhs.links == rhs.links &&
        lhs.joints == rhs.joints &&
        lhs.plateCenterVision == rhs.plateCenterVision &&
        lhs.plateEndVision == rhs.plateEndVision &&
        lhs.handlePivotVision == rhs.handlePivotVision &&
        lhs.platePivotVision == rhs.platePivotVision &&
        lhs.handleJointVision == rhs.handleJointVision &&
        lhs.plateJointVision == rhs.plateJointVision &&
        lhs.endTime == rhs.endTime &&
        lhs.chosenAlgorithm == rhs.chosenAlgorithm &&
        lhs.warningMessages == rhs.warningMessages &&
        lhs.unrecognizedMessage == rhs.unrecognizedMessage
    }
}

enum LinkageDetectionError: Error, LocalizedError, Equatable {
    case cameraTooShaky
    case tooFewMovingPoints
    case cannotReadVideo

    var errorDescription: String? {
        switch self {
        case .cameraTooShaky: return String(localized: "Phone moved too much. Keep it steady and record again.")
        case .tooFewMovingPoints: return String(localized: "Couldn't recognize this video. Try filming steadily from a pure side angle, or tap the plate manually.")
        case .cannotReadVideo: return String(localized: "Unable to read this video. Try another clip.")
        }
    }
}

/// 纯函数 + Vision 流水线：开始/结束大位移有限转动 RANSAC + 单应去晃 + 录屏裁剪遮罩 + 种子约束
enum LinkageDetector {

    static var defaultUnrecognizedMessage: String {
        String(localized: "Couldn't recognize this video. Try filming steadily from a pure side angle, or tap the plate manually.")
    }
    static var shakyWarningMessage: String {
        String(localized: "Camera was a bit shaky. Holding the phone steady gives more accurate results.")
    }
    static var screenRecordingWarningMessage: String {
        String(localized: "This looks like a screen recording. Using the original video gives more accurate results.")
    }

    // MARK: - 1. 瞬时 2D 旋转求解（保留供兼容与单测）

    static func solveRigid2D(p1: CGPoint, v1: CGVector, p2: CGPoint, v2: CGVector) -> (omega: Double, center: CGPoint)? {
        let dpx = Double(p2.x - p1.x)
        let dpy = Double(p2.y - p1.y)
        let denom = dpx * dpx + dpy * dpy
        guard denom > 4.0 else { return nil }
        let dvx = Double(v2.dx - v1.dx)
        let dvy = Double(v2.dy - v1.dy)
        let omega = (dpx * dvy - dpy * dvx) / denom
        guard abs(omega) > 1e-4, omega.isFinite else { return nil }

        let c1x = Double(p1.x) - Double(v1.dy) / omega
        let c1y = Double(p1.y) + Double(v1.dx) / omega
        let c2x = Double(p2.x) - Double(v2.dy) / omega
        let c2y = Double(p2.y) + Double(v2.dx) / omega
        let cx = 0.5 * (c1x + c2x)
        let cy = 0.5 * (c1y + c2y)
        guard cx.isFinite, cy.isFinite else { return nil }
        return (omega, CGPoint(x: cx, y: cy))
    }

    static func refineRigid2D(points: [CGPoint], velocities: [CGVector], indices: [Int]) -> (omega: Double, center: CGPoint)? {
        guard indices.count >= 2 else { return nil }
        let n = Double(indices.count)
        var mx = 0.0, my = 0.0, mvx = 0.0, mvy = 0.0
        for i in indices {
            mx += Double(points[i].x)
            my += Double(points[i].y)
            mvx += Double(velocities[i].dx)
            mvy += Double(velocities[i].dy)
        }
        mx /= n; my /= n; mvx /= n; mvy /= n

        var num = 0.0, den = 0.0
        for i in indices {
            let dx = Double(points[i].x) - mx
            let dy = Double(points[i].y) - my
            let dvx = Double(velocities[i].dx) - mvx
            let dvy = Double(velocities[i].dy) - mvy
            num += dx * dvy - dy * dvx
            den += dx * dx + dy * dy
        }
        guard den > 1e-6 else { return nil }
        let omega = num / den
        guard abs(omega) > 1e-4, omega.isFinite else { return nil }

        let ux = mvx + omega * my
        let uy = mvy - omega * mx
        let cx = -uy / omega
        let cy = ux / omega
        guard cx.isFinite, cy.isFinite else { return nil }
        return (omega, CGPoint(x: cx, y: cy))
    }

    static func residual(point p: CGPoint, velocity v: CGVector, omega: Double, center c: CGPoint) -> Double {
        let vxHat = -omega * Double(p.y - c.y)
        let vyHat = omega * Double(p.x - c.x)
        return hypot(Double(v.dx) - vxHat, Double(v.dy) - vyHat)
    }

    static func subtractTranslation(_ velocities: [CGVector], shift: CGVector) -> [CGVector] {
        velocities.map { CGVector(dx: $0.dx - shift.dx, dy: $0.dy - shift.dy) }
    }

    static func segmentRigidMotions(
        points: [CGPoint],
        velocities: [CGVector],
        maxBodies: Int = 4,
        seed: UInt64 = 42,
        residualThreshold: Double = 0.8,
        minSpeed: Double = 0.5
    ) -> [RigidMotion] {
        guard points.count == velocities.count, points.count >= 6 else { return [] }

        var remaining: [Int] = []
        remaining.reserveCapacity(points.count)
        for i in points.indices {
            if hypot(Double(velocities[i].dx), Double(velocities[i].dy)) >= minSpeed {
                remaining.append(i)
            }
        }
        let totalMoving = remaining.count
        guard totalMoving >= 6 else { return [] }

        let minInliers = max(6, Int(Double(totalMoving) * 0.05))
        var rng = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        func nextIndex(_ count: Int) -> Int {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Int((rng >> 33) % UInt64(count))
        }

        var found: [RigidMotion] = []
        for _ in 0..<maxBodies {
            guard remaining.count >= minInliers else { break }

            var bestInliers: [Int] = []
            var bestModel: (omega: Double, center: CGPoint)? = nil
            let trials = min(450, max(160, remaining.count * 2))

            for _ in 0..<trials {
                let a = remaining[nextIndex(remaining.count)]
                let b = remaining[nextIndex(remaining.count)]
                if a == b { continue }
                guard let hyp = solveRigid2D(p1: points[a], v1: velocities[a], p2: points[b], v2: velocities[b]) else {
                    continue
                }
                var inliers: [Int] = []
                inliers.reserveCapacity(remaining.count)
                for idx in remaining {
                    if residual(point: points[idx], velocity: velocities[idx], omega: hyp.omega, center: hyp.center) < residualThreshold {
                        inliers.append(idx)
                    }
                }
                if inliers.count > bestInliers.count {
                    bestInliers = inliers
                    bestModel = hyp
                }
            }

            guard bestInliers.count >= minInliers, let initModel = bestModel else { break }

            let refined = refineRigid2D(points: points, velocities: velocities, indices: bestInliers) ?? initModel
            var finalInliers: [Int] = []
            var sumRes = 0.0
            var sx = 0.0, sy = 0.0
            for idx in remaining {
                let r = residual(point: points[idx], velocity: velocities[idx], omega: refined.omega, center: refined.center)
                if r < residualThreshold {
                    finalInliers.append(idx)
                    sumRes += r
                    sx += Double(points[idx].x)
                    sy += Double(points[idx].y)
                }
            }
            guard finalInliers.count >= minInliers else { break }

            let finalModel = refineRigid2D(points: points, velocities: velocities, indices: finalInliers) ?? refined
            let centroid = CGPoint(x: sx / Double(finalInliers.count), y: sy / Double(finalInliers.count))
            found.append(RigidMotion(
                omega: finalModel.omega,
                center: finalModel.center,
                inlierIndices: finalInliers,
                centroid: centroid,
                meanResidual: sumRes / Double(finalInliers.count)
            ))

            let inlierSet = Set(finalInliers)
            remaining.removeAll { inlierSet.contains($0) }
        }

        return found
    }

    static func classifyMultiFrame(
        _ frameBodies: [[RigidMotion]],
        shortSide: Double,
        totalMovingPerFrame: [Int]? = nil,
        wristPoint: CGPoint? = nil
    ) -> MultiFrameLinkageSummary {
        struct Cluster {
            var centers: [CGPoint]
            var centroids: [CGPoint]
            var inlierRatios: [Double]
        }

        var clusters: [Cluster] = []
        let mergeDist = max(12.0, shortSide * 0.18)

        for (fi, bodies) in frameBodies.enumerated() {
            let totalMov = max(1, (totalMovingPerFrame != nil && fi < totalMovingPerFrame!.count)
                               ? totalMovingPerFrame![fi]
                               : bodies.reduce(0) { $0 + $1.inlierIndices.count })
            var usedClusters = Set<Int>()
            for b in bodies {
                let ratio = min(1.0, Double(b.inlierIndices.count) / Double(totalMov))
                let available = clusters.indices.filter { !usedClusters.contains($0) }
                if let matchIdx = available.min(by: {
                    hypot(Double(clusters[$0].centroids.last!.x - b.centroid.x),
                          Double(clusters[$0].centroids.last!.y - b.centroid.y)) <
                    hypot(Double(clusters[$1].centroids.last!.x - b.centroid.x),
                          Double(clusters[$1].centroids.last!.y - b.centroid.y))
                }), hypot(Double(clusters[matchIdx].centroids.last!.x - b.centroid.x),
                          Double(clusters[matchIdx].centroids.last!.y - b.centroid.y)) <= mergeDist {
                    clusters[matchIdx].centers.append(b.center)
                    clusters[matchIdx].centroids.append(b.centroid)
                    clusters[matchIdx].inlierRatios.append(ratio)
                    usedClusters.insert(matchIdx)
                } else {
                    let newIdx = clusters.count
                    clusters.append(Cluster(centers: [b.center], centroids: [b.centroid], inlierRatios: [ratio]))
                    usedClusters.insert(newIdx)
                }
            }
        }

        var tracked: [MultiFrameLinkageSummary.TrackedBody] = []
        for (idx, cl) in clusters.enumerated() {
            let cx = ResistancePhysicsEngine.median(cl.centers.map { Double($0.x) }) ?? Double(cl.centers[0].x)
            let cy = ResistancePhysicsEngine.median(cl.centers.map { Double($0.y) }) ?? Double(cl.centers[0].y)
            let mx = cl.centers.reduce(0.0) { $0 + Double($1.x) } / Double(cl.centers.count)
            let my = cl.centers.reduce(0.0) { $0 + Double($1.y) } / Double(cl.centers.count)
            let variance = cl.centers.reduce(0.0) { acc, c in
                let dx = Double(c.x) - mx, dy = Double(c.y) - my
                return acc + dx * dx + dy * dy
            } / Double(max(1, cl.centers.count))
            let std = sqrt(variance)
            let spreadRatio = std / max(shortSide, 1.0)
            let isFixed = spreadRatio < 0.03

            let avgInlier = cl.inlierRatios.reduce(0, +) / Double(max(1, cl.inlierRatios.count))
            let presence = min(1.0, Double(cl.centers.count) / Double(max(1, frameBodies.count)))
            let stability = isFixed ? max(0.0, 1.0 - spreadRatio / 0.06) : max(0.5, presence)
            let conf = min(95, max(0, Int((min(1.0, avgInlier * 2.5) * stability * 100).rounded())))

            let centX = cl.centroids.reduce(0.0) { $0 + Double($1.x) } / Double(cl.centroids.count)
            let centY = cl.centroids.reduce(0.0) { $0 + Double($1.y) } / Double(cl.centroids.count)

            tracked.append(MultiFrameLinkageSummary.TrackedBody(
                id: idx,
                isFixedPivot: isFixed,
                pivotCenter: CGPoint(x: cx, y: cy),
                pivotSpreadRatio: spreadRatio,
                centroid: CGPoint(x: centX, y: centY),
                confidence: conf,
                role: isFixed ? .other : .coupler
            ))
        }

        let fixedIndices = tracked.indices.filter { tracked[$0].isFixedPivot }
        if fixedIndices.count == 1 {
            tracked[fixedIndices[0]].role = .plateArm
        } else if fixedIndices.count >= 2 {
            if let w = wristPoint {
                let sorted = fixedIndices.sorted {
                    hypot(Double(tracked[$0].centroid.x - w.x), Double(tracked[$0].centroid.y - w.y)) <
                    hypot(Double(tracked[$1].centroid.x - w.x), Double(tracked[$1].centroid.y - w.y))
                }
                tracked[sorted.first!].role = .handleArm
                tracked[sorted.last!].role = .plateArm
            } else {
                tracked[fixedIndices[0]].role = .handleArm
                tracked[fixedIndices[1]].role = .plateArm
            }
        }

        let couplerCount = tracked.filter { !$0.isFixedPivot }.count
        let kind: DetectedLinkageKind
        if fixedIndices.count == 1 && couplerCount == 0 {
            kind = .singlePivot
        } else if fixedIndices.count == 2 && couplerCount >= 1 {
            kind = .fourBar
        } else {
            kind = .complex
        }

        let chosen: AILinkageResult.ChosenAlgorithm
        switch kind {
        case .singlePivot:
            chosen = .lever
        case .fourBar:
            let coreConfs = tracked.filter { $0.role == .handleArm || $0.role == .plateArm || $0.role == .coupler }.prefix(3).map(\.confidence)
            if coreConfs.count == 3 && coreConfs.allSatisfy({ $0 >= 50 }) {
                chosen = .fourBar
            } else {
                chosen = .dyDs
            }
        case .complex, .unrecognized:
            chosen = .dyDs
        }

        return MultiFrameLinkageSummary(kind: kind, bodies: tracked, chosenAlgorithm: chosen)
    }

    static func findJoint(
        between a: RigidMotion,
        and b: RigidMotion,
        points: [CGPoint],
        velocities: [CGVector],
        threshold: Double = 1.6
    ) -> CGPoint? {
        var sx = 0.0, sy = 0.0, count = 0
        for i in points.indices {
            let ra = residual(point: points[i], velocity: velocities[i], omega: a.omega, center: a.center)
            let rb = residual(point: points[i], velocity: velocities[i], omega: b.omega, center: b.center)
            if ra < threshold && rb < threshold {
                sx += Double(points[i].x)
                sy += Double(points[i].y)
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return CGPoint(x: sx / Double(count), y: sy / Double(count))
    }

    // MARK: - 2. 有限转动模型：开始帧 → 结束帧大位移 RANSAC（核心纯函数）

    /// 将点 p 绕 center 旋转 theta（rad）
    static func rotatePoint(_ p: CGPoint, around c: CGPoint, by theta: Double) -> CGPoint {
        let ct = cos(theta), st = sin(theta)
        let dx = Double(p.x - c.x)
        let dy = Double(p.y - c.y)
        return CGPoint(
            x: Double(c.x) + ct * dx - st * dy,
            y: Double(c.y) + st * dx + ct * dy
        )
    }

    /// 有限转动残差 |p1 - (R(θ)(p0 - c) + c)|
    static func finiteRotationResidual(start p0: CGPoint, end p1: CGPoint, theta: Double, center c: CGPoint) -> Double {
        let pred = rotatePoint(p0, around: c, by: theta)
        return hypot(Double(p1.x - pred.x), Double(p1.y - pred.y))
    }

    /// 2 点解有限转动 p1 = R(θ)·(p0 - c) + c
    static func solveFiniteRotation(p0a: CGPoint, p1a: CGPoint, p0b: CGPoint, p1b: CGPoint) -> (theta: Double, center: CGPoint)? {
        let ux = Double(p0b.x - p0a.x), uy = Double(p0b.y - p0a.y)
        let vx = Double(p1b.x - p1a.x), vy = Double(p1b.y - p1a.y)
        let lu = hypot(ux, uy)
        let lv = hypot(vx, vy)
        guard lu >= 4.0, lv >= 4.0 else { return nil }
        // 刚体保长检查（容许 25% 光流误差）
        guard abs(lv - lu) / max(lu, 1.0) < 0.25 else { return nil }

        let dot = ux * vx + uy * vy
        let cross = ux * vy - uy * vx
        let theta = atan2(cross, dot)
        guard abs(theta) > 0.02, theta.isFinite else { return nil } // 至少转动约 1.15°

        let ct = cos(theta), st = sin(theta)
        let denom = 2.0 * (1.0 - ct)
        guard denom > 1e-6 else { return nil }

        func centerFrom(_ p0: CGPoint, _ p1: CGPoint) -> CGPoint {
            let rx = Double(p1.x) - (ct * Double(p0.x) - st * Double(p0.y))
            let ry = Double(p1.y) - (st * Double(p0.x) + ct * Double(p0.y))
            let m = 1.0 - ct
            let cx = (m * rx - st * ry) / denom
            let cy = (st * rx + m * ry) / denom
            return CGPoint(x: cx, y: cy)
        }

        let ca = centerFrom(p0a, p1a)
        let cb = centerFrom(p0b, p1b)
        let cx = 0.5 * Double(ca.x + cb.x)
        let cy = 0.5 * Double(ca.y + cb.y)
        guard cx.isFinite, cy.isFinite else { return nil }
        return (theta, CGPoint(x: cx, y: cy))
    }

    /// 闭式最小二乘（Kabsch / Procrustes）精修有限转动 (θ, c)
    static func refineFiniteRotation(startPoints: [CGPoint], endPoints: [CGPoint], indices: [Int]) -> (theta: Double, center: CGPoint)? {
        guard indices.count >= 2 else { return nil }
        let n = Double(indices.count)
        var m0x = 0.0, m0y = 0.0, m1x = 0.0, m1y = 0.0
        for i in indices {
            m0x += Double(startPoints[i].x); m0y += Double(startPoints[i].y)
            m1x += Double(endPoints[i].x); m1y += Double(endPoints[i].y)
        }
        m0x /= n; m0y /= n; m1x /= n; m1y /= n

        var sumDot = 0.0, sumCross = 0.0
        for i in indices {
            let x0 = Double(startPoints[i].x) - m0x
            let y0 = Double(startPoints[i].y) - m0y
            let x1 = Double(endPoints[i].x) - m1x
            let y1 = Double(endPoints[i].y) - m1y
            sumDot += x0 * x1 + y0 * y1
            sumCross += x0 * y1 - y0 * x1
        }
        let theta = atan2(sumCross, sumDot)
        guard abs(theta) > 0.02, theta.isFinite else { return nil }

        let ct = cos(theta), st = sin(theta)
        let denom = 2.0 * (1.0 - ct)
        guard denom > 1e-6 else { return nil }
        let rx = m1x - (ct * m0x - st * m0y)
        let ry = m1y - (st * m0x + ct * m0y)
        let m = 1.0 - ct
        let cx = (m * rx - st * ry) / denom
        let cy = (st * rx + m * ry) / denom
        guard cx.isFinite, cy.isFinite else { return nil }
        return (theta, CGPoint(x: cx, y: cy))
    }

    /// 凸包（Andrew 单调链，用于判断转轴是否错误落在内点区域内部）
    static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count >= 3 else { return points }
        let sorted = points.sorted {
            $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x
        }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
            Double(a.x - o.x) * Double(b.y - o.y) - Double(a.y - o.y) * Double(b.x - o.x)
        }
        var lower: [CGPoint] = []
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }
        var upper: [CGPoint] = []
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }
        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    /// 点是否位于凸包内部（严格在所有边同一侧）
    static func isPointInsideConvexHull(_ p: CGPoint, hull: [CGPoint]) -> Bool {
        guard hull.count >= 3 else { return false }
        for i in 0..<hull.count {
            let a = hull[i]
            let b = hull[(i + 1) % hull.count]
            let c = Double(b.x - a.x) * Double(p.y - a.y) - Double(b.y - a.y) * Double(p.x - a.x)
            if c < -1e-6 { return false }
        }
        return true
    }

    /// 检查固定转轴是否有效：不能落在内点凸包内部且距离最近内点 < 杆长 10%（§2.5.2）
    static func validatePivotOutsideInliers(pivot: CGPoint, inlierPoints: [CGPoint]) -> Bool {
        guard inlierPoints.count >= 3 else { return true }
        let hull = convexHull(inlierPoints)
        guard isPointInsideConvexHull(pivot, hull: hull) else { return true }

        // 估算杆长（内点包围盒对角线）
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        var nearest = Double.infinity
        for p in inlierPoints {
            let x = Double(p.x), y = Double(p.y)
            if x < minX { minX = x }; if x > maxX { maxX = x }
            if y < minY { minY = y }; if y > maxY { maxY = y }
            let d = hypot(x - Double(pivot.x), y - Double(pivot.y))
            if d < nearest { nearest = d }
        }
        let rodLength = hypot(maxX - minX, maxY - minY)
        // 落在凸包内部且离最近内点 < 杆长 10% → 无效（转轴不可能在动的挂片/杆正中间）
        return nearest >= rodLength * 0.10
    }

    /// 角度差（规范化到 [-π, π]）
    private static func angleDiff(_ a: Double, _ b: Double) -> Double {
        var d = a - b
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        return d
    }

    /// 有限转动 RANSAC + 合并相同运动的杆 + 中间轨迹圆拟合 + 凸包转轴有效性检查（§2.1, §2.5.1, §2.5.2）
    static func segmentFiniteRotations(
        startPoints: [CGPoint],
        endPoints: [CGPoint],
        trajectories: [[CGPoint]]? = nil,
        shortSide: Double,
        maxBodies: Int = 5,
        seed: UInt64 = 42,
        minInliersCount: Int = 30,
        minInlierRatio: Double = 0.08,
        minDisplacementRatio: Double = 0.02,
        residualRatio: Double = 0.015
    ) -> [FiniteRotationMotion] {
        guard startPoints.count == endPoints.count, startPoints.count >= 6 else { return [] }

        let minDisp = max(2.0, shortSide * minDisplacementRatio)
        let resThresh = max(1.5, shortSide * residualRatio)

        var remaining: [Int] = []
        remaining.reserveCapacity(startPoints.count)
        for i in startPoints.indices {
            let d = hypot(Double(endPoints[i].x - startPoints[i].x), Double(endPoints[i].y - startPoints[i].y))
            if d >= minDisp {
                remaining.append(i)
            }
        }
        let totalMoving = remaining.count
        let effectiveMinInliers = max(minInliersCount, Int((Double(totalMoving) * minInlierRatio).rounded(.up)))
        guard totalMoving >= effectiveMinInliers else { return [] }

        var rng = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        func nextIndex(_ count: Int) -> Int {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Int((rng >> 33) % UInt64(count))
        }

        struct RawBody {
            var theta: Double
            var center: CGPoint
            var inliers: [Int]
        }

        var rawBodies: [RawBody] = []
        // 内部先允许多找 2 根，后面再按相同运动合并（防止大挂片被拆碎）
        let searchLimit = max(maxBodies, 6)
        let rawMinInliers = max(12, effectiveMinInliers / 2)

        for _ in 0..<searchLimit {
            guard remaining.count >= rawMinInliers else { break }

            var bestInliers: [Int] = []
            var bestModel: (theta: Double, center: CGPoint)? = nil
            let trials = min(600, max(220, remaining.count * 2))

            for _ in 0..<trials {
                let a = remaining[nextIndex(remaining.count)]
                let b = remaining[nextIndex(remaining.count)]
                if a == b { continue }
                guard let hyp = solveFiniteRotation(p0a: startPoints[a], p1a: endPoints[a],
                                                    p0b: startPoints[b], p1b: endPoints[b]) else {
                    continue
                }
                var inliers: [Int] = []
                inliers.reserveCapacity(remaining.count)
                for idx in remaining {
                    if finiteRotationResidual(start: startPoints[idx], end: endPoints[idx],
                                              theta: hyp.theta, center: hyp.center) < resThresh {
                        inliers.append(idx)
                    }
                }
                if inliers.count > bestInliers.count {
                    bestInliers = inliers
                    bestModel = hyp
                }
            }

            guard bestInliers.count >= rawMinInliers, let initModel = bestModel else { break }

            let refined = refineFiniteRotation(startPoints: startPoints, endPoints: endPoints, indices: bestInliers) ?? initModel
            var finalInliers: [Int] = []
            for idx in remaining {
                if finiteRotationResidual(start: startPoints[idx], end: endPoints[idx],
                                          theta: refined.theta, center: refined.center) < resThresh {
                    finalInliers.append(idx)
                }
            }
            guard finalInliers.count >= rawMinInliers else { break }

            let finalModel = refineFiniteRotation(startPoints: startPoints, endPoints: endPoints, indices: finalInliers) ?? refined
            rawBodies.append(RawBody(theta: finalModel.theta, center: finalModel.center, inliers: finalInliers))

            let used = Set(finalInliers)
            remaining.removeAll { used.contains($0) }
        }

        // §2.5.1 合并运动相同的杆：θ 差 < 3° 且转动中心距离 < 短边 5%
        let mergeAngleRad = 3.0 * .pi / 180.0
        let mergeCenterDist = shortSide * 0.05
        var merged: [RawBody] = []
        for body in rawBodies {
            if let idx = merged.firstIndex(where: {
                abs(angleDiff($0.theta, body.theta)) < mergeAngleRad &&
                hypot(Double($0.center.x - body.center.x), Double($0.center.y - body.center.y)) < mergeCenterDist
            }) {
                let combined = Array(Set(merged[idx].inliers).union(body.inliers)).sorted()
                if let ref = refineFiniteRotation(startPoints: startPoints, endPoints: endPoints, indices: combined) {
                    merged[idx] = RawBody(theta: ref.theta, center: ref.center, inliers: combined)
                } else {
                    merged[idx].inliers = combined
                }
            } else {
                merged.append(body)
            }
        }

        // 只保留内点 ≥ minInliersCount 且内点占比 ≥ minInlierRatio 的杆（§2.3）
        merged = merged.filter {
            $0.inliers.count >= minInliersCount &&
            Double($0.inliers.count) / Double(max(1, totalMoving)) >= minInlierRatio
        }

        // 计算每根杆的质心、平均残差、中间轨迹圆拟合稳定度、转轴凸包有效性、把握（封顶 95%）
        var results: [FiniteRotationMotion] = []
        for b in merged {
            var s0x = 0.0, s0y = 0.0, s1x = 0.0, s1y = 0.0, sumRes = 0.0
            let inlierStartPts = b.inliers.map { startPoints[$0] }
            for idx in b.inliers {
                s0x += Double(startPoints[idx].x); s0y += Double(startPoints[idx].y)
                s1x += Double(endPoints[idx].x); s1y += Double(endPoints[idx].y)
                sumRes += finiteRotationResidual(start: startPoints[idx], end: endPoints[idx],
                                                 theta: b.theta, center: b.center)
            }
            let cnt = Double(b.inliers.count)
            let cent0 = CGPoint(x: s0x / cnt, y: s0y / cnt)
            let cent1 = CGPoint(x: s1x / cnt, y: s1y / cnt)
            let meanRes = sumRes / cnt

            // 若有中间轨迹，复用 PivotFinder.fitCircle 估计每条轨迹的圆心与离散度（§2.1）
            var finalCenter = b.center
            var spreadRatio = meanRes / max(shortSide, 1.0)
            if let trajs = trajectories, trajs.count == startPoints.count {
                let step = max(1, b.inliers.count / 24)
                var circleCenters: [CGPoint] = []
                for k in stride(from: 0, to: b.inliers.count, by: step) {
                    let path = trajs[b.inliers[k]]
                    if path.count >= 5, let fit = PivotFinder.fitCircle(path), fit.isArc {
                        // 过滤极端飞点（距有限转动圆心超过 30% 短边的忽略）
                        let d = hypot(Double(fit.cgCenter.x - b.center.x), Double(fit.cgCenter.y - b.center.y))
                        if d < shortSide * 0.35 {
                            circleCenters.append(fit.cgCenter)
                        }
                    }
                }
                if circleCenters.count >= 4 {
                    let medX = ResistancePhysicsEngine.median(circleCenters.map { Double($0.x) }) ?? Double(b.center.x)
                    let medY = ResistancePhysicsEngine.median(circleCenters.map { Double($0.y) }) ?? Double(b.center.y)
                    let mx = circleCenters.reduce(0.0) { $0 + Double($1.x) } / Double(circleCenters.count)
                    let my = circleCenters.reduce(0.0) { $0 + Double($1.y) } / Double(circleCenters.count)
                    let variance = circleCenters.reduce(0.0) { acc, c in
                        let dx = Double(c.x) - mx, dy = Double(c.y) - my
                        return acc + dx * dx + dy * dy
                    } / Double(circleCenters.count)
                    spreadRatio = sqrt(variance) / max(shortSide, 1.0)
                    finalCenter = CGPoint(x: medX, y: medY)
                }
            }

            // §2.5.2 转轴不能落在内点凸包内部且贴近内点
            let pivotValid = validatePivotOutsideInliers(pivot: finalCenter, inlierPoints: inlierStartPts)
            let isFixed = pivotValid && (spreadRatio < 0.03)

            // §2.5.2 把握公式：封顶 95%，乘以「内点数 / 50（封顶 1）」，样本少就低；转轴无效时封顶 38%
            let inlierRatio = Double(b.inliers.count) / Double(max(1, totalMoving))
            let ratioScore = min(1.0, inlierRatio * 2.4)
            let residualQuality = max(0.0, 1.0 - meanRes / max(resThresh, 1e-3))
            let stability = isFixed ? max(0.2, 1.0 - spreadRatio / 0.06) : max(0.45, residualQuality)
            let sampleFactor = min(1.0, Double(b.inliers.count) / 50.0)
            var conf = Int((ratioScore * stability * sampleFactor * 95.0).rounded())
            conf = min(95, max(0, conf))
            if !pivotValid {
                conf = min(conf, 38)
            }

            results.append(FiniteRotationMotion(
                theta: b.theta,
                center: finalCenter,
                inlierIndices: b.inliers,
                centroidStart: cent0,
                centroidEnd: cent1,
                meanResidual: meanRes,
                pivotSpreadRatio: spreadRatio,
                isFixedPivot: isFixed,
                isPivotValid: pivotValid,
                confidence: conf
            ))
        }

        return results.sorted { $0.inlierIndices.count > $1.inlierIndices.count }
    }

    // MARK: - 3. 背景晃动去旋转+缩放+平移（2 轮迭代，§2.2）

    /// 2D 相似变换（旋转 + 缩放 + 平移）最小二乘拟合：p1 ≈ a*p0.x - b*p0.y + tx, b*p0.x + a*p0.y + ty
    private static func fitSimilarity2D(from p0: [CGPoint], to p1: [CGPoint], indices: [Int]) -> (a: Double, b: Double, tx: Double, ty: Double)? {
        guard indices.count >= 2 else { return nil }
        let n = Double(indices.count)
        var m0x = 0.0, m0y = 0.0, m1x = 0.0, m1y = 0.0
        for i in indices {
            m0x += Double(p0[i].x); m0y += Double(p0[i].y)
            m1x += Double(p1[i].x); m1y += Double(p1[i].y)
        }
        m0x /= n; m0y /= n; m1x /= n; m1y /= n

        var den = 0.0, numA = 0.0, numB = 0.0
        for i in indices {
            let x0 = Double(p0[i].x) - m0x
            let y0 = Double(p0[i].y) - m0y
            let x1 = Double(p1[i].x) - m1x
            let y1 = Double(p1[i].y) - m1y
            den += x0 * x0 + y0 * y0
            numA += x0 * x1 + y0 * y1
            numB += x0 * y1 - y0 * x1
        }
        guard den > 1e-6 else { return nil }
        let a = numA / den
        let b = numB / den
        let tx = m1x - (a * m0x - b * m0y)
        let ty = m1y - (b * m0x + a * m0y)
        guard a.isFinite, b.isFinite, tx.isFinite, ty.isFinite else { return nil }
        let scale2 = a * a + b * b
        guard scale2 > 0.25, scale2 < 4.0 else { return nil }
        return (a, b, tx, ty)
    }

    private static func invertSimilarity(_ t: (a: Double, b: Double, tx: Double, ty: Double), point p: CGPoint) -> CGPoint {
        let det = t.a * t.a + t.b * t.b
        guard det > 1e-9 else { return p }
        let dx = Double(p.x) - t.tx
        let dy = Double(p.y) - t.ty
        let x = (t.a * dx + t.b * dy) / det
        let y = (-t.b * dx + t.a * dy) / det
        return CGPoint(x: x, y: y)
    }

    /// 迭代 2 次估计并扣掉全局手晃（平移 + 旋转 + 缩放），第一轮用边缘 20% 区域，第二轮用静点（§2.2）
    static func compensateCameraMotion(
        startPoints: [CGPoint],
        endPoints: [CGPoint],
        imageSize: CGSize,
        borderFraction: Double = 0.20,
        seed: UInt64 = 77
    ) -> (alignedEndPoints: [CGPoint], medianBgResidual: Double, isShaky: Bool) {
        guard startPoints.count == endPoints.count, startPoints.count >= 8 else {
            return (endPoints, 0, false)
        }
        let w = Double(imageSize.width), h = Double(imageSize.height)
        let shortSide = min(w, h)
        let bx = w * borderFraction, by = h * borderFraction

        var candidateIndices = startPoints.indices.filter { i in
            let x = Double(startPoints[i].x), y = Double(startPoints[i].y)
            return x <= bx || x >= w - bx || y <= by || y >= h - by
        }
        if candidateIndices.count < 6 {
            candidateIndices = Array(startPoints.indices)
        }

        var rng = seed == 0 ? 0x517CC1B727220A95 : seed
        func nextIndex(_ count: Int) -> Int {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Int((rng >> 33) % UInt64(count))
        }

        let inlierThresh = max(2.0, shortSide * 0.015)
        var currentTransform: (a: Double, b: Double, tx: Double, ty: Double) = (1, 0, 0, 0)

        for pass in 0..<2 {
            guard candidateIndices.count >= 4 else { break }
            var bestInliers: [Int] = []
            var bestT = currentTransform
            let trials = min(220, max(80, candidateIndices.count))

            for _ in 0..<trials {
                let ia = candidateIndices[nextIndex(candidateIndices.count)]
                let ib = candidateIndices[nextIndex(candidateIndices.count)]
                if ia == ib { continue }
                guard let hyp = fitSimilarity2D(from: startPoints, to: endPoints, indices: [ia, ib]) else { continue }
                var inliers: [Int] = []
                for idx in candidateIndices {
                    let back = invertSimilarity(hyp, point: endPoints[idx])
                    if hypot(Double(back.x - startPoints[idx].x), Double(back.y - startPoints[idx].y)) < inlierThresh {
                        inliers.append(idx)
                    }
                }
                if inliers.count > bestInliers.count {
                    bestInliers = inliers
                    bestT = hyp
                }
            }

            if bestInliers.count >= 4, let refined = fitSimilarity2D(from: startPoints, to: endPoints, indices: bestInliers) {
                currentTransform = refined
            } else if !bestInliers.isEmpty {
                currentTransform = bestT
            }

            if pass == 0 {
                // 第二轮用全局判为「不动」的点再精修一次
                let staticThresh = max(2.5, shortSide * 0.02)
                let staticPts = startPoints.indices.filter { idx in
                    let back = invertSimilarity(currentTransform, point: endPoints[idx])
                    return hypot(Double(back.x - startPoints[idx].x), Double(back.y - startPoints[idx].y)) < staticThresh
                }
                if staticPts.count >= 8 {
                    candidateIndices = staticPts
                }
            }
        }

        let aligned = endPoints.map { invertSimilarity(currentTransform, point: $0) }
        let bgResiduals = candidateIndices.map { i in
            hypot(Double(aligned[i].x - startPoints[i].x), Double(aligned[i].y - startPoints[i].y))
        }
        let medianBg = ResistancePhysicsEngine.median(bgResiduals) ?? 0
        let isShaky = medianBg > shortSide * 0.01
        return (aligned, medianBg, isShaky)
    }

    // MARK: - 4. 录屏检测、静态黑边裁剪与文字/界面遮罩（§2.5.3）

    /// 自动找出「真正的视频区域」：裁掉整段视频里行/列像素几乎不变的黑边与录屏界面栏
    static func detectActiveContentRect(
        framesLuma: [[UInt8]],
        width: Int,
        height: Int,
        rowColDiffThreshold: Double = 2.5
    ) -> (rect: CGRect, isScreenRecording: Bool) {
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        guard framesLuma.count >= 2, width >= 8, height >= 8 else {
            return (full, false)
        }
        let pairCount = framesLuma.count - 1
        var rowDiff = [Double](repeating: 0, count: height)
        var colDiff = [Double](repeating: 0, count: width)

        for f in 0..<pairCount {
            let a = framesLuma[f]
            let b = framesLuma[f + 1]
            guard a.count == width * height, b.count == width * height else { continue }
            for y in 0..<height {
                let rowOff = y * width
                var rs = 0.0
                for x in 0..<width {
                    let d = abs(Double(b[rowOff + x]) - Double(a[rowOff + x]))
                    rs += d
                    colDiff[x] += d
                }
                rowDiff[y] += rs / Double(width)
            }
        }
        for y in 0..<height { rowDiff[y] /= Double(pairCount) }
        for x in 0..<width { colDiff[x] /= Double(pairCount * height) }

        var top = 0
        while top < height - 1 && rowDiff[top] < rowColDiffThreshold { top += 1 }
        var bottom = height - 1
        while bottom > top && rowDiff[bottom] < rowColDiffThreshold { bottom -= 1 }
        var left = 0
        while left < width - 1 && colDiff[left] < rowColDiffThreshold { left += 1 }
        var right = width - 1
        while right > left && colDiff[right] < rowColDiffThreshold { right -= 1 }

        let cropW = right - left + 1
        let cropH = bottom - top + 1
        guard cropW >= width / 4, cropH >= height / 4 else {
            return (full, false)
        }

        let trimmedVert = Double(top + (height - 1 - bottom)) / Double(height)
        let trimmedHoriz = Double(left + (width - 1 - right)) / Double(width)
        let isScreenRec = trimmedVert >= 0.15 || trimmedHoriz >= 0.15
        return (CGRect(x: left, y: top, width: cropW, height: cropH), isScreenRec)
    }

    /// 找出画面里始终不动且边缘锐利的块（录屏文字标题、头像、爱心等），返回 Bool 遮罩（true = 屏蔽）
    static func detectStaticOverlayMask(
        framesLuma: [[UInt8]],
        width: Int,
        height: Int,
        temporalThreshold: Double = 2.0,
        edgeThreshold: Double = 28.0
    ) -> [Bool] {
        let total = width * height
        guard framesLuma.count >= 2, total > 0 else { return [Bool](repeating: false, count: total) }
        var mask = [Bool](repeating: false, count: total)
        let first = framesLuma[0]
        guard first.count == total else { return mask }

        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let idx = row + x
                var maxDiff = 0.0
                let base = Double(first[idx])
                for f in 1..<framesLuma.count where framesLuma[f].count == total {
                    let d = abs(Double(framesLuma[f][idx]) - base)
                    if d > maxDiff { maxDiff = d }
                }
                guard maxDiff < temporalThreshold else { continue }
                // 局部空间梯度（四邻域最大对比度，可捕捉 1px 细字笔画与图标边缘）
                let gx = max(abs(Double(first[idx + 1]) - base), abs(Double(first[idx - 1]) - base))
                let gy = max(abs(Double(first[idx + width]) - base), abs(Double(first[idx - width]) - base))
                if hypot(gx, gy) >= edgeThreshold {
                    // 轻微膨胀 3×3
                    for dy in -1...1 {
                        for dx in -1...1 {
                            mask[(y + dy) * width + (x + dx)] = true
                        }
                    }
                }
            }
        }
        return mask
    }

    // MARK: - 5. 种子约束、最终角色分配、接头计算与输出一致性（§2.3, §2.4, §2.5）

    /// 两根有限转动杆之间的接头：内点区域相邻处，同时满足两边有限转动模型的点中位数（双向验证）
    static func findFiniteJoint(
        between a: FiniteRotationMotion,
        and b: FiniteRotationMotion,
        startPoints: [CGPoint],
        endPoints: [CGPoint],
        shortSide: Double
    ) -> CGPoint? {
        let resThresh = max(2.5, shortSide * 0.025)
        let neighborRadius = shortSide * 0.16

        let aPts = a.inlierIndices.map { startPoints[$0] }
        let bPts = b.inlierIndices.map { startPoints[$0] }
        let candidateIndices = Array(Set(a.inlierIndices).union(b.inlierIndices))

        var xs: [Double] = []
        var ys: [Double] = []
        for idx in candidateIndices {
            let p0 = startPoints[idx]
            let p1 = endPoints[idx]
            // 正向（开始→结束）与反向（结束→开始）双验证
            let raF = finiteRotationResidual(start: p0, end: p1, theta: a.theta, center: a.center)
            let rbF = finiteRotationResidual(start: p0, end: p1, theta: b.theta, center: b.center)
            let raB = finiteRotationResidual(start: p1, end: p0, theta: -a.theta, center: a.center)
            let rbB = finiteRotationResidual(start: p1, end: p0, theta: -b.theta, center: b.center)
            guard max(raF, raB) < resThresh, max(rbF, rbB) < resThresh else { continue }

            // 要求靠近两根杆的内点区域
            let nearA = aPts.contains { hypot(Double($0.x - p0.x), Double($0.y - p0.y)) < neighborRadius }
            let nearB = bPts.contains { hypot(Double($0.x - p0.x), Double($0.y - p0.y)) < neighborRadius }
            if nearA && nearB {
                xs.append(Double(p0.x))
                ys.append(Double(p0.y))
            }
        }
        guard !xs.isEmpty,
              let mx = ResistancePhysicsEngine.median(xs),
              let my = ResistancePhysicsEngine.median(ys) else { return nil }
        return CGPoint(x: mx, y: my)
    }

    /// 完整纯函数组装：种子约束选杆（最多 3 根：手柄杆、挂片杆、1 根连杆）+ 把握 < 40% 过滤 + 统一数据源输出
    static func analyzeFiniteMotions(
        startPoints: [CGPoint],
        endPoints: [CGPoint],
        trajectories: [[CGPoint]]? = nil,
        imageSize: CGSize,
        plateSeedPixel: CGPoint? = nil,
        wristStartPixel: CGPoint? = nil,
        wristEndPixel: CGPoint? = nil,
        seed: UInt64 = 42,
        minInliersCount: Int = 30,
        minInlierRatio: Double = 0.08
    ) -> FiniteLinkageAnalysis {
        let imgW = max(1.0, Double(imageSize.width))
        let imgH = max(1.0, Double(imageSize.height))
        let shortSide = min(imgW, imgH)

        let toVision: (CGPoint) -> CGPoint = { p in
            CGPoint(x: min(1.0, max(0.0, Double(p.x) / imgW)),
                    y: min(1.0, max(0.0, Double(p.y) / imgH)))
        }

        // 若有手腕位置，剔除手腕周围 3% 内的点（防止手臂像素被当成杆，§2.3）
        var filteredStart = startPoints
        var filteredEnd = endPoints
        var filteredTrajs = trajectories
        var origIndices = Array(startPoints.indices)
        if let ws = wristStartPixel {
            let exclR = shortSide * 0.03
            let keep = startPoints.indices.filter { i in
                hypot(Double(startPoints[i].x - ws.x), Double(startPoints[i].y - ws.y)) >= exclR
            }
            if keep.count >= minInliersCount {
                filteredStart = keep.map { startPoints[$0] }
                filteredEnd = keep.map { endPoints[$0] }
                if let tr = trajectories { filteredTrajs = keep.map { tr[$0] } }
                origIndices = keep
            }
        }

        let rawMotions = segmentFiniteRotations(
            startPoints: filteredStart,
            endPoints: filteredEnd,
            trajectories: filteredTrajs,
            shortSide: shortSide,
            maxBodies: 5,
            seed: seed,
            minInliersCount: minInliersCount,
            minInlierRatio: minInlierRatio
        )

        // 把握 < 40% 的杆不画（§2.4）
        let credible = rawMotions.filter { $0.confidence >= 40 }
        guard !credible.isEmpty else {
            return FiniteLinkageAnalysis(
                kind: .unrecognized,
                links: [],
                joints: [],
                plateCenterVision: plateSeedPixel.map(toVision),
                plateEndVision: nil,
                handlePivotVision: nil,
                platePivotVision: nil,
                handleJointVision: nil,
                plateJointVision: nil,
                chosenAlgorithm: .dyDs,
                unrecognizedMessage: defaultUnrecognizedMessage,
                linkInlierIndices: []
            )
        }

        var remainingIndices = Array(credible.indices)
        var chosenEntries: [(role: LinkageRole, body: FiniteRotationMotion)] = []

        // 1. 先找挂片杆（§2.3）：包含挂片种子的那组；没有就挑离画面中心最远、位移竖直分量最大的那组
        var plateIdx: Int? = nil
        if let pSeed = plateSeedPixel {
            // 优先：种子点在该杆内点凸包内，或离该杆最近内点 < 短边 8%
            plateIdx = remainingIndices.min { a, b in
                let ptsA = credible[a].inlierIndices.map { filteredStart[$0] }
                let ptsB = credible[b].inlierIndices.map { filteredStart[$0] }
                let dA = ptsA.map { hypot(Double($0.x - pSeed.x), Double($0.y - pSeed.y)) }.min() ?? .infinity
                let dB = ptsB.map { hypot(Double($0.x - pSeed.x), Double($0.y - pSeed.y)) }.min() ?? .infinity
                let inA = isPointInsideConvexHull(pSeed, hull: convexHull(ptsA))
                let inB = isPointInsideConvexHull(pSeed, hull: convexHull(ptsB))
                if inA != inB { return inA }
                return dA < dB
            }
        }
        if plateIdx == nil {
            let frameCenter = CGPoint(x: imgW * 0.5, y: imgH * 0.5)
            plateIdx = remainingIndices.max { a, b in
                let ba = credible[a], bb = credible[b]
                let distA = hypot(Double(ba.centroidStart.x - frameCenter.x), Double(ba.centroidStart.y - frameCenter.y)) / shortSide
                let distB = hypot(Double(bb.centroidStart.x - frameCenter.x), Double(bb.centroidStart.y - frameCenter.y)) / shortSide
                let dyA = abs(Double(ba.centroidEnd.y - ba.centroidStart.y)) / shortSide
                let dyB = abs(Double(bb.centroidEnd.y - bb.centroidStart.y)) / shortSide
                let fixedBonusA = ba.isFixedPivot ? 0.35 : 0.0
                let fixedBonusB = bb.isFixedPivot ? 0.35 : 0.0
                return (distA + 2.0 * dyA + fixedBonusA) < (distB + 2.0 * dyB + fixedBonusB)
            }
        }
        if let pIdx = plateIdx {
            chosenEntries.append((.plateArm, credible[pIdx]))
            remainingIndices.removeAll { $0 == pIdx }
        }

        // 2. 再找手柄杆（§2.3）：离手腕轨迹最近、位移方向和手腕位移最一致的那组
        if !remainingIndices.isEmpty {
            let handleIdx: Int?
            if let ws = wristStartPixel {
                let wDisp: CGVector? = wristEndPixel.map { CGVector(dx: $0.x - ws.x, dy: $0.y - ws.y) }
                handleIdx = remainingIndices.min { a, b in
                    func score(_ idx: Int) -> Double {
                        let m = credible[idx]
                        let d = hypot(Double(m.centroidStart.x - ws.x), Double(m.centroidStart.y - ws.y)) / shortSide
                        var alignPenalty = 0.0
                        if let wd = wDisp {
                            let wLen = hypot(Double(wd.dx), Double(wd.dy))
                            let mDx = Double(m.centroidEnd.x - m.centroidStart.x)
                            let mDy = Double(m.centroidEnd.y - m.centroidStart.y)
                            let mLen = hypot(mDx, mDy)
                            if wLen > 1 && mLen > 1 {
                                let cosSim = (Double(wd.dx) * mDx + Double(wd.dy) * mDy) / (wLen * mLen)
                                alignPenalty = (1.0 - cosSim) * 0.6
                            }
                        }
                        return d + alignPenalty
                    }
                    return score(a) < score(b)
                }
            } else {
                handleIdx = remainingIndices.first { credible[$0].isFixedPivot } ?? remainingIndices.first
            }
            if let hIdx = handleIdx {
                chosenEntries.append((.handleArm, credible[hIdx]))
                remainingIndices.removeAll { $0 == hIdx }
            }
        }

        // 3. 剩余动点里最多再保留 1 根连杆（§2.5.1 最多保留 3 根：手柄杆、挂片杆、1 根连杆）
        if let cIdx = remainingIndices.max(by: { credible[$0].confidence < credible[$1].confidence }) {
            chosenEntries.append((.coupler, credible[cIdx]))
        }

        // 排序稳定：手柄杆 -> 挂片杆 -> 连杆
        let roleOrder: [LinkageRole: Int] = [.handleArm: 0, .plateArm: 1, .coupler: 2, .other: 3]
        chosenEntries.sort { (roleOrder[$0.role] ?? 9) < (roleOrder[$1.role] ?? 9) }

        // 统一从 chosenEntries 构建 links 和 joints，彻底杜绝下标错位（§2.4, Test 5）
        var links: [DetectedLink] = []
        var linkInlierIndices: [[Int]] = []
        for (idx, entry) in chosenEntries.enumerated() {
            let m = entry.body
            let origIdxs = m.inlierIndices.map { origIndices[$0] }
            linkInlierIndices.append(origIdxs)

            let step = max(1, m.inlierIndices.count / 60)
            let samplePts = stride(from: 0, to: m.inlierIndices.count, by: step).map {
                toVision(filteredStart[m.inlierIndices[$0]])
            }
            let flowStep = max(1, m.inlierIndices.count / 28)
            let flowVecs = stride(from: 0, to: m.inlierIndices.count, by: flowStep).map { k -> FlowVectorVision in
                let ii = m.inlierIndices[k]
                return FlowVectorVision(start: toVision(filteredStart[ii]), end: toVision(filteredEnd[ii]))
            }

            links.append(DetectedLink(
                id: idx,
                role: entry.role,
                isFixedPivot: m.isFixedPivot,
                pivotVision: toVision(m.center),
                pivotSpreadRatio: m.pivotSpreadRatio,
                confidence: m.confidence,
                samplePointsVision: samplePts,
                flowVectorsVision: flowVecs,
                startLineEndVision: toVision(m.centroidStart),
                endLineEndVision: toVision(m.centroidEnd),
                thetaRad: m.theta
            ))
        }

        var joints: [DetectedJoint] = []
        var jid = 0
        for a in 0..<chosenEntries.count {
            for b in (a + 1)..<chosenEntries.count {
                if let jp = findFiniteJoint(between: chosenEntries[a].body, and: chosenEntries[b].body,
                                            startPoints: filteredStart, endPoints: filteredEnd, shortSide: shortSide) {
                    joints.append(DetectedJoint(id: jid, linkA: a, linkB: b, pointVision: toVision(jp)))
                    jid += 1
                }
            }
        }

        let fixedCount = links.filter(\.isFixedPivot).count
        let couplerCount = links.filter { $0.role == .coupler || !$0.isFixedPivot }.count
        let kind: DetectedLinkageKind
        if links.count == 1 && fixedCount == 1 {
            kind = .singlePivot
        } else if fixedCount >= 2 && links.count >= 2 && couplerCount >= 1 {
            kind = .fourBar
        } else if fixedCount == 1 && links.count == 1 {
            kind = .singlePivot
        } else {
            kind = .complex
        }

        let chosenAlgorithm: AILinkageResult.ChosenAlgorithm
        switch kind {
        case .singlePivot:
            chosenAlgorithm = .lever
        case .fourBar:
            if links.count >= 3 && links.prefix(3).allSatisfy({ $0.confidence >= 50 }) {
                chosenAlgorithm = .fourBar
            } else {
                chosenAlgorithm = .dyDs
            }
        case .complex, .unrecognized:
            chosenAlgorithm = .dyDs
        }

        let handleLink = links.first(where: { $0.role == .handleArm })
        let plateLink = links.first(where: { $0.role == .plateArm }) ?? links.first

        // 计算挂片在结束帧里的精确位置（与对比图一致，§2.5.5）
        let plateStartVis = plateSeedPixel.map(toVision)
        var plateEndVis: CGPoint? = nil
        if let psPix = plateSeedPixel,
           let plateEntry = chosenEntries.first(where: { $0.role == .plateArm }) ?? chosenEntries.first {
            let rotated = rotatePoint(psPix, around: plateEntry.body.center, by: plateEntry.body.theta)
            plateEndVis = toVision(rotated)
        }

        return FiniteLinkageAnalysis(
            kind: kind,
            links: links,
            joints: joints,
            plateCenterVision: plateStartVis,
            plateEndVision: plateEndVis,
            handlePivotVision: handleLink?.pivotVision,
            platePivotVision: plateLink?.pivotVision,
            handleJointVision: joints.first?.pointVision,
            plateJointVision: joints.count > 1 ? joints[1].pointVision : joints.first?.pointVision,
            chosenAlgorithm: chosenAlgorithm,
            unrecognizedMessage: nil,
            linkInlierIndices: linkInlierIndices
        )
    }

    // MARK: - 6. 完整视频流水线（Vision / CoreImage / AVFoundation，全在手机本地跑）

    static func detect(
        url: URL,
        plateSeedVision: CGPoint? = nil,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> AILinkageResult {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw LinkageDetectionError.cannotReadVideo
        }
        let duration = min(try await asset.load(.duration).seconds, 8.0)
        guard duration > 0.5 else { throw LinkageDetectionError.cannotReadVideo }

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 640, height: 640)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)

        // 1. 先抽 12~16 帧找发力段顶点（手离开始位置最远的那帧）+ 录屏裁边检测
        let probeCount = min(18, max(8, Int((duration * 4.0).rounded())))
        var probeFrames: [(time: Double, image: CGImage)] = []
        for i in 0..<probeCount {
            try Task.checkCancellation()
            let sec = duration * Double(i) / Double(max(1, probeCount - 1))
            if let cg = try? await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600)).image {
                probeFrames.append((sec, cg))
            }
            progress(0.18 * Double(i + 1) / Double(probeCount))
        }
        guard probeFrames.count >= 4 else { throw LinkageDetectionError.cannotReadVideo }

        let origW = probeFrames[0].image.width
        let origH = probeFrames[0].image.height

        // 2. 录屏检测 + 自动裁掉黑边/静止界面栏 + 生成文字/头像静态遮罩（§2.5.3）
        let probeLuma = probeFrames.compactMap { extractGrayscale($0.image, width: origW, height: origH) }
        let (activeRect, isScreenRec) = detectActiveContentRect(framesLuma: probeLuma, width: origW, height: origH)
        var warnings: [String] = []
        if isScreenRec {
            warnings.append(screenRecordingWarningMessage)
        }

        let croppedProbes: [(time: Double, image: CGImage)] = probeFrames.compactMap { item in
            guard let c = item.image.cropping(to: activeRect) else { return item }
            return (item.time, c)
        }
        let startImg = croppedProbes[0].image
        let imgW = Double(startImg.width)
        let imgH = Double(startImg.height)
        let shortSide = min(imgW, imgH)

        // 将外部传入的 plateSeedVision（原图坐标）映射到裁剪后的坐标系
        let mapOrigVisionToCroppedPixel: (CGPoint) -> CGPoint = { vp in
            let ox = Double(vp.x) * Double(origW)
            let oyTopDown = (1.0 - Double(vp.y)) * Double(origH)
            let cx = min(imgW - 1, max(0, ox - Double(activeRect.minX)))
            let cyTopDown = min(imgH - 1, max(0, oyTopDown - Double(activeRect.minY)))
            return CGPoint(x: cx, y: imgH - 1.0 - cyTopDown) // Vision y-up 像素坐标
        }
        let mappedPlateSeedPixel = plateSeedVision.map(mapOrigVisionToCroppedPixel)

        // 在裁剪图上计算静止锐利文字/头像遮罩（§2.5.3）
        let croppedLuma = croppedProbes.compactMap { extractGrayscale($0.image, width: startImg.width, height: startImg.height) }
        let staticMask = detectStaticOverlayMask(framesLuma: croppedLuma, width: startImg.width, height: startImg.height)

        // 3. 找手腕轨迹与发力段结束帧（手离开始位置最远的那帧，§2.1）
        var wristStartPix: CGPoint? = nil
        var wristEndPix: CGPoint? = nil
        var bestEndIdx = croppedProbes.count / 2
        var bestWristDist = -1.0
        for (idx, frame) in croppedProbes.enumerated() {
            let poseReq = VNDetectHumanBodyPoseRequest()
            try? VNImageRequestHandler(cgImage: frame.image, options: [:]).perform([poseReq])
            if let wVis = poseReq.results.flatMap({ VideoAnchorTracker.bestWrist($0) }) {
                let wp = CGPoint(x: wVis.x * imgW, y: wVis.y * imgH)
                if wristStartPix == nil {
                    wristStartPix = wp
                } else if let ws = wristStartPix {
                    let d = hypot(Double(wp.x - ws.x), Double(wp.y - ws.y))
                    if d > bestWristDist {
                        bestWristDist = d
                        bestEndIdx = idx
                        wristEndPix = wp
                    }
                }
            }
        }
        // 若没检测到人体姿态，用像素差分能量最大的帧作为结束帧
        if bestWristDist < shortSide * 0.03, croppedLuma.count == croppedProbes.count {
            let base = croppedLuma[0]
            var bestEnergy = -1.0
            for idx in 1..<croppedLuma.count {
                var e = 0.0
                for p in stride(from: 0, to: base.count, by: 16) {
                    if !staticMask[p] {
                        e += abs(Double(croppedLuma[idx][p]) - Double(base[p]))
                    }
                }
                if e > bestEnergy {
                    bestEnergy = e
                    bestEndIdx = idx
                }
            }
        }
        bestEndIdx = max(1, bestEndIdx)
        let endTime = croppedProbes[bestEndIdx].time
        progress(0.30)

        // 4. 开始→结束之间取 7 帧，用 VNHomographicImageRegistrationRequest 对齐到开始帧（§2.1, §2.2）
        let stepCount = 7
        var seqImages: [CGImage] = [startImg]
        for k in 1..<stepCount {
            try Task.checkCancellation()
            let sec = endTime * Double(k) / Double(stepCount - 1)
            if let raw = try? await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600)).image {
                let cropped = raw.cropping(to: activeRect) ?? raw
                let aligned = homographyAlign(cropped, to: startImg) ?? cropped
                seqImages.append(aligned)
            }
            progress(0.30 + 0.20 * Double(k) / Double(stepCount))
        }
        guard seqImages.count >= 2 else { throw LinkageDetectionError.cannotReadVideo }
        let endImg = seqImages.last!

        // 5. 分段累积光流：扣掉人与静态文字遮罩，串起每个采样点的整条轨迹（§2.1）
        let personMaskStart = detectPersonMask(in: startImg)
        let strideStep = max(6, Int((shortSide / 46.0).rounded()))
        var tracks: [[CGPoint]] = []
        let wInt = startImg.width, hInt = startImg.height

        for y in stride(from: strideStep, to: hInt - strideStep, by: strideStep) {
            for x in stride(from: strideStep, to: wInt - strideStep, by: strideStep) {
                let maskIdx = y * wInt + x
                if maskIdx < staticMask.count && staticMask[maskIdx] { continue }
                if isMaskedPerson(personMaskStart, x: x, y: y, imgW: wInt, imgH: hInt) { continue }
                // Vision y-up 像素坐标
                tracks.append([CGPoint(x: Double(x), y: Double(hInt - 1 - y))])
            }
        }

        var activeTrackFlags = [Bool](repeating: true, count: tracks.count)
        let segPairs = seqImages.count - 1
        for s in 0..<segPairs {
            try Task.checkCancellation()
            let prev = seqImages[s]
            let curr = seqImages[s + 1]
            let currPersonMask = detectPersonMask(in: curr)

            let flowReq = VNGenerateOpticalFlowRequest(targetedCGImage: curr, options: [:])
            flowReq.computationAccuracy = .medium
            flowReq.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
            try? VNImageRequestHandler(cgImage: prev, options: [:]).perform([flowReq])
            guard let flowBuf = flowReq.results?.first?.pixelBuffer else { continue }

            CVPixelBufferLockBaseAddress(flowBuf, .readOnly)
            let fw = CVPixelBufferGetWidth(flowBuf)
            let fh = CVPixelBufferGetHeight(flowBuf)
            let rowBytes = CVPixelBufferGetBytesPerRow(flowBuf)
            let base = CVPixelBufferGetBaseAddress(flowBuf)

            if let base = base {
                for ti in tracks.indices where activeTrackFlags[ti] {
                    guard let lastPt = tracks[ti].last else { continue }
                    let px = Int(round(Double(lastPt.x) * Double(fw) / max(1.0, imgW)))
                    let pyTopDown = Int(round((imgH - 1.0 - Double(lastPt.y)) * Double(fh) / max(1.0, imgH)))
                    if px < 1 || px >= fw - 1 || pyTopDown < 1 || pyTopDown >= fh - 1 {
                        activeTrackFlags[ti] = false
                        continue
                    }
                    let rowPtr = base.advanced(by: pyTopDown * rowBytes).assumingMemoryBound(to: Float.self)
                    let dx = Double(rowPtr[px * 2]) * (imgW / max(1.0, Double(fw)))
                    let dy = -Double(rowPtr[px * 2 + 1]) * (imgH / max(1.0, Double(fh))) // 转为 y-up
                    guard dx.isFinite, dy.isFinite else {
                        activeTrackFlags[ti] = false
                        continue
                    }
                    let nx = Double(lastPt.x) + dx
                    let ny = Double(lastPt.y) + dy
                    let nImgX = Int(round(nx))
                    let nImgYTop = Int(round(imgH - 1.0 - ny))
                    if nImgX < 1 || nImgX >= wInt - 1 || nImgYTop < 1 || nImgYTop >= hInt - 1 {
                        activeTrackFlags[ti] = false
                        continue
                    }
                    let nMaskIdx = nImgYTop * wInt + nImgX
                    if (nMaskIdx < staticMask.count && staticMask[nMaskIdx]) ||
                        isMaskedPerson(currPersonMask, x: nImgX, y: nImgYTop, imgW: wInt, imgH: hInt) {
                        activeTrackFlags[ti] = false
                        continue
                    }
                    tracks[ti].append(CGPoint(x: nx, y: ny))
                }
            }
            CVPixelBufferUnlockBaseAddress(flowBuf, .readOnly)
            progress(0.50 + 0.35 * Double(s + 1) / Double(max(1, segPairs)))
        }

        let validTracks = tracks.enumerated().compactMap { i, tr -> [CGPoint]? in
            activeTrackFlags[i] && tr.count == seqImages.count ? tr : nil
        }

        let startPts = validTracks.map { $0.first! }
        let rawEndPts = validTracks.map { $0.last! }

        // 6. 2 轮迭代全局去晃（旋转 + 缩放 + 平移，§2.2）
        let (alignedEndPts, _, isShaky) = compensateCameraMotion(
            startPoints: startPts,
            endPoints: rawEndPts,
            imageSize: CGSize(width: imgW, height: imgH)
        )
        if isShaky {
            warnings.append(shakyWarningMessage)
        }

        // 7. 有限转动 RANSAC + 种子约束 + 角色分配（§2.1, §2.3, §2.4, §2.5）
        var analysis = analyzeFiniteMotions(
            startPoints: startPts,
            endPoints: alignedEndPts,
            trajectories: validTracks,
            imageSize: CGSize(width: imgW, height: imgH),
            plateSeedPixel: mappedPlateSeedPixel,
            wristStartPixel: wristStartPix,
            wristEndPixel: wristEndPix
        )

        // 8. 挂片圆形检测：只在挂片杆内点区域 ±10% 或用户种子附近找，且要求暗色大块、避开静态遮罩（§2.5.4）
        var finalPlateStart = analysis.plateCenterVision
        var finalPlateEnd = analysis.plateEndVision
        if finalPlateStart == nil, let plateLinkIdx = analysis.links.firstIndex(where: { $0.role == .plateArm }) ?? analysis.links.indices.first {
            let inlierPts = analysis.linkInlierIndices[plateLinkIdx].map { startPts[$0] }
            if let detectedVis = detectCircularPlate(
                in: startImg,
                luma: croppedLuma.first,
                staticMask: staticMask,
                inlierPointsPixel: inlierPts,
                nearPixel: mappedPlateSeedPixel,
                shortSide: shortSide
            ) {
                finalPlateStart = detectedVis
                let plateLink = analysis.links[plateLinkIdx]
                let psPix = CGPoint(x: Double(detectedVis.x) * imgW, y: Double(detectedVis.y) * imgH)
                let pvPix = CGPoint(x: Double(plateLink.pivotVision.x) * imgW, y: Double(plateLink.pivotVision.y) * imgH)
                let pePix = rotatePoint(psPix, around: pvPix, by: plateLink.thetaRad)
                finalPlateEnd = CGPoint(
                    x: min(1.0, max(0.0, Double(pePix.x) / imgW)),
                    y: min(1.0, max(0.0, Double(pePix.y) / imgH))
                )
            }
        }
        analysis.plateCenterVision = finalPlateStart
        analysis.plateEndVision = finalPlateEnd

        progress(1.0)
        return AILinkageResult(
            kind: analysis.kind,
            links: analysis.links,
            joints: analysis.joints,
            plateCenterVision: analysis.plateCenterVision,
            plateEndVision: analysis.plateEndVision,
            handlePivotVision: analysis.handlePivotVision,
            platePivotVision: analysis.platePivotVision,
            handleJointVision: analysis.handleJointVision,
            plateJointVision: analysis.plateJointVision,
            startImage: startImg,
            endImage: endImg,
            endTime: endTime,
            chosenAlgorithm: analysis.chosenAlgorithm,
            warningMessages: warnings,
            unrecognizedMessage: analysis.unrecognizedMessage
        )
    }

    // MARK: - 图像辅助（单应变换对齐、灰度提取、人体掩码、受约束圆形挂片检测）

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private static func homographyAlign(_ moving: CGImage, to reference: CGImage) -> CGImage? {
        let req = VNHomographicImageRegistrationRequest(targetedCGImage: reference, options: [:])
        try? VNImageRequestHandler(cgImage: moving, options: [:]).perform([req])
        guard let obs = req.results?.first as? VNImageHomographicAlignmentObservation else { return nil }
        let m = obs.warpTransform
        // 检查矩阵是否合理（防止极端退化扭曲整张图）
        let det = m.columns.0.x * m.columns.1.y - m.columns.0.y * m.columns.1.x
        guard det.isFinite, abs(det) > 0.5, abs(det) < 2.0 else { return nil }

        let ciImg = CIImage(cgImage: moving)
        let w = CGFloat(reference.width)
        let h = CGFloat(reference.height)
        func warp(_ p: CGPoint) -> CIVector {
            let x = Float(p.x), y = Float(p.y)
            let wx = m.columns.0.x * x + m.columns.1.x * y + m.columns.2.x
            let wy = m.columns.0.y * x + m.columns.1.y * y + m.columns.2.y
            let wz = m.columns.0.z * x + m.columns.1.z * y + m.columns.2.z
            guard abs(wz) > 1e-5 else { return CIVector(x: p.x, y: p.y) }
            return CIVector(x: CGFloat(wx / wz), y: CGFloat(wy / wz))
        }
        guard let filter = CIFilter(name: "CIPerspectiveTransform") else { return nil }
        filter.setValue(ciImg, forKey: kCIInputImageKey)
        filter.setValue(warp(CGPoint(x: 0, y: h)), forKey: "inputTopLeft")
        filter.setValue(warp(CGPoint(x: w, y: h)), forKey: "inputTopRight")
        filter.setValue(warp(CGPoint(x: w, y: 0)), forKey: "inputBottomRight")
        filter.setValue(warp(CGPoint(x: 0, y: 0)), forKey: "inputBottomLeft")
        guard let out = filter.outputImage else { return nil }
        return ciContext.createCGImage(out, from: CGRect(x: 0, y: 0, width: w, height: h))
    }

    private static func extractGrayscale(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var buf = [UInt8](repeating: 0, count: width * height)
        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(data: &buf, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buf
    }

    private static func detectPersonMask(in image: CGImage) -> CVPixelBuffer? {
        let segReq = VNGeneratePersonSegmentationRequest()
        segReq.qualityLevel = .balanced
        segReq.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([segReq])
        return segReq.results?.first?.pixelBuffer
    }

    private static func isMaskedPerson(_ mask: CVPixelBuffer?, x: Int, y: Int, imgW: Int, imgH: Int) -> Bool {
        guard let mask else { return false }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return false }
        let mw = CVPixelBufferGetWidth(mask)
        let mh = CVPixelBufferGetHeight(mask)
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        guard mw > 0, mh > 0 else { return false }
        let mx = min(mw - 1, max(0, x * mw / max(1, imgW)))
        let my = min(mh - 1, max(0, y * mh / max(1, imgH)))
        let val = base.advanced(by: my * rowBytes + mx).assumingMemoryBound(to: UInt8.self).pointee
        return val > 128
    }

    /// 圆形挂片检测：只在「挂片杆内点区域 ±10%」或「用户种子」附近找，要求圆内为暗色大块且不在静态遮罩区（§2.5.4）
    private static func detectCircularPlate(
        in image: CGImage,
        luma: [UInt8]?,
        staticMask: [Bool],
        inlierPointsPixel: [CGPoint],
        nearPixel: CGPoint?,
        shortSide: Double
    ) -> CGPoint? {
        let req = VNDetectContoursRequest()
        req.contrastAdjustment = 1.6
        req.maximumImageDimension = 512
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        guard let obs = req.results?.first else { return nil }

        let imgW = Double(image.width)
        let imgH = Double(image.height)
        let minRadius = 0.06 * shortSide

        // 构建允许搜索的包围盒（挂片杆内点 ±10% 或种子 ±15%）
        var allowedBox: CGRect? = nil
        if !inlierPointsPixel.isEmpty {
            let xs = inlierPointsPixel.map { Double($0.x) }
            let ys = inlierPointsPixel.map { Double($0.y) }
            let padX = imgW * 0.10
            let padY = imgH * 0.10
            let minX = max(0, (xs.min() ?? 0) - padX)
            let maxX = min(imgW, (xs.max() ?? imgW) + padX)
            let minY = max(0, (ys.min() ?? 0) - padY)
            let maxY = min(imgH, (ys.max() ?? imgH) + padY)
            allowedBox = CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
        }

        // 计算画面平均亮度（用于过滤亮色文字/背景，要求挂片圆内偏暗）
        let frameMeanLuma: Double = {
            guard let luma, !luma.isEmpty else { return 128.0 }
            var sum = 0.0
            for i in stride(from: 0, to: luma.count, by: 4) { sum += Double(luma[i]) }
            return sum / Double(max(1, luma.count / 4))
        }()

        var best: (center: CGPoint, score: Double)? = nil
        let wInt = image.width, hInt = image.height

        for idx in 0..<obs.contourCount {
            guard let c = try? obs.contour(at: idx), c.pointCount >= 12 else { continue }
            let box = c.normalizedPath.boundingBox
            let bw = Double(box.width) * imgW
            let bh = Double(box.height) * imgH
            let r = 0.25 * (bw + bh)
            guard r >= minRadius, bw > 1, bh > 1 else { continue }
            let aspect = min(bw, bh) / max(bw, bh)
            guard aspect >= 0.72 else { continue }

            let centerVision = CGPoint(x: box.midX, y: box.midY)
            let cxPix = Double(centerVision.x) * imgW
            let cyPix = Double(centerVision.y) * imgH

            // 必须在挂片杆内点 ±10% 或种子 ±15% 范围内
            let inAllowedRegion: Bool = {
                var ok = false
                if let ab = allowedBox, ab.contains(CGPoint(x: cxPix, y: cyPix)) { ok = true }
                if let near = nearPixel, hypot(cxPix - Double(near.x), cyPix - Double(near.y)) <= shortSide * 0.15 { ok = true }
                return allowedBox == nil && nearPixel == nil ? true : ok
            }()
            guard inAllowedRegion else { continue }

            // 检查是否落在静态文字/头像遮罩区 & 是否为暗色大块
            let cyTopDown = hInt - 1 - Int(round(cyPix))
            let cxInt = Int(round(cxPix))
            if cxInt >= 0 && cxInt < wInt && cyTopDown >= 0 && cyTopDown < hInt {
                let mIdx = cyTopDown * wInt + cxInt
                if mIdx < staticMask.count && staticMask[mIdx] { continue }
            }

            if let luma, luma.count == wInt * hInt {
                let sampleR = max(2, Int((r * 0.5).rounded()))
                var sumL = 0.0, cntL = 0, maskedCnt = 0
                for dy in stride(from: -sampleR, through: sampleR, by: max(1, sampleR / 3)) {
                    for dx in stride(from: -sampleR, through: sampleR, by: max(1, sampleR / 3)) {
                        let sx = cxInt + dx
                        let sy = cyTopDown + dy
                        if sx >= 0 && sx < wInt && sy >= 0 && sy < hInt {
                            let si = sy * wInt + sx
                            if si < staticMask.count && staticMask[si] { maskedCnt += 1 }
                            sumL += Double(luma[si])
                            cntL += 1
                        }
                    }
                }
                if cntL > 0 {
                    if Double(maskedCnt) / Double(cntL) > 0.25 { continue } // 遮罩区排除
                    if (sumL / Double(cntL)) >= frameMeanLuma { continue }  // 必须暗于画面均值
                }
            }

            var score = aspect * r
            if let near = nearPixel {
                let d = hypot(cxPix - Double(near.x), cyPix - Double(near.y))
                score /= (1.0 + d / max(shortSide, 1))
            }
            if best == nil || score > best!.score {
                best = (centerVision, score)
            }
        }
        return best?.center
    }
}
