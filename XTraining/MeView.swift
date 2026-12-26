import MusicKit
import SwiftUI
import UniformTypeIdentifiers

// 我：外观、标题、导入导出
struct MeView: View {
    @EnvironmentObject var store: Store
    @AppStorage("theme") private var theme = "system"
    @AppStorage(InputMode.key) private var inputMode = 0
    @AppStorage("xt.entryLandscape") private var alwaysLand = false
    @AppStorage(AutoRest.enabledKey) private var autoRestOn = true
    @AppStorage(RestPrefs.modeKey) private var restMode = 0
    @AppStorage(RestAlert.vibrateKey) private var restVibrate = true
    @AppStorage(RestAlert.voiceKey) private var restVoice = 1
    @AppStorage(HomeWeatherStore.enabledKey) private var showHomeWeather = true
    @AppStorage(WorkoutMusicRecorder.enabledKey) private var recordWorkoutMusic = true
    @AppStorage("brandTitle") private var brandTitle = ""
    @AppStorage("skin") private var skin = "ins"
    @State private var notesImport = false
    /// Apple Music 权限只在出现 / 回到前台时查一次，不在 body 里同步查（以前每次切到「我」都要查两次）
    @State private var musicDenied = false
    @Environment(\.scenePhase) private var meScenePhase
    @State private var importing = false
    @State private var message: String? = nil
    @State private var syncing = false
    @State private var clearing = false
    @State private var nickDraft = ""
    @State private var pendingNick: String? = nil
    @State private var askNickConsent = false
    @FocusState private var nickFocused: Bool

    private func refreshMusicAuth() {
        // 首次查询要和系统音乐服务通信，可能卡主线程，放到后台查
        Task {
            let denied = await Task.detached(priority: .utility) { () -> Bool in
                let st = MusicAuthorization.currentStatus
                return st == .denied || st == .restricted
            }.value
            if denied != musicDenied { musicDenied = denied }
        }
    }

    var body: some View {
        NavigationStack {
            // 不用 Form/List：「我」页卡片多、高度会变（运动日历、数字动画、心率），系统列表的自动算高会排版死循环闪退（第 49–54 版），
            // 改成普通滚动页，样式还是分组卡片
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    MeGroup {
                        HStack(spacing: 14) {
                            AvatarPicker()
                            VStack(alignment: .leading, spacing: 4) {
                                TextField("Your Nickname", text: $nickDraft)
                                    .font(.title3.bold())
                                    .focused($nickFocused)
                                    .submitLabel(.done)
                                    .onSubmit { commitNickname() }
                                    .onChange(of: nickFocused) { _, f in if !f { commitNickname() } }
                                    .onAppear { nickDraft = store.nickname }
                                    .onChange(of: store.nickname) { _, v in if nickDraft != v { nickDraft = v } }
                                Text("\(store.workouts.count) workouts · \(store.streak)-day streak").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .meRow(vertical: 12)
                        if store.avatar != nil {
                            MeDivider()
                            Button("Remove Avatar", role: .destructive) { withAnimation { store.avatar = nil } }
                                .frame(maxWidth: .infinity, alignment: .leading).meRow()
                        }
                        MeDivider()
                        MeLifterRow()
                    }
                    MeGroup {
                        if FeatureFlags.healthLab {
                            MeNav { SupplementsCabinetView() } label: {
                                MeLinkLabel(system: "pill", colors: [], title: String(localized: "Supplements Cabinet"), sub: String(localized: "Daily schedule, bottle scan & reminders"))
                            }
                            MeDivider(inset: 52)
                            MeNav { HealthLabRootView() } label: {
                                MeLinkLabel(system: "waveform.path.ecg.rectangle", colors: [], title: String(localized: "Health Checkup"), sub: String(localized: "Lab interpretation, trends & blood age"))
                            }
                            MeDivider(inset: 52)
                        }
                        MeNav { HeartPage() } label: { HeartRow() }
                        if FeatureFlags.coachChat {
                            MeDivider(inset: 52)
                            MeCoachRow()
                        }
                        MeDivider(inset: 52)
                        MeNav { AnchorView() } label: {
                            MeLinkLabel(system: "scope", colors: [], title: String(localized: "Phase Comparison"), sub: String(localized: "Track strength shifts across bulk & cut anchors"))
                        }
                        MeDivider(inset: 52)
                        MeNav { CreatorsView() } label: {
                            MeLinkLabel(system: "person.2", colors: [], title: String(localized: "Creators"), sub: String(localized: "Your followed fitness creators"))
                        }
                    }
                    MeGroup {
                        ActivityCard()
                    }
                    .id("activityCalendarSection")
                    if FeatureFlags.progressRedesign, !store.workouts.isEmpty {
                        MeRecentIntensityGroup()
                    }
                    CloudSection()
                    MeGroup(
                        header: String(localized: "Unit"),
                        footer: AppLang.isChinese
                            ? "上面是默认单位。关掉开关时所有动作都用默认单位，不显示单独选择。身体体重始终用 kg。"
                            : "Default unit above. When off, all exercises use the default unit without per-exercise pickers. Body weight always uses kg."
                    ) {
                        Picker(AppLang.isChinese ? "默认单位" : "Default Unit", selection: Binding(
                            get: { WU.unit },
                            set: { v in
                                guard v != WU.unit else { return }
                                store.setUnit(toLb: v == "lb")
                                Haptic.success()
                            }
                        )) {
                            Text(verbatim: AppLang.isChinese ? "公斤 kg" : "kg").tag("kg")
                            Text(verbatim: AppLang.isChinese ? "磅 lb" : "lb").tag("lb")
                        }
                        .pickerStyle(.segmented).meRow()

                        MeDivider()

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppLang.isChinese ? "每个动作单独选单位" : "Per-Exercise Unit")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.primary)
                                Text(AppLang.isChinese ? "打开后，记录页每个动作可以选 kg 或 lb" : "When on, pick kg or lb for each exercise while logging")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Toggle("", isOn: Binding(
                                get: { WU.perExerciseEnabled },
                                set: { on in
                                    withAnimation(.snappy) {
                                        store.setPerExerciseUnitEnabled(on)
                                    }
                                    Haptic.tap()
                                }
                            ))
                            .labelsHidden()
                            .accessibilityIdentifier("perExerciseUnitToggle")
                        }
                        .meRow(vertical: 10)

                        if WU.perExerciseEnabled {
                            let customCount = WU.customizedExercises.count
                            MeDivider()
                            MeNav { ExerciseUnitsView() } label: {
                                HStack {
                                    Text(AppLang.isChinese ? "单独设了单位的动作" : "Customized Exercises")
                                        .font(.system(size: 16))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(AppLang.isChinese ? "\(customCount) 个" : "\(customCount)")
                                        .font(.system(size: 15))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("customizedExercisesRow")
                        }
                    }
                    .id("unitSection")
                    MeGroup(header: String(localized: "Input Method"), footer: inputMode == 0
                            ? String(localized: "Write weights and reps by hand — your strokes stay in the cell; use the keyboard for exercise names and notes.\nLandscape: one exercise per row, handwriting pad on the right. Switch anytime in the top-right of Log.")
                            : inputMode == 1
                            ? String(localized: "Handwrite weights, reps, and exercise names — your strokes stay like a digital training notebook. Numbers are still recognized for charts and trends.\nLandscape: one exercise per row, handwriting pad on the right. Switch anytime in the top-right of Log.")
                            : String(localized: "Type everything with the system keyboard.\nLandscape: one exercise per row, handwriting pad on the right. Switch anytime in the top-right of Log.")) {
                        Picker("Workout Input Method", selection: $inputMode) {
                            Text("Numbers").tag(0)
                            Text("All Ink").tag(1)
                            Text("Keyboard").tag(2)
                        }
                        .pickerStyle(.segmented).meRow()
                        MeDivider()
                        Toggle("Always Landscape When Logging", isOn: $alwaysLand).meRow()
                    }
                    MeGroup(
                        header: String(localized: "Rest Timer"),
                        footer: String(localized: "Starts only the first time a set is completed. Editing a logged set won't restart it. You can still start or adjust ±15s manually in the rest bar.")
                    ) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto-Start Rest After Set")
                                    .font(.system(size: 17))
                                Text("Starts countdown when you tap Done after entering reps")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Toggle("", isOn: $autoRestOn)
                                .labelsHidden()
                                .accessibilityIdentifier("autoRestToggle")
                        }
                        .meRow()
                        MeDivider()
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Default Duration")
                                .font(.system(size: 17))
                            Text("Auto: 3 min for squat, bench and deadlift, 2 min for other compound lifts, 90 s for isolation. Change it once while training and that exercise keeps your time.")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Picker("Default Rest Duration", selection: $restMode) {
                                Text(AppLang.isChinese ? "自动" : "Auto").tag(0)
                                Text(AppLang.isChinese ? "1分30" : "1:30").tag(90)
                                Text(AppLang.isChinese ? "2分" : "2m").tag(120)
                                Text(AppLang.isChinese ? "3分" : "3m").tag(180)
                                Text(AppLang.isChinese ? "5分" : "5m").tag(300)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("restDurationPicker")
                        }
                        .meRow()
                        MeDivider()
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Vibrate When Rest Ends")
                                    .font(.system(size: 17))
                                Text("Light taps in the last 3 seconds, three strong buzzes at zero")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Toggle("", isOn: $restVibrate)
                                .labelsHidden()
                                .accessibilityIdentifier("restVibrateToggle")
                        }
                        .meRow()
                        MeDivider()
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sound & Voice Cue")
                                    .font(.system(size: 17))
                                Text("A chime, then your next set is read out. Music ducks briefly. Works with the app in the background.")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            Picker("Sound & Voice Cue", selection: $restVoice) {
                                Text("Cue Off").tag(0)
                                Text("Headphones Only").tag(1)
                                Text("Always").tag(2)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("restVoicePicker")
                        }
                        .meRow()
                    }
                    .id("restTimerSection")
                    MeGroup(header: String(localized: "Report a Problem"), footer: String(localized: "Tap Start, reproduce the issue as usual, then tap Stop at the top to upload. Records taps, screen transitions, typed numbers, handwriting recognition, and cell edits. No screen video, photos, or personal info.")) {
                        BugRecordRow().buttonStyle(.plain).meRow()
                    }
                    MeGroup(header: String(localized: "Theme Color")) {
                        HStack(spacing: 10) {
                            ForEach(Skin.allCases) { s in
                                Button { withAnimation(.snappy) { skin = s.rawValue }; Haptic.tap() } label: {
                                    VStack(spacing: 6) {
                                        Circle().fill(s.accent).frame(width: 36, height: 36)
                                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
                                        Text(s.name).font(.system(size: 12, weight: .semibold))
                                    }
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(.tertiarySystemFill)))
                                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(skin == s.rawValue ? s.accent : .clear, lineWidth: 2))
                                    .scaleEffect(skin == s.rawValue ? 1.04 : 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .meRow(vertical: 12)
                    }
                    MeGroup(header: String(localized: "Appearance")) {
                        Picker("Light / Dark", selection: $theme) {
                            Text("System").tag("system")
                            Text("Light").tag("light")
                            Text("Dark").tag("dark")
                        }
                        .pickerStyle(.segmented).meRow()
                        if FeatureFlags.homeTopWeatherMood {
                            MeDivider()
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppLang.isChinese ? "首页显示天气" : "Show Weather on Home")
                                        .font(.system(size: 17))
                                    Text(AppLang.isChinese ? "仅使用大致位置查看户外训练天气" : "Uses approximate location for outdoor workout weather")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Toggle("", isOn: Binding(
                                    get: { showHomeWeather },
                                    set: { next in
                                        showHomeWeather = next
                                        HomeWeatherStore.shared.setEnabled(next)
                                    }
                                ))
                                .labelsHidden()
                                .accessibilityIdentifier("showHomeWeatherToggle")
                            }
                            .meRow()
                        }
                        if FeatureFlags.workoutMusic {
                            MeDivider()
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppLang.isChinese ? "训练时记录 Apple Music" : "Record Apple Music in Workouts")
                                        .font(.system(size: 17))
                                    Text(AppLang.isChinese
                                         ? "只能记录 Apple Music（音乐 App）播放的歌曲，QQ 音乐 / 网易云等第三方 App 系统不开放"
                                         : "Only records songs played in Apple Music. Third-party apps like Spotify / QQ Music are restricted by iOS.")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if musicDenied {
                                    Button(AppLang.isChinese ? "去设置" : "Settings") {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                } else {
                                    Toggle("", isOn: $recordWorkoutMusic)
                                        .labelsHidden()
                                        .accessibilityIdentifier("recordWorkoutMusicToggle")
                                }
                            }
                            .meRow()
                            .task { refreshMusicAuth() }
                            .onChange(of: meScenePhase) { _, p in
                                if p == .active { refreshMusicAuth() }
                            }
                            MeDivider()
                            MeNav {
                                MusicPlaylistsView()
                            } label: {
                                Label(String(localized: "Training Music"), systemImage: "music.note.list")
                                    .font(.system(size: 17))
                            }
                            .accessibilityIdentifier("trainingMusicRow")
                        }
                    }
                    MeGroup(header: String(localized: "Data"), footer: FeatureFlags.webSync
                            ? String(localized: "Recommended: Restore with Sync Code from the web app under Me → Sync Code. Exported .json backups include body weight and handwriting strokes. Duplicate imports are skipped.")
                            : String(localized: "Exported .json backups include body weight and handwriting strokes, which restore cleanly on import. Duplicate workouts are skipped.")) {
                        MeButton(String(localized: "Import from Notes (Auto-Fix)"), "note.text.badge.plus") { notesImport = true }
                        MeDivider()
                        MeButton(String(localized: "Import Backup from File"), "doc.badge.plus") { importing = true }
                        if FeatureFlags.webSync {
                            MeDivider()
                            MeButton(String(localized: "Restore with Sync Code (with Avatar)"), "arrow.triangle.2.circlepath") { syncing = true }
                        }
                        MeDivider()
                        MeButton(String(localized: "Paste Backup"), "doc.on.clipboard") { pasteImport() }
                        MeDivider()
                        ShareLink(item: BackupFile { store.exportBackup() }, preview: SharePreview("XTraining-backup.json")) {
                            Label("Export Backup", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .meRow()
                    }
                    PrivacyDataSection()
                        .id("privacySection")
                    MeGroup(footer: String(localized: "Export a backup before clearing so you can restore your data later.")) {
                        Button(role: .destructive) { clearing = true } label: {
                            Label("Clear Workout Records", systemImage: "trash").foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .meRow()
                    }
                    MeGroup {
                        NavigationLink {
                            DataSourcesView()
                        } label: {
                            HStack {
                                Label(AppLang.isChinese ? "数据来源" : "Data Sources", systemImage: "doc.text")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .meRow()
                        MeDivider()
                        LabeledContent("Version", value: "1.0").meRow()
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 30)
            }
            .background(PageBackground())
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                if DemoMode.screen == "privacy" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        proxy.scrollTo("privacySection", anchor: .center)
                    }
                } else if DemoMode.screen == "me-unit" || DemoMode.screen == "ex-unit-me" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        proxy.scrollTo("unitSection", anchor: .center)
                    }
                } else if DemoMode.screen == "me-calendar" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        proxy.scrollTo("activityCalendarSection", anchor: .top)
                    }
                } else if DemoMode.screen == "me-rest" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        proxy.scrollTo("restTimerSection", anchor: .center)
                    }
                }
            }
            }
            .sheet(isPresented: $notesImport) { NotesImportView() }
            .sheet(isPresented: $clearing) { ClearDataView().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $askNickConsent) {
                CommunityGuidelinesSheet(onAgree: {
                    if let n = pendingNick { store.nickname = n; nickDraft = n }
                    pendingNick = nil
                }, onCancel: {
                    nickDraft = store.nickname
                    pendingNick = nil
                })
            }
            .navigationTitle("Me")
            .trackPerfPage("我")
            .sheet(isPresented: $syncing) { SyncRestoreView() }
            .sheet(isPresented: $importing) {
                DocPicker { url in
                    importing = false
                    guard let url else { return }
                    do { run(try Data(contentsOf: url)) }
                    catch { message = String(localized: "Unable to open file: \(error.localizedDescription)") }
                }
                .ignoresSafeArea()
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            }
        }
    }
}

extension MeView {
    func run(_ data: Data) {
        do {
            let (n, w) = try store.importBackup(data)
            message = String(localized: "Imported \(n) new workouts and \(w) body weight entries")
            Haptic.success()
        } catch {
            message = String(localized: "Import failed: \(error.localizedDescription)")
        }
    }
    func pasteImport() {
        guard let s = UIPasteboard.general.string, !s.isEmpty else {
            message = String(localized: "Clipboard is empty. Copy your backup .json content first, then tap here.")
            return
        }
        // 复制的是同步码：走同步码找回（仅开启网页版同步时触发）
        if FeatureFlags.webSync, s.count < 60, s.filter({ $0.isLetter || $0.isNumber }).count >= 16, !s.contains("{") { syncing = true; return }
        run(Data(s.utf8))
    }
    func commitNickname() {
        let trimmed = nickDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == store.nickname { return }
        if trimmed.isEmpty {
            store.nickname = ""
            nickDraft = ""
            return
        }
        guard NickFilter.isValidNickname(trimmed) else {
            nickDraft = store.nickname
            message = String(localized: "Please choose a different nickname.")
            return
        }
        if !UGCConsent.agreed {
            pendingNick = trimmed
            askNickConsent = true
            return
        }
        store.nickname = trimmed
        nickDraft = trimmed
    }
}

struct BackupFile: Transferable {
    let make: @MainActor () -> Data     // 点分享时才打包（里面有手写笔迹，别每次刷新页面都打一遍）
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { await $0.make() }
            .suggestedFileName("XTraining-backup.json")
    }
}

// 系统的“选文件”窗口（复制一份到 App 里再读，iCloud 里的文件也能选）
struct DocPicker: UIViewControllerRepresentable {
    let done: (URL?) -> Void
    func makeCoordinator() -> Coord { Coord(done: done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .text, .data, .item], asCopy: true)
        p.allowsMultipleSelection = false
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
    final class Coord: NSObject, UIDocumentPickerDelegate {
        let done: (URL?) -> Void
        init(done: @escaping (URL?) -> Void) { self.done = done }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls.first) }
        func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { done(nil) }
    }
}


// 一键清除：选清哪些 → 可先导出备份 → 再确认一次；清完马上可以撤销
struct ClearDataView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var workouts = true
    @State private var weights = false
    @State private var days = false
    @State private var confirm = false
    @State private var undo: Snap? = nil
    struct Snap { var w: [Workout]; var kg: [WeightRow]; var rest: [String]; var done: [String] }

    var body: some View {
        NavigationStack {
            Form {
                if let undo {
                    Section {
                        Label("Cleared", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button {
                            withAnimation {
                                CloudSync.shared.forgive(undo.w.map(\.id))
                                store.workouts = undo.w; store.weights = undo.kg
                                store.restDays = undo.rest; store.doneDays = undo.done
                            }
                            self.undo = nil
                            Haptic.success()
                        } label: { Label("Undo & Restore Records", systemImage: "arrow.uturn.backward") }
                    } footer: { Text("You won't be able to undo after closing this sheet.") }
                } else {
                    Section {
                        Toggle("Workouts (\(store.workouts.count))", isOn: $workouts)
                        Toggle("Body Weight (\(store.weights.count))", isOn: $weights)
                        Toggle("Check-Ins & Rest Days", isOn: $days)
                    } header: { Text("Select Data to Clear") }
                    Section {
                        ShareLink(item: BackupFile { store.exportBackup() }, preview: SharePreview("XTraining-backup.json")) {
                            Label("Export Backup First (Recommended)", systemImage: "square.and.arrow.up")
                        }
                    } footer: { Text("You can re-import your backup anytime under Me → Import Backup from File.") }
                    Section {
                        Button(role: .destructive) { confirm = true } label: {
                            Text("Clear").bold().frame(maxWidth: .infinity)
                        }
                        .disabled(!workouts && !weights && !days)
                    }
                }
            }
            .navigationTitle("Clear Workout Records").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(undo == nil ? String(localized: "Cancel") : String(localized: "Done")) { dismiss() } } }
            .alert("Clear Selected Data?", isPresented: $confirm) {
                Button("Clear", role: .destructive) { clear() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Selected records will be removed from this device.") }
        }
    }

    private func clear() {
        undo = Snap(w: store.workouts, kg: store.weights, rest: store.restDays, done: store.doneDays)
        withAnimation {
            if workouts { CloudSync.shared.noteDelete(store.workouts.map(\.id)); store.workouts = [] }
            if weights { store.weights = [] }
            if days { store.restDays = []; store.doneDays = [] }
        }
        Haptic.success()
    }
}


// MARK: - 「我」页的分组卡片（代替 Form，样式跟系统分组列表一样）

// 历史训练强度条复用卡片（「我」页）
private struct MeRecentIntensityGroup: View {
    @EnvironmentObject var store: Store
    @State private var editing: Workout? = nil

    var body: some View {
        let recent = Array(store.sorted.prefix(3))
        let allStrength = store.workouts.filter { $0.setCount > 0 && $0.volume > 0 }
        let avgVol = allStrength.isEmpty ? 3000 : allStrength.reduce(0.0) { $0 + $1.volume } / Double(allStrength.count)
        let avgSets = allStrength.isEmpty ? 12 : Double(allStrength.reduce(0) { $0 + $1.setCount }) / Double(allStrength.count)

        MeGroup(header: AppLang.isChinese ? "最近训练" : "Recent Workouts") {
            ForEach(Array(recent.enumerated()), id: \.element.id) { idx, w in
                if idx > 0 { MeDivider() }
                let intensity = WorkoutIntensityTier.score(for: w, averageVolume: avgVol, averageSets: avgSets)
                Button {
                    Haptic.tap()
                    editing = w
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(w.parts.isEmpty ? String(localized: "Workout") : DataVocab.partsJoined(w.parts, separator: " + "))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(Day.label(w.date))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        WorkoutIntensityBar(tier: intensity.tier, position: intensity.position)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .meRow(vertical: 10)
            }
        }
        .sheet(item: $editing) { w in WorkoutEditor(workout: w) }
    }
}

struct MeGroup<Content: View>: View {
    var header: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                Text(header)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            GlassCard(cornerRadius: 28, padding: 0) {
                VStack(spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let footer {
                Text(footer)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct MeDivider: View {
    var inset: CGFloat = 16
    var body: some View { GlassDivider(inset: inset) }
}

extension View {
    func meRow(vertical: CGFloat = 11) -> some View {
        padding(.horizontal, 16).padding(.vertical, vertical).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// 点进去的一行：右边带小箭头
struct MeNav<Dest: View, L: View>: View {
    @ViewBuilder var destination: () -> Dest
    @ViewBuilder var label: () -> L
    var body: some View {
        NavigationLink(destination: destination) {
            HStack {
                label().foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
            .meRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MeButton: View {
    let title: String, icon: String, action: () -> Void
    init(_ title: String, _ icon: String, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.action = action }
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .meRow()
    }
}

// MARK: - 单独设了单位的动作列表（可切换 kg / lb 或左滑恢复默认）
struct ExerciseUnitsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let names = WU.customizedExercises
        List {
            if names.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AppLang.isChinese ? "还没有单独设过单位的动作" : "No customized exercises yet")
                            .font(.system(size: 16, weight: .semibold))
                        Text(AppLang.isChinese ? "在记录页点动作右上角的 kg / lb 即可单独设置。" : "Tap kg / lb on any exercise card while logging to customize its unit.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            } else {
                Section {
                    ForEach(names, id: \.self) { name in
                        HStack(spacing: 12) {
                            Text(DataVocab.exercise(name))
                                .font(.system(size: 16))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Picker("", selection: Binding<String>(
                                get: { WU.exerciseUnits[name] ?? WU.unit },
                                set: { v in
                                    store.setExerciseUnit(v, for: name)
                                    Haptic.tap()
                                }
                            )) {
                                Text(verbatim: "kg").tag("kg")
                                Text(verbatim: "lb").tag("lb")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 88)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                withAnimation(.snappy) {
                                    store.clearExerciseUnit(for: name)
                                }
                                Haptic.tap()
                            } label: {
                                Text(AppLang.isChinese ? "恢复默认" : "Reset")
                            }
                        }
                    }
                } footer: {
                    Text(AppLang.isChinese ? "左滑可恢复使用默认单位（\(WU.s)）。" : "Swipe left to reset to the default unit (\(WU.s)).")
                        .font(.system(size: 13))
                }
            }
        }
        .navigationTitle(AppLang.isChinese ? "单独设了单位的动作" : "Customized Exercises")
        .navigationBarTitleDisplayMode(.inline)
        .trackPerfPage("动作单位")
    }
}

/// 营养与食物库数据来源说明页（我 → 数据来源）
struct DataSourcesView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                MeGroup(header: AppLang.isChinese ? "常见食物与条码营养数据" : "Food & Barcode Nutrition Data") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AppLang.isChinese ? "中国食物成分表（整理）" : "China Food Composition Table (Curated)")
                            .font(.system(size: 16, weight: .semibold))
                        Text(AppLang.isChinese ? "中餐常见主食、食材与家常菜的每 100g 营养事实数据整理。" : "Curated per-100g nutrition facts for common Chinese ingredients and dishes.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .meRow(vertical: 12)

                    MeDivider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "USDA FoodData Central")
                            .font(.system(size: 16, weight: .semibold))
                        Text(AppLang.isChinese ? "美国农业部公有领域数据库（Foundation Foods 与 SR Legacy）。" : "U.S. Department of Agriculture public-domain database (Foundation Foods & SR Legacy).")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .meRow(vertical: 12)

                    MeDivider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "Open Food Facts (ODbL)")
                            .font(.system(size: 16, weight: .semibold))
                        Text(AppLang.isChinese ? "条形码商品营养成分查询数据遵循 Open Database License (ODbL) 开放协议。" : "Barcode product nutrition lookup powered by Open Food Facts under the Open Database License (ODbL).")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        if let url = URL(string: "https://world.openfoodfacts.org") {
                            Link(destination: url) {
                                HStack(spacing: 4) {
                                    Text(verbatim: "world.openfoodfacts.org")
                                        .font(.system(size: 13, weight: .medium))
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(Theme.accent)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .meRow(vertical: 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 30)
        }
        .background(PageBackground())
        .navigationTitle(AppLang.isChinese ? "数据来源" : "Data Sources")
        .navigationBarTitleDisplayMode(.inline)
        .trackPerfPage("数据来源")
    }
}
