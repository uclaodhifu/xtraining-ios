import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import Vision

// MARK: - 坐标转换

/// 三套坐标统一在这里换算：
/// - 界面坐标：UIKit/SwiftUI，原点左上，单位 pt，图片按 aspectFit 放在 viewSize 里（可能有留边）
/// - Vision 坐标：0...1，原点左下，相对“摆正后的画面”
/// - 引擎坐标：原点左下、y 朝上，x/y 用同一个比例（都除以画面长边），保证角度不变形；再按手机倾斜做重力校正
struct VideoCoordinateConverter: Equatable {
    /// 摆正后的画面尺寸（像素）
    var uprightSize: CGSize
    /// 录制时手机逆时针歪了多少（弧度，CoreMotion 给出；相册视频为 0）。引擎坐标会转回来，让重力竖直向下
    var gravityRoll: Double = 0

    /// aspectFit 后图片在 view 里实际占的区域
    func imageRect(in viewSize: CGSize) -> CGRect {
        guard uprightSize.width > 0, uprightSize.height > 0 else { return CGRect(origin: .zero, size: viewSize) }
        let s = min(viewSize.width / uprightSize.width, viewSize.height / uprightSize.height)
        let w = uprightSize.width * s, h = uprightSize.height * s
        return CGRect(x: (viewSize.width - w) / 2, y: (viewSize.height - h) / 2, width: w, height: h)
    }

    /// 界面上的点 → Vision 坐标；点在留边里返回 nil
    func viewToVision(_ p: CGPoint, viewSize: CGSize) -> CGPoint? {
        let r = imageRect(in: viewSize)
        guard r.width > 0, r.height > 0, r.contains(p) else { return nil }
        return CGPoint(x: (p.x - r.minX) / r.width, y: 1 - (p.y - r.minY) / r.height)
    }

    /// Vision 坐标 → 界面上的点
    func visionToView(_ p: CGPoint, viewSize: CGSize) -> CGPoint {
        let r = imageRect(in: viewSize)
        return CGPoint(x: r.minX + p.x * r.width, y: r.minY + (1 - p.y) * r.height)
    }

    /// Vision 坐标 → 引擎坐标（等比例 + 重力校正）
    func visionToEngine(_ p: CGPoint) -> CGPoint {
        let side = max(uprightSize.width, uprightSize.height, 1)
        let sx = uprightSize.width / side, sy = uprightSize.height / side
        var x = Double(p.x * sx), y = Double(p.y * sy)
        if gravityRoll != 0 {
            let cx = Double(sx) / 2, cy = Double(sy) / 2
            let c = cos(gravityRoll), s = sin(gravityRoll)   // 手机逆时针歪了多少，画面就逆时针转回多少
            let dx = x - cx, dy = y - cy
            x = cx + dx * c - dy * s
            y = cy + dx * s + dy * c
        }
        return CGPoint(x: x, y: y)
    }

    /// 引擎坐标 → Vision 坐标（visionToEngine 的逆运算，用来把分析结果画回原图）
    func engineToVision(_ p: CGPoint) -> CGPoint {
        let side = max(uprightSize.width, uprightSize.height, 1)
        let sx = uprightSize.width / side, sy = uprightSize.height / side
        var x = Double(p.x), y = Double(p.y)
        if gravityRoll != 0 {
            let cx = Double(sx) / 2, cy = Double(sy) / 2
            let c = cos(-gravityRoll), s = sin(-gravityRoll)
            let dx = x - cx, dy = y - cy
            x = cx + dx * c - dy * s
            y = cy + dx * s + dy * c
        }
        return CGPoint(x: x / Double(max(sx, 1e-9)), y: y / Double(max(sy, 1e-9)))
    }

    /// 以 Vision 坐标的点为中心、边长 side（相对短边）的正方形追踪框
    func trackingBox(around p: CGPoint, side: CGFloat = 0.14) -> CGRect {
        let short = max(min(uprightSize.width, uprightSize.height), 1)
        let w = side * short / max(uprightSize.width, 1), h = side * short / max(uprightSize.height, 1)
        let x = min(max(p.x - w / 2, 0), 1 - w), y = min(max(p.y - h / 2, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

// MARK: - 视频方向

enum VideoOrientation {
    /// AVAssetTrack.preferredTransform → Vision 用的图像方向
    static func orientation(from t: CGAffineTransform) -> CGImagePropertyOrientation {
        let mirrored = (t.a * t.d - t.b * t.c) < 0
        let deg = Int((atan2(Double(t.b), Double(t.a)) * 180 / .pi).rounded())
        switch (deg + 360) % 360 {
        case 90: return mirrored ? .leftMirrored : .right
        case 180: return mirrored ? .upMirrored : .down
        case 270: return mirrored ? .rightMirrored : .left
        default: return mirrored ? .downMirrored : .up
        }
    }

    /// 摆正后的画面尺寸
    static func uprightSize(natural: CGSize, transform t: CGAffineTransform) -> CGSize {
        let r = CGRect(origin: .zero, size: natural).applying(t)
        return CGSize(width: abs(r.width), height: abs(r.height))
    }
}

// MARK: - 追踪

/// 追踪要用到的设置
struct TrackingSetup {
    var modality: EquipmentModality
    /// 第一帧上点的锚点（Vision 坐标）。挂片可以点 1~3 个
    var pivot: CGPoint?
    var weights: [CGPoint] = []
    var pulley: CGPoint?
    /// 绳索 / 自由重量：转动中心关节 + 重物关节（一般是手腕）
    var pivotJoint: BodyJoint = .elbow
    var weightJoint: BodyJoint = .wrist
    var gravityRoll: Double = 0
    var targetFPS: Double = 20
    var maxSeconds: Double = 12

    var needsPose: Bool { modality == .cablePulley || modality == .freeWeight }
}

/// 追踪结果
struct TrackingOutput {
    var frames: [TrackedFrame]
    var pivot: CGPoint?             // 引擎坐标
    var initialWeights: [CGPoint] = [] // 引擎坐标：第一帧点击的挂片位置
    var pulley: CGPoint?            // 引擎坐标
    var stability: Double           // 0...1，直接追到挂片（或姿态）的帧占比
    var wristFallbackRatio: Double = 0 // 0...1，挂片追丢后用手腕补的帧占比
    var validFrameRatio: Double = 1 // 0...1，挂片或手腕至少追到一个的帧占比
    var shoulderToWristRef: Double? = nil // 开始帧肩到手腕距离（引擎坐标）
    var converter: VideoCoordinateConverter
    var duration: Double

    func physicsInput(weightLoads: [Double] = [], muscle: MuscleProfileKind?) -> PhysicsInput {
        var input = PhysicsInput(modality: modalityHint, frames: frames, pivot: pivot,
                                 initialWeights: initialWeights, weightLoads: weightLoads,
                                 pulley: pulley, muscleProfile: muscle,
                                 trackingStability: stability,
                                 wristFallbackRatio: wristFallbackRatio,
                                 validFrameRatio: validFrameRatio)
        input.shoulderToWristRef = shoulderToWristRef
        return input
    }

    var modalityHint: EquipmentModality = .plateLoadedLever
}

enum VideoTrackingError: Error, LocalizedError {
    case noVideoTrack
    case cannotRead
    case tooShort

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return String(localized: "No video track found in this file.")
        case .cannotRead: return String(localized: "Unable to read this video. Try another clip.")
        case .tooShort: return String(localized: "Video is too short. Record at least one full rep.")
        }
    }
}

// MARK: - 挂片刚体圆投影 + 手腕补角度（纯函数，便于单元测试）

enum LeverAngleFuser {
    enum Source: Equatable {
        case plate
        case wrist
        case none
    }

    struct Result: Equatable {
        var point: CGPoint?
        var angleRad: Double?
        var wristAngleRad: Double?
        var source: Source
    }

    static func angle(from pivot: CGPoint, to point: CGPoint) -> Double {
        atan2(Double(point.y - pivot.y), Double(point.x - pivot.x))
    }

    /// 把角差折回 (-π, π]
    static func shortestDelta(from a: Double, to b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d <= -.pi { d += 2 * .pi }
        return d
    }

    /// 跨 ±180° 连续展开角度
    static func unwrap(_ raw: Double, near reference: Double) -> Double {
        reference + shortestDelta(from: reference, to: raw)
    }

    static func pointOnCircle(pivot: CGPoint, radius: Double, angleRad: Double) -> CGPoint {
        CGPoint(x: pivot.x + CGFloat(radius * cos(angleRad)),
                y: pivot.y + CGFloat(radius * sin(angleRad)))
    }

    /// 单帧融合：
    /// 1) 若挂片离圆心距离偏差 ≤ 25% R、相邻帧角度跳变 ≤ 25°，且与手腕相对起点的转角差 ≤ 12°，把挂片投影回半径 R 的圆上；
    /// 2) 否则视为追丢或卡住不动，若拿到手腕位置，用手腕绕转轴转过的角度补：θ挂片(t) = θ挂片(0) + (θ手腕(t) − θ手腕(0))；
    /// 3) 两者都没有返回 .none。
    static func fuse(
        plate: CGPoint?,
        wrist: CGPoint?,
        pivot: CGPoint,
        radius: Double,
        initialPlateAngle: Double,
        initialWristAngle: Double? = nil,
        previousAngle: Double? = nil,
        previousWristAngle: Double? = nil,
        maxRadialErrorRatio: Double = 0.25,
        maxJumpDeg: Double = 25,
        maxWristMismatchDeg: Double = 12
    ) -> Result {
        guard radius > 1e-6 else { return Result(point: nil, angleRad: nil, wristAngleRad: previousWristAngle, source: .none) }

        var unwrappedWrist: Double? = nil
        if let w = wrist, hypot(Double(w.x - pivot.x), Double(w.y - pivot.y)) > 1e-6 {
            let rawW = angle(from: pivot, to: w)
            if let prevW = previousWristAngle {
                unwrappedWrist = unwrap(rawW, near: prevW)
            } else if let w0 = initialWristAngle {
                unwrappedWrist = unwrap(rawW, near: w0)
            } else {
                unwrappedWrist = rawW
            }
        }

        if let p = plate {
            let d = hypot(Double(p.x - pivot.x), Double(p.y - pivot.y))
            let radialOK = abs(d - radius) <= maxRadialErrorRatio * radius
            if radialOK && d > 1e-6 {
                let rawA = angle(from: pivot, to: p)
                let ref = previousAngle ?? initialPlateAngle
                let delta = shortestDelta(from: ref, to: rawA)
                let jumpOK = previousAngle == nil || abs(delta) * 180 / .pi <= maxJumpDeg
                if jumpOK {
                    let unwrappedA = ref + delta
                    let wristConsistent: Bool
                    if let uw = unwrappedWrist, let w0 = initialWristAngle {
                        let plateDelta = unwrappedA - initialPlateAngle
                        let wristDelta = uw - w0
                        wristConsistent = abs(plateDelta - wristDelta) * 180 / .pi <= maxWristMismatchDeg
                    } else {
                        wristConsistent = true
                    }
                    if wristConsistent {
                        let proj = pointOnCircle(pivot: pivot, radius: radius, angleRad: unwrappedA)
                        return Result(point: proj, angleRad: unwrappedA, wristAngleRad: unwrappedWrist ?? previousWristAngle, source: .plate)
                    }
                }
            }
        }

        if let uw = unwrappedWrist, let w0 = initialWristAngle {
            let estA = initialPlateAngle + (uw - w0)
            let estPt = pointOnCircle(pivot: pivot, radius: radius, angleRad: estA)
            return Result(point: estPt, angleRad: estA, wristAngleRad: uw, source: .wrist)
        }

        return Result(point: nil, angleRad: nil, wristAngleRad: unwrappedWrist ?? previousWristAngle, source: .none)
    }

    /// 整段序列融合（引擎端和单元测试复用）
    static func fuseSeries(
        plates: [CGPoint?],
        wrists: [CGPoint?],
        pivot: CGPoint,
        initialPlate: CGPoint
    ) -> [Result] {
        let radius = hypot(Double(initialPlate.x - pivot.x), Double(initialPlate.y - pivot.y))
        guard radius > 1e-6 else { return plates.map { _ in Result(point: nil, angleRad: nil, wristAngleRad: nil, source: .none) } }
        let theta0 = angle(from: pivot, to: initialPlate)

        var w0: Double? = nil
        var prevW: Double? = nil
        var prevA: Double? = nil
        var out: [Result] = []
        out.reserveCapacity(plates.count)

        for i in plates.indices {
            let w = i < wrists.count ? wrists[i] : nil
            if w0 == nil, let w, hypot(Double(w.x - pivot.x), Double(w.y - pivot.y)) > 1e-6 {
                let a = angle(from: pivot, to: w)
                w0 = a
                prevW = a
            }
            let r = fuse(
                plate: plates[i],
                wrist: w,
                pivot: pivot,
                radius: radius,
                initialPlateAngle: theta0,
                initialWristAngle: w0,
                previousAngle: prevA,
                previousWristAngle: prevW
            )
            if let a = r.angleRad { prevA = a }
            if let uw = r.wristAngleRad { prevW = uw }
            out.append(r)
        }
        return out
    }
}

/// 用 AVAssetReader 逐帧解码，Vision 追踪锚点 + 识别人体关节，输出重力校准后的引擎坐标
enum VideoAnchorTracker {
    static let minConfidence: Float = 0.3

    /// 摆正后的第一帧（用来让用户点锚点）
    static func firstFrame(url: URL, maxSide: CGFloat = 1280) async -> CGImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: maxSide, height: maxSide)
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        return try? await g.image(at: .zero).image
    }

    /// 取任意时间点摆正后的单帧画面（用来预览或手动调整结束帧）
    static func frame(url: URL, at seconds: Double, maxSide: CGFloat = 1280) async -> CGImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: maxSide, height: maxSide)
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        return try? await g.image(at: t).image
    }

    /// 视频摆正后的尺寸和方向
    static func geometry(url: URL) async throws -> (size: CGSize, orientation: CGImagePropertyOrientation, duration: Double) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw VideoTrackingError.noVideoTrack }
        let (natural, t) = try await track.load(.naturalSize, .preferredTransform)
        let dur = try await asset.load(.duration).seconds
        return (VideoOrientation.uprightSize(natural: natural, transform: t), VideoOrientation.orientation(from: t), dur)
    }

    static func track(url: URL, setup: TrackingSetup, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> TrackingOutput {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw VideoTrackingError.noVideoTrack }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0.5 else { throw VideoTrackingError.tooShort }

        let orientation = VideoOrientation.orientation(from: transform)
        let conv = VideoCoordinateConverter(uprightSize: VideoOrientation.uprightSize(natural: natural, transform: transform),
                                            gravityRoll: setup.gravityRoll)
        let seconds = min(duration, setup.maxSeconds)

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: seconds, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw VideoTrackingError.cannotRead }
        reader.add(output)
        guard reader.startReading() else { throw VideoTrackingError.cannotRead }

        let isLever = setup.modality == .plateLoadedLever
        let isLinkage = setup.modality == .plateLinkage
        let tracksPlates = isLever || isLinkage
        let boxSide: CGFloat = 0.14

        func makeTracker(around p: CGPoint) -> (VNTrackObjectRequest, VNDetectedObjectObservation?, CGVector) {
            let b = conv.trackingBox(around: p, side: boxSide)
            let obs = VNDetectedObjectObservation(boundingBox: b)
            let req = VNTrackObjectRequest(detectedObjectObservation: obs)
            req.trackingLevel = .accurate
            return (req, obs, CGVector(dx: p.x - b.midX, dy: p.y - b.midY))
        }

        // 挂片：每个点一个追踪请求，框住点击位置周围 14%
        let seq = VNSequenceRequestHandler()
        var trackers: [VNTrackObjectRequest] = []
        var lastObs: [VNDetectedObjectObservation?] = []
        var offsets: [CGVector] = []
        var lastValidVision: [CGPoint?] = []
        if tracksPlates {
            for p in setup.weights {
                let (req, obs, off) = makeTracker(around: p)
                trackers.append(req); lastObs.append(obs); offsets.append(off); lastValidVision.append(p)
            }
        }

        let pivotEngine = setup.pivot.map(conv.visionToEngine)
        let initialWeightsEngine = tracksPlates ? setup.weights.map(conv.visionToEngine) : []
        let radii: [Double] = {
            guard isLever, let p = pivotEngine else { return [] }
            return initialWeightsEngine.map { hypot(Double($0.x - p.x), Double($0.y - p.y)) }
        }()
        let initAngles: [Double] = {
            guard isLever, let p = pivotEngine else { return [] }
            return initialWeightsEngine.map { LeverAngleFuser.angle(from: p, to: $0) }
        }()

        var prevAngles: [Double?] = Array(repeating: nil, count: trackers.count)
        var initialWristAngle: Double? = nil
        var prevWristAngle: Double? = nil
        var shoulderToWristRef: Double? = nil

        var leverWeightsEngine: [[CGPoint?]] = Array(repeating: [], count: trackers.count)
        var leverWristsEngine: [CGPoint?] = []
        var bodyPosesEngine: [BodyPose?] = []
        var hands: [CGPoint?] = [], joints: [CGPoint?] = [], times: [Double] = []
        var seen = 0, directValid = 0, wristFallback = 0, anyValid = 0
        let step = 1 / max(5, min(30, setup.targetFPS))
        var nextTime = 0.0
        var isFirst = true

        while reader.status == .reading, let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard t + 1e-3 >= nextTime, let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            nextTime = t + step * 0.98
            times.append(t)
            seen += 1

            if isLever {
                // 挂片杠杆模式同时跑人体姿态，记录每帧手腕位置用于追丢兜底 + 完整四肢关节点
                let pose = VNDetectHumanBodyPoseRequest()
                try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:]).perform([pose])
                let wristVision = pose.results.flatMap { bestWrist($0) }
                let wristEngine = wristVision.map(conv.visionToEngine)
                leverWristsEngine.append(wristEngine)
                bodyPosesEngine.append(pose.results.flatMap { bestBodyPose($0, converter: conv) })

                if shoulderToWristRef == nil, let pair = pose.results.flatMap({ bestPair($0, pivot: .shoulder, weight: .wrist) }) {
                    let s = conv.visionToEngine(pair.pivot), w = conv.visionToEngine(pair.weight)
                    let d = hypot(Double(w.x - s.x), Double(w.y - s.y))
                    if d > 1e-4 { shoulderToWristRef = d }
                }

                if let p = pivotEngine, let w = wristEngine, hypot(Double(w.x - p.x), Double(w.y - p.y)) > 1e-6 {
                    let rawW = LeverAngleFuser.angle(from: p, to: w)
                    if initialWristAngle == nil {
                        initialWristAngle = rawW
                        prevWristAngle = rawW
                    } else if let prevW = prevWristAngle {
                        prevWristAngle = LeverAngleFuser.unwrap(rawW, near: prevW)
                    }
                }

                var frameDirect = true
                var frameUsedWrist = false
                var frameHasAny = true

                for k in trackers.indices {
                    if isFirst {
                        let w0 = initialWeightsEngine[k]
                        leverWeightsEngine[k].append(w0)
                        prevAngles[k] = initAngles[k]
                        continue
                    }

                    var rawPlateEngine: CGPoint? = nil
                    if let obs = lastObs[k] {
                        trackers[k].inputObservation = obs
                        try? seq.perform([trackers[k]], on: pixels, orientation: orientation)
                        if let o = trackers[k].results?.first as? VNDetectedObjectObservation, o.confidence >= minConfidence {
                            let ptVision = CGPoint(x: o.boundingBox.midX + offsets[k].dx, y: o.boundingBox.midY + offsets[k].dy)
                            rawPlateEngine = conv.visionToEngine(ptVision)
                            lastObs[k] = o
                        }
                    }

                    if let p = pivotEngine, k < radii.count {
                        let fused = LeverAngleFuser.fuse(
                            plate: rawPlateEngine,
                            wrist: wristEngine,
                            pivot: p,
                            radius: radii[k],
                            initialPlateAngle: initAngles[k],
                            initialWristAngle: initialWristAngle,
                            previousAngle: prevAngles[k],
                            previousWristAngle: prevWristAngle
                        )
                        leverWeightsEngine[k].append(fused.point)
                        if let a = fused.angleRad { prevAngles[k] = a }
                        switch fused.source {
                        case .plate:
                            break
                        case .wrist:
                            frameDirect = false
                            frameUsedWrist = true
                            // 追丢后用推算位置重新初始化 VNTrackObjectRequest，下一帧重新抓回挂片
                            if let est = fused.point {
                                let estVision = conv.engineToVision(est)
                                if estVision.x >= 0, estVision.x <= 1, estVision.y >= 0, estVision.y <= 1 {
                                    let (req, obs, off) = makeTracker(around: estVision)
                                    trackers[k] = req; lastObs[k] = obs; offsets[k] = off
                                }
                            }
                        case .none:
                            frameDirect = false
                            frameHasAny = false
                            lastObs[k] = nil
                        }
                    } else {
                        leverWeightsEngine[k].append(rawPlateEngine)
                        if rawPlateEngine == nil { frameDirect = false; frameHasAny = false }
                    }
                }

                if frameDirect { directValid += 1 }
                if frameUsedWrist { wristFallback += 1 }
                if frameHasAny { anyValid += 1 }
            } else if isLinkage {
                // 多连杆挂片：只追挂片（不做圆投影）+ 人体姿态手腕，追丢用最近有效位置重建追踪框
                let pose = VNDetectHumanBodyPoseRequest()
                try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:]).perform([pose])
                let wristVision = pose.results.flatMap { bestWrist($0) }
                let wristEngine = wristVision.map(conv.visionToEngine)
                leverWristsEngine.append(wristEngine)
                bodyPosesEngine.append(pose.results.flatMap { bestBodyPose($0, converter: conv) })

                if shoulderToWristRef == nil, let pair = pose.results.flatMap({ bestPair($0, pivot: .shoulder, weight: .wrist) }) {
                    let s = conv.visionToEngine(pair.pivot), w = conv.visionToEngine(pair.weight)
                    let d = hypot(Double(w.x - s.x), Double(w.y - s.y))
                    if d > 1e-4 { shoulderToWristRef = d }
                }

                var framePlateOK = !trackers.isEmpty
                for k in trackers.indices {
                    if isFirst {
                        leverWeightsEngine[k].append(initialWeightsEngine[k])
                        continue
                    }
                    var rawPlateEngine: CGPoint? = nil
                    if let obs = lastObs[k] {
                        trackers[k].inputObservation = obs
                        try? seq.perform([trackers[k]], on: pixels, orientation: orientation)
                        if let o = trackers[k].results?.first as? VNDetectedObjectObservation, o.confidence >= minConfidence {
                            let ptVision = CGPoint(x: o.boundingBox.midX + offsets[k].dx, y: o.boundingBox.midY + offsets[k].dy)
                            rawPlateEngine = conv.visionToEngine(ptVision)
                            lastObs[k] = o
                            lastValidVision[k] = ptVision
                        } else if let prevV = lastValidVision[k] {
                            let (req, newObs, off) = makeTracker(around: prevV)
                            trackers[k] = req; lastObs[k] = newObs; offsets[k] = off
                        }
                    }
                    leverWeightsEngine[k].append(rawPlateEngine)
                    if rawPlateEngine == nil { framePlateOK = false }
                }
                if framePlateOK && wristEngine != nil { directValid += 1 }
                if framePlateOK || wristEngine != nil { anyValid += 1 }
            } else {
                // 绳索 / 自由重量：人体关节
                let pose = VNDetectHumanBodyPoseRequest()
                try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:]).perform([pose])
                let pair = pose.results.flatMap { bestPair($0, pivot: setup.pivotJoint, weight: setup.weightJoint) }
                joints.append(pair?.pivot)
                hands.append(pair?.weight)
                bodyPosesEngine.append(pose.results.flatMap { bestBodyPose($0, converter: conv) })
                if pair != nil { directValid += 1; anyValid += 1 }
            }

            isFirst = false
            progress(min(1, t / seconds))
        }
        if reader.status == .failed { throw VideoTrackingError.cannotRead }
        guard times.count >= 8 else { throw VideoTrackingError.tooShort }

        var frames: [TrackedFrame] = []
        if tracksPlates {
            for i in times.indices {
                let ws: [CGPoint?] = leverWeightsEngine.map { $0[i] }
                let h = i < leverWristsEngine.count ? leverWristsEngine[i] : nil
                let b = i < bodyPosesEngine.count ? bodyPosesEngine[i] : nil
                frames.append(TrackedFrame(time: times[i], weights: ws, hand: h, joint: nil, body: b))
            }
        } else {
            let filledHands = fillPoints(hands)
            let filledJoints = fillPoints(joints)
            for i in times.indices {
                let h = filledHands[i].map(conv.visionToEngine)
                let j = filledJoints[i].map(conv.visionToEngine)
                let b = i < bodyPosesEngine.count ? bodyPosesEngine[i] : nil
                frames.append(TrackedFrame(time: times[i], weights: [], hand: h, joint: j, body: b))
            }
        }
        progress(1)
        var out = TrackingOutput(
            frames: frames,
            pivot: pivotEngine,
            initialWeights: initialWeightsEngine,
            pulley: setup.pulley.map(conv.visionToEngine),
            stability: seen == 0 ? 0 : Double(directValid) / Double(seen),
            wristFallbackRatio: seen == 0 ? 0 : Double(wristFallback) / Double(seen),
            validFrameRatio: seen == 0 ? 0 : Double(anyValid) / Double(seen),
            shoulderToWristRef: shoulderToWristRef,
            converter: conv,
            duration: seconds
        )
        out.modalityHint = setup.modality
        return out
    }

    // MARK: - 姿态

    /// 取置信度更高的一侧上/下肢关节点（引擎坐标）
    static func bestBodyPose(_ observations: [VNHumanBodyPoseObservation], converter: VideoCoordinateConverter) -> BodyPose? {
        guard let o = observations.max(by: { bodyArea($0) < bodyArea($1) }) else { return nil }
        func sideScore(_ joints: [BodyJoint], left: Bool) -> Float {
            joints.reduce(0) { sum, j in
                guard let p = try? o.recognizedPoint(jointName(j, left: left)), p.confidence >= minConfidence else { return sum }
                return sum + p.confidence
            }
        }
        func pt(_ j: BodyJoint, left: Bool) -> CGPoint? {
            guard let p = try? o.recognizedPoint(jointName(j, left: left)), p.confidence >= minConfidence else { return nil }
            return converter.visionToEngine(p.location)
        }
        let upperLeft = sideScore([.shoulder, .elbow, .wrist], left: true) >= sideScore([.shoulder, .elbow, .wrist], left: false)
        let lowerLeft = sideScore([.hip, .knee, .ankle], left: true) >= sideScore([.hip, .knee, .ankle], left: false)
        let pose = BodyPose(
            shoulder: pt(.shoulder, left: upperLeft),
            elbow: pt(.elbow, left: upperLeft),
            wrist: pt(.wrist, left: upperLeft),
            hip: pt(.hip, left: lowerLeft),
            knee: pt(.knee, left: lowerLeft),
            ankle: pt(.ankle, left: lowerLeft)
        )
        if pose.shoulder == nil && pose.elbow == nil && pose.wrist == nil && pose.hip == nil && pose.knee == nil && pose.ankle == nil {
            return nil
        }
        return pose
    }

    /// 挂片模式取置信度更高的一侧手腕
    static func bestWrist(_ observations: [VNHumanBodyPoseObservation]) -> CGPoint? {
        guard let o = observations.max(by: { bodyArea($0) < bodyArea($1) }) else { return nil }
        var best: (CGPoint, Float)?
        for left in [true, false] {
            guard let w = try? o.recognizedPoint(jointName(.wrist, left: left)),
                  w.confidence >= minConfidence else { continue }
            if best == nil || w.confidence > best!.1 { best = (w.location, w.confidence) }
        }
        return best?.0
    }

    /// 多个人时取画面里最大的那个；左右两侧取两个关节置信度之和更高的一侧
    static func bestPair(_ observations: [VNHumanBodyPoseObservation], pivot: BodyJoint, weight: BodyJoint) -> (pivot: CGPoint, weight: CGPoint)? {
        guard let o = observations.max(by: { bodyArea($0) < bodyArea($1) }) else { return nil }
        var best: (CGPoint, CGPoint, Float)?
        for left in [true, false] {
            guard let a = try? o.recognizedPoint(jointName(pivot, left: left)),
                  let b = try? o.recognizedPoint(jointName(weight, left: left)),
                  a.confidence >= minConfidence, b.confidence >= minConfidence else { continue }
            let score = a.confidence + b.confidence
            if best == nil || score > best!.2 { best = (a.location, b.location, score) }
        }
        return best.map { (pivot: $0.0, weight: $0.1) }
    }

    static func jointName(_ j: BodyJoint, left: Bool) -> VNHumanBodyPoseObservation.JointName {
        switch j {
        case .shoulder: return left ? .leftShoulder : .rightShoulder
        case .elbow: return left ? .leftElbow : .rightElbow
        case .wrist: return left ? .leftWrist : .rightWrist
        case .hip: return left ? .leftHip : .rightHip
        case .knee: return left ? .leftKnee : .rightKnee
        case .ankle: return left ? .leftAnkle : .rightAnkle
        }
    }

    private static func bodyArea(_ o: VNHumanBodyPoseObservation) -> CGFloat {
        guard let pts = try? o.recognizedPoints(.all).values.filter({ $0.confidence > 0.2 }), pts.count > 2 else { return 0 }
        let xs = pts.map(\.location.x), ys = pts.map(\.location.y)
        return (xs.max()! - xs.min()!) * (ys.max()! - ys.min()!)
    }

    // MARK: - 插值

    static func fillPoints(_ a: [CGPoint?]) -> [CGPoint?] {
        let known = a.enumerated().compactMap { i, p in p.map { (i, $0) } }
        guard let first = known.first, let last = known.last else { return a }
        var out = a
        var k = 0
        for i in a.indices where a[i] == nil {
            if i < first.0 { out[i] = first.1; continue }
            if i > last.0 { out[i] = last.1; continue }
            while k + 1 < known.count && known[k + 1].0 < i { k += 1 }
            let l = known[k], r = known[k + 1]
            let t = CGFloat(i - l.0) / CGFloat(r.0 - l.0)
            out[i] = CGPoint(x: l.1.x + (r.1.x - l.1.x) * t, y: l.1.y + (r.1.y - l.1.y) * t)
        }
        return out
    }
}
