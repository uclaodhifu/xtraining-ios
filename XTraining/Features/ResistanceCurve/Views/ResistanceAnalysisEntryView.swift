import SwiftUI
import PhotosUI
import CoreGraphics

let resistanceAccent = Color(hex: 0xe8590c)

// MARK: - 流程状态

@MainActor
final class ResistanceFlowModel: ObservableObject {
    enum Step { case entry, anchors, aiDetecting, aiResult, analyzing, result }

    @Published var step: Step = .entry
    @Published var videoURL: URL?
    @Published var firstFrame: CGImage?
    @Published var gravityRoll: Double = 0

    @Published var modality: EquipmentModality = .plateLoadedLever
    @Published var exercise: FreeWeightExercise = .bicepsCurl
    @Published var cableJoint: BodyJoint = .shoulder
    @Published var muscle: MuscleProfileKind?
    @Published var machine: MachineProfile?

    // 第一帧上的锚点（Vision 坐标）
    @Published var pivot: CGPoint?
    @Published var weights: [CGPoint] = []
    @Published var loads: [Double] = []        // 0 = 没填
    @Published var pulley: CGPoint?

    @Published var recognition: EquipmentRecognitionOutcome?
    @Published var recognizing = false
    @Published var progress = 0.0
    @Published var result: ResistanceAnalysisResult?
    @Published var lastInput: PhysicsInput?
    @Published var converter: VideoCoordinateConverter?
    @Published var videoDuration: Double = 0
    @Published var error: String?

    @Published var name = ""
    @Published var seat = ""
    @Published var saved = false

    // 多连杆 / 空杆 / 四连杆 / 行李秤校准状态
    @Published var emptyBarCurve: [Double]?
    @Published var emptyBarKg: Double = 0
    @Published var useFourBar = false
    @Published var fourBarPoints: [CGPoint] = []    // Vision 坐标，5 个点
    @Published var scaleReadings: [ScaleReading] = []

    // AI 连杆识别状态
    @Published var aiResult: AILinkageResult?
    @Published var aiProgress = 0.0
    @Published var usedAILinkage = false

    let library = MachineProfileLibrary.load()
    let classifier: EquipmentClassifying = EquipmentClassifierService()
    private var task: Task<Void, Never>?
    private var aiTask: Task<Void, Never>?

    static let maxWeights = 3

    var effectiveMuscle: MuscleProfileKind? {
        switch modality {
        case .freeWeight: return exercise.muscleProfile
        case .selectorizedCam: return machine?.muscleProfile
        default: return muscle ?? machine?.muscleProfile
        }
    }

    var canContinue: Bool {
        guard videoURL != nil || modality == .selectorizedCam else { return false }
        if modality == .selectorizedCam { return machine != nil }
        return true
    }

    var anchorsComplete: Bool {
        switch modality {
        case .plateLoadedLever: return pivot != nil && !weights.isEmpty
        case .plateLinkage: return useFourBar ? fourBarPoints.count == 5 : !weights.isEmpty
        case .cablePulley: return pulley != nil
        case .freeWeight, .selectorizedCam: return true
        }
    }

    func load(_ url: URL, roll: Double = 0) async {
        error = nil
        videoURL = url
        gravityRoll = roll
        pivot = nil; weights = []; loads = []; pulley = nil; recognition = nil
        fourBarPoints = []
        aiResult = nil; usedAILinkage = false
        lastInput = nil; converter = nil; videoDuration = 0
        firstFrame = await VideoAnchorTracker.firstFrame(url: url)
        if firstFrame == nil { error = VideoTrackingError.cannotRead.errorDescription }
    }

    /// 用空杆视频提取未归一化的 21 点空杆曲线（若已选挂片位置则沿用，否则以画面中心点估算）
    func loadEmptyBarVideo(_ url: URL, roll: Double = 0) async {
        var setup = TrackingSetup(modality: modality == .plateLoadedLever ? .plateLoadedLever : .plateLinkage)
        setup.pivot = pivot ?? CGPoint(x: 0.35, y: 0.5)
        setup.weights = weights.isEmpty ? [CGPoint(x: 0.65, y: 0.5)] : weights
        setup.gravityRoll = roll
        if let out = try? await VideoAnchorTracker.track(url: url, setup: setup) {
            let input = out.physicsInput(weightLoads: [], muscle: nil)
            if let r = try? ResistancePhysicsEngine.analyze(input), let raw = r.rawNodes {
                emptyBarCurve = raw
                if emptyBarKg <= 0 { emptyBarKg = 10 }
            }
        }
    }

    func recognize() {
        guard let img = firstFrame else { error = "先录一段或从相册选一段视频"; return }
        recognizing = true
        Task {
            let outcome = await classifier.recognize(img)
            recognizing = false
            recognition = outcome
            if case .confident(let p, _) = outcome {
                machine = p
                modality = p.modality
                if name.isEmpty { name = p.name }
            }
        }
    }

    func next() {
        error = nil
        if modality == .selectorizedCam {
            guard let m = machine else { return }
            let conf: Double? = {
                if case .confident(_, let c) = recognition { return c }
                return nil
            }()
            result = ResistancePhysicsEngine.analyze(profile: m, confidence: conf)
            lastInput = nil
            converter = nil
            if name.isEmpty { name = m.name }
            saved = false
            step = .result
            return
        }
        if modality.requiredAnchors.isEmpty { run() } else { step = .anchors }
    }

    func run() {
        guard let url = videoURL else { return }
        var setup = TrackingSetup(modality: modality)
        setup.pivot = pivot
        setup.weights = (modality == .plateLinkage && useFourBar && fourBarPoints.count == 5)
            ? [fourBarPoints[4]]
            : weights
        setup.pulley = pulley
        setup.gravityRoll = gravityRoll
        switch modality {
        case .freeWeight:
            setup.pivotJoint = exercise.pivotJoint
            setup.weightJoint = exercise.weightJoint
        case .cablePulley:
            setup.pivotJoint = cableJoint
            setup.weightJoint = .wrist
        default: break
        }
        let jointName: String? = modality == .freeWeight ? exercise.pivotJoint.title : modality == .cablePulley ? cableJoint.title : nil
        let muscle = effectiveMuscle
        let loads = self.loads
        let modality = self.modality
        let machineId = machine?.id
        let useFB = self.useFourBar
        let fbVision = self.fourBarPoints
        let savedCal = name.isEmpty ? nil : ResistanceCalibrationStore.shared.load(machineName: name)
        let emptyCurve = self.emptyBarCurve ?? savedCal?.emptyCurve
        let emptyKg = self.emptyBarKg > 0 ? self.emptyBarKg : (savedCal?.emptyBarKg ?? 0)
        let scale = !self.scaleReadings.isEmpty ? self.scaleReadings : (savedCal?.scaleReadings ?? [])

        progress = 0
        step = .analyzing
        task?.cancel()
        task = Task {
            do {
                let geom = try? await VideoAnchorTracker.geometry(url: url)
                let out = try await VideoAnchorTracker.track(url: url, setup: setup) { p in
                    Task { @MainActor in self.progress = p }
                }
                let upright = geom?.size ?? firstFrame.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 1080, height: 1920)
                let conv = VideoCoordinateConverter(uprightSize: upright, gravityRoll: setup.gravityRoll)
                var input = out.physicsInput(weightLoads: loads, muscle: muscle)
                input.jointName = jointName
                input.emptyCurve = emptyCurve
                input.emptyBarKg = emptyKg
                input.plateLoadKg = loads.reduce(0, +)
                input.scaleReadings = scale
                if modality == .plateLinkage && useFB && fbVision.count == 5 {
                    let pts = fbVision.map { PlanePoint(conv.visionToEngine($0)) }
                    input.fourBar = FourBarGeometry(
                        handlePivot: pts[0],
                        platePivot: pts[1],
                        handleJoint: pts[2],
                        plateJoint: pts[3],
                        plateCenter: pts[4]
                    )
                }
                var r = try ResistancePhysicsEngine.analyze(input)
                r.matchedMachineId = machineId
                if usedAILinkage {
                    let base = r.algorithmLabel ?? (modality == .plateLoadedLever ? "按力臂算" : "按挂片升多少 ÷ 手走多远算")
                    r.algorithmLabel = "\(base) · AI 识别"
                }
                if modality == .freeWeight, name.isEmpty { name = exercise.title }
                converter = conv
                videoDuration = min(geom?.duration ?? (out.frames.last?.time ?? 0), setup.maxSeconds)
                lastInput = input
                result = r
                saved = false
                step = .result
            } catch is CancellationError {
                step = .entry
            } catch {
                self.error = error.localizedDescription
                step = modality.requiredAnchors.isEmpty ? .entry : .anchors
            }
        }
    }

    /// 手动修改结束位置后直接用纯物理引擎重算（不重新跑 Vision）
    func applyManualEnd(_ manualEnd: ManualEnd) {
        guard let input = lastInput else { return }
        let matchedId = result?.matchedMachineId
        if var updated = try? ResistancePhysicsEngine.reanalyze(input, manualEnd: manualEnd) {
            updated.matchedMachineId = matchedId
            result = updated
            saved = false
        }
    }

    /// 拖动修正自动找到的转轴后立即重算（不重新跑 Vision）
    func applyPivotOverride(_ pivotEngine: CGPoint) {
        guard var input = lastInput else { return }
        input.pivot = pivotEngine
        lastInput = input
        let matchedId = result?.matchedMachineId
        if var updated = try? ResistancePhysicsEngine.analyze(input) {
            updated.matchedMachineId = matchedId
            result = updated
            saved = false
        }
    }

    /// 应用行李秤实测读数校准（不重新跑 Vision）
    func applyScaleCalibration(_ readings: [ScaleReading]) {
        scaleReadings = readings
        guard var input = lastInput else { return }
        input.scaleReadings = readings
        lastInput = input
        let matchedId = result?.matchedMachineId
        if var updated = try? ResistancePhysicsEngine.analyze(input) {
            updated.matchedMachineId = matchedId
            result = updated
            saved = false
        }
        if !name.trimmingCharacters(in: .whitespaces).isEmpty {
            ResistanceCalibrationStore.shared.save(MachineCalibration(
                machineName: name,
                emptyCurve: emptyBarCurve,
                emptyBarKg: emptyBarKg,
                scaleReadings: readings
            ))
        }
    }

    func cancelAnalysis() {
        task?.cancel()
        step = modality.requiredAnchors.isEmpty ? .entry : .anchors
    }

    func runAILinkageDetection() {
        guard let url = videoURL else {
            error = "先录一段或从相册选一段视频"
            return
        }
        error = nil
        aiProgress = 0
        aiResult = nil
        step = .aiDetecting
        aiTask?.cancel()
        let seedPlate: CGPoint? = weights.first ?? (fourBarPoints.count >= 5 ? fourBarPoints[4] : nil)
        aiTask = Task {
            do {
                let res = try await LinkageDetector.detect(url: url, plateSeedVision: seedPlate) { p in
                    Task { @MainActor in self.aiProgress = p }
                }
                aiResult = res
                step = .aiResult
            } catch is CancellationError {
                step = .entry
            } catch {
                self.error = error.localizedDescription
                step = .entry
            }
        }
    }

    func cancelAIDetection() {
        aiTask?.cancel()
        step = .entry
    }

    private func prefillAnchors(from res: AILinkageResult) {
        let platePt = res.plateCenterVision ?? CGPoint(x: 0.65, y: 0.5)
        switch res.chosenAlgorithm {
        case .lever:
            modality = .plateLoadedLever
            pivot = res.platePivotVision ?? res.handlePivotVision
            weights = [platePt]
            if loads.isEmpty { loads = [0] }
            useFourBar = false
        case .fourBar:
            modality = .plateLinkage
            useFourBar = true
            let o1 = res.handlePivotVision ?? CGPoint(x: 0.35, y: 0.55)
            let o2 = res.platePivotVision ?? CGPoint(x: 0.60, y: 0.55)
            let j1 = res.handleJointVision ?? CGPoint(x: 0.42, y: 0.45)
            let j2 = res.plateJointVision ?? CGPoint(x: 0.56, y: 0.45)
            fourBarPoints = [o1, o2, j1, j2, platePt]
            weights = [platePt]
            if loads.isEmpty { loads = [0] }
        case .dyDs:
            modality = .plateLinkage
            useFourBar = false
            weights = [platePt]
            if loads.isEmpty { loads = [0] }
        }
    }

    func editAILinkageManually(_ res: AILinkageResult) {
        prefillAnchors(from: res)
        usedAILinkage = false
        step = .anchors
    }

    func acceptAILinkage(_ res: AILinkageResult) {
        prefillAnchors(from: res)
        usedAILinkage = true
        if res.plateCenterVision == nil {
            // 没找到圆形挂片，让用户在标点页点一下挂片
            weights = []
            step = .anchors
        } else {
            run()
        }
    }

    func loadDemo(result: ResistanceAnalysisResult, machineName: String) {
        modality = result.modality
        muscle = .chestPress
        name = machineName
        seat = "4"
        self.result = result
        saved = false
        step = .result
    }

    func back() {
        switch step {
        case .entry: break
        case .anchors: step = .entry
        case .aiDetecting: cancelAIDetection()
        case .aiResult: step = .entry
        case .analyzing: cancelAnalysis()
        case .result: step = modality.requiredAnchors.isEmpty ? .entry : .anchors
        }
    }

    /// 存进“你录过的”，进步页的拉长位 / 中段 / 缩短位按这个算
    func save() {
        guard let r = result else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let method: CurveMethod = modality == .freeWeight ? .inHand : .plate
        var c = SavedCurve(name: n, values: r.points.map { $0.resistancePct / 100 }, method: method)
        c.seat = seat.isEmpty ? nil : seat
        c.pattern = r.curvePattern.rawValue
        CurveStore.shared.save(c)
        if emptyBarCurve != nil || !scaleReadings.isEmpty {
            ResistanceCalibrationStore.shared.save(MachineCalibration(
                machineName: n,
                emptyCurve: emptyBarCurve,
                emptyBarKg: emptyBarKg,
                scaleReadings: scaleReadings
            ))
        }
        saved = true
    }
}

// MARK: - 整个流程（sheet）

struct ResistanceCurveFlow: View {
    var names: [String] = []
    var demoResult: ResistanceAnalysisResult? = nil
    var demoMachineName: String = ""
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ResistanceFlowModel()

    var body: some View {
        NavigationStack {
            Group {
                switch model.step {
                case .entry: ResistanceAnalysisEntryView(model: model, names: names)
                case .anchors: AnchorSelectionView(model: model)
                case .aiDetecting: aiDetecting
                case .aiResult: AILinkageResultView(model: model)
                case .analyzing: analyzing
                case .result: ResistanceResultView(model: model, names: names)
                }
            }
            .onAppear {
                if let demo = demoResult, model.result == nil {
                    model.loadDemo(result: demo, machineName: demoMachineName)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.step == .entry ? "关闭" : "返回") {
                        if model.step == .entry { dismiss() } else { model.back() }
                    }
                }
                if model.step == .result {
                    ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                }
            }
        }
    }

    private var title: String {
        switch model.step {
        case .entry: return "深究自身阻力曲线"
        case .anchors: return "在第一帧上标点"
        case .aiDetecting: return "AI 连杆识别"
        case .aiResult: return "AI 连杆识别结果"
        case .analyzing: return "正在分析"
        case .result: return "分析结果"
        }
    }

    private var aiDetecting: some View {
        VStack(spacing: 18) {
            Spacer()
            ProgressView(value: model.aiProgress)
                .tint(resistanceAccent)
                .frame(maxWidth: 260)
            Text("正在看哪些部分在一起动… \(Int(model.aiProgress * 100))%")
                .font(.headline)
                .monospacedDigit()
            Text("自动扣掉背景晃动和人影，找出每根会动的杆和转轴")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("取消") { model.cancelAIDetection() }
                .padding(.top, 8)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private var analyzing: some View {
        VStack(spacing: 18) {
            Spacer()
            ProgressView(value: model.progress).tint(resistanceAccent).frame(maxWidth: 260)
            Text("正在一帧一帧看 \(Int(model.progress * 100))%").font(.headline)
            Text(model.modality == .plateLoadedLever ? "追踪挂片的位置，按力臂算阻力" : "认人体关节，按力臂算阻力")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("取消") { model.cancelAnalysis() }.padding(.top, 8)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - 入口：选视频 + 选器械类型

struct ResistanceAnalysisEntryView: View {
    @ObservedObject var model: ResistanceFlowModel
    var names: [String] = []
    @StateObject private var level = LevelMonitor()
    @State private var pick: PhotosPickerItem?
    @State private var pickEmpty: PhotosPickerItem?
    @State private var camera = false
    @State private var showMachines = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("录一段你在这台机器上的动作，看看你和它合不合适")
                    .font(.subheadline).foregroundStyle(.secondary)
                videoSection
                if model.videoURL == nil {
                    whatItTellsCard
                    LevelIndicator(level: level)
                }
                Text("这是什么器械？").font(.headline).padding(.top, 4)
                ForEach(EquipmentModality.allCases) { m in modeRow(m) }
                Button {
                    model.runAILinkageDetection()
                } label: {
                    HStack(spacing: 5) {
                        Text("✦")
                        Text("不知道是哪种？用 AI 连杆识别")
                    }
                    .font(.caption.bold())
                    .foregroundStyle(model.videoURL == nil ? .secondary : resistanceAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .disabled(model.videoURL == nil)
                recognizeRow
                options
                if let e = model.error {
                    Text(e).font(.footnote).foregroundStyle(.red)
                }
                Button { model.next() } label: {
                    Text(model.modality.requiredAnchors.isEmpty ? (model.modality == .selectorizedCam ? "查看曲线" : "开始分析") : "下一步：标点")
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(model.canContinue ? Color.primary : Color(.systemGray4)))
                        .foregroundStyle(Color(.systemBackground))
                }
                .buttonStyle(.plain)
                .disabled(!model.canContinue)
                Text("第一帧 = 动作开始。手机放稳，从侧面拍，录完整的 2~3 次。")
                    .font(.caption).foregroundStyle(.tertiary)
                Text("全部在手机上算，视频不上传")
                    .font(.caption).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .onAppear { level.start() }
        .onDisappear { level.stop() }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let m = try? await item.loadTransferable(type: PickedMovie.self) { await model.load(m.url, roll: 0) }
                else { model.error = "视频读不出来，换一段试试" }
                pick = nil
            }
        }
        .onChange(of: pickEmpty) { _, item in
            guard let item else { return }
            Task {
                if let m = try? await item.loadTransferable(type: PickedMovie.self) {
                    await model.loadEmptyBarVideo(m.url, roll: 0)
                }
                pickEmpty = nil
            }
        }
        .fullScreenCover(isPresented: $camera) {
            VideoCamera { url in
                let roll = level.endRecording()
                camera = false
                if let url { Task { await model.load(url, roll: roll) } }
            }
            .ignoresSafeArea()
            .onAppear { level.beginRecording() }
        }
        .sheet(isPresented: $showMachines) { machinePicker }
    }

    // 视频
    @ViewBuilder private var videoSection: some View {
        if let img = model.firstFrame {
            HStack(spacing: 12) {
                Image(decorative: img, scale: 1).resizable().scaledToFill()
                    .frame(width: 72, height: 96).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("视频已选好").font(.subheadline.bold())
                    Text(model.gravityRoll != 0 ? "录的时候歪了 \(Int(abs(model.gravityRoll * 180 / .pi).rounded()))°，会自动校正" : "第一帧会作为动作开始")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        Button("重录") { camera = true }
                        PhotosPicker("换一段", selection: $pick, matching: .videos)
                    }
                    .font(.caption.bold()).tint(resistanceAccent)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        } else {
            HStack(spacing: 10) {
                Button { camera = true } label: {
                    Label("录一段", systemImage: "video.fill").font(.headline).frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary))
                        .foregroundStyle(Color(.systemBackground))
                }
                .buttonStyle(.plain)
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                PhotosPicker(selection: $pick, matching: .videos) {
                    Label("从相册选", systemImage: "photo.on.rectangle").font(.headline).frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                        .foregroundStyle(Color.primary)
                }
            }
        }
    }

    private var whatItTellsCard: some View {
        let items = [
            "这台机器哪里最重，和你哪里最有力对不对得上",
            "你的动作幅度有没有用满",
            "座椅、站位怎么调更合适"
        ]
        return VStack(alignment: .leading, spacing: 8) {
            Text("会告诉你")
                .font(.footnote.bold())
                .foregroundStyle(.secondary)
            ForEach(Array(items.enumerated()), id: \.offset) { idx, text in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(idx + 1)")
                        .font(.caption2.bold())
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color(hex: 0x2f9e44)))
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func icon(_ m: EquipmentModality) -> String {
        switch m {
        case .plateLoadedLever: return "gearshape.2.fill"
        case .plateLinkage: return "link.circle.fill"
        case .cablePulley: return "point.topleft.down.to.point.bottomright.curvepath"
        case .freeWeight: return "dumbbell.fill"
        case .selectorizedCam: return "square.stack.3d.up.fill"
        }
    }

    private func modeRow(_ m: EquipmentModality) -> some View {
        let on = model.modality == m
        return Button { withAnimation(.easeOut(duration: 0.15)) { model.modality = m } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon(m)).font(.system(size: 17)).frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(.tertiarySystemFill)))
                    .foregroundStyle(on ? resistanceAccent : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.title).font(.subheadline.bold()).foregroundStyle(.primary)
                        if m == .plateLinkage {
                            Text("新")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(resistanceAccent))
                        }
                    }
                    Text(m.subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if on { Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(resistanceAccent) }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(on ? resistanceAccent : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    // 自动识别
    @ViewBuilder private var recognizeRow: some View {
        HStack(spacing: 6) {
            Text("不确定？").font(.caption).foregroundStyle(.secondary)
            Button(model.recognizing ? "正在认…" : "用第一帧自动认") { model.recognize() }
                .font(.caption.bold()).tint(resistanceAccent)
                .disabled(model.firstFrame == nil || model.recognizing)
        }
        .frame(maxWidth: .infinity)
        if let r = model.recognition {
            switch r {
            case .confident(let p, let c):
                note("认出来是「\(p.name)」（\(Int(c * 100))% 把握），已经帮你选好了")
            case .needsManualPick(let cands):
                VStack(alignment: .leading, spacing: 6) {
                    note(cands.isEmpty ? "没认出来，请手动选器械类型" : "不太确定，是下面哪个？")
                    chips(cands.compactMap(\.profile), title: { p in p.name }, selected: model.machine) { p in
                        model.machine = p; model.modality = p.modality
                        if model.name.isEmpty { model.name = p.name }
                    }
                }
            case .unavailable:
                note("器械识别模型还没装进 App，先手动选上面的类型。挂片和绳索器械点几下就能算")
            }
        }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.caption).foregroundStyle(.secondary)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
    }

    // 各模式的补充选项
    @ViewBuilder private var options: some View {
        switch model.modality {
        case .freeWeight:
            section("做的什么动作") {
                chips(FreeWeightExercise.allCases, title: { $0.title }, selected: model.exercise) { model.exercise = $0 }
            }
            Text("按\(model.exercise.pivotJoint.title)和手腕自动认，不用点").font(.caption).foregroundStyle(.secondary)
        case .cablePulley:
            section("绕哪个关节转") {
                chips([BodyJoint.shoulder, .elbow, .hip, .knee], title: { $0.title }, selected: model.cableJoint) { model.cableJoint = $0 }
            }
            muscleSection
        case .plateLoadedLever:
            emptyBarSection
            muscleSection
        case .plateLinkage:
            howToFilmCard
            emptyBarSection
            muscleSection
        case .selectorizedCam:
            section("哪台器械") {
                Button { showMachines = true } label: {
                    HStack {
                        Text(model.machine?.name ?? "选一台器械").font(.subheadline.bold())
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                }
                .buttonStyle(.plain)
            }
            Text("插片器械不用视频，按型号查本地曲线库").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var howToFilmCard: some View {
        let tips = [
            "从正侧面拍，别斜着拍",
            "挂片和你的手都要在画面里",
            "第一帧就是动作开始",
            "手机放稳（架子或靠墙），别手持",
            "在挂片中心贴一块亮色胶布，追踪更稳",
            "发力 2 秒左右，做 3 次以上",
        ]
        return VStack(alignment: .leading, spacing: 6) {
            Text("怎么拍更准")
                .font(.footnote.bold())
                .foregroundStyle(.secondary)
            ForEach(Array(tips.enumerated()), id: \.offset) { idx, text in
                HStack(alignment: .top, spacing: 6) {
                    Text("\(idx + 1).")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .foregroundStyle(resistanceAccent)
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var emptyBarSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("空杆自重校准（可选）")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                if model.emptyBarCurve != nil, model.emptyBarKg > 0 {
                    Text("已算进空杆 \(Int(model.emptyBarKg.rounded())) 公斤")
                        .font(.caption2.bold())
                        .foregroundStyle(Color(hex: 0x2f9e44))
                }
            }
            HStack(spacing: 8) {
                PhotosPicker(selection: $pickEmpty, matching: .videos) {
                    Label(model.emptyBarCurve == nil ? "先录空杆（更准，可跳过）" : "换一段空杆视频", systemImage: "scalemass")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.tertiarySystemFill)))
                        .foregroundStyle(.primary)
                }
                if model.emptyBarCurve != nil {
                    HStack(spacing: 4) {
                        TextField("空杆kg", value: $model.emptyBarKg, format: .number)
                            .keyboardType(.decimalPad)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 64)
                        Text("kg").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var muscleSection: some View {
        section("主要练哪块肌肉（选了会画出肌肉发力曲线）") {
            chips(MuscleProfileKind.allCases, title: { $0.title }, selected: model.muscle) { k in
                model.muscle = model.muscle == k ? nil : k
            }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.bold()).foregroundStyle(.secondary)
            content()
        }
    }

    private func chips<T: Hashable>(_ items: [T], title: @escaping (T) -> String, selected: T?, tap: @escaping (T) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items, id: \.self) { it in
                    let on = it == selected
                    Button { tap(it) } label: {
                        Text(title(it)).font(.footnote.weight(on ? .bold : .regular))
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Capsule().fill(on ? Color.primary : Color(.secondarySystemGroupedBackground)))
                            .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var machinePicker: some View {
        NavigationStack {
            List(model.library.profiles) { p in
                Button {
                    model.machine = p
                    if model.name.isEmpty { model.name = p.name }
                    showMachines = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.body.bold()).foregroundStyle(.primary)
                            Text(p.modality.title + " · " + p.muscleProfile.title).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ResistancePhysicsEngine.classify(p.defaultCurve).pattern.title).font(.caption).foregroundStyle(resistanceAccent)
                    }
                }
            }
            .navigationTitle("选器械")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { showMachines = false } } }
        }
    }
}
