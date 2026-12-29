import SwiftUI

// MARK: - 「大队长记得」+「他什么时候来找你」+「他能自己做的事」（对照效果图 E，白天/夜间双适配）

struct CoachMemoryAndNotifyView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var highlightMemoryID: UUID? = nil
    var scrollToNotifySection: Bool = false

    @ObservedObject private var memoryStore = CoachMemoryStore.shared

    @State private var notifySettings = CoachNotifySettings.load()
    @State private var showAddMemory = false
    @State private var editingItem: CoachMemoryItem? = nil
    @State private var showTimePicker = false
    @State private var briefTimeDate: Date = Date()
    @State private var deleteUndo: UndoItem? = nil

    private var dark: Bool { colorScheme == .dark }
    private var cardBg: Color { dark ? Color(hex: 0x161618) : Color(hex: 0xF3F3F5) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    // 顶部大标题 + 说明
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(AppLang.isChinese ? "大队长记得" : String(localized: "Coach Remembers"))
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(.primary)
                            Text(
                                AppLang.isChinese
                                    ? "聊天里提到的事他会记下来，可以随时改或删"
                                    : String(localized: "Things mentioned in chat are remembered here. Edit or delete anytime.")
                            )
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 2, bottom: 4, trailing: 2))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    // 分组 1：关于你（记忆列表，点击编辑/删除，左滑删除）
                    Section {
                        if memoryStore.items.isEmpty {
                            Text(
                                AppLang.isChinese
                                    ? "还没有记住任何事。聊天里提到目标、伤病、作息或饮食偏好时他会自动记下，也可以点右上角 + 手动添加。"
                                    : String(localized: "Nothing remembered yet. Mention your goals, injuries, schedule, or diet preferences in chat, or tap + to add one.")
                            )
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                        } else {
                            ForEach(memoryStore.items) { item in
                                Button {
                                    Haptic.tap()
                                    editingItem = item
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(item.text)
                                            .font(.system(size: 16))
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength: 8)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Color(.tertiaryLabel))
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(
                                    highlightMemoryID == item.id
                                        ? Theme.accent.opacity(dark ? 0.22 : 0.14)
                                        : cardBg
                                )
                                .id(item.id)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        deleteMemoryWithUndo(item)
                                    } label: {
                                        Label(String(localized: "Delete"), systemImage: "trash")
                                    }
                                }
                            }
                        }
                    } header: {
                        Text(AppLang.isChinese ? "关于你" : String(localized: "About You"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }

                    // 分组 2：他什么时候来找你（本地通知开关）
                    Section {
                        // 每天晨报（带时间可改）
                        HStack(spacing: 12) {
                            Button {
                                Haptic.tap()
                                briefTimeDate = dateFromMinutes(notifySettings.morningBriefMinutes)
                                showTimePicker = true
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AppLang.isChinese ? "每天晨报" : String(localized: "Daily Morning Brief"))
                                        .font(.system(size: 16))
                                        .foregroundStyle(.primary)
                                    Text(notifySettings.briefTimeText())
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Toggle("", isOn: notifyBinding(.morningBrief))
                                .labelsHidden()
                                .tint(Color(.systemGreen))
                        }
                        .padding(.vertical, 2)
                        .listRowBackground(cardBg)

                        // 需要你确认的事
                        notifyRow(
                            title: AppLang.isChinese ? "需要你确认的事" : String(localized: "Pending Confirmations"),
                            subtitle: AppLang.isChinese ? "改计划、改目标前问你" : String(localized: "Ask before changing plans or goals"),
                            kind: .approval
                        )

                        // 饭后提醒（仅 diet 开时）
                        if FeatureFlags.diet {
                            notifyRow(
                                title: AppLang.isChinese ? "饭后提醒" : String(localized: "Protein Check-In"),
                                subtitle: AppLang.isChinese ? "蛋白不够才提醒" : String(localized: "Only when protein is falling behind"),
                                kind: .mealReminder
                            )
                        }

                        // 每周复盘
                        notifyRow(
                            title: AppLang.isChinese ? "每周复盘" : String(localized: "Weekly Review"),
                            subtitle: AppLang.isChinese ? "周日 21:00" : String(localized: "Sunday 21:00"),
                            kind: .weeklyReview
                        )

                        // 两天没练问一句
                        notifyRow(
                            title: AppLang.isChinese ? "两天没练问一句" : String(localized: "Check In After 2 Missed Days"),
                            subtitle: nil,
                            kind: .inactivity
                        )
                    } header: {
                        Text(AppLang.isChinese ? "他什么时候来找你" : String(localized: "When Coach Reaches Out"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                            .id("notifySection")
                    }

                    // 分组 3：他能自己做的事（第一版固定只展示，不给改成自动）
                    Section {
                        capabilityRow(
                            title: AppLang.isChinese ? "记饮食、记训练" : String(localized: "Log Meals & Workouts"),
                            badge: AppLang.isChinese ? "问我再记" : String(localized: "Ask before logging")
                        )
                        capabilityRow(
                            title: AppLang.isChinese ? "改训练模板" : String(localized: "Edit Workout Templates"),
                            badge: AppLang.isChinese ? "问我再改" : String(localized: "Ask before editing")
                        )
                        if FeatureFlags.diet {
                            capabilityRow(
                                title: AppLang.isChinese ? "改饮食目标" : String(localized: "Edit Diet Goals"),
                                badge: AppLang.isChinese ? "问我再改" : String(localized: "Ask before editing")
                            )
                        }
                    } header: {
                        Text(AppLang.isChinese ? "他能自己做的事" : String(localized: "What Coach Can Do"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Theme.bg(colorScheme).ignoresSafeArea())
                .onAppear {
                    if let targetID = highlightMemoryID {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            withAnimation(.snappy) { proxy.scrollTo(targetID, anchor: .center) }
                        }
                    } else if scrollToNotifySection {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            withAnimation(.snappy) { proxy.scrollTo("notifySection", anchor: .top) }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                UndoBar(item: $deleteUndo)
                    .padding(.bottom, 8)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Haptic.tap()
                        dismiss()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .semibold))
                            Text(AppLang.isChinese ? "大队长" : String(localized: "Coach"))
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundStyle(Theme.accent)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Haptic.tap()
                        showAddMemory = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    .accessibilityLabel(AppLang.isChinese ? "添加记忆" : String(localized: "Add Memory"))
                }
            }
            .sheet(isPresented: $showAddMemory) {
                CoachMemoryEditorSheet(item: nil) { text, kind in
                    _ = memoryStore.add(text: text, kind: kind)
                }
            }
            .sheet(item: $editingItem) { item in
                CoachMemoryEditorSheet(
                    item: item,
                    onSave: { text, kind in
                        _ = memoryStore.update(id: item.id, text: text, kind: kind)
                    },
                    onDelete: {
                        deleteMemoryWithUndo(item)
                    }
                )
            }
            .sheet(isPresented: $showTimePicker) {
                NavigationStack {
                    VStack(spacing: 16) {
                        DatePicker(
                            AppLang.isChinese ? "晨报时间" : String(localized: "Morning Brief Time"),
                            selection: $briefTimeDate,
                            displayedComponents: .hourAndMinute
                        )
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        Spacer()
                    }
                    .padding(.top, 20)
                    .navigationTitle(AppLang.isChinese ? "每天晨报时间" : String(localized: "Morning Brief Time"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showTimePicker = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                let comps = Calendar.current.dateComponents([.hour, .minute], from: briefTimeDate)
                                let mins = (comps.hour ?? 7) * 60 + (comps.minute ?? 30)
                                CoachNotifySettings.setBriefMinutes(mins)
                                notifySettings = CoachNotifySettings.load()
                                CoachNotifier.rescheduleAll(store: store)
                                Haptic.success()
                                showTimePicker = false
                            }
                            .bold()
                        }
                    }
                }
                .toggleStyle(GreenSwitch())
                .presentationDetents([.height(300)])
            }
        }
        .toggleStyle(GreenSwitch())
    }

    private func deleteMemoryWithUndo(_ item: CoachMemoryItem) {
        Haptic.tap()
        guard let removed = memoryStore.removeForUndo(id: item.id) else { return }
        let msg = AppLang.isChinese ? "已删除记忆" : "Memory deleted"
        deleteUndo = UndoItem(message: msg) {
            withAnimation(Motion.reduce ? .easeOut(duration: 0.16) : .snappy) {
                memoryStore.restore(removed.item, at: removed.index)
            }
        }
    }

    @ViewBuilder
    private func notifyRow(title: String, subtitle: String?, kind: CoachNotifyKind) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: notifyBinding(kind))
                .labelsHidden()
                .tint(Color(.systemGreen))
        }
        .padding(.vertical, 2)
        .listRowBackground(cardBg)
    }

    @ViewBuilder
    private func capabilityRow(title: String, badge: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 16))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text(badge)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .listRowBackground(cardBg)
    }

    private func notifyBinding(_ kind: CoachNotifyKind) -> Binding<Bool> {
        Binding(
            get: {
                switch kind {
                case .morningBrief: return notifySettings.morningBrief
                case .approval: return notifySettings.approval
                case .mealReminder: return notifySettings.mealReminder
                case .weeklyReview: return notifySettings.weeklyReview
                case .inactivity: return notifySettings.inactivity
                }
            },
            set: { next in
                CoachNotifySettings.setEnabled(kind, next)
                notifySettings = CoachNotifySettings.load()
                if next {
                    CoachNotifier.requestAuthorizationIfNeeded { _ in
                        Task { @MainActor in
                            CoachNotifier.rescheduleAll(store: store)
                        }
                    }
                } else {
                    CoachNotifier.rescheduleAll(store: store)
                }
            }
        )
    }

    private func dateFromMinutes(_ mins: Int) -> Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = mins / 60
        comps.minute = mins % 60
        return Calendar.current.date(from: comps) ?? Date()
    }
}

// MARK: - 新增 / 编辑记忆弹窗

struct CoachMemoryEditorSheet: View {
    let item: CoachMemoryItem?
    let onSave: (String, CoachMemoryKind) -> Void
    var onDelete: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var kind: CoachMemoryKind

    init(
        item: CoachMemoryItem?,
        onSave: @escaping (String, CoachMemoryKind) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.item = item
        self.onSave = onSave
        self.onDelete = onDelete
        _text = State(initialValue: item?.text ?? "")
        _kind = State(initialValue: item?.kind ?? .preference)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(AppLang.isChinese ? "内容" : String(localized: "Memory")) {
                    TextField(
                        AppLang.isChinese ? "例如：周三加班，不安排训练" : String(localized: "e.g. Busy on Wednesdays, no workouts"),
                        text: $text,
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                }

                Section(AppLang.isChinese ? "分类" : String(localized: "Category")) {
                    Picker(AppLang.isChinese ? "分类" : String(localized: "Category"), selection: $kind) {
                        ForEach(CoachMemoryKind.allCases) { k in
                            Text(k.title()).tag(k)
                        }
                    }
                    .pickerStyle(.menu)
                }

                if item != nil, let onDelete {
                    Section {
                        Button(role: .destructive) {
                            onDelete()
                            Haptic.tap()
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text(String(localized: "Delete"))
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(
                item == nil
                    ? (AppLang.isChinese ? "添加记忆" : String(localized: "Add Memory"))
                    : (AppLang.isChinese ? "编辑记忆" : String(localized: "Edit Memory"))
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        onSave(trimmed, kind)
                        Haptic.success()
                        dismiss()
                    }
                    .bold()
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .toggleStyle(GreenSwitch())
        .presentationDetents([.medium])
    }
}
