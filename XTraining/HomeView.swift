import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @AppStorage("brandTitle") private var brandTitle = ""
    @AppStorage("brandEmo") private var brandEmo = ""
    @State private var editTitle = false
    @State private var celebrate = false
    @State private var picked: [String]? = nil
    @State private var editing: Workout? = nil
    @State private var hasDraft = EntryDraft.load() != nil
    @State private var showCycle = false
    @State private var showPrep = false
    @ObservedObject private var prep = PrepStore.shared
    @State private var showWeight = false
    @State private var showAll = false
    @State private var query = ""

    private var cycleOn: Bool { store.cycle.on && !store.cycle.start.isEmpty }
    private var cycleIndex: Int { store.cycle.index() }
    private var cycleStep: [String] { cycleOn && cycleIndex < store.cycle.steps.count ? store.cycle.steps[cycleIndex] : [] }
    private var chosen: Binding<[String]> {
        Binding(get: { picked ?? (cycleOn ? cycleStep : []) }, set: { picked = $0 })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header.rise(0).zIndex(1)   // 顶部按钮永远在最上层，不会被下面卡片的背景图挡住
                    planCard.rise(1)
                    if !store.todays.isEmpty {
                        TodayTrainingCard { w in editing = w }.rise(2)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if FeatureFlags.coachChat {
                        CoachHomeCard().rise(3)
                    }
                    GlobeHomeCard().rise(3)
                    RaceAlert().rise(3)
                    DataWall { showWeight = true }.rise(4)
                    historySection.rise(5)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(background)
            .toolbar(.hidden, for: .navigationBar)
            .overlay { if celebrate && !Motion.reduce { Confetti() } }
            .sheet(isPresented: $editTitle) { TitleEditor() }
            .sheet(item: $editing, onDismiss: { hasDraft = EntryDraft.load() != nil }) { w in EntryView(workout: w) }
            .onAppear { hasDraft = EntryDraft.load() != nil }
            .sheet(isPresented: $showCycle) { CycleEditor() }
            .sheet(isPresented: $showPrep) { PrepView() }
            .sheet(isPresented: $showWeight) { WeightView() }
        }
    }

    // 顶部：大标题（点一下改字、换动画）+ 记一笔
    private var header: some View {
        HStack(spacing: 8) {
            Button { editTitle = true } label: {
                HStack(spacing: 6) {
                    if brandTitle.isEmpty { XLogo() } else { Text(brandTitle).font(.system(size: 32, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6) }
                    if !brandEmo.isEmpty { BadgeView(id: brandEmo, size: 24) }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            AvatarView(size: 38)
            Button { Haptic.tap(.medium); editing = newWorkout(chosen.wrappedValue) } label: {
                Image(systemName: "plus").font(.title3.bold()).foregroundStyle(Brand.ink)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Brand.gradient))
                    .shadow(color: Brand.pink.opacity(0.35), radius: 8, y: 4)
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Log Workout")
        }
        .padding(.top, 8)
    }

    // 淡淡的渐变光斑背景，跟着主题变色，慢慢飘
    private var background: some View {
        let b = Skin.current.blobs
        return TimelineView(.animation(minimumInterval: 1 / 20, paused: Motion.calm)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                Color(.systemGroupedBackground)
                Circle().fill(b[0].opacity(0.18)).frame(width: 380).blur(radius: 90).offset(x: -160 + sin(t / 6) * 30, y: -300 + cos(t / 7) * 20)
                Circle().fill(b[1].opacity(0.16)).frame(width: 420).blur(radius: 100).offset(x: 170 + cos(t / 8) * 30, y: 40 + sin(t / 5) * 30)
                Circle().fill(b[2].opacity(0.14)).frame(width: 360).blur(radius: 90).offset(x: -120 + sin(t / 9) * 25, y: 420 + cos(t / 6) * 25)
            }
        }
        .ignoresSafeArea()
    }

    private func newWorkout(_ parts: [String]) -> Workout {
        // 有今天没保存的草稿，就接着记
        if let d = EntryDraft.load(), !store.workouts.contains(where: { $0.id == d.id }) { return d }
        var w = Workout(); w.parts = parts; return w
    }

    // MARK: 今天练什么
    @ViewBuilder private var planCard: some View {
        let today = Day.today
        let trained = !store.todays.isEmpty
        if store.restDays.contains(today) && !trained {
            BigCard {
                HeroBanner(tag: String(localized: "Today's Plan"), title: String(localized: "Rest Day 😴"), sub: String(localized: "Muscles grow while you rest — eat well and sleep well."))
                Button("Train Anyway") { store.setRest(false) }
                    .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(16)
            }
        } else if store.doneDays.contains(today) && trained {
            let ws = store.todays
            BigCard {
                HeroBanner(tag: String(localized: "Today's Plan"), title: String(localized: "Workout Done ✓"), sub: todayParts(ws))
                VStack(spacing: 10) {
                HStack {
                    StatTile(value: "\(ws.reduce(0) { $0 + $1.exercises.count })", label: String(localized: "Exercises"))
                    StatTile(value: "\(ws.reduce(0) { $0 + $1.setCount })", label: String(localized: "Sets"))
                    StatTile(value: "\(store.streak)", label: String(localized: "Day Streak"))
                }
                Button("Keep Training") { store.setDone(false) }
                }
                .frame(maxWidth: .infinity).padding(16)
            }
        } else {
            BigCard {
                HeroBanner(tag: String(localized: "Today's Plan"), title: heroTitle, sub: why,
                           button: hasDraft || !store.todays.isEmpty ? String(localized: "Continue Workout") : (chosen.wrappedValue.isEmpty ? String(localized: "Start Workout") : String(localized: "Start · \(DataVocab.partsJoined(chosen.wrappedValue))")),
                           // 今天已经记过（保存过）就打开今天那次接着记；要另开一次用右上角的 ＋
                           action: { Haptic.tap(.medium); editing = hasDraft ? newWorkout(chosen.wrappedValue) : (store.todays.max { $0.createdAt < $1.createdAt } ?? newWorkout(chosen.wrappedValue)) }) {
                    HStack(spacing: 8) {
                        Button { showCycle = true } label: {
                            Text(cycleOn ? String(localized: "Cycle") : String(localized: "+ Cycle")).font(.footnote.bold()).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(.white)
                                .padding(.horizontal, 12).frame(height: 34).background(.ultraThinMaterial, in: Capsule())
                        }
                        Button { showPrep = true } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trophy.fill").font(.caption2)
                                Text(prep.daysLeft.map { $0 >= 0 ? String(localized: "Prep \($0)d") : String(localized: "Prep") } ?? (prep.active ? String(localized: "Prep") : String(localized: "+ Prep")))
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .font(.footnote.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 12).frame(height: 34).background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                }
            VStack(alignment: .leading, spacing: 12) {
                if cycleOn { cycleRow }
                PartChips(parts: Parts.all, selected: chosen)
                restRow
                ideas
                if !trained {
                    // 次要操作做小一点，不跟“开始训练”抢视线
                    Button { Haptic.tap(); store.setRest(true) } label: {
                        Label("Rest Today", systemImage: "moon.zzz.fill").font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                    }
                    .buttonStyle(PressScale())
                    .frame(maxWidth: .infinity)
                } else {
                    BigButton(title: String(localized: "✓ Finish Workout · \(store.todays.reduce(0) { $0 + $1.setCount }) sets")) { Haptic.success(); withAnimation(.spring) { store.setDone(true) }; celebrate = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { celebrate = false } }
                }
            }
            .padding(16)
            }
        }
    }

    private var heroTitle: String {
        let c = chosen.wrappedValue
        if store.restDays.contains(Day.today) && store.todays.isEmpty { return String(localized: "Rest Day") }
        if store.doneDays.contains(Day.today) { return String(localized: "Workout Done") }
        return c.isEmpty ? String(localized: "What's Today's Plan?") : String(localized: "Today: \(DataVocab.partsJoined(c))")
    }

    private func todayParts(_ ws: [Workout]) -> String {
        let set = Set(ws.flatMap { $0.parts })
        return DataVocab.partsJoined(Parts.all.filter { set.contains($0) })
    }

    private var why: String {
        if cycleOn {
            let n = store.cycle.steps.count
            return cycleStep.isEmpty
                ? String(localized: "Cycle Day \(cycleIndex + 1)/\(n) · Scheduled Rest Day")
                : String(localized: "Cycle Day \(cycleIndex + 1)/\(n) · \(Cycle.name(cycleStep))")
        }
        if store.workouts.isEmpty { return String(localized: "No workouts yet — pick a muscle group to start") }
        let rest = Parts.all.map { p in (p, store.lastTrained(p).map { Day.between($0, Day.today) }) }
        guard let top = rest.max(by: { ($0.1 ?? 99) < ($1.1 ?? 99) }) else { return "" }
        let partName = DataVocab.part(top.0)
        if top.1 == nil { return String(localized: "\(partName) hasn't been trained yet") }
        if top.1 == 0 { return String(localized: "Everything trained today — time to recover") }
        return String(localized: "\(partName) last trained \(top.1!)d ago")
    }

    private var cycleRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(store.cycle.steps.enumerated()), id: \.offset) { k, s in
                    let on = k == cycleIndex
                    Button {
                        if !on { store.cycle.start = Cycle.startFor(k); picked = nil }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(k + 1)").font(.caption2).opacity(0.7)
                            Text(Cycle.name(s)).font(.footnote.bold())
                        }
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .foregroundStyle(on ? Color.white : (s.isEmpty ? Color.secondary : Color.primary))
                        .background(on ? (s.first.map(Parts.color) ?? Color.primary) : Color(.tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var restRow: some View {
        let items = Parts.all.map { p -> (String, String) in
            guard let d = store.lastTrained(p) else { return (p, String(localized: "Never")) }
            let n = Day.between(d, Day.today)
            return (p, n == 0 ? String(localized: "Today") : String(localized: "\(n)d"))
        }
        return FlowRow(items: items)
    }

    @ViewBuilder private var ideas: some View {
        let names = chosen.wrappedValue.flatMap { (Parts.library[$0] ?? []).prefix(2) }
        if !names.isEmpty {
            VStack(spacing: 6) {
                ForEach(names, id: \.self) { n in
                    HStack {
                        Text(DataVocab.exercise(n)).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer()
                        if let s = store.lastSet(n) {
                            let w = s.w.isEmpty ? "0" : WU.displayString(fromStoredKg: s.w)
                            let r = s.r.isEmpty ? "0" : s.r
                            Text("Last \(w)\(WU.s) × \(r)").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Not trained yet").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                }
            }
        }
    }

    // MARK: 训练日志（替换原来的“我的训练”）
    private var historySection: some View {
        HomeLog { w in editing = w }
    }

    private func matches(_ w: Workout, _ q: String) -> Bool {
        let hay = ([w.date, Day.label(w.date), w.title, w.note]
            + w.parts + w.parts.map(DataVocab.part)
            + w.exercises.map(\.name) + w.exercises.map(\.displayName)).joined(separator: " ").lowercased()
        return q.lowercased().split(separator: " ").allSatisfy { hay.contains($0) }
    }
}

// 每个部位多久没练：小圆点 + 文字，自动换行
struct FlowRow: View {
    let items: [(String, String)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(items, id: \.0) { p, t in
                HStack(spacing: 5) {
                    Circle().fill(Parts.color(p)).frame(width: 7, height: 7)
                    Text("\(DataVocab.part(p)) \(t)").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
        }
    }
}

// 按下去缩一下
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// 改首页标题 + 选后面的小动画
struct TitleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("brandTitle") private var brandTitle = ""
    @AppStorage("brandEmo") private var brandEmo = ""
    @State private var t = ""
    @State private var emo = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 6) {
                        if t.trimmingCharacters(in: .whitespaces).isEmpty { XLogo() } else { Text(t).font(.system(size: 30, weight: .heavy)) }
                        if !emo.isEmpty { BadgeView(id: emo, size: 24) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                }
                Section("Title") {
                    TextField("Leave blank for X TRAINING", text: $t)
                }
                Section("Title Badge Animation") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                        Button { emo = "" } label: { cell(Text("Off").font(.headline).foregroundStyle(.secondary), String(localized: "None"), emo.isEmpty) }
                            .buttonStyle(.plain)
                        ForEach(Badges.all) { b in
                            Button { emo = b.id; Haptic.tap() } label: { cell(BadgeView(id: b.id, size: 26), b.label, emo == b.id) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("Home Title").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        brandTitle = String(t.trimmingCharacters(in: .whitespaces).prefix(16)); brandEmo = emo; dismiss()
                    }.bold()
                }
            }
            .onAppear { t = brandTitle; emo = brandEmo }
        }
    }

    private func cell<V: View>(_ v: V, _ label: String, _ on: Bool) -> some View {
        VStack(spacing: 4) {
            v.frame(height: 32)
            Text(label).font(.caption2).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(RoundedRectangle(cornerRadius: 12).fill(on ? Brand.pink.opacity(0.15) : Color(.tertiarySystemFill)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Brand.pink : .clear, lineWidth: 2))
    }
}
