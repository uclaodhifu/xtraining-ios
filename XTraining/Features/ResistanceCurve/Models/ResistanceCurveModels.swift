import Foundation
import CoreGraphics

// 阻力曲线分析引擎的数据模型（纯 Swift，不依赖界面）。
// 坐标约定：引擎里的点都是“重力校准后的归一化坐标”，x、y 都在 0...1，y 轴朝上（和 Vision 一致），
// 所以 y 越大 = 位置越高。

/// 器械的力学模式
enum EquipmentModality: String, Codable, CaseIterable, Identifiable, Hashable {
    case plateLoadedLever   // 挂片杠杆：点支点 P + 配重点 W
    case plateLinkage       // 多连杆挂片：只点挂片，按「挂片升多少 ÷ 手走多远」算
    case cablePulley        // 绳索滑轮：姿态认关节 J、手腕 H，点滑轮 C
    case freeWeight         // 自由重量：不用点，按动作选关节 J 和手腕 W
    case selectorizedCam    // 插片凸轮：识别器械型号，查本地曲线库

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plateLoadedLever: return String(localized: "Plate-Loaded Lever")
        case .plateLinkage: return String(localized: "Multi-Link Plate")
        case .cablePulley: return String(localized: "Cable Pulley")
        case .freeWeight: return String(localized: "Free Weight")
        case .selectorizedCam: return String(localized: "Selectorized Cam")
        }
    }

    var subtitle: String {
        switch self {
        case .plateLoadedLever: return String(localized: "Tap the pivot and plate to calculate by moment arm")
        case .plateLinkage: return String(localized: "No pivot needed: tap the plate to calculate plate lift ÷ hand travel")
        case .cablePulley: return String(localized: "Tap the pulley to calculate by cable-to-limb angle")
        case .freeWeight: return String(localized: "Dumbbells & barbells — auto-tracked by body joints")
        case .selectorizedCam: return String(localized: "Pin-loaded stack — pick a machine to view its curve")
        }
    }

    /// 第一帧上需要用户点的锚点（按顺序）
    var requiredAnchors: [AnchorRole] {
        switch self {
        case .plateLoadedLever: return [.pivot, .weight]
        case .plateLinkage: return [.weight]
        case .cablePulley: return [.pulley]
        case .freeWeight, .selectorizedCam: return []
        }
    }
}

/// 第一帧上用户点的锚点
enum AnchorRole: String, Codable, CaseIterable, Identifiable, Hashable {
    case pivot      // 支点（转轴）
    case weight     // 配重点（挂片）
    case pulley     // 滑轮

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pivot: return String(localized: "Pivot")
        case .weight: return String(localized: "Weight Point")
        case .pulley: return String(localized: "Pulley")
        }
    }

    var hint: String {
        switch self {
        case .pivot: return String(localized: "Tap the rotation pivot of the machine")
        case .weight: return String(localized: "Tap where the weight plates are loaded")
        case .pulley: return String(localized: "Tap the pulley where the cable exits")
        }
    }

    /// 支点、滑轮是固定的，不用逐帧追踪
    var isFixed: Bool { self != .weight }
}

/// 人体关节（姿态识别取左右两侧里置信度高的一侧）
enum BodyJoint: String, Codable, CaseIterable, Identifiable, Hashable {
    case shoulder, elbow, wrist, hip, knee, ankle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shoulder: return String(localized: "Shoulder")
        case .elbow: return String(localized: "Elbow")
        case .wrist: return String(localized: "Wrist")
        case .hip: return String(localized: "Hip")
        case .knee: return String(localized: "Knee")
        case .ankle: return String(localized: "Ankle")
        }
    }
}

/// 自由重量动作类型：决定用哪个关节当转动中心、哪个点当重物
enum FreeWeightExercise: String, Codable, CaseIterable, Identifiable, Hashable {
    case bicepsCurl         // 弯举：肘 + 手腕
    case tricepsExtension   // 颈后臂屈伸：肘 + 手腕
    case lateralRaise       // 侧平举：肩 + 手腕
    case frontRaise         // 前平举：肩 + 手腕
    case dumbbellFly        // 哑铃飞鸟：肩 + 手腕
    case pullover           // 仰卧上拉：肩 + 手腕

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bicepsCurl: return String(localized: "Bicep Curl")
        case .tricepsExtension: return String(localized: "Overhead Triceps Extension")
        case .lateralRaise: return String(localized: "Lateral Raise")
        case .frontRaise: return String(localized: "Front Raise")
        case .dumbbellFly: return String(localized: "Dumbbell Fly")
        case .pullover: return String(localized: "Dumbbell Pullover")
        }
    }

    /// 标准存储动作名（与 Workout/CurveStore 一致）
    var storageName: String {
        switch self {
        case .bicepsCurl: return "弯举"
        case .tricepsExtension: return "颈后臂屈伸"
        case .lateralRaise: return "侧平举"
        case .frontRaise: return "前平举"
        case .dumbbellFly: return "哑铃飞鸟"
        case .pullover: return "仰卧上拉"
        }
    }

    var pivotJoint: BodyJoint {
        switch self {
        case .bicepsCurl, .tricepsExtension: return .elbow
        case .lateralRaise, .frontRaise, .dumbbellFly, .pullover: return .shoulder
        }
    }

    var weightJoint: BodyJoint { .wrist }

    var muscleProfile: MuscleProfileKind {
        switch self {
        case .bicepsCurl: return .bicepsCurl
        case .tricepsExtension: return .tricepsExtension
        case .lateralRaise, .frontRaise: return .shoulderRaise
        case .dumbbellFly, .pullover: return .chestFly
        }
    }
}

/// 阻力曲线形态
enum CurvePattern: String, Codable, CaseIterable, Identifiable, Hashable {
    case descending     // 递减：拉长位最重
    case ascending      // 递增：缩短位最重
    case bellShaped     // 钟形：中段最重
    case flat           // 恒定
    case complex        // 不规则

    var id: String { rawValue }

    var title: String {
        switch self {
        case .descending: return String(localized: "Descending Resistance")
        case .ascending: return String(localized: "Ascending Resistance")
        case .bellShaped: return String(localized: "Bell-Shaped Resistance")
        case .flat: return String(localized: "Flat Resistance")
        case .complex: return String(localized: "Variable Resistance")
        }
    }

    var shortText: String {
        switch self {
        case .descending: return String(localized: "Lighter as you go · Heaviest stretched")
        case .ascending: return String(localized: "Heavier as you go · Heaviest shortened")
        case .bellShaped: return String(localized: "Heaviest in mid-range · Lighter at both ends")
        case .flat: return String(localized: "Nearly even from start to finish")
        case .complex: return String(localized: "Fluctuates with no single peak pattern")
        }
    }
}

/// 曲线上的一个点（ROM 0% = 拉长位起点，100% = 缩短位终点）
struct ResistancePoint: Codable, Identifiable, Hashable {
    var romPercent: Double          // 0...100
    var resistancePct: Double       // 0...100，最大值 = 100
    var muscleForcePct: Double?     // 目标肌群在这个位置的发力能力，0...100

    var id: Double { romPercent }
}

/// 一次分析的结果
struct ResistanceAnalysisResult: Codable, Identifiable, Hashable {
    var id = UUID()
    var modality: EquipmentModality
    var curvePattern: CurvePattern
    var peakRomPercent: Int
    var dropoffPercent: Double          // 最重到最轻掉了多少（%）
    var points: [ResistancePoint]       // 21 个点：0, 5, ..., 100
    var matchedMachineId: String?
    var camWarning: String?
    var coachingSummary: String

    // 附加信息（可选，不影响上面的核心字段）
    var lengthenedMatch: Double?        // 拉长位匹配度 0...100
    var peakWarning: String?            // 顶峰位发虚 / 过载提示
    var trackingStability: Double?      // 追踪稳定率 0...1
    var reps: Int?
    var createdAt = Date()

    // “为什么是这个阻力”：起点 / 中段 / 终点三个位置的几何快照 + 解释
    var keyFrames: [ResistanceKeyFrame]? = nil
    var explanation: [String]? = nil
    var pivotPoint: PlanePoint? = nil       // 引擎坐标
    var pulleyPoint: PlanePoint? = nil      // 引擎坐标

    // 开始 / 结束阻力与角度（新字段默认 nil，保持旧数据可解码）
    var startResistancePct: Double? = nil   // 归一化后，最大 = 100
    var endResistancePct: Double? = nil     // 归一化后，最大 = 100
    var startAngleDeg: Double? = nil
    var endAngleDeg: Double? = nil
    var rotationDeg: Double? = nil          // 转了多少度
    var trackingQualityNote: String? = nil  // 看不清时的提示
    var endTime: Double? = nil              // 自动或手动的结束帧时间（秒）
    var endIsManual: Bool? = nil            // true = 用户手动改过结束位置
    var autoPeakTimes: [Double]? = nil      // 自动识别出的每次顶点时间（秒）

    // 多连杆 / 空杆 / 自动找转轴 / 行李秤校准（默认 nil，旧数据可解码）
    var handTravelRatio: Double? = nil      // 结束时手走的距离 ÷ 开始帧肩到手腕距离
    var speedWarning: String? = nil         // 动作太快提醒
    var emptyBarNote: String? = nil         // 空杆自重说明
    var algorithmLabel: String? = nil       // 实际采用的算法标签
    var kinematics: MachineKinematics? = nil
    var guessedPivot: PivotGuess? = nil
    var scaleReadings: [ScaleReading]? = nil
    var linkagePath: [PlanePoint]? = nil    // 手的路线等分 4 格的 5 个点（开始 → 结束）
    var linkageStepRises: [Double]? = nil   // 4 格对应的挂片竖直升高（用于画柱状图）
    var rawNodes: [Double]? = nil           // 21 点未归一化原始阻力（供空杆/行李秤校准复用）
    var bodyLeverage: BodyLeverage? = nil   // 按用户自己四肢杠杆算出的关节实际受力
}

/// 一帧上的关节与力方向快照（供「你的关节实际受力」示意图使用）
struct BodyPoseSnapshot: Codable, Hashable {
    var joint: PlanePoint
    var proximal: PlanePoint? = nil
    var mid: PlanePoint? = nil
    var distal: PlanePoint
    var forceDir: PlanePoint
}

/// 按用户个人身材与四肢比例算出的关节实际受力结果
struct BodyLeverage: Codable, Hashable {
    var joint: String                       // "肩" / "肘" / "膝"
    var isLowerBody: Bool = false
    var jointTorquePct: [Double]            // 21 点
    var personalStrengthPct: [Double]? = nil // 21 点
    var armStartPct: Double
    var armEndPct: Double
    var limbRatio: Double
    var limbRatioLabel: String              // 例 "小臂偏短" / "小臂正常"
    var keyStart: BodyPoseSnapshot
    var keyEnd: BodyPoseSnapshot
    var conclusion: String
}

/// 可编码的平面点（引擎坐标，y 朝上）
struct PlanePoint: Codable, Hashable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) { self.x = x; self.y = y }
    init(_ p: CGPoint) { x = Double(p.x); y = Double(p.y) }
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

/// 动作某个位置的样子：力臂占多少、杠杆/手臂角度、各点位置
struct ResistanceKeyFrame: Codable, Hashable, Identifiable {
    var label: String               // 起点 / 中段 / 终点
    var romPercent: Double
    var armPercent: Double          // 有效力臂占最大可能值的百分比（杠杆：水平距离 ÷ 杠杆长度）
    var angleDeg: Double?           // 杠杆 / 手臂和水平线的夹角（向上为正）；绳索为绳子和手臂的夹角
    var weights: [PlanePoint] = []
    var hand: PlanePoint?
    var joint: PlanePoint?

    var id: String { label }
}

/// 目标肌群的发力曲线类型（长度-张力关系，0% = 拉长位）
enum MuscleProfileKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case backRow            // 背部划船/下拉：拉长位强，越往后越弱
    case chestPress         // 推胸/推肩：中段偏前最强
    case chestFly           // 夹胸/飞鸟：拉长位强
    case bicepsCurl         // 弯举：中段最强（钟形）
    case tricepsExtension   // 臂屈伸：拉长位到中段强
    case shoulderRaise      // 侧平举：中段偏前强，顶端弱
    case quadExtension      // 腿屈伸：中段偏前最强
    case hamstringCurl      // 腿弯举：拉长位强
    case squatPress         // 深蹲/腿举：拉长位弱、越伸直越强

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backRow: return String(localized: "Lats / Mid Back")
        case .chestPress: return String(localized: "Chest (Press)")
        case .chestFly: return String(localized: "Chest (Fly)")
        case .bicepsCurl: return String(localized: "Biceps")
        case .tricepsExtension: return String(localized: "Triceps")
        case .shoulderRaise: return String(localized: "Side Delts")
        case .quadExtension: return String(localized: "Quads")
        case .hamstringCurl: return String(localized: "Hamstrings")
        case .squatPress: return String(localized: "Quads / Glutes")
        }
    }
}

/// 本地器械曲线库里的一台器械（MachinePhysicsProfiles.json）
struct MachineProfile: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var aliases: [String]               // 识别模型的类别名、常见叫法
    var modality: EquipmentModality
    var muscleProfile: MuscleProfileKind
    var defaultCurve: [Double]          // 21 点，器械阻力
    var muscleCurve: [Double]           // 21 点，目标肌群发力
    var advice: String

    /// 本地化显示器械名（保留原名 name 用于存储与 JSON 兼容）
    var displayName: String {
        switch id {
        case "tbar_row_plate": return String(localized: "Plate-Loaded T-Bar Row")
        case "pec_deck": return String(localized: "Pec Deck Fly")
        case "chest_press_selector": return String(localized: "Selectorized Chest Press")
        case "lat_pulldown": return String(localized: "Lat Pulldown")
        case "leg_extension": return String(localized: "Seated Leg Extension")
        case "prone_leg_curl": return String(localized: "Prone Leg Curl")
        case "seated_leg_curl": return String(localized: "Seated Leg Curl")
        case "plate_chest_press": return String(localized: "Plate-Loaded Chest Press")
        case "shoulder_press_selector": return String(localized: "Seated Shoulder Press")
        case "seated_row": return String(localized: "Seated Row Machine")
        case "machine_curl": return String(localized: "Machine Bicep Curl")
        case "hack_squat": return String(localized: "Hack Squat")
        case "leg_press": return String(localized: "45° Leg Press")
        default: return DataVocab.exercise(name)
        }
    }

    /// 本地化显示训练建议
    var displayAdvice: String {
        switch id {
        case "tbar_row_plate":
            return String(localized: "Heaviest in the stretch and lighter near your chest, matching the back's lengthened strength. Keep shoulders down at the bottom and lower slowly to full extension.")
        case "pec_deck":
            return String(localized: "Heaviest from mid-range to just before lockout, lighter when fully open. Set seat height so handles align with your chest and open until you feel a stretch.")
        case "chest_press_selector":
            return String(localized: "Gets heavier as you press, lighter at the chest. Pair with dumbbell press or flyes if you want more lengthened-position stimulus.")
        case "lat_pulldown":
            return String(localized: "Fairly even overall, slightly heavier near chin level. Let your shoulder blades elevate fully at the top to maximize the stretched position.")
        case "leg_extension":
            return String(localized: "Heaviest at full extension and lighter with bent knees. Align your knee joint with the pivot, and consider adding bottom-half lengthened partials.")
        case "prone_leg_curl":
            return String(localized: "Heaviest in the first half and lighter as heels approach glutes. Keep your hips pressed into the pad without lifting.")
        case "seated_leg_curl":
            return String(localized: "Heaviest when legs are straight (hamstrings stretched) — better lengthened stimulus than prone curls. Leaning slightly forward works even better.")
        case "plate_chest_press":
            return String(localized: "Gets heavier as you press and peaks near lockout. Machines with forward-mounted pegs feel lighter at the start; tap multiple pegs to compare.")
        case "shoulder_press_selector":
            return String(localized: "Gets heavier as you press higher. Lower the handles down to ear level instead of doing only the top half.")
        case "seated_row":
            return String(localized: "Heaviest in the mid-range. Let your shoulders protract slightly on the stretch to load the lengthened position fully.")
        case "machine_curl":
            return String(localized: "Heaviest in the mid-range, closely matching biceps strength. Keep arms pressed into the pad and lower nearly to full extension.")
        case "hack_squat":
            return String(localized: "Fixed rail angle keeps resistance nearly constant throughout. Squat deep to maximize stretch on quads and glutes at the bottom.")
        case "leg_press":
            return String(localized: "Resistance stays nearly constant. Higher foot placement biases glutes/hamstrings; lower biases quads. Keep your lower back glued to the pad at the bottom.")
        default:
            return advice
        }
    }
}

/// 一帧上识别出的上/下肢关节点（重力校准后的引擎坐标，y 朝上）
struct BodyPose: Equatable {
    var shoulder: CGPoint? = nil
    var elbow: CGPoint? = nil
    var wrist: CGPoint? = nil
    var hip: CGPoint? = nil
    var knee: CGPoint? = nil
    var ankle: CGPoint? = nil
}

/// 视频追踪后的一帧（重力校准后的归一化坐标，y 朝上）
struct TrackedFrame: Equatable {
    var time: Double
    var weights: [CGPoint?]  // 每个挂片位置（多挂片器械可以有 1~3 个），追丢的帧为 nil
    var hand: CGPoint?       // 手腕（自由重量时也当重物）
    var joint: CGPoint?      // 转动中心关节（绳索、自由重量）
    var body: BodyPose?      // 完整上/下肢关节点（用于计算个人关节力臂）

    init(time: Double, weights: [CGPoint?] = [], hand: CGPoint? = nil, joint: CGPoint? = nil, body: BodyPose? = nil) {
        self.time = time
        self.weights = weights
        self.hand = hand
        self.joint = joint
        self.body = body
    }

    /// 单挂片的便捷写法
    init(time: Double, weight: CGPoint?, hand: CGPoint? = nil, joint: CGPoint? = nil, body: BodyPose? = nil) {
        self.init(time: time, weights: [weight], hand: hand, joint: joint, body: body)
    }
}

/// 用户手动指定的结束位置（引擎坐标；挂片杠杆填点的挂片位置，自由重量 / 绳索 weights 为空）
struct ManualEnd: Equatable {
    var time: Double
    var weights: [CGPoint]

    init(time: Double, weights: [CGPoint] = []) {
        self.time = time
        self.weights = weights
    }
}

/// 交给物理引擎的一次分析输入
struct PhysicsInput {
    var modality: EquipmentModality
    var frames: [TrackedFrame]
    var pivot: CGPoint?             // 挂片杠杆：支点（固定）
    var initialWeights: [CGPoint]   // 挂片杠杆：第一帧用户点的挂片位置（引擎坐标），直接作为开始灰线
    var weightLoads: [Double]       // 每个挂片挂的重量（kg），空 = 都一样重
    var pulley: CGPoint?            // 绳索：滑轮（固定）
    var muscleProfile: MuscleProfileKind?
    var trackingStability: Double?
    var wristFallbackRatio: Double? // 挂片追丢时用手腕补的帧占比
    var validFrameRatio: Double?    // 挂片或手腕至少追到一个的帧占比
    var jointName: String?          // 解释里用：绕哪个关节转（肩、肘…）
    var manualEnd: ManualEnd? = nil // 手动改过的结束位置
    var emptyCurve: [Double]? = nil // 空杆 21 点未归一化原始曲线
    var emptyBarKg: Double = 0      // 空杆当量（公斤，0 = 不扣）
    var plateLoadKg: Double = 0     // 挂片总重（公斤，空则取 weightLoads 之和）
    var fourBar: FourBarGeometry? = nil
    var scaleReadings: [ScaleReading] = []
    var shoulderToWristRef: Double? = nil // 开始帧肩到手腕距离（引擎坐标）

    init(modality: EquipmentModality, frames: [TrackedFrame], pivot: CGPoint? = nil,
         initialWeights: [CGPoint] = [], weightLoads: [Double] = [],
         pulley: CGPoint? = nil, muscleProfile: MuscleProfileKind? = nil,
         trackingStability: Double? = nil, wristFallbackRatio: Double? = nil,
         validFrameRatio: Double? = nil, manualEnd: ManualEnd? = nil) {
        self.modality = modality
        self.frames = frames
        self.pivot = pivot
        self.initialWeights = initialWeights
        self.weightLoads = weightLoads
        self.pulley = pulley
        self.muscleProfile = muscleProfile
        self.trackingStability = trackingStability
        self.wristFallbackRatio = wristFallbackRatio
        self.validFrameRatio = validFrameRatio
        self.manualEnd = manualEnd
    }
}

enum ResistanceAnalysisError: Error, Equatable, LocalizedError {
    case notEnoughFrames
    case tooLittleMotion
    case missingAnchor(AnchorRole)

    var errorDescription: String? {
        switch self {
        case .notEnoughFrames: return String(localized: "Too few usable frames. Record from another angle with both you and the machine in view.")
        case .tooLittleMotion: return String(localized: "Almost no movement detected. Record at least one full rep.")
        case .missingAnchor(let r): return String(localized: "Please tap \(r.title) first")
        }
    }
}
