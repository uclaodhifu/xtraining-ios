import SwiftUI
import PencilKit

private struct ExerciseHistory: Equatable {
    let prevWorkoutDate: String?
    let prevExercise: Exercise?
    let lastSetup: String?
    let allBest: Double?
    /// 以前几次这个动作的组（旧 → 新，最多 6 次），算结论胶囊里的「减载」和今天目标
    var recentSets: [[SetRow]] = []
    /// 今天每组的参考值（SetTargetPlanner）：灰色提示、打勾填入、休息条、锁屏卡都用它
    var reference: Exercise? = nil
}

// 记录一次训练：练的时候一屏一个动作（FocusRecordView），点「全部动作」是训练本样式的整张表。左边动作和组，中间是以前几次，最右一列今天填
struct EntryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var workout: Workout
    @State private var newName = ""
    @State private var confirmDelete = false
    @State private var original: Workout          // 打开时的样子，用来判断改没改
    @State private var closed = false            // 已经保存或删除了
    @State private var isNewAtOpen = true        // 进页面时算一次，保存后置 false
    @State private var resumed: Bool             // 今天存过但还没练完，接着练：也用一屏一个动作
    @State private var history: [String: ExerciseHistory] = [:]
    @State private var draftSaveTask: Task<Void, Never>? = nil
    @State private var showMore = false
    @State private var plateFor: String? = nil
    @State private var infoFor: LibEx? = nil
    @State private var dragging: UUID? = nil
    @State private var writing: WriteCell? = nil   // 正在手写的格子
    @State private var addingByHand = false        // 全部手写模式：手写加动作
    @State private var nameInk: PKDrawing? = nil
    @State private var inkTick = 0
    @AppStorage(InputMode.key) private var inputMode = InputMode.standard
    @State private var restored: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var vClass
    @AppStorage("xt.entryLandscape") private var alwaysLand = false   // 我 → 记录时总是横屏
    @State private var land = false            // 横屏记录
    @State private var prevLock: UIInterfaceOrientationMask = .portrait
    @State private var askName = false         // 横屏里加动作：弹个输入框
    @State private var editingSetupID: UUID? = nil
    @FocusState private var setupFocus: UUID?  // 正在写哪个动作的器械设置
    @AppStorage(PetBus.enabledKey) private var petOn = true   // 像素大队长陪练
    @AppStorage(AutoRest.enabledKey) private var autoRestOn = true
    @State private var doneSets = 0                // 写了次数的组数：变多了 = 刚做完一组
    @State private var prNames: Set<String> = []   // 已经庆祝过新纪录的动作
    @State private var autoRestFired: Set<UUID> = []
    @State private var autoRestNotice: String? = nil
    @State private var autoRestNoticeTask: Task<Void, Never>? = nil
    @State private var lastDoneExerciseID: UUID? = nil
    @State private var lastRestTrigger: EntryFlowLogic.RestTrigger? = nil
    @State private var nextSyncTask: Task<Void, Never>? = nil
    @State private var scrollTarget: UUID? = nil
    @State private var scrollTargetTask: Task<Void, Never>? = nil
    @State private var undo: UndoItem? = nil
    @State private var openSwipeID: UUID? = nil
    @State private var keyboardVisible = false
    @State private var machineCaptureFor: String? = nil
    @State private var machineDemoSeed: MachineRecognizeSheet.DemoSeed? = nil
    @State private var machineViewFor: String? = nil
    @State private var showSessionMusic = false
    @State private var coachTargetID: UUID? = nil
    @State private var timedRun: TimedRun? = nil
    @State private var typedTimedSets: Set<UUID> = []
    @State private var timedVersion = 0
    @State private var activeSummary: WorkoutSummary? = nil
    @State private var showExercisePicker = false
    // 新记录页（一屏一个动作）
    @State private var showList: Bool          // 点「全部动作」看整张表
    @State private var focusEvent: FocusEvent? = nil
    @State private var showSwap = false
    @State private var replacingName: String? = nil   // 自己写的动作正在换成动作库的
    @State private var barTarget: BarTarget? = nil   // 正在拍 / 看轨迹的那一组
    @State private var swapPicking = false     // 动作库这次是用来换动作，不是加动作
    @State private var confirmFinish = false
    @State private var focusTyping: FocusField? = nil
    @State private var typed = ""
    enum FocusField: String, Identifiable { case weight, reps; var id: String { rawValue } }
    private let initialScrollToExerciseID: UUID?
    @Environment(\.colorScheme) private var colorScheme

    init(workout: Workout, initialScrollToExerciseID: UUID? = nil) {
        _workout = State(initialValue: workout)
        _original = State(initialValue: workout)
        _restored = State(initialValue: !workout.exercises.isEmpty && EntryDraft.load()?.id == workout.id)
        self.initialScrollToExerciseID = initialScrollToExerciseID
        _resumed = State(initialValue: Self.resumesToday(workout))
        _showList = State(initialValue: Self.opensInList(workout, demoScreen: DemoMode.screen))
        _lastDoneExerciseID = State(initialValue: initialScrollToExerciseID)
    }

    private var dateBinding: Binding<Date> {
        Binding(get: { Day.date(workout.date) }, set: { workout.date = Day.str($0) })
    }
    private let labelW: CGFloat = 40
    private let histW: CGFloat = 68

    private var navTitleText: String {
        if !workout.title.trimmingCharacters(in: .whitespaces).isEmpty {
            return workout.title
        }
        if !workout.parts.isEmpty {
            return DataVocab.partsJoined(workout.parts, separator: " · ")
        }
        return isNewAtOpen ? String(localized: "Log Workout") : String(localized: "Edit Workout")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                entryWithLifecycle
                if let summary = activeSummary {
                    WorkoutSummaryView(
                        summary: summary,
                        mood: $workout.mood,
                        note: $workout.note,
                        readOnly: false,
                        onBack: {
                            withAnimation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.36, dampingFraction: 0.86)) {
                                activeSummary = nil
                            }
                        },
                        onConfirm: {
                            finishFromSummary()
                        }
                    )
                    .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
                }
            }
                .interactiveDismissDisabled(activeSummary != nil || (isNewAtOpen && !workout.exercises.isEmpty))
                .navigationTitle(navTitleText)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(activeSummary == nil && !focusMode ? .visible : .hidden, for: .navigationBar)
                .toolbar { entryToolbar }
                .sheet(item: $infoFor) { ExerciseInfoSheet(ex: $0) }
                .sheet(isPresented: $showExercisePicker) {
                    ExercisePickerSheet(
                        existingNames: Set(workout.exercises.map(\.name)),
                        initialPart: workout.parts.first(where: { $0 != "有氧" }),
                        initialPicked: DemoMode.screen == "log-pr4-picker-selected" ? ["上斜卧推", "蝴蝶机夹胸"] : []
                    ) { picked in
                        if swapPicking {
                            swapPicking = false
                            if let first = picked.first { swapCurrent(to: first) }
                            for name in picked.dropFirst() { add(name) }
                            return
                        }
                        let wasEmpty = workout.exercises.isEmpty
                        for name in picked {
                            add(name)
                        }
                        // 刚选好今天练什么：直接进一屏一个动作
                        if wasEmpty { withAnimation(.snappy) { showList = false } }
                    }
                    .onDisappear { swapPicking = false }
                }
                .sheet(isPresented: $showSwap) { swapSheet }
                .sheet(item: Binding(get: { replacingName.map(StrID.init) }, set: { replacingName = $0?.id })) { t in
                    ReplaceExerciseSheet(from: t.id) { didReplace($0) }
                }
                .overlay(alignment: .top) {
                    // 一屏一个动作时底部没有撤销条，放在顶上
                    if focusMode, activeSummary == nil { UndoBar(item: $undo).padding(.top, 56) }
                }
                .confirmationDialog(finishPrompt, isPresented: $confirmFinish, titleVisibility: .visible) {
                    Button("End Workout") { save() }
                    Button("Keep Training", role: .cancel) {}
                }
                .alert(focusTyping == .weight ? Text("Weight") : Text("Reps"), isPresented: Binding(get: { focusTyping != nil }, set: { if !$0 { focusTyping = nil } })) {
                    TextField("", text: $typed).keyboardType(.decimalPad)
                    Button("Done") { commitTyped() }
                    Button("Cancel", role: .cancel) { focusTyping = nil }
                }
                .sheet(item: Binding(get: { plateFor.map(StrID.init) }, set: { plateFor = $0?.id })) { m in
                    PlateSettings(name: m.id).presentationDetents([.medium])
                }
                .sheet(item: Binding(
                    get: { machineCaptureFor.map(StrID.init) },
                    set: { if $0 == nil { machineCaptureFor = nil; machineDemoSeed = nil } }
                )) { m in
                    MachineRecognizeSheet(exerciseName: m.id, demoSeed: machineDemoSeed)
                }
                .fullScreenCover(item: Binding(
                    get: { machineViewFor.map(StrID.init) },
                    set: { if $0 == nil { machineViewFor = nil } }
                )) { m in
                    if let info = store.machineInfo[m.id] {
                        MachinePhotoViewer(exerciseName: m.id, info: info) {
                            machineDemoSeed = nil
                            machineCaptureFor = m.id
                        }
                    }
                }
                .fullScreenCover(item: $barTarget) { barSheet($0) }
                .alert("Add Exercise", isPresented: $askName) {
                    TextField("e.g. Bench Press", text: $newName)
                    Button("Add") { add(newName); newName = ""; focusFirstEmpty() }
                    Button("Cancel", role: .cancel) { newName = "" }
                }
                .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { closed = true; store.delete(workout); dismiss() }
                }
                .sheet(isPresented: $showSessionMusic) {
                    if let sess = WorkoutMusicStore.shared.session(for: workout.id) ?? WorkoutMusicRecorder.shared.activeSession {
                        let dur = max(10, workout.setCount * 4)
                        let sub = AppLang.isChinese
                            ? "\(Day.label(workout.date)) · \(dur) 分钟 · \(workout.setCount) 组 · \(Int(workout.volume.rounded())) kg"
                            : "\(Day.label(workout.date)) · \(dur)m · \(workout.setCount) sets · \(Int(workout.volume.rounded())) kg"
                        WorkoutMusicDetailSheet(session: sess, workoutSubtitle: sub)
                    }
                }
                .sheet(item: Binding(
                    get: { coachTargetID.map(UUIDIdent.init) },
                    set: { if $0 == nil { coachTargetID = nil } }
                )) { target in
                    let activeEx = workout.exercises.first(where: { $0.id == target.id })
                    let exName = activeEx.map { DataVocab.exercise($0.name) } ?? ""
                    let setNo = max(1, (activeEx?.sets.filter { $0.isDone }.count ?? 0) + 1)
                    let ctxText: String? = exName.isEmpty
                        ? nil
                        : (AppLang.isChinese ? "\(exName)，第 \(setNo) 组" : "\(exName), Set \(setNo)")
                    CoachView(
                        current: workout,
                        initialPrompt: AppLang.isChinese ? "这个动作" : "About this exercise: ",
                        viewingContext: ctxText
                    )
                }
        }
        .toggleStyle(GreenSwitch())
    }

    private var entryWithLifecycle: some View {
        entryScrollHost
            .background(PageBackground())
            .onChange(of: workout) { _, w in handleWorkoutChange(w) }
            // 心率降到恢复线提前结束休息：告诉用户为什么停了，不然看起来像倒计时自己停了
            .onReceive(RestTimer.shared.$hrHit.dropFirst().compactMap { $0 }) { b in
                showAutoRestNotice(
                    AppLang.isChinese ? "心率已降到 \(b)，休息提前结束" : "HR down to \(b) · Rest ended early",
                    seconds: 3
                )
            }
            .onChange(of: workout.exercises.map(\.name)) { _, _ in refreshHistory() }
            .onChange(of: workout.date) { _, _ in refreshHistory() }
            .onChange(of: phase) { _, p in
                // 接着练的训练已经在记录里，切到后台先存一次，免得被系统关掉丢了
                if p != .active, !isNewAtOpen, resumed, !closed, workout != original, !workout.exercises.isEmpty {
                    store.upsert(workout)
                }
                if p != .active, isNewAtOpen, !closed, !workout.exercises.isEmpty || !workout.note.isEmpty {
                    draftSaveTask?.cancel()
                    EntryDraft.save(workout)
                }
            }
            .onAppear(perform: handleAppear)
            .onReceive(GymStore.shared.$location) { _ in
                if isNewAtOpen && workout.gym == nil, let g = GymStore.shared.suggestion() { workout.gym = g }
            }
            .onDisappear(perform: handleDisappear)
    }

    private var entryScrollHost: some View {
        ScrollViewReader { proxy in
            Group {
                if wide {
                    landBody
                } else if focusMode {
                    focusBody
                } else {
                    portraitScrollBody
                }
            }
            .overlay {
                if FeatureFlags.coachChat && petOn && !wide && !focusMode && !DemoMode.active { FloatingPet(topInset: 4, bottomInset: 8) }
            }
            .safeAreaInset(edge: .bottom) {
                bottomInsetBar
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardVisible = true
                if openSwipeID != nil { openSwipeID = nil }
                if PadFix.editing { return }
                if writing != nil || addingByHand {
                    BugLog.add("键盘弹出，收起手写板")
                    withAnimation(.snappy) { writing = nil; addingByHand = false }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardVisible = false
            }
            .onChange(of: writing) { _, c in
                if c != nil, openSwipeID != nil { openSwipeID = nil }
                if let c { withAnimation(.snappy) { proxy.scrollTo(c.set, anchor: .center) } }
            }
            .onChange(of: wide) { _, isWide in
                if isWide && timedRun != nil {
                    commitRunningTimedSetIfNeeded(triggerRest: false)
                }
            }
            .onChange(of: scrollTarget) { _, id in
                guard let id else { return }
                if Motion.reduce {
                    proxy.scrollTo(id, anchor: .center)
                } else {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { proxy.scrollTo(id, anchor: .center) }
                }
                scrollTarget = nil
            }
        }
    }

    private var portraitScrollBody: some View {
        ScrollView {
            VStack(spacing: 16) {
                if restored && isNewAtOpen { draftBanner }
                if !workout.exercises.isEmpty {
                    workoutProgressHeader
                }
                if workout.exercises.isEmpty {
                    topCard
                }
                notebook
                addCard
                if !workout.exercises.isEmpty {
                    topCard
                }
                GymLocationCard(gym: $workout.gym)
                noteCard
                if FeatureFlags.workoutMusic,
                   let sess = WorkoutMusicStore.shared.session(for: workout.id) ?? WorkoutMusicRecorder.shared.activeSession,
                   !sess.tracks.isEmpty {
                    Button {
                        Haptic.tap()
                        showSessionMusic = true
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(
                                artworkData: sess.favoriteTrack?.artworkData,
                                tintHex: sess.favoriteTrack?.artworkTintHex ?? 0xD63BA8,
                                size: 42,
                                radius: 10
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sess.favoriteTrack?.title ?? (AppLang.isChinese ? "本次音乐" : "Workout Music"))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(AppLang.isChinese ? "本次音乐 · \(sess.tracks.count) 首" : "Session Music · \(sess.tracks.count) tracks")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color(.secondarySystemGroupedBackground))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if !isNewAtOpen {
                    Button("Delete Workout", role: .destructive) { confirmDelete = true }
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 40)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .dropDestination(for: CardDrag.self) { _, _ in dragging = nil; return true }
    }

    private var workoutProgressHeader: some View {
        let strengthExercises = workout.exercises.filter { !$0.isCardio }
        let totalSets = strengthExercises.reduce(0) { $0 + $1.sets.count }
        let checkedSets = strengthExercises.reduce(0) { $0 + $1.sets.filter(\.isDone).count }
        let progress: Double = totalSets > 0 ? min(1, Double(checkedSets) / Double(totalSets)) : 0
        let totalVolKg = strengthExercises
            .filter { !$0.isTimed }
            .flatMap(\.sets)
            .filter { $0.isDone || checkedSets == 0 }
            .reduce(0.0) { $0 + $1.weight * $1.reps }
        let volDisp = Int(WU.display(totalVolKg).rounded())
        let volFormatted = NumberFormatter.localizedString(from: NSNumber(value: volDisp), number: .decimal)
        let isZh = AppLang.isChinese
        let dark = (colorScheme == .dark)

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(
                    isZh
                        ? "\(checkedSets) / \(totalSets) 组 · \(volFormatted) \(WU.unit)"
                        : "\(checkedSets) / \(totalSets) sets · \(volFormatted) \(WU.unit)"
                )
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .center)

            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(dark ? 0.12 : 0.08))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(progress > 0 ? 6 : 0, g.size.width * progress))
                }
            }
            .frame(height: 4)
            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: progress)
        }
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private var bottomInsetBar: some View {
        if wide || (focusMode && writing == nil) {
            EmptyView()
        } else if addingByHand {
            HandPad(value: $newName, title: String(localized: "Handwrite Exercise"), textMode: true, nextLabel: String(localized: "Add Exercise"),
                    onInk: { nameInk = $0 }, onNext: { addByHand() },
                    onClose: { withAnimation(.snappy) { addingByHand = false } })
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let c = writing {
            let isTimedCell = workout.exercises.first(where: { $0.id == c.ex })?.isTimed ?? false
            HandPad(value: cellBinding(c), title: cellTitle(c), plus: !c.weight && !isTimedCell,
                    onInk: { saveInk(c, $0) },
                    onNext: {
                        // 一屏一个动作时只有点「完成第 N 组」才算做完，写完数字不自动开始休息
                        if focusMode {
                            withAnimation(.snappy) { writing = c.weight ? WriteCell(ex: c.ex, set: c.set, weight: false) : nil }
                            return
                        }
                        if !c.weight { finishedEditing(exID: c.ex, setID: c.set) }
                        nextCell(c)
                    },
                    onClose: {
                        if !focusMode { finishedEditing(exID: c.ex, setID: c.set) }
                        withAnimation(.snappy) { writing = nil }
                    })
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            VStack(spacing: 8) {
                if let notice = autoRestNotice {
                    autoRestBanner(notice)
                        .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
                UndoBar(item: $undo)
                RestBar(exercise: workout.exercises.last?.name ?? "")
            }
            .padding(.top, 6)
            .background(
                LinearGradient(
                    colors: [
                        Theme.bg(colorScheme).opacity(0.0),
                        Theme.bg(colorScheme).opacity(0.92),
                        Theme.bg(colorScheme),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
            )
            .animation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.78), value: autoRestNotice)
        }
    }

    static func leadingButtonTitle(isNew: Bool, hasExercises: Bool, note: String) -> String {
        guard isNew else { return String(localized: "Close") }
        let hasContent = hasExercises || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasContent ? String(localized: "Minimize") : String(localized: "Cancel")
    }

    @ToolbarContentBuilder
    private var entryToolbar: some ToolbarContent {
        if focusAvailable {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    Haptic.tap()
                    if !isNewAtOpen { resumed = true }
                    withAnimation(.snappy) { showList = false }
                } label: {
                    // 系统会把工具栏里的 Label 压成一个箭头，看不出能回去，所以文字单独排
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward").font(.system(size: 15, weight: .semibold))
                        Text("Current Set").font(.system(size: 17)).fixedSize()
                    }
                }
                .accessibilityLabel("Back to Current Set")
                .tint(Color.secondary)
                .accessibilityIdentifier("entryBackToFocusButton")
            }
        } else {
        ToolbarItem(placement: .cancellationAction) {
            Button(Self.leadingButtonTitle(isNew: isNewAtOpen, hasExercises: !workout.exercises.isEmpty, note: workout.note)) {
                dismiss()
            }
            .foregroundStyle(Color.secondary)
            .tint(Color.secondary)
            .accessibilityIdentifier("entryCancelButton")
        }
        }
        if UIDevice.current.userInterfaceIdiom == .phone {
            ToolbarItem(placement: .topBarTrailing) {
                Button { setLand(!land) } label: {
                    Label(land ? String(localized: "Portrait") : String(localized: "Landscape"), systemImage: land ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                        .labelStyle(.titleAndIcon).font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                .tint(Color.secondary)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(wide ? String(localized: "Done") : String(localized: "Save")) { save() }
                .bold()
                .foregroundStyle(Theme.accent)
                .tint(Theme.accent)
                .disabled(workout.exercises.isEmpty && workout.parts.isEmpty)
                .accessibilityIdentifier("entrySaveButton")
        }
        ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { hideKeyboard() } }
    }

    private func handleWorkoutChange(_ w: Workout) {
        petReact(w)
        scheduleNextUpSync()
        guard isNewAtOpen else { return }
        draftSaveTask?.cancel()
        if w.exercises.isEmpty && w.note.isEmpty {
            EntryDraft.clear()
        } else {
            draftSaveTask = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                EntryDraft.save(w)
            }
        }
    }

    private func scheduleNextUpSync() {
        guard let trigger = lastRestTrigger,
              RestTimer.shared.hasActiveWorkoutCard,
              !RestTimer.shared.isManualRest else { return }
        nextSyncTask?.cancel()
        nextSyncTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            syncNextUpToRestTimer(trigger: trigger)
        }
    }

    private func syncNextUpToRestTimer(trigger: EntryFlowLogic.RestTrigger) {
        guard RestTimer.shared.hasActiveWorkoutCard,
              !RestTimer.shared.isManualRest else { return }
        let pending = EntryFlowLogic.pendingUncheckedSetID(
            trigger: trigger,
            in: workout.exercises,
            autoRestFired: autoRestFired
        )
        let nextInfo = EntryFlowLogic.nextRestInfo(
            in: workout.exercises,
            justDoneExID: trigger.exID,
            excludingSetID: pending
        ) { name in
            lookupHistory(for: name).reference
        }
        let dayProgress = AutoRest.dayProgress(workout.exercises)
        RestTimer.shared.updateNext(
            nextWeight: nextInfo.nextWeight,
            nextReps: nextInfo.nextReps,
            nextExercise: nextInfo.nextExercise,
            nextSetLabel: nextInfo.nextSetLabel,
            nextIndex: nextInfo.nextIndex,
            nextTotal: nextInfo.nextTotal,
            allSetsDone: nextInfo.allSetsDone,
            daySetsDone: dayProgress.done,
            daySetsTotal: dayProgress.total
        )
    }

    private func handleAppear() {
        isNewAtOpen = !store.workouts.contains { $0.id == workout.id }
        // 休息日又新开了训练：以刚点的为准
        if isNewAtOpen, workout.date == Day.today, store.restDays.contains(Day.today) { store.setRest(false) }
        refreshHistory()
        BugLog.add("页面 " + (isNewAtOpen ? "开始训练" : "修改训练") + "，输入方式 \(inputMode)")
        prevLock = AppDelegate.lock
        doneSets = Self.filledSets(workout)
        prNames = currentPRs(workout)
        if isNewAtOpen || resumed {
            autoRestFired = Set(
                workout.exercises
                    .filter { !$0.isCardio }
                    .flatMap(\.sets)
                    .filter(\.isDone)
                    .map(\.id)
            )
        } else {
            autoRestFired = AutoRest.initialFired(workout)
        }
        HeartLive.shared.inEntry = true
        HeartLive.shared.start(source: "EntryView")
        registerWorkoutLiveSession()
        if FeatureFlags.workoutMusic && (isNewAtOpen || workout.date == Day.today) {
            WorkoutMusicRecorder.shared.start(workoutID: workout.id, title: workout.displayTitle, date: workout.date)
        }
        if alwaysLand && UIDevice.current.userInterfaceIdiom == .phone { setLand(true) }
        if !focusMode, let targetExID = initialScrollToExerciseID,
           let targetSetID = workout.exercises.first(where: { $0.id == targetExID })?.sets.first?.id {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                scrollTarget = targetSetID
            }
        }
        if isNewAtOpen && workout.gym == nil && GymStore.shared.lastGym != nil { GymStore.shared.locate() }
        if DemoMode.screen == "log-autorest" {
            let exName = workout.exercises.first?.name ?? "卧推"
            let exLb = WU.lb(for: exName)
            let exUnit = WU.symbol(for: exName)
            let sampleW = exLb ? "215 \(exUnit)" : "97.5 \(exUnit)"
            RestTimer.shared.seedDemo(
                remaining: 88,
                preset: 90,
                exercise: exName,
                setIndex: 2,
                setTotal: 4,
                nextWeight: sampleW,
                nextReps: 8,
                nextSetLabel: "3",
                nextIndex: 3,
                nextTotal: 4
            )
        } else if DemoMode.screen == "log-pr1-switch" {
            lastDoneExerciseID = workout.exercises.first?.id
        } else if DemoMode.screen == "log-pr1-swipe-undo" {
            if let lastSet = workout.exercises.first?.sets.last {
                openSwipeID = lastSet.id
            }
            undo = UndoItem(message: EntryFlowLogic.deleteSetMessage(label: "3")) {}
        } else if DemoMode.screen == "log-pr2-timed" {
            RestTimer.shared.stop()
            if let ex = workout.exercises.first, ex.sets.count > 1 {
                timedRun = TimedRun(
                    exID: ex.id,
                    setID: ex.sets[1].id,
                    startedAt: Date().addingTimeInterval(-42),
                    target: 60
                )
            }
        } else if DemoMode.screen == "log-pr2-summary" {
            RestTimer.shared.stop()
            activeSummary = WorkoutSummary.build(workout: workout, history: store.workouts)
        } else if DemoMode.screen == "log-pr4-picker" || DemoMode.screen == "log-pr4-picker-selected" {
            RestTimer.shared.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                showExercisePicker = true
            }
        } else if DemoMode.screen == "log-machine-recognize" {
            let exName = workout.exercises.first?.name ?? "坐姿推胸"
            let sample = MachineDemoSupport.makeSamplePhoto()
            let lib = MachineProfileLibrary.load()
            machineDemoSeed = MachineRecognizeSheet.DemoSeed(
                image: sample,
                candidates: [
                    EquipmentPrediction(label: "坐姿推胸机", confidence: 0.86, profile: lib.match("坐姿推胸")),
                    EquipmentPrediction(label: "蝴蝶机", confidence: 0.09, profile: lib.match("蝴蝶机")),
                    EquipmentPrediction(label: "史密斯机", confidence: 0.03, profile: lib.match("史密斯机")),
                ],
                brand: "ROSEN",
                model: "VERTICAL CHEST"
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                machineCaptureFor = exName
            }
        }
    }

    private func handleDisappear() {
        BugLog.add("关掉 训练页")
        commitRunningTimedSetIfNeeded(triggerRest: false)
        UIApplication.shared.isIdleTimerDisabled = false
        draftSaveTask?.cancel()
        draftSaveTask = nil
        scrollTargetTask?.cancel()
        scrollTargetTask = nil
        nextSyncTask?.cancel()
        nextSyncTask = nil
        autoRestNoticeTask?.cancel()
        autoRestNoticeTask = nil
        HeartLive.shared.inEntry = false
        if RestTimer.shared.running {
            RestTimer.shared.detachWorkoutSessionKeepingRest()
        } else {
            RestTimer.shared.endWorkoutActivity()
            HeartLive.shared.stopLater(reason: "leaveEntry")
        }
        if FeatureFlags.workoutMusic {
            WorkoutMusicRecorder.shared.stopPollingOnly()
        }
        if land { Orientation.set(prevLock) }
        autoSave()
        if isNewAtOpen, !closed, !workout.exercises.isEmpty || !workout.note.isEmpty { EntryDraft.save(workout) }
    }

    // MARK: 一屏一个动作

    /// 空训练先进整张表（选动作）；截图用的旧页面也还是整张表
    static func opensInList(_ w: Workout, demoScreen: String?) -> Bool {
        if let s = demoScreen, s.hasPrefix("log") || s.hasPrefix("ex-unit") { return true }
        return !w.exercises.contains { !$0.isCardio }
    }

    /// 今天的、还有力量组没做完的训练；以前的日期一律用整张表改
    static func resumesToday(_ w: Workout, today: String = Day.today) -> Bool {
        guard w.date == today else { return false }
        let p = AutoRest.effectiveProgress(in: w.exercises)
        return p.done < p.total
    }

    private var focusAvailable: Bool {
        (isNewAtOpen || resumed || Self.resumesToday(workout)) && !wide && workout.exercises.contains { !$0.isCardio && !$0.sets.isEmpty }
    }

    private var focusMode: Bool { focusAvailable && !showList }

    /// 现在这一组；都做完了就停在最后做的动作
    private var focusPosition: (ex: Int, set: Int, allDone: Bool)? {
        if let id = currentActiveSetID {
            for (xi, ex) in workout.exercises.enumerated() {
                if let si = ex.sets.firstIndex(where: { $0.id == id }) { return (xi, si, false) }
            }
        }
        guard let xi = workout.exercises.firstIndex(where: { $0.id == lastDoneExerciseID })
            ?? workout.exercises.lastIndex(where: { !$0.isCardio }) else { return nil }
        return (xi, max(0, workout.exercises[xi].sets.count - 1), true)
    }

    private var focusModel: FocusModel? {
        guard let at = focusPosition else { return nil }
        let ex = workout.exercises[at.ex]
        guard ex.sets.indices.contains(at.set) else { return nil }
        let name = ex.name
        let inLb = WU.lb(for: name)
        let h = history[name]
        let got = EntryFlowLogic.resolveTargetValues(for: ex, setIndex: at.set, historyPrevExercise: h?.reference)
        let kg = Double(got.weightKg) ?? 0
        let range = ProgressJudge.repRange(for: name, template: ProgressJudge.templateReps(for: name, cycle: store.cycle))
        let prevSet = ProgressJudge.alignedPrevious(at: at.set, in: ex.sets, previous: h?.prevExercise?.sets) ?? h?.prevExercise?.sets.last
        let lastLine: String? = {
            guard let p = prevSet, !p.r.isEmpty else { return String(localized: "First time doing this") }
            if ex.isTimed { return String(localized: "Last \(TimedExercise.setLabel(p, inLb: inLb))") }
            let w = WU.displayString(fromStoredKg: p.w, inLb: inLb)
            return w.isEmpty || w == "0" ? String(localized: "Last \(p.r) reps") : String(localized: "Last \(w) × \(p.r)")
        }()
        let strength = workout.exercises.filter { !$0.isCardio }
        let timedTarget = TimedExercise.resolvedTargetSeconds(at: at.set, in: ex.sets, prevSet: prevSet)
        return FocusModel(
            exercise: ex,
            exerciseNumber: (strength.firstIndex { $0.id == ex.id } ?? 0) + 1,
            exerciseCount: strength.count,
            setIndex: at.set,
            weightKg: kg,
            weightShown: WU.display(kg, inLb: inLb),
            weightStep: ProgressJudge.step(for: name, inLb: inLb),
            unit: WU.symbol(for: name),
            inLb: inLb,
            reps: ex.isTimed ? timedTarget : (got.repsInt ?? range.low),
            lastLine: lastLine,
            isTimed: ex.isTimed,
            plateCfg: ex.isTimed ? nil : store.plateCfg[name],
            canWarmUp: kg > 0 && WarmUp.canAdd(to: ex),
            hasOpenWarmUp: ex.sets.contains { $0.normalizedTag == "W" && !$0.isDone },
            canSwap: ex.sets.contains { !$0.isDone },
            needsArt: ExerciseReplace.lacksArt(name),
            canFilm: !ex.isTimed && ex.sets[at.set].normalizedTag != "W" && BarTrackMath.supports(name),
            allDone: at.allDone,
            handwriting: inputMode != 2,
            inkTick: inkTick
        )
    }

    @ViewBuilder
    private var focusBody: some View {
        if let m = focusModel {
            FocusRecordView(
                model: m,
                event: focusEvent,
                startedAt: DemoMode.active ? Date().addingTimeInterval(-23 * 60) : workout.createdAt > 0 ? Date(timeIntervalSince1970: workout.createdAt / 1000) : Date(),
                timedStart: timedRun?.exID == m.exercise.id ? timedRun?.startedAt : nil,
                lifted: writing != nil,
                actions: focusActions(m)
            )
        }
    }

    private func focusActions(_ m: FocusModel) -> FocusActions {
        let exID = m.exercise.id
        return FocusActions(
            minimize: { dismiss() },
            finish: { endFocus() },
            complete: { completeFocusSet(m) },
            setWeight: { v in
                edit(exID) { ex, ref in
                    FocusLogic.setWeight(WU.storeKgString(WU.toKg(v, fromLb: m.inLb)), in: &ex, at: m.setIndex, reference: ref)
                    ex.sets[m.setIndex].inkW = nil   // 改用刻度了，旧笔迹和数字对不上
                }
            },
            setReps: { r in
                edit(exID) { ex, _ in
                    ex.sets[m.setIndex].r = "\(r)"
                    ex.sets[m.setIndex].inkR = nil
                }
            },
            tapWeight: { openInput(m, weight: true) },
            tapReps: { openInput(m, weight: false) },
            swap: { showSwap = true },
            replace: { replacingName = m.exercise.name },
            warmUp: { toggleWarmUp(m) },
            film: { openBar(exID: exID, setIndex: m.setIndex) },
            showAll: { withAnimation(.snappy) { showList = true } },
            tapSet: { id in
                withAnimation(.snappy) { showList = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { scrollTarget = id }
            },
            bumpPlate: { peg, d in
                guard let cfg = store.plateCfg[m.exercise.name], m.exercise.sets.indices.contains(m.setIndex) else { return }
                bump(exBinding(exID), m.exercise.sets[m.setIndex].id, peg, d, cfg)
            },
            startTimed: {
                guard m.exercise.sets.indices.contains(m.setIndex) else { return }
                Haptic.tap(.medium)
                startTimedSet(exID: exID, setID: m.exercise.sets[m.setIndex].id, target: m.reps)
            },
            stopTimed: {
                Haptic.tap(.medium)
                commitRunningTimedSetIfNeeded(triggerRest: true)
                publishFocusEvent(exID: exID, index: m.setIndex, record: nil)
            }
        )
    }

    // MARK: 拍这一组

    /// 拍过就看结果，没拍过就去拍
    private func openBar(exID: UUID, setIndex: Int, refilm: Bool = false) {
        guard let ex = workout.exercises.first(where: { $0.id == exID }), ex.sets.indices.contains(setIndex) else { return }
        writing = nil
        barTarget = BarTarget(exID: exID, setID: ex.sets[setIndex].id, film: refilm || ex.sets[setIndex].bar == nil)
    }

    @ViewBuilder
    private func barSheet(_ target: BarTarget) -> some View {
        if let ex = workout.exercises.first(where: { $0.id == target.exID }),
           let i = ex.sets.firstIndex(where: { $0.id == target.setID }) {
            let label = SetRow.displayLabel(at: i, in: ex.sets)
            let inLb = WU.lb(for: ex.name)
            // 还没打勾的组，重量可能还是「今天目标」，没写进格子
            let kg = EntryFlowLogic.resolveTargetValues(for: ex, setIndex: i, historyPrevExercise: history[ex.name]?.reference).weightKg
            let shown = WU.displayString(fromStoredKg: kg, inLb: inLb)
            let weight: String? = shown.isEmpty || shown == "0" ? nil : "\(shown) \(WU.symbol(for: ex.name))"
            let last = BarTrackMath.previous(exercise: ex.name, weightKg: Double(kg) ?? 0, excluding: workout.id, in: store.workouts)
            if target.film {
                BarTrackFlow(exercise: ex.name, setLabel: label, weightText: weight, previous: last) { bar in
                    guard let xi = workout.exercises.firstIndex(where: { $0.id == target.exID }),
                          let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == target.setID }) else { return }
                    workout.exercises[xi].sets[si].bar = bar
                    // 次数替他填好；自己写过的不动
                    if workout.exercises[xi].sets[si].r.trimmingCharacters(in: .whitespaces).isEmpty {
                        workout.exercises[xi].sets[si].r = "\(bar.reps.count)"
                    }
                }
            } else if let bar = ex.sets[i].bar {
                BarSetResultView(exercise: ex.name, setLabel: label, weightText: weight, bar: bar, previous: last, onRefilm: {
                    barTarget = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { openBar(exID: target.exID, setIndex: i, refilm: true) }
                }) { barTarget = nil }
            }
        }
    }

    private func edit(_ exID: UUID, _ change: (inout Exercise, Exercise?) -> Void) {
        guard let xi = workout.exercises.firstIndex(where: { $0.id == exID }) else { return }
        change(&workout.exercises[xi], history[workout.exercises[xi].name]?.reference)
    }

    private func completeFocusSet(_ m: FocusModel) {
        guard let xi = workout.exercises.firstIndex(where: { $0.id == m.exercise.id }),
              workout.exercises[xi].sets.indices.contains(m.setIndex),
              !workout.exercises[xi].sets[m.setIndex].isDone else { return }
        if m.weightKg > 0 { workout.exercises[xi].sets[m.setIndex].w = WU.storeKgString(m.weightKg) }
        if workout.exercises[xi].sets[m.setIndex].r.trimmingCharacters(in: .whitespaces).isEmpty {
            workout.exercises[xi].sets[m.setIndex].r = "\(m.reps)"
        }
        workout.exercises[xi].sets[m.setIndex].done = true
        lastDoneExerciseID = m.exercise.id
        writing = nil
        Haptic.tap(.medium)
        let isWorking = workout.exercises[xi].sets[m.setIndex].normalizedTag == nil
        let h = history[m.exercise.name]
        let record = isWorking ? FocusLogic.recordLine(
            weightKg: m.weightKg,
            allBest: h?.allBest,
            lastBest: h?.prevExercise.flatMap { ProgressJudge.best($0.sets)?.weight },
            unit: m.unit, inLb: m.inLb, isChinese: AppLang.isChinese
        ) : nil
        // 最后一组做完就不用再歇了
        if AutoRest.nextUp(in: workout.exercises, anchor: m.exercise.id) != nil {
            triggerRestAfterCheck(exID: m.exercise.id, setID: m.exercise.sets[m.setIndex].id)
        } else {
            RestTimer.shared.stop()
            Haptic.success()
        }
        publishFocusEvent(exID: m.exercise.id, index: m.setIndex, record: record)
    }

    private func publishFocusEvent(exID: UUID, index: Int, record: String?) {
        guard let ex = workout.exercises.first(where: { $0.id == exID }), ex.sets.indices.contains(index), ex.sets[index].isDone else { return }
        let next = AutoRest.nextUp(in: workout.exercises, anchor: exID)
        focusEvent = FocusEvent(
            at: Date(), done: ex, doneIndex: index,
            text: FocusRecordView.setText(ex.sets[index], ex),
            record: record,
            switches: next != nil && next?.exerciseID != exID
        )
    }

    private func toggleWarmUp(_ m: FocusModel) {
        Haptic.tap()
        withAnimation(.snappy) {
            edit(m.exercise.id) { ex, _ in
                if ex.sets.contains(where: { $0.normalizedTag == "W" && !$0.isDone }) {
                    ex.sets.removeAll { $0.normalizedTag == "W" && !$0.isDone }
                } else {
                    ex.sets.insert(contentsOf: WarmUp.sets(targetKg: m.weightKg, name: ex.name, inLb: m.inLb), at: 0)
                }
            }
        }
    }

    /// 点大数字：手写就弹手写板，键盘就弹数字输入
    private func openInput(_ m: FocusModel, weight: Bool) {
        guard m.exercise.sets.indices.contains(m.setIndex) else { return }
        if inputMode == 2 {
            typed = ""
            focusTyping = weight ? .weight : .reps
        } else {
            withAnimation(.snappy) { writing = WriteCell(ex: m.exercise.id, set: m.exercise.sets[m.setIndex].id, weight: weight) }
        }
    }

    private func commitTyped() {
        defer { focusTyping = nil }
        guard let m = focusModel, let v = Double(typed.replacingOccurrences(of: ",", with: ".")), v > 0 else { return }
        if focusTyping == .weight { focusActions(m).setWeight(v) } else { focusActions(m).setReps(Int(v)) }
    }

    private var finishPrompt: String {
        let p = AutoRest.dayProgress(workout.exercises)
        return String(localized: "\(max(0, p.total - p.done)) sets left. End anyway?")
    }

    private func endFocus() {
        if focusPosition?.allDone == true || AutoRest.effectiveProgress(in: workout.exercises).done == 0 {
            // 一组都没做就点结束：等于收起，草稿留着
            if focusPosition?.allDone == true { save() } else { dismiss() }
        } else {
            confirmFinish = true
        }
    }

    @ViewBuilder
    private var swapSheet: some View {
        if let m = focusModel {
            let xi = workout.exercises.firstIndex { $0.id == m.exercise.id } ?? 0
            let next = workout.exercises[(xi + 1)...].first { !$0.isCardio && $0.sets.contains { !$0.isDone } }
            SwapExerciseSheet(
                currentName: m.exercise.name,
                nextName: next?.name,
                alternatives: SwapExercise.alternatives(
                    for: m.exercise.name, library: ExerciseLib.all,
                    existing: Set(workout.exercises.map(\.name)), trained: Set(store.allExerciseNames)
                ),
                onDoNext: {
                    withAnimation(.snappy) {
                        lastDoneExerciseID = SwapExercise.doNextFirst(in: &workout.exercises, id: m.exercise.id) ?? lastDoneExerciseID
                    }
                },
                onPick: { swapCurrent(to: $0) },
                onBrowse: {
                    swapPicking = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showExercisePicker = true }
                },
                onReplace: ExerciseReplace.isMine(m.exercise.name) ? {
                    let name = m.exercise.name
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { replacingName = name }
                } : nil
            )
        }
    }

    /// 自己写的动作换好了：存的记录已经改完，正在练的这次也改名
    private func didReplace(_ r: ExerciseReplace.Result) {
        let beforeLive = workout, beforeOriginal = original
        func refresh() {
            history[r.from] = nil
            history[r.to] = nil
            for x in workout.exercises where !x.name.isEmpty { history[x.name] = lookupHistory(for: x.name) }
            timedVersion += 1
        }
        withAnimation(.snappy) {
            original = r.apply(to: original)
            workout = r.apply(to: workout)
            focusEvent = nil
            refresh()
        }
        undo = UndoItem(message: r.message) {
            r.undo()
            withAnimation(.snappy) {
                original = beforeOriginal
                workout = ExerciseReplace.restore(workout, to: beforeLive)
                focusEvent = nil
                refresh()
            }
        }
    }

    private func swapCurrent(to name: String) {
        guard let m = focusModel else { return }
        let h = lookupHistory(for: name)
        withAnimation(.snappy) {
            if let id = SwapExercise.replace(in: &workout.exercises, id: m.exercise.id, with: name, setup: h.lastSetup) {
                history[name] = h
                lastDoneExerciseID = id
                focusEvent = nil
            }
        }
    }

    // 接着上次没保存的记录
    private var draftBanner: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Resumed unsaved draft")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Button("Clear Draft") {
                    if timedRun != nil {
                        timedRun = nil
                        UIApplication.shared.isIdleTimerDisabled = false
                    }
                    typedTimedSets.removeAll()
                    EntryDraft.clear()
                    var w = Workout(); w.parts = workout.parts
                    withAnimation(.snappy) { workout = w; restored = false }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .padding(.vertical, -10)
            }
        }
    }

    // 日期 + 部位 + 空状态下的醒目「照着上次练」
    private var topCard: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    DatePicker("", selection: dateBinding, in: ...max(Date(), Day.nowDate), displayedComponents: .date).labelsHidden()
                    Spacer()
                    TextField("Split name (optional)", text: $workout.title)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 15))
                }
                PartChips(
                    parts: Parts.all,
                    // 选「有氧」只是标记部位，不再跳计时页（12-18 用户要能直接手动填分钟）
                    selected: $workout.parts
                )
                if workout.exercises.isEmpty {
                    topCopyLastSection
                }
            }
        }
    }

    @ViewBuilder
    private var topCopyLastSection: some View {
        let isZh = AppLang.isChinese
        let strengthParts = workout.parts.filter { $0 != "有氧" }
        if strengthParts.isEmpty {
            HStack {
                Text("Pick a muscle group above to copy last session")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(HomeChipColor.surface)
            )
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(strengthParts, id: \.self) { p in
                    let sessions = store.sorted.filter {
                        $0.id != workout.id && $0.date <= workout.date && $0.parts.contains(p) && !$0.exercises(of: p).isEmpty
                    }
                    if let last = sessions.first {
                        let todo = last.exercises(of: p).filter { x in !workout.exercises.contains { $0.name == x.name } }
                        if !todo.isEmpty {
                            Button {
                                Haptic.tap(.medium)
                                for x in todo { add(x.name, sets: x.sets.count) }
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(
                                            isZh
                                                ? "带入 \(todo.count) 个动作 · \(DataVocab.part(p))"
                                                : String(localized: "Import \(todo.count) exercises · \(DataVocab.part(p))")
                                        )
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(Theme.accent)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        Text(isZh ? "照着上次 \(Day.shortDate(last.date)) 练" : "Copy Last \(DataVocab.part(p)) · \(Day.shortDate(last.date))")
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 6)
                                    Image(systemName: "arrow.uturn.backward")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Theme.accent.opacity(colorScheme == .dark ? 0.16 : 0.08))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Theme.accent.opacity(0.65), lineWidth: 1.2)
                                )
                            }
                            .buttonStyle(PressScale())

                            if let earlier = sessions.dropFirst().first(where: { $0.date != last.date }) ?? (sessions.count > 1 ? sessions[1] : nil) {
                                let earlierTodo = earlier.exercises(of: p).filter { x in !workout.exercises.contains { $0.name == x.name } }
                                if !earlierTodo.isEmpty {
                                    Button {
                                        Haptic.tap()
                                        for x in earlierTodo { add(x.name, sets: x.sets.count) }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text(
                                                AppLang.isChinese
                                                    ? "或者 照着 \(Day.shortDate(earlier.date)) 练\(DataVocab.part(p))"
                                                    : "Or copy \(Day.shortDate(earlier.date)) \(DataVocab.part(p))"
                                            )
                                            .font(.system(size: 13))
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 11, weight: .semibold))
                                        }
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 4)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 全局当前待练组：按最近打勾的动作优先找下一未完成组，排除填次数刚触发休息但未打勾的那一组（仅该行带强调色描边）
    private var currentActiveSetID: UUID? {
        EntryFlowLogic.currentActiveSetID(
            in: workout.exercises,
            lastDoneExerciseID: lastDoneExerciseID,
            trigger: lastRestTrigger,
            autoRestFired: autoRestFired
        )
    }

    private var emptyCopyHintText: String {
        let strengthParts = workout.parts.filter { $0 != "有氧" }
        for p in strengthParts {
            let hasPrev = store.sorted.contains {
                $0.id != workout.id && $0.date <= workout.date && $0.parts.contains(p) && !$0.exercises(of: p).isEmpty
            }
            if hasPrev {
                return String(localized: "Tap above to load last workout's exercises, or add below")
            }
        }
        return String(localized: "Add exercises below or pick a muscle group above")
    }

    // 动作卡片列表（每个动作一张圆角 28 实色卡片，训记式 5 列表格）
    private var notebook: some View {
        let cardShape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let activeSetID = currentActiveSetID
        return VStack(spacing: 16) {
            if workout.exercises.isEmpty {
                GlassCard(cornerRadius: 28, padding: 24, alignment: .center) {
                    VStack(spacing: 8) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(Theme.accent)
                        Text(emptyCopyHintText)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            ForEach(Array(workout.exercises.enumerated()), id: \.element.id) { i, ex in
                let lifting = dragging == ex.id
                GlassCard(cornerRadius: 28, padding: 16) {
                    exerciseBlock(i, exBinding(ex.id), currentSetID: activeSetID)
                }
                .overlay(
                    cardShape.strokeBorder(lifting ? Theme.accent : .clear, lineWidth: 1.5)
                )
                .contentShape(.dragPreview, cardShape)
                .draggable(beginDrag(ex.id)) {
                    HStack(spacing: 8) {
                        Text(ex.displayName).font(.system(size: 17, weight: .semibold))
                        Text("\(ex.sets.count) sets").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color(.secondarySystemBackground)))
                }
                .dropDestination(for: CardDrag.self) { _, _ in
                    dragging = nil
                    Haptic.success()
                    return true
                } isTargeted: { on in
                    guard on, let d = dragging, d != ex.id,
                          let from = workout.exercises.firstIndex(where: { $0.id == d }),
                          let to = workout.exercises.firstIndex(where: { $0.id == ex.id }) else { return }
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        workout.exercises.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
                    }
                    Haptic.tap()
                }
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }

            if WU.perExerciseEnabled && !workout.exercises.isEmpty {
                Text(
                    AppLang.isChinese
                        ? "点动作右上角 kg / lb 切换，这个动作以后都按这个单位显示；已记的重量自动换算，和上次比较也按同一单位算。"
                        : "Tap kg / lb on an exercise to remember its unit. Logged weights convert automatically and comparisons use the same unit."
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            }
        }
    }

    // 开始拖的时候记下是哪张卡（draggable 的内容在按住拖起时才取值）
    private func beginDrag(_ id: UUID) -> CardDrag {
        DispatchQueue.main.async {
            dragging = id; Haptic.tap(.medium)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if dragging == id { withAnimation { dragging = nil } } }
        }
        return CardDrag(id: id)
    }

    @ViewBuilder
    private func exerciseBlock(_ i: Int, _ x: Binding<Exercise>, currentSetID: UUID? = nil) -> some View {
        let _ = i
        let _ = timedVersion
        let exVal = x.wrappedValue
        let name = exVal.name
        let isTimed = exVal.isTimed
        let exLb = WU.lb(for: name)
        let exUnit = WU.symbol(for: name)
        let differsFromGlobal = WU.isCustomUnit(for: name)
        let exHist = history[name]
        let prev = exHist?.prevExercise
        let prevDate = exHist?.prevWorkoutDate
        let bestBefore = exHist?.allBest
        let cfg = store.plateCfg[name]
        let isZh = AppLang.isChinese
        // 统一判定（ProgressJudge）：结论胶囊 + 今天目标（双进阶）；计时动作不走负重估算
        let recent = exHist?.recentSets ?? []
        let repRange = ProgressJudge.repRange(for: name, template: ProgressJudge.templateReps(for: name, cycle: store.cycle))
        let verdict: ProgressVerdict = (exVal.isCardio || isTimed) ? .none
            : ProgressJudge.verdict(exVal.sets, prev?.sets, deloadPlanned: ProgressJudge.deloadDue(recent.map { ProgressJudge.best($0) }))
        let target: ProgressJudge.Target? = (exVal.isCardio || isTimed || name.isEmpty) ? nil
            : ProgressJudge.nextTarget(history: recent, range: repRange, name: name, inLb: exLb)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    if let ink = InkStore.has(exVal.inkName) {
                        InkView(id: ink, height: 26).frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        let nameBinding = Binding<String>(
                            get: { x.wrappedValue.displayName },
                            set: { newVal in
                                if newVal == x.wrappedValue.displayName { return }
                                x.wrappedValue.name = newVal
                            }
                        )
                        TextField("Exercise name", text: nameBinding)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.primary)
                    }

                    let partTag: String? = Parts.of(name).map { Parts.display($0) }
                    let workingCount = ProgressJudge.workingSets(exVal.sets).count
                    let setsSummary: String? = exVal.isCardio ? nil : (isTimed ? String(localized: "Timed") : "\(workingCount) × \(repRange.text)")
                    let unitNote: String? = (!exVal.isCardio && !isTimed && differsFromGlobal)
                        ? (isZh ? (exLb ? "按磅记录" : "按公斤记录") : (exLb ? "in lb" : "in kg"))
                        : nil
                    let metaLine = [partTag, setsSummary, unitNote].compactMap { $0 }.joined(separator: " · ")
                    if !metaLine.isEmpty {
                        Text(metaLine)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 6) {
                        if let d = prevDate {
                            Text(isZh ? "上次 \(Day.label(d))" : "Last \(Day.label(d))")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                        }

                        if !exVal.isCardio && !isTimed && WU.perExerciseEnabled {
                            Picker("", selection: Binding<String>(
                                get: { WU.unitString(for: name) },
                                set: { v in
                                    guard v != WU.unitString(for: name) else { return }
                                    store.setExerciseUnit(v, for: name)
                                    Haptic.tap()
                                }
                            )) {
                                Text(verbatim: "kg").tag("kg")
                                Text(verbatim: "lb").tag("lb")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 82)
                            .accessibilityIdentifier("exUnitPicker_\(name)")
                        }

                        Menu {
                            if FeatureFlags.coachChat {
                                Button {
                                    Haptic.tap()
                                    coachTargetID = exVal.id
                                } label: {
                                    Label(String(localized: "Ask Coach"), systemImage: "bubble.left")
                                }
                            }
                            if let lib = ExerciseLib.find(DataVocab.englishToChineseExercise[name.lowercased()] ?? name) {
                                Button { infoFor = lib } label: {
                                    Label(String(localized: "Exercise Guide"), systemImage: "info.circle")
                                }
                            }
                            if ExerciseReplace.isMine(name) {
                                Button { Haptic.tap(); replacingName = name } label: {
                                    Label(String(localized: "Replace with a Library Exercise"), systemImage: "arrow.triangle.2.circlepath")
                                }
                            }
                            if BarTrackMath.supports(name) {
                                ForEach(exVal.sets.indices.filter { exVal.sets[$0].bar != nil }, id: \.self) { i in
                                    Button { openBar(exID: exVal.id, setIndex: i) } label: {
                                        Label(String(localized: "Bar Path, Set \(SetRow.displayLabel(at: i, in: exVal.sets))"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                    }
                                }
                            }
                            if !exVal.isCardio {
                                Button {
                                    withAnimation(.snappy) {
                                        editingSetupID = (editingSetupID == exVal.id) ? nil : exVal.id
                                    }
                                } label: {
                                    Label("Setup Notes", systemImage: "slider.horizontal.3")
                                }
                                let hasMachinePhoto = MachinePhotoStore.shared.hasPhoto(store.machineInfo[name]?.photo)
                                Button {
                                    Haptic.tap()
                                    machineDemoSeed = nil
                                    machineCaptureFor = name
                                } label: {
                                    Label(
                                        hasMachinePhoto
                                            ? String(localized: "Retake Machine Photo")
                                            : String(localized: "Take Machine Photo"),
                                        systemImage: "camera"
                                    )
                                }
                                if store.machineInfo[name] != nil {
                                    Button(role: .destructive) {
                                        deleteMachineInfo(for: name)
                                    } label: {
                                        Label("Delete Machine Photo", systemImage: "trash")
                                    }
                                }
                                if !isTimed {
                                    Button { plateFor = name } label: {
                                        Label("Plates", systemImage: "circle.grid.2x1")
                                    }
                                }
                                Button {
                                    if isTimed && timedRun?.exID == exVal.id {
                                        commitRunningTimedSetIfNeeded(triggerRest: false)
                                    }
                                    TimedExercise.setCustom(name, !isTimed)
                                    timedVersion += 1
                                    Haptic.tap()
                                } label: {
                                    Label(String(localized: "Track by Time"), systemImage: isTimed ? "checkmark" : "timer")
                                }
                                Menu {
                                    ForEach(Parts.all, id: \.self) { p in
                                        Button {
                                            store.setPart(name, p)
                                            if !workout.parts.contains(p) { workout.parts.append(p) }
                                            Haptic.tap()
                                        } label: {
                                            if Parts.of(name) == p {
                                                Label(DataVocab.part(p), systemImage: "checkmark")
                                            } else {
                                                Text(DataVocab.part(p))
                                            }
                                        }
                                    }
                                } label: {
                                    Label("Muscle Group", systemImage: "tag")
                                }
                            }
                            Divider()
                            Button(role: .destructive) {
                                deleteExercise(exVal.id)
                            } label: {
                                Label(String(localized: "Delete Exercise"), systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .tint(Color.secondary)
                        .padding(.vertical, -8)
                        .padding(.trailing, -8)
                    }
                    // 还没练、但今天是建议的减载：先亮蓝色「减载」
                    VerdictPill(verdict: verdict == .none && target?.kind == .deload ? .deload : verdict)
                }
            }

            if let target {
                TargetBar(target: target, lastSets: recent.last, unit: exUnit, inLb: exLb)
            }

            if editingSetupID == exVal.id || !(exVal.setup ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                setupRow(x, prev?.setup)
            }

            if !exVal.isCardio, let info = store.machineInfo[name] {
                MachineInfoRow(info: info) {
                    Haptic.tap()
                    machineViewFor = name
                }
            }

            if exVal.isCardio {
                HStack(spacing: 12) {
                    Text("Duration")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                    Spacer()
                    GlassInputBox(height: 44) {
                        NumField(
                            value: Binding(
                                get: { x.wrappedValue.sets.first?.min ?? "" },
                                set: { v in
                                    if x.wrappedValue.sets.isEmpty { x.wrappedValue.sets = [SetRow()] }
                                    x.wrappedValue.sets[0].min = v.filter { "0123456789.".contains($0) }
                                }
                            ),
                            decimal: true,
                            label: String(localized: "\(exVal.displayName) Duration"),
                            placeholder: "0",
                            font: .monospacedDigitSystemFont(ofSize: 24, weight: .semibold),
                            color: .label
                        )
                    }
                    .frame(width: 100)
                    Text("min")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
            } else if isTimed {
                let exID = exVal.id
                let swipeEnabled = (writing == nil && !addingByHand && !keyboardVisible && dragging == nil)
                TimedSetsView(
                    exercise: exVal,
                    prevExercise: prev,
                    exLb: exLb,
                    exUnit: exUnit,
                    inputMode: inputMode,
                    currentSetID: currentSetID,
                    activeTimedRun: timedRun,
                    typedTimedSets: typedTimedSets,
                    writingCell: writing,
                    swipeEnabled: swipeEnabled,
                    openSwipeID: $openSwipeID,
                    onStartTimer: { s, targetSec in
                        openSwipeID = nil
                        startTimedSet(exID: exID, setID: s.id, target: targetSec)
                    },
                    onStopTimer: {
                        commitRunningTimedSetIfNeeded(triggerRest: true)
                    },
                    onResetTimer: {
                        resetTimedSet()
                    },
                    onToggleDone: { s, secHint in
                        openSwipeID = nil
                        toggleSetDone(exID: exID, setID: s.id, weightHint: "", repsHint: secHint, exLb: exLb)
                    },
                    onCycleTag: { s in
                        openSwipeID = nil
                        cycleSetTag(exID: exID, setID: s.id)
                    },
                    onDurationChange: { s, v in
                        setBinding(x, s.id, \.r).wrappedValue = v
                        if (SetRow.total(v) ?? 0) > 0 {
                            typedTimedSets.insert(s.id)
                        } else {
                            typedTimedSets.remove(s.id)
                        }
                    },
                    onTapDurationCell: { s in
                        let cell = WriteCell(ex: exID, set: s.id, weight: false)
                        hideKeyboard(); Haptic.tap()
                        openSwipeID = nil
                        withAnimation(.snappy) { addingByHand = false; writing = cell }
                    },
                    onDoneDurationCell: { s in
                        finishedEditing(exID: exID, setID: s.id)
                    },
                    onDeleteSet: { s in
                        if timedRun?.setID == s.id {
                            timedRun = nil
                            UIApplication.shared.isIdleTimerDisabled = false
                        }
                        deleteSet(exID: exID, setID: s.id)
                    }
                )

                Button {
                    addSet(x)
                } label: {
                    Text("+ " + String(localized: "Add Set"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                let lastSets = prev?.sets
                let exID = exVal.id
                let exDisplay = exVal.displayName
                let perExUnit = WU.perExerciseEnabled
                let swipeEnabled = (writing == nil && !addingByHand && !keyboardVisible && dragging == nil)
                VStack(spacing: 6) {
                    // 训记式 5 列表头：组 / 上次 / kg / 次 / ✓
                    HStack(spacing: 6) {
                        Text(isZh ? "组" : "Set")
                            .frame(width: 28, alignment: .center)
                        Text(isZh ? "上次" : "Last")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(exUnit)
                            .frame(width: cfg != nil ? 112 : 84, alignment: .center)
                        Text(isZh ? "次" : "Reps")
                            .frame(width: 60, alignment: .center)
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 44, alignment: .center)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 2)

                    ForEach(Array(exVal.sets.enumerated()), id: \.element.id) { si, s in
                        let ps: SetRow? = ProgressJudge.alignedPrevious(at: si, in: exVal.sets, previous: lastSets)
                        let inkW = InkStore.has(s.inkW)
                        let inkR = InkStore.has(s.inkR)
                        let wHint = prevHint(exHist?.reference, si, in: exVal.sets, \.w, "0", inLb: exLb)
                        let rHint = prevHint(exHist?.reference, si, in: exVal.sets, \.r, "0", inLb: exLb)
                        let labelStr = SetRow.displayLabel(at: si, in: exVal.sets)
                        SetLineView(
                            index: si,
                            set: s,
                            prevSet: ps,
                            prevWeightHint: wHint,
                            prevRepsHint: rHint,
                            exID: exID,
                            exName: name,
                            exDisplayName: exDisplay,
                            exLb: exLb,
                            exUnit: exUnit,
                            perExerciseUnitEnabled: perExUnit,
                            allBest: bestBefore,
                            plateCfg: cfg,
                            inputMode: inputMode,
                            activeWeight: writing == WriteCell(ex: exID, set: s.id, weight: true),
                            activeReps: writing == WriteCell(ex: exID, set: s.id, weight: false),
                            inkW: inkW,
                            inkR: inkR,
                            inkTick: (inkW != nil || inkR != nil) ? inkTick : 0,
                            onWeightChange: { v in
                                setBinding(x, s.id, \.w).wrappedValue = v
                            },
                            onRepsChange: { v in
                                setBinding(x, s.id, \.r).wrappedValue = v
                            },
                            onTapWeightCell: {
                                let cell = WriteCell(ex: exID, set: s.id, weight: true)
                                hideKeyboard(); Haptic.tap()
                                openSwipeID = nil
                                BugLog.add("点格子 \(cellTitle(cell))，现在是 \"\(WU.displayString(fromStoredKg: s.w, inLb: exLb))\"")
                                withAnimation(.snappy) { addingByHand = false; writing = cell }
                            },
                            onTapRepsCell: {
                                let cell = WriteCell(ex: exID, set: s.id, weight: false)
                                hideKeyboard(); Haptic.tap()
                                openSwipeID = nil
                                BugLog.add("点格子 \(cellTitle(cell))，现在是 \"\(s.r)\"")
                                withAnimation(.snappy) { addingByHand = false; writing = cell }
                            },
                            onDoneCell: {
                                finishedEditing(exID: exID, setID: s.id)
                            },
                            onBumpPlate: { pegIdx, delta in
                                if let cfg { bump(x, s.id, pegIdx, delta, cfg) }
                            },
                            onDeleteSet: {
                                deleteSet(exID: exID, setID: s.id)
                            },
                            setLabel: labelStr,
                            isCurrent: currentSetID == s.id,
                            onCycleTag: {
                                openSwipeID = nil
                                cycleSetTag(exID: exID, setID: s.id)
                            },
                            onToggleDone: {
                                openSwipeID = nil
                                toggleSetDone(exID: exID, setID: s.id, weightHint: wHint, repsHint: rHint, exLb: exLb)
                            }
                        )
                        .equatable()
                        .swipeToDelete(
                            id: s.id,
                            openID: $openSwipeID,
                            enabled: swipeEnabled,
                            actionLabel: String(localized: "Delete this set")
                        ) {
                            deleteSet(exID: exID, setID: s.id)
                        }
                        .id(s.id)
                    }
                }

                Button {
                    addSet(x)
                } label: {
                    Text("+ " + String(localized: "Add Set"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // 按 id 找，删掉某一行时不会越界
    private func exBinding(_ id: UUID) -> Binding<Exercise> {
        Binding(get: { workout.exercises.first { $0.id == id } ?? Exercise(name: "") },
                set: { v in if let k = workout.exercises.firstIndex(where: { $0.id == id }) { workout.exercises[k] = v } })
    }
    private func setBinding(_ x: Binding<Exercise>, _ id: UUID, _ k: WritableKeyPath<SetRow, String>) -> Binding<String> {
        Binding(get: {
            let ex = x.wrappedValue
            let raw = ex.sets.first { $0.id == id }?[keyPath: k] ?? ""
            return k == \.w ? WU.displayString(fromStoredKg: raw, inLb: WU.lb(for: ex.name)) : raw
        }, set: { v in
            // 只收数字和小数点，别的东西（比如拖进来的文字）一律不要
            let n = v.filter { (k == \.w ? "0123456789." : "0123456789.+").contains($0) }   // + 是组内暂停（10+5）
            if let i = x.wrappedValue.sets.firstIndex(where: { $0.id == id }) {
                let exLb = WU.lb(for: x.wrappedValue.name)
                x.wrappedValue.sets[i][keyPath: k] = k == \.w ? WU.storedKgString(fromInput: n, fromLb: exLb) : n
            }
        })
    }

    private func bump(_ x: Binding<Exercise>, _ id: UUID, _ k: Int, _ d: Int, _ cfg: PlateCfg) {
        guard let i = x.wrappedValue.sets.firstIndex(where: { $0.id == id }) else { return }
        var p = x.wrappedValue.sets[i].p ?? []
        if p.count < cfg.pegs { p += Array(repeating: 0, count: cfg.pegs - p.count) }
        p[k] = max(0, p[k] + d)
        x.wrappedValue.sets[i].p = p
        x.wrappedValue.sets[i].w = WU.storeKgString(cfg.total(p))
        Haptic.tap()
    }

    /// 输入格里的灰色提示：正式组对上次的正式组、热身组对上次的热身组（按顺序）；对不上就取上次同类的最后一组
    private func prevHint(_ prev: Exercise?, _ i: Int, in cur: [SetRow], _ k: KeyPath<SetRow, String>, _ fallback: String, inLb: Bool = WU.lb) -> String {
        guard let p = prev, !p.sets.isEmpty else { return fallback }
        let tag = i < cur.count ? cur[i].normalizedTag : nil
        let ps = ProgressJudge.alignedPrevious(at: i, in: cur, previous: p.sets)
            ?? p.sets.last(where: { $0.normalizedTag == tag })
            ?? p.sets[min(i, p.sets.count - 1)]
        let v = ps[keyPath: k]
        if v.isEmpty { return fallback }
        return k == \.w ? WU.displayString(fromStoredKg: v, inLb: inLb) : v
    }

    // 一次性为当前训练里的动作建立历史缓存（避免每个按键重复扫描全部训练）
    private func refreshHistory() {
        let targetNames = Set(workout.exercises.map(\.name).filter { !$0.isEmpty })
        guard !targetNames.isEmpty else {
            if !history.isEmpty { history = [:] }
            return
        }
        var prevDate: [String: String] = [:]
        var prevEx: [String: Exercise] = [:]
        var setupMap: [String: String] = [:]
        var bestMap: [String: Double] = [:]
        var recentMap: [String: [[SetRow]]] = [:]

        for w in store.sorted where w.id != workout.id {
            let beforeOrSame = w.date <= workout.date
            for x in w.exercises where targetNames.contains(x.name) {
                if setupMap[x.name] == nil, let su = x.setup, !su.isEmpty {
                    setupMap[x.name] = su
                }
                if beforeOrSame {
                    if prevEx[x.name] == nil {
                        prevDate[x.name] = w.date
                        prevEx[x.name] = x
                    }
                    if (recentMap[x.name]?.count ?? 0) < 6, !ProgressJudge.scoredSets(x.sets).isEmpty {
                        recentMap[x.name, default: []].insert(x.sets, at: 0)   // store.sorted 新 → 旧，插到前面得到旧 → 新
                    }
                    let b = x.best
                    if b > 0, b > (bestMap[x.name] ?? 0) {
                        bestMap[x.name] = b
                    }
                }
            }
        }

        var next: [String: ExerciseHistory] = [:]
        next.reserveCapacity(targetNames.count)
        for name in targetNames {
            next[name] = ExerciseHistory(
                prevWorkoutDate: prevDate[name],
                prevExercise: prevEx[name],
                lastSetup: setupMap[name],
                allBest: bestMap[name],
                recentSets: recentMap[name] ?? [],
                reference: targetReference(for: name, previous: prevEx[name], recent: recentMap[name] ?? [])
            )
        }
        history = next
    }

    /// 今天每组的参考值：上次的数按「今天目标」往前推一步
    private func targetReference(for name: String, previous: Exercise?, recent: [[SetRow]]) -> Exercise? {
        SetTargetPlanner.reference(
            previous: previous,
            recent: recent,
            range: ProgressJudge.repRange(for: name, template: ProgressJudge.templateReps(for: name, cycle: store.cycle)),
            inLb: WU.lb(for: name)
        )
    }

    private func lookupHistory(for name: String) -> ExerciseHistory {
        if let cached = history[name] { return cached }
        var prevDate: String? = nil
        var prevEx: Exercise? = nil
        var setup: String? = nil
        var best: Double? = nil
        var recent: [[SetRow]] = []
        for w in store.sorted where w.id != workout.id {
            if let x = w.exercises.first(where: { $0.name == name }) {
                if setup == nil, let su = x.setup, !su.isEmpty { setup = su }
                if w.date <= workout.date {
                    if prevEx == nil {
                        prevDate = w.date
                        prevEx = x
                    }
                    if recent.count < 6, !ProgressJudge.scoredSets(x.sets).isEmpty { recent.insert(x.sets, at: 0) }
                    let b = x.best
                    if b > 0, b > (best ?? 0) { best = b }
                }
            }
        }
        return ExerciseHistory(
            prevWorkoutDate: prevDate, prevExercise: prevEx, lastSetup: setup, allBest: best, recentSets: recent,
            reference: targetReference(for: name, previous: prevEx, recent: recent)
        )
    }

    // 重量和次数分别跟上次同一组比：多了绿，少了红，一样黑
    private func cmp(_ cur: String, _ prev: Exercise?, _ i: Int, _ k: KeyPath<SetRow, String>) -> Trend {
        guard let a = SetRow.total(cur), let p = prev, !p.sets.isEmpty, let b = SetRow.total(p.sets[min(i, p.sets.count - 1)][keyPath: k]) else { return .none }
        return a > b ? .up : a < b ? .down : .same
    }

    private func cellField(_ hint: String, _ text: Binding<String>, _ cell: WriteCell, ink: String?, tint: Color? = nil, unitSuffix: String? = nil, allowPlus: Bool? = nil) -> some View {
        let _ = tint
        let on = writing == cell
        return GlassInputBox(active: on, height: 44) {
            if inputMode == 2 {
                HStack(spacing: 2) {
                    NumField(
                        value: text,
                        decimal: cell.weight,
                        label: cellTitle(cell),
                        font: .monospacedDigitSystemFont(ofSize: 24, weight: .semibold),
                        color: .label,
                        allowPlus: allowPlus ?? !cell.weight,
                        onDone: { finishedEditing(exID: cell.ex, setID: cell.set) }
                    )
                    .overlay {
                        if text.wrappedValue.isEmpty {
                            Text(hint)
                                .font(.system(size: 24, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .allowsHitTesting(false)
                        }
                    }
                    if let unitSuffix {
                        Text(verbatim: unitSuffix)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 6)
                            .allowsHitTesting(false)
                    }
                }
            } else {
                Button {
                    hideKeyboard(); Haptic.tap()
                    BugLog.add("点格子 \(cellTitle(cell))，现在是 \"\(text.wrappedValue)\"")
                    withAnimation(.snappy) { addingByHand = false; writing = cell }
                } label: {
                    ZStack {
                        if let ink {
                            VStack(spacing: 0) {
                                InkView(id: ink, height: 24).id("\(ink)-\(inkTick)")
                                Text(text.wrappedValue.isEmpty ? "?" : (unitSuffix.map { "\(text.wrappedValue) \($0)" } ?? text.wrappedValue))
                                    .font(.system(size: 12, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(text.wrappedValue.isEmpty ? Tone.down : .secondary)
                            }
                        } else if text.wrappedValue.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(hint)
                                    .font(.system(size: 24, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.tertiary)
                                if let unitSuffix {
                                    Text(verbatim: unitSuffix)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(text.wrappedValue)
                                    .font(.system(size: 24, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                                if let unitSuffix {
                                    Text(verbatim: unitSuffix)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // 全部手写：把这一格的笔迹存起来（数字照样存着，统计照常算）
    private func saveInk(_ c: WriteCell, _ d: PKDrawing) {
        guard let i = workout.exercises.firstIndex(where: { $0.id == c.ex }),
              let k = workout.exercises[i].sets.firstIndex(where: { $0.id == c.set }) else { return }
        let old = c.weight ? workout.exercises[i].sets[k].inkW : workout.exercises[i].sets[k].inkR
        let id = old ?? UUID().uuidString
        InkStore.save(d, id: id)
        if c.weight { workout.exercises[i].sets[k].inkW = id } else { workout.exercises[i].sets[k].inkR = id }
        inkTick += 1   // 同一格重写时让笔迹图刷新
    }
    private func addByHand() {
        var n = newName.trimmingCharacters(in: .whitespaces)
        if n.isEmpty && nameInk != nil { n = String(localized: "Handwritten") }   // 没认出来也照样加，显示的是笔迹
        guard !n.isEmpty else { return }
        add(n)
        if let d = nameInk, let i = workout.exercises.lastIndex(where: { $0.name == n }) {
            let id = UUID().uuidString
            InkStore.save(d, id: id)
            workout.exercises[i].inkName = id
        }
        newName = ""; nameInk = nil
        withAnimation(.snappy) { addingByHand = false }
    }

    private func cellBinding(_ c: WriteCell) -> Binding<String> {
        Binding(get: {
            guard let x = workout.exercises.first(where: { $0.id == c.ex }), let s = x.sets.first(where: { $0.id == c.set }) else { return "" }
            return c.weight ? WU.displayString(fromStoredKg: s.w, inLb: WU.lb(for: x.name)) : s.r
        }, set: { v in
            guard let i = workout.exercises.firstIndex(where: { $0.id == c.ex }),
                  let k = workout.exercises[i].sets.firstIndex(where: { $0.id == c.set }) else { return }
            let cleaned = v.filter { (c.weight ? "0123456789." : "0123456789.+").contains($0) }
            if c.weight {
                let exLb = WU.lb(for: workout.exercises[i].name)
                let kg = WU.storedKgString(fromInput: cleaned, fromLb: exLb)
                if focusMode {
                    // 手写改重量和滑刻度一样：后面同重量的组跟着改
                    FocusLogic.setWeight(kg, in: &workout.exercises[i], at: k, reference: history[workout.exercises[i].name]?.reference)
                } else {
                    workout.exercises[i].sets[k].w = kg
                }
            } else {
                workout.exercises[i].sets[k].r = cleaned
                if workout.exercises[i].isTimed {
                    if (SetRow.total(cleaned) ?? 0) > 0 {
                        typedTimedSets.insert(c.set)
                    } else {
                        typedTimedSets.remove(c.set)
                    }
                }
            }
            if cleaned.isEmpty && !PadFix.editing { if c.weight { workout.exercises[i].sets[k].inkW = nil } else { workout.exercises[i].sets[k].inkR = nil } }
        })
    }
    // 这个动作上次写的器械设置（优先读历史缓存）
    private func lastSetup(_ name: String) -> String? {
        if let h = history[name] { return h.lastSetup }
        return lookupHistory(for: name).lastSetup
    }

    private var setupPresets: [String] {
        [String(localized: "Seat"), String(localized: "Backrest"), String(localized: "Pin"),
         String(localized: "Grip"), String(localized: "Wide Grip"), String(localized: "Close Grip"),
         String(localized: "Foot Stance"), String(localized: "Angle")]
    }

    private func setupRow(_ x: Binding<Exercise>, _ prev: String?) -> some View {
        let id = x.wrappedValue.id
        let text = Binding(get: { x.wrappedValue.setup ?? "" }, set: { x.wrappedValue.setup = $0.isEmpty ? nil : $0 })
        let on = setupFocus == id
        let has = !text.wrappedValue.isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 12)).foregroundStyle(.secondary)
                TextField("Add setup notes (seat, pin, grip…)", text: text)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .focused($setupFocus, equals: id)
                    .submitLabel(.done)
                if has, let prev, prev != text.wrappedValue, !on {
                    Text("Changed").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
            if on {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(setupPresets, id: \.self) { w in
                            Button {
                                let t = text.wrappedValue
                                text.wrappedValue = t.isEmpty ? w + " " : (t.hasSuffix(" ") ? t : t + " · ") + w + " "
                                Haptic.tap()
                            } label: {
                                Text(w).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(Color(.tertiarySystemFill)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // 加一组：照着上一组抄一行；计时动作只抄重量不抄秒数、也不自动弹键盘
    private func addSet(_ x: Binding<Exercise>) {
        let isTimed = x.wrappedValue.isTimed
        let new = EntryFlowLogic.makeAddedSet(for: x.wrappedValue)
        withAnimation(.snappy) { x.wrappedValue.sets.append(new) }
        Haptic.tap()
        guard !isTimed else { return }
        let c = WriteCell(ex: x.wrappedValue.id, set: new.id, weight: store.plateCfg[x.wrappedValue.name] == nil)
        BugLog.add("加一组，跳到 \(cellTitle(c))")
        if inputMode == 2 { NumField.focus(cellTitle(c)) }
        else { hideKeyboard(); withAnimation(.snappy) { addingByHand = false; writing = c } }
    }
    private func cellTitle(_ c: WriteCell) -> String {
        guard let x = workout.exercises.first(where: { $0.id == c.ex }) else { return "" }
        let n = (x.sets.firstIndex { $0.id == c.set } ?? 0) + 1
        let field = c.weight
            ? String(localized: "Weight (\(WU.symbol(for: x.name)))")
            : (x.isTimed ? String(localized: "Seconds") : String(localized: "Reps"))
        return String(localized: "\(x.displayName) · Set \(n) · \(field)")
    }
    // 重量写完跳到次数；次数写完跳到下一组的重量（挂片/计时动作跳过重量）；最后一格写完收起
    private func nextCell(_ c: WriteCell) {
        guard let xi = workout.exercises.firstIndex(where: { $0.id == c.ex }),
              let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == c.set }) else { writing = nil; return }
        let x = workout.exercises[xi]
        let skipWeight = x.isTimed || store.plateCfg[x.name] != nil
        var next: WriteCell? = nil
        if c.weight { next = WriteCell(ex: c.ex, set: c.set, weight: false) }
        else if si + 1 < x.sets.count { next = WriteCell(ex: c.ex, set: x.sets[si + 1].id, weight: !skipWeight) }
        else {
            for y in workout.exercises[(xi + 1)...] where !y.isCardio {
                if let s = y.sets.first { next = WriteCell(ex: y.id, set: s.id, weight: !y.isTimed && store.plateCfg[y.name] == nil); break }
            }
        }
        withAnimation(.snappy) { writing = next }
    }

    // MARK: 像素大队长：做完一组 / 破纪录时举铁加油
    private static func filledSets(_ w: Workout) -> Int {
        w.exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets.filter { !$0.r.isEmpty }.count }
    }
    // 这次里已经超过以前最重的动作（重量和次数都写了才算；计时动作跳过）
    private func currentPRs(_ w: Workout) -> Set<String> {
        var out = Set<String>()
        for x in w.exercises where !x.isCardio && !x.isTimed {
            let top = x.sets.filter { !$0.r.isEmpty }.map(\.weight).max() ?? 0
            if top > 0, let b = history[x.name]?.allBest, top > b { out.insert(x.name) }
        }
        return out
    }
    private func petReact(_ w: Workout) {
        let n = Self.filledSets(w)
        let prs = currentPRs(w)
        let newPRName = prs.subtracting(prNames).first
        if FeatureFlags.workoutMusic && (newPRName != nil || n > doneSets) {
            let exName = newPRName ?? w.exercises.last(where: { !$0.name.isEmpty })?.name ?? ""
            let exSets = w.exercises.first(where: { $0.name == exName })?.sets.count ?? max(1, n)
            WorkoutMusicRecorder.shared.markSetActivity(exerciseName: exName, setCount: exSets, isPR: newPRName != nil)
        }
        defer { doneSets = n; prNames = prNames.union(prs) }
        guard FeatureFlags.coachChat, petOn else { return }
        if let name = prs.subtracting(prNames).first {
            let top = w.exercises.first { $0.name == name }?.sets.filter { !$0.r.isEmpty }.map(\.weight).max() ?? 0
            Haptic.success()
            PetBus.shared.touch()
            PetBus.shared.cheer(String(localized: "New PR! \(DataVocab.exercise(name)) \(WU.displayText(top, inLb: WU.lb(for: name)))\(WU.symbol(for: name)) 🏆"), seconds: 4)
        } else if n > doneSets {
            PetBus.shared.touch()
            PetBus.shared.cheer(n % 5 == 0 ? String(localized: "\(n) sets done — quality over quantity") : PetBus.setLines[n % PetBus.setLines.count])
        }
    }

    // 加动作（或者自己加：4 个常用缩略图 + 打开动作库 + 手动输入/手写入口 + 已有动作时的照着上次练）
    private var addCard: some View {
        let isZh = AppLang.isChinese
        let suggest = suggestions
        let quickFour = Array(suggest.prefix(4))

        return GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(workout.exercises.isEmpty ? String(localized: "Or Add Your Own") : String(localized: "Add Exercise"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        hideKeyboard()
                        Haptic.tap()
                        showExercisePicker = true
                    } label: {
                        HStack(spacing: 3) {
                            Text(String(localized: "Open Library"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -10)
                    .accessibilityIdentifier("entryOpenLibraryButton")
                }

                if !quickFour.isEmpty {
                    let cols = [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                    ]
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(quickFour, id: \.self) { n in
                            Button {
                                add(n)
                                newName = ""
                            } label: {
                                HStack(spacing: 10) {
                                    ExercisePoster(name: n)
                                        .frame(width: 42, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    Text(DataVocab.exercise(n))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(HomeChipColor.surface))
                                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                }

                if inputMode == 1 {
                    Button {
                        hideKeyboard(); writing = nil
                        withAnimation(.snappy) { addingByHand = true }
                    } label: {
                        Label("Handwrite Exercise", systemImage: "pencil.and.scribble")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeChipColor.surface))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            )
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    TextField("Add exercise, e.g. Bench Press", text: $newName)
                        .font(.system(size: 15))
                        .onSubmit { add(newName); newName = "" }
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeChipColor.surface))

                    Button {
                        add(newName)
                        newName = ""
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(newName.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary.opacity(0.4) : Theme.accent)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .buttonStyle(.plain)
                }

                if !workout.exercises.isEmpty {
                    ForEach(workout.parts.filter { $0 != "有氧" }, id: \.self) { p in
                        if let last = store.lastSession(p, before: workout.date, skip: workout.id) {
                            let todo = last.exercises(of: p).filter { x in !workout.exercises.contains { $0.name == x.name } }
                            if !todo.isEmpty {
                                Button {
                                    for x in todo { add(x.name, sets: x.sets.count) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("Copy Last \(DataVocab.part(p))")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                        Text(isZh ? "\(Day.shortDate(last.date)) · \(todo.count) 个动作" : "\(Day.shortDate(last.date)) · \(todo.count) exercises")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "arrow.uturn.backward")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(HomeChipColor.surface))
                                }
                                .buttonStyle(PressScale())
                            }
                        }
                    }
                }
            }
        }
    }

    // 备注
    private var noteCard: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Notes")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("How did it feel?")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Picker("Mood", selection: Binding(get: { workout.mood ?? -1 }, set: { workout.mood = $0 < 0 ? nil : $0 })) {
                    Text("None").tag(-1)
                    ForEach(Parts.moods.indices, id: \.self) { i in Text(Parts.moods[i]).tag(i) }
                }
                .pickerStyle(.segmented)
                TextField("Energy, form, any discomfort…", text: $workout.note, axis: .vertical)
                    .font(.system(size: 15))
                    .lineLimit(3...6)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HomeChipColor.surface))
            }
        }
    }

    private func save() {
        hideKeyboard()
        commitRunningTimedSetIfNeeded(triggerRest: false)
        if WorkoutSummary.shouldPresent(workout: workout, doneDays: store.doneDays) {
            EntryDraft.save(workout)
            let summary = WorkoutSummary.build(workout: workout, history: store.workouts)
            withAnimation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.36, dampingFraction: 0.86)) {
                activeSummary = summary
            }
            return
        }
        commit()
        Haptic.success()
        dismiss()
    }

    private func finishFromSummary() {
        if resumed { workout.exercises = FocusLogic.dropUntouched(workout.exercises) }
        commit()
        store.setDone(true)
        Haptic.success()
        dismiss()
    }

    // MARK: 计时动作计时器控制
    private func startTimedSet(exID: UUID, setID: UUID, target: Int) {
        hideKeyboard()
        writing = nil
        if timedRun != nil {
            commitRunningTimedSetIfNeeded(triggerRest: false)
        }
        if RestTimer.shared.running {
            RestTimer.shared.stop()
        }
        UIApplication.shared.isIdleTimerDisabled = true
        withAnimation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.84)) {
            timedRun = TimedRun(exID: exID, setID: setID, startedAt: Date(), target: max(1, target))
        }
    }

    private func resetTimedSet() {
        guard let run = timedRun else { return }
        timedRun = TimedRun(exID: run.exID, setID: run.setID, startedAt: Date(), target: run.target)
    }

    @discardableResult
    private func commitRunningTimedSetIfNeeded(triggerRest: Bool) -> Bool {
        guard let run = timedRun else { return false }
        let elapsed = max(1, Int(Date().timeIntervalSince(run.startedAt).rounded()))
        timedRun = nil
        UIApplication.shared.isIdleTimerDisabled = false
        guard let xi = workout.exercises.firstIndex(where: { $0.id == run.exID }),
              let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == run.setID }) else { return false }
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.3, dampingFraction: 0.8)) {
            workout.exercises[xi].sets[si].r = "\(elapsed)"
            workout.exercises[xi].sets[si].done = true
            lastDoneExerciseID = run.exID
        }
        if triggerRest {
            triggerRestAfterCheck(exID: run.exID, setID: run.setID)
            if writing == nil,
               let next = AutoRest.nextUp(in: workout.exercises, anchor: run.exID),
               next.exerciseID != run.exID {
                scrollTargetTask?.cancel()
                scrollTargetTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled, self.writing == nil else { return }
                    self.scrollTarget = next.setID
                }
            }
        }
        return true
    }
    // 修改以前的训练：关掉（下滑、点关闭）也自动保存，手写改的数字和笔迹不会丢
    private func autoSave() {
        guard !closed, !isNewAtOpen, workout != original else { return }
        // 接着练时收起：只存数字，休息和锁屏卡继续走
        if resumed, !workout.exercises.isEmpty {
            store.upsert(workout)
            return
        }
        commit()
    }
    private func commit() {
        closed = true
        draftSaveTask?.cancel()
        draftSaveTask = nil
        RestTimer.shared.endWorkoutActivity()
        HeartLive.shared.inEntry = false
        HeartLive.shared.stop(reason: "workoutSaved")
        for i in workout.exercises.indices {
            workout.exercises[i].name = workout.exercises[i].name.trimmingCharacters(in: .whitespaces)
        }
        // 动作改名时，将其单独设置的重量单位与器械信息一并迁移到新名字
        for x in workout.exercises where !x.name.isEmpty {
            if let old = original.exercises.first(where: { $0.id == x.id }), old.name != x.name {
                store.renameExerciseUnit(from: old.name, to: x.name)
                if store.machineInfo[x.name] == nil, let info = store.machineInfo.removeValue(forKey: old.name) {
                    store.machineInfo[x.name] = info
                }
            }
        }
        workout.exercises.removeAll { $0.name.isEmpty }
        // 模板里没做的空组不留在记录里
        if isNewAtOpen { workout.exercises = FocusLogic.dropUntouched(workout.exercises) }
        // 动作里认出来的部位也补进去
        for x in workout.exercises { if let p = Parts.of(x.name), !workout.parts.contains(p) { workout.parts.append(p) } }
        workout.parts = Parts.all.filter { workout.parts.contains($0) }
        // 动作全删光了、也没写备注：这次训练就删掉，首页不再显示「完成今天训练 · 0 组」
        if workout.exercises.isEmpty && workout.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if store.workouts.contains(where: { $0.id == workout.id }) { store.delete(workout) }
            EntryDraft.clear()
            return
        }
        store.upsert(workout)
        if FeatureFlags.workoutMusic {
            let startDate = workout.createdAt > 0 ? Date(timeIntervalSince1970: workout.createdAt / 1000) : nil
            WorkoutMusicRecorder.shared.finishAndSave(
                workoutTitle: workout.displayTitle,
                startDate: startDate,
                endDate: Date()
            )
        }
        isNewAtOpen = false
        EntryDraft.clear()
        if workout.date == Day.today && !DemoMode.active {
            SupplementNotifier.notifyPostWorkoutIfNeeded(store: store)
        }
        // 回到首页：首页卡片上的大队长举铁庆祝打卡
        let n = workout.setCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { PetBus.shared.cheer(n > 0 ? String(localized: "Workout logged! \(n) sets today 💪") : String(localized: "Workout logged!"), seconds: 4) }
        // 选了健身房：打卡到地球（公开才传，只传当天的）
        if let g = workout.gym {
            GymStore.shared.checkin(workoutID: workout.id, gym: g, parts: workout.parts, date: workout.date)
            GymStore.shared.shareToday(workout)
        }
    }

    private func add(_ name: String, sets: Int = 1) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let h = lookupHistory(for: n)
        history[n] = h
        let cardio = Parts.of(n) == "有氧"
        var x = Exercise(name: n, sets: (0..<(cardio ? 1 : max(1, sets))).map { _ in SetRow() })
        x.setup = h.lastSetup   // 器械设置照上次的带过来
        withAnimation {
            workout.exercises.append(x)
        }
        Haptic.tap()
    }

    // 点组号列：循环切换 普通序号 → W（热身）→ D（递减组）→ 普通序号
    private func cycleSetTag(exID: UUID, setID: UUID) {
        guard let xi = workout.exercises.firstIndex(where: { $0.id == exID }),
              let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == setID }) else { return }
        Haptic.tap()
        withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
            workout.exercises[xi].sets[si].cycleTag()
        }
    }

    private func deleteSet(exID: UUID, setID: UUID) {
        if writing?.set == setID { writing = nil }
        if openSwipeID == setID { openSwipeID = nil }
        typedTimedSets.remove(setID)
        var removedResult: EntryFlowLogic.DeletedSetUndo?
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
            removedResult = EntryFlowLogic.deleteSet(
                in: &workout.exercises,
                autoRestFired: &autoRestFired,
                exID: exID,
                setID: setID
            )
        }
        guard let result = removedResult else { return }
        Haptic.tap()
        undo = UndoItem(message: result.message) {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                EntryFlowLogic.restoreSet(result.token, into: &workout.exercises, autoRestFired: &autoRestFired)
            }
        }
    }

    private func deleteExercise(_ exID: UUID) {
        if timedRun?.exID == exID {
            timedRun = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }
        if let ex = workout.exercises.first(where: { $0.id == exID }) {
            for s in ex.sets { typedTimedSets.remove(s.id) }
        }
        if writing?.ex == exID { writing = nil }
        if editingSetupID == exID { editingSetupID = nil }
        if let ex = workout.exercises.first(where: { $0.id == exID }),
           let open = openSwipeID,
           ex.sets.contains(where: { $0.id == open }) {
            openSwipeID = nil
        }
        var removedResult: EntryFlowLogic.DeletedExerciseUndo?
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
            removedResult = EntryFlowLogic.deleteExercise(
                in: &workout.exercises,
                autoRestFired: &autoRestFired,
                exID: exID
            )
        }
        guard let result = removedResult else { return }
        Haptic.tap()
        undo = UndoItem(message: result.message) {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                EntryFlowLogic.restoreExercise(result.token, into: &workout.exercises, autoRestFired: &autoRestFired)
            }
        }
    }

    // 点每组右侧 ✓：打勾变绿并自动开始组间休息（如果重量/次数为空，自动带入上次参考值）
    private func toggleSetDone(exID: UUID, setID: UUID, weightHint: String, repsHint: String, exLb: Bool) {
        guard let xi = workout.exercises.firstIndex(where: { $0.id == exID }),
              let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == setID }) else { return }
        hideKeyboard()
        let nextDone = !workout.exercises[xi].sets[si].isDone
        if nextDone {
            if workout.exercises[xi].sets[si].w.trimmingCharacters(in: .whitespaces).isEmpty,
               !weightHint.isEmpty, weightHint != "0" {
                workout.exercises[xi].sets[si].w = WU.storedKgString(fromInput: weightHint, fromLb: exLb)
            }
            if workout.exercises[xi].sets[si].r.trimmingCharacters(in: .whitespaces).isEmpty,
               !repsHint.isEmpty, repsHint != "0" {
                workout.exercises[xi].sets[si].r = repsHint
            }
            Haptic.tap(.medium)
        } else {
            Haptic.tap()
        }
        withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.3, dampingFraction: 0.8)) {
            workout.exercises[xi].sets[si].done = nextDone
            if nextDone {
                lastDoneExerciseID = exID
            } else if lastRestTrigger?.setID == setID {
                lastRestTrigger = EntryFlowLogic.RestTrigger(exID: exID, setID: setID, byCheck: true)
            }
            if nextDone && writing?.set == setID {
                writing = nil
            }
        }
        if nextDone {
            triggerRestAfterCheck(exID: exID, setID: setID)
            if writing == nil,
               let next = AutoRest.nextUp(in: workout.exercises, anchor: exID),
               next.exerciseID != exID {
                scrollTargetTask?.cancel()
                scrollTargetTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled, self.writing == nil else { return }
                    self.scrollTarget = next.setID
                }
            }
        }
    }

    // 点 ✓ 勾选本组完成：即使暂无历史默认次数，也按开关触发一次自动休息
    private func triggerRestAfterCheck(exID: UUID, setID: UUID) {
        guard autoRestOn,
              let ex = workout.exercises.first(where: { $0.id == exID }),
              !ex.isCardio,
              let si = ex.sets.firstIndex(where: { $0.id == setID }),
              !autoRestFired.contains(setID) else { return }
        startRestTimer(for: ex, setIndex: si, byCheck: true)
    }

    // 完成一组自动开始休息（键盘「完成」、点 ✓ 打勾、手写收起/跳离次数格、横屏手写板统一调用）
    private func finishedEditing(exID: UUID, setID: UUID) {
        guard let ex = workout.exercises.first(where: { $0.id == exID }),
              let si = ex.sets.firstIndex(where: { $0.id == setID }) else { return }
        let set = ex.sets[si]
        guard AutoRest.shouldStart(
            enabled: autoRestOn,
            set: set,
            isCardio: ex.isCardio,
            fired: autoRestFired
        ) else { return }
        lastDoneExerciseID = exID
        startRestTimer(for: ex, setIndex: si, byCheck: false)
    }

    private func startRestTimer(for ex: Exercise, setIndex si: Int, byCheck: Bool) {
        let set = ex.sets[si]
        autoRestFired.insert(set.id)
        let trigger = EntryFlowLogic.RestTrigger(exID: ex.id, setID: set.id, byCheck: byCheck)
        lastRestTrigger = trigger
        let pending = EntryFlowLogic.pendingUncheckedSetID(
            trigger: trigger,
            in: workout.exercises,
            autoRestFired: autoRestFired
        )
        let nextInfo = EntryFlowLogic.nextRestInfo(
            in: workout.exercises,
            justDoneExID: ex.id,
            excludingSetID: pending
        ) { name in
            lookupHistory(for: name).reference
        }
        let dayProgress = AutoRest.dayProgress(workout.exercises)
        RestTimer.shared.begin(
            RestPrefs.seconds(for: ex.name),
            exercise: ex.name,
            setIndex: si + 1,
            setTotal: ex.sets.count,
            nextWeight: nextInfo.nextWeight,
            nextReps: nextInfo.nextReps,
            daySetsDone: dayProgress.done,
            daySetsTotal: dayProgress.total,
            nextExercise: nextInfo.nextExercise,
            nextSetLabel: nextInfo.nextSetLabel,
            nextIndex: nextInfo.nextIndex,
            nextTotal: nextInfo.nextTotal,
            allSetsDone: nextInfo.allSetsDone
        )
    }

    private func registerWorkoutLiveSession() {
        let startDate = workout.createdAt > 0 ? Date(timeIntervalSince1970: workout.createdAt / 1000) : Date()
        let firstStrength = workout.exercises.first { !$0.isCardio }
        let doneCount = firstStrength?.sets.filter(\.isDone).count
        let dayProgress = AutoRest.dayProgress(workout.exercises)
        RestTimer.shared.beginWorkoutSession(
            startedAt: startDate,
            exercise: firstStrength?.name ?? "",
            setIndex: doneCount,
            setTotal: firstStrength?.sets.count,
            daySetsDone: dayProgress.done,
            daySetsTotal: dayProgress.total
        )
        RestTimer.shared.onFinishCurrentSet = {
            finishCurrentSetFromLiveActivity()
        }
    }

    /// 锁屏点「完成这组 · 开始休息」：若正在计时则先停表记下实际秒数；否则用 nextUp 找当前动作下一未完成组
    private func finishCurrentSetFromLiveActivity() -> Bool {
        if timedRun != nil {
            let ok = commitRunningTimedSetIfNeeded(triggerRest: true)
            if ok { EntryDraft.save(workout) }
            return ok
        }
        let preferredName = (RestTimer.shared.nextExercise?.isEmpty == false ? RestTimer.shared.nextExercise! : RestTimer.shared.currentExercise)
        let anchorID: UUID? = {
            if !preferredName.isEmpty,
               let ex = workout.exercises.first(where: {
                   !$0.isCardio && ($0.name == preferredName || DataVocab.exercise($0.name) == preferredName)
               }) {
                return ex.id
            }
            return lastDoneExerciseID
        }()
        let pendingID = EntryFlowLogic.pendingUncheckedSetID(
            trigger: lastRestTrigger,
            in: workout.exercises,
            autoRestFired: autoRestFired
        )
        guard let completed = EntryFlowLogic.completeSetFromLiveActivity(
            in: &workout.exercises,
            anchorID: anchorID,
            pendingSetID: pendingID,
            fallbackWeight: RestTimer.shared.nextWeight,
            fallbackReps: RestTimer.shared.nextReps,
            historyPrevExercise: { name in
                lookupHistory(for: name).reference
            }
        ) else {
            return false
        }
        lastDoneExerciseID = completed.exerciseID
        EntryDraft.save(workout)
        startRestTimer(for: workout.exercises[completed.exerciseIndex], setIndex: completed.setIndex, byCheck: true)
        return true
    }

    private func showAutoRestNotice(_ message: String, seconds: Double = 1.6) {
        autoRestNoticeTask?.cancel()
        withAnimation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.78)) {
            autoRestNotice = message
        }
        autoRestNoticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                autoRestNotice = nil
            }
        }
    }

    private func autoRestBanner(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(colorScheme == .dark ? Color(.secondarySystemBackground) : Color.white)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 10, y: 3)
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.5)
        )
        .accessibilityIdentifier("autoRestNoticeBanner")
    }
    private func deleteMachineInfo(for exerciseName: String) {
        if let photo = store.machineInfo[exerciseName]?.photo {
            MachinePhotoStore.shared.delete(photo)
        }
        withAnimation(.snappy) {
            store.machineInfo.removeValue(forKey: exerciseName)
        }
        Haptic.tap()
    }

    private var suggestions: [String] {
        let have = Set(workout.exercises.map(\.name))
        let q = newName.trimmingCharacters(in: .whitespaces)
        var pool = store.allExerciseNames
        for p in (workout.parts.isEmpty ? Parts.all : workout.parts) { pool += Parts.library[p] ?? [] }
        var seen = Set<String>()
        pool = pool.filter { seen.insert($0).inserted && !have.contains($0) }
        if !q.isEmpty {
            let ql = q.lowercased()
            return Array(pool.filter { n in
                n.lowercased().contains(ql) || DataVocab.exerciseEnglish(n).lowercased().contains(ql)
            }.prefix(12))
        }
        if !workout.parts.isEmpty { pool = pool.filter { n in workout.parts.contains(Parts.of(n) ?? "") } }
        return Array(pool.prefix(12))
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

// 挂片设置：几根挂杆、每片多重、器械本身多重（内部一律存 kg，显示和输入按该动作单位换算）
struct PlateSettings: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let name: String
    @State private var on = false
    @State private var cfg = PlateCfg()
    @State private var plateDisp = 20.0
    @State private var baseDisp = 0.0

    private var exLb: Bool { WU.lb(for: name) }
    private var exUnit: String { WU.symbol(for: name) }
    private var exPlates: [Double] { WU.plateWeights(lb: exLb) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Track by Plates (no math)", isOn: $on.animation())
                } footer: { Text("For plate-loaded machines like Prime: tap + / − for plates per peg (shown as 2/1×8) and total weight is calculated automatically.") }
                if on {
                    Section("Machine") {
                        Stepper("Pegs: \(cfg.pegs) (\(cfg.labels.joined(separator: ", ")))", value: $cfg.pegs, in: 1...3)
                        Picker("Weight per Plate", selection: $plateDisp) {
                            ForEach(exPlates, id: \.self) { Text("\(fmtNum($0)) \(exUnit)").tag($0) }
                        }
                        Stepper("Base Weight: \(fmtNum(baseDisp)) \(exUnit)", value: $baseDisp, in: 0...(exLb ? 450 : 200), step: 2.5)
                    }
                }
            }
            .navigationTitle(DataVocab.exercise(name)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        var saved = cfg
                        saved.kg = (WU.toKg(plateDisp, fromLb: exLb) * 100).rounded() / 100
                        saved.base = (WU.toKg(baseDisp, fromLb: exLb) * 100).rounded() / 100
                        store.plateCfg[name] = on ? saved : nil
                        dismiss()
                    }.bold()
                }
            }
            .onAppear {
                if let c = store.plateCfg[name] {
                    cfg = c
                    on = true
                    let d = WU.display(c.kg, inLb: exLb)
                    plateDisp = exPlates.min(by: { abs($0 - d) < abs($1 - d) }) ?? exPlates[0]
                    baseDisp = WU.display(c.base, inLb: exLb)
                } else {
                    plateDisp = exLb ? 45 : 20
                    baseDisp = 0
                }
            }
        }
        .toggleStyle(GreenSwitch())
    }
}

struct StrID: Identifiable { let id: String }
struct UUIDIdent: Identifiable { let id: UUID }

/// 记录页的纯逻辑（下一组休息信息、删除组/动作与定点撤销），便于单元测试覆盖
enum EntryFlowLogic {
    /// 加一组时的初始行：计时动作只抄重量和挂片，不抄秒数；普通力量动作照旧抄上一组
    static func makeAddedSet(for exercise: Exercise) -> SetRow {
        guard let last = exercise.sets.last else { return SetRow() }
        if exercise.isTimed {
            return SetRow(w: last.w, r: "", p: last.p)
        }
        return SetRow(w: last.w, r: last.r, p: last.p)
    }

    struct RestTrigger: Equatable {
        let exID: UUID
        let setID: UUID
        let byCheck: Bool
    }

    /// 只有「填次数触发休息（byCheck == false）」且该组仍未打勾、仍有次数且在 autoRestFired 中时才排除；
    /// 打勾触发（byCheck == true）后又取消勾说明点错了，不排除，高亮 / 休息条 / 锁屏统一回到这组。
    static func pendingUncheckedSetID(
        trigger: RestTrigger?,
        in exercises: [Exercise],
        autoRestFired: Set<UUID>
    ) -> UUID? {
        guard let trigger, !trigger.byCheck, autoRestFired.contains(trigger.setID) else { return nil }
        guard let ex = exercises.first(where: { $0.id == trigger.exID }),
              let s = ex.sets.first(where: { $0.id == trigger.setID }),
              !s.isDone,
              AutoRest.isComplete(s) else { return nil }
        return trigger.setID
    }

    static func currentActiveSetID(
        in exercises: [Exercise],
        lastDoneExerciseID: UUID?,
        trigger: RestTrigger?,
        autoRestFired: Set<UUID>
    ) -> UUID? {
        let pending = pendingUncheckedSetID(trigger: trigger, in: exercises, autoRestFired: autoRestFired)
        return AutoRest.nextUp(in: exercises, anchor: lastDoneExerciseID, excludingSetID: pending)?.setID
    }

    struct NextRestInfo: Equatable {
        let nextExercise: String?
        let nextSetLabel: String?
        let nextIndex: Int?
        let nextTotal: Int?
        let nextWeight: String?
        let nextReps: Int?
        let allSetsDone: Bool
    }

    struct DeletedSetToken {
        let exID: UUID
        let index: Int
        let removed: SetRow
        let wasFired: Bool
    }

    struct DeletedSetUndo {
        let message: String
        let token: DeletedSetToken
    }

    struct DeletedExerciseToken {
        let index: Int
        let removed: Exercise
        let firedIDs: Set<UUID>
    }

    struct DeletedExerciseUndo {
        let message: String
        let token: DeletedExerciseToken
    }

    static func prevHint(_ prev: Exercise?, _ i: Int, in cur: [SetRow], _ k: KeyPath<SetRow, String>, _ fallback: String, inLb: Bool = WU.lb) -> String {
        guard let p = prev, !p.sets.isEmpty else { return fallback }
        let tag = i < cur.count ? cur[i].normalizedTag : nil
        let ps = ProgressJudge.alignedPrevious(at: i, in: cur, previous: p.sets)
            ?? p.sets.last(where: { $0.normalizedTag == tag })
            ?? p.sets[min(i, p.sets.count - 1)]
        let v = ps[keyPath: k]
        if v.isEmpty { return fallback }
        return k == \.w ? WU.displayString(fromStoredKg: v, inLb: inLb) : v
    }

    struct ResolvedSetTarget: Equatable {
        let weightKg: String
        let weightDisplay: String?
        let repsString: String
        let repsInt: Int?
    }

    /// 统一取值顺序：组里已填的 → 历史提示值（prevHint）→ 本次上一组 → fallback（RestTimer.nextWeight / nextReps）
    static func resolveTargetValues(
        for ex: Exercise,
        setIndex si: Int,
        historyPrevExercise: Exercise?,
        fallbackWeight: String? = nil,
        fallbackReps: Int? = nil
    ) -> ResolvedSetTarget {
        let set = ex.sets[si]
        let exLb = WU.lb(for: ex.name)
        let exUnit = WU.symbol(for: ex.name)
        let prevInSession: SetRow? = si > 0 ? ex.sets[si - 1] : nil

        let (weightKg, weightDisplay): (String, String?) = {
            let curW = set.w.trimmingCharacters(in: .whitespacesAndNewlines)
            if !curW.isEmpty {
                let disp = WU.displayString(fromStoredKg: curW, inLb: exLb)
                return (curW, disp.isEmpty ? nil : "\(disp) \(exUnit)")
            }
            let hintW = prevHint(historyPrevExercise, si, in: ex.sets, \.w, "", inLb: exLb)
            if !hintW.isEmpty, hintW != "0" {
                return (WU.storedKgString(fromInput: hintW, fromLb: exLb), "\(hintW) \(exUnit)")
            }
            if let pw = prevInSession?.w.trimmingCharacters(in: .whitespacesAndNewlines), !pw.isEmpty {
                let disp = WU.displayString(fromStoredKg: pw, inLb: exLb)
                return (pw, disp.isEmpty ? nil : "\(disp) \(exUnit)")
            }
            if let refW = fallbackWeight?.trimmingCharacters(in: .whitespacesAndNewlines), !refW.isEmpty {
                let numeric = refW
                    .replacingOccurrences(of: " kg", with: "")
                    .replacingOccurrences(of: " lb", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !numeric.isEmpty {
                    let stored = WU.storedKgString(fromInput: numeric, fromLb: exLb)
                    let disp = WU.displayString(fromStoredKg: stored, inLb: exLb)
                    return (stored, disp.isEmpty ? refW : "\(disp) \(exUnit)")
                }
            }
            return ("", nil)
        }()

        let (repsString, repsInt): (String, Int?) = {
            let curR = set.r.trimmingCharacters(in: .whitespacesAndNewlines)
            if !curR.isEmpty {
                let total = SetRow.total(curR).flatMap { $0 > 0 ? Int($0.rounded()) : nil }
                return (curR, total)
            }
            let hintR = prevHint(historyPrevExercise, si, in: ex.sets, \.r, "", inLb: exLb)
            if !hintR.isEmpty, hintR != "0" {
                let total = SetRow.total(hintR).flatMap { $0 > 0 ? Int($0.rounded()) : nil }
                return (hintR, total)
            }
            if let pr = prevInSession?.r.trimmingCharacters(in: .whitespacesAndNewlines), !pr.isEmpty {
                let total = SetRow.total(pr).flatMap { $0 > 0 ? Int($0.rounded()) : nil }
                return (pr, total)
            }
            if let refR = fallbackReps, refR > 0 {
                return ("\(refR)", refR)
            }
            return ("", nil)
        }()

        return ResolvedSetTarget(
            weightKg: weightKg,
            weightDisplay: weightDisplay,
            repsString: repsString,
            repsInt: repsInt
        )
    }

    static func completeSetFromLiveActivity(
        in exercises: inout [Exercise],
        anchorID: UUID?,
        pendingSetID: UUID? = nil,
        fallbackWeight: String?,
        fallbackReps: Int?,
        historyPrevExercise: (String) -> Exercise?
    ) -> NextUp? {
        if let pendingSetID {
            for ei in exercises.indices {
                if let si = exercises[ei].sets.firstIndex(where: { $0.id == pendingSetID }),
                   !exercises[ei].sets[si].isDone {
                    exercises[ei].sets[si].done = true
                    break
                }
            }
        }
        guard let target = AutoRest.nextUp(in: exercises, anchor: anchorID) else {
            return nil
        }
        let xi = target.exerciseIndex
        let si = target.setIndex
        let isTimed = exercises[xi].isTimed
        let histEx = historyPrevExercise(exercises[xi].name)
        let resolved = resolveTargetValues(
            for: exercises[xi],
            setIndex: si,
            historyPrevExercise: histEx,
            fallbackWeight: isTimed ? nil : fallbackWeight,
            fallbackReps: isTimed ? nil : fallbackReps
        )
        if !isTimed, exercises[xi].sets[si].w.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !resolved.weightKg.isEmpty {
            exercises[xi].sets[si].w = resolved.weightKg
        }
        if exercises[xi].sets[si].r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !resolved.repsString.isEmpty {
            exercises[xi].sets[si].r = resolved.repsString
        }
        exercises[xi].sets[si].done = true
        return target
    }

    static func nextRestInfo(
        in exercises: [Exercise],
        justDoneExID: UUID,
        excludingSetID: UUID? = nil,
        historyPrevExercise: (String) -> Exercise?
    ) -> NextRestInfo {
        guard let next = AutoRest.nextUp(in: exercises, anchor: justDoneExID, excludingSetID: excludingSetID) else {
            return NextRestInfo(
                nextExercise: nil,
                nextSetLabel: nil,
                nextIndex: nil,
                nextTotal: nil,
                nextWeight: nil,
                nextReps: nil,
                allSetsDone: true
            )
        }
        let nextEx = exercises[next.exerciseIndex]
        let isOtherExercise = (nextEx.id != justDoneExID)
        let prevEx = historyPrevExercise(nextEx.name)
        let resolved = resolveTargetValues(
            for: nextEx,
            setIndex: next.setIndex,
            historyPrevExercise: prevEx
        )

        if nextEx.isTimed {
            let sec = resolved.repsInt ?? Int(TimedExercise.seconds(of: nextEx.sets[next.setIndex]).rounded())
            let timedDisp: String? = sec > 0
                ? TimedExercise.restDisplay(seconds: sec, weightDisplay: resolved.weightDisplay)
                : resolved.weightDisplay
            return NextRestInfo(
                nextExercise: isOtherExercise ? nextEx.name : nil,
                nextSetLabel: SetRow.displayLabel(at: next.setIndex, in: nextEx.sets),
                nextIndex: next.setIndex + 1,
                nextTotal: nextEx.sets.count,
                nextWeight: timedDisp,
                nextReps: nil,
                allSetsDone: false
            )
        }

        return NextRestInfo(
            nextExercise: isOtherExercise ? nextEx.name : nil,
            nextSetLabel: SetRow.displayLabel(at: next.setIndex, in: nextEx.sets),
            nextIndex: next.setIndex + 1,
            nextTotal: nextEx.sets.count,
            nextWeight: resolved.weightDisplay,
            nextReps: resolved.repsInt,
            allSetsDone: false
        )
    }

    static func deleteSetMessage(label: String, isChinese: Bool = AppLang.isChinese) -> String {
        if label == "W" {
            return isChinese ? "已删除热身组" : "Warm-up set deleted"
        }
        if label == "D" {
            return isChinese ? "已删除递减组" : "Drop set deleted"
        }
        return isChinese ? "已删除第 \(label) 组" : "Set \(label) deleted"
    }

    static func deleteSet(
        in exercises: inout [Exercise],
        autoRestFired: inout Set<UUID>,
        exID: UUID,
        setID: UUID,
        isChinese: Bool = AppLang.isChinese
    ) -> DeletedSetUndo? {
        guard let xi = exercises.firstIndex(where: { $0.id == exID }),
              let si = exercises[xi].sets.firstIndex(where: { $0.id == setID }) else { return nil }
        let removed = exercises[xi].sets[si]
        let wasFired = autoRestFired.contains(setID)
        let label = SetRow.displayLabel(at: si, in: exercises[xi].sets)
        exercises[xi].sets.remove(at: si)
        autoRestFired.remove(setID)
        let token = DeletedSetToken(exID: exID, index: si, removed: removed, wasFired: wasFired)
        return DeletedSetUndo(message: deleteSetMessage(label: label, isChinese: isChinese), token: token)
    }

    static func restoreSet(
        _ token: DeletedSetToken,
        into exercises: inout [Exercise],
        autoRestFired: inout Set<UUID>
    ) {
        guard let xi = exercises.firstIndex(where: { $0.id == token.exID }) else { return }
        let at = min(token.index, exercises[xi].sets.count)
        exercises[xi].sets.insert(token.removed, at: at)
        if token.wasFired {
            autoRestFired.insert(token.removed.id)
        }
    }

    static func deleteExercise(
        in exercises: inout [Exercise],
        autoRestFired: inout Set<UUID>,
        exID: UUID,
        isChinese: Bool = AppLang.isChinese
    ) -> DeletedExerciseUndo? {
        guard let xi = exercises.firstIndex(where: { $0.id == exID }) else { return nil }
        let removed = exercises[xi]
        let setIDs = Set(removed.sets.map(\.id))
        let firedIDs = autoRestFired.intersection(setIDs)
        exercises.remove(at: xi)
        autoRestFired.subtract(firedIDs)
        let display = removed.displayName
        let msg = isChinese ? "已删除\(display)" : "Deleted \(display)"
        let token = DeletedExerciseToken(index: xi, removed: removed, firedIDs: firedIDs)
        return DeletedExerciseUndo(message: msg, token: token)
    }

    static func restoreExercise(
        _ token: DeletedExerciseToken,
        into exercises: inout [Exercise],
        autoRestFired: inout Set<UUID>
    ) {
        let at = min(token.index, exercises.count)
        exercises.insert(token.removed, at: at)
        autoRestFired.formUnion(token.firedIDs)
    }
}


// 键盘输入格：自己存一份文字，打字时不被外面的数据刷新打断（iOS 27.3 打 120 会吞 0）
// 用 UIKit 的输入框：iOS 27.3 上 SwiftUI 的 TextField 打字会丢字（打不出 12、120），所以所有数字格都用这个
// 每一下按键、格子变化、弹出收起都记进问题日志
struct NumField: UIViewRepresentable {
    @Binding var value: String
    var decimal: Bool
    var label = "Number"
    var placeholder = ""
    var font: UIFont? = nil
    var color: UIColor? = nil
    var align: NSTextAlignment = .center
    var allowPlus = false      // 次数格：可以写 10+5（组内暂停），键盘上面多一个「＋ 再做几次」
    var onFocus: ((Bool) -> Void)? = nil
    var onDone: (() -> Void)? = nil

    @MainActor static var editingLabel: String? = nil
    // 按格子名找输入框（加一组后跳到新的重量格用）
    @MainActor static var all: [String: WeakField] = [:]
    final class WeakField { weak var f: UITextField?; init(_ f: UITextField) { self.f = f } }
    @MainActor static func focus(_ label: String, tries: Int = 6) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if let f = all[label]?.f, f.window != nil {
                f.becomeFirstResponder()
                f.selectAll(nil)      // 抄来的数字整个选中，直接打就替换掉
            } else if tries > 0 { focus(label, tries: tries - 1) }
        }
    }
    // 打字中输入框被换掉（页面刷新把它重建了）：记下刚才打到哪，新的输入框接着打，键盘不收
    @MainActor static var lost: (label: String, text: String, at: Date)? = nil

    func makeUIView(context: Context) -> UITextField {
        if let e = NumField.editingLabel { BugLog.add("⚠ 输入框重建：「\(e)」正在打字时又建了一个「\(label)」") }
        let f = UITextField()
        if let l = NumField.lost, l.label == label, Date().timeIntervalSince(l.at) < 1 {
            NumField.lost = nil
            BugLog.add("⚠ 接着打：「\(label)」恢复成 \"\(l.text)\"")
            DispatchQueue.main.async {
                f.text = l.text
                f.becomeFirstResponder()
            }
        }
        f.inlinePredictionType = .no
        f.textContentType = nil
        f.keyboardType = decimal ? .decimalPad : .asciiCapableNumberPad
        f.textAlignment = align
        f.font = font ?? UIFont(name: "Noteworthy-Bold", size: 24) ?? .systemFont(ofSize: 24, weight: .bold)
        f.textColor = color ?? UIColor(Paper.ink)
        f.tintColor = color ?? UIColor(Paper.ink)
        f.placeholder = placeholder.isEmpty ? nil : placeholder
        // 格子窄、手写字体大：三位数（120）放不下会被挤掉最后一位，看起来像没打进去。放不下就自动缩小字
        f.adjustsFontSizeToFitWidth = true
        f.minimumFontSize = 11
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.smartInsertDeleteType = .no
        f.text = value
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coord.changed(_:)), for: .editingChanged)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // 键盘上面的「完成」
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        var items = [UIBarButtonItem(systemItem: .flexibleSpace)]
        if allowPlus {
            let plus = UIBarButtonItem(title: String(localized: "+ Rest-Pause"), style: .plain, target: context.coordinator, action: #selector(Coord.addPlus))
            plus.tintColor = .systemOrange
            items.append(plus)
        }
        items.append(UIBarButtonItem(title: String(localized: "Done"), style: .done, target: context.coordinator, action: #selector(Coord.doneTapped)))
        bar.items = items
        context.coordinator.field = f
        f.inputAccessoryView = bar
        NumField.all = NumField.all.filter { $0.value.f != nil }
        NumField.all[label] = WeakField(f)
        return f
    }
    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.parent = self
        if f.text != value {
            if f.isFirstResponder, allowPlus, value.hasSuffix("+"), value == (f.text ?? "") + "+" {
                // 键盘开着时点了手写板上的「＋」：格子里也补上 +，接着打的数字跟在后面
                f.text = value
                BugLog.add("键盘 \(label) 补上 +，现在是 \"\(value)\"")
            } else if f.isFirstResponder {
                if (f.text ?? "") != value { BugLog.add("键盘 \(label) 外面的值是 \"\(value)\"，格子里是 \"\(f.text ?? "")\"（打字中，不覆盖）") }
            } else { f.text = value }
        }
    }
    static func dismantleUIView(_ f: UITextField, coordinator: Coord) {
        if f.isFirstResponder {
            BugLog.add("⚠ 输入框被拆掉：「\(coordinator.parent.label)」打字中，格子里是 \"\(f.text ?? "")\"")
            NumField.editingLabel = nil
            NumField.lost = (coordinator.parent.label, f.text ?? "", Date())
            coordinator.dismantled = true
        }
    }
    func makeCoordinator() -> Coord { Coord(self) }

    final class Coord: NSObject, UITextFieldDelegate {
        var parent: NumField
        var dismantled = false
        var skipped = false
        weak var field: UITextField?
        init(_ p: NumField) { parent = p }
        var allowed: String { parent.allowPlus ? "0123456789.+" : "0123456789." }
        // 组内暂停：10 后面加个 +，接着打 5
        @objc func addPlus() {
            guard let f = field else { return }
            let t = f.text ?? ""
            guard !t.isEmpty, !t.hasSuffix("+") else { return }
            f.text = t + "+"
            BugLog.add("按键 \(parent.label) \"+\"（组内暂停）")
            changed(f)
        }
        @objc func doneTapped() {
            guard let f = field else { return }
            let t = ascii(f.text ?? "")
            let n = t.filter { allowed.contains($0) }
            if n != (f.text ?? "") { f.text = n }
            if parent.value != n { parent.value = n }
            parent.onDone?()
            f.resignFirstResponder()
        }
        func textFieldShouldBeginEditing(_ f: UITextField) -> Bool {
            parent.onFocus?(true)      // 在键盘弹出之前就通知（手写板上的「认成」靠这个不被关掉）
            return true
        }
        func textFieldDidBeginEditing(_ f: UITextField) {
            NumField.editingLabel = parent.label
            BugLog.add("键盘 \(parent.label) 弹出，格子里是 \"\(f.text ?? "")\"，格子宽 \(Int(f.bounds.width))")
        }
        // 全角数字、中文句号这些换成普通的
        private func ascii(_ s: String) -> String {
            String(s.map { c -> Character in
                if let v = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1, (0xFF10...0xFF19).contains(v) {
                    return Character(UnicodeScalar(v - 0xFF10 + 0x30)!)
                }
                switch c { case "。", "．": return "."; case "＋": return "+"; default: return c }
            })
        }
        func textField(_ f: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            BugLog.add("按键 \(parent.label) " + (string.isEmpty ? "⌫ 删除" : "\"\(string)\"") + "（原来 \"\(f.text ?? "")\"，位置 \(range.location)/\(range.length)）")
            if string.isEmpty { return true }
            let clean = ascii(string).filter { allowed.contains($0) }
            // iOS 27.3 中文键盘：打完 12 再按 0，会先送来一个「一」把 12 整个换掉，结果格子被清空。不是数字的一律不收，原来的数字留着
            if clean.isEmpty {
                BugLog.add("  ⚠ 不是数字，忽略「\(string)」，格子还是 \"\(f.text ?? "")\"")
                skipped = true
                return false
            }
            if skipped {
                // 刚忽略过怪字：键盘以为格子已经被换掉了，它给的位置不可信，直接接在后面
                skipped = false
                f.text = (f.text ?? "") + clean
                BugLog.add("  接在后面：\"\(f.text ?? "")\"")
                changed(f)
                return false
            }
            if clean != string {
                // 混着别的字：只把数字插进去
                let t = (f.text ?? "") as NSString
                guard range.location + range.length <= t.length else { return false }
                f.text = t.replacingCharacters(in: range, with: clean)
                changed(f)
                return false
            }
            return true
        }
        @objc func changed(_ f: UITextField) {
            if f.markedTextRange != nil { return }   // 键盘还在拼字（候选中），等它定下来再说
            let t = ascii(f.text ?? "")
            let n = t.filter { allowed.contains($0) }
            if n != (f.text ?? "") { f.text = n }
            BugLog.add("  → 格子 \(parent.label) \"\(n)\"")
            if parent.value != n { parent.value = n }
        }
        func textFieldDidEndEditing(_ f: UITextField) {
            if dismantled { return }    // 被拆掉引起的收起：交给新的输入框接着打，别把半截数字写回去
            if f.window == nil {        // 输入框已经不在页面上了（被刷新掉）
                BugLog.add("⚠ 输入框被移走：「\(parent.label)」打字中，格子里是 \"\(f.text ?? "")\"")
                NumField.lost = (parent.label, f.text ?? "", Date())
            }
            let n = (f.text ?? "").filter { allowed.contains($0) }
            if parent.value != n { parent.value = n }
            NumField.editingLabel = nil
            BugLog.add("键盘 \(parent.label) 收起，最后是 \"\(n)\"，存进去的是 \"\(parent.value)\"，字要 \(Int((f.text ?? "" as String).size(withAttributes: [.font: f.font ?? UIFont.systemFont(ofSize: 24)]).width)) 宽 / 格子 \(Int(f.bounds.width))")
            parent.onFocus?(false)
        }
    }
}


// MARK: - 横屏记录：一行一个动作，一格一组，右边是手写板
extension EntryView {
    private var wide: Bool { land && vClass == .compact }

    private func setLand(_ on: Bool) {
        if on && timedRun != nil {
            commitRunningTimedSetIfNeeded(triggerRest: false)
        }
        BugLog.add(on ? "切到横屏记录" : "切回竖屏记录")
        withAnimation(.snappy) { land = on }
        Orientation.set(on ? .landscape : prevLock)
        Haptic.tap()
    }

    private var landBody: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    landHeader
                    if workout.exercises.isEmpty {
                        Text("Tap \"+ Add Exercise\" below to start").font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 24)
                    }
                    ForEach(Array(workout.exercises.enumerated()), id: \.element.id) { i, ex in
                        landRow(i, exBinding(ex.id))
                    }
                    landAdd.padding(.vertical, 10)
                }
                .padding(.horizontal, 12).padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Paper.bg)
            if inputMode != 2 {
                Group {
                    if let c = writing {
                        let isTimedCell = workout.exercises.first(where: { $0.id == c.ex })?.isTimed ?? false
                        HandPad(value: cellBinding(c), title: cellTitle(c), plus: !c.weight && !isTimedCell, padHeight: 150,
                                onInk: { saveInk(c, $0) },
                                onNext: {
                                    if !c.weight { finishedEditing(exID: c.ex, setID: c.set) }
                                    nextCell(c)
                                },
                                onClose: {
                                    finishedEditing(exID: c.ex, setID: c.set)
                                    withAnimation(.snappy) { writing = nil }
                                })
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "hand.draw").font(.title).foregroundStyle(Paper.pencil)
                            Text("Tap a cell on the left to handwrite here").font(.subheadline).foregroundStyle(Paper.pencil)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: 300)
                .background(Color(.systemGroupedBackground))
            }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let notice = autoRestNotice {
                    autoRestBanner(notice)
                        .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
                UndoBar(item: $undo)
            }
            .padding(.bottom, 12)
        }
        .animation(Motion.reduce ? .easeOut(duration: 0.18) : .spring(response: 0.34, dampingFraction: 0.78), value: autoRestNotice)
    }

    private var landHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Day.shortDate(workout.date)).font(Paper.hand(24))
            Text(workout.parts.isEmpty ? String(localized: "What's Today's Plan?") : DataVocab.partsJoined(workout.parts))
                .font(.system(size: 18, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Text("\(workout.setCount) sets logged").font(.caption.bold()).foregroundStyle(Paper.pencil)
        }
        .foregroundStyle(Paper.ink)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Paper.rule).frame(height: 1) }
    }

    @ViewBuilder private func landRow(_ i: Int, _ x: Binding<Exercise>) -> some View {
        let name = x.wrappedValue.name
        let color = Parts.of(name).map(Parts.color) ?? Brand.pink
        let prev = history[name]?.prevExercise
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                    .frame(width: 20, height: 20).background(Circle().fill(color))
                VStack(alignment: .leading, spacing: 1) {
                    if let ink = InkStore.has(x.wrappedValue.inkName) { InkView(id: ink, height: 22) }
                    else { Text(x.wrappedValue.displayName).font(.subheadline.bold()).foregroundStyle(Paper.ink).lineLimit(2).minimumScaleFactor(0.7) }
                    if x.wrappedValue.isRP { Text("(Rest-Pause)").font(.caption2.bold()).foregroundStyle(.orange) }
                }
            }
            .frame(width: 118, alignment: .leading)
            if x.wrappedValue.isCardio {
                NumField(value: Binding(get: { x.wrappedValue.sets.first?.min ?? "" }, set: { v in
                    if x.wrappedValue.sets.isEmpty { x.wrappedValue.sets = [SetRow()] }
                    x.wrappedValue.sets[0].min = v.filter { "0123456789.".contains($0) }
                }), decimal: true, label: String(localized: "\(x.wrappedValue.displayName) Duration"), placeholder: "0")
                .frame(width: 70, height: 36)
                .overlay(alignment: .bottom) { Rectangle().fill(Paper.ink.opacity(0.3)).frame(height: 1.5) }
                Text("min").font(.caption).foregroundStyle(Paper.pencil)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(x.wrappedValue.sets.enumerated()), id: \.element.id) { si, s in
                            landCell(x, si, s, prev, name)
                        }
                        Button {
                            addSet(x)
                        } label: {
                            Image(systemName: "plus").font(.headline).foregroundStyle(Paper.pencil)
                                .frame(width: 40, height: 52)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Paper.ink.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Paper.rule).frame(height: 1) }
    }

    private func landCell(_ x: Binding<Exercise>, _ si: Int, _ s: SetRow, _ prev: Exercise?, _ name: String) -> some View {
        let exLb = WU.lb(for: name)
        let exUnit = WU.symbol(for: name)
        let ps: SetRow? = ProgressJudge.alignedPrevious(at: si, in: x.wrappedValue.sets, previous: prev?.sets)
        let exID = x.wrappedValue.id
        let isTimed = x.wrappedValue.isTimed
        return VStack(spacing: 0) {
            if isTimed {
                let secBinding = Binding<String>(
                    get: { setBinding(x, s.id, \.r).wrappedValue },
                    set: { v in
                        setBinding(x, s.id, \.r).wrappedValue = v
                        if (SetRow.total(v) ?? 0) > 0 {
                            typedTimedSets.insert(s.id)
                        } else {
                            typedTimedSets.remove(s.id)
                        }
                    }
                )
                let secHint: String = {
                    if let ps {
                        let pv = Int(TimedExercise.seconds(of: ps).rounded())
                        if pv > 0 { return "\(pv)" }
                    }
                    return String(localized: "Seconds")
                }()
                let prevTimedText: String = {
                    if let ps {
                        let pv = TimedExercise.seconds(of: ps)
                        if pv > 0 {
                            return String(localized: "Last \(TimedExercise.text(pv))")
                        }
                    }
                    return String(localized: "Set \(si + 1)")
                }()
                cellField(
                    secHint,
                    secBinding,
                    WriteCell(ex: exID, set: s.id, weight: false),
                    ink: InkStore.has(s.inkR),
                    unitSuffix: AppLang.isChinese ? "秒" : "s",
                    allowPlus: false
                )
                Text(prevTimedText)
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Paper.pencil).lineLimit(1).minimumScaleFactor(0.85)
            } else {
                HStack(spacing: 1) {
                    if store.plateCfg[name] != nil {
                        // 挂片的动作：重量按挂片算，点一下去调挂片
                        Text(s.w.isEmpty ? String(localized: "Plates") : WU.displayString(fromStoredKg: s.w, inLb: exLb)).font(Paper.hand(20)).foregroundStyle(Paper.ink)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .onTapGesture { plateFor = name }
                    } else {
                        cellField(prevHint(history[name]?.reference, si, in: x.wrappedValue.sets, \.w, exUnit, inLb: exLb), setBinding(x, s.id, \.w), WriteCell(ex: exID, set: s.id, weight: true), ink: InkStore.has(s.inkW))
                    }
                    Text("×").font(Paper.hand(16)).foregroundStyle(Paper.ink.opacity(0.6))
                    cellField(prevHint(history[name]?.reference, si, in: x.wrappedValue.sets, \.r, String(localized: "Reps"), inLb: exLb), setBinding(x, s.id, \.r), WriteCell(ex: exID, set: s.id, weight: false), ink: InkStore.has(s.inkR))
                }
                Text(ps.map { String(localized: "Last \($0.w.isEmpty ? "—" : WU.displayString(fromStoredKg: $0.w, inLb: exLb))×\($0.r.isEmpty ? "—" : $0.r)") } ?? String(localized: "Set \(si + 1)"))
                    .font(.system(size: 9, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Paper.pencil).lineLimit(1)
            }
        }
        .frame(width: 112)
        .padding(.horizontal, 4).padding(.bottom, 3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Paper.ink.opacity(0.04)))
        .id(s.id)
        .contextMenu {
            Button("Delete Set", role: .destructive) {
                deleteSet(exID: exID, setID: s.id)
            }
        }
    }

    private var landAdd: some View {
        Menu {
            Button { askName = true } label: { Label("Type Exercise Name…", systemImage: "keyboard") }
            let sug = suggestions
            if !sug.isEmpty {
                Section("Suggested") {
                    ForEach(sug, id: \.self) { n in Button(DataVocab.exercise(n)) { add(n); focusFirstEmpty() } }
                }
            }
        } label: {
            Label("Add Exercise", systemImage: "plus").font(.subheadline.bold()).foregroundStyle(Paper.ink)
                .frame(width: 150, height: 38)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Paper.ink.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
    }

    // 加了新动作，手写板直接跳到它的第一格
    private func focusFirstEmpty() {
        guard wide, inputMode != 2, let x = workout.exercises.last, !x.isCardio, let s = x.sets.first else { return }
        withAnimation(.snappy) { writing = WriteCell(ex: x.id, set: s.id, weight: !x.isTimed && store.plateCfg[x.name] == nil) }
    }
}

// MARK: - 记录页单组行（训记式 5 列表格：组 / 上次 / kg / 次 / ✓，独立 Equatable 视图）
struct SetLineView: View, Equatable {
    @Environment(\.colorScheme) private var colorScheme
    @State private var editingDoneWeight = false
    @State private var editingDoneReps = false
    let index: Int
    let set: SetRow
    let prevSet: SetRow?
    let prevWeightHint: String
    let prevRepsHint: String
    let exID: UUID
    let exName: String
    let exDisplayName: String
    let exLb: Bool
    let exUnit: String
    let perExerciseUnitEnabled: Bool
    let allBest: Double?
    let plateCfg: PlateCfg?
    let inputMode: Int
    let activeWeight: Bool
    let activeReps: Bool
    let inkW: String?
    let inkR: String?
    let inkTick: Int
    let onWeightChange: (String) -> Void
    let onRepsChange: (String) -> Void
    let onTapWeightCell: () -> Void
    let onTapRepsCell: () -> Void
    let onDoneCell: () -> Void
    let onBumpPlate: (Int, Int) -> Void
    let onDeleteSet: () -> Void
    var setLabel: String? = nil
    var isCurrent: Bool = false
    var onCycleTag: (() -> Void)? = nil
    var onToggleDone: (() -> Void)? = nil

    static func == (lhs: SetLineView, rhs: SetLineView) -> Bool {
        lhs.index == rhs.index
            && lhs.set == rhs.set
            && lhs.prevSet == rhs.prevSet
            && lhs.prevWeightHint == rhs.prevWeightHint
            && lhs.prevRepsHint == rhs.prevRepsHint
            && lhs.exID == rhs.exID
            && lhs.exName == rhs.exName
            && lhs.exDisplayName == rhs.exDisplayName
            && lhs.exLb == rhs.exLb
            && lhs.exUnit == rhs.exUnit
            && lhs.perExerciseUnitEnabled == rhs.perExerciseUnitEnabled
            && lhs.allBest == rhs.allBest
            && lhs.plateCfg == rhs.plateCfg
            && lhs.inputMode == rhs.inputMode
            && lhs.activeWeight == rhs.activeWeight
            && lhs.activeReps == rhs.activeReps
            && lhs.inkW == rhs.inkW
            && lhs.inkR == rhs.inkR
            && lhs.inkTick == rhs.inkTick
            && lhs.setLabel == rhs.setLabel
            && lhs.isCurrent == rhs.isCurrent
    }

    private var weightDisplay: String {
        WU.displayString(fromStoredKg: set.w, inLb: exLb)
    }

    private var weightLabel: String {
        let field = String(localized: "Weight (\(exUnit))")
        return String(localized: "\(exDisplayName) · Set \(index + 1) · \(field)")
    }

    private var repsLabel: String {
        let field = String(localized: "Reps")
        return String(localized: "\(exDisplayName) · Set \(index + 1) · \(field)")
    }

    /// 重量、次数各自和上次同一组比（ProgressJudge.setTrends），两个同时显示；热身 / 递减组不比较
    private var weightDelta: (text: String, trend: Trend)? {
        let t = ProgressJudge.setTrends(set, prevSet).weight
        guard t != .none, let prevSet else { return nil }
        return (ProgressJudge.deltaLabel(cur: set.weight, prev: prevSet.weight, isWeight: true, inLb: exLb), t)
    }

    private var repsDelta: (text: String, trend: Trend)? {
        let t = ProgressJudge.setTrends(set, prevSet).reps
        guard t != .none, let prevSet else { return nil }
        return (ProgressJudge.deltaLabel(cur: set.reps, prev: prevSet.reps, isWeight: false, inLb: exLb), t)
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let isDone = set.isDone
        let rowShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let effectiveLabel = setLabel ?? "\(index + 1)"
        let normalizedTag = set.normalizedTag
        let isZh = AppLang.isChinese

        let prevText: String = {
            guard let prevSet else { return "—" }
            let pw = WU.displayString(fromStoredKg: prevSet.w, inLb: exLb)
            if pw.isEmpty && prevSet.r.isEmpty { return "—" }
            return "\(pw.isEmpty ? "0" : pw) × \(prevSet.r.isEmpty ? "0" : prevSet.r)"
        }()

        HStack(spacing: 6) {
            // 1. 组号列（点击切换 W / D / 普通序号；点击区域高 44）
            Button {
                onCycleTag?()
            } label: {
                Text(effectiveLabel)
                    .font(.system(size: normalizedTag != nil ? 13 : 14, weight: normalizedTag != nil ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(
                        normalizedTag == "D"
                            ? Theme.accent
                            : (normalizedTag == "W" ? Color.primary : Color.secondary)
                    )
                    .frame(width: 28, height: 28)
                    .background {
                        if normalizedTag == "W" {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(dark ? 0.14 : 0.08))
                        } else if normalizedTag == "D" {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Theme.accent.opacity(dark ? 0.18 : 0.12))
                        }
                    }
                    .frame(width: 28, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isZh ? "切换热身或递减组标记" : "Toggle warm-up or drop set tag")

            // 2. 上次列（统一次要灰）
            Text(prevText)
                .font(.system(size: 13, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)

            // 3. 重量列（挂片或输入格/已打勾数字）
            Group {
                if let cfg = plateCfg {
                    plateSteppers(cfg)
                        .frame(width: 112)
                } else {
                    tableCell(
                        hint: prevWeightHint,
                        text: weightDisplay,
                        isWeight: true,
                        isDone: isDone,
                        active: activeWeight,
                        editingDone: $editingDoneWeight,
                        label: weightLabel,
                        ink: inkW,
                        delta: weightDelta,
                        dark: dark,
                        onChange: onWeightChange,
                        onTap: onTapWeightCell
                    )
                    .frame(width: 84)
                }
            }

            // 4. 次数列
            tableCell(
                hint: prevRepsHint,
                text: set.r,
                isWeight: false,
                isDone: isDone,
                active: activeReps,
                editingDone: $editingDoneReps,
                label: repsLabel,
                ink: inkR,
                delta: repsDelta,
                dark: dark,
                onChange: onRepsChange,
                onTap: onTapRepsCell
            )
            .frame(width: 60)

            // 5. ✓ 勾选列（看得见的圆 30，点击区域 44×44）
            Button {
                onToggleDone?()
            } label: {
                ZStack {
                    if isDone {
                        Circle()
                            .fill(Color(.systemGreen))
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.white)
                    } else {
                        Circle()
                            .fill(isCurrent ? Color.clear : Color.primary.opacity(dark ? 0.12 : 0.08))
                            .overlay(
                                Circle().strokeBorder(
                                    isCurrent ? Theme.accent : Color.clear,
                                    lineWidth: 1.5
                                )
                            )
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isCurrent ? Theme.accent : Color.secondary.opacity(0.65))
                    }
                }
                .frame(width: 30, height: 30)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(isDone ? (isZh ? "取消本组完成" : "Uncheck set") : (isZh ? "标记本组完成" : "Complete set"))
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .background {
            if isDone && normalizedTag == nil {
                rowShape.fill(ProgressColor.up.opacity(dark ? 0.22 : 0.14))
            } else if isDone {
                // 热身 / 递减组：变淡，不参与比较
                rowShape.fill(Color.primary.opacity(dark ? 0.06 : 0.04))
            } else if isCurrent {
                rowShape.fill(Theme.accent.opacity(dark ? 0.08 : 0.04))
            }
        }
        .overlay {
            if isCurrent && !isDone {
                rowShape.strokeBorder(Theme.accent, lineWidth: 1.5)
            }
        }
        .clipShape(rowShape)
        .animation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.28, dampingFraction: 0.82), value: isDone)
        .animation(Motion.reduce ? .easeOut(duration: 0.16) : .spring(response: 0.28, dampingFraction: 0.82), value: isCurrent)
        .contextMenu {
            Button {
                onCycleTag?()
            } label: {
                Label(isZh ? "切换热身(W) / 递减(D)" : "Cycle Warm-up (W) / Drop (D)", systemImage: "tag")
            }
            Button("Delete Set", role: .destructive) {
                onDeleteSet()
            }
        }
    }

    private func plateSteppers(_ cfg: PlateCfg) -> some View {
        let p = set.p ?? Array(repeating: 0, count: cfg.pegs)
        return VStack(spacing: 3) {
            ForEach(0..<cfg.pegs, id: \.self) { k in
                HStack(spacing: 4) {
                    Text(cfg.labels[k]).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.secondary).frame(width: 28)
                    Button { onBumpPlate(k, -1) } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Color(.systemGray3))
                    Text("\(k < p.count ? p[k] : 0)").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.primary).frame(minWidth: 16)
                    Button { onBumpPlate(k, 1) } label: { Image(systemName: "plus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.primary)
                }
                .font(.system(size: 16))
            }
            if set.p != nil {
                Text("\(WU.displayText(cfg.total(p), inLb: exLb)) \(exUnit)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func tableCell(
        hint: String,
        text: String,
        isWeight: Bool,
        isDone: Bool,
        active: Bool,
        editingDone: Binding<Bool>,
        label: String,
        ink: String?,
        delta: (text: String, trend: Trend)?,
        dark: Bool,
        onChange: @escaping (String) -> Void,
        onTap: @escaping () -> Void
    ) -> some View {
        let cellShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let showPlainDone = isDone && !active && !editingDone.wrappedValue && ink == nil && !text.isEmpty

        if showPlainDone && inputMode != 2 {
            Button(action: onTap) {
                doneValueLabel(text: text, delta: delta)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if showPlainDone && inputMode == 2 {
            Button {
                editingDone.wrappedValue = true
                NumField.focus(label)
            } label: {
                doneValueLabel(text: text, delta: delta)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            ZStack {
                if inputMode == 2 {
                    NumField(
                        value: Binding(get: { text }, set: onChange),
                        decimal: isWeight,
                        label: label,
                        font: .monospacedDigitSystemFont(ofSize: 16, weight: .semibold),
                        color: .label,
                        allowPlus: !isWeight,
                        onFocus: { focused in
                            if !focused && editingDone.wrappedValue {
                                editingDone.wrappedValue = false
                            }
                        },
                        onDone: {
                            editingDone.wrappedValue = false
                            onDoneCell()
                        }
                    )
                    .overlay {
                        if text.isEmpty {
                            Text(hint)
                                .font(.system(size: 16, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.secondary.opacity(0.55))
                                .allowsHitTesting(false)
                        }
                    }
                } else {
                    Button(action: onTap) {
                        ZStack {
                            if let ink {
                                VStack(spacing: 0) {
                                    InkView(id: ink, height: 20).id("\(ink)-\(inkTick)")
                                    Text(text.isEmpty ? "?" : text)
                                        .font(.system(size: 12, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(text.isEmpty ? Tone.down : Color.secondary)
                                }
                            } else if text.isEmpty {
                                Text(hint)
                                    .font(.system(size: 16, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.secondary.opacity(0.55))
                            } else {
                                Text(text)
                                    .font(.system(size: 16, weight: .semibold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(Color.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 36)
            .background(
                cellShape.fill(Color.primary.opacity(dark ? 0.09 : 0.06))
            )
            .overlay(
                cellShape.strokeBorder(active ? Theme.accent : Color.clear, lineWidth: active ? 1.5 : 0)
            )
        }
    }

    private func doneValueLabel(text: String, delta: (text: String, trend: Trend)?) -> some View {
        VStack(spacing: 1) {
            Text(text)
                .font(.system(size: 17, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(set.normalizedTag == nil ? Color.primary : ProgressColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let delta {
                // 多了绿 +2.5，少了红 −5，一样灰 =
                Text(verbatim: delta.text)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ProgressColor.trend(delta.trend))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}
