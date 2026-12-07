import Foundation
import CoreGraphics

/// 确定性物理引擎：把追踪到的点变成 21 点阻力曲线，再分类、和肌群发力曲线对比。
/// 纯 Swift，不依赖界面和 Vision，方便单元测试。
enum ResistancePhysicsEngine {
    static let nodeCount = 21
    static let romNodes: [Double] = (0..<21).map { Double($0) * 5 }
    static let smoothingWindow = 3
    static let minValidRotationDeg = 15.0
    static let maxMissingFrameRatio = 0.40

    // MARK: - 四种模式的力学公式（返回 0...1 的力臂系数）

    /// 挂片杠杆：R = |Wx − Px| / ‖W − P‖（杠杆和水平线夹角的余弦）
    static func leverFactor(pivot p: CGPoint, weight w: CGPoint) -> Double? {
        let d = distance(p, w)
        guard d > 1e-6 else { return nil }
        return abs(Double(w.x - p.x)) / d
    }

    /// 多挂片杠杆：总力矩 = |Σ mᵢ · rᵢ · (Wᵢx − Px) / ‖Wᵢ − P‖|
    /// 同一根杠杆上的挂片可能在支点两侧，力矩有正负，所以先带符号相加再取绝对值。
    static func leverTorque(pivot p: CGPoint, weights: [CGPoint?], loads: [Double], radii: [Double]) -> Double? {
        var sum = 0.0
        var used = 0
        for (i, w) in weights.enumerated() {
            guard let w else { continue }
            let d = distance(p, w)
            guard d > 1e-6 else { continue }
            let m = i < loads.count ? loads[i] : 1
            let r = i < radii.count ? radii[i] : d
            sum += m * r * Double(w.x - p.x) / d
            used += 1
        }
        return used == 0 ? nil : abs(sum)
    }

    /// 绳索滑轮：R = |JH × HC| / (‖JH‖ · ‖HC‖)（肢体和绳子夹角的正弦）
    static func cableFactor(joint j: CGPoint, hand h: CGPoint, pulley c: CGPoint) -> Double? {
        let jh = CGVector(dx: h.x - j.x, dy: h.y - j.y)
        let hc = CGVector(dx: c.x - h.x, dy: c.y - h.y)
        let a = hypot(Double(jh.dx), Double(jh.dy)), b = hypot(Double(hc.dx), Double(hc.dy))
        guard a > 1e-6, b > 1e-6 else { return nil }
        return abs(Double(jh.dx * hc.dy - jh.dy * hc.dx)) / (a * b)
    }

    /// 自由重量：R = |Wx − Jx| / ‖W − J‖（重力方向竖直向下，力臂 = 水平距离）
    static func freeWeightFactor(joint j: CGPoint, weight w: CGPoint) -> Double? {
        leverFactor(pivot: j, weight: w)
    }

    // MARK: - 主流程

    /// 手动修改结束位置后重新算阻力（纯函数，不重新跑 Vision 追踪）
    static func reanalyze(_ input: PhysicsInput, manualEnd: ManualEnd) throws -> ResistanceAnalysisResult {
        var copy = input
        copy.manualEnd = manualEnd
        return try analyze(copy)
    }

    /// 视频追踪结果 → 分析结果（挂片杠杆 / 多连杆挂片 / 绳索 / 自由重量）
    static func analyze(_ input: PhysicsInput) throws -> ResistanceAnalysisResult {
        if input.modality == .plateLinkage {
            return try analyzeLinkage(input)
        }
        let series = try signals(for: input)
        guard series.resistance.count >= 8 else { throw ResistanceAnalysisError.notEnoughFrames }

        let maxProg = series.progress.max() ?? 0
        if input.manualEnd == nil, maxProg < 0.5 {
            throw ResistanceAnalysisError.tooLittleMotion
        }

        // 按进度切出每一次动作的顶点（超过最大值 60% 进顶点，回落到 30% 以下结束）
        let peaks = maxProg >= 0.5 ? detectRepPeaks(series.progress, maxProgress: maxProg) : []
        let autoPeakTimes = peaks.map { input.frames[series.frameIndex[$0.index]].time }
        let reps = max(peaks.count, 1)

        var endProgress = median(peaks.map(\.value)) ?? maxProg
        var endSeriesIdx = peaks.min { abs($0.value - endProgress) < abs($1.value - endProgress) }?.index
            ?? (series.progress.indices.max { series.progress[$0] < series.progress[$1] } ?? 0)
        var endRaw = series.resistance[endSeriesIdx]
        var endAngle = series.angle[endSeriesIdx]
        var endTime = input.frames[series.frameIndex[endSeriesIdx]].time
        var endOverride: (armPercent: Double, angleDeg: Double?, weights: [CGPoint])? = nil

        if let manual = input.manualEnd {
            endSeriesIdx = series.frameIndex.indices.min {
                abs(input.frames[series.frameIndex[$0]].time - manual.time) <
                abs(input.frames[series.frameIndex[$1]].time - manual.time)
            } ?? endSeriesIdx
            endTime = manual.time

            if input.modality == .plateLoadedLever,
               let p = input.pivot,
               let manualW0 = manual.weights.first,
               let startW0 = series.startWeights.first,
               distance(p, manualW0) > 1e-6 {
                let theta0 = LeverAngleFuser.angle(from: p, to: startW0)
                let rawEndTheta = LeverAngleFuser.angle(from: p, to: manualW0)
                let deltaRad = LeverAngleFuser.shortestDelta(from: theta0, to: rawEndTheta)
                endProgress = abs(deltaRad) * 180 / .pi
                endAngle = horizonAngle(from: p, to: manualW0)

                let count = max(series.startWeights.count, manual.weights.count)
                var resolvedWeights: [CGPoint] = []
                resolvedWeights.reserveCapacity(count)
                for k in 0..<count {
                    if k < manual.weights.count {
                        resolvedWeights.append(manual.weights[k])
                    } else if k < series.startWeights.count {
                        let sw = series.startWeights[k]
                        let r = distance(p, sw)
                        let a = LeverAngleFuser.angle(from: p, to: sw) + deltaRad
                        resolvedWeights.append(LeverAngleFuser.pointOnCircle(pivot: p, radius: r, angleRad: a))
                    }
                }

                if count <= 1 {
                    endRaw = leverFactor(pivot: p, weight: manualW0) ?? 0
                } else {
                    let loads = (0..<count).map { i in i < input.weightLoads.count && input.weightLoads[i] > 0 ? input.weightLoads[i] : 1 }
                    let radii = (0..<count).map { i in i < series.startWeights.count ? distance(p, series.startWeights[i]) : distance(p, resolvedWeights[i]) }
                    let maxTorque = zip(loads, radii).reduce(0.0) { $0 + $1.0 * $1.1 }
                    let rawT = leverTorque(pivot: p, weights: resolvedWeights.map { Optional($0) }, loads: loads, radii: radii) ?? 0
                    endRaw = maxTorque > 0 ? min(1, rawT / maxTorque) : rawT
                }
                endOverride = (min(100, max(0, endRaw * 100)), endAngle, resolvedWeights)
            } else {
                // 自由重量 / 绳索：用该帧追踪到的手腕和关节
                endProgress = series.progress[endSeriesIdx]
                endRaw = series.resistance[endSeriesIdx]
                endAngle = series.angle[endSeriesIdx]
            }
        }

        guard endProgress >= 0.5 else { throw ResistanceAnalysisError.tooLittleMotion }

        // ROM% = min(100, 进度 / 结束进度 × 100)
        let rom = series.progress.map { min(100, max(0, $0 / endProgress * 100)) }
        let rSmoothed = movingAverage(series.resistance, window: smoothingWindow)
        var rawNodes = resample(rom: rom, values: rSmoothed)

        // 开始、结束阻力直接用几何算，不用桶里平均
        let startRaw = series.startResistance
        rawNodes[0] = startRaw
        rawNodes[nodeCount - 1] = endRaw

        // 空杆自重合并（挂片杠杆）
        var emptyBarNote: String? = nil
        if input.modality == .plateLoadedLever {
            let plateKg = input.plateLoadKg > 0 ? input.plateLoadKg : input.weightLoads.reduce(0, +)
            if let empty = input.emptyCurve, input.emptyBarKg > 0, plateKg > 0 {
                rawNodes = ResistanceCalibration.mergeEmptyBar(
                    plateCurve: rawNodes,
                    emptyCurve: empty,
                    emptyBarKg: input.emptyBarKg,
                    plateLoadKg: plateKg
                )
                emptyBarNote = String(localized: "Empty bar weight subtracted (includes \(WU.displayText(input.emptyBarKg)) \(WU.s) bar)")
            } else {
                emptyBarNote = String(localized: "No empty bar recorded; result reflects plates only")
            }
        }

        // 行李秤实测校准（优先级最高）
        var algorithmLabel: String? = input.modality == .plateLoadedLever ? String(localized: "Moment-arm analysis") : nil
        var usedScaleReadings: [ScaleReading]? = nil
        let validScale = input.scaleReadings.filter { $0.loadKg > 0 }
        if validScale.count >= 2 {
            rawNodes = ResistanceCalibration.applyScaleCalibration(videoCurve: rawNodes, readings: validScale)
            algorithmLabel = String(localized: "Calibrated with luggage scale")
            usedScaleReadings = validScale.sorted { $0.romPercent < $1.romPercent }
        }

        let nodes = normalize(rawNodes)
        let startPct = nodes[0]
        let endPct = nodes[nodeCount - 1]
        let startAngle = series.startAngleDeg
        let rotationDeg = endProgress

        var result = buildResult(modality: input.modality, nodes: nodes, muscle: input.muscleProfile,
                                 matchedMachineId: nil, camWarning: nil,
                                 stability: input.trackingStability, reps: reps,
                                 startResistancePct: startPct, endResistancePct: endPct)
        result.startResistancePct = startPct
        result.endResistancePct = endPct
        result.startAngleDeg = startAngle
        result.endAngleDeg = endAngle
        result.rotationDeg = rotationDeg
        result.endTime = endTime
        result.endIsManual = input.manualEnd != nil
        result.autoPeakTimes = autoPeakTimes
        result.emptyBarNote = emptyBarNote
        result.algorithmLabel = algorithmLabel
        result.scaleReadings = usedScaleReadings
        result.rawNodes = rawNodes

        if input.modality == .plateLoadedLever {
            result.speedWarning = detectSpeedWarning(
                frames: input.frames,
                frameIndex: series.frameIndex,
                progress: series.progress,
                peaks: peaks,
                plateY: series.weightsPerFrame.map { $0.first.flatMap { $0 }.map { Double($0.y) } ?? 0 },
                shoulderToWristRef: input.shoulderToWristRef
            )
        }

        // 按用户自身四肢杠杆计算关节实际受力（无 body 数据时返回 nil，不影响旧算法）
        var romByFrame = Array(repeating: 0.0, count: input.frames.count)
        for (k, fi) in series.frameIndex.enumerated() where fi < romByFrame.count {
            romByFrame[fi] = rom[k]
        }
        let endFrameIdx = series.frameIndex[min(max(0, endSeriesIdx), series.frameIndex.count - 1)]
        result.bodyLeverage = BodyLeverageAnalyzer.analyze(
            input: input,
            machineCurve: nodes,
            romPerFrame: romByFrame,
            endFrameIndex: endFrameIdx
        )

        let keys = keyFrames(input: input, series: series, rom: rom, endSeriesIdx: endSeriesIdx, endOverride: endOverride)
        result.keyFrames = keys
        result.explanation = explain(modality: input.modality, keys: keys, pattern: result.curvePattern,
                                     plates: max(series.startWeights.count, input.frames.map(\.weights.count).max() ?? 0),
                                     joint: input.jointName)
        result.pivotPoint = input.pivot.map(PlanePoint.init)
        result.pulleyPoint = input.pulley.map(PlanePoint.init)

        // 看不清保护：转角 < 15° 始终提示；手动改过结束时不因漏帧比例给提示
        let missingRatio = 1 - (input.validFrameRatio ?? series.validFrameRatio)
        let tooFewValidFrames = input.manualEnd == nil && missingRatio > maxMissingFrameRatio
        if rotationDeg < minValidRotationDeg || tooFewValidFrames {
            result.curvePattern = .complex
            if rotationDeg < minValidRotationDeg {
                let deg = Int(rotationDeg.rounded())
                result.trackingQualityNote = String(localized: "Only detected \(deg)° of lever rotation — actual range should be larger. The plate may have been blocked or lost.")
            } else {
                let pct = Int((missingRatio * 100).rounded())
                result.trackingQualityNote = String(localized: "\(pct)% of frames were unclear — the plate or wrist may have been blocked or lost.")
            }
        }
        return result
    }

    /// 找出每次动作的顶点：(series 下标, 进度值)
    static func detectRepPeaks(_ progress: [Double], maxProgress: Double) -> [(index: Int, value: Double)] {
        let high = maxProgress * 0.60
        let low = maxProgress * 0.30
        var peaks: [(index: Int, value: Double)] = []
        var inPeak = false
        var bestIdx = 0
        var bestVal = 0.0

        for (i, v) in progress.enumerated() {
            if !inPeak {
                if v >= high {
                    inPeak = true
                    bestIdx = i
                    bestVal = v
                }
            } else {
                if v > bestVal {
                    bestIdx = i
                    bestVal = v
                }
                if v <= low {
                    peaks.append((bestIdx, bestVal))
                    inPeak = false
                }
            }
        }
        if inPeak {
            peaks.append((bestIdx, bestVal))
        }
        if peaks.isEmpty, let idx = progress.indices.max(by: { progress[$0] < progress[$1] }) {
            peaks.append((idx, progress[idx]))
        }
        return peaks
    }

    // MARK: - 为什么是这个阻力

    static var keyLabels: [(String, Double)] {
        [(String(localized: "Start"), 0), (String(localized: "Mid"), 50), (String(localized: "End"), 100)]
    }

    /// 起点 = 第一帧 / 用户画的灰线，中段 = ROM 最接近 50% 的帧，终点 = 选出的终点帧（或手动点选的终点）
    static func keyFrames(
        input: PhysicsInput,
        series: Signals,
        rom: [Double],
        endSeriesIdx: Int,
        endOverride: (armPercent: Double, angleDeg: Double?, weights: [CGPoint])? = nil
    ) -> [ResistanceKeyFrame] {
        guard !rom.isEmpty, series.frameIndex.count == rom.count else { return [] }
        let midK = rom.indices.min { abs(rom[$0] - 50) < abs(rom[$1] - 50) } ?? 0
        let endK = min(max(0, endSeriesIdx), rom.count - 1)

        let startFrame = ResistanceKeyFrame(
            label: String(localized: "Start"),
            romPercent: 0,
            armPercent: min(100, max(0, series.startResistance * 100)),
            angleDeg: series.startAngleDeg,
            weights: series.startWeights.map(PlanePoint.init),
            hand: series.startHand.map(PlanePoint.init),
            joint: series.startJoint.map(PlanePoint.init)
        )

        func makeKey(label: String, romTarget: Double, at k: Int) -> ResistanceKeyFrame {
            let f = input.frames[series.frameIndex[k]]
            let ws: [CGPoint] = k < series.weightsPerFrame.count && !series.weightsPerFrame[k].isEmpty
                ? series.weightsPerFrame[k].compactMap { $0 }
                : f.weights.compactMap { $0 }
            return ResistanceKeyFrame(
                label: label,
                romPercent: romTarget,
                armPercent: min(100, max(0, series.resistance[k] * 100)),
                angleDeg: series.angle[k],
                weights: ws.map(PlanePoint.init),
                hand: f.hand.map(PlanePoint.init),
                joint: f.joint.map(PlanePoint.init)
            )
        }

        let endKey: ResistanceKeyFrame
        if let ov = endOverride {
            let f = input.frames[series.frameIndex[endK]]
            endKey = ResistanceKeyFrame(
                label: String(localized: "End"),
                romPercent: 100,
                armPercent: ov.armPercent,
                angleDeg: ov.angleDeg,
                weights: ov.weights.map(PlanePoint.init),
                hand: f.hand.map(PlanePoint.init),
                joint: f.joint.map(PlanePoint.init)
            )
        } else {
            endKey = makeKey(label: String(localized: "End"), romTarget: 100, at: endK)
        }

        return [
            startFrame,
            makeKey(label: String(localized: "Mid"), romTarget: 50, at: midK),
            endKey,
        ]
    }

    static func explain(modality: EquipmentModality, keys: [ResistanceKeyFrame], pattern: CurvePattern,
                        plates: Int, joint: String?) -> [String] {
        guard keys.count == 3 else { return [] }
        let a = keys.map { Int($0.armPercent.rounded()) }
        func tilt(_ d: Double?) -> String {
            guard let d else { return "" }
            let v = Int(abs(d).rounded())
            return v <= 3
                ? String(localized: "nearly horizontal")
                : (d < 0 ? String(localized: "angled down \(v)°") : String(localized: "angled up \(v)°"))
        }
        let ending = endingPhrase(a)
        let j = joint ?? String(localized: "joint")
        switch modality {
        case .plateLoadedLever:
            let firstLine = plates > 1
                ? String(localized: "Plate gravity always pulls straight down. What you feel is weight × moment arm (horizontal distance from plate to pivot), summed across all plates.")
                : String(localized: "Plate gravity always pulls straight down. What you feel is weight × moment arm (horizontal distance from plate to pivot).")
            return [
                firstLine,
                String(localized: "At the start, the lever is \(tilt(keys[0].angleDeg)) with a horizontal moment arm of \(a[0])%; at mid-range, \(tilt(keys[1].angleDeg)) at \(a[1])%."),
                String(localized: "At the end, the lever is \(tilt(keys[2].angleDeg)) with a moment arm of \(a[2])%, \(ending).")
            ]
        case .plateLinkage:
            return [
                String(localized: "This is a multi-link plate machine with no fixed pivot. By conservation of energy, the higher the plates lift per step of hand travel, the heavier it feels."),
                String(localized: "Plate lift ratio is about \(a[0])% at the start and \(a[1])% at mid-range."),
                String(localized: "At the end it reaches \(a[2])%, \(ending).")
            ]
        case .cablePulley:
            func ang(_ k: ResistanceKeyFrame) -> String { k.angleDeg.map { "\(Int($0.rounded()))°" } ?? "—" }
            return [
                String(localized: "Cable tension pulls along the cable. What rotates your \(j) is the cable-to-arm angle — closest to 90° feels heaviest."),
                String(localized: "At the start, the angle is \(ang(keys[0])) (moment arm \(a[0])%); at mid-range, \(ang(keys[1])) (\(a[1])%)."),
                String(localized: "At the end, the angle is \(ang(keys[2])) (moment arm \(a[2])%), \(ending).")
            ]
        case .freeWeight:
            return [
                String(localized: "Gravity pulls straight down on the weight. Load on your \(j) equals weight × horizontal distance from hand to \(j)."),
                String(localized: "At the start, your arm is \(tilt(keys[0].angleDeg)) with a horizontal moment arm of \(a[0])%; at mid-range, \(tilt(keys[1].angleDeg)) at \(a[1])%."),
                String(localized: "At the end, your arm is \(tilt(keys[2].angleDeg)) with a moment arm of \(a[2])%, \(ending).")
            ]
        case .selectorizedCam:
            return [
                String(localized: "Selectorized machines change the moment arm with a cam: where the cam radius is larger, resistance is higher."),
                String(localized: "This machine starts at \(a[0])% of peak resistance and reaches \(a[1])% at mid-range."),
                String(localized: "At the end it is \(a[2])%, \(ending).")
            ]
        }
    }

    /// 根据起点 / 中段 / 终点的力臂给一句结论
    static func endingPhrase(_ a: [Int]) -> String {
        if a[1] > max(a[0], a[2]) + 4 { return String(localized: "so it's heaviest in the middle and lighter at both ends") }
        if a[2] > a[0] + 5 { return String(localized: "so resistance increases as you go") }
        if a[2] < a[0] - 5 { return String(localized: "so resistance decreases as you go") }
        return String(localized: "so resistance stays fairly even")
    }

    /// 插片器械：直接用曲线上起点 / 中段 / 终点的值
    static func camKeyFrames(_ nodes: [Double]) -> [ResistanceKeyFrame] {
        keyLabels.map { label, target in
            let k = min(nodeCount - 1, Int(target / 5))
            return ResistanceKeyFrame(label: label, romPercent: target, armPercent: nodes[k], angleDeg: nil)
        }
    }

    /// 插片凸轮：直接用本地曲线库里这台器械的曲线
    static func analyze(profile: MachineProfile, confidence: Double? = nil) -> ResistanceAnalysisResult {
        let warning: String
        if let c = confidence, c < EquipmentRecognition.confidenceThreshold {
            let pct = Int(c * 100)
            warning = String(localized: "Low confidence (\(pct)%) — please confirm the machine model. Selectorized machines use typical model curves; cam profiles vary by brand.")
        } else {
            warning = String(localized: "Selectorized machines use typical model curves; cam profiles vary by brand.")
        }
        let nodes = normalize(fit21(profile.defaultCurve))
        var result = buildResult(modality: .selectorizedCam, nodes: nodes,
                                 muscle: nil, muscleCurveOverride: fit21(profile.muscleCurve),
                                 matchedMachineId: profile.id, camWarning: warning, stability: nil, reps: nil,
                                 startResistancePct: nodes.first, endResistancePct: nodes.last)
        result.startResistancePct = nodes.first
        result.endResistancePct = nodes.last
        result.coachingSummary += " " + profile.displayAdvice
        let keys = camKeyFrames(result.points.map(\.resistancePct))
        result.keyFrames = keys
        result.explanation = explain(modality: .selectorizedCam, keys: keys, pattern: result.curvePattern, plates: 0, joint: nil)
        return result
    }

    // MARK: - 每帧原始信号

    struct Signals {
        var resistance: [Double]            // 每帧有效力臂比例 0...1（多连杆模式存挂片竖直升高 y(t)）
        var progress: [Double]              // 每帧进度：杠杆/自由重量为 |θ(t)−θ0|（度），多连杆为 |H(t)−H(0)|
        var frameIndex: [Int] = []          // 每个样本对应 input.frames 的下标
        var angle: [Double?] = []           // 每帧展示角度（度）
        var weightsPerFrame: [[CGPoint?]] = []
        var handsPerFrame: [CGPoint?] = []
        var startResistance: Double = 0
        var startAngleDeg: Double? = nil
        var startWeights: [CGPoint] = []
        var startHand: CGPoint? = nil
        var startJoint: CGPoint? = nil
        var validFrameRatio: Double = 1
    }

    static func signals(for input: PhysicsInput) throws -> Signals {
        var res: [Double] = [], prog: [Double] = [], idx: [Int] = [], ang: [Double?] = []
        var wPerFrame: [[CGPoint?]] = []
        let totalFrames = max(1, input.frames.count)

        switch input.modality {
        case .plateLoadedLever:
            guard let p = input.pivot else { throw ResistanceAnalysisError.missingAnchor(.pivot) }
            let framePlateCount = input.frames.map(\.weights.count).max() ?? 0
            let count = max(input.initialWeights.count, framePlateCount)
            guard count > 0 else { throw ResistanceAnalysisError.missingAnchor(.weight) }

            // 开始 = 用户在第一帧画的灰线（initialWeights）；未提供时退回第一帧/首个有效挂片
            var startWeights: [CGPoint] = []
            for k in 0..<count {
                if k < input.initialWeights.count {
                    startWeights.append(input.initialWeights[k])
                } else if let firstW = input.frames.compactMap({ k < $0.weights.count ? $0.weights[k] : nil }).first {
                    startWeights.append(firstW)
                }
            }
            guard let w0 = startWeights.first else { throw ResistanceAnalysisError.missingAnchor(.weight) }

            let loads = (0..<count).map { i in i < input.weightLoads.count && input.weightLoads[i] > 0 ? input.weightLoads[i] : 1 }
            let radii = (0..<count).map { i -> Double in
                i < startWeights.count ? distance(p, startWeights[i]) : 0
            }
            let maxTorque = zip(loads, radii).reduce(0.0) { $0 + $1.0 * $1.1 }
            let theta0 = LeverAngleFuser.angle(from: p, to: w0)

            // 开始阻力直接按画的灰线几何计算
            let startRes: Double
            if count == 1 {
                startRes = leverFactor(pivot: p, weight: w0) ?? 0
            } else {
                let rawT = leverTorque(pivot: p, weights: startWeights.map { Optional($0) }, loads: loads, radii: radii) ?? 0
                startRes = maxTorque > 0 ? min(1, rawT / maxTorque) : rawT
            }
            let startAng = horizonAngle(from: p, to: w0)

            // 挂片圆投影 + 手腕补角度融合（确保即使挂片追丢也能用手腕算）
            let wrists = input.frames.map(\.hand)
            var fusedPerPlate: [[LeverAngleFuser.Result]] = []
            for k in 0..<count {
                let rawPlates = input.frames.map { k < $0.weights.count ? $0.weights[k] : nil }
                let initP = k < startWeights.count ? startWeights[k] : w0
                fusedPerPlate.append(LeverAngleFuser.fuseSeries(plates: rawPlates, wrists: wrists, pivot: p, initialPlate: initP))
            }

            for fi in input.frames.indices {
                let ws: [CGPoint?] = (0..<count).map { fusedPerPlate[$0][fi].point }
                guard let primaryAngle = fusedPerPlate[0][fi].angleRad,
                      let firstW = ws[0] ?? ws.compactMap({ $0 }).first else { continue }
                let value: Double?
                if count == 1 {
                    value = leverFactor(pivot: p, weight: firstW)
                } else {
                    value = leverTorque(pivot: p, weights: ws, loads: loads, radii: radii).map { maxTorque > 0 ? min(1, $0 / maxTorque) : $0 }
                }
                guard let v = value else { continue }
                let progDeg = abs(primaryAngle - theta0) * 180 / .pi
                res.append(v)
                prog.append(progDeg)
                idx.append(fi)
                ang.append(horizonAngle(from: p, to: firstW))
                wPerFrame.append(ws)
            }

            return Signals(
                resistance: res,
                progress: prog,
                frameIndex: idx,
                angle: ang,
                weightsPerFrame: wPerFrame,
                startResistance: startRes,
                startAngleDeg: startAng,
                startWeights: startWeights,
                startHand: input.frames.first?.hand,
                startJoint: nil,
                validFrameRatio: Double(idx.count) / Double(totalFrames)
            )

        case .cablePulley:
            guard let c = input.pulley else { throw ResistanceAnalysisError.missingAnchor(.pulley) }
            var rawAngles: [(fi: Int, angle: Double, v: Double, dispAng: Double?, h: CGPoint, j: CGPoint)] = []
            var prevA: Double? = nil
            for (fi, f) in input.frames.enumerated() {
                guard let j = f.joint, let h = f.hand,
                      distance(j, h) > 1e-6,
                      let v = cableFactor(joint: j, hand: h, pulley: c) else { continue }
                let rawA = LeverAngleFuser.angle(from: j, to: h)
                let unwrapped = prevA.map { LeverAngleFuser.unwrap(rawA, near: $0) } ?? rawA
                prevA = unwrapped
                rawAngles.append((fi, unwrapped, v, cableAngle(joint: j, hand: h, pulley: c), h, j))
            }
            guard let first = rawAngles.first else {
                return Signals(resistance: [], progress: [], validFrameRatio: 0)
            }
            let theta0 = median(Array(rawAngles.prefix(3).map(\.angle))) ?? first.angle
            for s in rawAngles {
                res.append(s.v)
                prog.append(abs(s.angle - theta0) * 180 / .pi)
                idx.append(s.fi)
                ang.append(s.dispAng)
            }
            return Signals(
                resistance: res,
                progress: prog,
                frameIndex: idx,
                angle: ang,
                startResistance: first.v,
                startAngleDeg: first.dispAng,
                startHand: first.h,
                startJoint: first.j,
                validFrameRatio: Double(idx.count) / Double(totalFrames)
            )

        case .freeWeight:
            var rawAngles: [(fi: Int, angle: Double, v: Double, dispAng: Double, w: CGPoint, j: CGPoint)] = []
            var prevA: Double? = nil
            for (fi, f) in input.frames.enumerated() {
                guard let j = f.joint, let w = f.hand ?? f.weights.compactMap({ $0 }).first,
                      distance(j, w) > 1e-6,
                      let v = freeWeightFactor(joint: j, weight: w) else { continue }
                let rawA = LeverAngleFuser.angle(from: j, to: w)
                let unwrapped = prevA.map { LeverAngleFuser.unwrap(rawA, near: $0) } ?? rawA
                prevA = unwrapped
                rawAngles.append((fi, unwrapped, v, horizonAngle(from: j, to: w), w, j))
            }
            guard let first = rawAngles.first else {
                return Signals(resistance: [], progress: [], validFrameRatio: 0)
            }
            let theta0 = median(Array(rawAngles.prefix(3).map(\.angle))) ?? first.angle
            for s in rawAngles {
                res.append(s.v)
                prog.append(abs(s.angle - theta0) * 180 / .pi)
                idx.append(s.fi)
                ang.append(s.dispAng)
            }
            return Signals(
                resistance: res,
                progress: prog,
                frameIndex: idx,
                angle: ang,
                startResistance: first.v,
                startAngleDeg: first.dispAng,
                startHand: first.w,
                startJoint: first.j,
                validFrameRatio: Double(idx.count) / Double(totalFrames)
            )

        case .plateLinkage:
            guard let initPlate = input.initialWeights.first ?? input.frames.compactMap({ $0.weights.first ?? nil }).first else {
                throw ResistanceAnalysisError.missingAnchor(.weight)
            }
            return try linkageSignals(frames: input.frames, initialPlate: initPlate)

        case .selectorizedCam:
            throw ResistanceAnalysisError.notEnoughFrames
        }
    }

    // MARK: - 多连杆挂片（能量守恒 dy/ds + 自动找转轴 + 四连杆 + 空杆 + 行李秤）

    /// 多连杆挂片原始信号：填补缺帧、窗口 5 去抖、手直线进度 s(t)、挂片竖直升高 y(t)
    static func linkageSignals(frames: [TrackedFrame], initialPlate: CGPoint) throws -> Signals {
        guard frames.count >= 8 else { throw ResistanceAnalysisError.notEnoughFrames }
        let rawPlates: [CGPoint?] = frames.map { $0.weights.first ?? nil }
        let rawHands: [CGPoint?] = frames.map(\.hand)

        let bothMissing = zip(rawPlates, rawHands).filter { $0 == nil && $1 == nil }.count
        let validRatio = 1.0 - Double(bothMissing) / Double(max(1, frames.count))

        let filledPlates = VideoAnchorTracker.fillPoints(rawPlates)
        let filledHands = VideoAnchorTracker.fillPoints(rawHands)

        var validIndices: [Int] = []
        var validPlates: [CGPoint] = []
        var validHands: [CGPoint] = []
        for i in frames.indices {
            guard let p = filledPlates[i], let h = filledHands[i] else { continue }
            validIndices.append(i)
            validPlates.append(p)
            validHands.append(h)
        }
        guard validIndices.count >= 8 else { throw ResistanceAnalysisError.notEnoughFrames }

        let smoothedPlates = smoothPoints(validPlates, window: 5)
        let smoothedHands = smoothPoints(validHands, window: 5)
        let h0 = smoothedHands[0]
        let p0 = initialPlate

        var ySeries: [Double] = []
        var sSeries: [Double] = []
        ySeries.reserveCapacity(validIndices.count)
        sSeries.reserveCapacity(validIndices.count)

        for i in validIndices.indices {
            sSeries.append(distance(h0, smoothedHands[i]))
            ySeries.append(Double(smoothedPlates[i].y - p0.y))
        }

        return Signals(
            resistance: ySeries,
            progress: sSeries,
            frameIndex: validIndices,
            angle: Array(repeating: nil, count: validIndices.count),
            weightsPerFrame: smoothedPlates.map { [$0] },
            handsPerFrame: smoothedHands.map { Optional($0) },
            startResistance: 0,
            startAngleDeg: nil,
            startWeights: [initialPlate],
            startHand: h0,
            startJoint: nil,
            validFrameRatio: validRatio
        )
    }

    private static func analyzeLinkage(_ input: PhysicsInput) throws -> ResistanceAnalysisResult {
        guard let initPlate = input.initialWeights.first ?? input.frames.compactMap({ $0.weights.first ?? nil }).first else {
            throw ResistanceAnalysisError.missingAnchor(.weight)
        }
        let series = try linkageSignals(frames: input.frames, initialPlate: initPlate)
        let n = series.progress.count
        guard n >= 8 else { throw ResistanceAnalysisError.notEnoughFrames }

        let maxProg = series.progress.max() ?? 0
        guard maxProg > 1e-5 else { throw ResistanceAnalysisError.tooLittleMotion }

        let peaks = detectRepPeaks(series.progress, maxProgress: maxProg)
        let autoPeakTimes = peaks.map { input.frames[series.frameIndex[$0.index]].time }
        let reps = max(peaks.count, 1)

        var endProgress = median(peaks.map(\.value)) ?? maxProg
        var endSeriesIdx = peaks.min { abs($0.value - endProgress) < abs($1.value - endProgress) }?.index
            ?? (series.progress.indices.max { series.progress[$0] < series.progress[$1] } ?? 0)
        var endTime = input.frames[series.frameIndex[endSeriesIdx]].time

        if let manual = input.manualEnd {
            endSeriesIdx = series.frameIndex.indices.min {
                abs(input.frames[series.frameIndex[$0]].time - manual.time) <
                abs(input.frames[series.frameIndex[$1]].time - manual.time)
            } ?? endSeriesIdx
            endProgress = series.progress[endSeriesIdx]
            endTime = manual.time
        }

        guard endProgress > 1e-5 else { throw ResistanceAnalysisError.tooLittleMotion }

        let romAll = series.progress.map { min(100, max(0, $0 / endProgress * 100)) }

        // 只取发力段（s 递增）帧
        var concIndices: [Int] = [0]
        for i in 1..<n where series.progress[i] > series.progress[i - 1] + 1e-6 {
            concIndices.append(i)
        }
        if concIndices.count < 4 { concIndices = Array(0..<n) }

        let concROM = concIndices.map { romAll[$0] }
        let concS = concIndices.map { series.progress[$0] }
        let concY = concIndices.map { series.resistance[$0] }

        // 1) 自动找转轴 & 判断运动学类型
        let concPlates = concIndices.compactMap { series.weightsPerFrame[$0].first ?? nil }
        let concHands = concIndices.compactMap { series.handsPerFrame[$0] }
        let plateGuess = PivotFinder.fitCircle(concPlates)
        let handGuess = PivotFinder.fitCircle(concHands)
        let kinematics = PivotFinder.classify(plate: plateGuess, hand: handGuess)

        // 2) 能量守恒 dy/ds：21 桶 y(ROM) 和 s(ROM)，中间中心差分，两端用前/后 10%（兜底 15%）ROM 线性回归斜率
        let yNodes = resample(rom: concROM, values: concY)
        let sNodes = resample(rom: concROM, values: concS)
        let dsFallback = max(1e-6, endProgress / Double(nodeCount - 1))
        var dyDsNodes = Array(repeating: 0.0, count: nodeCount)

        for k in 1..<(nodeCount - 1) {
            let dsSpan = sNodes[k + 1] - sNodes[k - 1]
            let denom = dsSpan > 1e-6 ? dsSpan : (2 * dsFallback)
            dyDsNodes[k] = max(0, (yNodes[k + 1] - yNodes[k - 1]) / denom)
        }

        // 两端节点（0 和 20）：用前 / 后 15% ROM 内的线性回归求端点斜率
        dyDsNodes[0] = extrapolateEdgeSlope(nodes: dyDsNodes, indices: [1, 2, 3], targetROM: 0)
            ?? endpointSlope(rom: concROM, s: concS, y: concY, range: 0...15)
            ?? dyDsNodes[1]
        dyDsNodes[nodeCount - 1] = extrapolateEdgeSlope(nodes: dyDsNodes, indices: [nodeCount - 4, nodeCount - 3, nodeCount - 2], targetROM: 100)
            ?? endpointSlope(rom: concROM, s: concS, y: concY, range: 85...100)
            ?? dyDsNodes[nodeCount - 2]
        dyDsNodes[0] = max(0, dyDsNodes[0])
        dyDsNodes[nodeCount - 1] = max(0, dyDsNodes[nodeCount - 1])

        // 4 格示意图数据：手路线等分 4 格（5 个点）+ 每格挂片升高
        let linkagePath: [PlanePoint] = [0.0, 25.0, 50.0, 75.0, 100.0].compactMap { target in
            guard let best = concIndices.min(by: { abs(romAll[$0] - target) < abs(romAll[$1] - target) }),
                  let h = series.handsPerFrame[best] else { return nil }
            return PlanePoint(h)
        }
        let linkageStepRises: [Double] = [
            max(0, yNodes[5] - yNodes[0]),
            max(0, yNodes[10] - yNodes[5]),
            max(0, yNodes[15] - yNodes[10]),
            max(0, yNodes[20] - yNodes[15]),
        ]

        // 3) 按优先级选择算法：行李秤 > 四连杆 > 单转轴力臂（若有确认转轴）> dy/ds
        var chosenRaw = dyDsNodes
        var algorithmLabel = String(localized: "Plate lift ÷ hand travel")
        var camNote: String? = nil
        var usedFourBar = false

        if let fb = input.fourBar {
            let concFrameIndices = concIndices.map { series.frameIndex[$0] }
            var romByFrame = Array(repeating: 0.0, count: input.frames.count)
            for (k, fi) in series.frameIndex.enumerated() where fi < romByFrame.count {
                romByFrame[fi] = romAll[k]
            }
            let sol = FourBarSolver.solve(geometry: fb, frames: input.frames, concentricIndices: concFrameIndices, romPerFrame: romByFrame)
            if sol.fallbackNote == nil, sol.rawCurve.count == nodeCount {
                chosenRaw = sol.rawCurve
                algorithmLabel = String(localized: "Four-bar linkage model")
                usedFourBar = true
            } else {
                camNote = sol.fallbackNote
            }
        } else if let confirmedPivot = input.pivot ?? (kinematics == .singlePivot ? plateGuess?.cgCenter : nil),
                  kinematics == .singlePivot || input.pivot != nil {
            let leverValues: [Double] = concIndices.map { k in
                guard let w = series.weightsPerFrame[k].first ?? nil else { return 0 }
                return leverFactor(pivot: confirmedPivot, weight: w) ?? 0
            }
            chosenRaw = resample(rom: concROM, values: leverValues)
            algorithmLabel = String(localized: "Single-pivot moment arm")
        }

        // 4) 空杆自重合并
        var emptyBarNote = String(localized: "No empty bar recorded; result reflects plates only")
        let plateKg = input.plateLoadKg > 0 ? input.plateLoadKg : input.weightLoads.reduce(0, +)
        if let empty = input.emptyCurve, input.emptyBarKg > 0, plateKg > 0 {
            chosenRaw = ResistanceCalibration.mergeEmptyBar(
                plateCurve: chosenRaw,
                emptyCurve: empty,
                emptyBarKg: input.emptyBarKg,
                plateLoadKg: plateKg
            )
            emptyBarNote = String(localized: "Empty bar weight subtracted (includes \(WU.displayText(input.emptyBarKg)) \(WU.s) bar)")
        }

        // 5) 行李秤校准（优先级最高）
        var usedScaleReadings: [ScaleReading]? = nil
        let validScale = input.scaleReadings.filter { $0.loadKg > 0 }
        if validScale.count >= 2 {
            chosenRaw = ResistanceCalibration.applyScaleCalibration(videoCurve: chosenRaw, readings: validScale)
            algorithmLabel = String(localized: "Calibrated with luggage scale")
            usedScaleReadings = validScale.sorted { $0.romPercent < $1.romPercent }
        }

        let nodes = normalize(chosenRaw)
        let startPct = nodes[0]
        let endPct = nodes[nodeCount - 1]

        var result = buildResult(modality: .plateLinkage, nodes: nodes, muscle: input.muscleProfile,
                                 matchedMachineId: nil, camWarning: camNote,
                                 stability: input.trackingStability, reps: reps,
                                 startResistancePct: startPct, endResistancePct: endPct)
        result.startResistancePct = startPct
        result.endResistancePct = endPct
        result.startAngleDeg = nil
        result.endAngleDeg = nil
        result.rotationDeg = nil
        result.endTime = endTime
        result.endIsManual = input.manualEnd != nil
        result.autoPeakTimes = autoPeakTimes
        result.emptyBarNote = emptyBarNote
        result.algorithmLabel = algorithmLabel
        result.kinematics = kinematics
        result.guessedPivot = input.pivot.map {
            PivotGuess(center: PlanePoint($0), radius: plateGuess?.radius ?? distance($0, initPlate),
                       rmsError: plateGuess?.rmsError ?? 0, arcDeg: plateGuess?.arcDeg ?? 0)
        } ?? plateGuess
        result.scaleReadings = usedScaleReadings
        result.linkagePath = linkagePath
        result.linkageStepRises = linkageStepRises
        result.rawNodes = chosenRaw
        result.pivotPoint = (input.pivot ?? (kinematics == .singlePivot ? plateGuess?.cgCenter : nil)).map(PlanePoint.init)

        if let ref = input.shoulderToWristRef, ref > 1e-6 {
            result.handTravelRatio = endProgress / ref
        }

        // 动作太快提醒（四连杆静力学模型不受动作快慢影响）
        if !usedFourBar {
            result.speedWarning = detectSpeedWarning(
                frames: input.frames,
                frameIndex: series.frameIndex,
                progress: series.progress,
                peaks: peaks,
                plateY: series.resistance,
                shoulderToWristRef: input.shoulderToWristRef
            )
        }

        // 按用户自身四肢杠杆计算关节实际受力
        var romByFrame = Array(repeating: 0.0, count: input.frames.count)
        for (k, fi) in series.frameIndex.enumerated() where fi < romByFrame.count {
            romByFrame[fi] = romAll[k]
        }
        let endFrameIdx = series.frameIndex[min(max(0, endSeriesIdx), series.frameIndex.count - 1)]
        result.bodyLeverage = BodyLeverageAnalyzer.analyze(
            input: input,
            machineCurve: nodes,
            romPerFrame: romByFrame,
            endFrameIndex: endFrameIdx
        )

        // 起点 / 中段 / 终点 keyFrames（用归一化阻力百分比作 armPercent）
        let midK = romAll.indices.min { abs(romAll[$0] - 50) < abs(romAll[$1] - 50) } ?? 0
        let endK = min(max(0, endSeriesIdx), n - 1)
        func linkageKey(label: String, romTarget: Double, at k: Int, pct: Double) -> ResistanceKeyFrame {
            let ws = series.weightsPerFrame[k].compactMap { $0 }.map(PlanePoint.init)
            let h = series.handsPerFrame[k].map(PlanePoint.init)
            return ResistanceKeyFrame(label: label, romPercent: romTarget, armPercent: pct, angleDeg: nil, weights: ws, hand: h, joint: nil)
        }
        let keys = [
            linkageKey(label: String(localized: "Start"), romTarget: 0, at: 0, pct: nodes[0]),
            linkageKey(label: String(localized: "Mid"), romTarget: 50, at: midK, pct: nodes[10]),
            linkageKey(label: String(localized: "End"), romTarget: 100, at: endK, pct: nodes[nodeCount - 1])
        ]
        result.keyFrames = keys
        result.explanation = explain(modality: .plateLinkage, keys: keys, pattern: result.curvePattern, plates: 1, joint: nil)

        // 看不清 / 动得太少保护（不用 rotationDeg < 15°）
        let missingRatio = 1 - (input.validFrameRatio ?? series.validFrameRatio)
        let plateTotalRise = max(0, (series.resistance.max() ?? 0) - (series.resistance.min() ?? 0))
        if input.manualEnd == nil && missingRatio > maxMissingFrameRatio {
            result.curvePattern = .complex
            result.trackingQualityNote = String(localized: "Couldn't clearly see the plate or hand. Record again from a pure side angle.")
        } else if (result.handTravelRatio != nil && result.handTravelRatio! < 0.25) || plateTotalRise < 0.02 {
            result.curvePattern = .complex
            result.trackingQualityNote = String(localized: "Only minimal movement was detected. Record again from a pure side angle.")
        }

        return result
    }

    /// 动作太快提醒：发力段 < 0.8 秒 或 挂片竖直加速度峰值 > 0.3g
    static func detectSpeedWarning(
        frames: [TrackedFrame],
        frameIndex: [Int],
        progress: [Double],
        peaks: [(index: Int, value: Double)],
        plateY: [Double],
        shoulderToWristRef: Double?
    ) -> String? {
        let message = String(localized: "Rep speed was a bit fast, so plate momentum affected the curve. Slow down (1–2s per rep) and record again for better accuracy.")

        // 1) 发力段用时 < 0.8 秒
        let maxP = progress.max() ?? 0
        if maxP > 1e-6, !peaks.isEmpty {
            let lowThresh = maxP * 0.20
            var durations: [Double] = []
            for peak in peaks {
                var startIdx = 0
                var k = peak.index
                while k > 0 {
                    if progress[k] <= lowThresh {
                        startIdx = k
                        break
                    }
                    k -= 1
                }
                let dt = frames[frameIndex[peak.index]].time - frames[frameIndex[startIdx]].time
                if dt > 0.05 { durations.append(dt) }
            }
            if let medDur = median(durations), medDur < 0.8 {
                return message
            }
        }

        // 2) 挂片竖直加速度峰值 > 0.3g（用肩到腕 ≈ 0.60m 作比例尺）
        if plateY.count >= 5 {
            let metersPerUnit = (shoulderToWristRef != nil && shoulderToWristRef! > 1e-4)
                ? (0.60 / shoulderToWristRef!)
                : 1.5
            let ys = movingAverage(plateY, window: 3)
            var peakAcc = 0.0
            for i in 1..<(ys.count - 1) {
                let t0 = frames[frameIndex[i - 1]].time
                let t1 = frames[frameIndex[i]].time
                let t2 = frames[frameIndex[i + 1]].time
                let dt1 = t1 - t0, dt2 = t2 - t1
                guard dt1 > 1e-3, dt2 > 1e-3 else { continue }
                let v1 = (ys[i] - ys[i - 1]) / dt1
                let v2 = (ys[i + 1] - ys[i]) / dt2
                let accUnits = abs((v2 - v1) / (0.5 * (dt1 + dt2)))
                let accMps2 = accUnits * metersPerUnit
                if accMps2 > peakAcc { peakAcc = accMps2 }
            }
            if peakAcc > 0.3 * 9.81 {
                return message
            }
        }
        return nil
    }

    private static func smoothPoints(_ pts: [CGPoint], window: Int) -> [CGPoint] {
        let xs = movingAverage(pts.map { Double($0.x) }, window: window)
        let ys = movingAverage(pts.map { Double($0.y) }, window: window)
        return zip(xs, ys).map { CGPoint(x: $0, y: $1) }
    }

    /// 对指定 ROM 范围内的 (s, y) 做最小二乘线性回归求斜率 dy/ds
    private static func endpointSlope(rom: [Double], s: [Double], y: [Double], range: ClosedRange<Double>) -> Double? {
        var xs: [Double] = [], ys: [Double] = []
        for i in rom.indices where range.contains(rom[i]) {
            xs.append(s[i]); ys.append(y[i])
        }
        guard xs.count >= 2 else { return nil }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for i in xs.indices {
            let dx = xs[i] - mx
            num += dx * (ys[i] - my)
            den += dx * dx
        }
        guard den > 1e-10 else { return nil }
        return num / den
    }

    private static func extrapolateEdgeSlope(nodes: [Double], indices: [Int], targetROM: Double) -> Double? {
        let valid = indices.filter { $0 >= 0 && $0 < nodes.count }
        guard valid.count >= 2 else { return nil }
        let n = Double(valid.count)
        let xs = valid.map { Double($0) * 5.0 }
        let ys = valid.map { nodes[$0] }
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for i in valid.indices {
            let dx = xs[i] - mx
            num += dx * (ys[i] - my)
            den += dx * dx
        }
        guard den > 1e-10 else { return my }
        let slope = num / den
        return max(0, my + slope * (targetROM - mx))
    }

    /// 从 a 指向 b 的线和水平线的夹角（度，向上为正，-90...90）
    static func horizonAngle(from a: CGPoint, to b: CGPoint) -> Double {
        atan2(Double(b.y - a.y), abs(Double(b.x - a.x))) * 180 / .pi
    }

    /// 绳索：手臂（关节→手）和绳子（手→滑轮）的夹角（度，0...180）
    static func cableAngle(joint j: CGPoint, hand h: CGPoint, pulley c: CGPoint) -> Double? {
        let ax = Double(h.x - j.x), ay = Double(h.y - j.y), bx = Double(c.x - h.x), by = Double(c.y - h.y)
        let la = hypot(ax, ay), lb = hypot(bx, by)
        guard la > 1e-6, lb > 1e-6 else { return nil }
        return acos(max(-1, min(1, (ax * bx + ay * by) / (la * lb)))) * 180 / .pi
    }

    // MARK: - 信号处理

    /// 居中移动平均，两端窗口自动缩小
    static func movingAverage(_ v: [Double], window: Int) -> [Double] {
        guard window > 1, v.count > 2 else { return v }
        let half = window / 2
        return v.indices.map { i in
            let a = max(0, i - half), b = min(v.count - 1, i + half)
            return v[a...b].reduce(0, +) / Double(b - a + 1)
        }
    }

    /// 按 ROM 把所有帧分到 21 个节点（每个节点 ±2.5%），取中位数；空节点线性插值
    static func resample(rom: [Double], values: [Double]) -> [Double] {
        var buckets = Array(repeating: [Double](), count: nodeCount)
        for (x, v) in zip(rom, values) {
            let k = min(nodeCount - 1, max(0, Int((x / 5).rounded())))
            buckets[k].append(v)
        }
        let raw: [Double?] = buckets.map { median($0) }
        return fillGaps(raw)
    }

    static func fillGaps(_ raw: [Double?]) -> [Double] {
        let known = raw.enumerated().compactMap { i, v in v.map { (i, $0) } }
        guard let first = known.first, let last = known.last else { return Array(repeating: 0, count: raw.count) }
        return raw.indices.map { i in
            if let v = raw[i] { return v }
            if i < first.0 { return first.1 }
            if i > last.0 { return last.1 }
            let l = known.last { $0.0 < i }!, r = known.first { $0.0 > i }!
            let t = Double(i - l.0) / Double(r.0 - l.0)
            return l.1 + (r.1 - l.1) * t
        }
    }

    /// 最大值归一到 100
    static func normalize(_ v: [Double]) -> [Double] {
        guard let m = v.max(), m > 1e-9 else { return v.map { _ in 0 } }
        return v.map { max(0, $0 / m * 100) }
    }

    /// 任意长度曲线线性插值成 21 点
    static func fit21(_ v: [Double]) -> [Double] {
        guard v.count != nodeCount else { return v }
        guard v.count > 1 else { return Array(repeating: v.first ?? 0, count: nodeCount) }
        return (0..<nodeCount).map { k in
            let x = Double(k) / Double(nodeCount - 1) * Double(v.count - 1)
            let i = min(v.count - 2, Int(x))
            return v[i] + (v[i + 1] - v[i]) * (x - Double(i))
        }
    }

    /// 数完整行程：ROM 在 25% 以下和 75% 以上之间来回一次算一次
    static func countStrokes(_ rom: [Double]) -> Int {
        var state = 0, ups = 0
        for x in rom {
            if x <= 25 {
                state = -1
            } else if x >= 75 {
                if state == -1 { ups += 1 }
                state = 1
            }
        }
        return max(ups, rom.isEmpty ? 0 : 1)
    }

    // MARK: - 形态分类

    struct Classification: Equatable {
        var pattern: CurvePattern
        var peakRomPercent: Int
        var dropoffPercent: Double
    }

    static func classify(_ input: [Double]) -> Classification {
        let n = normalize(fit21(input))
        let peakIdx = n.indices.max { n[$0] < n[$1] } ?? 0
        let peakRom = peakIdx * 5
        let dropoff = 100 - (n.min() ?? 100)
        if dropoff < 8 { return Classification(pattern: .flat, peakRomPercent: peakRom, dropoffPercent: dropoff) }

        let start = mean(n[0...4]), end = mean(n[16...20]), mid = mean(n[7...13])
        let pattern: CurvePattern
        if peakRom <= 25 && start > end + 6 {
            pattern = .descending
        } else if peakRom >= 75 && end > start + 6 {
            pattern = .ascending
        } else if peakRom >= 25 && peakRom <= 75 && mid > max(start, end) + 4 {
            pattern = .bellShaped
        } else {
            pattern = .complex
        }
        return Classification(pattern: pattern, peakRomPercent: peakRom, dropoffPercent: dropoff)
    }

    // MARK: - 肌群发力曲线（长度-张力关系，0% = 拉长位）

    static func muscleCurve(_ kind: MuscleProfileKind) -> [Double] {
        func gauss(_ base: Double, _ center: Double, _ width: Double) -> (Double) -> Double {
            { x in base + (100 - base) * exp(-pow((x - center) / width, 2)) }
        }
        let f: (Double) -> Double
        switch kind {
        case .backRow: f = { 100 - 45 * $0 }
        case .chestPress: f = gauss(60, 0.35, 0.35)
        case .chestFly: f = { 100 - 50 * $0 }
        case .bicepsCurl: f = gauss(55, 0.5, 0.3)
        case .tricepsExtension: f = gauss(60, 0.3, 0.35)
        case .shoulderRaise: f = gauss(50, 0.35, 0.35)
        case .quadExtension: f = gauss(55, 0.4, 0.35)
        case .hamstringCurl: f = { 100 - 50 * $0 }
        case .squatPress: f = { 55 + 45 * $0 }
        }
        return normalize((0..<nodeCount).map { f(Double($0) / Double(nodeCount - 1)) })
    }

    struct MuscleComparison: Equatable {
        var lengthenedMatch: Double     // 0...100
        var peakWarning: String?
    }

    /// 拉长位（0~30%）匹配度 + 顶峰位（75~100%）发虚 / 过载
    static func compare(resistance r: [Double], muscle m: [Double]) -> MuscleComparison {
        let gap = (0...6).map { abs(r[$0] - m[$0]) }
        let match = min(100, max(0, 100 - mean(gap[...])))
        let peakDiff = mean(r[15...20]) - mean(m[15...20])
        var warning: String?
        if peakDiff > 15 {
            warning = String(localized: "Peak overload: resistance exceeds muscle strength near lockout, making full reps hard without momentum")
        } else if peakDiff < -20 {
            warning = String(localized: "Weak peak: almost no resistance near lockout, leaving peak contraction under-stimulated")
        }
        return MuscleComparison(lengthenedMatch: match, peakWarning: warning)
    }

    // MARK: - 组装结果

    static func buildResult(modality: EquipmentModality, nodes: [Double], muscle: MuscleProfileKind?,
                            muscleCurveOverride: [Double]? = nil, matchedMachineId: String?,
                            camWarning: String?, stability: Double?, reps: Int?,
                            startResistancePct: Double? = nil, endResistancePct: Double? = nil) -> ResistanceAnalysisResult {
        let c = classify(nodes)
        let m: [Double]? = muscleCurveOverride.map { normalize($0) } ?? muscle.map(muscleCurve)
        let points = (0..<nodeCount).map { k in
            ResistancePoint(romPercent: romNodes[k], resistancePct: nodes[k], muscleForcePct: m?[k])
        }
        let cmp = m.map { compare(resistance: nodes, muscle: $0) }
        return ResistanceAnalysisResult(
            modality: modality, curvePattern: c.pattern, peakRomPercent: c.peakRomPercent,
            dropoffPercent: c.dropoffPercent, points: points, matchedMachineId: matchedMachineId,
            camWarning: camWarning,
            coachingSummary: summary(c, comparison: cmp, stability: stability,
                                     startPct: startResistancePct ?? nodes.first,
                                     endPct: endResistancePct ?? nodes.last),
            lengthenedMatch: cmp?.lengthenedMatch, peakWarning: cmp?.peakWarning,
            trackingStability: stability, reps: reps)
    }

    static func summary(_ c: Classification, comparison: MuscleComparison?, stability: Double?,
                        startPct: Double? = nil, endPct: Double? = nil) -> String {
        var parts: [String] = []
        if let sp = startPct, let ep = endPct {
            let s = Int(sp.rounded()), e = Int(ep.rounded())
            let diff = e - s
            if abs(diff) <= 3 {
                parts.append(String(localized: "Resistance starts at \(s)% and ends at \(e)%, staying nearly the same."))
            } else if diff > 0 {
                parts.append(String(localized: "Resistance starts at \(s)% and ends at \(e)%, \(diff)% heavier at the end."))
            } else {
                parts.append(String(localized: "Resistance starts at \(s)% and ends at \(e)%, \(-diff)% lighter at the end."))
            }
        }
        let drop = Int(c.dropoffPercent.rounded())
        switch c.pattern {
        case .descending:
            parts.append(String(localized: "Heaviest in the stretched position and drops \(drop)% by the lightest point — great for hypertrophy."))
        case .ascending:
            parts.append(String(localized: "Gets heavier as you go, peaking at \(c.peakRomPercent)% ROM. Lighter in the stretch — pair with a stretch-biased exercise."))
        case .bellShaped:
            parts.append(String(localized: "Heaviest in the mid-range (around \(c.peakRomPercent)% ROM) and lighter at both ends, closely matching most muscles."))
        case .flat:
            parts.append(String(localized: "Resistance stays nearly constant from start to finish (< 8% variation)."))
        case .complex:
            parts.append(String(localized: "Resistance fluctuates, peaking at \(c.peakRomPercent)% ROM. Try filming from another angle to confirm."))
        }
        if let cmp = comparison {
            let s = Int(cmp.lengthenedMatch.rounded())
            parts.append(s >= 80
                ? String(localized: "Strong lengthened-position match (\(s) pts).")
                : s >= 60
                    ? String(localized: "Moderate lengthened-position match (\(s) pts).")
                    : String(localized: "Weak lengthened-position match (\(s) pts) — resistance is too light where the muscle is strongest."))
            if let w = cmp.peakWarning { parts.append(w + (AppLang.isChinese ? "。" : ".")) }
        }
        if let st = stability, st < 0.7 {
            let pct = Int(st * 100)
            parts.append(String(localized: "Only \(pct)% of frames were tracked clearly; use this result as a rough reference."))
        }
        return parts.joined(separator: " ")
    }

    // MARK: - 小工具

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(Double(a.x - b.x), Double(a.y - b.y))
    }

    static func mean<C: Collection>(_ v: C) -> Double where C.Element == Double {
        v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count)
    }

    static func median(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }
}

/// 器械识别的共用常量（识别服务在 Phase 2 实现）
enum EquipmentRecognition {
    /// 低于这个把握就让用户手动选
    static let confidenceThreshold = 0.75
}

/// 本地器械曲线库（MachinePhysicsProfiles.json）
struct MachineProfileLibrary {
    var profiles: [MachineProfile]

    static let fileName = "MachinePhysicsProfiles"

    static func load(bundle: Bundle = .main) -> MachineProfileLibrary {
        guard let url = bundle.url(forResource: fileName, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return MachineProfileLibrary(profiles: []) }
        return (try? decode(data)) ?? MachineProfileLibrary(profiles: [])
    }

    static func decode(_ data: Data) throws -> MachineProfileLibrary {
        MachineProfileLibrary(profiles: try JSONDecoder().decode([MachineProfile].self, from: data))
    }

    func profile(id: String) -> MachineProfile? {
        profiles.first { $0.id == id }
    }

    /// 识别模型的类别名或动作名 → 器械（id、中文名、英文显示名、别名都能对上）
    func match(_ label: String) -> MachineProfile? {
        let l = label.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty else { return nil }
        let lower = l.lowercased()
        return profiles.first { $0.id == l || $0.name == l || $0.aliases.contains(l) || $0.displayName.lowercased() == lower }
            ?? profiles.first { p in
                l.contains(p.name)
                || lower.contains(p.displayName.lowercased())
                || p.aliases.contains { !$0.isEmpty && l.contains($0) }
            }
    }
}
