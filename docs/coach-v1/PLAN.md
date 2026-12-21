# 大队长第一期：AI 读全部数据 + 对话界面重做 + 联网搜索（实施计划 / 交接）

写给实施方（反重力）。做完后由 Claude 按文末「验收清单」逐条验收。

- 仓库：`uclaodhifu/xtraining-ios`，从最新 `main` 拉新分支，建议名 `coach-v1`。一个 PR，标题「大队长第一期：读全部数据 + 对话界面重做」。
- 效果图：[`docs/coach-v1/ai-coach-v1.png`](ai-coach-v1.png)（左两台：首页「今日处方」；右两台：对话里说一句就记）。浅色、深色都要对上。
- 只在内部版生效：所有新东西都在 `FeatureFlags.coachChat` 为 true 时才出现（这个开关只在 `#if INTERNAL` 下为 true）。送审版行为不能变。
- 编译和测试只靠 GitHub Actions：`gh workflow run tests.yml --ref coach-v1`（15–25 分钟）。**不要合并、不要发 TestFlight**，这两步要用户点头。

## 二队长并进大队长（用户 2026-12-21 定）

不再单独做二队长：训练、饮食、补剂、恢复、体检都由大队长一个人回答。二队长之前只有占位（`FeatureFlags.coach2`、补剂柜右上角灰色「问二队长（即将上线）」），没有知识库和代码。本期：

- `CoachClient.systemPrompt` 的人格段加一句：大队长同时负责饮食和补剂，回答营养问题时结合快照里的饮食和体检数据。
- 补剂柜菜单里「问二队长（即将上线）」改成「问大队长」，点了打开大队长对话并预填「帮我排一下补剂时段」（内部版 `coachChat` 开时才出现，关时按原样隐藏）。这一处允许改 `SupplementsViews.swift`。
- `FeatureFlags.coach2` 的值不动，只是不再引用。
- 营养知识库这期不加，后面单独做（会放进 `coach-kb.json` 并打 `nutrition` 标签）。

## 不要碰的地方

- 首页顶部右上角（心情 / 天气胶囊、好友头像胶囊）和打卡地球入口：另一个线程正在改。`HomeView.swift` 里只允许动 `case .coach:` 那一个分支，别的不动。
- `FeatureFlags.swift` 的现有开关值不要改。
- `CoachKB` / `coach-kb.json` 知识库检索逻辑不动，只改它被调用的地方。

## 现状（main @ ebb4731）

| 文件 | 现在做什么 |
|---|---|
| `XTraining/Coach/CoachContext.swift` | 拼一份文字档案：今天计划、正在练的组、近 7 天每部位组数、4 周频率、相关动作最近 3 次、体重、伤病备注、单位 |
| `XTraining/Coach/CoachClient.swift` | `systemPrompt()` 把档案 + 知识库命中拼成系统提示；`stream()` 走 OpenAI 兼容 `/chat/completions` 流式 |
| `XTraining/Coach/CoachView.swift` | `CoachChat`（消息、发送）、`CoachView`（NavigationStack + 模式切换 + 气泡）、`CoachDataSheet`、`CoachSettingsView`、`CoachHomeCard`（首页小卡）、`MeCoachRow` |
| `XTraining/Coach/CoachPet.swift` | 桌宠动画（不动） |

缺的：睡眠、HRV、静息心率、饮食（今天吃了多少、目标）、长周期训练（几个月的组数和主项力量走势）、分化计划 / 模板、补剂、体检、心情、习惯。也不能在对话里「记」东西。

## 能直接用的数据接口（已核对过，都在 main 上）

| 数据 | 接口 |
|---|---|
| 训练 | `Store.workouts: [Workout]`，`store.todays`，`store.streak`，`Workout.parts`，`Exercise.sets`，`WU.lb(for:)` / `WU.symbol(for:)` |
| 分化计划 | `store.cycle`（`on`、`start`、`steps`、`index()`、`Cycle.name(_)`），`store.restDays` |
| 模板 | `PrepStore.shared.plan: PrepPlan`（`PrepDay` / `PrepEx`） |
| 体重 | `store.weights: [WeightRow]`，`store.latestWeightKg`，`store.logWeight(_:on:)` |
| 饮食 | `store.mealLog: [MealEntry]`，`store.dietToday: Nutrition`，`store.dietTotalByDay`，`store.dietGoal.target(for:latestWeightKg:)`（Store.swift 约 634 行，练腿日会加），`store.addMealEntry(_:)` |
| 睡眠 / 步数 | `Health.shared.cachedSleep(days:) -> [SleepNight]?`，`cachedSteps(days:)` |
| HRV / 静息心率 / 睡眠基线 | `await Health.shared.fetchRecoveryBaseline() -> RecoveryBaselineMetrics`（最新值 + 30 天均值） |
| 心情 | `MoodStore.shared` |
| 习惯 | `HabitStore.shared` |
| 补剂 / 体检 | `store.supplements`、`store.intakeLogs`、`store.labReports`、`store.improvementPlan`（只在 `FeatureFlags.healthLab` 时读） |
| 伤病备注 | `UserDefaults` 键 `CoachContext.injuryKey` |

饮食相关只在 `FeatureFlags.diet` 为 true 时读和写；健康实验室只在 `FeatureFlags.healthLab` 为 true 时读。

## 要做的事（按顺序，每步一个提交）

### 第 1 步：数据层改成「快照 + 渲染」两段

新文件 `XTraining/Coach/CoachSnapshot.swift`：

1. `struct CoachSnapshot: Equatable`：纯数据，不碰 UI、不碰 HealthKit。字段分组：
   - `today`：日期、分化第几天、今天要练的部位、是否休息日、今天已练的动作和组
   - `recovery`：昨晚睡眠分钟、30 天平均睡眠、最新 HRV 和 30 天均值、静息心率和均值（可选，没授权就是 nil）
   - `volume7d`：每部位近 7 天直接组数
   - `volumeWeekly`：近 12 周每周每部位组数（用来回答「两个月没涨」）
   - `lifts`：练得最多的 6 个动作 + 今天在练的动作，每个给近 12 周每周最好一组（重量 × 次数）和估算 1RM（Epley：`w * (1 + r/30)`）
   - `body`：近 30 天体重点、最新体重
   - `diet`（diet 开关打开时）：今天已吃 kcal / 蛋白 / 碳水 / 脂肪、今天目标、近 14 天日均和日均蛋白每公斤体重
   - `plan`：分化步骤、模板（`PrepPlan` 里每天的动作）
   - `health`（healthLab 打开时）：在吃的补剂、最近一份体检里标了异常的指标（最多 8 条）
   - `mood`、`habits`：近 7 天
   - `injury`：伤病备注（截 300 字）
2. `@MainActor static func collect(store:current:) async -> CoachSnapshot`：唯一读各个 Store / Health 的地方。HealthKit 拿不到就留 nil，不要弹授权。
3. `static func render(_ s: CoachSnapshot, budget: Int = 3500) -> [(String, String)]`：纯函数，把快照变成现在 `systemPrompt(profile:)` 要的 `(标题, 内容)` 列表。
   - 按优先级排：今天 > 恢复 > 伤病 > 近 7 天 > 饮食今天 > 主项走势 > 12 周组数 > 体重 > 计划 / 模板 > 补剂体检 > 心情习惯。
   - 超过 `budget` 个字符就从低优先级往后砍，砍掉的段落写一行「（已省略：xx）」。
   - 数字格式沿用现在 `CoachContext` 的写法（kg / lb 跟随 `WU`，体重固定 kg）。
4. **每发一条消息都重新 `collect` 一次**（不要缓存整段对话的快照），这样用户在饮食页、训练页刚记的东西，下一句话大队长就能看到；`collect` 要快（目标 < 100ms，HealthKit 部分用 `Health.shared` 的缓存，超过 300ms 就先用上一次的恢复数据）。
5. `CoachContext.build` 改为调 `collect` + `render`，保留 `summary` 那一行（输入框上方），现有调用方签名尽量不变；如果非得变成 async，就在 `CoachView` 里 `.task` 里算好存进 `@State`。

### 第 2 步：让大队长能「记」东西（结构化动作）

1. 在 `CoachClient.systemPrompt` 末尾加一段规则：用户说吃了什么、练了什么、称了体重时，先用一句话复述，再输出一个代码块：

   ````
   ```xt-action
   {"type":"log_meal","meal":"lunch","items":[{"name":"牛肉面","qty":"1 碗","grams":500,"kcal":560,"protein":28,"carb":75,"fat":15}]}
   ```
   ````

   支持三种 `type`：
   - `log_meal`：`meal` 取 `breakfast/lunch/dinner/snack`，没说就按当前时间猜
   - `log_sets`：`{"type":"log_sets","exercise":"卧推","sets":[{"w":80,"r":8},{"w":80,"r":8},{"w":80,"r":8}],"unit":"kg"}`
   - `log_weight`：`{"type":"log_weight","kg":72.4}`

   第一期**不做**改模板 / 改计划这类动作。大队长建议改模板时只给文字建议，按钮「改模板」先跳到模板页（`PrepView`），不自动改数据。
2. 新文件 `XTraining/Coach/CoachAction.swift`：
   - `enum CoachAction: Equatable { case logMeal(DietMeal, [Item]), logSets(String, [SetRow], unit), logWeight(Double) }`
   - `static func parse(_ text: String) -> (clean: String, actions: [CoachAction])`：把 ` ```xt-action ... ``` ` 块从正文里拿掉，JSON 解析失败就当没有（正文照常显示，不报错）。流式过程中半截代码块不要露出来（遇到 ` ```xt-action ` 开头之后的内容先不显示）。
   - 确认卡出来之前先查食物库：对 `log_meal` 的每一项用 `FoodDatabase.shared.search(name, limit: 1)`（再加用户自己的 `store.foods`）找同名食物，找到就用库里每 100g 的数值按 `grams` 重新算 kcal / 蛋白 / 碳水 / 脂肪，卡片这一行不加标记；找不到才用模型给的数，这一行后面加灰色小字「估算」。
   - `@MainActor func apply(_ a: CoachAction, store: Store)`：
     - `logMeal` → 每项一个 `MealEntry`（`day: Day.today`、`source: "coach"`、`unitLabel` 用 `qty`），调 `store.addMealEntry`。diet 开关关着就不出这个动作。
     - `logSets` → 追加到今天的训练（有正在进行的就加到那次，没有就新建一次当天训练），单位按 `WU` 转换。
     - `logWeight` → `store.logWeight(kg)`。
3. `CoachMsg` 加字段 `actions: [CoachAction]` 和 `actionState: [pending/done/dismissed]`。确认前不写任何数据。点「记下」后写入，卡片变成「已记下」，并在下一条消息前把新的快照带给模型（这样「今天还差 68g 蛋白」才对得上）。

### 第 3 步：对话界面重做（对照效果图右两台）

改 `CoachView.swift`：

1. 顶栏：左边「‹ 首页」返回，中间粉色圆头像「队」+「大队长」。模式切换（动作问诊 / 计划审计）和设置、清空收进右上「…」菜单，不再占顶栏。
2. 气泡：用户消息靠右、浅粉底（深色模式深酒红底）；大队长靠左、系统灰底（深色 `#1C1C1E` 一类）。圆角 18 左右，最大宽度约屏宽 75%。颜色从现有 `newPalette` 主题色里取，不要硬编码新的一套。
3. 动作卡（`log_meal`）：灰底卡片，顶部小字「帮你记成午餐，对吗？」，每项一行「名字 数量 ……… 约 xx kcal · 蛋白 xx g」，分隔线，最后一行粗体「合计」。下面两个等宽按钮：「记下」（浅粉底粉字）、「改一下」（灰底）。「改一下」把这次的内容回填到输入框让用户改了再发。`log_sets` / `log_weight` 同样的卡片结构。
4. 建议按钮：大队长回复里问「要我……吗？」时，模型可以在末尾加 ` ```xt-quick ["改模板","先不用"] ``` `，渲染成两枚胶囊按钮；点了就当用户发了这句话（「改模板」额外打开 `PrepView`）。
5. 输入栏：圆角输入框，占位「说一句，比如『卧推 80 公斤 8 个 3 组』」，右边粉色圆按钮。按钮三态：没字时是麦克风（按住说话，见第 3b 步）、有字时是发送、生成中是停止。
6. 空状态：保留现有介绍和示例问题，示例问题换成能体现「读全部数据」的：「中午吃了一碗牛肉面加两个鸡蛋」「卧推为啥俩月没涨」「我今天该练多重」。
7. 「大队长能看到的数据」（`CoachDataSheet`）：按第 1 步的分组列出来，每组一个开关（默认全开，存 `UserDefaults`，键 `xt.coach.share.<组名>`）。关掉的组 `render` 时直接跳过。这是隐私上必须有的：数据会发到用户自己填的模型服务商。
   - **第一次发 Apple 健康数据前要征得同意**：恢复（睡眠 / HRV / 静息心率）这一组第一次要进 `render` 时，弹一次说明「睡眠、心率变异性等 Apple 健康数据会发给你选的 AI 服务商（如 DeepSeek / Google），只用来给你训练建议」，按钮「同意」/「不发健康数据」。选不发就把这一组开关关掉；结果存 `xt.coach.healthConsent`，之后不再弹。App 审核指南 5.1.3 要求 HealthKit 数据给第三方前取得明确同意，现在做好，上架时不用返工。
8. 中英文：新文案全部进 `Localizable.xcstrings`，中文、英文都填。
9. **和 App 联动**（效果图 [`ai-coach-link.png`](ai-coach-link.png) 左两台）：
   - 顶栏下面一排横向可滑的数据胶囊「他正在看」：今天（如「腿日 2/4」或「休息日」）、已吃 kcal（diet 开时）、昨晚睡眠（同意健康数据时）、本周组数。数值直接取当前快照，不调模型；点某个胶囊打开对应页面（训练 / 饮食 / 睡眠 / 进步）。分享开关关掉的组，胶囊也不显示。
   - 回答里嵌 App 卡片：模型可以输出 ` ```xt-card {"type":"lift_trend","exercise":"卧推"} ``` `，App 用本地数据画一张小卡（标题「卧推 · 估算最大重量 · 12 周」、大数字 + 状态如「8 周持平」、折线，底部「在进步页打开 ›」）。第一期支持三种：`lift_trend`（主项 12 周走势）、`volume_week`（本周各部位组数）、`diet_today`（今天热量和三大营养素）。卡片里的数字全部来自本地快照，模型只给类型和动作名；动作名对不上就不显示卡片。
   - 跳转胶囊：模型可以输出 ` ```xt-jump ["prep","diet","diet_goal"] ``` `，渲染成浅粉底粉字胶囊「改训练模板 ›」「看饮食记录 ›」「设蛋白目标 ›」，点了直接打开对应页面。允许的目标写死一张表（`prep` 模板、`diet` 饮食今日、`diet_goal` 饮食目标、`progress` 进步页并定位到某动作、`supplements` 补剂柜、`log` 今天的训练记录），表外的忽略。跳转用 App 现有的导航方法，不新写一套路由。
   - `xt-card` / `xt-jump` 和 `xt-action` 一起由 `CoachAction.parse` 解析，同样的规则：坏 JSON 忽略、流式中半截不露出来。
   - 从其他页面进来要带上下文：训练记录页右下角浮动「问大队长这个动作」（`coachChat` 开时），点开对话时在快照里标记「正在看：深蹲，第 3 组」，输入框预填「这个动作……」。进步页动作详情、饮食今日页右上角「…」菜单各加一项「问大队长」，同样带上下文。

### 第 3b 步：语音（按住说话 + 大队长念出来）

1. **按住说话**：按住输入栏麦克风开始录，松开结束并自动发送；上滑取消。录音时输入栏变成波形 + 「松开发送，上滑取消」。用苹果自带语音识别：iOS 26 及以上用 `SpeechAnalyzer` / `SpeechTranscriber`（设备端），更早的系统用 `SFSpeechRecognizer` 并设 `requiresOnDeviceRecognition = true`；语言跟随 App 语言（中文 `zh-CN`、英文 `en-US`）。语音不上传、不保存录音。
2. **权限**：第一次按住时才请求麦克风和语音识别权限。`project.yml` 里的 `NSMicrophoneUsageDescription` 现在写的是「不使用」，要改成说明「用来按住说话和大队长对话」，并新增 `NSSpeechRecognitionUsageDescription`，中英文都进 `InfoPlist.xcstrings`。拒绝了就在输入栏上方提示一次「去设置打开麦克风」，麦克风按钮变灰。
3. **念出来**：大队长回复生成完后，用 `AVSpeechSynthesizer` 念正文（去掉代码块、卡片和来源，只念文字），声音用系统中文增强音质（没有就默认）。设置里加「念出回答」三档：关 / 戴耳机时念（默认）/ 总是念；判断耳机用 `AVAudioSession.currentRoute` 的输出端口。用户开始说话或点屏幕任意位置就停止朗读。音频会话用 `.playAndRecord` + `.duckOthers`，念的时候把正在放的音乐压低，念完恢复，不打断 Apple Music。
4. **练的时候不用看手机**：训练记录页开着时，说「做完了，8 个」「这组 82.5 公斤 6 个」会走第 2 步的 `log_sets`，确认卡出现在对话里，同时用一句语音复述「深蹲第 3 组 102.5 公斤 6 个，记下吗？」，说「记下」或「好」就确认，不用点。
5. 实时语音对话（像打电话、可打断）不在本期，后面单独做。

> 训练页每个动作下面的大队长跟练提示（效果图右两台，「第 3 组可以 102.5kg」）属于第三期「下一组建议」，本期不做；但浮动「问大队长这个动作」按钮本期要做。


### 第 4 步：首页「今日处方」卡（效果图左两台）

只改 `CoachHomeCard`（在 `CoachView.swift` 里），`HomeView` 里 `.coach` 分支不动。

1. 卡片头：「队」头像 +「大队长 · 今日处方」+ 小字「读了你的训练、睡眠、饮食和体重」。
2. 正文两三句（模型生成，只写文字，不出数字以外的处方）+ 三个标签：恢复（好 / 一般 / 差，按睡眠和 HRV 相对 30 天均值算，规则写死在本地，不靠模型）、「腿 · 第 2/4 天」（分化）、「本周腿 6 组」。
3. 动作列表：今天该练的动作，每行「名字 ……… 组 × 次 · 重量 增减」。**动作、组数、次数、重量全部在本地按规则算，不让模型定**：动作和组次取模板（`PrepStore.shared.plan` 今天那天）或分化；重量 = 上次同动作工作组的重量，恢复「好」且上次每组都做满目标次数 → 加一档（杠铃 2.5kg、哑铃 / 器械按 `plateCfg` 最小档，没有就 2.5kg），恢复「一般」→ 持平，恢复「差」→ 减约 5% 并取整到最小档；没历史的动作只显示组 × 次，不写重量。规则写成纯函数 `CoachRx.prescribe(snapshot:) -> [RxLine]` 方便测。增减按上次同动作对比，涨用绿、降用橙、持平灰（沿用 #78 加重 / 减重颜色）。
4. 「按这个开始训练」：把列表变成一次新训练打开记录页（走首页「开始训练」现有入口的同一个方法，不要另写一套）。
5. 下方「今天吃多少 · 大队长定的」三格：热量 / 蛋白质 / 碳水，数值来自 `store.dietGoal.target(for:)`，小字显示「练腿日 +200」「已吃 42g」等。diet 开关关着时这一块不显示。
6. 生成时机：每天第一次进首页且有 API Key 时，后台用一次非流式请求，把本地算好的处方和快照一起发给模型，只要模型返回 JSON `{"text":...}`（两三句解释为什么这么练，不许改数字），结果按日期缓存在 `UserDefaults`（`xt.coach.rx.<yyyy-MM-dd>`），当天不重复请求；下拉或卡片「…」里可以手动刷新。没 Key、失败、或超时 15 秒，就退回现在的一行摘要，不显示空卡。

### 第 5 步：联网搜索（DeepSeek 和 Gemini 都要）——单独第二个 PR

**先别做这一步。** 第 1–4 步一个 PR（`coach-v1`）测完、用户点头合进去之后，再从新的 `main` 拉 `coach-v1-web` 做这一步，单独一个 PR。原因：要重写 Gemini 接口，风险最大，分开出问题好查。

**动手前先核对模型名**：下面写的 DeepSeek 联网模型 `deepseek-flash` 以及请求字段没有被第二个人核对过，先打开官方文档确认模型名、工具名和流式字段，和这里不一致就以文档为准，并在 PR 描述里写明改了什么。

用户要求：DeepSeek 和 Gemini 都能联网，搜索都由服务商在他们那边执行，App 不自己接搜索服务。下面的接口格式是 2026-12-21 从官方文档核对的，动手前再看一眼文档有没有变：
DeepSeek <https://api-docs.deepseek.com/guides/web_tools>；Gemini <https://ai.google.dev/gemini-api/docs/google-search>、<https://ai.google.dev/gemini-api/docs/streaming>、<https://ai.google.dev/gemini-api/docs/interactions>。

1. **把发请求拆成「传输层」**。新文件 `XTraining/Coach/CoachTransport.swift`：

   ```swift
   protocol CoachTransport {
       func stream(system: String, history: [CoachTurn], web: Bool,
                   onEvent: @escaping (CoachStreamEvent) -> Void) async throws -> CoachReply
   }
   enum CoachStreamEvent { case text(String)          // 到目前为止的完整正文
                           case searching([String])   // 正在搜的关键词
                           case reading(String) }     // 正在读的网址
   struct CoachReply { var text: String; var sources: [CoachSource]; var raw: Data? }  // raw 用于下一轮原样回传
   struct CoachSource: Hashable, Codable { var url: String; var title: String; var site: String? }
   ```

   三个实现：
   - `OpenAICompatTransport`：就是现在 `CoachClient.stream` 的逻辑搬过来，硅基流动 / OpenAI / 自定义继续用它。`web` 参数忽略。
   - `DeepSeekTransport`：仍然是 `POST {baseURL}/chat/completions`（`https://api.deepseek.com/chat/completions`），`web == true` 时请求体加
     `"tools":[{"type":"deepseek_web_search"},{"type":"deepseek_read_url"}]` 和 `"thinking":{"type":"disabled"}`，并且**模型强制用 `deepseek-flash`**（官方目前只有它支持联网工具）。不要同时传 `web_search_options`（会 400）。
     流式解析：正文照旧读 `choices[0].delta.content`；`choices[0].server_tool_event` 里 `type == "call_started"` 时，`call.action.queries` → `.searching`，`call.action.url` → `.reading`；最后一个带 `finish_reason` 的 chunk 的 `delta` 里有完整的 `annotations`（`url_citation`，下标按 Unicode 码点算）和 `server_tool_calls`（`sources[].url/title/site_name`），从这里整理出 `sources`。
     多轮：上一轮助手消息要把 `server_tool_calls` 原样带回去（存在 `CoachReply.raw`）。
   - `GeminiTransport`：Gemini 改走原生 Interactions 接口，**不再走** `…/v1beta/openai` 兼容接口（兼容接口不支持搜索）。
     `POST https://generativelanguage.googleapis.com/v1beta/interactions`，请求头 `x-goog-api-key: <key>`、`Api-Revision: 2026-05-20`；请求体 `model`（用户设置里的模型）、`system_instruction`、`input`（把历史整理成多轮输入）、`"store": false`（不让 Google 保存对话）、`"stream": true`，`web == true` 时加 `"tools":[{"type":"google_search"}]`。
     流式是 SSE：`event_type == "step.start"` 且 `step.type == "google_search_call"` → `.searching(arguments.queries)`；`step.delta` 里 `delta.type == "text"` 累加正文；`model_output` 里文字块的 `annotations`（`type == "url_citation"`，有 `url`、`title`）整理成 `sources`；`google_search_result` 里的 `search_suggestions`（一段 HTML）存下来，见第 4 点。
     因为 `store:false`，不能用 `previous_interaction_id`，每次都带完整历史。
2. **设置**（`CoachSettingsView`）：加一行开关「联网搜索」，DeepSeek、Gemini 默认开；其他服务商这一行置灰，小字「这家服务商不支持联网」。DeepSeek 开着联网时小字说明「联网时使用 deepseek-flash 模型」。存 `UserDefaults` 键 `xt.coach.web.<provider>`。
3. **提示词**（`CoachClient.systemPrompt`）加一段：只有问到新研究、补剂 / 产品信息、比赛规则、新闻这类会变的东西才搜；问用户自己的训练、饮食数据不要搜；**搜索关键词里不要带用户的体重、伤病、体检数值等个人信息**；用了网上的内容要在句子里说明出处。
4. **界面**：
   - 生成中，大队长气泡上方显示一行灰字「正在搜索：xxx」/「正在读：域名」，有正文出来后消失。
   - 回答下面一排来源小胶囊（网站名或标题，最多 5 个，多了「+N」），点开用 `SFSafariViewController`。
   - Gemini 的 `search_suggestions`：按 Google 搜索落地服务的条款要求展示（用一个不可滚动、高度自适应的小 `WKWebView` 放在来源下面）。实施前读一遍条款 <https://ai.google.dev/gemini-api/terms>，按条款来，拿不准就在 PR 里写出来。
   - 「大队长能看到的数据」页底部加一句：「开了联网搜索时，搜索关键词会由 DeepSeek / Google 去搜。」
5. **出错兜底**：带工具的请求返回 400（比如模型不支持），自动去掉工具重试一次，回答下面小字「这个模型不支持联网，这次是离线回答」。不要静默失败。
6. `CoachChat.send` 改成按服务商选传输层，第 2 步的 `xt-action` 解析、第 3 步的界面都不变。

## 测试（`XTrainingTests/CoachV1Tests.swift`；第 8–10 条属于第二个 PR）

至少这些，全部不依赖网络和 HealthKit：

1. `render` 在数据齐全时包含今天、恢复、饮食、主项走势各段；超预算时按优先级砍，并出现「已省略」。
2. 关掉某个分享开关后，对应段落不出现在 `render` 结果里。
3. 主项走势：造 12 周卧推数据，检查每周最好一组和 1RM 计算。
4. `CoachAction.parse`：正常 JSON、坏 JSON、一条消息两个块、没闭合的半截块（流式中）四种情况。
5. `apply(.logMeal)` 后 `store.mealLog` 多了对应条目、`source == "coach"`；`apply(.logSets)` 在有 / 没有今天训练两种情况下都对；`apply(.logWeight)` 写进 `weights`。
6a. `CoachRx.prescribe`：恢复好且上次做满 → 加一档；一般 → 持平；差 → 减约 5% 取整；没历史 → 不给重量。
6b. 食物库优先：库里有的项用库数值、无「估算」；库里没有的用模型数值并标「估算」。
6c. 健康数据同意：没同意时 `render` 结果不含恢复段。
6d. `xt-card` / `xt-jump` 解析：合法、坏 JSON、表外目标、动作名对不上四种情况；卡片数字来自快照而不是模型。
6e. 数据胶囊：分享开关关掉的组不出现胶囊。
6f. 朗读文本清洗：代码块、卡片、来源不被念出来；「念出回答」三档的判断（用假的输出端口测）。
6. 恢复标签规则：睡眠 < 均值 80% 或 HRV < 均值 85% 为「一般」，两个都低为「差」。
7. 送审版：`FeatureFlags.coachChat == false` 时首页不出现大队长卡（现有 `InternalBuildTests` 的写法）。
8. 联网请求体：DeepSeek 开 / 关联网时的请求 JSON（开时有两个工具、模型是 `deepseek-flash`、没有 `web_search_options`）；Gemini 开 / 关联网时的请求 JSON（地址是 `/v1beta/interactions`、有 `store:false`、开时有 `google_search`）。请求体构造写成纯函数方便测。
9. 流式解析：用写死的 SSE 文本（照官方文档的样例）喂给 DeepSeek 和 Gemini 解析器，检查 `.searching` 事件、最终正文、`sources` 都对；中文正文里的引用下标按码点算对。
10. 400 兜底：模拟带工具请求 400，会去掉工具重试一次并标记「离线回答」。

现有测试（`CoachTests`、`CoachKBV6Tests`、`CoachPetTests`）要继续通过；如果改了 `CoachContext.build` 的签名，同步改这几个测试。

## 交付

- PR 描述附浅色 / 深色截图各 3 张：首页今日处方、对话里记一餐、问「卧推为啥俩月没涨」的回答。截图可以用 `screenshots.yml`。
- `gh workflow run tests.yml --ref coach-v1` 通过的运行链接。
- 不合并，不发 TestFlight。

## 验收清单（Claude 验收时逐条对）

- [ ] 只动了 `XTraining/Coach/`（含新的 `CoachTransport.swift`）、`Localizable.xcstrings`、`XTrainingTests/`、`SupplementsViews.swift` 的「问大队长」入口，训练记录页 / 进步页动作详情 / 饮食今日页里新增的「问大队长」入口，`project.yml` 与 `InfoPlist.xcstrings` 的麦克风和语音识别权限说明，以及（如需要）`Prep.swift` 的跳转入口；`HomeView.swift` 顶部和地球相关代码零改动
- [ ] 送审版编译路径下大队长完全不出现
- [ ] 在饮食页 / 训练页记一笔，回到对话马上问，大队长的回答用的是刚记的数据
- [ ] 系统提示里能看到睡眠、HRV、饮食、12 周组数、主项走势、模板、补剂体检（对应开关打开时）
- [ ] 提示长度有上限，超了按优先级砍
- [ ] 「大队长能看到的数据」每组能关，关了就不发
- [ ] 说「中午吃了一碗牛肉面加两个鸡蛋」出确认卡，点「记下」才写入饮食，写完下一轮回答用的是新数据
- [ ] 「卧推 80 公斤 8 个 3 组」能记进今天训练，单位正确
- [ ] 坏 JSON 不崩、不露出代码块
- [ ] 对话页、首页卡浅色 / 深色都和效果图一致
- [ ] 中英文文案都有
- [ ] DeepSeek、Gemini 都能联网：问「2026 年肌酸有什么新研究」会显示「正在搜索」，回答带来源胶囊，点开能看原网页
- [ ] 问自己的训练数据时不去搜；搜索关键词里没有体重、伤病等个人数据
- [ ] Gemini 走 Interactions 接口且 `store:false`；搜索建议按条款展示
- [ ] 硅基流动 / OpenAI / 自定义照常能用，联网开关置灰
- [ ] 今日处方的重量来自本地规则（改模型回复也不影响数字）
- [ ] 记饮食先查食物库，查不到的项标「估算」
- [ ] 第一次发健康数据前有同意弹窗，选不发后提示里没有睡眠 / HRV
- [ ] 补剂柜里是「问大队长」，没有二队长字样
- [ ] 对话顶部有「他正在看」数据胶囊，点了能跳到对应页
- [ ] 问「卧推为啥不涨」时回答里有本地画的走势卡，点「在进步页打开」能跳过去；跳转胶囊都能打开对应页面
- [ ] 训练页有「问大队长这个动作」，进对话时他知道在练哪个动作、第几组
- [ ] 按住说话能转文字发送，上滑能取消；不联网也能识别
- [ ] 戴耳机时回答会被念出来，念的时候音乐压低、念完恢复；说话或点屏幕就停
- [ ] 训练中说「这组 82.5 公斤 6 个」能出确认卡，说「记下」就记进去
- [ ] 麦克风和语音识别权限说明已更新，中英文都有
- [ ] 联网搜索在单独的第二个 PR 里
- [ ] 单元测试 workflow 通过
