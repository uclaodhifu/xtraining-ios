import SwiftUI
import PencilKit

// 记录一次训练：液态玻璃风格（顶部玻璃「取消」「完成」胶囊、大标题「今天」、玻璃输入小方格、纯文字涨跌、底部玻璃休息条）
struct EntryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var workout: Workout
    @State private var newName = ""
    @State private var confirmDelete = false
    @State private var original: Workout
    @State private var closed = false
    @State private var showMetaSheet = false
    @State private var plateFor: String? = nil
    @State private var infoFor: LibEx? = nil
    @State private var dragging: UUID? = nil
    @State private var writing: WriteCell? = nil
    @State private var addingByHand = false
    @State private var nameInk: PKDrawing? = nil
    @State private var inkTick = 0
    @AppStorage(InputMode.key) private var inputMode = 0
    @State private var restored: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var vClass
    @AppStorage("xt.entryLandscape") private var alwaysLand = false
    @State private var land = false
    @State private var prevLock: UIInterfaceOrientationMask = .portrait
    @State private var askName = false
    @State private var editingSetupID: UUID? = nil
    @FocusState private var setupFocus: UUID?
    @AppStorage(PetBus.enabledKey) private var petOn = true
    @State private var doneSets = 0
    @State private var prNames: Set<String> = []

    init(workout: Workout) {
        _workout = State(initialValue: workout)
        _original = State(initialValue: workout)
        _restored = State(initialValue: !workout.exercises.isEmpty && EntryDraft.load()?.id == workout.id)
    }

    private var isNew: Bool { !store.workouts.contains { $0.id == workout.id } }
    private var dateBinding: Binding<Date> {
        Binding(get: { Day.date(workout.date) }, set: { workout.date = Day.str($0) })
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Group {
                    if wide {
                        landBody
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                portraitTopBar
                                portraitHeader
                                if restored && isNew {
                                    draftBanner
                                }
                                exercisesList
                                addCard
                                GymLocationCard(gym: $workout.gym)
                                noteCard
                                if !isNew {
                                    Button("Delete Workout", role: .destructive) { confirmDelete = true }
                                        .font(.system(size: 15, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.top, 4)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                            .padding(.bottom, 40)
                            .frame(maxWidth: 720)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .dropDestination(for: CardDrag.self) { _, _ in dragging = nil; return true }
                    }
                }
                .overlay {
                    if petOn && !wide && !DemoMode.active {
                        FloatingPet(topInset: 64, bottomInset: 16)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if wide {
                        EmptyView()
                    } else if addingByHand {
                        HandPad(
                            value: $newName,
                            title: String(localized: "Handwrite Exercise"),
                            textMode: true,
                            nextLabel: String(localized: "Add Exercise"),
                            onInk: { nameInk = $0 },
                            onNext: { addByHand() },
                            onClose: { withAnimation(.snappy) { addingByHand = false } }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let c = writing {
                        HandPad(
                            value: cellBinding(c),
                            title: cellTitle(c),
                            plus: !c.weight,
                            onInk: { saveInk(c, $0) },
                            onNext: { nextCell(c) },
                            onClose: { withAnimation(.snappy) { writing = nil } }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        RestBar(exercise: workout.exercises.last?.name ?? "")
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    if PadFix.editing { return }
                    if writing != nil || addingByHand {
                        BugLog.add("键盘弹出，收起手写板")
                        withAnimation(.snappy) { writing = nil; addingByHand = false }
                    }
                }
                .onChange(of: writing) { _, c in
                    if let c { withAnimation(.snappy) { proxy.scrollTo(c.set, anchor: .center) } }
                }
            }
            .background(PageBackground())
            .toolbar(wide ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if wide {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isNew ? String(localized: "Cancel") : String(localized: "Close")) { dismiss() }
                    }
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { setLand(false) } label: {
                                Label("Portrait", systemImage: "rectangle.portrait.rotate")
                                    .font(.system(size: 14))
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { save() }
                            .bold()
                            .foregroundStyle(Theme.accent)
                            .disabled(workout.exercises.isEmpty && workout.parts.isEmpty)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { hideKeyboard() }
                        .foregroundStyle(Theme.accent)
                }
            }
            .onChange(of: workout) { _, w in
                guard isNew else { return }
                if w.exercises.isEmpty && w.note.isEmpty { EntryDraft.clear() } else { EntryDraft.save(w) }
            }
            .onChange(of: workout) { _, w in petReact(w) }
            .onChange(of: phase) { _, p in
                if p != .active, isNew, !closed, !workout.exercises.isEmpty || !workout.note.isEmpty { EntryDraft.save(workout) }
            }
            .onAppear {
                BugLog.add("页面 " + (isNew ? "开始训练" : "修改训练") + "，输入方式 \(inputMode)")
                prevLock = AppDelegate.lock
                doneSets = Self.filledSets(workout)
                prNames = currentPRs(workout)
                HeartLive.shared.inEntry = true
                HeartLive.shared.start()
                if alwaysLand && UIDevice.current.userInterfaceIdiom == .phone { setLand(true) }
                if isNew && workout.gym == nil && GymStore.shared.lastGym != nil { GymStore.shared.locate() }
            }
            .onReceive(GymStore.shared.$location) { _ in
                if isNew && workout.gym == nil, let g = GymStore.shared.suggestion() { workout.gym = g }
            }
            .onDisappear {
                BugLog.add("关掉 训练页")
                HeartLive.shared.inEntry = false
                HeartLive.shared.stopLater()
                if land { Orientation.set(prevLock) }
                autoSave()
                if isNew, !closed, !workout.exercises.isEmpty || !workout.note.isEmpty { EntryDraft.save(workout) }
            }
            .interactiveDismissDisabled(isNew && !workout.exercises.isEmpty)
            .sheet(isPresented: $showMetaSheet) {
                EntryMetaSheet(workout: $workout, dateBinding: dateBinding)
                    .presentationDetents([.medium])
            }
            .sheet(item: $infoFor) { ExerciseInfoSheet(ex: $0) }
            .sheet(item: Binding(get: { plateFor.map(StrID.init) }, set: { plateFor = $0?.id })) { m in
                PlateSettings(name: m.id).presentationDetents([.medium])
            }
            .alert("Add Exercise", isPresented: $askName) {
                TextField("e.g. Bench Press", text: $newName)
                Button("Add") { add(newName); newName = ""; focusFirstEmpty() }
                Button("Cancel", role: .cancel) { newName = "" }
            }
            .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { closed = true; store.delete(workout); dismiss() }
            }
        }
    }

    // MARK: - 顶部玻璃「取消」「完成」胶囊
    private var portraitTopBar: some View {
        HStack(spacing: 10) {
            GlassCapsuleButton(
                isNew ? String(localized: "Cancel") : String(localized: "Close"),
                tint: .primary,
                weight: .medium,
                height: 38,
                horizontalPadding: 18
            ) {
                dismiss()
            }

            Spacer()

            if UIDevice.current.userInterfaceIdiom == .phone && !DemoMode.active {
                GlassCircleButton(systemName: "rectangle.landscape.rotate", size: 38, iconSize: 14, tint: .secondary) {
                    setLand(true)
                }
                .accessibilityLabel("Landscape")
            }

            GlassCapsuleButton(
                String(localized: "Done"),
                tint: (workout.exercises.isEmpty && workout.parts.isEmpty) ? .secondary : Theme.accent,
                weight: .semibold,
                height: 38,
                horizontalPadding: 18
            ) {
                guard !(workout.exercises.isEmpty && workout.parts.isEmpty) else { return }
                save()
            }
        }
    }

    // MARK: - 顶部副标题 + 34 粗大标题「今天」
    private var portraitHeader: some View {
        Button {
            Haptic.tap()
            showMetaSheet = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(headerSubtitle)
                        .font(.system(size: 14))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                Text(workout.date == Day.today ? String(localized: "Today") : Day.label(workout.date))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private var headerSubtitle: String {
        let partsStr: String = {
            if !workout.title.trimmingCharacters(in: .whitespaces).isEmpty {
                return workout.title
            }
            if !workout.parts.isEmpty {
                return DataVocab.partsJoined(workout.parts, separator: " + ")
            }
            return String(localized: "Pick Muscles")
        }()
        let elapsedMin: Int = {
            let nowSec = DemoMode.active ? (workout.createdAt / 1000 + 38 * 60) : Date().timeIntervalSince1970
            if workout.createdAt > 0, workout.date == Day.today {
                let m = Int(((nowSec - workout.createdAt / 1000) / 60).rounded())
                if (1...300).contains(m) { return m }
            }
            return max(0, workout.setCount * 4)
        }()
        if elapsedMin > 0 {
            return AppLang.isChinese ? "\(partsStr) · 已练 \(elapsedMin) 分钟" : "\(partsStr) · \(elapsedMin) min"
        }
        return partsStr
    }

    private var draftBanner: some View {
        GlassCard(cornerRadius: 22, padding: 14) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("Resumed unsaved draft")
                    .font(.system(size: 15, weight: .medium))
                Spacer()
                Button("Clear Draft") {
                    EntryDraft.clear()
                    var w = Workout(); w.parts = workout.parts
                    withAnimation(.snappy) { workout = w; restored = false }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.accent)
            }
        }
    }

    // MARK: - 动作液态玻璃卡片列表（支持长按拖动排序）
    private var exercisesList: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: 16) {
            if workout.exercises.isEmpty {
                GlassCard(cornerRadius: 28, padding: 24, alignment: .center) {
                    VStack(spacing: 8) {
                        Image(systemName: "dumbbell")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Add exercises below or tap \"Copy Last Session\"")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            ForEach(Array(workout.exercises.enumerated()), id: \.element.id) { i, ex in
                let lifting = dragging == ex.id
                GlassCard(cornerRadius: 28, padding: 16) {
                    exerciseBlock(i, exBinding(ex.id))
                }
                .overlay(
                    shape.strokeBorder(lifting ? Theme.accent : .clear, lineWidth: 1.5)
                )
                .contentShape(.dragPreview, shape)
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
            }
        }
    }

    private func beginDrag(_ id: UUID) -> CardDrag {
        DispatchQueue.main.async {
            dragging = id; Haptic.tap(.medium)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if dragging == id { withAnimation { dragging = nil } } }
        }
        return CardDrag(id: id)
    }

    @ViewBuilder
    private func exerciseBlock(_ i: Int, _ x: Binding<Exercise>) -> some View {
        let _ = i
        let exVal = x.wrappedValue
        let name = exVal.name
        let prevWorkout = recent(name).last
        let prev = prevWorkout?.exercises.first { $0.name == name }

        VStack(alignment: .leading, spacing: 12) {
            // 卡片顶部：左 动作名 20 粗，右 上次日期 13 灰 + 更多操作菜单
            HStack(alignment: .firstTextBaseline, spacing: 8) {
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

                Spacer(minLength: 4)

                if let pw = prevWorkout {
                    Text(AppLang.isChinese ? "上次 \(Day.label(pw.date))" : "Last \(Day.label(pw.date))")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Menu {
                    if let lib = ExerciseLib.find(DataVocab.englishToChineseExercise[name.lowercased()] ?? name) {
                        Button { infoFor = lib } label: {
                            Label("Exercise Library", systemImage: "info.circle")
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
                        Button { plateFor = name } label: {
                            Label("Plates", systemImage: "circle.grid.2x1")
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
                        withAnimation(.snappy) { workout.exercises.removeAll { $0.id == exVal.id } }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
            }

            if editingSetupID == exVal.id || !(exVal.setup ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                setupRow(x, prev?.setup)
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
            } else {
                let lastSets = prev?.sets
                VStack(spacing: 10) {
                    ForEach(Array(exVal.sets.enumerated()), id: \.element.id) { si, s in
                        let ps: SetRow? = lastSets.flatMap { si < $0.count ? $0[si] : nil }
                        setLine(x, si, s, ps, prev, name)
                            .id(s.id)
                            .contextMenu {
                                Button("Delete Set", role: .destructive) {
                                    withAnimation { x.wrappedValue.sets.removeAll { $0.id == s.id } }
                                }
                            }
                    }
                }

                Button {
                    addSet(x)
                } label: {
                    Text("+ " + String(localized: "Add Set"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func setLine(_ x: Binding<Exercise>, _ si: Int, _ s: SetRow, _ ps: SetRow?, _ prev: Exercise?, _ name: String) -> some View {
        let d = setDelta(s, ps)
        let isPR = (Double(s.w) ?? 0) > 0 && !(s.r.trimmingCharacters(in: .whitespaces).isEmpty) && allBest(name).map { (Double(s.w) ?? 0) > $0 + 0.001 } == true

        let prevText: String = {
            guard let ps else { return "—" }
            let pw = WU.displayString(fromStoredKg: ps.w)
            if pw.isEmpty && ps.r.isEmpty { return "—" }
            return "\(pw.isEmpty ? "0" : pw) × \(ps.r.isEmpty ? "0" : ps.r)"
        }()

        return HStack(spacing: 8) {
            Text("\(si + 1)")
                .font(.system(size: 13, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .leading)

            Text(prevText)
                .font(.system(size: 14, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 68, alignment: .leading)

            HStack(spacing: 6) {
                if let cfg = store.plateCfg[name] {
                    plateSteppers(x, s, cfg)
                } else {
                    cellField(
                        prevHint(prev, si, \.w, "0"),
                        setBinding(x, s.id, \.w),
                        WriteCell(ex: x.wrappedValue.id, set: s.id, weight: true),
                        ink: InkStore.has(s.inkW)
                    )
                }
                Text("×")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.secondary)
                cellField(
                    prevHint(prev, si, \.r, "0"),
                    setBinding(x, s.id, \.r),
                    WriteCell(ex: x.wrappedValue.id, set: s.id, weight: false),
                    ink: InkStore.has(s.inkR)
                )
                .frame(maxWidth: store.plateCfg[name] != nil ? 64 : .infinity)
            }
            .frame(maxWidth: .infinity)

            Group {
                if isPR && ps != nil {
                    Text("PR")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(TrendColor.up)
                } else if let d {
                    DeltaTag(text: d.0, t: d.1, pr: false)
                } else {
                    Text("")
                }
            }
            .frame(width: 56, alignment: .trailing)
        }
    }

    private func cellField(_ hint: String, _ text: Binding<String>, _ cell: WriteCell, ink: String?) -> some View {
        let on = writing == cell
        return GlassInputBox(active: on, height: 44) {
            if inputMode == 2 {
                NumField(
                    value: text,
                    decimal: cell.weight,
                    label: cellTitle(cell),
                    font: .monospacedDigitSystemFont(ofSize: 24, weight: .semibold),
                    color: .label,
                    allowPlus: !cell.weight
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
                                Text(text.wrappedValue.isEmpty ? "?" : text.wrappedValue)
                                    .font(.system(size: 12, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(text.wrappedValue.isEmpty ? Tone.down : .secondary)
                            }
                        } else if text.wrappedValue.isEmpty {
                            Text(hint)
                                .font(.system(size: 24, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        } else {
                            Text(text.wrappedValue)
                                .font(.system(size: 24, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // 挂片步进器（字号 ≥12）
    private func plateSteppers(_ x: Binding<Exercise>, _ s: SetRow, _ cfg: PlateCfg) -> some View {
        let p = s.p ?? Array(repeating: 0, count: cfg.pegs)
        return VStack(spacing: 3) {
            ForEach(0..<cfg.pegs, id: \.self) { k in
                HStack(spacing: 4) {
                    Text(cfg.labels[k]).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.secondary).frame(width: 34)
                    Button { bump(x, s.id, k, -1, cfg) } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Color(.systemGray3))
                    Text("\(k < p.count ? p[k] : 0)").font(.system(size: 16, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.primary).frame(minWidth: 18)
                    Button { bump(x, s.id, k, 1, cfg) } label: { Image(systemName: "plus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.primary)
                }
                .font(.system(size: 17))
            }
            if s.p != nil {
                Text("\(WU.displayText(cfg.total(p))) \(WU.s)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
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

    private func exBinding(_ id: UUID) -> Binding<Exercise> {
        Binding(get: { workout.exercises.first { $0.id == id } ?? Exercise(name: "") },
                set: { v in if let k = workout.exercises.firstIndex(where: { $0.id == id }) { workout.exercises[k] = v } })
    }

    private func setBinding(_ x: Binding<Exercise>, _ id: UUID, _ k: WritableKeyPath<SetRow, String>) -> Binding<String> {
        Binding(get: {
            let raw = x.wrappedValue.sets.first { $0.id == id }?[keyPath: k] ?? ""
            return k == \.w ? WU.displayString(fromStoredKg: raw) : raw
        }, set: { v in
            let n = v.filter { (k == \.w ? "0123456789." : "0123456789.+").contains($0) }
            if let i = x.wrappedValue.sets.firstIndex(where: { $0.id == id }) {
                x.wrappedValue.sets[i][keyPath: k] = k == \.w ? WU.storedKgString(fromInput: n) : n
            }
        })
    }

    private func prevHint(_ prev: Exercise?, _ i: Int, _ k: KeyPath<SetRow, String>, _ fallback: String) -> String {
        guard let p = prev, !p.sets.isEmpty else { return fallback }
        let v = p.sets[min(i, p.sets.count - 1)][keyPath: k]
        if v.isEmpty { return fallback }
        return k == \.w ? WU.displayString(fromStoredKg: v) : v
    }

    private func recent(_ name: String) -> [Workout] {
        var seen = Set<String>(), out: [Workout] = []
        for w in store.sorted where w.id != workout.id && w.date <= workout.date && w.exercises.contains(where: { $0.name == name }) {
            if seen.insert(w.date).inserted { out.append(w) }
            if out.count == 2 { break }
        }
        return out.reversed()
    }

    private func saveInk(_ c: WriteCell, _ d: PKDrawing) {
        guard let i = workout.exercises.firstIndex(where: { $0.id == c.ex }),
              let k = workout.exercises[i].sets.firstIndex(where: { $0.id == c.set }) else { return }
        let old = c.weight ? workout.exercises[i].sets[k].inkW : workout.exercises[i].sets[k].inkR
        let id = old ?? UUID().uuidString
        InkStore.save(d, id: id)
        if c.weight { workout.exercises[i].sets[k].inkW = id } else { workout.exercises[i].sets[k].inkR = id }
        inkTick += 1
    }

    private func addByHand() {
        var n = newName.trimmingCharacters(in: .whitespaces)
        if n.isEmpty && nameInk != nil { n = String(localized: "Handwritten") }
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
            return c.weight ? WU.displayString(fromStoredKg: s.w) : s.r
        }, set: { v in
            guard let i = workout.exercises.firstIndex(where: { $0.id == c.ex }),
                  let k = workout.exercises[i].sets.firstIndex(where: { $0.id == c.set }) else { return }
            let cleaned = v.filter { (c.weight ? "0123456789." : "0123456789.+").contains($0) }
            if c.weight { workout.exercises[i].sets[k].w = WU.storedKgString(fromInput: cleaned) }
            else { workout.exercises[i].sets[k].r = cleaned }
            if cleaned.isEmpty && !PadFix.editing { if c.weight { workout.exercises[i].sets[k].inkW = nil } else { workout.exercises[i].sets[k].inkR = nil } }
        })
    }

    private func lastSetup(_ name: String) -> String? {
        for w in store.sorted where w.id != workout.id {
            if let su = w.exercises.first(where: { $0.name == name })?.setup, !su.isEmpty { return su }
        }
        return nil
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

    private func addSet(_ x: Binding<Exercise>) {
        let new = x.wrappedValue.sets.last.map { SetRow(w: $0.w, r: $0.r, p: $0.p) } ?? SetRow()
        withAnimation(.snappy) { x.wrappedValue.sets.append(new) }
        Haptic.tap()
        let c = WriteCell(ex: x.wrappedValue.id, set: new.id, weight: store.plateCfg[x.wrappedValue.name] == nil)
        BugLog.add("加一组，跳到 \(cellTitle(c))")
        if inputMode == 2 { NumField.focus(cellTitle(c)) }
        else { hideKeyboard(); withAnimation(.snappy) { addingByHand = false; writing = c } }
    }

    private func cellTitle(_ c: WriteCell) -> String {
        guard let x = workout.exercises.first(where: { $0.id == c.ex }) else { return "" }
        let n = (x.sets.firstIndex { $0.id == c.set } ?? 0) + 1
        let field = c.weight ? String(localized: "Weight (\(WU.s))") : String(localized: "Reps")
        return String(localized: "\(x.displayName) · Set \(n) · \(field)")
    }

    private func nextCell(_ c: WriteCell) {
        guard let xi = workout.exercises.firstIndex(where: { $0.id == c.ex }),
              let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == c.set }) else { writing = nil; return }
        let x = workout.exercises[xi]
        let plate = store.plateCfg[x.name] != nil
        var next: WriteCell? = nil
        if c.weight { next = WriteCell(ex: c.ex, set: c.set, weight: false) }
        else if si + 1 < x.sets.count { next = WriteCell(ex: c.ex, set: x.sets[si + 1].id, weight: !plate) }
        else {
            for y in workout.exercises[(xi + 1)...] where !y.isCardio {
                if let s = y.sets.first { next = WriteCell(ex: y.id, set: s.id, weight: store.plateCfg[y.name] == nil); break }
            }
        }
        withAnimation(.snappy) { writing = next }
    }

    private static func filledSets(_ w: Workout) -> Int {
        w.exercises.filter { !$0.isCardio }.reduce(0) { $0 + $1.sets.filter { !$0.r.isEmpty }.count }
    }

    private func currentPRs(_ w: Workout) -> Set<String> {
        var out = Set<String>()
        for x in w.exercises where !x.isCardio {
            let top = x.sets.filter { !$0.r.isEmpty }.map(\.weight).max() ?? 0
            if top > 0, let b = allBest(x.name), top > b { out.insert(x.name) }
        }
        return out
    }

    private func petReact(_ w: Workout) {
        let n = Self.filledSets(w)
        let prs = currentPRs(w)
        defer { doneSets = n; prNames = prNames.union(prs) }
        guard petOn else { return }
        if let name = prs.subtracting(prNames).first {
            let top = w.exercises.first { $0.name == name }?.sets.filter { !$0.r.isEmpty }.map(\.weight).max() ?? 0
            Haptic.success()
            PetBus.shared.touch()
            PetBus.shared.cheer(String(localized: "New PR: \(DataVocab.exercise(name)) \(WU.displayText(top))\(WU.s)"), seconds: 4)
        } else if n > doneSets {
            PetBus.shared.touch()
            PetBus.shared.cheer(n % 5 == 0 ? String(localized: "\(n) sets done — quality over quantity") : PetBus.setLines[n % PetBus.setLines.count])
        }
    }

    private func allBest(_ name: String) -> Double? {
        store.workouts.filter { $0.id != workout.id && $0.date <= workout.date }
            .compactMap { $0.exercises.first { $0.name == name } }.map(\.best).filter { $0 > 0 }.max()
    }

    // MARK: - 加动作 + 「照着上次练…」（玻璃按钮 + 强调色文字，无紫蓝背景）
    private var addCard: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                if inputMode == 1 {
                    GlassCapsuleButton(height: 42) {
                        hideKeyboard(); writing = nil
                        withAnimation(.snappy) { addingByHand = true }
                    } label: {
                        Label("Handwrite Exercise", systemImage: "pencil.and.scribble")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 10) {
                    TextField("Add exercise, e.g. Bench Press", text: $newName)
                        .font(.system(size: 16))
                        .onSubmit { add(newName); newName = "" }
                    Button {
                        add(newName); newName = ""
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(newName.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary.opacity(0.4) : Theme.accent)
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                let suggest = suggestions
                if !suggest.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggest, id: \.self) { n in
                                Button {
                                    add(n); newName = ""
                                } label: {
                                    Text(DataVocab.exercise(n))
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                                }
                                .buttonStyle(PressScale())
                            }
                        }
                    }
                }

                ForEach(workout.parts.filter { $0 != "有氧" }, id: \.self) { p in
                    if let last = store.lastSession(p, before: workout.date, skip: workout.id) {
                        let todo = last.exercises(of: p).filter { x in !workout.exercises.contains { $0.name == x.name } }
                        if !todo.isEmpty {
                            GlassDivider()
                            GlassCapsuleButton(height: 44, horizontalPadding: 14) {
                                for x in todo { add(x.name, sets: x.sets.count) }
                            } label: {
                                HStack(spacing: 8) {
                                    Text("Copy Last \(DataVocab.part(p))")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .lineLimit(1)
                                    Text("\(Day.shortDate(last.date)) · \(todo.count)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "arrow.uturn.backward")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        }
    }

    private var noteCard: some View {
        GlassCard(cornerRadius: 28, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Notes")
                        .font(.system(size: 17, weight: .semibold))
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
                    .lineLimit(2...6)
            }
        }
    }

    private func save() {
        commit()
        Haptic.success()
        dismiss()
    }

    private func autoSave() {
        guard !closed, !isNew, workout != original else { return }
        commit()
    }

    private func commit() {
        closed = true
        for i in workout.exercises.indices {
            workout.exercises[i].name = workout.exercises[i].name.trimmingCharacters(in: .whitespaces)
        }
        workout.exercises.removeAll { $0.name.isEmpty }
        for x in workout.exercises { if let p = Parts.of(x.name), !workout.parts.contains(p) { workout.parts.append(p) } }
        workout.parts = Parts.all.filter { workout.parts.contains($0) }
        if workout.exercises.isEmpty && workout.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if store.workouts.contains(where: { $0.id == workout.id }) { store.delete(workout) }
            EntryDraft.clear()
            return
        }
        store.upsert(workout)
        EntryDraft.clear()
        if workout.date == Day.today && !DemoMode.active {
            SupplementNotifier.notifyPostWorkoutIfNeeded(store: store)
        }
        let n = workout.setCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            PetBus.shared.cheer(n > 0 ? String(localized: "Workout logged · \(n) sets today") : String(localized: "Workout logged"), seconds: 4)
        }
        if let g = workout.gym {
            GymStore.shared.checkin(workoutID: workout.id, gym: g, parts: workout.parts, date: workout.date)
            GymStore.shared.shareToday(workout)
        }
    }

    private func add(_ name: String, sets: Int = 1) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let cardio = Parts.of(n) == "有氧"
        var x = Exercise(name: n, sets: (0..<(cardio ? 1 : max(1, sets))).map { _ in SetRow() })
        x.setup = lastSetup(n)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            workout.exercises.append(x)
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

// 点击记录页顶部副标题弹出的日期/部位面板
struct EntryMetaSheet: View {
    @Binding var workout: Workout
    var dateBinding: Binding<Date>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassCard(cornerRadius: 28, padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            DatePicker("Date", selection: dateBinding, in: ...max(Date(), Day.nowDate), displayedComponents: .date)
                                .font(.system(size: 16))
                            GlassDivider()
                            TextField("Split name (optional)", text: $workout.title)
                                .font(.system(size: 16))
                            GlassDivider()
                            PartChips(parts: Parts.all, selected: $workout.parts)
                        }
                    }
                }
                .padding(16)
            }
            .background(PageBackground(showGlow: false))
            .navigationTitle("Workout Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.foregroundStyle(Theme.accent)
                }
            }
        }
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

struct PlateSettings: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let name: String
    @State private var on = false
    @State private var cfg = PlateCfg()
    @State private var plateDisp = 20.0
    @State private var baseDisp = 0.0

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
                            ForEach(WU.plates, id: \.self) { Text("\(fmtNum($0)) \(WU.s)").tag($0) }
                        }
                        Stepper("Base Weight: \(fmtNum(baseDisp)) \(WU.s)", value: $baseDisp, in: 0...(WU.lb ? 450 : 200), step: 2.5)
                    }
                }
            }
            .navigationTitle(DataVocab.exercise(name)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        var saved = cfg
                        saved.kg = (WU.toKg(plateDisp) * 100).rounded() / 100
                        saved.base = (WU.toKg(baseDisp) * 100).rounded() / 100
                        store.plateCfg[name] = on ? saved : nil
                        dismiss()
                    }.bold()
                }
            }
            .onAppear {
                if let c = store.plateCfg[name] {
                    cfg = c
                    on = true
                    let d = WU.display(c.kg)
                    plateDisp = WU.plates.min(by: { abs($0 - d) < abs($1 - d) }) ?? WU.plates[0]
                    baseDisp = WU.display(c.base)
                } else {
                    plateDisp = WU.lb ? 45 : 20
                    baseDisp = 0
                }
            }
        }
    }
}

struct StrID: Identifiable { let id: String }

// UIKit 数字输入格（兼容 iOS 27 中文键盘防吞字）
struct NumField: UIViewRepresentable {
    @Binding var value: String
    var decimal: Bool
    var label = "Number"
    var placeholder = ""
    var font: UIFont? = nil
    var color: UIColor? = nil
    var align: NSTextAlignment = .center
    var allowPlus = false
    var onFocus: ((Bool) -> Void)? = nil

    @MainActor static var editingLabel: String? = nil
    @MainActor static var all: [String: WeakField] = [:]
    final class WeakField { weak var f: UITextField?; init(_ f: UITextField) { self.f = f } }
    @MainActor static func focus(_ label: String, tries: Int = 6) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if let f = all[label]?.f, f.window != nil {
                f.becomeFirstResponder()
                f.selectAll(nil)
            } else if tries > 0 { focus(label, tries: tries - 1) }
        }
    }
    @MainActor static var lost: (label: String, text: String, at: Date)? = nil

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        if let l = NumField.lost, l.label == label, Date().timeIntervalSince(l.at) < 1 {
            NumField.lost = nil
            DispatchQueue.main.async {
                f.text = l.text
                f.becomeFirstResponder()
            }
        }
        f.inlinePredictionType = .no
        f.textContentType = nil
        f.keyboardType = decimal ? .decimalPad : .asciiCapableNumberPad
        f.textAlignment = align
        f.font = font ?? .monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
        f.textColor = color ?? .label
        f.tintColor = UIColor(Theme.accent)
        f.placeholder = placeholder.isEmpty ? nil : placeholder
        f.adjustsFontSizeToFitWidth = true
        f.minimumFontSize = 14
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.smartInsertDeleteType = .no
        f.text = value
        f.delegate = context.coordinator
        f.addTarget(context.coordinator, action: #selector(Coord.changed(_:)), for: .editingChanged)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        var items = [UIBarButtonItem(systemItem: .flexibleSpace)]
        if allowPlus {
            let plus = UIBarButtonItem(title: String(localized: "+ Rest-Pause"), style: .plain, target: context.coordinator, action: #selector(Coord.addPlus))
            plus.tintColor = UIColor(Theme.accent)
            items.append(plus)
        }
        items.append(UIBarButtonItem(title: String(localized: "Done"), style: .done, target: f, action: #selector(UIResponder.resignFirstResponder)))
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
                f.text = value
            } else if !f.isFirstResponder {
                f.text = value
            }
        }
    }

    static func dismantleUIView(_ f: UITextField, coordinator: Coord) {
        if f.isFirstResponder {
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

        @objc func addPlus() {
            guard let f = field else { return }
            let t = f.text ?? ""
            guard !t.isEmpty, !t.hasSuffix("+") else { return }
            f.text = t + "+"
            changed(f)
        }

        func textFieldShouldBeginEditing(_ f: UITextField) -> Bool {
            parent.onFocus?(true)
            return true
        }

        func textFieldDidBeginEditing(_ f: UITextField) {
            NumField.editingLabel = parent.label
        }

        private func ascii(_ s: String) -> String {
            String(s.map { c -> Character in
                if let v = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1, (0xFF10...0xFF19).contains(v) {
                    return Character(UnicodeScalar(v - 0xFF10 + 0x30)!)
                }
                switch c { case "。", "．": return "."; case "＋": return "+"; default: return c }
            })
        }

        func textField(_ f: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if string.isEmpty { return true }
            let clean = ascii(string).filter { allowed.contains($0) }
            if clean.isEmpty {
                skipped = true
                return false
            }
            if skipped {
                skipped = false
                f.text = (f.text ?? "") + clean
                changed(f)
                return false
            }
            if clean != string {
                let t = (f.text ?? "") as NSString
                guard range.location + range.length <= t.length else { return false }
                f.text = t.replacingCharacters(in: range, with: clean)
                changed(f)
                return false
            }
            return true
        }

        @objc func changed(_ f: UITextField) {
            if f.markedTextRange != nil { return }
            let t = ascii(f.text ?? "")
            let n = t.filter { allowed.contains($0) }
            if n != (f.text ?? "") { f.text = n }
            if parent.value != n { parent.value = n }
        }

        func textFieldDidEndEditing(_ f: UITextField) {
            if dismantled { return }
            if f.window == nil {
                NumField.lost = (parent.label, f.text ?? "", Date())
            }
            let n = (f.text ?? "").filter { allowed.contains($0) }
            if parent.value != n { parent.value = n }
            NumField.editingLabel = nil
            parent.onFocus?(false)
        }
    }
}

// MARK: - 横屏记录模式
extension EntryView {
    private var wide: Bool { land && vClass == .compact }

    private func setLand(_ on: Bool) {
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
                        Text("Tap \"+ Add Exercise\" below to start")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                    ForEach(Array(workout.exercises.enumerated()), id: \.element.id) { i, ex in
                        landRow(i, exBinding(ex.id))
                    }
                    landAdd.padding(.vertical, 10)
                }
                .padding(.horizontal, 12).padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground(showGlow: false))

            if inputMode != 2 {
                Group {
                    if let c = writing {
                        HandPad(
                            value: cellBinding(c),
                            title: cellTitle(c),
                            plus: !c.weight,
                            padHeight: 150,
                            onInk: { saveInk(c, $0) },
                            onNext: { nextCell(c) },
                            onClose: { withAnimation(.snappy) { writing = nil } }
                        )
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "hand.draw").font(.title).foregroundStyle(.secondary)
                            Text("Tap a cell on the left to handwrite here")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: 300)
                .background(Color(.secondarySystemBackground))
            }
        }
    }

    private var landHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Day.shortDate(workout.date)).font(.system(size: 20, weight: .semibold)).monospacedDigit()
            Text(workout.parts.isEmpty ? String(localized: "Today's Plan") : DataVocab.partsJoined(workout.parts))
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer()
            Text("\(workout.setCount) sets logged").font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { GlassDivider() }
    }

    @ViewBuilder
    private func landRow(_ i: Int, _ x: Binding<Exercise>) -> some View {
        let name = x.wrappedValue.name
        let prev = store.sorted.first { $0.id != workout.id && $0.date <= workout.date && $0.exercises.contains { $0.name == name } }?
            .exercises.first { $0.name == name }
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Text("\(i + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    if let ink = InkStore.has(x.wrappedValue.inkName) {
                        InkView(id: ink, height: 22)
                    } else {
                        Text(x.wrappedValue.displayName)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                    if x.wrappedValue.isRP {
                        Text("(Rest-Pause)").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 118, alignment: .leading)

            if x.wrappedValue.isCardio {
                GlassInputBox(height: 40) {
                    NumField(
                        value: Binding(
                            get: { x.wrappedValue.sets.first?.min ?? "" },
                            set: { v in
                                if x.wrappedValue.sets.isEmpty { x.wrappedValue.sets = [SetRow()] }
                                x.wrappedValue.sets[0].min = v.filter { "0123456789.".contains($0) }
                            }
                        ),
                        decimal: true,
                        label: String(localized: "\(x.wrappedValue.displayName) Duration"),
                        placeholder: "0"
                    )
                }
                .frame(width: 76)
                Text("min").font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(x.wrappedValue.sets.enumerated()), id: \.element.id) { si, s in
                            landCell(x, si, s, prev, name)
                        }
                        GlassCircleButton(systemName: "plus", size: 38, iconSize: 14, tint: Theme.accent) {
                            addSet(x)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { GlassDivider() }
    }

    private func landCell(_ x: Binding<Exercise>, _ si: Int, _ s: SetRow, _ prev: Exercise?, _ name: String) -> some View {
        let ps: SetRow? = prev.flatMap { si < $0.sets.count ? $0.sets[si] : nil }
        let exID = x.wrappedValue.id
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                if store.plateCfg[name] != nil {
                    GlassInputBox(height: 40) {
                        Text(s.w.isEmpty ? String(localized: "Plates") : WU.displayString(fromStoredKg: s.w))
                            .font(.system(size: 18, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .onTapGesture { plateFor = name }
                } else {
                    cellField(prevHint(prev, si, \.w, "0"), setBinding(x, s.id, \.w), WriteCell(ex: exID, set: s.id, weight: true), ink: InkStore.has(s.inkW))
                }
                Text("×").font(.system(size: 13)).foregroundStyle(.secondary)
                cellField(prevHint(prev, si, \.r, "0"), setBinding(x, s.id, \.r), WriteCell(ex: exID, set: s.id, weight: false), ink: InkStore.has(s.inkR))
            }
            Text(ps.map { String(localized: "Last \($0.w.isEmpty ? "—" : WU.displayString(fromStoredKg: $0.w))×\($0.r.isEmpty ? "—" : $0.r)") } ?? String(localized: "Set \(si + 1)"))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 136)
        .id(s.id)
        .contextMenu {
            Button("Delete Set", role: .destructive) { withAnimation { x.wrappedValue.sets.removeAll { $0.id == s.id } } }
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
            Label("Add Exercise", systemImage: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .glassSurface(in: Capsule())
        }
    }

    private func focusFirstEmpty() {
        guard wide, inputMode != 2, let x = workout.exercises.last, !x.isCardio, let s = x.sets.first else { return }
        withAnimation(.snappy) { writing = WriteCell(ex: x.id, set: s.id, weight: store.plateCfg[x.name] == nil) }
    }
}
