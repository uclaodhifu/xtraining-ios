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
            let extra = context?.items.first(where: { $0.0.hasPrefix("这次训练") || $0.0 == "今天已练" })?.1 ?? ""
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

    private let quick = [
        "帮我审查这周每个部位的有效组数，够不够、哪里多了",
        "我做这个动作关节有点痛，帮我排查一下原因",
        "按我最近的重量，下次怎么安排顶组 + 减负组",
    ]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        Text("大队长是 AI 虚拟教练，回答仅供参考，不是医疗建议；有疼痛请就医")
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
            .navigationTitle("大队长")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Picker("模式", selection: $modeRaw) {
                        ForEach(CoachMode.allCases) { Text($0.name).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented).frame(width: 190)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showSettings = true } label: { Label("设置我的 API Key", systemImage: "key.fill") }
                        if !chat.msgs.isEmpty {
                            Button(role: .destructive) { chat.clear() } label: { Label("清空对话", systemImage: "trash") }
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
                    Text("设置我的 API Key").font(.subheadline.bold()).foregroundStyle(.primary)
                    Text("用你自己的 Gemini / DeepSeek 等 Key，只存在这台手机").font(.caption).foregroundStyle(.secondary)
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
                Text("我是大队长").font(.title2.bold())
                Text("运动科学教练。问我动作、痛感、计划，\n我会看着你在 X Training 里的真实记录回答。")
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
                Text("大队长").font(.caption.bold()).foregroundStyle(.secondary)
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
                        Text("参考了 \(m.hits.count) 条研究和指南").font(.caption).foregroundStyle(.secondary)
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
                        Text(useData ? "带上我的训练数据：" + ctx.summary : "不带训练数据")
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
                TextField("问大队长…", text: $text, axis: .vertical)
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
                    Text("这些内容只在你提问时，连同问题一起直接发给你选的服务商，X Training 不保存也不上传到自己的服务器。伤病备注在「我 → 大队长」里改。")
                }
            }
            .navigationTitle("带上的训练数据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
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
                    Picker("服务商", selection: Binding(get: { cfg.provider }, set: { p in cfg = CoachConfig.load(p) })) {
                        ForEach(CoachProvider.allCases) { Text($0.name).tag($0) }
                    }
                    if let u = cfg.provider.helpURL {
                        Link(destination: u) { Label("去申请 \(cfg.provider.short) 的 API Key", systemImage: "arrow.up.right.square") }
                    }
                } header: { Text("用谁的模型") } footer: {
                    Text("谁用谁填自己的 Key，费用直接算在你自己的账户上。国内网络推荐 DeepSeek 或硅基流动；Gemini 有免费额度但需要能访问 Google。")
                }
                Section {
                    SecureField("粘贴 API Key", text: $cfg.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("API Key") } footer: {
                    Text("只存在这台 iPhone 的钥匙串里，不同步、不上传。提问时 App 直接连服务商，不经过任何服务器。")
                }
                Section("高级") {
                    LabeledContent("接口地址") {
                        TextField(cfg.provider.baseURL.isEmpty ? "https://…/v1" : cfg.provider.baseURL, text: $cfg.baseURL)
                            .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    }
                    LabeledContent("模型") {
                        TextField(cfg.provider.model, text: $cfg.model)
                            .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Section {
                    TextField("比如：右肩前侧做推举时有点痛；左膝半月板做过手术", text: $injury, axis: .vertical)
                        .lineLimit(2...6)
                } header: { Text("伤病 / 身体备注") } footer: {
                    Text("问大队长时会一起带上，排查痛感、选动作会更准。")
                }
                Section {
                    Toggle("训练页显示像素大队长", isOn: $petOn)
                    if petOn {
                        Button {
                            petPos = ""
                            posReset = true
                            Haptic.success()
                        } label: {
                            HStack {
                                Label("重置小人位置", systemImage: "arrow.counterclockwise")
                                Spacer()
                                if posReset {
                                    Text("已回到右下角").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("可以按住拖动到屏幕两侧，点一下随机做动作，没事时会趴着休息；记完一组或破纪录时会站起来加油。")
                }
            }
            .navigationTitle("大队长设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { cfg.save(); Haptic.success(); dismiss() }.bold()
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
                    Text("问大队长").font(.headline).foregroundStyle(.primary)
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
                            title: "大队长", sub: CoachConfig.hasKey ? "已填 API Key · 伤病备注 · 像素陪练" : "填自己的 API Key 就能问")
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
