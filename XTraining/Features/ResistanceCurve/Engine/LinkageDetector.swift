import Foundation
import AVFoundation
import CoreGraphics
import CoreImage
import Vision

/// 识别出的刚体杆角色
enum LinkageRole: String, Codable, Hashable {
    case handleArm  // 手柄杆（离手腕最近）
    case plateArm   // 挂片杆（离手腕最远的固定转轴杆）
    case coupler    // 连杆（转轴离散度大，两头都在动）
    case other      // 其他杆

    var title: String {
        switch self {
        case .handleArm: return "手柄杆"
        case .plateArm: return "挂片杆"
        case .coupler: return "连杆"
        case .other: return "其他杆"
        }
    }
}

/// AI 连杆识别得出的器械结构类型
enum DetectedLinkageKind: String, Codable, Hashable {
    case singlePivot
    case fourBar
    case complex

    var title: String {
        switch self {
        case .singlePivot: return "单转轴"
        case .fourBar: return "四连杆"
        case .complex: return "复杂连杆（六连杆等）"
        }
    }
}

/// 单帧对中 RANSAC 分割出的一根刚体运动
struct RigidMotion: Equatable {
    var omega: Double          // 角速度（rad/帧）
    var center: CGPoint        // 瞬时转动中心 c（像素坐标）
    var inlierIndices: [Int]   // 属于这根杆的运动点下标
    var centroid: CGPoint      // 内点空间质心（像素坐标）
    var meanResidual: Double   // 内点平均残差（像素）
}

/// 跨帧合并后的一根杆
struct DetectedLink: Identifiable, Equatable {
    var id: Int
    var role: LinkageRole
    var isFixedPivot: Bool
    var pivotVision: CGPoint
    var pivotSpreadRatio: Double
    var confidence: Int                   // 0...100
    var samplePointsVision: [CGPoint]
    var startLineEndVision: CGPoint?
    var endLineEndVision: CGPoint?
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
    var handlePivotVision: CGPoint?
    var platePivotVision: CGPoint?
    var handleJointVision: CGPoint?
    var plateJointVision: CGPoint?
    var startImage: CGImage?
    var endImage: CGImage?
    var endTime: Double
    var chosenAlgorithm: ChosenAlgorithm

    static func == (lhs: AILinkageResult, rhs: AILinkageResult) -> Bool {
        lhs.kind == rhs.kind &&
        lhs.links == rhs.links &&
        lhs.joints == rhs.joints &&
        lhs.plateCenterVision == rhs.plateCenterVision &&
        lhs.handlePivotVision == rhs.handlePivotVision &&
        lhs.platePivotVision == rhs.platePivotVision &&
        lhs.handleJointVision == rhs.handleJointVision &&
        lhs.plateJointVision == rhs.plateJointVision &&
        lhs.endTime == rhs.endTime &&
        lhs.chosenAlgorithm == rhs.chosenAlgorithm
    }
}

enum LinkageDetectionError: Error, LocalizedError, Equatable {
    case cameraTooShaky
    case tooFewMovingPoints
    case cannotReadVideo

    var errorDescription: String? {
        switch self {
        case .cameraTooShaky: return "手机晃得太厉害，放稳再录"
        case .tooFewMovingPoints: return "没看出器械哪里在动，换个正侧面再录一次"
        case .cannotReadVideo: return "视频读不出来，换一段试试"
        }
    }
}

/// 纯函数 + Vision 流水线：从视频光流场中用 RANSAC 分割刚体杆、找转轴、接头与挂片
enum LinkageDetector {

    // MARK: - 1. 刚体 2D 旋转求解（纯函数）

    /// 2 点解 2D 刚体旋转 v(p) = (-ω(py - cy), ω(px - cx))
    static func solveRigid2D(p1: CGPoint, v1: CGVector, p2: CGPoint, v2: CGVector) -> (omega: Double, center: CGPoint)? {
        let dpx = Double(p2.x - p1.x)
        let dpy = Double(p2.y - p1.y)
        let denom = dpx * dpx + dpy * dpy
        guard denom > 4.0 else { return nil } // 两点至少相距 2 像素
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

    /// 线性最小二乘精修 (ω, c)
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

    /// 点 p 的速度与刚体模型 (ω, c) 之间的残差（像素）
    static func residual(point p: CGPoint, velocity v: CGVector, omega: Double, center c: CGPoint) -> Double {
        let vxHat = -omega * Double(p.y - c.y)
        let vyHat = omega * Double(p.x - c.x)
        return hypot(Double(v.dx) - vxHat, Double(v.dy) - vyHat)
    }

    /// 扣掉背景整体平移（消除手机晃动）
    static func subtractTranslation(_ velocities: [CGVector], shift: CGVector) -> [CGVector] {
        velocities.map { CGVector(dx: $0.dx - shift.dx, dy: $0.dy - shift.dy) }
    }

    /// 核心纯函数：用固定种子 RANSAC 把 2D 运动场分割成最多 maxBodies 根刚体杆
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

            // 精修模型并重新收集内点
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

    // MARK: - 2. 多帧合并、转轴稳定性与类型判断（纯函数）

    /// 将多组帧对的刚体运动按空间位置合并，计算转轴中位数与离散度，判断单转轴 / 四连杆 / 复杂连杆及采用算法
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
            // 把握 = 内点占比因子 × 转轴稳定度（连杆本身转轴会动，按内点与出现率给稳定度）
            let presence = min(1.0, Double(cl.centers.count) / Double(max(1, frameBodies.count)))
            let stability = isFixed ? max(0.0, 1.0 - spreadRatio / 0.06) : max(0.5, presence)
            let conf = min(100, max(0, Int((min(1.0, avgInlier * 2.5) * stability * 100).rounded())))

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

        // 分配角色：离手腕最近的固定转轴杆 = 手柄杆，最远的固定转轴杆 = 挂片杆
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

        // 算法选择（§3.10）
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
        case .complex:
            chosen = .dyDs
        }

        return MultiFrameLinkageSummary(kind: kind, bodies: tracked, chosenAlgorithm: chosen)
    }

    /// 找两根杆之间的接头（同时满足两根杆运动模型的点中心）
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

    // MARK: - 3. 完整视频流水线（Vision / CoreImage / AVFoundation，全在手机本地跑）

    static func detect(url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> AILinkageResult {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw LinkageDetectionError.cannotReadVideo
        }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let duration = min(try await asset.load(.duration).seconds, 8.0)
        guard duration > 0.5 else { throw LinkageDetectionError.cannotReadVideo }

        let upright = VideoOrientation.uprightSize(natural: natural, transform: transform)
        let scale = min(1.0, 640.0 / max(upright.width, upright.height, 1))
        let targetW = max(64, Int((upright.width * scale).rounded()))
        let targetH = max(64, Int((upright.height * scale).rounded()))
        let shortSide = Double(min(targetW, targetH))

        // 1. 按 10 fps 取帧（长边 ≤ 640）
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 640, height: 640)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)

        let step = 0.1 // 10 fps
        var sampleTimes: [Double] = []
        var t = 0.0
        while t <= duration && sampleTimes.count < 36 {
            sampleTimes.append(t)
            t += step
        }

        var images: [(time: Double, image: CGImage)] = []
        for (i, sec) in sampleTimes.enumerated() {
            try Task.checkCancellation()
            if let cg = try? await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600)).image {
                images.append((sec, cg))
            }
            progress(0.25 * Double(i + 1) / Double(max(1, sampleTimes.count)))
        }
        guard images.count >= 4 else { throw LinkageDetectionError.cannotReadVideo }

        let startImg = images[0].image
        let imgW = Double(startImg.width)
        let imgH = Double(startImg.height)

        // 手腕位置（开始帧姿态）
        var wristPixel: CGPoint? = nil
        do {
            let poseReq = VNDetectHumanBodyPoseRequest()
            try? VNImageRequestHandler(cgImage: startImg, options: [:]).perform([poseReq])
            if let wVision = poseReq.results.flatMap({ VideoAnchorTracker.bestWrist($0) }) {
                wristPixel = CGPoint(x: wVision.x * imgW, y: wVision.y * imgH)
            }
        }

        // 2-5. 相邻帧：背景对齐 -> 人体分割扣人 -> 光流 -> RANSAC 刚体分割
        var allFrameBodies: [[RigidMotion]] = []
        var allMovingCounts: [Int] = []
        var bestFrameMotion = 0.0
        var endFrameIdx = images.count / 2
        var firstPairPoints: [CGPoint] = []
        var firstPairVels: [CGVector] = []
        var firstPairBodies: [RigidMotion] = []

        let pairCount = images.count - 1
        for i in 0..<pairCount {
            try Task.checkCancellation()
            let prev = images[i].image
            let curr = images[i + 1].image

            // 2. 扣掉手机晃动（背景平移对齐）
            var bgShift = CGVector.zero
            let regReq = VNTranslationalImageRegistrationRequest(targetedCGImage: curr, options: [:])
            try? VNImageRequestHandler(cgImage: prev, options: [:]).perform([regReq])
            if let obs = regReq.results?.first as? VNImageTranslationAlignmentObservation {
                let tx = Double(obs.alignmentTransform.tx)
                let ty = Double(obs.alignmentTransform.ty)
                if hypot(tx, ty) > 0.08 * shortSide {
                    throw LinkageDetectionError.cameraTooShaky
                }
                bgShift = CGVector(dx: tx, dy: ty)
            }

            // 3. 人体分割掩码（扣掉人身上的像素）
            let segReq = VNGeneratePersonSegmentationRequest()
            segReq.qualityLevel = .balanced
            segReq.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try? VNImageRequestHandler(cgImage: prev, options: [:]).perform([segReq])
            let personMask = segReq.results?.first?.pixelBuffer

            // 4. 光流
            let flowReq = VNGenerateOpticalFlowRequest(targetedCGImage: curr, options: [:])
            flowReq.computationAccuracy = .medium
            flowReq.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
            try? VNImageRequestHandler(cgImage: prev, options: [:]).perform([flowReq])

            if let flowBuf = flowReq.results?.first?.pixelBuffer {
                let (pts, rawVels) = sampleOpticalFlow(flowBuffer: flowBuf, personMask: personMask, stride: 8)
                let vels = subtractTranslation(rawVels, shift: bgShift)
                let movingCount = vels.filter { hypot(Double($0.dx), Double($0.dy)) >= 0.5 }.count
                allMovingCounts.append(movingCount)

                let totalFlow = vels.reduce(0.0) { $0 + hypot(Double($1.dx), Double($1.dy)) }
                if totalFlow > bestFrameMotion {
                    bestFrameMotion = totalFlow
                    endFrameIdx = min(images.count - 1, i + 1)
                }

                let bodies = segmentRigidMotions(points: pts, velocities: vels, maxBodies: 4, seed: 42 &+ UInt64(i))
                if !bodies.isEmpty {
                    allFrameBodies.append(bodies)
                    if firstPairBodies.isEmpty {
                        firstPairPoints = pts
                        firstPairVels = vels
                        firstPairBodies = bodies
                    }
                }
            }
            progress(0.25 + 0.65 * Double(i + 1) / Double(max(1, pairCount)))
        }

        guard !allFrameBodies.isEmpty else {
            throw LinkageDetectionError.tooFewMovingPoints
        }

        // 合并多帧并分类
        let summary = classifyMultiFrame(allFrameBodies, shortSide: shortSide, totalMovingPerFrame: allMovingCounts, wristPoint: wristPixel)

        let toVision: (CGPoint) -> CGPoint = { p in
            CGPoint(x: min(1, max(0, Double(p.x) / max(imgW, 1))),
                    y: min(1, max(0, Double(p.y) / max(imgH, 1))))
        }

        // 6. 找接头
        var joints: [DetectedJoint] = []
        if firstPairBodies.count >= 2 {
            var jid = 0
            for a in 0..<firstPairBodies.count {
                for b in (a + 1)..<firstPairBodies.count {
                    if let jp = findJoint(between: firstPairBodies[a], and: firstPairBodies[b],
                                          points: firstPairPoints, velocities: firstPairVels) {
                        joints.append(DetectedJoint(id: jid, linkA: a, linkB: b, pointVision: toVision(jp)))
                        jid += 1
                    }
                }
            }
        }

        // 7. 在挂片杆附近找圆形大块（半径 > 画面短边 6%）
        let plateBody = summary.bodies.first(where: { $0.role == .plateArm }) ?? summary.bodies.first
        let plateCenterVision = detectCircularPlate(in: startImg, nearPixel: plateBody?.centroid, shortSide: shortSide)

        // 构建界面展示用的 DetectedLink 列表
        let links: [DetectedLink] = summary.bodies.enumerated().map { idx, b in
            let samplePts: [CGPoint] = {
                guard idx < firstPairBodies.count else { return [toVision(b.centroid)] }
                let idxs = firstPairBodies[idx].inlierIndices
                let step = max(1, idxs.count / 60)
                return stride(from: 0, to: idxs.count, by: step).map { toVision(firstPairPoints[idxs[$0]]) }
            }()
            return DetectedLink(
                id: b.id,
                role: b.role,
                isFixedPivot: b.isFixedPivot,
                pivotVision: toVision(b.pivotCenter),
                pivotSpreadRatio: b.pivotSpreadRatio,
                confidence: b.confidence,
                samplePointsVision: samplePts,
                startLineEndVision: toVision(b.centroid),
                endLineEndVision: nil
            )
        }

        let handleLink = links.first(where: { $0.role == .handleArm })
        let plateLink = links.first(where: { $0.role == .plateArm }) ?? links.first

        progress(1.0)
        return AILinkageResult(
            kind: summary.kind,
            links: links,
            joints: joints,
            plateCenterVision: plateCenterVision,
            handlePivotVision: handleLink?.pivotVision,
            platePivotVision: plateLink?.pivotVision,
            handleJointVision: joints.first?.pointVision,
            plateJointVision: joints.count > 1 ? joints[1].pointVision : joints.first?.pointVision,
            startImage: startImg,
            endImage: images[endFrameIdx].image,
            endTime: images[endFrameIdx].time,
            chosenAlgorithm: summary.chosenAlgorithm
        )
    }

    // MARK: - 光流采样 & 圆形挂片轮廓检测

    private static func sampleOpticalFlow(flowBuffer: CVPixelBuffer, personMask: CVPixelBuffer?, stride step: Int) -> ([CGPoint], [CGVector]) {
        CVPixelBufferLockBaseAddress(flowBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(flowBuffer, .readOnly) }
        if let mask = personMask { CVPixelBufferLockBaseAddress(mask, .readOnly) }
        defer { if let mask = personMask { CVPixelBufferUnlockBaseAddress(mask, .readOnly) } }

        let w = CVPixelBufferGetWidth(flowBuffer)
        let h = CVPixelBufferGetHeight(flowBuffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(flowBuffer)
        guard let base = CVPixelBufferGetBaseAddress(flowBuffer) else { return ([], []) }

        let maskW = personMask.map { CVPixelBufferGetWidth($0) } ?? 0
        let maskH = personMask.map { CVPixelBufferGetHeight($0) } ?? 0
        let maskRowBytes = personMask.map { CVPixelBufferGetBytesPerRow($0) } ?? 0
        let maskBase = personMask.flatMap { CVPixelBufferGetBaseAddress($0) }

        var pts: [CGPoint] = []
        var vels: [CGVector] = []
        for y in stride(from: step, to: h - step, by: step) {
            let rowPtr = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float.self)
            for x in stride(from: step, to: w - step, by: step) {
                if let mBase = maskBase, maskW > 0, maskH > 0 {
                    let mx = min(maskW - 1, x * maskW / max(1, w))
                    let my = min(maskH - 1, y * maskH / max(1, h))
                    let val = mBase.advanced(by: my * maskRowBytes + mx).assumingMemoryBound(to: UInt8.self).pointee
                    if val > 128 { continue } // 人体像素跳过
                }
                let vx = Double(rowPtr[x * 2])
                let vy = Double(rowPtr[x * 2 + 1])
                if vx.isFinite && vy.isFinite {
                    // Vision 坐标 y 朝上，CVPixelBuffer y 朝下 -> 翻转 y 与 vy 统一到 y 朝上
                    pts.append(CGPoint(x: Double(x), y: Double(h - 1 - y)))
                    vels.append(CGVector(dx: vx, dy: -vy))
                }
            }
        }
        return (pts, vels)
    }

    private static func detectCircularPlate(in image: CGImage, nearPixel: CGPoint?, shortSide: Double) -> CGPoint? {
        let req = VNDetectContoursRequest()
        req.contrastAdjustment = 1.6
        req.maximumImageDimension = 512
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        guard let obs = req.results?.first else { return nil }

        let imgW = Double(image.width)
        let imgH = Double(image.height)
        let minRadius = 0.06 * shortSide
        var best: (center: CGPoint, score: Double)? = nil

        for idx in 0..<obs.contourCount {
            guard let c = try? obs.contour(at: idx), c.pointCount >= 12 else { continue }
            let box = c.normalizedPath.boundingBox
            let bw = Double(box.width) * imgW
            let bh = Double(box.height) * imgH
            let r = 0.25 * (bw + bh)
            guard r >= minRadius, bw > 1, bh > 1 else { continue }
            let aspect = min(bw, bh) / max(bw, bh)
            guard aspect >= 0.72 else { continue } // 近似圆

            let centerVision = CGPoint(x: box.midX, y: box.midY)
            var score = aspect * r
            if let near = nearPixel {
                let d = hypot(Double(centerVision.x) * imgW - Double(near.x),
                              Double(centerVision.y) * imgH - Double(near.y))
                score /= (1.0 + d / max(shortSide, 1))
            }
            if best == nil || score > best!.score {
                best = (centerVision, score)
            }
        }
        return best?.center
    }
}
