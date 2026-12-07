import SwiftUI

// MARK: - 大队长对话页：流式问答 + 自动带上训练数据

struct CoachMsg: Identifiable, Equatable {
    let id = UUID()
    var role: String          // user / assistant
    var content: String
    var hits: [CoachHit] = []
    var failed = false
}

@MainActor
final class CoachChat: ObservableObject {
    static let shared = CoachChat()
    @Published var msgs: [CoachMsg] = []
    @Published var busy = false
    private var task: Task<Void, Never>?

    func send(_ text: String, mode: CoachMode, context: CoachContext?) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        msgs.append(CoachMsg(role: "user", content: q))
        let history = msgs.filter { !$0.failed && !$0.content.isEmpty }.map { (role: $0.role, content: $0.content) }
        msgs.append(CoachMsg(role: "assistant", content: ""))
        let idx = msgs.count - 1
        busy = true
        PetBus.shared.set(.thinking)
        let cfg = CoachConfig.load()
        task = Task {
            // 检索时把正在练的动作名也带上，命中更准
            let extra = context?.items.first(where: {
                $0.0.hasPrefix("这次训练") || $0.0 == "今天已练"
                    || $0.0 == String(localized: "Current Workout") || $0.0 == String(localized: "Today's Workout")
            })?.1 ?? ""
            let hits = await Task.detached { CoachKB.shared.search(q + " " + String(extra.prefix(60)), topK: 5) }.value
            let sys = CoachClient.systemPrompt(mode: mode, profile: context?.items ?? [], hits: hits)
            if idx < self.msgs.count { self.msgs[idx].hits = hits }
            do {
                _ = try await CoachClient.stream(config: cfg, system: sys, messages: history) { full in
                    if idx < self.msgs.count { self.msgs[idx].content = full }
                    if PetBus.shared.state != .speaking { PetBus.shared.set(.speaking) }
                }
                PetBus.shared.set(.idle)
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    PetBus.shared.set(.idle); self.busy = false; return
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

    func stop() { task?.cancel(); busy = false; PetBus.shared.set(.idle) }
    func clear() { stop(); msgs = [] }
}

struct CoachView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var current: Workout? = nil
    @ObservedObject private var chat = CoachChat.shared
    @ObservedObject private var bus = PetBus.shared
    @AppStorage("xt.coach.useData") private var useData = true
    @AppStorage("xt.coach.mode") private var modeRaw = CoachMode.coach.rawValue
    @State private var text = ""
    @State private var showSettings = false
    @State private var showData = false
    @State private var hasKey = CoachConfig.hasKey
    @FocusState private var focused: Bool

    private var mode: CoachMode { CoachMode(rawValue: modeRaw) ?? .coach }
    private var ctx: CoachContext { CoachContext.build(store: store, current: current) }
    private var chatPetState: PetState { bus.state == .lying ? .idle : bus.state }

    private var quick: [String] {
        [
            String(localized: "Review my weekly effective sets per muscle—am I doing too little or too much?"),
            String(localized: "My joint hurts on this exercise—help me troubleshoot why"),
            String(localized: "Based on my recent weights, how should I set up top + back-off sets next?"),
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        Text("Coach is a virtual AI assistant. Advice is for reference only and not medical advice; consult a doctor for pain.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        if !hasKey { keyCard }
                        if chat.msgs.isEmpty { welcome } else {
                            ForEach(chat.msgs) { m in bubble(m).id(m.id) }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
                    .frame(maxWidth: 720).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.msgs.last?.content) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: chat.msgs.count) { _, _ in withAnimation(.snappy) { proxy.scrollTo("end", anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Picker("Mode", selection: $modeRaw) {
                        ForEach(CoachMode.allCases) { Text($0.name).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented).frame(width: 190)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showSettings = true } label: { Label("Set Up My API Key", systemImage: "key.fill") }
                        if !chat.msgs.isEmpty {
                            Button(role: .destructive) { chat.clear() } label: { Label("Clear Chat", systemImage: "trash") }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: { hasKey = CoachConfig.hasKey }) { CoachSettingsView() }
            .sheet(isPresented: $showData) { CoachDataSheet(ctx: ctx) }
            .onAppear { DispatchQueue.global(qos: .utility).async { CoachKB.shared.load() } }
        }
    }

    // 没填 Key
    private var keyCard: some View {
        Button { showSettings = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill").font(.title3).foregroundStyle(Brand.pink)
                    .frame(width: 40, height: 40).background(Circle().fill(Brand.pink.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set Up My API Key").font(.subheadline.bold()).foregroundStyle(.primary)
                    Text("Use your own Gemini, DeepSeek, or OpenAI key—stored only on this device").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color(.tertiaryLabel))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        }
        .buttonStyle(PressScale())
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            PixelPet(state: chatPetState, size: 104).frame(width: 120, height: 120)
            VStack(spacing: 4) {
                Text("I'm Coach").font(.title2.bold())
                Text("Your sports-science coach. Ask about form, pain, or programming—\nI'll answer using your real logs in X Training.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(spacing: 8) {
                ForEach(quick, id: \.self) { q in
                    Button { send(q) } label: {
                        Text(q).font(.subheadline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                    }
                    .buttonStyle(PressScale())
                }
            }
        }
        .padding(.top, 24)
    }

    @ViewBuilder private func bubble(_ m: CoachMsg) -> some View {
        if m.role == "user" {
            HStack {
                Spacer(minLength: 48)
                Text(m.content).font(.body).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Brand.pink))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Coach").font(.caption.bold()).foregroundStyle(.secondary)
                if m.content.isEmpty {
                    ProgressView().padding(.vertical, 6)
                } else {
                    Text(md(m.content)).font(.body)
                        .foregroundStyle(m.failed ? Color.red : Color.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !m.hits.isEmpty && !m.failed && !m.content.isEmpty {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(m.hits) { h in
                                Text("· " + h.title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                    } label: {
                        Text(FeatureFlags.isInternal
                             ? String(localized: "Referenced \(m.hits.count) quotes & studies")
                             : String(localized: "Referenced \(m.hits.count) studies & guidelines"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .tint(.secondary)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
        }
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            // 这次会带上哪些数据，点开能看全部
            HStack(spacing: 8) {
                Button { useData.toggle(); Haptic.tap() } label: {
                    Image(systemName: useData ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(useData ? Brand.pink : Color.secondary)
                }
                Button { showData = true } label: {
                    HStack(spacing: 4) {
                        Text(useData ? String(localized: "Include training data: \(ctx.summary)") : String(localized: "Training data excluded"))
                            .lineLimit(1)
                        if useData { Image(systemName: "chevron.right").font(.caption2.bold()) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .disabled(!useData)
                Spacer(minLength: 0)
            }
            .buttonStyle(.plain)
            HStack(alignment: .bottom, spacing: 8) {
                PixelPet(state: chatPetState, size: 44).frame(width: 44, height: 44)
                TextField("Ask Coach...", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                Button {
                    if chat.busy { chat.stop() } else { send(text) }
                } label: {
                    Image(systemName: chat.busy ? "stop.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(chat.busy || !text.trimmingCharacters(in: .whitespaces).isEmpty ? Brand.pink : Color(.tertiaryLabel))
                }
                .disabled(!chat.busy && text.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.bottom, 2)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
        .background(.bar)
    }

    private func send(_ q: String) {
        guard hasKey else { showSettings = true; return }
        Haptic.tap()
        chat.send(q, mode: mode, context: useData ? ctx : nil)
        text = ""
    }

    private func md(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

// 这次发给大队长的数据（看得见、可关掉）
struct CoachDataSheet: View {
    let ctx: CoachContext
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(ctx.items.enumerated()), id: \.offset) { _, it in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(it.0).font(.caption.bold()).foregroundStyle(.secondary)
                            Text(it.1).font(.subheadline)
                        }
                        .padding(.vertical, 2)
                    }
                } footer: {
                    Text("This data is sent directly to your chosen provider only when you ask a question. X Training never stores or uploads it. Edit injury notes in Me → Coach.")
                }
            }
            .navigationTitle("Included Training Data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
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

// MARK: - 首页入口卡片

struct CoachHomeCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var bus = PetBus.shared
    @State private var open = false
    var body: some View {
        Button { Haptic.tap(); open = true } label: {
            HStack(spacing: 12) {
                PixelPet(state: bus.state == .lying ? .idle : bus.state, size: 52).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ask Coach").font(.headline).foregroundStyle(.primary)
                    Text(bus.bubble ?? CoachContext.build(store: store, current: nil).summary)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.pink)
                    .frame(width: 36, height: 36).background(Circle().fill(Brand.pink.opacity(0.12)))
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
            .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        }
        .buttonStyle(PressScale())
        .sheet(isPresented: $open) { CoachView() }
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
