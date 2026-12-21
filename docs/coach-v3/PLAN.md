# 大队长第三版：翻记录、查食物库、排明天吃什么（实施计划 / 交接）

写给实施方（反重力）。做完后由 Claude 按文末「验收清单」逐条验收。用户 2026-12-21 提出：让大队长能直接查看过去的饮食记录和食物库，帮忙记录明日饮食等。

- 仓库 `uclaodhifu/xtraining-ios`，从最新 `main`（已含 #81 第一期、#84 第二版）拉新分支 `coach-v3`。一个 PR，标题「大队长第三版：翻记录、查食物库、排明天吃什么」。
- 联网搜索（第一期计划第 5 步）**还没做**，单独开第二个 PR `coach-web`，按 [`docs/coach-v1/PLAN.md`](../coach-v1/PLAN.md) 第 5 步做，验收项沿用那份清单里联网的 4 条。两个 PR 互不依赖。
- 只在内部版生效：沿用 `FeatureFlags.coachChat`；饮食相关同时要求 `FeatureFlags.diet`。送审版行为不变。
- 编译测试只靠 `gh workflow run tests.yml --ref coach-v3`。**不要合并、不要发 TestFlight**。

## 不要碰 / 沿用

- 沿用：`CoachSnapshot` / `render`、`CoachAction`（`xt-action` 解析、半截块屏蔽、`apply`）、`resolveMealItems`（食物库优先 + 「估算」标记）、`CoachThreadStore`（一条主线程）、确认卡 + 24 小时撤销（`CoachApprovalEngine`）、分享开关 `CoachPrivacy`。只为接新功能改它们，不重写。
- `CoachKB`、`CoachPet`、`HomeView.swift`、`FeatureFlags` 现有值不动。
- 别的线程正在改 `XTraining/RestTimer.swift`（休息倒计时被心率误判），这个文件不要碰。

## 为什么要「按需查询」

快照（`render`）有 3500 字上限，只放今天和近 14 天的饮食平均，装不下几个月的饮食明细和整个食物库。所以这一期不往快照里硬塞，而是让大队长**需要时自己查**：模型先发一个查询块，App 在本机查完把结果交回给模型，模型再回答。所有查询都在手机上跑，不上传数据库。

选型：沿用现有的 ` ```xt-… ``` ` 代码块协议，不用各家的 function calling。原因是现有解析、半截块屏蔽都是这一套，而且硅基流动 / 自定义服务商的 function calling 支持参差不齐。

## 1. 查询协议 `xt-query`

1. 模型输出（可以一次多个，最多 3 个）：

   ````
   ```xt-query
   {"type":"diet_log","from":"2026-12-01","to":"2026-12-20"}
   ```
   ````

   支持的 `type`：

   | type | 参数 | 返回给模型的内容 |
   |---|---|---|
   | `diet_log` | `from`、`to`（最多 31 天） | 每天一行：热量 / 蛋白 / 碳水 / 脂肪 和当天目标；区间不超过 7 天时再列每餐每项（名字、份量、热量、蛋白） |
   | `diet_stats` | `from`、`to`（最多 90 天） | 日均热量和三大营养素、日均蛋白每公斤体重、达标天数、记录天数、最常吃的 10 样食物（次数） |
   | `food_search` | `q`（关键词）、`limit`（默认 8，最多 15） | 先用户食物库 `store.foods`、再内置 `FoodDatabase`：名字、每 100 g 营养、常用份量（`unitName` / `unitGrams`）、来源（我的 / 内置） |
   | `food_frequent` | `days`（默认 30） | 这段时间最常记的 15 样食物，带最近一次的份量 |
   | `workout_log` | `from`、`to`（最多 31 天），可选 `exercise` | 每次训练：日期、部位、每个动作的组（有 `exercise` 时只列这个动作） |
   | `diet_plan` | `day` | 那天已经排好的计划餐（见第 2 节） |

2. 新文件 `XTraining/Coach/CoachQuery.swift`：
   - `enum CoachQuery: Equatable`（上表六种），`static func parse(_:) -> [CoachQuery]`，复用 `CoachAction.parseAll` 的代码块切分（把 `xt-query` 加进已知块列表，正文里一样隐藏）。
   - `@MainActor static func run(_ q: CoachQuery, store: Store, today: String) -> String`：纯本地，返回给模型的文字，**每个查询结果最多 2500 字**，超了截断并写「（还有 N 天 / N 项没列出，缩小范围再查）」。日期非法、区间超限时返回一句说明而不是报错。
   - 权限：`diet_*`、`food_*`、`diet_plan` 要求 `FeatureFlags.diet` 且分享开关里「饮食」开着；`workout_log` 要求「训练」开着。没开就返回「用户关了 xx 数据，不能查」，模型据此回答。
3. 发送循环（改 `CoachThreadStore.send`）：
   - 一轮流式结束后，如果解析出 `xt-query`：把查询结果作为一条**不显示**的消息追加到发给模型的历史（`role: user`，内容以「【App 查询结果，用户看不到】」开头），再请求一次，结果继续写进**同一条**大队长回答（替换掉上一轮的正文）。
   - 最多连查 3 轮，第 3 轮还在查就停下，回答末尾加一句「查得有点多，你可以说具体点」。
   - 查询期间大队长回答位置显示一行灰字：「正在翻你 12/1–12/20 的饮食记录…」「正在查食物库：牛肉面」「正在看你的卧推记录…」。
   - 查询结果不进 `coach-thread.json` 的可见条目，但要存在那条回答的 `queries` 字段里（只存查询本身，不存结果），方便以后排查。
4. 提示词（`CoachClient.systemPrompt`）加规则：
   - 问到超过近 14 天的饮食、某天具体吃了啥、某种食物的营养、要按食物库排餐时，**先查再答**，不要凭快照猜，也不要编。
   - 记饮食、排计划时食物先 `food_search`，用库里的营养；库里没有才估算并照旧标「估算」。
   - 回答里引用查到的数字时要说是哪段时间的。

## 2. 排明天（及以后几天）吃什么

### 数据

1. `MealEntry` 加字段 `var planned: Bool = false`。`init(from:)` 里用 `decodeIfPresent`，旧数据默认 `false`，CloudSync 老版本读到新字段也不能崩（加单测）。
2. `Store`：
   - 现有的 `dietTotal(on:)` / `dietTotalByDay` / `dietToday` **只算 `planned == false`**（计划不算已吃）。
   - 新增 `plannedEntries(on:)`、`plannedTotal(on:)`、`markPlannedEaten(_ id:)`（`planned = false`、`createdAt = now`，如果那天不是今天就把 `day` 改成今天）、`removePlanned(_ id:)`。
   - 快照 `CoachSnapshot.Diet` 加 `tomorrowPlanned: Nutrition?` 和 `todayPlannedLeft`（今天还没吃的计划餐），`render` 里一行带过。
3. 计划最多排到今天往后 7 天；过了那天还没点「吃了」的计划，第二天自动清掉（启动时清，不进历史统计）。

### 大队长动作

`CoachAction` 加两种（都要确认卡，同意前不写）：

- `plan_meals`：`{"type":"plan_meals","day":"2026-12-22","meals":[{"meal":"breakfast","items":[{"name":"燕麦","qty":"1 碗","grams":60,"kcal":230,"protein":8,"carb":40,"fat":4}]},…]}`
  - 每项走 `resolveMealItems`，命中食物库就用库里的营养。
  - 写入时 `planned = true`、`source = "coach"`。同一天同一餐已有计划时，确认卡上写「会替换掉原来的早餐计划」。
- `mark_eaten`：`{"type":"mark_eaten","day":"2026-12-22","meal":"breakfast"}`（用户说「早饭按计划吃了」）→ 把那餐计划全部转成已吃。确认卡列出要转的项。

### 确认卡（`plan_meals`）

- 标题「帮你排了 12 月 22 日（周二 · 练腿）的饮食，对吗？」——练什么从分化计划 / 模板推出来，休息日写「休息日」。
- 按早 / 午 / 晚 / 加餐分组，每项一行「名字 份量 ……… xx kcal · 蛋白 xx g」，未命中食物库的标「估算」。
- 底部合计和那天目标对比：「合计 2,450 / 2,600 kcal · 蛋白 152 / 150 g」，达标绿字、差太多（< 90%）橙字。目标用 `store.dietGoal.target(for: 那天的部位, latestWeightKg:)`。
- 按钮「放进计划」「改一下」。同意后 24 小时内可撤销（接进现有 `CoachApprovalEngine`）。

### 饮食页（`DietViews.swift` 今日页，只加不改原有布局）

1. 日期胶囊允许往后翻到今天 + 7 天（现在 `canGoNextDay` 只到今天）。未来日期的页面标题写「明天」/「12 月 23 日」，顶部小字「计划」。
2. 未来日期：只显示计划餐（灰底卡片，右上角小标签「计划」），每项可左滑删除；下面一行「让大队长排」按钮（`coachChat` 开时）打开大队长并预填「帮我排一下 X 月 X 日吃什么」。
3. 今天：已吃的照旧；还没吃的计划项显示在对应餐下面，浅灰 + 「吃了」小按钮，点了调 `markPlannedEaten`。圆环 / 进度只算已吃。
4. 过去的日期：不显示计划。

### 提醒（可选，接 v2 的 `CoachNotifier`）

「他什么时候来找你」加一个开关「明天吃什么」，默认关：每晚 21:00 如果明天没有任何计划，发一条「要不要我把明天吃什么排好？」，点开进对话并预填。计入每天最多 2 条的上限。

## 3. 存进食物库

用户说「这个牛肉面以后就按 560 卡 28 克蛋白算」→ 动作 `save_food`：`{"type":"save_food","name":"牛肉面","unitName":"碗","unitGrams":500,"per100":{"kcal":112,"protein":5.6,"carb":15,"fat":3}}`（模型也可以只给一份的营养，App 换算成每 100 g）。

- 确认卡「存进我的食物库？」显示名字、一份多少、每份营养。同名已存在时写「会更新你库里的『牛肉面』」。
- 写入 `store.foods`，`source = "大队长"`；更新已有项时把改动字段记进 `edited`。
- 同意后 24 小时内可撤销。

## 4. 跳转和入口

- `CoachJumpTarget` 加 `dietDay`（带日期参数，跳到饮食页那一天，包括未来日期）和 `foodLibrary`（跳到食物库页）。`xt-jump` 的 JSON 支持 `{"to":"diet_day","day":"2026-12-22"}`。
- 饮食页「…」菜单里现有的「问大队长」，在未来日期时预填改成「帮我排一下这天吃什么」。
- 食物库页（`DietLibraryViews.swift`）顶部菜单加「问大队长」（`coachChat` 开时），预填「我的食物库里哪些适合加餐」。

## 5. 隐私

- 「大队长能看到的数据」页「饮食」那一组的说明改成「今天的饮食、近 14 天平均；需要时会查更早的记录和你的食物库」。
- 查询结果只发给用户自己设置的模型服务商，和现在一样受分享开关控制。

## 测试（`XTrainingTests/CoachV3Tests.swift`）

全部不依赖网络：

1. `CoachQuery.parse`：六种类型、坏 JSON、超过 3 个只取前 3 个、和 `xt-action` 混在一起、流式半截块不露出。
2. `run(.dietLog)`：7 天内带每餐明细、8–31 天只有每天一行、超过 31 天返回说明；结果超 2500 字截断并有提示。
3. `run(.dietStats)`：日均、蛋白每公斤、达标天数、最常吃排序正确；计划餐不算进去。
4. `run(.foodSearch)`：用户食物库排在内置前面；`limit` 生效；没结果返回说明。
5. 分享开关关掉饮食后，`diet_*` / `food_*` 都返回「不能查」。
6. 发送循环：模拟模型第一轮发查询、第二轮回答，最终那条回答只有第二轮正文；连发 3 轮查询后停下并加提示。（把流式请求做成可注入的闭包来测。）
7. `MealEntry` 老 JSON（没有 `planned`）能解出来且为 `false`；新 JSON 来回编码不丢字段。
8. `dietTotal(on:)` 不含计划餐；`markPlannedEaten` 后计入今天；过期计划启动时被清掉。
9. `plan_meals` 确认前不写数据；同意后写入 `planned = true`；替换同餐旧计划；撤销恢复原样。
10. `mark_eaten`、`save_food`（新建 / 更新同名）及撤销。
11. 确认卡合计和那天目标对比：练腿日 / 休息日目标不同。
12. 送审版：`FeatureFlags.diet` 关时没有计划餐（送审版饮食本来就关），`coachChat` 关时饮食页和食物库页没有「让大队长排」「问大队长」。

现有 `CoachV1Tests`、`CoachV2Tests`、`DietTests`、`DietV4Tests` 要继续通过。

## 交付

- PR 描述附白天 / 夜间截图各 3 张（`screenshots.yml`）：
  1. 问「我这个月蛋白平均吃够了吗」，显示「正在翻你的饮食记录…」后给出带日期范围的回答；
  2. 「帮我排一下明天吃什么，尽量用我食物库里的」→ 计划确认卡（含目标对比、估算标记）；
  3. 饮食页翻到明天，看到计划餐；今天页里计划项带「吃了」按钮。
- 单元测试 workflow 通过的链接。不合并，不发 TestFlight。

## 验收清单（Claude 验收时逐条对）

- [ ] 只动了 `XTraining/Coach/`、`Diet.swift`（`MealEntry.planned`）、`Store.swift`（计划相关方法和统计口径）、`DietViews.swift` / `DietTodayViews.swift` / `DietLibraryViews.swift`（入口和未来日期）、`Localizable.xcstrings`、`XTrainingTests/`；`HomeView.swift`、`RestTimer.swift`、`FeatureFlags` 零改动
- [ ] 送审版完全没有大队长和计划餐（计划餐跟 `diet` 开关走，「让大队长排」还要 `coachChat`）
- [ ] 问一个月前某天吃了什么，大队长先查再答，数字和饮食页一致，不编
- [ ] 问「这个月蛋白平均够不够」，回答写明日期范围，数字和 `diet_stats` 一致
- [ ] 查询过程有「正在翻…」提示，查询块不露出来，查询结果不显示给用户
- [ ] 关掉「饮食」分享后大队长说查不了，不会偷偷查
- [ ] 排明天吃什么：先查食物库，能对上的不标估算；确认卡有和那天目标的对比
- [ ] 点「放进计划」前饮食页没有变化；放进去后翻到明天能看到；撤销后消失
- [ ] 计划餐不算进已吃热量、不算进晨报 / 处方的蛋白进度
- [ ] 今天的计划项点「吃了」后才计入；说「早饭按计划吃了」出确认卡
- [ ] 「以后牛肉面按 560 卡算」能存进食物库，下次记牛肉面直接用这个值
- [ ] 老版本数据升级后饮食记录一条不少
- [ ] 中英文文案齐全；白天 / 夜间都正常
- [ ] 单元测试 workflow 通过
- [ ] 联网搜索在单独的 `coach-web` PR 里（另行验收）
