# 修复：大队长把改模板的指令原样显示在对话里（交给反重力）

用户 2026-12-22 真机截图（TF 内部版，#88 合并之后）：大队长回答末尾出现一大段

````
```json
{"type":"edit_template","day":"thu","summary":"周四改四肢日：…","exercises":[…]}
```
````

原样显示在对话里，没有变成确认卡。下面同时有「这个模型不支持联网，这次是离线回答」。

- 从最新 `main` 拉分支 `fix/coach-json-block`，一个 PR，标题「修复大队长代码块漏出来、改模板没出确认卡」。
- 只改 `XTraining/Coach/CoachAction.swift`、`XTraining/Coach/CoachClient.swift`、`XTraining/Coach/CoachTransport.swift`（只加日志）、`XTrainingTests/`。不要碰 `HomeView.swift`、`RestTimer.swift`、`FeatureFlags`。
- 跑 `gh workflow run tests.yml --ref fix/coach-json-block`。**不要合并，不要发 TestFlight**。
- 优先级高于第三版剩下的 PR：现在任何「改模板 / 改饮食目标 / 记一餐」都可能这样漏出来、并且不生效。

## 原因（main @ 1d29b77 读代码确认）

1. **#88 压缩提示词时把代码块的写法丢了。** `CoachClient.systemPrompt` 的【你能做的】现在写成一张表：`- xt-action(改模板/确认卡): 改训练日 → {"type":"edit_template",…}`，只给了 JSON，**没有给出 ` ```xt-action ` 这种带标签的围栏示例**。#88 之前的提示词每条都带完整的 ` ```xt-action … ``` ` 示例。模型看不到标签写法，就按习惯写成了 ` ```json `。
2. **解析器只认 `xt-` 开头的标签。** `CoachAction.parseAll`（约 241 行）判断 `rawTag == "xt-action"` 等；标签是 `json` 时当作普通文字原样输出，所以 JSON 漏到界面上，也就没有生成确认卡（`approvalDrafts` 为空）。
3. 所以截图里这条**没有改到周四的模板**。顶部「有 1 件事等你确认」是线程里之前另一张还没处理的确认卡，不是这一条。下面「对，就这么排 / 下肢顺序再调调」是 `xt-quick` 快捷回复，点了只是替用户发出这句话，模型下一轮如果正确输出 ` ```xt-action ` 才会出确认卡，同意后才改。
4. 「这个模型不支持联网」：联网请求返回 400 后自动退回离线（#87 的兜底），和 JSON 漏出是两件事，但现在**看不到 400 的具体原因**（日志没记返回内容）。

## 怎么改

### 1. 提示词把围栏写法写死

- 【你能做的】表格前加一句硬规则：「代码块第一行必须是标签本身：` ```xt-action `、` ```xt-query `、` ```xt-quick `、` ```xt-card `、` ```xt-jump `、` ```xt-task `、` ```xt-memory `、` ```xt-used `。**不要写 ` ```json `，也不要不写标签**。代码块只放 JSON，不要在代码块里解释。」
- 表格下面给 2 个完整示例（带围栏原样写出来）：一个 ` ```xt-action ` 的 `edit_template`，一个 ` ```xt-quick `。
- 加单测：`systemPrompt` 的结果里包含字面量 ` ```xt-action\n{"type":"edit_template" ` 和「不要写 ```json」这条规则，防止以后再被精简掉。

### 2. 解析器兜底：认得出就照样处理

`CoachAction.parseAll` 里，标签是 `json`、`jsonc`、`javascript`、空标签（只有 ` ``` `）时，先把内容按 JSON 试着解析：

| 内容 | 当作 |
|---|---|
| 对象，`type` 是已知动作（`log_meal`、`log_sets`、`log_weight`、`edit_template`、`set_diet_goal`，以及第三版以后新增的动作） | `xt-action` |
| 对象，`type` 是已知查询（`diet_log`、`diet_stats`、`food_search`、`food_frequent`、`workout_log`、`exercise_history`、`template`、`diet_plan`） | `xt-query` |
| 对象，`type` 是 `plan_week` | `xt-task` |
| 对象，有 `op` 且 `op` 是 `add` / `update` / `remove` | `xt-memory` |
| 对象，`type` 是已知卡片（`lift_trend`、`volume_week`、`diet_today`、`template_progress`） | `xt-card` |
| 其他（解析失败、不认识的 type、数组） | 不动，照原样显示为代码 |

- 认出来的块从正文里去掉，和标准标签一样处理（出确认卡 / 跑查询 / 记记忆）。
- 流式过程中：遇到 ` ```json ` / ` ``` ` 开头但还没闭合的块，**先不显示**（和现在 `xt-` 半截块一样），闭合后再按上表决定是去掉还是显示。这样不会先闪一下 JSON 再消失。
- 用 `BugLog.add("Coach fence fallback tag=json type=edit_template")` 记一笔，方便看模型多常犯这个错。

### 3. 400 原因要看得见

- `CoachTransportRunner` 走 400 退回离线时，把服务商、模型、是否开思考、是否带工具，以及返回内容的前 300 个字记进 `BugLog`（去掉密钥）：`"Coach web 400 provider=deepseek model=deepseek-flash thinking=true tools=2 body=…"`。
- 回答下面的灰字从「这个模型不支持联网」改成更准确的「联网没成功，这次是离线回答」（400 不一定是模型不支持）。长按灰字能看到一行原因（服务商返回的错误信息，截短）。
- 用真密钥在模拟器上分别试 DeepSeek（简单问题 / 复杂问题，也就是思考关 / 开）和 Gemini 联网各一次，PR 描述里写清楚哪种组合会 400、原因是什么；如果是请求参数的问题就一起修掉。

## 测试（加进 `XTrainingTests/CoachV3Tests.swift` 或新建 `CoachFenceTests.swift`）

1. ` ```json ` 包着 `edit_template` → 生成 1 个确认卡草稿，正文里没有 JSON。
2. ` ```JSON `（大写）、空标签、` ```jsonc ` 同上。
3. ` ```json ` 包着 `{"type":"diet_log",…}` → 进 `queries`。
4. ` ```json ` 包着不认识的内容（比如一段配置示例）→ 原样保留在正文里。
5. 流式半截：文本停在 ` ```json\n{"type":"edit_` 时正文里不出现这段；补全闭合后生成确认卡。
6. 一条回答里同时有 ` ```xt-quick ` 和 ` ```json `（edit_template）→ 快捷回复和确认卡都有。
7. 系统提示包含围栏示例和「不要写 ```json」规则（见上）。
8. 400 兜底时 `BugLog` 里有那一行，且不含密钥。

## 验收清单

- [ ] 让大队长「把周四改成四肢日」，出现粉色描边的改模板确认卡，对话里看不到 JSON
- [ ] 点「同意」前模板不变，同意后周四变了，24 小时内能撤销
- [ ] 记一餐、记组、改饮食目标同样不漏代码块
- [ ] 生成过程中不会先闪出 JSON 再消失
- [ ] 联网失败时灰字写「联网没成功」，长按能看到原因；`BugLog` 有 400 详情；PR 写清楚 400 的原因
- [ ] 单元测试 workflow 通过
