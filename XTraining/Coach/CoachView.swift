import SafariServices
import SwiftUI
import WebKit

// MARK: - 兼容 #81 演示数据引用的消息类型（实际主线程已由 CoachThreadStore 持久化管理）

struct CoachMsg: Identifiable, Equatable {
    let id = UUID()
    var role: String
    var content: String
    var hits: [CoachHit] = []
    var actions: [CoachAction] = []
    var actionStates: [CoachActionState] = []
    var quickReplies: [String] = []
    var cards: [CoachCardRequest] = []
    var jumps: [CoachJumpTarget] = []
    var failed = false
}

@MainActor
final class CoachChat: ObservableObject {
    static let shared = CoachChat()
    @Published var msgs: [CoachMsg] = []
    @Published var busy = false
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

/// 恢复分圆环（用于晨报卡与首页今日处方卡顶部）
struct CoachRecoveryRing: View {
    let score: Int
    let colorName: String
    var size: CGFloat = 52
    var lineWidth: CGFloat = 4.5
    var fontSize: CGFloat = 17

    private var ringColor: Color {
        switch colorName {
        case "green": return ProgressColor.up
        case "orange": return Color(.systemOrange)
        case "red": return ProgressColor.down
        default: return .secondary
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(100, score))) / 100.0)
                .stroke(ringColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)")
                .font(.system(size: fontSize, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 演示数据构建（用于 PR 截图与 UI 验收，精确对应效果图 F / G / E）

@MainActor
enum CoachV2DemoSeeder {
    static func seedMemoryItems() {
        let now = Date()
        let items: [CoachMemoryItem] = AppLang.isChinese ? [
            CoachMemoryItem(text: "目标：增肌到 80kg", kind: .goal, createdAt: now, lastUsedAt: now),
            CoachMemoryItem(text: "右肩不适，避开过头推", kind: .body, createdAt: now, lastUsedAt: now),
            CoachMemoryItem(text: "喝牛奶胀气，用无乳糖蛋白粉", kind: .diet, createdAt: now, lastUsedAt: now),
            CoachMemoryItem(text: "周三加班，不安排训练", kind: .schedule, createdAt: now, lastUsedAt: now),
        ] : [
            CoachMemoryItem(text: "Goal: Lean bulk to 80kg", kind: .goal, createdAt: now, lastUsedAt: now),
            CoachMemoryItem(text: "Right shoulder discomfort — avoid overhead press", kind: .body, createdAt: now, lastUsedAt: now),
            CoachMemoryItem(text: "Bloated from milk — use lactose-free whey", kind: .diet, createdAt: now, lastUsedAt: now),
            CoachMemoryItem(text: "Busy Wednesdays — no workouts scheduled", kind: .schedule, createdAt: now, lastUsedAt: now),
        ]
        CoachMemoryStore.shared.replaceAllForDemo(items)
    }

    static func seedMorningThread() {
        seedMemoryItems()
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 7
        comps.minute = 30
        let morningDate = Calendar.current.date(from: comps) ?? Date()

        let approvalID = UUID()
        let approval = CoachApproval(
            id: approvalID,
            kind: .editTemplate,
            summary: AppLang.isChinese ? "胸每周只有 8 组，周四加一节胸：" : "Chest is only 8 sets/week—add a chest session on Thu:",
            beforeText: AppLang.isChinese ? "周四 · 有氧 30 分钟" : "Thu · Cardio 30 min",
            afterText: AppLang.isChinese ? "周四 · 上斜卧推 4 组 + 夹胸 3 组 + 有氧 15 分钟" : "Thu · Incline Press 4× + Fly 3× + Cardio 15m",
            payload: CoachApprovalPayload(editDays: [
                CoachTemplateDayEdit(day: "thu", title: "周四 · 胸", exercises: [
                    CoachTemplateExerciseSpec(name: "上斜卧推", sets: 4, reps: "8-10"),
                    CoachTemplateExerciseSpec(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
                ])
            ]),
            status: .pending,
            createdAt: morningDate
        )

        let brief = CoachBrief(
            date: Day.today,
            headerLine: AppLang.isChinese ? "晨报 · 周一 · 腿日 2/4" : "Morning Brief · Mon · Legs 2/4",
            recoveryScore: 61,
            recoveryColor: "orange",
            recoveryLevel: CoachRecoveryLevel.fair.rawValue,
            recoverySubtitle: AppLang.isChinese ? "睡眠 5h12 · HRV 比平时低 18%" : "Sleep 5h12 · HRV 18% below avg",
            todos: [
                CoachBriefTodo(id: "workout", title: AppLang.isChinese ? "训练" : "Workout", valueText: AppLang.isChinese ? "0/4 动作" : "0/4 ex", progress: 0, isAccent: false),
                CoachBriefTodo(id: "protein", title: AppLang.isChinese ? "蛋白质" : "Protein", valueText: "42/150g", progress: 42.0 / 150.0, isAccent: true),
                CoachBriefTodo(id: "supplements", title: AppLang.isChinese ? "补剂" : "Supplements", valueText: "2/4", progress: 0.5, isAccent: true),
            ],
            alerts: [
                CoachBriefAlert(id: "p", dot: .pink, text: AppLang.isChinese ? "这周蛋白质 4 天没达标，平均差 35g" : "Protein missed target 4d this week (avg -35g)"),
                CoachBriefAlert(id: "b", dot: .green, text: AppLang.isChinese ? "卧推 8 周没涨，我想调一下你的计划 ↓" : "Bench stalled 8w — let me adjust your plan ↓", linkedApprovalID: approvalID),
            ],
            aiTitle: AppLang.isChinese ? "恢复一般，今天练腿不冲重量" : "Fair recovery—keep leg day controlled",
            fallbackTitle: AppLang.isChinese ? "今天练腿，深蹲减 5kg。还有 2 件事。" : "Leg day today, squat -5kg. 2 more notes.",
            generatedApproval: approval
        )

        CoachThreadStore.shared.replaceAllForDemo([
            .dayDivider(id: UUID(), date: morningDate),
            .brief(id: UUID(), brief: brief, createdAt: morningDate),
            .approval(id: UUID(), approval: approval, createdAt: morningDate),
        ])
    }

    static func seedDayChatThread() {
        seedMemoryItems()
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = 12
        comps.minute = 40
        let noonDate = Calendar.current.date(from: comps) ?? Date()

        let mealItems = [
            CoachMealItem(name: AppLang.isChinese ? "牛肉面" : "Beef Noodles", qty: AppLang.isChinese ? "1 碗" : "1 bowl", grams: 500, kcal: 560, protein: 28, carb: 75, fat: 15, isEstimated: true),
            CoachMealItem(name: AppLang.isChinese ? "水煮蛋" : "Boiled Eggs", qty: AppLang.isChinese ? "2 个" : "2 pcs", grams: 100, kcal: 140, protein: 12, carb: 1, fat: 10, isEstimated: false),
        ]

        let planTask = CoachTask(
            title: AppLang.isChinese ? "下周 4 天训练计划已排好" : "Next week's 4-day plan is ready",
            subtitle: AppLang.isChinese ? "周一腿 · 周二胸 · 周四背 · 周六肩臂" : "Mon Legs · Tue Chest · Thu Back · Sat Shoulders/Arms",
            status: .completed,
            spec: CoachPlanWeekSpec(days: 4, avoid: ["wed"]),
            plannedDays: [
                CoachPlannedDay(day: "mon", label: AppLang.isChinese ? "周一腿" : "Mon Legs", exercises: [
                    CoachTemplateExerciseSpec(name: "深蹲", sets: 4, reps: "6-8"),
                    CoachTemplateExerciseSpec(name: "罗马尼亚硬拉", sets: 3, reps: "8-10"),
                    CoachTemplateExerciseSpec(name: "腿举", sets: 3, reps: "10-12"),
                ]),
                CoachPlannedDay(day: "tue", label: AppLang.isChinese ? "周二胸" : "Tue Chest", exercises: [
                    CoachTemplateExerciseSpec(name: "卧推", sets: 4, reps: "6-8"),
                    CoachTemplateExerciseSpec(name: "上斜卧推", sets: 3, reps: "8-10"),
                    CoachTemplateExerciseSpec(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
                ]),
                CoachPlannedDay(day: "thu", label: AppLang.isChinese ? "周四背" : "Thu Back", exercises: [
                    CoachTemplateExerciseSpec(name: "引体向上", sets: 4, reps: "6-10"),
                    CoachTemplateExerciseSpec(name: "杠铃划船", sets: 4, reps: "8-10"),
                    CoachTemplateExerciseSpec(name: "高位下拉", sets: 3, reps: "10-12"),
                ]),
                CoachPlannedDay(day: "sat", label: AppLang.isChinese ? "周六肩臂" : "Sat Shoulders & Arms", exercises: [
                    CoachTemplateExerciseSpec(name: "侧平举", sets: 4, reps: "12-15"),
                    CoachTemplateExerciseSpec(name: "反向飞鸟", sets: 3, reps: "15"),
                    CoachTemplateExerciseSpec(name: "二头弯举", sets: 3, reps: "10-12"),
                    CoachTemplateExerciseSpec(name: "三头下压", sets: 3, reps: "10-12"),
                ]),
            ],
            createdAt: noonDate
        )

        CoachThreadStore.shared.replaceAllForDemo([
            .dayDivider(id: UUID(), date: noonDate),
            .user(id: UUID(), text: AppLang.isChinese ? "中午吃了一碗牛肉面加两个鸡蛋" : "I had a bowl of beef noodles and two eggs for lunch", createdAt: noonDate),
            .action(id: UUID(), action: .logMeal(meal: .lunch, items: mealItems), state: .pending, createdAt: noonDate),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "记好了。今天还差 **68g 蛋白**，练完腿晚饭来 200g 鸡胸或两勺蛋白粉。你喝牛奶胀气，**蛋白粉选无乳糖的**。"
                    : "Logged. You're **68g short on protein** today—have 200g chicken breast or 2 scoops of whey after legs. Since milk causes bloating, go with **lactose-free whey**.",
                usedMemory: [AppLang.isChinese ? "喝牛奶胀气" : "Bloated from milk"],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [],
                failed: false,
                createdAt: noonDate
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "帮我把下周四天的计划排一下，周三加班" : "Plan a 4-day split for next week—I work late Wednesday", createdAt: noonDate),
            .task(id: UUID(), task: planTask, createdAt: noonDate),
        ])
    }

    static func seedWebSearchThread() {
        let now = Date()
        let searchingID = UUID()
        let sampleSources: [CoachWebSource] = [
            CoachWebSource(url: "https://pubmed.ncbi.nlm.nih.gov/creatine-2026", title: "Creatine Monohydrate & Cognitive Performance 2026 Review", site: "PubMed"),
            CoachWebSource(url: "https://jissn.biomedcentral.com/creatine-2026", title: "ISSN Position Stand Update on Creatine", site: "JISSN"),
            CoachWebSource(url: "https://examine.com/supplements/creatine/", title: "Creatine Evidence Summary", site: "Examine"),
        ]
        CoachThreadStore.shared.replaceAllForDemo([
            .dayDivider(id: UUID(), date: now),
            .user(id: UUID(), text: AppLang.isChinese ? "2026 年肌酸有什么新研究？" : "Any new creatine research in 2026?", createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "结合 PubMed 和 JISSN 的最新综述，**一水肌酸**依然是证据最硬的补剂：\n- **力量与增肌**：每天 **3–5g** 持续补充即可，不需要冲击期；训练后配碳水蛋白吸收略优。\n- **睡眠不足时的认知保护**：2025–2026 多项临床试验发现，熬夜或睡眠受限时单次高剂量（0.2–0.35g/kg）可显著减缓反应速度与工作记忆下降。\n- **安全性**：健康人群长期服用不伤肾，血肌酐略升多为代谢产物假象。"
                    : "Based on recent PubMed and JISSN reviews, **creatine monohydrate** remains the gold standard:\n- **Strength & hypertrophy**: **3–5g/day** consistently works without a loading phase.\n- **Sleep-deprivation cognition**: Recent 2025–2026 trials show higher acute doses help preserve processing speed under sleep loss.\n- **Safety**: Long-term use is well-tolerated in healthy adults.",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [.supplements],
                sources: sampleSources,
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [],
                failed: false,
                createdAt: now
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "今年奥赛古典健体体重上限改了吗？" : "Did Classic Physique weight caps change this year?", createdAt: now),
            .assistant(
                id: searchingID,
                text: "",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [],
                failed: false,
                createdAt: now
            ),
        ])
        CoachThreadStore.shared.activeAssistantID = searchingID
        CoachThreadStore.shared.queryStatusText = nil
        CoachThreadStore.shared.webStatusText = AppLang.isChinese
            ? "正在搜索：2026 IFBB Classic Physique weight limits"
            : "Searching: 2026 IFBB Classic Physique weight limits"
    }

    static func demoPrepPlan() -> PrepPlan {
        PrepPlan(days: [
            PrepDay(name: AppLang.isChinese ? "腿日" : "Leg Day", exercises: [
                PrepEx(name: "深蹲", sets: 4, reps: "6-8"),
                PrepEx(name: "罗马尼亚硬拉", sets: 3, reps: "8-10"),
                PrepEx(name: "腿举", sets: 3, reps: "10-12"),
                PrepEx(name: "腿弯举", sets: 3, reps: "12-15"),
                PrepEx(name: "快走", sets: 1, reps: "25 min"),
            ])
        ], next: 0)
    }

    static func demoProgressWorkouts(today: String = Day.today) -> [Workout] {
        var list: [Workout] = []
        for wk in 0..<26 {
            let d = Day.add(today, -(25 - wk) * 7)
            var w = Workout()
            w.date = d
            w.parts = ["腿"]
            let squatW = 90.0 + Double(wk) * 0.75
            let rdlW = 75.0 + (wk >= 18 ? 0.0 : Double(wk) * 0.4)
            let lpW = 150.0 - (wk >= 22 ? 5.0 : 0.0) + Double(min(wk, 21)) * 0.5
            w.exercises = [
                Exercise(name: "深蹲", sets: [SetRow(w: WU.storeKgString(squatW), r: "6")]),
                Exercise(name: "罗马尼亚硬拉", sets: [SetRow(w: WU.storeKgString(rdlW), r: "8")]),
                Exercise(name: "腿举", sets: [SetRow(w: WU.storeKgString(lpW), r: "10")]),
                Exercise(name: "快走", sets: [SetRow(min: "\(20 + (wk % 4) * 5)")]),
            ]
            list.append(w)
        }
        return list
    }

    static func seedV3TemplateProgressThread() {
        let now = Date()
        CoachThreadStore.shared.replaceAllForDemo([
            .dayDivider(id: UUID(), date: now),
            .user(id: UUID(), text: AppLang.isChinese ? "看看我腿日各个动作的进步" : "Show me my progress for every exercise on leg day", createdAt: now),
            .card(id: UUID(), card: .templateProgress(day: "day1"), createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "过去半年里**深蹲**稳步上涨，近 4 周估算 1RM 涨了 **3.6 kg**；**罗马尼亚硬拉**最近持平，下周可以试着把顶组加 2.5 kg。**腿弯举**目前还没有记录。"
                    : "Over the past 6 months your **Squat** climbed steadily (**+3.6 kg** e1RM in 4w). **Romanian Deadlift** held steady and is ready for +2.5 kg next session. **Leg Curl** hasn't been logged yet.",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [.template, .exerciseHistory(exercise: "深蹲", from: nil, to: nil)],
                failed: false,
                createdAt: now
            ),
        ])
    }

    static func seedV3QueryThread() {
        let now = Date()
        let activeID = UUID()
        CoachThreadStore.shared.replaceAllForDemo([
            .dayDivider(id: UUID(), date: now),
            .user(id: UUID(), text: AppLang.isChinese ? "我这个月蛋白平均吃够了吗？" : "Did I hit my average protein target this month?", createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "翻了你 **12 月 1 日 – 12 月 20 日** 的记录（共记了 17 天）：\n- 日均蛋白 **132.4g**（约 **1.76 g/kg**），目标 150g，平均每天差 17.6g\n- 达到目标 90%（135g）以上的有 **9 天**，其余 8 天集中在晚饭偏少\n- 你最常吃的是鸡胸肉、水煮蛋和牛肉面，晚饭加一勺无乳糖蛋白粉就能拉满。"
                    : "Checked your logs from **Dec 1 – Dec 20** (17 logged days):\n- Daily avg protein **132.4g** (**1.76 g/kg**) vs 150g target (-17.6g/day)\n- Hit ≥90% target on **9 days**; the other 8 days fell short at dinner\n- Adding one scoop of lactose-free whey after dinner closes the gap.",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [.diet, .dietGoal],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [.dietStats(from: "2026-12-01", to: "2026-12-20")],
                failed: false,
                createdAt: now
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "那我上周二具体吃了啥？" : "What exactly did I eat last Tuesday?", createdAt: now),
            .assistant(
                id: activeID,
                text: "",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [],
                failed: false,
                createdAt: now
            ),
        ])
        CoachThreadStore.shared.activeAssistantID = activeID
        CoachThreadStore.shared.webStatusText = nil
        CoachThreadStore.shared.queryStatusText = AppLang.isChinese
            ? "正在翻你 12/15–12/15 的饮食记录…"
            : "Checking your diet logs (12/15–12/15)…"
    }

    static func seedSmartDemoThread() {
        let now = Date()
        CoachThreadStore.shared.replaceAllForDemo([
            .dayDivider(id: UUID(), date: now),
            .notice(
                id: UUID(),
                text: AppLang.isChinese
                    ? "已经把模型换成 deepseek-flash，回答会更准"
                    : "Switched model to deepseek-flash for more accurate replies.",
                createdAt: now
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "上周练了几次腿" : "How many times did I train legs last week?", createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "上周（12/14–12/20）一共练了 **2 次腿**：\n- **12/15 周二**：深蹲 115kg×6、罗马尼亚硬拉 90kg×8、腿举 180kg×10\n- **12/19 周六**：深蹲 117.5kg×6、腿弯举 45kg×12\n频率很稳，间隔 4 天恢复也够。"
                    : "You trained legs **2 times** last week (Dec 14–20): **Tue Dec 15** (Squat 115kg×6) and **Sat Dec 19** (Squat 117.5kg×6).",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [.workoutLog(from: "2026-12-14", to: "2026-12-20", exercise: nil)],
                failed: false,
                createdAt: now
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "卧推咋还不涨" : "Why isn't my bench press going up?", createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "看了你 **11/16–12/20** 的卧推记录：估算 1RM 连续 **4 周卡在 102.5kg**（85kg×6 上不去），周有效组数只有 6 组偏少。下周顶组先试 **87.5kg×4**，再补 2 组 **77.5kg×8** 把总量拉起来。"
                    : "From **Nov 16–Dec 20**, your bench e1RM held at **102.5kg for 4 weeks** with only 6 weekly sets. Try a top set of **87.5kg×4** plus two back-off sets at **77.5kg×8**.",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [.exerciseHistory(exercise: "卧推", from: nil, to: nil)],
                failed: false,
                createdAt: now
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "那深蹲呢" : "What about squat?", createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "深蹲倒是一直在涨！同期（11/16–12/20）估算 1RM 从 **131kg 涨到 138.5kg（+7.5kg）**，照现在每周加 2.5kg 的节奏继续稳推就行。"
                    : "Squat is climbing fast: e1RM went from **131kg to 138.5kg (+7.5kg)** over Nov 16–Dec 20. Keep progressing +2.5kg per week.",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [.exerciseHistory(exercise: "深蹲", from: "2026-11-16", to: "2026-12-20")],
                failed: false,
                createdAt: now
            ),
            .user(id: UUID(), text: AppLang.isChinese ? "今天吃得咋样" : "How's my diet today?", createdAt: now),
            .assistant(
                id: UUID(),
                text: AppLang.isChinese
                    ? "今天（12/21）目前吃了 **1620 kcal**，蛋白 **92g**，离 150g 目标还差 **58g**。晚饭来一份 200g 鸡胸肉或两勺无乳糖蛋白粉就差不多齐了。"
                    : "Today (Dec 21) you're at **1,620 kcal** and **92g protein**—**58g short** of your 150g target. Add 200g chicken breast or 2 scoops of whey at dinner.",
                usedMemory: [],
                savedMemories: [],
                hits: [],
                quickReplies: [],
                jumps: [.diet],
                sources: [],
                searchSuggestionsHTML: nil,
                rawTransportData: nil,
                fellBackOffline: false,
                queries: [.dietLog(from: "2026-12-21", to: "2026-12-21")],
                failed: false,
                createdAt: now
            ),
        ])
        CoachThreadStore.shared.activeAssistantID = nil
        CoachThreadStore.shared.webStatusText = nil
        CoachThreadStore.shared.queryStatusText = nil
    }
}

// MARK: - 主对话页：Duet 式一条主线程（晨报 + 确认卡 + 无气泡回答 + 记忆 + 后台任务）

struct CoachView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var current: Workout? = nil
    var initialPrompt: String? = nil
    var viewingContext: String? = nil
    var scrollToApprovalID: UUID? = nil
    var autoWeeklyReview: Bool = false
    var initialTemplateProgressDay: String? = nil
    var demoVariant: String? = nil

    @ObservedObject private var thread = CoachThreadStore.shared
    @ObservedObject private var memoryStore = CoachMemoryStore.shared
    @ObservedObject private var bus = PetBus.shared
    @ObservedObject private var voice = CoachVoiceManager.shared
    @AppStorage("xt.coach.useData") private var useData = true

    @State private var text = ""
    @State private var didBootstrap = false
    @State private var showSettings = false
    @State private var showData = false
    @State private var showMemorySheet = false
    @State private var memorySheetHighlightID: UUID? = nil
    @State private var memorySheetScrollToNotify = false
    @State private var inspectingTask: CoachTask? = nil
    @State private var showPrep = false
    @State private var showDiet = false
    @State private var showDietGoal = false
    @State private var showSleep = false
    @State private var showSupplements = false
    @State private var showProgressPart: StrID? = nil
    @State private var showProgressAll = false
    @State private var showTodayWorkout: Workout? = nil
    @State private var safariURL: CoachIdentURL? = nil
    @State private var hasKey = CoachConfig.hasKey
    @State private var liveCtx = CoachContext()
    @State private var showHealthConsentAlert = false
    @State private var pendingQuestion: String? = nil
    @State private var showAIConsentAlert = false
    @State private var isHoldingMic = false
    @GestureState private var micPressed = false
    @State private var scrollRequestID: UUID? = nil
    @FocusState private var focused: Bool

    private var dark: Bool { colorScheme == .dark }
    private var chatPetState: PetState { bus.state == .lying ? .idle : bus.state }

    private var starterPrompts: [String] {
        if AppLang.isChinese {
            return [
                "中午吃了一碗牛肉面加两个鸡蛋",
                "帮我把下周四天的计划排一下，周三加班",
                "我今天该练多重",
            ]
        }
        return [
            String(localized: "I had a bowl of beef noodles and two eggs for lunch"),
            String(localized: "Plan a 4-day split for next week—I work late Wednesday"),
            String(localized: "What weights should I lift today?"),
        ]
    }

    private var userBubbleFill: Color {
        dark ? Color(hex: 0x2A181F) : Theme.accent.opacity(0.14)
    }

    private var cardFill: Color {
        dark ? Color(hex: 0x161618) : Color(hex: 0xF3F3F6)
    }

    private var subTileFill: Color {
        dark ? Color(hex: 0x050507) : Color.white
    }

    private var pinkActionFill: Color {
        dark ? Theme.accent.opacity(0.24) : Theme.accent.opacity(0.14)
    }

    private var pendingApprovalItems: [(itemID: UUID, approval: CoachApproval)] {
        thread.items.compactMap { item in
            if case .approval(let id, let ap, _) = item, ap.status == .pending {
                return (id, ap)
            }
            return nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    // 未处理的「需要你确认」细横幅（演示模式朝报图不重叠顶部）
                    if !pendingApprovalItems.isEmpty && demoVariant != "morning" {
                        pendingApprovalBanner(count: pendingApprovalItems.count) {
                            if let first = pendingApprovalItems.first {
                                Haptic.tap()
                                withAnimation(.snappy) {
                                    proxy.scrollTo(first.itemID, anchor: .center)
                                }
                            }
                        }
                    }

                    ScrollView {
                        VStack(spacing: 14) {
                            if !hasKey && !DemoMode.active { keyCard }
                            if thread.items.isEmpty {
                                welcome
                            } else {
                                ForEach(thread.items) { item in
                                    threadRow(item, scrollProxy: proxy)
                                        .id(item.id)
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
                    .simultaneousGesture(TapGesture().onEnded { voice.stopSpeaking() })
                    .onChange(of: thread.items.count) { _, _ in
                        guard !DemoMode.active else { return }
                        withAnimation(.snappy) { proxy.scrollTo("end", anchor: .bottom) }
                    }
                    .onChange(of: scrollRequestID) { _, target in
                        guard let target else { return }
                        withAnimation(.snappy) { proxy.scrollTo(target, anchor: .center) }
                        scrollRequestID = nil
                    }
                    .task {
                        await bootstrapIfNeeded(proxy: proxy)
                    }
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
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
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
                        Button {
                            memorySheetHighlightID = nil
                            memorySheetScrollToNotify = false
                            showMemorySheet = true
                        } label: {
                            Label(
                                AppLang.isChinese ? "大队长记得" : String(localized: "Coach Remembers"),
                                systemImage: "brain.head.profile"
                            )
                        }
                        Button {
                            memorySheetHighlightID = nil
                            memorySheetScrollToNotify = true
                            showMemorySheet = true
                        } label: {
                            Label(
                                AppLang.isChinese ? "提醒设置" : String(localized: "Reminders"),
                                systemImage: "bell.badge"
                            )
                        }
                        Button { showData = true } label: {
                            Label(
                                AppLang.isChinese ? "能看到的数据" : String(localized: "Included Training Data"),
                                systemImage: "slider.horizontal.3"
                            )
                        }
                        Button { showSettings = true } label: {
                            Label(
                                AppLang.isChinese ? "服务商设置" : String(localized: "Coach Settings"),
                                systemImage: "key.fill"
                            )
                        }
                        if !thread.items.isEmpty {
                            Divider()
                            Button(role: .destructive) { thread.clear() } label: {
                                Label(String(localized: "Clear Chat"), systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: { hasKey = CoachConfig.hasKey }) {
                CoachSettingsView()
            }
            .sheet(isPresented: $showMemorySheet, onDismiss: {
                Task { await refreshContext() }
            }) {
                CoachMemoryAndNotifyView(
                    highlightMemoryID: memorySheetHighlightID,
                    scrollToNotifySection: memorySheetScrollToNotify
                )
            }
            .sheet(item: $inspectingTask) { task in
                CoachPlanDetailSheet(task: task) {
                    inspectingTask = nil
                    if let itemID = thread.items.first(where: {
                        if case .task(_, let t, _) = $0 { return t.id == task.id }
                        return false
                    })?.id {
                        _ = thread.insertApprovalForCompletedTask(taskItemID: itemID)
                    }
                }
            }
            .sheet(isPresented: $showData, onDismiss: {
                Task { await refreshContext() }
            }) {
                CoachDataSheet(snapshot: liveCtx.snapshot ?? CoachSnapshot.collectSync(store: store, current: current))
            }
            .sheet(isPresented: $showPrep) {
                PrepView()
            }
            .sheet(isPresented: $showDiet) {
                NavigationStack { DietView(initialTab: 0) }
                .toggleStyle(GreenSwitch())
            }
            .sheet(isPresented: $showDietGoal) {
                NavigationStack { DietGoalView() }
                .toggleStyle(GreenSwitch())
            }
            .sheet(isPresented: $showSleep) {
                NavigationStack { SleepDetailView() }
                .toggleStyle(GreenSwitch())
            }
            .sheet(isPresented: $showSupplements) {
                NavigationStack { SupplementsCabinetView() }
                .toggleStyle(GreenSwitch())
            }
            .sheet(item: $showProgressPart) { item in
                NavigationStack { PartProgressDetailView(part: item.id) }
                .toggleStyle(GreenSwitch())
            }
            .sheet(isPresented: $showProgressAll) {
                ProgressPage(embedded: true)
            }
            .sheet(item: $showTodayWorkout) { w in
                EntryView(workout: w)
            }
            .sheet(item: $safariURL) { item in
                CoachSafariView(url: item.url)
                    .ignoresSafeArea()
            }
            .onDisappear {
                voice.stopSpeaking()
                isHoldingMic = false
                voice.abortRecording()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                isHoldingMic = false
                voice.abortRecording()
            }
            // 按住说话时往下拖，不能把页面拖走
            .interactiveDismissDisabled(voice.state != .idle)
            .alert(
                AppLang.isChinese ? "把数据发给 \(CoachConfig.load().provider.short)？" : String(localized: "Send data to \(CoachConfig.load().provider.short)?"),
                isPresented: $showAIConsentAlert
            ) {
                Button(AppLang.isChinese ? "同意" : String(localized: "Allow")) {
                    CoachPrivacy.grantAIConsent(CoachConfig.load())
                    guard let q = pendingQuestion else { return }
                    pendingQuestion = nil
                    // 等这个弹窗收起来，后面可能还要问健康数据
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { send(q) }
                }
                Button("Cancel", role: .cancel) { pendingQuestion = nil }
            } message: {
                Text(
                    AppLang.isChinese
                        ? "你的问题，和你在大队长里打开的数据分组（训练、饮食、体重、补剂、体检等），会直接发给你选的 AI 服务商来回答，不经过我们的服务器。数据分组随时可以关。"
                        : String(localized: "Your questions and the data groups you turn on in Coach (such as workouts, diet, body weight, supplements and lab results) go directly to your chosen AI provider to answer you. They don't pass through our servers. You can turn data groups off anytime.")
                )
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
        }
        .toggleStyle(GreenSwitch())
    }

    // MARK: - 首次进入初始化（晨报 + 滚到指定卡片或最新一条 + 恢复暂停任务）

    private func bootstrapIfNeeded(proxy: ScrollViewProxy) async {
        guard !didBootstrap else { return }
        didBootstrap = true
        DispatchQueue.global(qos: .utility).async { CoachKB.shared.load() }
        memoryStore.migrateInjuryIfNeeded()
        await refreshContext()

        if DemoMode.active {
            if demoVariant == "morning" {
                CoachV2DemoSeeder.seedMorningThread()
            } else if demoVariant == "web-chat" {
                CoachV2DemoSeeder.seedWebSearchThread()
            } else if demoVariant == "v3-progress" {
                CoachV2DemoSeeder.seedV3TemplateProgressThread()
            } else if demoVariant == "v3-query" {
                CoachV2DemoSeeder.seedV3QueryThread()
            } else if demoVariant == "smart-chat" {
                CoachV2DemoSeeder.seedSmartDemoThread()
            } else {
                CoachV2DemoSeeder.seedDayChatThread()
            }
            return
        }

        if let snap = liveCtx.snapshot {
            _ = thread.ensureTodayBrief(snapshot: snap)
        }
        _ = thread.migrateLegacyModelIfNeeded()
        thread.resumePausedTasksIfNeeded(store: store)

        if let tplDay = initialTemplateProgressDay {
            let cardID = thread.insertTemplateProgressCard(day: tplDay)
            try? await Task.sleep(nanoseconds: 60_000_000)
            withAnimation(.snappy) { proxy.scrollTo(cardID, anchor: .center) }
            return
        }

        // 自动滚动：指定待确认卡优先，否则滚到最新一条
        try? await Task.sleep(nanoseconds: 60_000_000)
        if let targetApprovalID = scrollToApprovalID,
           let itemID = thread.itemID(forApprovalID: targetApprovalID) {
            withAnimation(.snappy) { proxy.scrollTo(itemID, anchor: .center) }
        } else {
            proxy.scrollTo("end", anchor: .bottom)
        }

        if let preset = initialPrompt, !preset.isEmpty {
            text = preset
        } else if autoWeeklyReview && hasKey {
            let prompt = AppLang.isChinese
                ? "帮我复盘一下本周的训练、饮食和恢复情况，并给出下周重点建议。"
                : "Review my training, diet, and recovery for this week and suggest priorities for next week."
            send(prompt)
        }

        Task {
            await thread.populateTodayBriefTitleIfNeeded()
        }
    }

    private func refreshContext() async {
        liveCtx = await CoachContext.buildAsync(store: store, current: current, viewingContext: viewingContext)
    }

    // MARK: - 待确认横幅

    private func pendingApprovalBanner(count: Int, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 7, height: 7)
                Text(
                    AppLang.isChinese
                        ? "有 \(count) 件事等你确认"
                        : String(localized: "\(count) pending confirmation")
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                Spacer()
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent.opacity(0.85))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(pinkActionFill)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 单条线程元素渲染

    @ViewBuilder
    private func threadRow(_ item: CoachItem, scrollProxy: ScrollViewProxy) -> some View {
        switch item {
        case .dayDivider(_, let date):
            Text(formatDayDivider(date))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)

        case .notice(_, let text, _):
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)

        case .user(_, let content, _):
            HStack {
                Spacer(minLength: 60)
                Text(content)
                    .font(.system(size: 16))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(userBubbleFill)
                    )
            }

        case .assistant(let itemID, let content, let usedMemory, let savedMemories, let hits, let quickReplies, let jumps, let sources, let sugHTML, _, let fellBackOffline, _, let failed, _):
            assistantBlock(
                itemID: itemID,
                content: content,
                usedMemory: usedMemory,
                savedMemories: savedMemories,
                hits: hits,
                quickReplies: quickReplies,
                jumps: jumps,
                sources: sources,
                searchSuggestionsHTML: sugHTML,
                fellBackOffline: fellBackOffline,
                failed: failed
            )

        case .brief(_, let brief, _):
            briefCard(brief, scrollProxy: scrollProxy)

        case .approval(let itemID, let approval, _):
            approvalCard(approval, itemID: itemID)

        case .task(let itemID, let task, _):
            taskCard(task, itemID: itemID)

        case .action(let itemID, let action, let state, _):
            actionCard(action, state: state, itemID: itemID)

        case .card(_, let cardReq, _):
            if case .templateProgress(let dayHint) = cardReq {
                let plan = demoVariant == "v3-progress" ? CoachV2DemoSeeder.demoPrepPlan() : PrepStore.shared.plan
                let allWorkouts = demoVariant == "v3-progress" ? CoachV2DemoSeeder.demoProgressWorkouts() : store.workouts
                if let resolved = CoachAction.resolveTemplateProgress(
                    dayHint: dayHint,
                    prepPlan: plan,
                    workouts: allWorkouts,
                    today: Day.today
                ) {
                    embeddedDataCard(resolved)
                }
            } else if let snap = liveCtx.snapshot, let resolved = CoachAction.resolveCard(cardReq, snapshot: snap) {
                embeddedDataCard(resolved)
            }
        }
    }

    // MARK: - 晨报卡（对照效果图 F 上半）

    @ViewBuilder
    private func briefCard(_ brief: CoachBrief, scrollProxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部：晨报 · 周一 · 腿日 2/4
            HStack {
                Text(brief.headerLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            // 恢复分圆环 + AI 标题 + 副标题
            HStack(alignment: .center, spacing: 14) {
                if let score = brief.recoveryScore {
                    CoachRecoveryRing(
                        score: score,
                        colorName: brief.recoveryColor,
                        size: 54,
                        lineWidth: 4.5,
                        fontSize: 18
                    )
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(brief.displayTitle)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(brief.recoverySubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }

            // 三件待办小格（按开关动态平分宽度）
            if !brief.todos.isEmpty {
                HStack(spacing: 8) {
                    ForEach(brief.todos) { todo in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(todo.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(todo.valueText)
                                .font(.system(size: 14, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.primary.opacity(dark ? 0.14 : 0.10))
                                    Capsule()
                                        .fill(todo.isAccent ? Theme.accent : Color.secondary.opacity(0.6))
                                        .frame(width: max(todo.progress > 0 ? 6 : 0, geo.size.width * CGFloat(min(1, max(0, todo.progress)))))
                                }
                            }
                            .frame(height: 3.5)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(subTileFill)
                        )
                    }
                }
            }

            // 2-3 条要注意的事
            if !brief.alerts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(brief.alerts.enumerated()), id: \.element.id) { idx, alert in
                        if idx > 0 {
                            Divider().opacity(0.6)
                        } else {
                            Divider().opacity(0.6)
                        }
                        Button {
                            if let aid = alert.linkedApprovalID, let itemID = thread.itemID(forApprovalID: aid) {
                                Haptic.tap()
                                withAnimation(.snappy) { scrollProxy.scrollTo(itemID, anchor: .center) }
                            }
                        } label: {
                            HStack(alignment: .center, spacing: 10) {
                                Circle()
                                    .fill(alertDotColor(alert.dot))
                                    .frame(width: 7, height: 7)
                                Text(alert.text)
                                    .font(.system(size: 14))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(alert.linkedApprovalID == nil)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(cardFill)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachBriefCard")
    }

    private func alertDotColor(_ dot: CoachBriefAlert.DotColor) -> Color {
        switch dot {
        case .red: return ProgressColor.down
        case .pink: return Theme.accent
        case .green: return ProgressColor.up
        case .orange: return Color(.systemOrange)
        case .gray: return .secondary
        }
    }

    // MARK: - 需要你确认卡（对照效果图 F 下半）

    @ViewBuilder
    private func approvalCard(_ approval: CoachApproval, itemID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AppLang.isChinese ? "需要你确认" : String(localized: "Needs Confirmation"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Spacer()
                Text(approval.kind.displayTitle())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }

            Text(approval.summary)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            // 改前 / 改后对比框
            VStack(alignment: .leading, spacing: 6) {
                Text(approval.beforeText)
                    .font(.system(size: 13))
                    .strikethrough(true, color: .secondary)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(approval.afterText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ProgressColor.up)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(dark ? Color.black.opacity(0.65) : Color.white)
            )

            // 底部按钮 / 状态
            switch approval.status {
            case .pending:
                HStack(spacing: 10) {
                    Button {
                        if thread.approve(itemID: itemID, store: store) {
                            Haptic.success()
                            Task { await refreshContext() }
                        }
                    } label: {
                        Text(AppLang.isChinese ? "同意" : String(localized: "Approve"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.accent)
                            )
                    }
                    .buttonStyle(PressScale())

                    Button {
                        thread.reject(itemID: itemID)
                        Haptic.tap()
                    } label: {
                        Text(AppLang.isChinese ? "先不改" : String(localized: "Not Now"))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(dark ? Color.white.opacity(0.10) : Color(.tertiarySystemFill))
                            )
                    }
                    .buttonStyle(PressScale())
                }

            case .approved:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(ProgressColor.up)
                    Text(AppLang.isChinese ? "已改好" : String(localized: "Applied"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    if approval.canUndo() {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Button {
                            if thread.undoApproval(itemID: itemID, store: store) {
                                Haptic.tap()
                                Task { await refreshContext() }
                            }
                        } label: {
                            Text(AppLang.isChinese ? "撤销" : String(localized: "Undo"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

            case .rejected:
                Text(AppLang.isChinese ? "先不改" : String(localized: "Skipped"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

            case .reverted:
                Text(AppLang.isChinese ? "已撤销" : String(localized: "Reverted"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.accent.opacity(dark ? 0.11 : 0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(dark ? 0.72 : 0.60), lineWidth: 1)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachApprovalCard")
    }

    // MARK: - 无气泡大队长回答（对照效果图 G 中间）

    @ViewBuilder
    private func assistantBlock(
        itemID: UUID,
        content: String,
        usedMemory: [String],
        savedMemories: [CoachMemoryChange],
        hits: [CoachHitRef],
        quickReplies: [String],
        jumps: [CoachJumpTarget],
        sources: [CoachWebSource],
        searchSuggestionsHTML: String?,
        fellBackOffline: Bool,
        failed: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // 左边小头像 + 「大队长」灰字
            HStack(spacing: 6) {
                CoachAvatarBadge(size: 20)
                Text(AppLang.isChinese ? "大队长" : String(localized: "Coach"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            // 查询期间或生成中联网搜索状态提示
            if thread.activeAssistantID == itemID, let qStatus = thread.queryStatusText, !qStatus.isEmpty {
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(qStatus)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(.vertical, 2)
            } else if thread.activeAssistantID == itemID, let wStatus = thread.webStatusText, !wStatus.isEmpty, content.isEmpty {
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(wStatus)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(.vertical, 2)
            } else if content.isEmpty {
                ProgressView()
                    .padding(.vertical, 4)
            }

            // 全宽正文排版（无气泡，支持 **加粗** 与 - 列表）
            if !content.isEmpty {
                coachMarkdownBody(content, failed: failed)
            }

            // 400 自动降级离线提示
            if fellBackOffline && !failed {
                Text(
                    AppLang.isChinese
                        ? "这个模型不支持联网，这次是离线回答"
                        : String(localized: "This model doesn't support web search—answered offline.")
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            // 联网来源小胶囊（最多 5 个，多了 +N，点击 SFSafariViewController 打开）
            if !sources.isEmpty && !failed {
                CoachWebSourcesBar(sources: sources, dark: dark) { url in
                    safariURL = CoachIdentURL(url: url)
                }
            }

            // Gemini Google Search Grounding 建议芯片（按条款原样展示）
            if let sugHTML = searchSuggestionsHTML, !sugHTML.isEmpty, !failed {
                CoachSearchSuggestionsWebView(html: sugHTML) { url in
                    safariURL = CoachIdentURL(url: url)
                }
            }

            // 用到了记忆（点进「大队长记得」对应那条）
            if !usedMemory.isEmpty && !failed {
                HStack(spacing: 4) {
                    Text(AppLang.isChinese ? "用到了记忆：" : String(localized: "Used memory:"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    ForEach(Array(usedMemory.enumerated()), id: \.offset) { idx, name in
                        if idx > 0 {
                            Text("·").font(.system(size: 12)).foregroundStyle(.tertiary)
                        }
                        Button {
                            Haptic.tap()
                            memorySheetHighlightID = memoryStore.findItem(matchingDisplayName: name)?.id
                            memorySheetScrollToNotify = false
                            showMemorySheet = true
                        } label: {
                            Text(name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 刚自动记住的条目 + 撤销
            ForEach(savedMemories) { change in
                HStack(spacing: 4) {
                    Text(
                        change.undone
                            ? (AppLang.isChinese ? "已撤销记忆：\(change.text)" : "Undid memory: \(change.text)")
                            : (AppLang.isChinese ? "记住了：\(change.text)" : "Remembered: \(change.text)")
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    if !change.undone {
                        Text("·").font(.system(size: 12)).foregroundStyle(.tertiary)
                        Button {
                            Haptic.tap()
                            thread.undoMemoryChange(assistantItemID: itemID, changeID: change.id)
                        } label: {
                            Text(AppLang.isChinese ? "撤销" : String(localized: "Undo"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 参考来源折叠（沿用 #81）
            if !hits.isEmpty && !failed && !content.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(hits) { h in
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
                            ? String(localized: "Referenced \(hits.count) quotes & studies")
                            : String(localized: "Referenced \(hits.count) studies & guidelines")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .tint(.secondary)
            }

            // 跳转胶囊（沿用 #81）
            if !jumps.isEmpty && !failed {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(jumps) { target in
                            Button {
                                handleJump(target, relatedExercise: nil)
                            } label: {
                                HStack(spacing: 3) {
                                    Text(target.title())
                                        .font(.system(size: 13, weight: .semibold))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background(Capsule().fill(pinkActionFill))
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                }
            }

            // 快捷建议按钮（沿用 #81）
            if !quickReplies.isEmpty && !failed {
                HStack(spacing: 10) {
                    ForEach(Array(quickReplies.enumerated()), id: \.offset) { idx, reply in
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    // 支持 **加粗** 与 - 列表的全宽 Markdown 排版
    @ViewBuilder
    private func coachMarkdownBody(_ raw: String, failed: Bool) -> some View {
        let lines = raw.components(separatedBy: "\n")
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    Color.clear.frame(height: 4)
                } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                    let body = String(trimmed.dropFirst(2))
                    HStack(alignment: .top, spacing: 7) {
                        Text("•")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(inlineMarkdown(body))
                            .font(.system(size: 16))
                            .lineSpacing(4)
                            .foregroundStyle(failed ? Color.red : Color.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, 4)
                } else {
                    Text(inlineMarkdown(line))
                        .font(.system(size: 16))
                        .lineSpacing(4)
                        .foregroundStyle(failed ? Color.red : Color.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func inlineMarkdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    // MARK: - 后台任务卡（对照效果图 G 下半）

    @ViewBuilder
    private func taskCard(_ task: CoachTask, itemID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                switch task.status {
                case .running:
                    ProgressView()
                        .frame(width: 24, height: 24)
                case .paused:
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color(.systemOrange))
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(ProgressColor.up)
                case .failed:
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(ProgressColor.down)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(task.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)

                if task.status == .completed {
                    Button {
                        Haptic.tap()
                        inspectingTask = task
                    } label: {
                        HStack(spacing: 2) {
                            Text(AppLang.isChinese ? "看看" : String(localized: "View"))
                                .font(.system(size: 13, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(cardFill)
            )

            // 完成后的两个胶囊操作：「放进训练模板」/「再改改」
            if task.status == .completed {
                HStack(spacing: 8) {
                    Button {
                        Haptic.tap()
                        if let ap = thread.insertApprovalForCompletedTask(taskItemID: itemID),
                           let apItemID = thread.itemID(forApprovalID: ap.id) {
                            scrollRequestID = apItemID
                        }
                    } label: {
                        Text(AppLang.isChinese ? "放进训练模板" : String(localized: "Add to Template"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                Capsule()
                                    .fill(dark ? Color.clear : Color.white)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.primary.opacity(dark ? 0.22 : 0.16), lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(PressScale())

                    Button {
                        Haptic.tap()
                        text = AppLang.isChinese ? "把下周计划改一下：" : "Adjust next week's plan: "
                        focused = true
                    } label: {
                        Text(AppLang.isChinese ? "再改改" : String(localized: "Adjust"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                Capsule()
                                    .fill(dark ? Color.clear : Color.white)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.primary.opacity(dark ? 0.22 : 0.16), lineWidth: 1)
                                    )
                            )
                    }
                    .buttonStyle(PressScale())

                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachTaskCard")
    }

    // MARK: - 结构化记账确认卡（log_meal / log_sets / log_weight，对照效果图 G 上半）

    @ViewBuilder
    private func actionCard(
        _ action: CoachAction,
        state: CoachActionState,
        itemID: UUID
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
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(item.name) \(item.qty)")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if item.isEstimated {
                                Text(AppLang.isChinese ? "估算" : String(localized: "Est."))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer(minLength: 6)
                            Text(
                                AppLang.isChinese
                                    ? "\(Int(item.kcal.rounded())) kcal · 蛋白 \(fmtNum(item.protein))g"
                                    : "\(Int(item.kcal.rounded())) kcal · P \(fmtNum(item.protein))g"
                            )
                            .font(.system(size: 14))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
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
                        thread.markActionState(itemID: itemID, state: .done)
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
                        thread.markActionState(itemID: itemID, state: .dismissed)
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
                                    .fill(dark ? Color.white.opacity(0.10) : Color(.tertiarySystemFill))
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
                .fill(dark ? Color(hex: 0x0B0B0D) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(dark ? 0.14 : 0.10), lineWidth: 0.7)
                )
        )
    }

    // MARK: - 没填 Key 提示卡 & 空态欢迎页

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
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardFill))
        }
        .buttonStyle(PressScale())
    }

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
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardFill))
                    }
                    .buttonStyle(PressScale())
                }
            }
        }
        .padding(.top, 20)
    }

    // MARK: - 底部输入栏（占位符对齐效果图 F/G，保留按住说话三态按钮）

    private var inputBar: some View {
        VStack(spacing: 8) {
            if voice.permissionDenied {
                Button {
                    if let u = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(u)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "mic.slash.fill")
                            .font(.system(size: 12))
                        Text(AppLang.isChinese ? "去设置打开麦克风与语音识别" : String(localized: "Enable Microphone in Settings"))
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pinkActionFill))
                }
                .buttonStyle(.plain)
            }

            if let notice = voice.notice {
                Text(notice)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("coachVoiceNotice")
            }

            HStack(alignment: .bottom, spacing: 10) {
                if voice.state == .finishing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(AppLang.isChinese ? "正在识别…" : String(localized: "Transcribing…"))
                            .font(.system(size: 15, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(pinkActionFill)
                    )
                } else if voice.isRecording {
                    HStack(spacing: 10) {
                        voiceWaveformBars(level: voice.audioLevel)
                        Text(
                            voice.isCancelling
                                ? (AppLang.isChinese ? "松开取消" : String(localized: "Release to cancel"))
                                : (voice.liveTranscript.isEmpty
                                    ? (AppLang.isChinese ? "松开发送，上滑取消" : String(localized: "Release to send, slide up to cancel"))
                                    : voice.liveTranscript)
                        )
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(voice.isCancelling ? Color.red : Color.primary)
                        .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(voice.isCancelling ? Color.red.opacity(0.14) : pinkActionFill)
                    )
                } else {
                    TextField(
                        AppLang.isChinese
                            ? "交给大队长一件事，或者说一句记下来"
                            : String(localized: "Give Coach a task, or say something to log"),
                        text: $text,
                        axis: .vertical
                    )
                    .font(.system(size: 15))
                    .lineLimit(1...5)
                    .focused($focused)
                    .accessibilityIdentifier("coachChatInput")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(cardFill)
                    )
                }

                let canSend = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if thread.busy || canSend {
                    Button {
                        if thread.busy {
                            thread.stop()
                            voice.stopSpeaking()
                        } else {
                            send(text)
                        }
                    } label: {
                        ZStack {
                            Circle().fill(Theme.accent)
                            Image(systemName: thread.busy ? "stop.fill" : "arrow.up")
                                .font(.system(size: thread.busy ? 13 : 16, weight: .bold))
                                .foregroundStyle(Brand.ink)
                        }
                        .frame(width: 40, height: 40)
                    }
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                voice.permissionDenied
                                    ? Color(.tertiarySystemFill)
                                    : (voice.isCancelling ? Color.red : pinkActionFill)
                            )
                        Image(systemName: "mic.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(voice.permissionDenied ? Color.secondary : (voice.isCancelling ? .white : Theme.accent))
                    }
                    .frame(width: 40, height: 40)
                    .scaleEffect(voice.isRecording ? 1.12 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.7), value: voice.isRecording)
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($micPressed) { _, pressed, _ in pressed = true }
                            .onChanged { value in
                                guard !voice.permissionDenied else { return }
                                if !isHoldingMic {
                                    // 上一句还在识别，先不开始新的
                                    guard voice.state == .idle else { return }
                                    isHoldingMic = true
                                    Haptic.tap(.medium)
                                    voice.startRecording()
                                }
                                voice.isCancelling = value.translation.height < -55
                            }
                            .onEnded { value in
                                micReleased(cancelled: value.translation.height < -55)
                            }
                    )
                    // 系统弹窗等会打断手势，这时没有 onEnded，靠这里收尾
                    .onChange(of: micPressed) { _, pressed in
                        if !pressed { micReleased(cancelled: voice.isCancelling) }
                    }
                    .accessibilityLabel(AppLang.isChinese ? "按住说话" : String(localized: "Hold to Speak"))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.bg(colorScheme))
    }

    // MARK: - 嵌入式本地卡片（沿用 #81）

    @ViewBuilder
    private func embeddedDataCard(_ data: CoachCardData) -> some View {
        switch data {
        case .liftTrend(let exercise, let displayName, let latest1RMKg, let statusText, let points, let isLb, let unitSymbol):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(
                        AppLang.isChinese
                            ? "\(displayName) · 估算最大重量 · 12 周"
                            : "\(displayName) · Est. 1RM · 12w"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    Spacer()
                    Text(AppLang.isChinese ? "进步页" : String(localized: "Progress"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(WU.displayText(latest1RMKg, inLb: isLb))")
                        .font(.system(size: 24, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text("\(unitSymbol) · \(statusText)")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                coachMiniTrendChart(points: points)
                    .frame(height: 52)

                Button {
                    Haptic.tap()
                    handleJump(.progress, relatedExercise: exercise)
                } label: {
                    HStack(spacing: 3) {
                        Text(AppLang.isChinese ? "在进步页打开" : String(localized: "Open in Progress"))
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardFill))

        case .volumeWeek(let totalSets, let rows):
            let maxSets = max(1, rows.map(\.sets).max() ?? 1)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(AppLang.isChinese ? "本周训练量" : String(localized: "Weekly Volume"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(AppLang.isChinese ? "共 \(totalSets) 组" : "\(totalSets) sets")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 6) {
                    ForEach(rows.prefix(6), id: \.part) { row in
                        HStack(spacing: 8) {
                            Text(row.displayName)
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 44, alignment: .leading)
                            GeometryReader { g in
                                Capsule()
                                    .fill(Theme.accent.opacity(0.85))
                                    .frame(width: max(8, g.size.width * CGFloat(row.sets) / CGFloat(maxSets)), height: 8)
                                    .frame(maxHeight: .infinity, alignment: .center)
                            }
                            .frame(height: 14)
                            Text("\(row.sets)")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 24, alignment: .trailing)
                        }
                    }
                }
                Button {
                    Haptic.tap()
                    handleJump(.progress, relatedExercise: rows.first?.part)
                } label: {
                    HStack(spacing: 3) {
                        Text(AppLang.isChinese ? "在进步页打开" : String(localized: "Open in Progress"))
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardFill))

        case .dietToday(let kcal, let targetKcal, let protein, let targetProtein, let carb, let targetCarb, let fat, let targetFat):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(AppLang.isChinese ? "今日饮食" : String(localized: "Today's Diet"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(kcal.rounded())) / \(Int(targetKcal.rounded())) kcal")
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                }
                HStack(spacing: 12) {
                    Text(AppLang.isChinese ? "蛋白 \(Int(protein.rounded()))/\(Int(targetProtein.rounded()))g" : "P \(Int(protein.rounded()))/\(Int(targetProtein.rounded()))g")
                    Text(AppLang.isChinese ? "碳水 \(Int(carb.rounded()))/\(Int(targetCarb.rounded()))g" : "C \(Int(carb.rounded()))/\(Int(targetCarb.rounded()))g")
                    Text(AppLang.isChinese ? "脂肪 \(Int(fat.rounded()))/\(Int(targetFat.rounded()))g" : "F \(Int(fat.rounded()))/\(Int(targetFat.rounded()))g")
                }
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)

                Button {
                    Haptic.tap()
                    handleJump(.diet, relatedExercise: nil)
                } label: {
                    HStack(spacing: 3) {
                        Text(AppLang.isChinese ? "看饮食记录" : String(localized: "View Diet Log"))
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardFill))

        case .templateProgress(let dayTitle, let rows):
            CoachTemplateProgressCard(
                dayTitle: dayTitle,
                rows: rows,
                cardFill: cardFill,
                dark: dark
            ) { exercise in
                handleJump(.progress, relatedExercise: exercise)
            }
        }
    }

    @ViewBuilder
    private func coachMiniTrendChart(points: [Double]) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let minV = (points.min() ?? 0) * 0.96
            let maxV = max(minV + 1, (points.max() ?? 1) * 1.03)
            let span = max(0.01, maxV - minV)

            ZStack {
                if points.count >= 3 {
                    let markerX = w * 0.42
                    Path { p in
                        p.move(to: CGPoint(x: markerX, y: 2))
                        p.addLine(to: CGPoint(x: markerX, y: h - 2))
                    }
                    .stroke(Color.secondary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }

                Path { p in
                    for (i, val) in points.enumerated() {
                        let x = points.count > 1 ? w * CGFloat(i) / CGFloat(points.count - 1) : w / 2
                        let norm = (val - minV) / span
                        let y = h - 4 - CGFloat(norm) * (h - 8)
                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                        else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
    }

    @ViewBuilder
    private func voiceWaveformBars(level: CGFloat) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { idx in
                let factor: CGFloat = [0.65, 1.0, 0.8, 0.55][idx]
                Capsule()
                    .fill(voice.isCancelling ? Color.red : Theme.accent)
                    .frame(width: 3, height: max(6, 20 * level * factor))
            }
        }
        .animation(.easeOut(duration: 0.12), value: level)
    }

    // MARK: - 日期分隔格式化（「今天 7:30」「昨天 18:20」「12月18日 9:10」）

    private func formatDayDivider(_ date: Date) -> String {
        let cal = Calendar.current
        let hm = date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
        if cal.isDateInToday(date) {
            return AppLang.isChinese ? "今天 \(hm)" : "Today \(hm)"
        }
        if cal.isDateInYesterday(date) {
            return AppLang.isChinese ? "昨天 \(hm)" : "Yesterday \(hm)"
        }
        let dayPart = date.formatted(.dateTime.month(.abbreviated).day())
        return "\(dayPart) \(hm)"
    }

    // MARK: - 交互处理

    private func handleJump(_ target: CoachJumpTarget, relatedExercise: String?) {
        Haptic.tap()
        voice.stopSpeaking()
        switch target {
        case .prep:
            showPrep = true
        case .diet:
            if FeatureFlags.diet { showDiet = true }
        case .dietGoal:
            if FeatureFlags.diet { showDietGoal = true }
        case .supplements:
            if FeatureFlags.healthLab { showSupplements = true }
        case .log:
            if let cur = current {
                showTodayWorkout = cur
            } else if let existing = store.todays.max(by: { $0.createdAt < $1.createdAt }) {
                showTodayWorkout = existing
            } else {
                var w = Workout()
                w.date = Day.today
                showTodayWorkout = w
            }
        case .progress:
            if let ex = relatedExercise, let part = Parts.of(ex) {
                showProgressPart = StrID(id: part)
            } else if let ex = relatedExercise, Parts.strength.contains(ex) {
                showProgressPart = StrID(id: ex)
            } else {
                showProgressAll = true
            }
        case .settings:
            showSettings = true
        }
    }

    private func micReleased(cancelled: Bool) {
        guard isHoldingMic else { return }
        isHoldingMic = false
        voice.finishRecording(cancelled: cancelled) { spoken in
            handleVoiceTranscript(spoken)
        }
    }

    private func handleVoiceTranscript(_ spoken: String) {
        if CoachVoice.isVoiceConfirm(spoken) {
            if let lastPending = thread.items.last(where: {
                if case .action(_, _, let state, _) = $0 { return state == .pending }
                return false
            }), case .action(let itemID, let action, _, _) = lastPending {
                CoachAction.apply(action, store: store, current: current, allowDiet: FeatureFlags.diet)
                thread.markActionState(itemID: itemID, state: .done)
                Haptic.success()
                Task { await refreshContext() }
                voice.speakIfNeeded(AppLang.isChinese ? "记好了" : "Saved")
                return
            }
        }
        // 还没填 key 会先打开设置，说的话留在输入框里，回来还能发
        if !hasKey { text = spoken }
        send(spoken)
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
        guard CoachPrivacy.hasAIConsent(CoachConfig.load()) else {
            pendingQuestion = trimmed
            showAIConsentAlert = true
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
        voice.stopSpeaking()
        thread.send(q, mode: .coach, store: store, current: current, useData: useData, viewingContext: viewingContext)
        text = ""
    }
}

// MARK: - 后台任务排好的下周计划详情弹窗（「看看 ›」）

struct CoachPlanDetailSheet: View {
    let task: CoachTask
    let onApplyToTemplate: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(task.plannedDays) { day in
                    Section(day.label) {
                        ForEach(day.exercises) { ex in
                            HStack {
                                Text(DataVocab.exercise(ex.name))
                                    .font(.system(size: 15, weight: .medium))
                                Spacer()
                                Text("\(ex.sets) × \(ex.reps)")
                                    .font(.system(size: 14))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLang.isChinese ? "放进模板" : String(localized: "Add to Template")) {
                        onApplyToTemplate()
                    }
                    .bold()
                }
            }
        }
        .toggleStyle(GreenSwitch())
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 大队长能看到的数据（每组独立开关 + 记忆开关 + Apple 健康数据首次同意 + 实时预览）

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
                        VStack(alignment: .leading, spacing: 3) {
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
                            if group == .diet {
                                Text(
                                    AppLang.isChinese
                                        ? "今天的饮食、近 14 天平均；需要时会查更早的记录和你的食物库"
                                        : String(localized: "Today's meals and 14-day average; earlier logs and your food library are queried on demand.")
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(AppLang.isChinese ? "发送给大队长的数据分组" : String(localized: "Data Groups Shared with Coach"))
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("This data is sent directly to your chosen provider only when you ask a question. X Training never stores or uploads it. Edit injury notes in Me → Coach.")
                        Text(
                            AppLang.isChinese
                                ? "开了联网搜索时，搜索关键词会由 DeepSeek / Google 去搜。"
                                : String(localized: "When web search is on, search queries are executed by DeepSeek / Google.")
                        )
                    }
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
        .toggleStyle(GreenSwitch())
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 设置：服务商、Key（钥匙串）、伤病备注、语音、陪练开关

struct CoachSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cfg = CoachConfig.load()
    @AppStorage(CoachContext.injuryKey) private var injury = ""
    @AppStorage(CoachSpeakMode.storageKey) private var speakModeRaw = CoachSpeakMode.headphonesOnly.rawValue
    @AppStorage(PetBus.enabledKey) private var petOn = true
    @AppStorage(PetBus.posKey) private var petPos = ""
    @State private var posReset = false
    @State private var showMemorySheet = false
    @State private var webSearchEnabled = CoachWebSettings.isEnabled(for: CoachConfig.load().provider)
    @State private var useCustomModel = !CoachConfig.load().provider.recommendedModels.contains(where: { $0.model == CoachConfig.load().model })

    var body: some View {
        NavigationStack {
            Form {
                if FeatureFlags.coachChat {
                    Section {
                        Button {
                            showMemorySheet = true
                        } label: {
                            HStack {
                                Label(
                                    AppLang.isChinese ? "大队长记得与提醒设置" : String(localized: "Memories & Reminders"),
                                    systemImage: "brain.head.profile"
                                )
                                .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.bold())
                                    .foregroundStyle(Color(.tertiaryLabel))
                            }
                        }
                    }
                }
                Section {
                    Picker("Provider", selection: Binding(get: { cfg.provider }, set: { p in
                        cfg = CoachConfig.load(p)
                        webSearchEnabled = CoachWebSettings.isEnabled(for: p)
                        useCustomModel = !p.recommendedModels.contains(where: { $0.model == cfg.model })
                    })) {
                        ForEach(CoachProvider.allCases) { Text($0.name).tag($0) }
                    }
                    if let u = cfg.provider.helpURL {
                        Link(destination: u) { Label("Get a \(cfg.provider.short) API Key", systemImage: "arrow.up.right.square") }
                    }
                    let supportsWeb = CoachWebSettings.supportsWeb(cfg.provider)
                    VStack(alignment: .leading, spacing: 3) {
                        Toggle(
                            AppLang.isChinese ? "联网搜索" : String(localized: "Web Search"),
                            isOn: Binding(
                                get: { supportsWeb && webSearchEnabled },
                                set: { next in
                                    webSearchEnabled = next
                                    CoachWebSettings.setEnabled(next, for: cfg.provider)
                                }
                            )
                        )
                        .disabled(!supportsWeb)
                        if !supportsWeb {
                            Text(AppLang.isChinese ? "这家服务商不支持联网" : String(localized: "This provider does not support web search"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if cfg.provider == .deepseek && webSearchEnabled {
                            Text(AppLang.isChinese ? "联网时使用 deepseek-flash 模型" : String(localized: "Uses deepseek-flash when web search is enabled"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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
                Section(AppLang.isChinese ? "模型" : String(localized: "Model")) {
                    let options = cfg.provider.recommendedModels
                    ForEach(options) { opt in
                        let selected = !useCustomModel && cfg.model == opt.model
                        Button {
                            Haptic.tap()
                            useCustomModel = false
                            cfg.model = opt.model
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(opt.model)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(opt.note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !options.isEmpty {
                        Button {
                            Haptic.tap()
                            useCustomModel = true
                        } label: {
                            HStack {
                                Text(AppLang.isChinese ? "自定义模型名" : String(localized: "Custom Model Name"))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if useCustomModel {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if useCustomModel || options.isEmpty {
                        TextField(cfg.provider.model.isEmpty ? "model-name" : cfg.provider.model, text: $cfg.model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                Section("Advanced") {
                    LabeledContent("Base URL") {
                        TextField(cfg.provider.baseURL.isEmpty ? "https://…/v1" : cfg.provider.baseURL, text: $cfg.baseURL)
                            .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    }
                }
                Section {
                    TextField("e.g. Front right shoulder pain on presses; past left knee meniscus surgery", text: $injury, axis: .vertical)
                        .lineLimit(2...6)
                } header: { Text("Injury / Body Notes") } footer: {
                    Text("Included when you ask Coach for more accurate troubleshooting and exercise selection.")
                }
                Section {
                    Picker(AppLang.isChinese ? "念出回答" : String(localized: "Read Replies Aloud"), selection: $speakModeRaw) {
                        ForEach(CoachSpeakMode.allCases) { m in
                            Text(m.title()).tag(m.rawValue)
                        }
                    }
                } header: {
                    Text(AppLang.isChinese ? "语音" : String(localized: "Voice"))
                } footer: {
                    Text(AppLang.isChinese ? "朗读时会自动压低背景音乐，念完恢复，不会打断 Apple Music。" : String(localized: "Ducks background music while speaking and restores it afterward without interrupting Apple Music."))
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
            .sheet(isPresented: $showMemorySheet) {
                CoachMemoryAndNotifyView()
            }
        }
        .toggleStyle(GreenSwitch())
    }
}

// MARK: - 首页入口卡片：大队长「今日处方」卡（顶部加一行晨报恢复分小环 + AI 标题 + 待确认角标）

struct CoachHomeCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var bus = PetBus.shared
    @ObservedObject private var thread = CoachThreadStore.shared

    @State private var openChat = false
    @State private var openChatInRx = false          // 「今日处方」弹层开着时，对话叠在它上面
    @State private var showPrescriptionSheet = false
    @State private var pendingStart: Workout? = nil  // 等处方弹层收起后再打开训练页
    @State private var chatScrollToApprovalID: UUID? = nil
    @State private var startingWorkout: Workout? = nil
    @State private var snapshot: CoachSnapshot? = nil
    @State private var rxLines: [RxLine] = []
    @State private var rxText: String? = nil
    @State private var isLoadingRx = false
    @State private var didAutoFetch = false

    private var dark: Bool { colorScheme == .dark }
    private var subTileFill: Color { dark ? Color.white.opacity(0.06) : Color(.tertiarySystemGroupedBackground) }
    private var pinkBadgeFill: Color { dark ? Theme.accent.opacity(0.24) : Theme.accent.opacity(0.14) }

    private var todayBrief: CoachBrief? { thread.latestTodayBrief }
    private var pendingApprovals: [CoachApproval] { thread.pendingApprovals }

    var body: some View {
        Group {
            if let text = effectiveRxText, let snap = snapshot {
                compactPrescriptionRow(text: text, snap: snap)
                    .sheet(isPresented: $showPrescriptionSheet, onDismiss: {
                        if let w = pendingStart {
                            pendingStart = nil
                            startingWorkout = w
                        }
                    }) {
                        NavigationStack {
                            ScrollView {
                                prescriptionCard(text: text, snap: snap)
                                    .padding(16)
                            }
                            .background(PageBackground())
                            .navigationTitle(AppLang.isChinese ? "今日处方" : String(localized: "Today's Plan"))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(String(localized: "Done")) {
                                        showPrescriptionSheet = false
                                    }
                                    .bold()
                                }
                            }
                        }
                        .toggleStyle(GreenSwitch())
                        .sheet(isPresented: $openChatInRx, onDismiss: { chatScrollToApprovalID = nil }) {
                            CoachView(scrollToApprovalID: chatScrollToApprovalID)
                        }
                    }
            } else {
                compactFallbackCard
            }
        }
        .sheet(isPresented: $openChat, onDismiss: { chatScrollToApprovalID = nil }) {
            CoachView(scrollToApprovalID: chatScrollToApprovalID)
        }
        .sheet(item: $startingWorkout) { w in EntryView(workout: w) }
        .task(id: store.rev) {
            await loadSnapshotAndRx(forceRefresh: false)
        }
    }

    static func firstSentence(of text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let delimiters: Set<Character> = ["。", "！", "？", "!", "?", "\n"]
        if let idx = trimmed.firstIndex(where: { delimiters.contains($0) }) {
            let end = trimmed.index(after: idx)
            return String(trimmed[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let dot = trimmed.range(of: ". ") {
            return String(trimmed[..<dot.lowerBound]) + "."
        }
        return trimmed
    }

    static func recoverySubtitle(from recovery: CoachSnapshot.Recovery?, isChinese: Bool = AppLang.isChinese) -> String? {
        guard let recovery else { return nil }
        var parts: [String] = []
        if let mins = recovery.lastSleepMin, mins > 0 {
            let total = Int(mins.rounded())
            let h = total / 60
            let m = total % 60
            let clock = String(format: "%d:%02d", h, m)
            parts.append(isChinese ? "睡眠 \(clock)" : "Sleep \(clock)")
        }
        if let rhr = recovery.latestRHR, rhr > 0 {
            let bpm = Int(rhr.rounded())
            parts.append(isChinese ? "静息心率 \(bpm)" : "RHR \(bpm)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func compactPrescriptionRow(text: String, snap: CoachSnapshot) -> some View {
        let isZh = AppLang.isChinese
        let headline = Self.firstSentence(of: text)
        let metricSub = Self.recoverySubtitle(from: snap.recovery, isChinese: isZh)

        return GlassCard(cornerRadius: 28, padding: 14) {
            HStack(spacing: 12) {
                Button {
                    openCoachToPendingOrLatest()
                } label: {
                    CoachAvatarBadge(size: 38)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .padding(-3)   // 点击区 44，布局仍按 38 算，外观不变
                .accessibilityLabel(AppLang.isChinese ? "问大队长" : String(localized: "Ask Coach"))
                .accessibilityIdentifier("coachHomeAvatar")

                Button {
                    Haptic.tap()
                    showPrescriptionSheet = true
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(headline)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if let metricSub {
                                Text(metricSub)
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("coachHomeRxOpen")

                if !pendingApprovals.isEmpty {
                    Button {
                        openCoachToPendingOrLatest()
                    } label: {
                        Text(
                            isZh
                                ? "\(pendingApprovals.count) 件待确认"
                                : String(localized: "\(pendingApprovals.count) pending")
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(Capsule().fill(pinkBadgeFill))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .padding(.vertical, -6)
                    .accessibilityIdentifier("coachHomePendingBadge")
                } else {
                    Button {
                        Haptic.tap()
                        showPrescriptionSheet = true
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 24, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -6)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachHomeCompactRow")
    }

    private func openCoachToPendingOrLatest() {
        Haptic.tap()
        chatScrollToApprovalID = pendingApprovals.first?.id
        // 同一个视图同时只能弹一个 sheet：处方弹层开着时，从弹层里面弹对话
        if showPrescriptionSheet {
            openChatInRx = true
        } else {
            openChat = true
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

    /// 第 7 节：有晨报时显示恢复分小环 + AI 标题；有待确认的事时右上角粉色小角标「1 件待确认」
    @ViewBuilder
    private var briefHeaderStrip: some View {
        if todayBrief != nil || !pendingApprovals.isEmpty {
            Button {
                openCoachToPendingOrLatest()
            } label: {
                HStack(spacing: 8) {
                    if let brief = todayBrief {
                        if let score = brief.recoveryScore {
                            CoachRecoveryRing(
                                score: score,
                                colorName: brief.recoveryColor,
                                size: 26,
                                lineWidth: 2.8,
                                fontSize: 10
                            )
                        }
                        Text(brief.displayTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !pendingApprovals.isEmpty {
                        Text(
                            AppLang.isChinese
                                ? "\(pendingApprovals.count) 件待确认"
                                : String(localized: "\(pendingApprovals.count) pending")
                        )
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(pinkBadgeFill))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(subTileFill)
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 退回形态：无 API Key / 失败 / 超时 15 秒时显示简洁摘要（仍展示晨报条 + 待确认角标）

    private var compactFallbackCard: some View {
        Button { openCoachToPendingOrLatest() } label: {
            GlassCard(cornerRadius: 28, padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    briefHeaderStrip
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
        }
        .buttonStyle(PressScale())
    }

    // MARK: - 完整「今日处方」卡（顶部加晨报恢复分小环 + AI 标题 + 待确认角标，其余沿用 #81）

    @ViewBuilder
    private func prescriptionCard(text: String, snap: CoachSnapshot) -> some View {
        let lines = DemoMode.active ? demoRxLines() : rxLines
        let recovery = CoachRecoveryLevel.evaluate(snap.recovery)
        let primaryPart = snap.today.plannedParts.first(where: { $0 != "有氧" }) ?? (DemoMode.active ? "腿" : nil)
        let weeklyPartSets = primaryPart.map { snap.volume7d.byPart[$0] ?? 0 } ?? 0

        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                briefHeaderStrip

                HStack(alignment: .center, spacing: 10) {
                    Button { openCoachToPendingOrLatest() } label: {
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
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("coachRxHeader")

                    Spacer(minLength: 4)

                    Menu {
                        Button {
                            openCoachToPendingOrLatest()
                        } label: {
                            Label(AppLang.isChinese ? "问大队长" : String(localized: "Ask Coach"), systemImage: "bubble.left.and.bubble.right")
                        }
                        Button {
                            Haptic.tap()
                            Task { await loadSnapshotAndRx(forceRefresh: true) }
                        } label: {
                            Label(AppLang.isChinese ? "刷新今日处方" : String(localized: "Refresh Today's Plan"), systemImage: "arrow.clockwise")
                        }
                        .disabled(isLoadingRx || !CoachConfig.canSend)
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

                Text(text)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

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

                if !lines.isEmpty {
                    Button {
                        Haptic.tap(.medium)
                        let parts = snap.today.plannedParts.isEmpty
                            ? (primaryPart.map { [$0] } ?? [])
                            : snap.today.plannedParts
                        pendingStart = CoachRx.buildWorkout(from: lines, parts: parts)
                        showPrescriptionSheet = false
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

        if FeatureFlags.coachChat {
            _ = thread.ensureTodayBrief(snapshot: snap)
        }

        if !forceRefresh, let cached = CoachRx.loadCachedText(for: today) {
            rxText = cached
            return
        }
        guard CoachConfig.canSend else {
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

// MARK: - 联网来源胶囊 + SFSafariViewController + Gemini 搜索建议合规 WebView

struct CoachIdentURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct CoachSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct CoachWebSourcesBar: View {
    let sources: [CoachWebSource]
    let dark: Bool
    let onOpen: (URL) -> Void

    @State private var expanded = false

    private var visibleSources: [CoachWebSource] {
        expanded ? sources : Array(sources.prefix(5))
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(visibleSources) { src in
                    Button {
                        if let url = URL(string: src.url) {
                            Haptic.tap()
                            onOpen(url)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe")
                                .font(.system(size: 10, weight: .semibold))
                            Text(src.displayLabel)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(dark ? Color(hex: 0x1E1E22) : Color(.tertiarySystemFill))
                        )
                    }
                    .buttonStyle(PressScale())
                }

                if !expanded && sources.count > 5 {
                    Button {
                        Haptic.tap()
                        expanded = true
                    } label: {
                        Text("+\(sources.count - 5)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(Theme.accent.opacity(dark ? 0.22 : 0.14))
                            )
                    }
                    .buttonStyle(PressScale())
                }
            }
        }
    }
}

/// 按 Google Search Grounding 条款原样展示 search_suggestions HTML（不修改样式、不可滚动、点击芯片直达搜索结果页）
struct CoachSearchSuggestionsWebView: View {
    let html: String
    let onOpenURL: (URL) -> Void
    @State private var contentHeight: CGFloat = 48

    var body: some View {
        CoachSuggestionsWKRepresentable(html: html, height: $contentHeight, onOpenURL: onOpenURL)
            .frame(maxWidth: .infinity)
            .frame(height: max(36, min(220, contentHeight)))
    }
}

private struct CoachSuggestionsWKRepresentable: UIViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    let onOpenURL: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(height: $height, onOpenURL: onOpenURL)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.navigationDelegate = context.coordinator
        context.coordinator.lastHTML = html
        wv.loadHTMLString(html, baseURL: nil)
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            uiView.loadHTMLString(html, baseURL: nil)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var height: CGFloat
        let onOpenURL: (URL) -> Void
        var lastHTML = ""

        init(height: Binding<CGFloat>, onOpenURL: @escaping (URL) -> Void) {
            _height = height
            self.onOpenURL = onOpenURL
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript("document.documentElement.scrollHeight") { [weak self] result, _ in
                if let h = result as? CGFloat, h > 10 {
                    DispatchQueue.main.async { self?.height = h }
                } else if let d = result as? Double, d > 10 {
                    DispatchQueue.main.async { self?.height = CGFloat(d) }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                DispatchQueue.main.async { self.onOpenURL(url) }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

// MARK: - 模板全部动作进步图卡（支持 12 周 / 半年 / 全部 切换，点击行跳转进步页对应动作）

private enum CoachProgressRange: String, CaseIterable, Identifiable {
    case weeks12
    case months6
    case all

    var id: String { rawValue }

    var maxWeeks: Int? {
        switch self {
        case .weeks12: return 12
        case .months6: return 26
        case .all: return nil
        }
    }

    func title(isChinese: Bool = AppLang.isChinese) -> String {
        switch self {
        case .weeks12: return isChinese ? "12 周" : String(localized: "12W")
        case .months6: return isChinese ? "半年" : String(localized: "6M")
        case .all: return isChinese ? "全部" : String(localized: "All")
        }
    }
}

struct CoachTemplateProgressCard: View {
    let dayTitle: String
    let rows: [CoachCardData.TemplateProgressRow]
    let cardFill: Color
    let dark: Bool
    let onTapExercise: (String) -> Void

    @State private var range: CoachProgressRange = .weeks12

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text(
                    AppLang.isChinese
                        ? "\(dayTitle) · \(rows.count) 个动作的进步"
                        : String(localized: "\(dayTitle) · \(rows.count) Exercises")
                )
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    ForEach(CoachProgressRange.allCases) { opt in
                        let selected = (opt == range)
                        Button {
                            Haptic.tap()
                            range = opt
                        } label: {
                            Text(opt.title())
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Theme.accent : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(selected ? Theme.accent.opacity(dark ? 0.24 : 0.14) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    Button {
                        Haptic.tap()
                        onTapExercise(row.exercise)
                    } label: {
                        HStack(spacing: 10) {
                            Text(row.displayName)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .frame(minWidth: 72, alignment: .leading)

                            Spacer(minLength: 4)

                            let sliced = slicedValues(for: row)
                            miniSparkline(values: sliced, delta: row.delta4Weeks)
                                .frame(width: 72, height: 24)

                            VStack(alignment: .trailing, spacing: 2) {
                                if let latest = row.latestValue {
                                    Text(formatValue(latest, row: row))
                                        .font(.system(size: 13, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                    deltaBadge(row: row)
                                } else {
                                    Text(AppLang.isChinese ? "还没练过" : String(localized: "Not logged yet"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(minWidth: 74, alignment: .trailing)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < rows.count - 1 {
                        Divider().opacity(0.6)
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(cardFill)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachTemplateProgressCard")
    }

    private func slicedValues(for row: CoachCardData.TemplateProgressRow) -> [Double] {
        let all = row.weeklyPoints.map(\.value)
        guard let maxW = range.maxWeeks, all.count > maxW else { return all }
        return Array(all.suffix(maxW))
    }

    private func formatValue(_ val: Double, row: CoachCardData.TemplateProgressRow) -> String {
        if row.isCardio {
            return "\(fmtNum(val)) \(row.unitSymbol)"
        }
        return "\(WU.displayText(val, inLb: row.isLb))\(row.unitSymbol)"
    }

    @ViewBuilder
    private func deltaBadge(row: CoachCardData.TemplateProgressRow) -> some View {
        if let d = row.delta4Weeks {
            let tol = row.isCardio ? 1.0 : 0.5
            if d > tol {
                let txt = row.isCardio ? "+\(fmtNum(d))\(row.unitSymbol)" : "+\(WU.deltaText(d, inLb: row.isLb))\(row.unitSymbol)"
                Text(txt)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ProgressColor.up)
            } else if d < -tol {
                let txt = row.isCardio ? "-\(fmtNum(abs(d)))\(row.unitSymbol)" : "-\(WU.deltaText(d, inLb: row.isLb))\(row.unitSymbol)"
                Text(txt)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color(.systemOrange))
            } else {
                Text(AppLang.isChinese ? "持平" : String(localized: "Same"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ProgressColor.same)
            }
        }
    }

    @ViewBuilder
    private func miniSparkline(values: [Double], delta: Double?) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            if values.isEmpty {
                Path { p in
                    p.move(to: CGPoint(x: 2, y: h / 2))
                    p.addLine(to: CGPoint(x: w - 2, y: h / 2))
                }
                .stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
            } else {
                let minV = (values.min() ?? 0) * 0.97
                let maxV = max(minV + 0.5, (values.max() ?? 1) * 1.02)
                let span = max(0.01, maxV - minV)
                let strokeColor: Color = {
                    guard let d = delta else { return Theme.accent }
                    if d > 0.5 { return ProgressColor.up }
                    if d < -0.5 { return Color(.systemOrange) }
                    return ProgressColor.same
                }()
                Path { p in
                    for (i, v) in values.enumerated() {
                        let x = values.count > 1 ? w * CGFloat(i) / CGFloat(values.count - 1) : w / 2
                        let norm = (v - minV) / span
                        let y = h - 3 - CGFloat(norm) * (h - 6)
                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                        else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(strokeColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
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
