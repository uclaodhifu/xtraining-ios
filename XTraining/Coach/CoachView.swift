import SwiftUI

// MARK: - 大队长对话页：流式问答 + 全量实时快照 + 结构化记账确认卡 + 数据隐私开关

struct CoachMsg: Identifiable, Equatable {
    let id = UUID()
    var role: String          // user / assistant
    var content: String
    var hits: [CoachHit] = []
    var actions: [CoachAction] = []
    var actionStates: [CoachActionState] = []
    var quickReplies: [String] = []
    var failed = false
}

/// 大队长头像圆标（「队」/ "C"）
struct CoachAvatarBadge: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.accent)
            Text(verbatim: AppLang.isChinese ? "队" : "C")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(Brand.ink)
        }
        .frame(width: size, height: size)
    }
}

@MainActor
final class CoachChat: ObservableObject {
    static let shared = CoachChat()
    @Published var msgs: [CoachMsg] = []
    @Published var busy = false
    private var task: Task<Void, Never>?

    /// 每次发消息都重新采集最新快照（确保在饮食页/训练页刚记的数据立刻生效）
    func send(
        _ text: String,
        mode: CoachMode,
        store: Store,
        current: Workout?,
        useData: Bool
    ) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        msgs.append(CoachMsg(role: "user", content: q))
        let history = msgs
            .filter { !$0.failed && !$0.content.isEmpty }
            .map { (role: $0.role, content: $0.content) }
        msgs.append(CoachMsg(role: "assistant", content: ""))
        let idx = msgs.count - 1
        busy = true
        PetBus.shared.set(.thinking)
        let cfg = CoachConfig.load()
        let allowDiet = FeatureFlags.diet

        task = Task {
            let freshCtx: CoachContext? = useData
                ? await CoachContext.buildAsync(store: store, current: current)
                : nil
            let extra = freshCtx?.items.first(where: {
                $0.0.hasPrefix("这次训练") || $0.0 == "今天已练"
                    || $0.0 == String(localized: "Current Workout")
                    || $0.0 == String(localized: "Today's Workout")
            })?.1 ?? ""
            let hits = await Task.detached {
                CoachKB.shared.search(q + " " + String(extra.prefix(60)), topK: 5)
            }.value
            let sys = CoachClient.systemPrompt(mode: mode, profile: freshCtx?.items ?? [], hits: hits)
            if idx < self.msgs.count { self.msgs[idx].hits = hits }

            do {
                let rawFull = try await CoachClient.stream(config: cfg, system: sys, messages: history) { full in
                    let partial = CoachAction.parseAll(full, allowDiet: allowDiet)
                    if idx < self.msgs.count {
                        self.msgs[idx].content = partial.clean
                    }
                    if PetBus.shared.state != .speaking { PetBus.shared.set(.speaking) }
                }
                let finalParsed = CoachAction.parseAll(rawFull, allowDiet: allowDiet)
                let resolvedActions = finalParsed.actions.map { CoachAction.resolve($0, store: store) }
                if idx < self.msgs.count {
                    self.msgs[idx].content = finalParsed.clean
                    self.msgs[idx].actions = resolvedActions
                    self.msgs[idx].actionStates = Array(repeating: .pending, count: resolvedActions.count)
                    self.msgs[idx].quickReplies = finalParsed.quickReplies
                }
                PetBus.shared.set(.idle)
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    PetBus.shared.set(.idle)
                    self.busy = false
                    return
                }
                if idx < self.msgs.count {
                    self.msgs[idx].failed = true
                    self.msgs[idx].content = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
                PetBus.shared.set(.idle)
            }
            self.busy = false
        }
    }

    func markActionState(msgID: UUID, actionIndex: Int, state: CoachActionState) {
        guard let mIdx = msgs.firstIndex(where: { $0.id == msgID }),
              actionIndex >= 0, actionIndex < msgs[mIdx].actionStates.count else { return }
        msgs[mIdx].actionStates[actionIndex] = state
    }

    func stop() {
        task?.cancel()
        busy = false
        PetBus.shared.set(.idle)
    }

    func clear() {
        stop()
        msgs = []
    }
}

struct CoachView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var current: Workout? = nil
    var initialPrompt: String? = nil

    @ObservedObject private var chat = CoachChat.shared
    @ObservedObject private var bus = PetBus.shared
    @AppStorage("xt.coach.useData") private var useData = true
    @AppStorage("xt.coach.mode") private var modeRaw = CoachMode.coach.rawValue

    @State private var text = ""
    @State private var didApplyInitialPrompt = false
    @State private var showSettings = false
    @State private var showData = false
    @State private var showPrep = false
    @State private var hasKey = CoachConfig.hasKey
    @State private var liveCtx = CoachContext()
    @State private var showHealthConsentAlert = false
    @State private var pendingQuestion: String? = nil
    @FocusState private var focused: Bool

    private var mode: CoachMode { CoachMode(rawValue: modeRaw) ?? .coach }
    private var dark: Bool { colorScheme == .dark }
    private var chatPetState: PetState { bus.state == .lying ? .idle : bus.state }

    private var starterPrompts: [String] {
        if AppLang.isChinese {
            return [
                "中午吃了一碗牛肉面加两个鸡蛋",
                "卧推为啥俩月没涨",
                "我今天该练多重",
            ]
        }
        return [
            String(localized: "I had a bowl of beef noodles and two eggs for lunch"),
            String(localized: "Why hasn't my bench press progressed in 2 months?"),
            String(localized: "What weights should I lift today?"),
        ]
    }

    private var userBubbleFill: Color {
        dark ? Theme.accent.opacity(0.26) : Theme.accent.opacity(0.14)
    }

    private var assistantCardFill: Color {
        dark ? Theme.darkCardBase : Color(.secondarySystemGroupedBackground)
    }

    private var pinkActionFill: Color {
        dark ? Theme.accent.opacity(0.28) : Theme.accent.opacity(0.14)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        if !hasKey { keyCard }
                        if chat.msgs.isEmpty {
                            welcome
                        } else {
                            ForEach(chat.msgs) { m in
                                messageTurn(m).id(m.id)
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.msgs.last?.content) { _, _ in
                    guard !DemoMode.active else { return }
                    proxy.scrollTo("end", anchor: .bottom)
                }
                .onChange(of: chat.msgs.count) { _, _ in
                    guard !DemoMode.active else { return }
                    withAnimation(.snappy) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .background(Theme.bg(colorScheme).ignoresSafeArea())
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
                            Text(AppLang.isChinese ? "首页" : String(localized: "Home"))
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundStyle(Theme.accent)
                    }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        CoachAvatarBadge(size: 28)
                        Text(AppLang.isChinese ? "大队长" : String(localized: "Coach"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Section(AppLang.isChinese ? "对话模式" : String(localized: "Mode")) {
                            ForEach(CoachMode.allCases) { m in
                                Button {
                                    modeRaw = m.rawValue
                                } label: {
                                    if mode == m {
                                        Label(m.name, systemImage: "checkmark")
                                    } else {
                                        Text(m.name)
                                    }
                                }
                            }
                        }
                        Divider()
                        Button { showData = true } label: {
                            Label(
                                AppLang.isChinese ? "大队长能看到的数据" : String(localized: "Included Training Data"),
                                systemImage: "slider.horizontal.3"
                            )
                        }
                        Button { showSettings = true } label: {
                            Label(
                                AppLang.isChinese ? "模型与 API Key 设置" : String(localized: "Coach Settings"),
                                systemImage: "key.fill"
                            )
                        }
                        if !chat.msgs.isEmpty {
                            Divider()
                            Button(role: .destructive) { chat.clear() } label: {
                                Label(String(localized: "Clear Chat"), systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: { hasKey = CoachConfig.hasKey }) {
                CoachSettingsView()
            }
            .sheet(isPresented: $showData, onDismiss: {
                Task { await refreshContext() }
            }) {
                CoachDataSheet(snapshot: liveCtx.snapshot ?? CoachSnapshot.collectSync(store: store, current: current))
            }
            .sheet(isPresented: $showPrep) {
                PrepView()
            }
            .alert(
                AppLang.isChinese ? "分享 Apple 健康数据？" : String(localized: "Share Apple Health Data?"),
                isPresented: $showHealthConsentAlert
            ) {
                Button(AppLang.isChinese ? "同意" : String(localized: "Allow")) {
                    CoachPrivacy.setHealthConsent(.granted)
                    Task { await refreshContext() }
                    if let q = pendingQuestion {
                        pendingQuestion = nil
                        dispatchSend(q)
                    }
                }
                Button(AppLang.isChinese ? "不发健康数据" : String(localized: "Don't Share Health Data"), role: .cancel) {
                    CoachPrivacy.setHealthConsent(.denied)
                    Task { await refreshContext() }
                    if let q = pendingQuestion {
                        pendingQuestion = nil
                        dispatchSend(q)
                    }
                }
            } message: {
                Text(
                    AppLang.isChinese
                        ? "睡眠、心率变异性等 Apple 健康数据会发给你选的 AI 服务商（如 DeepSeek / Google），只用来给你训练建议"
                        : String(localized: "Apple Health data such as sleep and HRV will be sent to your chosen AI provider (e.g. DeepSeek or Google) solely to provide training advice.")
                )
            }
            .task {
                DispatchQueue.global(qos: .utility).async { CoachKB.shared.load() }
                await refreshContext()
                if DemoMode.active {
                    seedDemoConversationIfNeeded()
                }
                if !didApplyInitialPrompt, let preset = initialPrompt, !preset.isEmpty {
                    didApplyInitialPrompt = true
                    text = preset
                }
            }
        }
    }

    private func refreshContext() async {
        liveCtx = await CoachContext.buildAsync(store: store, current: current)
    }

    private func seedDemoConversationIfNeeded() {
        let mealItems = [
            CoachMealItem(name: AppLang.isChinese ? "牛肉面" : "Beef Noodles", qty: AppLang.isChinese ? "1 碗" : "1 bowl", grams: 500, kcal: 560, protein: 28, carb: 75, fat: 15, isEstimated: true),
            CoachMealItem(name: AppLang.isChinese ? "水煮蛋" : "Boiled Eggs", qty: AppLang.isChinese ? "2 个" : "2 pcs", grams: 100, kcal: 140, protein: 12, carb: 1, fat: 10, isEstimated: false),
        ]
        chat.msgs = [
            CoachMsg(
                role: "user",
                content: AppLang.isChinese ? "中午吃了一碗牛肉面，加了两个鸡蛋" : "I had a bowl of beef noodles and two eggs for lunch"
            ),
            CoachMsg(
                role: "assistant",
                content: AppLang.isChinese
                    ? "记好了。今天还差 68g 蛋白质，练完腿晚饭来 200g 鸡胸或者两勺蛋白粉，碳水别省。"
                    : "Logged. You're 68g short on protein today—have 200g chicken breast or 2 scoops of whey after legs, and don't skimp on carbs.",
                actions: [.logMeal(meal: .lunch, items: mealItems)],
                actionStates: [.pending]
            ),
            CoachMsg(
                role: "user",
                content: AppLang.isChinese ? "卧推为啥俩月没涨" : "Why hasn't my bench press progressed in 2 months?"
            ),
            CoachMsg(
                role: "assistant",
                content: AppLang.isChinese
                    ? "我看了你 10 月到现在：胸每周平均只有 8 组，推荐 10–20 组；蛋白质平均 1.2g/kg，偏低。先把胸加到每周 12 组、蛋白提到 1.8g/kg。要我把训练模板改了吗？"
                    : "Looking at your logs since October: chest averaged only 8 sets/week (target 10–20) and protein averaged 1.2g/kg. Bump chest to 12 sets/week and protein to 1.8g/kg first. Want to update your template?",
                quickReplies: AppLang.isChinese ? ["改模板", "先不用"] : ["Edit Template", "Not now"]
            ),
        ]
    }

    // 没填 Key 提示卡
    private var keyCard: some View {
        Button { showSettings = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(pinkActionFill))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set Up My API Key").font(.subheadline.bold()).foregroundStyle(.primary)
                    Text("Use your own Gemini, DeepSeek, or OpenAI key—stored only on this device")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(assistantCardFill))
        }
        .buttonStyle(PressScale())
    }

    // 空状态欢迎页
    private var welcome: some View {
        VStack(spacing: 16) {
            PixelPet(state: chatPetState, size: 96).frame(width: 112, height: 112)
            VStack(spacing: 6) {
                Text("I'm Coach").font(.title2.bold())
                Text("Your sports-science coach. Ask about form, pain, or programming—\nI'll answer using your real logs in X Training.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text("Coach is a virtual AI assistant. Advice is for reference only and not medical advice; consult a doctor for pain.")
                    .font(.caption2).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
            VStack(spacing: 8) {
                ForEach(starterPrompts, id: \.self) { q in
                    Button { send(q) } label: {
                        Text(q)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(assistantCardFill))
                    }
                    .buttonStyle(PressScale())
                }
            }
        }
        .padding(.top, 20)
    }

    // 单轮消息（气泡 + 动作确认卡 + 建议按钮）
    @ViewBuilder
    private func messageTurn(_ m: CoachMsg) -> some View {
        if m.role == "user" {
            HStack {
                Spacer(minLength: 64)
                Text(m.content)
                    .font(.system(size: 16))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(userBubbleFill)
                    )
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                // 动作确认卡（如饮食确认卡，先呈现清晰卡片）
                ForEach(Array(m.actions.enumerated()), id: \.offset) { actIdx, action in
                    let st = actIdx < m.actionStates.count ? m.actionStates[actIdx] : .pending
                    actionCard(action, state: st, msgID: m.id, actionIndex: actIdx)
                }

                // 文字回复气泡
                if !m.content.isEmpty || m.actions.isEmpty {
                    HStack {
                        VStack(alignment: .leading, spacing: 8) {
                            if m.content.isEmpty {
                                ProgressView().padding(.vertical, 4)
                            } else {
                                Text(md(m.content))
                                    .font(.system(size: 16))
                                    .foregroundStyle(m.failed ? Color.red : Color.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if !m.hits.isEmpty && !m.failed && !m.content.isEmpty {
                                DisclosureGroup {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ForEach(m.hits) { h in
                                            Text("· " + h.title)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 4)
                                } label: {
                                    Text(
                                        FeatureFlags.isInternal
                                            ? String(localized: "Referenced \(m.hits.count) quotes & studies")
                                            : String(localized: "Referenced \(m.hits.count) studies & guidelines")
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .tint(.secondary)
                            }
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(assistantCardFill)
                        )
                        Spacer(minLength: 40)
                    }
                }

                // 快捷建议按钮（xt-quick）
                if !m.quickReplies.isEmpty && !m.failed {
                    HStack(spacing: 10) {
                        ForEach(Array(m.quickReplies.enumerated()), id: \.offset) { idx, reply in
                            let primary = idx == 0
                            Button {
                                handleQuickReply(reply)
                            } label: {
                                Text(reply)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(primary ? Theme.accent : Color.primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(primary ? pinkActionFill : Color(.tertiarySystemFill))
                                    )
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                    .padding(.trailing, 40)
                }
            }
        }
    }

    // 结构化动作确认卡（log_meal / log_sets / log_weight）
    @ViewBuilder
    private func actionCard(
        _ action: CoachAction,
        state: CoachActionState,
        msgID: UUID,
        actionIndex: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch action {
            case .logMeal(let meal, let items):
                Text(
                    state == .done
                        ? (AppLang.isChinese ? "已记入今日\(meal.title)" : String(localized: "Logged to \(meal.title)"))
                        : (AppLang.isChinese ? "帮你记成\(meal.title)，对吗？" : String(localized: "Log this as \(meal.title)?"))
                )
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

                VStack(spacing: 8) {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(item.name) \(item.qty)")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            HStack(spacing: 4) {
                                Text(
                                    AppLang.isChinese
                                        ? "\(item.isEstimated ? "约 " : "")\(Int(item.kcal.rounded())) kcal · 蛋白 \(fmtNum(item.protein))g"
                                        : "\(item.isEstimated ? "~" : "")\(Int(item.kcal.rounded())) kcal · P \(fmtNum(item.protein))g"
                                )
                                .font(.system(size: 14))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                if item.isEstimated {
                                    Text(AppLang.isChinese ? "估算" : String(localized: "Est."))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }

                Divider()

                let sumKcal = items.reduce(0.0) { $0 + $1.kcal }
                let sumProtein = items.reduce(0.0) { $0 + $1.protein }
                HStack {
                    Text(AppLang.isChinese ? "合计" : String(localized: "Total"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(
                        AppLang.isChinese
                            ? "\(Int(sumKcal.rounded())) kcal · 蛋白 \(fmtNum(sumProtein))g"
                            : "\(Int(sumKcal.rounded())) kcal · P \(fmtNum(sumProtein))g"
                    )
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                }

            case .logSets(let exercise, let sets, let unit):
                Text(
                    state == .done
                        ? (AppLang.isChinese ? "已记入今天训练" : String(localized: "Logged to today's workout"))
                        : (AppLang.isChinese ? "帮你记进今天的训练，对吗？" : String(localized: "Log these sets to today's workout?"))
                )
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

                VStack(spacing: 6) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { sIdx, row in
                        HStack {
                            Text(
                                AppLang.isChinese
                                    ? "\(DataVocab.exercise(exercise)) 第 \(sIdx + 1) 组"
                                    : "\(DataVocab.exercise(exercise)) Set \(sIdx + 1)"
                            )
                            .font(.system(size: 15, weight: .medium))
                            Spacer()
                            Text("\(row.w.isEmpty ? "BW" : "\(row.w)\(unit.rawValue)") × \(row.r)")
                                .font(.system(size: 14))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Divider()

                HStack {
                    Text(AppLang.isChinese ? "合计" : String(localized: "Total"))
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text(AppLang.isChinese ? "\(sets.count) 组" : String(localized: "\(sets.count) sets"))
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                }

            case .logWeight(let kg):
                Text(
                    state == .done
                        ? (AppLang.isChinese ? "已记下今日体重" : String(localized: "Today's weight logged"))
                        : (AppLang.isChinese ? "帮你记下今天的体重，对吗？" : String(localized: "Log today's body weight?"))
                )
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

                HStack {
                    Text(String(localized: "Body Weight"))
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text("\(WU.displayText(kg, inLb: false)) kg")
                        .font(.system(size: 16, weight: .bold))
                        .monospacedDigit()
                }
            }

            if state == .pending {
                HStack(spacing: 10) {
                    Button {
                        CoachAction.apply(action, store: store, current: current, allowDiet: FeatureFlags.diet)
                        chat.markActionState(msgID: msgID, actionIndex: actionIndex, state: .done)
                        Haptic.success()
                        Task { await refreshContext() }
                    } label: {
                        Text(AppLang.isChinese ? "记下" : String(localized: "Save"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(pinkActionFill)
                            )
                    }
                    .buttonStyle(PressScale())

                    Button {
                        text = action.editPrefillText()
                        chat.markActionState(msgID: msgID, actionIndex: actionIndex, state: .dismissed)
                        focused = true
                        Haptic.tap()
                    } label: {
                        Text(AppLang.isChinese ? "改一下" : String(localized: "Edit"))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(.tertiarySystemFill))
                            )
                    }
                    .buttonStyle(PressScale())
                }
                .padding(.top, 2)
            } else if state == .done {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(ProgressColor.up)
                    Text(AppLang.isChinese ? "已记下" : String(localized: "Saved"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(AppLang.isChinese ? "已回填到输入框" : String(localized: "Filled into input bar"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(assistantCardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(dark ? 0.08 : 0.05), lineWidth: 0.5)
                )
        )
        .padding(.trailing, 32)
    }

    // 底部输入栏（无麦克风图标；有字发送 / 生成中停止）
    private var inputBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    useData.toggle()
                    Haptic.tap()
                } label: {
                    Image(systemName: useData ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(useData ? Theme.accent : Color.secondary)
                }
                Button { showData = true } label: {
                    HStack(spacing: 4) {
                        Text(
                            useData
                                ? String(localized: "Include training data: \(liveCtx.summary)")
                                : String(localized: "Training data excluded")
                        )
                        .lineLimit(1)
                        if useData {
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .disabled(!useData)
                Spacer(minLength: 0)
            }
            .buttonStyle(.plain)

            HStack(alignment: .bottom, spacing: 10) {
                TextField(
                    AppLang.isChinese
                        ? "说一句，比如「卧推 80 公斤 8 个 3 组」"
                        : String(localized: "Say something, e.g. \"Bench 80 kg 8 reps 3 sets\""),
                    text: $text,
                    axis: .vertical
                )
                .font(.system(size: 16))
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(assistantCardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.primary.opacity(dark ? 0.10 : 0.06), lineWidth: 0.5)
                )

                let canSend = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    if chat.busy { chat.stop() } else { send(text) }
                } label: {
                    ZStack {
                        Circle()
                            .fill(chat.busy || canSend ? Theme.accent : Color(.tertiarySystemFill))
                        Image(systemName: chat.busy ? "stop.fill" : "arrow.up")
                            .font(.system(size: chat.busy ? 13 : 16, weight: .bold))
                            .foregroundStyle(chat.busy || canSend ? Brand.ink : Color.secondary)
                    }
                    .frame(width: 38, height: 38)
                }
                .disabled(!chat.busy && !canSend)
                .padding(.bottom, 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }

    private func handleQuickReply(_ reply: String) {
        let lower = reply.lowercased()
        let opensPrep = reply.contains("改模板") || lower.contains("template")
        if opensPrep {
            Haptic.tap()
            showPrep = true
            if hasKey {
                send(reply)
            }
        } else {
            send(reply)
        }
    }

    private func send(_ q: String) {
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard hasKey else {
            showSettings = true
            return
        }
        let hasRecovery = (liveCtx.snapshot?.recovery?.hasAnyMetric == true) || Health.shared.connected
        if useData && CoachPrivacy.needsHealthConsentPrompt(hasRecoveryData: hasRecovery) {
            pendingQuestion = trimmed
            showHealthConsentAlert = true
            return
        }
        dispatchSend(trimmed)
    }

    private func dispatchSend(_ q: String) {
        Haptic.tap()
        chat.send(q, mode: mode, store: store, current: current, useData: useData)
        text = ""
    }

    private func md(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

// MARK: - 大队长能看到的数据（每组独立开关 + Apple 健康数据首次同意 + 实时预览）

struct CoachDataSheet: View {
    let snapshot: CoachSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var enabledGroups: Set<CoachShareGroup> = CoachPrivacy.enabledGroups()
    @State private var healthConsented: Bool = CoachPrivacy.isHealthConsented()
    @State private var showHealthConsentAlert = false

    private var previewItems: [(String, String)] {
        CoachSnapshot.render(
            snapshot,
            enabledGroups: enabledGroups,
            healthConsented: healthConsented
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(CoachShareGroup.availableCases) { group in
                        Toggle(
                            group.title(),
                            isOn: Binding(
                                get: {
                                    if group == .recovery {
                                        return enabledGroups.contains(.recovery) && healthConsented
                                    }
                                    return enabledGroups.contains(group)
                                },
                                set: { next in
                                    if group == .recovery && next && !healthConsented {
                                        showHealthConsentAlert = true
                                        return
                                    }
                                    CoachPrivacy.setEnabled(group, next)
                                    if next { enabledGroups.insert(group) }
                                    else { enabledGroups.remove(group) }
                                }
                            )
                        )
                    }
                } header: {
                    Text(AppLang.isChinese ? "发送给大队长的数据分组" : String(localized: "Data Groups Shared with Coach"))
                } footer: {
                    Text("This data is sent directly to your chosen provider only when you ask a question. X Training never stores or uploads it. Edit injury notes in Me → Coach.")
                }

                Section(AppLang.isChinese ? "本次将发送的摘要预览" : String(localized: "Preview Sent to Coach")) {
                    ForEach(Array(previewItems.enumerated()), id: \.offset) { _, it in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(it.0).font(.caption.bold()).foregroundStyle(.secondary)
                            Text(it.1).font(.subheadline)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("Included Training Data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert(
                AppLang.isChinese ? "分享 Apple 健康数据？" : String(localized: "Share Apple Health Data?"),
                isPresented: $showHealthConsentAlert
            ) {
                Button(AppLang.isChinese ? "同意" : String(localized: "Allow")) {
                    CoachPrivacy.setHealthConsent(.granted)
                    healthConsented = true
                    enabledGroups.insert(.recovery)
                }
                Button(AppLang.isChinese ? "不发健康数据" : String(localized: "Don't Share Health Data"), role: .cancel) {
                    CoachPrivacy.setHealthConsent(.denied)
                    healthConsented = false
                    enabledGroups.remove(.recovery)
                }
            } message: {
                Text(
                    AppLang.isChinese
                        ? "睡眠、心率变异性等 Apple 健康数据会发给你选的 AI 服务商（如 DeepSeek / Google），只用来给你训练建议"
                        : String(localized: "Apple Health data such as sleep and HRV will be sent to your chosen AI provider (e.g. DeepSeek or Google) solely to provide training advice.")
                )
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 设置：服务商、Key（钥匙串）、伤病备注、陪练开关

struct CoachSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cfg = CoachConfig.load()
    @AppStorage(CoachContext.injuryKey) private var injury = ""
    @AppStorage(PetBus.enabledKey) private var petOn = true
    @AppStorage(PetBus.posKey) private var petPos = ""
    @State private var posReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Provider", selection: Binding(get: { cfg.provider }, set: { p in cfg = CoachConfig.load(p) })) {
                        ForEach(CoachProvider.allCases) { Text($0.name).tag($0) }
                    }
                    if let u = cfg.provider.helpURL {
                        Link(destination: u) { Label("Get a \(cfg.provider.short) API Key", systemImage: "arrow.up.right.square") }
                    }
                } header: { Text("Model Provider") } footer: {
                    Text("Bring your own API key—usage is billed directly to your account. Gemini offers a free tier; DeepSeek and OpenAI are also supported.")
                }
                Section {
                    SecureField("Paste API Key", text: $cfg.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("API Key") } footer: {
                    Text("Stored only in this iPhone's Keychain—never synced or uploaded. Requests go directly from the app to your provider.")
                }
                Section("Advanced") {
                    LabeledContent("Base URL") {
                        TextField(cfg.provider.baseURL.isEmpty ? "https://…/v1" : cfg.provider.baseURL, text: $cfg.baseURL)
                            .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    }
                    LabeledContent("Model") {
                        TextField(cfg.provider.model, text: $cfg.model)
                            .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Section {
                    TextField("e.g. Front right shoulder pain on presses; past left knee meniscus surgery", text: $injury, axis: .vertical)
                        .lineLimit(2...6)
                } header: { Text("Injury / Body Notes") } footer: {
                    Text("Included when you ask Coach for more accurate troubleshooting and exercise selection.")
                }
                Section {
                    Toggle("Show Pixel Coach on Workout Screen", isOn: $petOn)
                    if petOn {
                        Button {
                            petPos = ""
                            posReset = true
                            Haptic.success()
                        } label: {
                            HStack {
                                Label("Reset Coach Position", systemImage: "arrow.counterclockwise")
                                Spacer()
                                if posReset {
                                    Text("Reset to bottom right").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("Drag to either side of the screen, tap for a random move, and watch Coach rest when idle or cheer after sets and PRs.")
                }
            }
            .navigationTitle("Coach Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { cfg.save(); Haptic.success(); dismiss() }.bold()
                }
            }
        }
    }
}

// MARK: - 首页入口卡片：大队长「今日处方」卡（无 Key / 失败 / 超时则退回一行简洁摘要）

struct CoachHomeCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var bus = PetBus.shared

    @State private var openChat = false
    @State private var startingWorkout: Workout? = nil
    @State private var snapshot: CoachSnapshot? = nil
    @State private var rxLines: [RxLine] = []
    @State private var rxText: String? = nil
    @State private var isLoadingRx = false
    @State private var didAutoFetch = false

    private var dark: Bool { colorScheme == .dark }
    private var cardFill: Color { dark ? Theme.darkCardBase : Color(.secondarySystemGroupedBackground) }
    private var subTileFill: Color { dark ? Color.white.opacity(0.06) : Color(.tertiarySystemGroupedBackground) }

    var body: some View {
        Group {
            if let text = effectiveRxText, let snap = snapshot {
                prescriptionCard(text: text, snap: snap)
            } else {
                compactFallbackCard
            }
        }
        .sheet(isPresented: $openChat) { CoachView() }
        .sheet(item: $startingWorkout) { w in EntryView(workout: w) }
        .task(id: store.rev) {
            await loadSnapshotAndRx(forceRefresh: false)
        }
    }

    private var effectiveRxText: String? {
        if DemoMode.active {
            return AppLang.isChinese
                ? "昨晚只睡了 5 小时 12 分，HRV 比你平时低 18%。今天腿日照练，但不冲重量，深蹲比上次少 5kg。"
                : "Only 5h 12m sleep last night and HRV is 18% below baseline. Keep leg day on track without chasing PRs—squat 5 kg lighter than last time."
        }
        return rxText
    }

    // MARK: - 退回形态：无 API Key / 失败 / 超时 15 秒时显示现有简洁一行摘要，绝不显示空卡

    private var compactFallbackCard: some View {
        Button { Haptic.tap(); openChat = true } label: {
            GlassCard(cornerRadius: 28, padding: 14) {
                HStack(spacing: 12) {
                    PixelPet(state: bus.state == .lying ? .idle : bus.state, size: 48).frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ask Coach").font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary)
                        Text(bus.bubble ?? (snapshot.map { CoachSnapshot.summary($0) } ?? CoachContext.build(store: store, current: nil).summary))
                            .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(PressScale())
    }

    // MARK: - 完整「今日处方」卡（对齐效果图左两台）

    @ViewBuilder
    private func prescriptionCard(text: String, snap: CoachSnapshot) -> some View {
        let lines = DemoMode.active ? demoRxLines() : rxLines
        let recovery = CoachRecoveryLevel.evaluate(snap.recovery)
        let primaryPart = snap.today.plannedParts.first(where: { $0 != "有氧" }) ?? (DemoMode.active ? "腿" : nil)
        let weeklyPartSets = primaryPart.map { snap.volume7d.byPart[$0] ?? 0 } ?? 0

        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                // 顶部：头像 + 标题 + 副标题 + 刷新/对话菜单
                HStack(alignment: .center, spacing: 10) {
                    Button { Haptic.tap(); openChat = true } label: {
                        HStack(spacing: 10) {
                            CoachAvatarBadge(size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppLang.isChinese ? "大队长 · 今日处方" : String(localized: "Coach · Today's Plan"))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text(AppLang.isChinese ? "读了你的训练、睡眠、饮食和体重" : String(localized: "Based on your training, sleep, diet & weight"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    Menu {
                        Button {
                            Haptic.tap()
                            openChat = true
                        } label: {
                            Label(AppLang.isChinese ? "问大队长" : String(localized: "Ask Coach"), systemImage: "bubble.left.and.bubble.right")
                        }
                        Button {
                            Haptic.tap()
                            Task { await loadSnapshotAndRx(forceRefresh: true) }
                        } label: {
                            Label(AppLang.isChinese ? "刷新今日处方" : String(localized: "Refresh Today's Plan"), systemImage: "arrow.clockwise")
                        }
                        .disabled(isLoadingRx || !CoachConfig.hasKey)
                    } label: {
                        if isLoadingRx {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                    }
                }

                // 模型生成的 2-3 句处方解读
                Text(text)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                // 三个状态标签（本地规则，不靠模型）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if recovery != .unknown {
                            rxTagPill(
                                text: recovery.badgeText(),
                                foreground: recoveryTint(recovery),
                                background: recoveryTint(recovery).opacity(dark ? 0.22 : 0.14)
                            )
                        }
                        if let splitLabel = splitBadgeText(snap: snap) {
                            rxTagPill(
                                text: splitLabel,
                                foreground: .secondary,
                                background: Color(.tertiarySystemFill)
                            )
                        }
                        if let p = primaryPart {
                            let partSets = DemoMode.active ? 6 : weeklyPartSets
                            let label = AppLang.isChinese
                                ? "本周\(Parts.display(p)) \(partSets) 组"
                                : String(localized: "\(Parts.display(p)) \(partSets) sets/wk")
                            rxTagPill(
                                text: label,
                                foreground: .secondary,
                                background: Color(.tertiarySystemFill)
                            )
                        }
                    }
                }

                // 本地算出的动作与重量列表
                if !lines.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(line.displayName)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                HStack(spacing: 4) {
                                    Text("\(line.sets) × \(line.reps)")
                                        .font(.system(size: 14, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                    if let w = line.targetWeightKg {
                                        Text("· \(WU.displayText(w, inLb: line.isLb))\(line.unitSymbol)")
                                            .font(.system(size: 14, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                        rxDeltaLabel(deltaKg: line.deltaKg, inLb: line.isLb)
                                    }
                                }
                            }
                            .padding(.vertical, 10)
                            if idx < lines.count - 1 {
                                Divider()
                            }
                        }
                    }
                }

                // 「按这个开始训练」主操作按钮（走现有 EntryView + Cycle.workout 入口）
                if !lines.isEmpty {
                    Button {
                        Haptic.tap(.medium)
                        let parts = snap.today.plannedParts.isEmpty
                            ? (primaryPart.map { [$0] } ?? [])
                            : snap.today.plannedParts
                        startingWorkout = CoachRx.buildWorkout(from: lines, parts: parts)
                    } label: {
                        Text(AppLang.isChinese ? "按这个开始训练" : String(localized: "Start This Workout"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Brand.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Capsule().fill(Theme.accent))
                    }
                    .buttonStyle(PressScale())
                }
            }
            .padding(18)
            .solidCardSurface(in: RoundedRectangle(cornerRadius: 28, style: .continuous))

            // 下方「今天吃多少 · 大队长定的」三格（仅 FeatureFlags.diet 开启时）
            if FeatureFlags.diet, let diet = snap.diet {
                dietTargetCard(diet: diet)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachHomeRxCard")
    }

    @ViewBuilder
    private func dietTargetCard(diet: CoachSnapshot.Diet) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AppLang.isChinese ? "今天吃多少" : String(localized: "Today's Nutrition"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(AppLang.isChinese ? "大队长定的" : String(localized: "Set by Coach"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                dietMetricTile(
                    title: AppLang.isChinese ? "热量" : String(localized: "Calories"),
                    value: Health.formatIntWithCommas(Int(diet.target.kcal.rounded())),
                    unit: "kcal",
                    sub: diet.targetBadge
                        ?? (AppLang.isChinese ? "已吃 \(Int(diet.today.kcal.rounded()))" : "\(Int(diet.today.kcal.rounded())) eaten")
                )
                dietMetricTile(
                    title: AppLang.isChinese ? "蛋白质" : String(localized: "Protein"),
                    value: "\(Int(diet.target.protein.rounded()))",
                    unit: "g",
                    sub: AppLang.isChinese ? "已吃 \(Int(diet.today.protein.rounded()))g" : "\(Int(diet.today.protein.rounded()))g eaten"
                )
                dietMetricTile(
                    title: AppLang.isChinese ? "碳水" : String(localized: "Carbs"),
                    value: "\(Int(diet.target.carb.rounded()))",
                    unit: "g",
                    sub: diet.today.carb > 0
                        ? (AppLang.isChinese ? "已吃 \(Int(diet.today.carb.rounded()))g" : "\(Int(diet.today.carb.rounded()))g eaten")
                        : (AppLang.isChinese ? "练前多吃" : String(localized: "Fuel pre-workout"))
                )
            }
        }
        .padding(16)
        .solidCardSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func dietMetricTile(title: String, value: String, unit: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 20, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(sub)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(subTileFill)
        )
    }

    @ViewBuilder
    private func rxTagPill(text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(background))
    }

    @ViewBuilder
    private func rxDeltaLabel(deltaKg: Double?, inLb: Bool) -> some View {
        if let d = deltaKg {
            if d > 0.01 {
                Text("+\(WU.deltaText(d, inLb: inLb))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ProgressColor.up)
            } else if d < -0.01 {
                Text("-\(WU.deltaText(d, inLb: inLb))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color(.systemOrange))
            } else {
                Text(AppLang.isChinese ? "持平" : String(localized: "Same"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ProgressColor.same)
            }
        }
    }

    private func recoveryTint(_ level: CoachRecoveryLevel) -> Color {
        switch level {
        case .good: return ProgressColor.up
        case .fair: return Color(.systemOrange)
        case .poor: return ProgressColor.down
        case .unknown: return .secondary
        }
    }

    private func splitBadgeText(snap: CoachSnapshot) -> String? {
        if DemoMode.active {
            return AppLang.isChinese ? "腿 · 第 2/4 天" : "Legs · Day 2/4"
        }
        guard snap.today.cycleOn, let idx = snap.today.cycleDayIndex, snap.today.cycleTotalDays > 0 else {
            return nil
        }
        let name = Cycle.name(snap.today.cycleStepParts)
        return AppLang.isChinese
            ? "\(name) · 第 \(idx + 1)/\(snap.today.cycleTotalDays) 天"
            : "\(name) · Day \(idx + 1)/\(snap.today.cycleTotalDays)"
    }

    private func demoRxLines() -> [RxLine] {
        [
            RxLine(name: "深蹲", displayName: DataVocab.exercise("深蹲"), sets: 3, reps: "6", targetWeightKg: 100, deltaKg: -5, isLb: false, unitSymbol: "kg"),
            RxLine(name: "罗马尼亚硬拉", displayName: DataVocab.exercise("罗马尼亚硬拉"), sets: 3, reps: "8", targetWeightKg: 80, deltaKg: 0, isLb: false, unitSymbol: "kg"),
            RxLine(name: "腿举", displayName: DataVocab.exercise("腿举"), sets: 3, reps: "12", targetWeightKg: 160, deltaKg: 10, isLb: false, unitSymbol: "kg"),
            RxLine(name: "坐姿腿弯举", displayName: DataVocab.exercise("坐姿腿弯举"), sets: 3, reps: "12", targetWeightKg: 45, deltaKg: 0, isLb: false, unitSymbol: "kg"),
        ]
    }

    private func loadSnapshotAndRx(forceRefresh: Bool) async {
        let snap = await CoachSnapshot.collect(store: store, current: nil)
        let lines = CoachRx.prescribe(snapshot: snap)
        snapshot = snap
        rxLines = lines

        guard !DemoMode.active else { return }
        let today = snap.today.date

        if !forceRefresh, let cached = CoachRx.loadCachedText(for: today) {
            rxText = cached
            return
        }
        guard CoachConfig.hasKey else {
            rxText = nil
            return
        }
        if !forceRefresh && didAutoFetch { return }
        didAutoFetch = true
        isLoadingRx = true
        defer { isLoadingRx = false }

        if let generated = await CoachRx.generateCommentary(snapshot: snap, lines: lines) {
            CoachRx.saveCachedText(generated, for: today)
            rxText = generated
        } else if !forceRefresh {
            rxText = nil
        }
    }
}

// 我 → 大队长（点开设置）
struct MeCoachRow: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack {
                MeLinkLabel(system: "figure.strengthtraining.traditional", colors: [Color(hex: 0xbf5af2), Color(hex: 0x8e44ad)],
                            title: String(localized: "Coach"), sub: CoachConfig.hasKey ? String(localized: "API Key set · Injury notes · Pixel coach") : String(localized: "Add your own API Key to start"))
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
            .meRow().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { CoachSettingsView() }
    }
}
