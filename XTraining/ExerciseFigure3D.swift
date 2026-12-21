import SwiftUI
import SceneKit
import UIKit

// MARK: - 动作库 3D 小人
// 每个动作只存「起点 A / 终点 B」两个姿势（ExerciseMotion.json），手脚位置用反向运动学（IK）自动算。
// 小人和器械都是 App 自己用几何体拼的，不用外部素材；主练肌肉用强调色。
// 坐标：Y 朝上，小人面朝 +Z，左手在 +X；单位米。

struct MotionTarget: Decodable {
    var world: [Double]?
    var chest: [Double]?
    var root: [Double]?
}

struct MotionPose: Decodable {
    var P: [Double]
    var R: [Double]
    var S: [Double]
    var hands: MotionTarget
    var handsR: MotionTarget?
    var elbowPole: [Double]
    var elbowPoleR: [Double]?
    var kneePole: [Double]
    var kneePoleR: [Double]?
    var feet: [Double]?
    var ankles: [[Double]]?
    var feetFlat: Bool?
    var footDir: [Double]?
    var footDirR: [Double]?
}

struct MotionProp: Decodable {
    var t: String
    var at: String?
    var pos: [Double]?
    var size: [Double]?
    var rot: [Double]?
    var from: [Double]?
    var toPoint: [Double]?
    var toAnchor: String?
    var r: Double?
    var m: String?
    var axis: String?
    var plates: Bool?
    var len: Double?
    var pivot: [Double]?

    enum CodingKeys: String, CodingKey { case t, at, pos, size, rot, from, to, r, m, axis, plates, len, pivot }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = try c.decode(String.self, forKey: .t)
        at = try c.decodeIfPresent(String.self, forKey: .at)
        pos = try c.decodeIfPresent([Double].self, forKey: .pos)
        size = try c.decodeIfPresent([Double].self, forKey: .size)
        rot = try c.decodeIfPresent([Double].self, forKey: .rot)
        from = try c.decodeIfPresent([Double].self, forKey: .from)
        if let p = try? c.decodeIfPresent([Double].self, forKey: .to) { toPoint = p } else { toAnchor = try? c.decodeIfPresent(String.self, forKey: .to) }
        r = try c.decodeIfPresent(Double.self, forKey: .r)
        m = try c.decodeIfPresent(String.self, forKey: .m)
        axis = try c.decodeIfPresent(String.self, forKey: .axis)
        plates = try c.decodeIfPresent(Bool.self, forKey: .plates)
        len = try c.decodeIfPresent(Double.self, forKey: .len)
        pivot = try c.decodeIfPresent([Double].self, forKey: .pivot)
    }
}

struct ExerciseMotion: Decodable {
    var key: String
    var name: String
    var az: Double
    var el: Double
    var muscles: [String]
    var props: [MotionProp]
    var A: MotionPose
    var B: MotionPose
    var noFloor: Bool?
}

enum ExerciseMotionLib {
    static let all: [ExerciseMotion] = {
        guard let u = Bundle.main.url(forResource: "ExerciseMotion", withExtension: "json"),
              let d = try? Data(contentsOf: u),
              let xs = try? JSONDecoder().decode([ExerciseMotion].self, from: d) else { return [] }
        return xs
    }()
    static let byName: [String: ExerciseMotion] = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    static func motion(for ex: LibEx) -> ExerciseMotion? { byName[ex.name] }
}

// MARK: - 小工具

private typealias V3 = SIMD3<Float>
private let DEG: Float = .pi / 180
private func v(_ a: [Double], _ mirrorX: Float = 1) -> V3 {
    V3(Float(a.count > 0 ? a[0] : 0) * mirrorX, Float(a.count > 1 ? a[1] : 0), Float(a.count > 2 ? a[2] : 0))
}
private func euler(_ a: [Double]) -> simd_quatf {
    let qx = simd_quatf(angle: Float(a[0]) * DEG, axis: V3(1, 0, 0))
    let qy = simd_quatf(angle: Float(a.count > 1 ? a[1] : 0) * DEG, axis: V3(0, 1, 0))
    let qz = simd_quatf(angle: Float(a.count > 2 ? a[2] : 0) * DEG, axis: V3(0, 0, 1))
    return qx * qy * qz
}
private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
private func lerp(_ a: [Double], _ b: [Double], _ t: Double) -> [Double] { zip(a, b).map { lerp($0, $1, t) } }
private func lerp(_ a: [Double]?, _ b: [Double]?, _ t: Double) -> [Double]? {
    guard let a else { return nil }
    guard let b else { return a }
    return lerp(a, b, t)
}
private func lerp(_ a: MotionTarget, _ b: MotionTarget, _ t: Double) -> MotionTarget {
    MotionTarget(world: lerp(a.world, b.world, t), chest: lerp(a.chest, b.chest, t), root: lerp(a.root, b.root, t))
}
private func lerpPose(_ a: MotionPose, _ b: MotionPose, _ t: Double) -> MotionPose {
    var o = a
    o.P = lerp(a.P, b.P, t); o.R = lerp(a.R, b.R, t); o.S = lerp(a.S, b.S, t)
    o.hands = lerp(a.hands, b.hands, t)
    if let ha = a.handsR, let hb = b.handsR { o.handsR = lerp(ha, hb, t) }
    o.elbowPole = lerp(a.elbowPole, b.elbowPole, t)
    o.elbowPoleR = lerp(a.elbowPoleR, b.elbowPoleR, t)
    o.kneePole = lerp(a.kneePole, b.kneePole, t)
    o.kneePoleR = lerp(a.kneePoleR, b.kneePoleR, t)
    o.feet = lerp(a.feet, b.feet, t)
    if let aa = a.ankles, let bb = b.ankles { o.ankles = zip(aa, bb).map { lerp($0, $1, t) } }
    o.footDir = lerp(a.footDir, b.footDir, t)
    o.footDirR = lerp(a.footDirR, b.footDirR, t)
    return o
}
/// 两节骨头的 IK：从 S 伸向 T，长度 a、b，关节往 pole 方向弯
private func ik(_ S: V3, _ T: V3, _ a: Float, _ b: Float, _ pole: V3) -> (V3, V3) {
    let d = T - S
    let L = max(simd_length(d), 1e-4)
    let Lc = min(L, a + b - 1e-3)
    let dir = d / L
    let x = (a * a - b * b + Lc * Lc) / (2 * Lc)
    let h = sqrt(max(0, a * a - x * x))
    var p = pole - dir * simd_dot(pole, dir)
    p = simd_length(p) < 1e-4 ? V3(0, 0, 1) : simd_normalize(p)
    return (S + dir * x + p * h, S + dir * Lc)
}

// MARK: - 渲染：节点池，每帧只改位置/大小，不重新建节点

final class ExerciseRig {
    let scene = SCNScene()
    let camera = SCNNode()
    let motion: ExerciseMotion
    private let content = SCNNode()
    private var pool: [String: [SCNNode]] = [:]
    private var used: [String: Int] = [:]
    private var bbMin = V3(repeating: .greatestFiniteMagnitude)
    private var bbMax = V3(repeating: -.greatestFiniteMagnitude)
    private var tracking = false
    private(set) var center = V3(0, 1, 0)
    private(set) var radius: Float = 1

    private let skin: SCNMaterial
    private let acc: SCNMaterial
    private let iron: SCNMaterial
    private let steel: SCNMaterial
    private let pad: SCNMaterial

    private static func mat(_ c: UIColor, spec: CGFloat = 0.12, shin: CGFloat = 0.25, emission: UIColor? = nil) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = c
        m.specular.contents = UIColor(white: spec, alpha: 1)
        m.shininess = shin
        if let e = emission { m.emission.contents = e }
        return m
    }

    init(motion: ExerciseMotion, dark: Bool, accent: UIColor) {
        self.motion = motion
        skin = Self.mat(dark ? UIColor(white: 0.62, alpha: 1) : UIColor(red: 0.90, green: 0.88, blue: 0.86, alpha: 1))
        acc = Self.mat(accent, spec: 0.18, emission: accent.withAlphaComponent(dark ? 0.18 : 0.06))
        iron = Self.mat(UIColor(white: dark ? 0.22 : 0.17, alpha: 1), spec: 0.35, shin: 0.5)
        steel = Self.mat(UIColor(white: 0.74, alpha: 1), spec: 0.8, shin: 0.8)
        pad = Self.mat(UIColor(white: dark ? 0.17 : 0.23, alpha: 1), spec: 0.05)
        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(content)

        // 灯光：环境光 + 顶光（带软阴影）+ 背后轮廓光
        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient
        amb.light?.color = UIColor(white: dark ? 0.42 : 0.55, alpha: 1)
        scene.rootNode.addChildNode(amb)
        let key = SCNNode(); key.light = SCNLight(); key.light?.type = .directional
        key.light?.color = UIColor(white: dark ? 0.85 : 0.75, alpha: 1)
        key.light?.castsShadow = true
        key.light?.shadowMode = .deferred
        key.light?.shadowRadius = 8
        key.light?.shadowSampleCount = 16
        key.light?.shadowColor = UIColor(white: 0, alpha: dark ? 0.5 : 0.18)
        key.light?.orthographicScale = 3
        key.light?.shadowMapSize = CGSize(width: 1024, height: 1024)
        key.simdPosition = V3(2.5, 5, 3.5)
        key.simdLook(at: V3(0, 0.8, 0))
        scene.rootNode.addChildNode(key)
        let rim = SCNNode(); rim.light = SCNLight(); rim.light?.type = .directional
        rim.light?.color = dark ? UIColor(red: 1, green: 0.86, blue: 0.9, alpha: 0.55) : UIColor(white: 0.3, alpha: 1)
        rim.simdPosition = V3(-3, 2.5, -3); rim.simdLook(at: V3(0, 0.8, 0))
        scene.rootNode.addChildNode(rim)
        if motion.noFloor != true {
            let floor = SCNNode(geometry: SCNPlane(width: 3.2, height: 3.2))
            let fm = SCNMaterial(); fm.lightingModel = .shadowOnly; fm.diffuse.contents = UIColor.white
            floor.geometry?.materials = [fm]
            floor.eulerAngles.x = -.pi / 2
            scene.rootNode.addChildNode(floor)
        }

        let cam = SCNCamera()
        cam.fieldOfView = 26
        cam.zNear = 0.05; cam.zFar = 40
        camera.camera = cam
        scene.rootNode.addChildNode(camera)

        // 取景：起点和终点两个姿势合起来的范围，动起来时镜头不跳
        tracking = true
        draw(t: 0); draw(t: 1)
        tracking = false
        center = (bbMin + bbMax) / 2
        let size = bbMax - bbMin
        radius = max(size.x, max(size.y, size.z)) * 0.62
        setView(azimuth: Float(motion.az), elevation: Float(motion.el))
        draw(t: 0)
    }

    var defaultDistance: Float { radius / sin(13 * DEG) }

    func setView(azimuth az: Float, elevation el: Float, zoom: Float = 1) {
        let d = defaultDistance * zoom
        let a = az * DEG, e = el * DEG
        camera.simdPosition = center + V3(d * sin(a) * cos(e), d * sin(e), d * cos(a) * cos(e))
        camera.simdLook(at: center)
    }

    // ---- 节点池 ----
    private func node(_ kind: String, make: () -> SCNGeometry) -> SCNNode {
        let i = used[kind, default: 0]
        used[kind] = i + 1
        var arr = pool[kind, default: []]
        if i < arr.count { arr[i].isHidden = false; return arr[i] }
        let n = SCNNode(geometry: make())
        n.castsShadow = true
        content.addChildNode(n)
        arr.append(n); pool[kind] = arr
        return n
    }
    private func track(_ p: V3, _ r: Float) {
        guard tracking else { return }
        bbMin = simd_min(bbMin, p - V3(repeating: r)); bbMax = simd_max(bbMax, p + V3(repeating: r))
    }
    private func ball(_ p: V3, _ r: Float, _ m: SCNMaterial, scale: V3 = V3(1, 1, 1), q: simd_quatf? = nil) {
        let n = node("ball") { SCNSphere(radius: 1) }
        (n.geometry as? SCNSphere)?.radius = CGFloat(r)
        n.geometry?.materials = [m]
        n.simdPosition = p; n.simdScale = scale
        n.simdOrientation = q ?? simd_quatf(angle: 0, axis: V3(0, 1, 0))
        track(p, r * max(scale.x, max(scale.y, scale.z)))
    }
    private func orient(_ n: SCNNode, _ a: V3, _ b: V3) {
        let d = b - a
        let L = simd_length(d)
        n.simdPosition = a + d * 0.5
        n.simdScale = V3(1, 1, 1)
        n.simdOrientation = L > 1e-5 ? simd_quatf(from: V3(0, 1, 0), to: d / L) : simd_quatf(angle: 0, axis: V3(0, 1, 0))
    }
    private func limb(_ a: V3, _ b: V3, _ ra: Float, _ rb: Float, _ m: SCNMaterial) {
        let n = node("cone") { SCNCone(topRadius: 1, bottomRadius: 1, height: 1) }
        if let g = n.geometry as? SCNCone {
            g.topRadius = CGFloat(rb); g.bottomRadius = CGFloat(ra); g.height = CGFloat(simd_length(b - a))
        }
        n.geometry?.materials = [m]
        orient(n, a, b)
        ball(a, ra, m); ball(b, rb, m)
    }
    private func cyl(_ a: V3, _ b: V3, _ r: Float, _ m: SCNMaterial, sides: Int = 24, shadow: Bool = true) {
        let kind = "cyl\(sides)"
        let n = node(kind) { let c = SCNCylinder(radius: 1, height: 1); c.radialSegmentCount = sides; return c }
        if let g = n.geometry as? SCNCylinder { g.radius = CGFloat(r); g.height = CGFloat(simd_length(b - a)) }
        n.geometry?.materials = [m]
        n.castsShadow = shadow
        orient(n, a, b)
        track(a, r); track(b, r)
    }
    private func box(_ size: [Double], _ p: V3, _ rot: [Double]?, _ m: SCNMaterial) {
        let n = node("box") { SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0.01) }
        if let g = n.geometry as? SCNBox {
            g.width = CGFloat(size[0]); g.height = CGFloat(size[1]); g.length = CGFloat(size[2])
            g.chamferRadius = CGFloat(min(0.015, min(size[0], min(size[1], size[2])) / 3))
        }
        n.geometry?.materials = [m]
        n.simdPosition = p; n.simdScale = V3(1, 1, 1)
        n.simdOrientation = rot.map(euler) ?? simd_quatf(angle: 0, axis: V3(0, 1, 0))
        track(p, Float(max(size[0], max(size[1], size[2]))) / 2)
    }

    // ---- 画一帧：t 在 0（起点）到 1（终点）之间 ----
    func draw(t: Double) {
        used = [:]
        let pose = lerpPose(motion.A, motion.B, t)
        let anchors = figure(pose)
        props(anchors)
        for (k, arr) in pool { let u = used[k, default: 0]; for i in u..<arr.count { arr[i].isHidden = true } }
    }

    private let UA: Float = 0.31, FA: Float = 0.35, TH: Float = 0.45, SH: Float = 0.43

    private func figure(_ pose: MotionPose) -> [String: V3] {
        let mus = Set(motion.muscles)
        let M: (String) -> SCNMaterial = { mus.contains($0) ? self.acc : self.skin }
        let P = v(pose.P)
        let rootQ = euler(pose.R)
        let spineQ = rootQ * euler(pose.S)
        let R: (V3) -> V3 = { rootQ.act($0) + P }
        let base = R(V3(0, 0.05, 0))
        let C: (V3) -> V3 = { spineQ.act($0) + base }

        // 躯干
        ball(P, 0.165, skin, scale: V3(1, 0.72, 0.75), q: rootQ)
        ball(C(V3(0, 0.13, 0.005)), 0.15, M("abs"), scale: V3(0.95, 1.05, 0.72), q: spineQ)
        ball(C(V3(0, 0.33, 0)), 0.18, skin, scale: V3(1.08, 0.95, 0.68), q: spineQ)
        if mus.contains("pecs") { for s: Float in [1, -1] { ball(C(V3(0.075 * s, 0.36, 0.085)), 0.085, acc, scale: V3(1.05, 0.7, 0.45), q: spineQ) } }
        if mus.contains("lats") { for s: Float in [1, -1] { ball(C(V3(0.105 * s, 0.28, -0.07)), 0.10, acc, scale: V3(0.75, 1.35, 0.5), q: spineQ) } }
        if mus.contains("lowback") { ball(C(V3(0, 0.12, -0.07)), 0.09, acc, scale: V3(1.1, 1.1, 0.45), q: spineQ) }
        if mus.contains("glutes") { for s: Float in [1, -1] { ball(R(V3(0.07 * s, -0.04, -0.07)), 0.09, acc, scale: V3(1, 1, 0.7), q: rootQ) } }
        // 头颈
        limb(C(V3(0, 0.47, -0.005)), C(V3(0, 0.56, 0.01)), 0.052, 0.048, skin)
        ball(C(V3(0, 0.665, 0.02)), 0.1, skin, scale: V3(0.92, 1.12, 1.02), q: spineQ)

        var out: [String: V3] = [:]
        // 手臂
        let armMat = (mus.contains("biceps") || mus.contains("triceps")) ? acc : skin
        for s: Float in [1, -1] {
            let useR = s < 0 && pose.handsR != nil
            let hs = useR ? pose.handsR! : pose.hands
            let m: Float = useR ? 1 : s
            let Sh = C(V3(0.195 * s, 0.445, -0.01))
            let Tg: V3
            if let w = hs.world { Tg = v(w, m) } else if let c = hs.chest { Tg = C(v(c, m)) } else { Tg = R(v(hs.root ?? [0.25, -0.3, 0], m)) }
            let ep: V3 = (s < 0 && pose.elbowPoleR != nil) ? v(pose.elbowPoleR!) : v(pose.elbowPole, s)
            let (E, Hd) = ik(Sh, Tg, UA, FA, ep)
            ball(Sh, 0.07, M("delts"))
            limb(Sh, E, 0.058, 0.044, armMat)
            let wrist = E + (Hd - E) * 0.84
            limb(E, wrist, 0.044, 0.03, skin)
            ball(Hd, 0.042, skin, scale: V3(1, 1.15, 0.8))
            out[s > 0 ? "handL" : "handR"] = Hd
        }
        // 腿
        let fwdBody = rootQ.act(V3(0, 0, 1))
        let legMat = (mus.contains("quads") || mus.contains("hams")) ? acc : skin
        for s: Float in [1, -1] {
            let Hp = R(V3(0.092 * s, -0.05, 0))
            var A: V3, flat = false, yaw: Float = 0, pitch: Float = 0
            if let f = pose.feet {
                A = V3(Float(f[0]) * s, Float(f.count > 3 ? f[3] : 0.085), Float(f[1]))
                yaw = Float(f[2]) * s; pitch = Float(f.count > 4 ? f[4] : 0); flat = true
            } else {
                let a = pose.ankles ?? [[0.1, 0.085, 0], [-0.1, 0.085, 0]]
                A = v(a[s > 0 ? 0 : 1]); yaw = 4 * s; flat = pose.feetFlat ?? false
            }
            let kp: V3 = (s < 0 && pose.kneePoleR != nil) ? v(pose.kneePoleR!) : v(pose.kneePole, s)
            let (K, An) = ik(Hp, A, TH, SH, kp)
            limb(Hp, K, 0.085, 0.056, legMat)
            limb(K, An, 0.054, 0.036, M("calves"))
            var fwd: V3
            let fd = (s < 0 && pose.footDirR != nil) ? pose.footDirR : pose.footDir
            if let fd { fwd = simd_normalize(v(fd)) }
            else if flat { fwd = V3(sin(yaw * DEG) * cos(pitch * DEG), -sin(pitch * DEG), cos(yaw * DEG) * cos(pitch * DEG)) }
            else {
                let shin = simd_normalize(An - K)
                fwd = fwdBody - shin * simd_dot(fwdBody, shin)
                fwd = simd_length(fwd) < 1e-3 ? V3(0, 0, 1) : simd_normalize(fwd)
            }
            var heel = An - fwd * 0.03 + V3(0, -0.035, 0)
            var toe = An + fwd * 0.15 + V3(0, -0.05, 0)
            if !flat { toe = An + fwd * 0.16; heel = An - fwd * 0.03 }
            limb(heel, toe, 0.04, 0.032, skin)
            out[s > 0 ? "ankleL" : "ankleR"] = An
        }
        out["hands"] = (out["handL"]! + out["handR"]!) / 2
        out["ankles"] = (out["ankleL"]! + out["ankleR"]!) / 2
        return out
    }

    private func material(_ name: String?, _ fallback: SCNMaterial) -> SCNMaterial {
        switch name { case "pad": return pad; case "iron": return iron; case "steel": return steel; default: return fallback }
    }

    private func barbell(_ mid: V3, plates: Bool, len: Float) {
        cyl(mid - V3(len / 2, 0, 0), mid + V3(len / 2, 0, 0), 0.014, steel, sides: 16)
        guard plates, len >= 1.5 else { return }
        for s: Float in [1, -1] {
            for (dx, r, w) in [(Float(0.72), Float(0.225), Float(0.05)), (0.775, 0.17, 0.035)] {
                let c = mid + V3(dx * s, 0, 0)
                cyl(c - V3(w / 2, 0, 0), c + V3(w / 2, 0, 0), r, iron, sides: 40)
            }
            let c = mid + V3(0.68 * s, 0, 0)
            cyl(c - V3(0.02, 0, 0), c + V3(0.02, 0, 0), 0.03, steel, sides: 16)
        }
    }
    private func dumbbell(_ p: V3, _ axis: V3) {
        cyl(p - axis * 0.08, p + axis * 0.08, 0.016, steel, sides: 12)
        for s: Float in [1, -1] {
            let c = p + axis * (0.11 * s)
            cyl(c - axis * 0.035, c + axis * 0.035, 0.055, iron, sides: 6)
        }
    }

    private func props(_ a: [String: V3]) {
        for p in motion.props {
            let base = p.at.flatMap { a[$0] } ?? V3(0, 0, 0)
            let at = base + v(p.pos ?? [0, 0, 0])
            switch p.t {
            case "barbell": barbell(at, plates: p.plates ?? true, len: Float(p.len ?? 2.0))
            case "dumbbell":
                let ax: V3 = p.axis == "x" ? V3(1, 0, 0) : (p.axis == "y" ? V3(0, 1, 0) : V3(0, 0, 1))
                dumbbell(at, ax)
            case "box": if let sz = p.size { box(sz, at, p.rot, material(p.m, pad)) }
            case "cyl": if let f = p.from, let to = p.toPoint { cyl(v(f), v(to), Float(p.r ?? 0.02), material(p.m, steel)) }
            case "cable":
                if let f = p.from, let k = p.toAnchor, let end = a[k] { cyl(v(f), end, Float(p.r ?? 0.006), steel, sides: 8, shadow: false) }
            case "roller": cyl(at - V3(0.22, 0, 0), at + V3(0.22, 0, 0), 0.055, pad)
            case "wheel":
                cyl(at - V3(0.04, 0, 0), at + V3(0.04, 0, 0), 0.09, iron, sides: 32)
                cyl(at - V3(0.16, 0, 0), at + V3(0.16, 0, 0), 0.014, steel, sides: 12)
            case "tbar":
                if let pv = p.pivot, let h = a["hands"] {
                    let P0 = v(pv), dir = simd_normalize(h - P0), end = h + dir * 0.22
                    cyl(P0, end, 0.022, steel, sides: 16)
                    cyl(end - dir * 0.05, end + dir * 0.01, 0.20, iron, sides: 40)
                    cyl(h - V3(0.12, 0, 0), h + V3(0.12, 0, 0), 0.014, steel, sides: 12)
                }
            default: break
            }
        }
    }
}

// MARK: - 动画节奏：下去 1.2 秒，停一下，回来 1.2 秒，再停一下

enum MotionClock {
    static let cycle: Double = 2.9
    /// 周期内的位置 → 姿势进度 0…1（余弦缓动）
    static func phase(_ time: Double) -> Double {
        let x = time.truncatingRemainder(dividingBy: cycle)
        let raw: Double
        switch x {
        case ..<1.2: raw = x / 1.2
        case ..<1.4: raw = 1
        case ..<2.6: raw = 1 - (x - 1.4) / 1.2
        default: raw = 0
        }
        return 0.5 - 0.5 * cos(.pi * raw)
    }
}

// MARK: - 卡片缩略图：离屏渲染一张静态图，按动作 + 白天/夜间缓存

final class ExerciseThumbCache {
    static let shared = ExerciseThumbCache()
    private let queue = DispatchQueue(label: "xt.exercise-thumbs", qos: .userInitiated)
    private var cache: [String: UIImage] = [:]
    private let lock = NSLock()
    private lazy var renderer: SCNRenderer? = {
        guard let dev = MTLCreateSystemDefaultDevice() else { return nil }
        return SCNRenderer(device: dev, options: nil)
    }()

    func cached(_ key: String) -> UIImage? { lock.lock(); defer { lock.unlock() }; return cache[key] }

    func image(for m: ExerciseMotion, dark: Bool, accent: UIColor, px: CGFloat, done: @escaping (UIImage?) -> Void) {
        let key = "\(m.key)-\(dark)-\(accent.description)-\(Int(px))"
        if let img = cached(key) { done(img); return }
        queue.async { [weak self] in
            guard let self, let r = self.renderer else { DispatchQueue.main.async { done(nil) }; return }
            let rig = ExerciseRig(motion: m, dark: dark, accent: accent)
            rig.draw(t: 1)
            r.scene = rig.scene
            r.pointOfView = rig.camera
            let img = r.snapshot(atTime: 0, with: CGSize(width: px, height: px), antialiasingMode: .multisampling4X)
            self.lock.lock(); self.cache[key] = img; self.lock.unlock()
            DispatchQueue.main.async { done(img) }
        }
    }
}

struct ExerciseThumb: View {
    let motion: ExerciseMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @State private var img: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let img {
                    Image(uiImage: img).resizable().scaledToFit().transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .task(id: "\(motion.key)-\(scheme == .dark)") {
                let px = max(geo.size.width, geo.size.height) * scale
                guard px > 0 else { return }
                ExerciseThumbCache.shared.image(for: motion, dark: scheme == .dark, accent: UIColor(Theme.accent), px: px) { i in
                    withAnimation(.easeOut(duration: 0.2)) { img = i }
                }
            }
        }
    }
}

// MARK: - 详情页大舞台：会动，可拖动旋转，可切角度和速度

final class ExerciseStageCoordinator: NSObject, SCNSceneRendererDelegate {
    var rig: ExerciseRig
    var playing = true
    var speed: Double = 1
    var lastAngleTick = 0
    private var clock: Double = 0
    private var last: TimeInterval?

    init(rig: ExerciseRig) { self.rig = rig }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        defer { last = time }
        guard let l = last else { return }
        guard playing else { return }
        clock += min(time - l, 0.1) * speed
        rig.draw(t: MotionClock.phase(clock))
    }
}

struct ExerciseStageView: UIViewRepresentable {
    let motion: ExerciseMotion
    let dark: Bool
    let accent: UIColor
    var playing: Bool
    var speed: Double
    var angle: Int          // 0 正面 1 斜 45° 2 侧面（相对这个动作的默认视角）
    var angleTick: Int      // 每次点角度按钮都 +1，用来把手动转过的镜头拉回来

    func makeCoordinator() -> ExerciseStageCoordinator {
        ExerciseStageCoordinator(rig: ExerciseRig(motion: motion, dark: dark, accent: accent))
    }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: nil)
        v.backgroundColor = .clear
        v.antialiasingMode = .multisampling4X
        v.scene = context.coordinator.rig.scene
        v.pointOfView = context.coordinator.rig.camera
        v.delegate = context.coordinator
        v.allowsCameraControl = true
        v.defaultCameraController.interactionMode = .orbitTurntable
        v.defaultCameraController.target = SCNVector3(context.coordinator.rig.center)
        v.defaultCameraController.maximumVerticalAngle = 60
        v.defaultCameraController.minimumVerticalAngle = -10
        v.isPlaying = true
        v.rendersContinuously = true
        v.preferredFramesPerSecond = 60
        context.coordinator.playing = playing
        context.coordinator.speed = speed
        context.coordinator.lastAngleTick = angleTick
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        let c = context.coordinator
        c.playing = playing
        c.speed = speed
        if c.lastAngleTick != angleTick {
            c.lastAngleTick = angleTick
            let base = Float(c.rig.motion.az)
            let az: Float = angle == 0 ? 0 : (angle == 2 ? (base >= 0 && base < 180 ? 90 : -90) : base)
            v.pointOfView = c.rig.camera
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.45
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            c.rig.setView(azimuth: az, elevation: angle == 2 ? 6 : Float(c.rig.motion.el))
            SCNTransaction.commit()
        }
    }
}

/// 详情页顶部的 3D 演示卡
struct ExerciseStageCard: View {
    let motion: ExerciseMotion
    @Environment(\.colorScheme) private var scheme
    @State private var playing = true
    @State private var slow = false
    @State private var angle = 1
    @State private var angleTick = 0

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            RadialGradient(colors: dark ? [Color(white: 0.17), Color(white: 0.08)] : [.white, Color(red: 0.925, green: 0.922, blue: 0.937)],
                           center: UnitPoint(x: 0.5, y: 0.72), startRadius: 10, endRadius: 320)
            ExerciseStageView(motion: motion, dark: dark, accent: UIColor(Theme.accent),
                              playing: playing, speed: slow ? 0.5 : 1, angle: angle, angleTick: angleTick)
                .id(dark)
                .padding(.bottom, 56)
            VStack {
                HStack(alignment: .top) {
                    Label("Drag to rotate", systemImage: "rotate.3d")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    HStack(spacing: 6) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8)
                        Text("Primary").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.top, 5)
                }
                Spacer()
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        angleButton(0, String(localized: "Front"))
                        angleButton(1, "45°")
                        angleButton(2, String(localized: "Side"))
                    }
                    .padding(3)
                    .background(.ultraThinMaterial, in: Capsule())
                    Button {
                        Haptic.tap(); slow.toggle()
                    } label: {
                        Text(verbatim: slow ? "0.5×" : "1×").font(.footnote.bold()).monospacedDigit()
                            .frame(width: 52, height: 40)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("exerciseStageSpeed")
                    Button {
                        Haptic.tap(); playing.toggle()
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white).frame(width: 40, height: 40)
                            .background(Circle().fill(Theme.accent))
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(playing ? Text("Pause") : Text("Play"))
                }
            }
            .padding(12)
        }
        .frame(height: 404)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityIdentifier("exerciseStage3D")
    }

    private func angleButton(_ i: Int, _ title: String) -> some View {
        Button {
            Haptic.tap()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { angle = i }
            angleTick += 1
        } label: {
            Text(verbatim: title).font(.footnote.weight(.semibold))
                .foregroundStyle(angle == i ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background { if angle == i { Capsule().fill(Color(.systemBackground).opacity(0.9)).shadow(color: .black.opacity(0.1), radius: 2, y: 1) } }
        }
        .buttonStyle(.plain)
    }
}
