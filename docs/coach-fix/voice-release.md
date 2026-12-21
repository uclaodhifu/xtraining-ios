# 修复：大队长「按住说话」松开后不发送（交给反重力）

用户 2026-12-21 真机反馈：按住麦克风说话，松开后什么都没发出去。

- 从最新 `main` 拉分支 `fix/coach-voice-release`，一个 PR，标题「修复大队长按住说话松开不发送」。
- 只改 `XTraining/Coach/CoachVoice.swift`、`XTraining/Coach/CoachView.swift`、`XTraining/Coach/CoachThread.swift`（埋点）、`XTraining/BugLog.swift`（头部加一行）、`Localizable.xcstrings`、`XTrainingTests/`。不要碰 `RestTimer.swift`、`HomeView.swift`、`FeatureFlags`。
- 跑 `gh workflow run tests.yml --ref fix/coach-voice-release`。**不要合并，不要发 TestFlight**。
- 这个修复和第三版的 4 个 PR 互不依赖，可以先做。

## 原因（main @ b09927a 的代码）

一共 4 处，第 1、2 处最可能是用户碰到的：

1. **松开时文字还没出来就被取走了。** `CoachVoiceManager.finishRecording`（`CoachVoice.swift` 约 217 行）一进来就读 `liveTranscript`，然后才去停录音、让识别器收尾。识别结果比声音晚一点到：iOS 26 的 `SpeechAnalyzer` 只有在 `finalizeAndFinishThroughEndOfInput()` 之后才给最终结果，`SFSpeechRecognizer` 也要 `endAudio()` 之后才补齐最后几个字。说一句短话马上松手时，这时 `liveTranscript` 往往还是空的，`!finalText.isEmpty` 不成立，于是什么都不发，也没有任何提示。
2. **录音还没真正开始就松手，会被直接忽略。** `startRecording` 先异步请求权限、再异步启动识别器，`isRecording` 要等这些都做完才变成 true（iOS 26 那条路还要等 `supportedLocale`、`prepareToAnalyze`，可能要接近 1 秒）。这之前松手，`finishRecording` 第一行 `guard isRecording else { return }` 直接返回；随后识别器照样启动，麦克风一直开着，界面停在「松开发送」，下一次按也乱了。第一次用时弹权限框，手指一定会在开始前离开，这种情况每次都会发生。
3. **最终结果被丢掉。** `modernStopHandler` 里 `finalize` 之后马上 `resultsTask.cancel()`，最后一段 final 结果可能还没读到就被取消。
4. **识别器起不来时没有任何反馈。** `startLegacyRecognizer` 里 `SFSpeechRecognizer` 不可用或 `audioEngine.start()` 失败时静默返回；`requiresOnDeviceRecognition = true` 在没有离线中文模型的手机上也可能直接没结果。用户看到的就是「按了没反应 / 松开没发送」。

另外：大队长是用 sheet 弹出来的，按住麦克风往下拖时可能被 sheet 的下拉关闭手势抢走，`onEnded` 不触发。

## 怎么改

### 1. `CoachVoiceManager` 改成明确的状态机

```swift
enum VoiceState: Equatable { case idle, starting, recording, finishing }
@Published private(set) var state: VoiceState = .idle
var isRecording: Bool { state == .starting || state == .recording }   // 界面上「正在听」用这个
private var pendingStop: (cancelled: Bool, onTranscript: (String) -> Void)?
```

- `startRecording()`：只在 `idle` 时进入 `starting`，界面马上切成录音态（波形 + 「松开发送，上滑取消」），不要等识别器起来。权限被拒 → 回到 `idle`、`permissionDenied = true`。识别器启动成功 → `recording`；启动失败 → 回到 `idle` 并给出第 4 点的提示。
- `finishRecording(cancelled:onTranscript:)`：
  - `starting` 时：记下 `pendingStop`，等启动完成后立刻走正常的结束流程（如果是第一次弹权限框，权限给了之后不要自动开始录，直接回到 `idle` 并提示「已开启，再按住说一次」）。
  - `recording` 时：进入 `finishing`，**先停音频输入、让识别器收尾、等最终结果，再取文字**：
    - 旧识别器：`audioEngine.stop()`、`removeTap`、`speechRequest.endAudio()`，然后等 `recognitionTask` 回调里 `result.isFinal == true` 或出错，最多等 1.5 秒；**不要**在这之前 `speechTask.cancel()`。
    - iOS 26：`continuation.finish()`、`await analyzer.finalizeAndFinishThroughEndOfInput()`，然后 `await resultsTask.value`（等结果流自己结束），最多等 1.5 秒，超时才 cancel。
    - 收尾后取 `liveTranscript`（去掉首尾空白）。`cancelled` → 丢弃；非空 → `onTranscript`；空 → 提示「没听清，再说一次」。
    - 最后回到 `idle`，`deactivateSessionIfIdle()`。
  - `idle` / `finishing` 时忽略。
- 等待用带超时的方式写成一个小工具函数（`withTimeout(seconds:operation:)`），超时也要保证回到 `idle`，不能卡在 `finishing`。

### 2. 起不来时要有提示，并提供不离线的兜底

- 旧识别器 `recognizer == nil`、`!recognizer.isAvailable` 或 `audioEngine.start()` 抛错：回到 `idle`，输入栏上方出一条和现在「去设置打开麦克风」一样样式的提示「语音识别暂时用不了，可以先打字」，3 秒后消失。
- `recognizer.supportsOnDeviceRecognition == false` 时：不要强制 `requiresOnDeviceRecognition = true`，改成走苹果的在线识别，并在第一次这样用时提示一次「这台手机没有离线中文识别，这次用了苹果在线识别」。（第一期验收项「不联网也能识别」只对支持离线的手机成立，PR 描述里写清楚。）

### 3. 输入栏（`CoachView.swift` 约 1820 行的 `DragGesture`）

- 录音态的显示改用 `voice.isRecording`（含 `starting`），按下立刻有反馈。
- `finishing` 时麦克风按钮显示一个小转圈，文字「正在识别…」，期间不能再按。
- 给 `CoachView` 加 `.interactiveDismissDisabled(voice.isRecording || voice.state == .finishing)`，防止按住往下拖时把页面关掉、松开事件丢失。
- `isHoldingMic` 在 `onDisappear` 和 App 进后台时重置，并调用 `finishRecording(cancelled: true)`，避免麦克风一直开着。

### 4. 发出去之后

`handleVoiceTranscript` 不变：说「记下 / 好」确认最近的确认卡，其他照常 `send`。没设置 API Key 时 `send` 会打开设置页，这时先把识别出的文字填进输入框（`text = spoken`），设置完回来还能发。

## 5. 诊断日志里看不到语音：补埋点

用户 2026-12-21 23:46 发来的「问题录制」日志（1.0.1 (121)，iPhone18,2，iOS 27.2.1）里一条语音或大队长相关的记录都没有，原因有三个：

- 头部的 `Input: Keyboard` 是**训练记录页的录入方式**（数字手写 / 全手写 / 键盘，来自 `InputMode.key`），跟语音无关，不代表没用语音。
- `TapSpy` 只在手指按下时记一条 `Tap (x,y)`，不记按住多久、什么时候松开，所以按住说话在日志里只是一个普通的 Tap。
- 大队长页面没有 `trackPerfPage`，卡顿记录里的页面只会显示「首页」「我」；`CoachVoice.swift` / `CoachThread.swift` 里也没有任何 `BugLog.add`。

要补（只在 `#if INTERNAL` 下记，**不记说话内容和发出去的文字**，只记长度）：

| 位置 | 记什么 |
|---|---|
| `CoachView` | `.trackPerfPage("大队长")`；打开 / 关闭时 `BugLog.add("Coach open from=<入口>")` / `"Coach close"` |
| 麦克风 `DragGesture` | 按下 `"Mic down"`；松开 `"Mic up held=1.2s cancelled=false"` |
| `CoachVoiceManager` | 每次状态变化 `"Voice state starting→recording"`；权限结果 `"Voice perm mic=granted speech=authorized"`；用了哪条识别 `"Voice engine=analyzer|legacy-ondevice|legacy-online"`；启动失败 / 识别出错带错误码 `"Voice error <domain>/<code>"`；收尾结果 `"Voice result len=14 waited=0.4s"` 或 `"Voice result empty"` / `"Voice finish timeout"` |
| `handleVoiceTranscript` / `send` | `"Coach send via=voice|keyboard len=14"`；被拦下时写原因：`"Coach send blocked=noKey|healthConsent|busy|empty"` |
| `CoachThreadStore.send` | 请求开始 / 结束：`"Coach request provider=deepseek ok=true 3.2s"`，失败带 HTTP 状态码 |
| 输入框 | 获得 / 失去焦点 `"Coach input focus=true"` |

`BugLog.header` 再加一行 `Coach: provider=<服务商> key=<有/无> voice=<上次用的识别方式>`（不写密钥本身）。

加单测：`BugLog` 里录一次按住说话的假流程，检查上面几条按顺序出现，且日志里没有识别出来的原文。

## 测试（`XTrainingTests/CoachVoiceTests.swift`）

把识别器抽成协议（`protocol CoachSpeechEngine { func start() async throws; func finish() async -> String }`），测试里用假的实现，不碰真麦克风：

1. 说完立刻松手：假引擎在 `finish()` 里过 0.3 秒才返回「卧推 80 公斤」，`onTranscript` 收到这句话。
2. 启动中就松手：假引擎 `start()` 要 0.5 秒，0.1 秒时调 `finishRecording`，启动完成后走结束流程，状态最终回到 `idle`，引擎被停掉。
3. 上滑取消：`cancelled = true` 时不调用 `onTranscript`。
4. 识别为空：不调用 `onTranscript`，并发出「没听清」提示。
5. 引擎 `finish()` 一直不返回：1.5 秒后超时，状态回到 `idle`。
6. 引擎 `start()` 抛错：回到 `idle`，发出「语音识别暂时用不了」提示。

## 验收清单

- [ ] 说一句短话（「卧推 80 公斤 8 个 3 组」）马上松手，能发出去，确认卡照常出现
- [ ] 第一次用弹权限框，允许后提示再按一次，再按就正常
- [ ] 按下后很快松手不会让麦克风一直开着（状态栏橙点会消失）
- [ ] 上滑取消不发送
- [ ] 什么都没说就松手，提示「没听清」
- [ ] 按住往下拖不会把大队长页面关掉
- [ ] 不支持离线中文的手机也能识别，并提示用了在线识别
- [ ] 再录一次「问题录制」，能看到 Mic down / up、语音状态、识别方式、结果长度和发送结果，看不到说话原文
- [ ] 单元测试 workflow 通过
