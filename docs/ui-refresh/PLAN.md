# 界面和交互优化（实施计划 / 交接）

写给实施方（反重力）。每个 PR 都由 Claude 按文末「验收清单」验收。PR 1 已合并（#89），PR 2 起对照的代码是 `main @ cf3a871`。开工前先读 `CLAUDE.md` 和最新的 `specs/ui-rules.md`。

目标：用起来像苹果自带的 app。点得少、点错能反悔、每一步都有回应。

## 用户已经定下的（不要改）

1. **首页顶部的 X 大卡任何状态都不能缩小。** `HomeView.heroBannerHeight = 281` 不动，X 图形、56pt 白按钮、32 号标题都不动。
2. **首页「开始训练」还是先进第二页**（`StartTrainingView`），不要改成点一下直接开练。`homeHeroOpensStartPage` 不动。
3. 不做超级组，不做「换个动作」。
4. 首页现有的模块一个都不删，9 个习惯格子都留在首页。
5. 界面规则看 `specs/ui-rules.md`：一个强调色（首页小卡例外，用 `HomeChipColor` 分类配色）、最小字号 12、卡片圆角 28、文案短、不写「智能 / AI」、不加感叹号。

三条全 app 规矩：

- **同一个手势到哪都一样**：左滑是删除，点卡片是看详情，「…」里是更多操作。
- **能撤销的就不弹窗问**：只有删整次训练、清空数据、注销这类大事才确认。
- **每次点都有回应**：打勾 `Haptic.tap(.medium)`，破纪录 `Haptic.success()`，数字用 `.contentTransition(.numericText())`，卡片用弹簧动画。系统开了「减弱动态效果」时（`Motion.reduce`）只做淡入淡出。

## 效果图

| 图 | 内容 |
|---|---|
| `1-log.jpg` | 记录训练：现在 / 改后 / 点「…」 |
| `6-log-new.jpg` | 打勾后指向下一组 / 计时动作 / 练完小结 |
| `5-home.jpg`、`5-home-dark.jpg` | 首页：练之前 / 练到一半 / 练完后，夜间 |
| `7-home-full.jpg` | 首页从头滑到底，右边标了每块的变化 |
| `2-start.jpg` | 开始训练第二页 |
| `3-add.jpg` | 加动作、动作库多选 |

图里的字体、图标是替代品，做的时候用 app 自己的 SF 字体和 SF Symbols。数字是示例。图和文字不一致时以文字为准，文字和 `specs/ui-rules.md` 不一致时以规则为准。

## 分 4 个 PR，按顺序做

| PR | 分支 | 内容 |
|---|---|---|
| 1 | `ui-log` | 记录训练页的交互 |
| 2 | `ui-timed-summary` | 计时动作 + 练完小结 |
| 3 | `ui-home` | 首页跟着训练状态变 |
| 4 | `ui-start-add` | 开始训练第二页、加动作、全 app 统一左滑和撤销 |

PR 2、3、4 连着做，不用等前一个合并，但要分成 3 个 PR，一个叠在一个上面：

- `ui-timed-summary` 从最新 `main` 拉，PR 目标是 `main`。
- `ui-home` 从 `ui-timed-summary` 拉，PR 目标是 `ui-timed-summary`。
- `ui-start-add` 从 `ui-home` 拉，PR 目标是 `ui-home`。
- 前一个的单测没过，先修好再做下一个。前面的分支有验收修改时，把它合进后面的分支。
- 前一个合并进 `main` 后，把下一个 PR 的目标改成 `main`。
- PR 合并后不要再往旧分支推，补改动要新开 PR。

单测改完一批再跑。每个都跑 `gh workflow run tests.yml --ref <分支>`，并跑 `screenshots.yml`（`internal=true`）出白天和夜间截图贴进 PR。**不要合并，不要发 TestFlight。**

所有新文案都要进 `Localizable.xcstrings`，中英文都填，状态 `translated`（`tests.yml` 会检查）。PR 85（休息倒计时提前停止）也改 `RestTimer.swift`，如果它先合并了，以它的逻辑为准，不要覆盖。

---

## PR 1：记录训练页（`EntryView.swift`、`AutoRest.swift`、`RestTimer.swift`）

### 1.1 打勾后指向下一组

现在的问题：

- `currentActiveSetID` 永远指向全场第一个没打勾的组。用户先练第二个动作时，高亮还停在第一个动作。
- `startRestTimer` 里 `nextSet` 在最后一组时取的是**自己**，所以一个动作练完，锁屏和语音报的「下一组」是错的。
- 休息条不写下一组是什么，动作练完也不会自动滚过去。

**第 1 步**，在 `AutoRest.swift` 加纯函数，高亮、休息条、锁屏都用它：

```swift
struct NextUp: Equatable {
    let exerciseID: UUID
    let setID: UUID
    let exerciseIndex: Int
    let setIndex: Int
}

extension AutoRest {
    /// 下一组：先找 anchor 这个动作里没打勾的，再往后找，最后回到前面漏掉的
    static func nextUp(in exercises: [Exercise], anchor: UUID?) -> NextUp? {
        guard !exercises.isEmpty else { return nil }
        let start = anchor.flatMap { id in exercises.firstIndex { $0.id == id } } ?? 0
        for k in 0..<exercises.count {
            let xi = (start + k) % exercises.count
            let ex = exercises[xi]
            guard !ex.isCardio, let si = ex.sets.firstIndex(where: { !$0.isDone }) else { continue }
            return NextUp(exerciseID: ex.id, setID: ex.sets[si].id, exerciseIndex: xi, setIndex: si)
        }
        return nil
    }
}
```

**第 2 步**，`EntryView`：

- 加 `@State private var lastDoneExerciseID: UUID?` 和 `@State private var scrollTarget: UUID?`。
- `currentActiveSetID` 改成 `AutoRest.nextUp(in: workout.exercises, anchor: lastDoneExerciseID)?.setID`。
- `toggleSetDone`（打勾时）和 `finishCurrentSetFromLiveActivity` 里设 `lastDoneExerciseID = exID`，要在开始休息之前设。
- `finishCurrentSetFromLiveActivity` 找目标组时也改用 `nextUp`，anchor 优先用 `RestTimer.shared.currentExercise` 对应的动作。现在它自己找一遍，换动作时会和高亮对不上。
- `toggleSetDone` 打勾后：下一组在**另一个动作**里时，0.35 秒后设 `scrollTarget = next.setID`。`entryScrollHost` 的 `ScrollViewReader` 里监听：

```swift
.onChange(of: scrollTarget) { _, id in
    guard let id else { return }
    withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { proxy.scrollTo(id, anchor: .center) }
    scrollTarget = nil
}
```

  同一个动作里不滚动，免得画面跳。用户正在输入（`writing != nil`）时也不滚。

**第 3 步**，`startRestTimer`：

- `nextSet` 改成用 `nextUp` 找到的组；重量或次数是空的，用输入框里的灰字提示值：`prevHint(lookupHistory(for: name).prevExercise, setIndex, in: sets, \.w, "", inLb:)`。
- 没有下一组（全练完了）时传 `nextWeight: nil, nextReps: nil`。
- `RestTimer.begin` 加两个有默认值的参数，老调用不用改：

```swift
nextExercise: String? = nil,   // 下一组属于另一个动作时才传
nextSetLabel: String? = nil,   // SetRow.displayLabel 的结果，如 "3"、"W"
```

  存成 `@Published private(set)`。`begin(_:)` 每次都整体覆盖，`endWorkoutActivity()` 里清空，`seedDemo` 也加上。**`stop()` 里不要清空**：休息一结束锁屏卡就切到「做组中」，这时「下一组」就是正在做的这组，还要继续显示。
- 锁屏：`RestAttributes.ContentState` 加 `var nextExercise: String? = nil`（可选，老卡片能照常解码）。有值时，休息中的「下一组」那行前面加动作名；「做组中」的标题直接显示这个动作名，不再显示上一个动作。组号同样要跟着换：`nextSetIndex` 现在是「刚做完的组号 + 1」，换动作时会错，所以 `ContentState` 再加可选的 `nextIndex: Int?`、`nextTotal: Int?`，有值时 `nextSetIndex`、`compactSetText`、`lockTitle` 优先用它们。`RestAlert.restFinished` 语音报的动作名用 `nextExercise ?? exercise`。

**第 4 步**，`RestBar` 倒计时那一支改成两行：

- 第一行 15 号：灰色「下一组」、加粗「卧推 97.5 kg × 8」、右边灰色「第 3 组」。太长时动作名截断，重量和次数不能截断。
- 第二行就是现在的倒计时、−15s、+15s、跳过，三个按钮高度改 44。
- 全练完时第一行写「都练完了，点右上角保存」。
- 没有下一组信息（手动点休息时长）时只显示第二行，高度和现在一样。

现在的 `autoRestNotice` 浮条（「第 3 组完成 · 已自动开始休息」）和第一行重复，删掉，连同 `autoRestNoticeTask`、`showAutoRestNotice`、`autoRestBanner`。截图用的 `log-autorest` 场景改成给 `seedDemo` 传下一组。

### 1.2 每组一行：点得准、看得全（`SetLineView`）

- ✓：看得见的圆 30，点击区域 `frame(width: 44, height: 44).contentShape(Rectangle())`。表头的 ✓ 列同步改 44。
- 组号按钮点击区域也放大到高 44，宽度保持 28。
- 已打勾的数字现在是「97.5+12.5」左右排，挤成「13…」。`doneValueLabel` 的 `HStack` 改成 `VStack(spacing: 1)`：上面数字 17 号粗，下面差值 12 号。数字加 `.contentTransition(.numericText())`。
- 列宽：重量 76 → 84，次数 54 → 60（挂片 112 不变），表头同步。375 宽的手机上「上次」列会变窄，靠已有的 `minimumScaleFactor(0.75)`，要在 iPhone SE 截图里确认没有「…」。
- 打勾行高会变成 56，未打勾行也一样高，避免打勾时整页跳动。

### 1.3 左滑删一组，能撤销

现在只能长按（`contextMenu`）。保留长按，加左滑。

- 页面是 `ScrollView` 不是 `List`，用不了 `swipeActions`。新文件 `SwipeToDelete.swift`，做成 `ViewModifier`，后面 PR 4 也要用。
- 用 `UIPanGestureRecognizer`（`UIViewRepresentable` 包一层），在 `gestureRecognizerShouldBegin` 里判断：`abs(velocity.x) > abs(velocity.y) * 1.5` 且向左才开始。**不要用 SwiftUI 的 `DragGesture`**，它在 `ScrollView` 里会抢上下滚动。
- 松手时滑过 84pt 停在露出红色「删除」；滑过行宽 55% 直接删，过线时 `Haptic.tap(.medium)`。同一时间只有一行是打开的，滚动或点别处自动收回。
- 手写板或键盘打开时不响应。不能影响长按拖动动作卡排序（`.draggable`）。
- 旁白用户用 `.accessibilityAction(named: "删除这组")`。
- 横屏（`landBody`）不加左滑，保留长按。

撤销，新文件 `UndoBar.swift`：

```swift
struct UndoItem: Identifiable {
    let id = UUID()
    let message: String          // 「已删除第 3 组」
    let restore: () -> Void
}
```

- `EntryView` 加 `@State private var undo: UndoItem?`，显示在 `bottomInsetBar` 休息条上方：胶囊，左边文字，右边强调色「撤销」。5 秒后自动消失；又删一个就换成新的；开了旁白时停 10 秒。
- 恢复时**只把删掉的那一样插回去**，不要拿整个 `workout` 旧快照覆盖，否则这 5 秒里新填的数会丢：

```swift
private func deleteSet(exID: UUID, setID: UUID) {
    guard let xi = workout.exercises.firstIndex(where: { $0.id == exID }),
          let si = workout.exercises[xi].sets.firstIndex(where: { $0.id == setID }) else { return }
    let removed = workout.exercises[xi].sets[si]
    let wasFired = autoRestFired.contains(setID)
    let label = SetRow.displayLabel(at: si, in: workout.exercises[xi].sets)
    if writing?.set == setID { writing = nil }
    withAnimation(.snappy) { _ = workout.exercises[xi].sets.remove(at: si) }
    autoRestFired.remove(setID)
    undo = UndoItem(message: AppLang.isChinese ? "已删除第 \(label) 组" : "Set \(label) deleted") {
        guard let x = workout.exercises.firstIndex(where: { $0.id == exID }) else { return }
        let at = min(si, workout.exercises[x].sets.count)
        withAnimation(.snappy) { workout.exercises[x].sets.insert(removed, at: at) }
        if wasFired { autoRestFired.insert(setID) }
    }
}
```

- 热身组和递减组的 label 是 W / D，文案写「已删除热身组」「已删除递减组」。
- 「…」里的删除动作走同样的 `deleteExercise(_:)`，文案「已删除卧推」，恢复到原来的位置。
- 横屏里原来的 `onDeleteSet`、`Delete Set` 也改走这两个函数。

### 1.4 「取消」改「收起」

`entryToolbar` 左边按钮的字：

| 情况 | 文字 |
|---|---|
| 新训练，已经有动作或备注 | 收起 / `Minimize` |
| 新训练，还是空的 | 取消 / `Cancel` |
| 改以前的训练 | 关闭 / `Close`（不变，照旧自动保存） |

行为不用改：`handleDisappear` 本来就会存草稿。`accessibilityIdentifier("entryCancelButton")` 保留。收起后首页大卡已经会变成「继续训练」（`hasDraft`），确认一下 `onDismiss` 里刷新了。

### 1.5 收拾画面

- 去掉底部浮着的「问大队长这个动作」按钮（会挡输入格）。放进每个动作「…」菜单第一项「问大队长」，仍受 `FeatureFlags.coachChat` 控制，`showCoachSheet` 换成记住点的是哪个动作，上下文和组号用那个动作的，不再用最后一个动作。
- 「…」按钮点击区域 24 → 44。菜单顺序：问大队长、动作要领、器械设置、拍器械、挂片、部位、删除动作。
- 「照着上次练」只留一处：没有动作时用 `topCopyLastSection`；`addCard` 里那段 `ForEach` 只在已经有动作时显示。
- 空页面提示里的文字和按钮名对上：现在写 "Copy Last Session"，按钮叫 "Copy Last 胸"。

### PR 1 测试（`XTrainingTests/EntryFlowTests.swift`）

1. `nextUp`：同一动作的下一组；动作练完跳到下一个动作；先练第二个动作时留在第二个；后面都练完回到前面漏掉的；跳过有氧；全练完返回 nil；`anchor` 已被删掉时不崩。
2. 休息信息：换动作时 `nextExercise` 有值，同动作时为 nil；全练完 `nextWeight` 为 nil；`stop()` 后还在，`endWorkoutActivity()` 后清空。
3. 老的 `RestAttributes.ContentState` JSON（没有 `nextExercise`）能解码。
4. 删组再撤销：位置、id、`done`、`tag`、挂片都一样；中间改过别的组，改动还在；动作已经被删时撤销不崩。
5. 左边按钮三种文字。

---

## PR 2：计时动作 + 练完小结

### 2.1 计时动作：秒数存哪里

**秒数直接存在 `SetRow.r` 里，不加新字段。** 原因：`AutoRest.isComplete`、首页、大队长、锁屏都用 `r` 是否为空判断做没做完，放在 `r` 里这些都不用改；以前记平板支撑的人也多半是把秒数填在次数里，老数据直接能用；加新字段的话，旧版本 app 通过 iCloud 同步会把它丢掉。

新文件 `TimedExercise.swift`：

```swift
enum TimedExercise {
    static let key = "xt.timedMap"     // { 动作名: true/false }，用户自己改过的优先
    static var custom: [String: Bool] = (UserDefaults.standard.dictionary(forKey: key) as? [String: Bool]) ?? [:]

    static func setCustom(_ name: String, _ on: Bool) {
        custom[name] = on
        UserDefaults.standard.set(custom, forKey: key)
    }

    static func isTimed(_ name: String) -> Bool {
        if let v = custom[name] { return v }
        if Parts.of(name) == "有氧" { return false }
        let n = name.lowercased()
        let no = ["举腿", "leg raise", "knee raise", "划船", "row", "俯卧撑", "push-up", "pushup"]
        if no.contains(where: { n.contains($0) }) { return false }
        let yes = ["平板支撑", "侧平板", "靠墙静蹲", "靠墙蹲", "悬挂", "死虫静止", "空心支撑",
                   "plank", "wall sit", "dead hang", "hollow hold", "l-sit"]
        return yes.contains { n.contains($0) }
    }

    /// 65 → "1:05"
    static func text(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

extension Exercise { var isTimed: Bool { TimedExercise.isTimed(name) } }
```

「…」菜单加一项「按时间记」（带勾），调 `setCustom`，让用户自己的动作也能切换。切换只换显示方式，不改已经存的数。

### 2.2 计时动作的样子（`6-log-new.jpg` 中间）

`exerciseBlock` 里 `isCardio` 之后加一支 `isTimed`，用新视图 `TimedSetsView`：

- 表头：组 / 上次 / 时长 / 空。没有重量列；`set.w` 不为空（负重平板）时在时长下面用小字显示重量。
- 每组右边是按钮：没做 = 播放，正在计时 = 停止，做完 = 绿色 ✓。都是 44 点击区域。
- 点播放：该组开始计时，上方出现圆环（200pt）、大数字、「目标 1:00」、「重来」「停，记下来」。目标取这组填的秒数，没填用上次，再没有就 60 秒。
- 点停：秒数写进 `r`，`done = true`，走和打勾一样的 `triggerRestAfterCheck`，自动开始休息并指向下一组。
- 时长格点开是秒数键盘（用现有 `NumField` / 手写板，标签写「秒」），填完可以直接打勾，不必用计时器。
- 点绿色 ✓ 取消打勾，和普通组一样。

计时状态放在 `EntryView`：

```swift
struct TimedRun: Equatable { let exID: UUID; let setID: UUID; let startedAt: Date; let target: Int }
@State private var timedRun: TimedRun?
```

- 秒数永远用 `Date().timeIntervalSince(startedAt)` 算，界面用 `TimelineView(.periodic(from:by: 1))`。不要自己累加，锁屏或切走再回来才不会错。
- 同时只能有一组在计时，点另一组的播放先把当前这组记下来。
- 开始计时时停掉休息倒计时；计时中 `UIApplication.shared.isIdleTimerDisabled = true`，停了恢复。
- 到目标时 `Haptic.success()` 一次，继续往上计，不自动停。
- 计时中收起页面或保存：先把当前秒数记进去。
- 计时动作不显示 `TargetBar`、挂片、单位切换。

### 2.2b 休息条、锁屏和语音里的计时动作

PR 1 的「下一组」把 `r` 当次数，计时动作会显示成「60 次」。

- `EntryFlowLogic.nextRestInfo`：下一组是计时动作时，`nextReps` 传 nil，`nextWeight` 传整段文字「60 秒」，负重的传「20 kg · 60 秒」（英文 `60 s`）。这样休息条、锁屏、语音都不用另外改。
- `completeSetFromLiveActivity`：计时动作不能用 `fallbackWeight` / `fallbackReps`，否则「60 秒」会被当成重量存进去。秒数按「组里已填的 → 历史 → 本次上一组」取，都没有就不填，只打勾。
- 正在计时时在锁屏点「完成这组」：等于点「停，记下来」，存实际秒数。
- `setsLine`、休息条里的「第 N 组」照旧。
- 计时动作的每一行也接 `swipeToDelete` 和撤销，和普通组一样。

### 2.3 其他显示「重量 × 次数」的地方

计时动作一律显示时长，如「1:00 · 0:55」。要改的地方：

- `Components.swift` 的 `setsText`
- `TodayTrainingCard.swift` 的 `chip`（加 `timed: Bool = false` 参数）、`setsLine`、`deltaDisplay` 的调用处（计时动作比最长一组：「+5 秒」/「−5 秒」，超过历史最长写「PR」）
- `TrainingLog.swift`（约 14 行）、`MonthLog.swift` 的格子
- `Prep.swift`（约 653 行）、`Compare.swift`（约 72 行）、`Gym.swift`（约 499 行）、`HeartView.swift`（约 684 行）
- `StartTrainingView` 用的 `makeIdeaItems`、`makeTemplateItems` 的「上次」
- `Coach/CoachSnapshot.swift`、`CoachQuery.swift` 写给模型的文字，单位写「秒」，别让它以为做了 60 次
- `Workout.volume`：跳过计时动作，不然负重平板会算成「20 kg × 60」

`ProgressJudge.scoredSets` 要求重量大于 0，没负重的计时动作本来就不参与；负重的也要跳过，在 `currentPRs` 和 `exerciseBlock` 的 verdict / target 处用 `isTimed` 挡掉。

### 2.4 练完小结（`6-log-new.jpg` 右边）

新文件 `WorkoutSummaryView.swift`。

**什么时候出现**：点「保存」时，满足「日期是今天、今天还没标记练完、至少一组力量或计时动作打了勾或填了次数」。改以前的训练、只记了有氧、没有完成任何一组，都照旧直接保存关闭。

**顺序很重要：先看小结，点「完成」才真正保存。**

1. 点保存：收键盘，停掉计时中的组，`EntryDraft.save(workout)`（防止这时退出丢数据），算出小结，显示小结页。
2. 「返回修改」：关掉小结回到记录页，什么都没提交。
3. 「完成」：`commit()`，`store.setDone(true)`，`Haptic.success()`，`dismiss()`。

不要先 `commit()` 再给看小结。`commit()` 会结束锁屏卡、心率、音乐记录，并把 `closed` 设成 true，之后「返回修改」就回不来了。

小结页在 `EntryView` 内部用 `ZStack` 盖上去（`if let summary`），隐藏导航栏、禁止下拉关闭。不要用 `.sheet` 或 `.fullScreenCover`，避免触发 `handleDisappear` 提前存盘和收掉锁屏卡。

**算数**放在可测试的纯函数里：

```swift
struct WorkoutSummary: Equatable {
    struct Row: Equatable, Identifiable {
        let id: UUID; let name: String; let bestText: String
        let deltaText: String?; let trend: Trend; let isPR: Bool
    }
    let title: String            // 「胸，练完了」
    let doneSets: Int; let totalSets: Int
    let volumeKg: Double
    let minutes: Int?
    let prev: (date: String, sets: Int, volumeKg: Double, minutes: Int?)?
    let rows: [Row]
    let partLevel: [String: Double]
}
```

（`Equatable` 里的 `prev` 用小结构体代替元组。）

- 完成的组：`isDone` 或填了次数。没做完时写「12 / 14 组」，全做完只写「14 组」。
- 总重量：只算完成的组，跳过计时动作。显示用 `WU.display`。
- 时长：`TodayTraining.minutes(startMs: workout.createdAt, endSec: 现在)`，返回 nil 就不显示这一格，不要编一个数。
- 「上次」：`store.lastSession(主要部位, before: workout.date, skip: workout.id)`。主要部位 = 完成组数最多的部位。没有上次就不显示对比。
- 每个动作：最好一组 + `TodayTraining.deltaDisplay`。没有上次写「第一次练」。
- 右上角肌群图用现成的 `BodyFigure(back:level:)`，练过的主要部位 1，辅助部位（`ExerciseLib.find(name)?.assist`）0.35。练背时显示背面。
- 有破纪录时标题下写「1 个新纪录」，整页出现时 `Haptic.success()`。

下半部分：「练得怎么样」用 `Parts.moods` 现有的 5 个词，绑定 `workout.mood`；备注绑定 `workout.note`。都可以不填。效果图右上角的分享按钮这次不做：现在没有现成的训练分享图（`TodayShare.swift` 只是公开设置）。

首页大卡练完后点「看小结」会以只读方式打开同一个页面：底部按钮变「关闭」，左上角变「编辑」，点了进 `WorkoutEditor`。

### PR 2 测试（`TimedSummaryTests.swift`）

1. `isTimed`：平板支撑、plank、靠墙静蹲是；悬垂举腿、plank row、卧推、跑步不是；用户自定义优先。
2. `text(65) == "1:05"`、`text(0) == "0:00"`。
3. 带负重的计时动作不进 `volume`；`setsLine` 显示 `1:00`。
4. 小结：没做完的组不算；没有上次时不对比；时长超 300 分钟不显示；破纪录数正确；计时动作比秒数。
5. 触发条件：今天 / 以前 / 只有有氧 / 一组没做。
6. 下一组是计时动作时：`nextReps` 为 nil、文字是「60 秒」；锁屏完成后 `w` 没有被写成 60。
7. 「返回修改」后 `store.workouts` 没有变化；「完成」后今天在 `doneDays` 里，草稿已清空。

---

## PR 3：首页（`HomeView.swift`、`HomeLayout.swift`）

### 3.1 状态

```swift
enum HomePhase: Equatable { case rest, before, during, after }

static func homePhase(hasDraft: Bool, trained: Bool, isRestOnly: Bool, done: Bool) -> HomePhase {
    if hasDraft { return .during }
    if trained { return done ? .after : .during }
    return isRestOnly ? .rest : .before
}
```

### 3.2 大卡（尺寸不变，只换字）

| 状态 | 小字 | 大字 | 说明 | 按钮 |
|---|---|---|---|---|
| 练之前 | 今天练什么 › | 今天练胸 | 4 个动作 · 14 组 · 约 55 分钟 | 开始训练（进第二页，不变） |
| 练到一半 | 正在练 · 40 分钟 | 胸，还差 2 组 | 下一组：蝴蝶机夹胸 62.5 kg × 12 + 细进度条 | 继续训练 |
| 练完 | 今天练完了 | 胸 | 14 组 · 8,687 kg · 55 分钟 | 看小结 |
| 休息日 | 不变 | 不变 | 不变 | 不变 |

- 「约 55 分钟」= 组数 × 4，和 `heroSubtitle` 现在的估算一致。没有模板时说明文字保持现在的 `why(today:)`。
- 练到一半的数据来自草稿。**不要在 `body` 里调 `EntryDraft.load()`**（它要读文件解码，`HomePushPopPerfTests` 在盯这件事）。在 `HomeView` 加 `@State private var draftSnapshot: Workout?`，只在首页出现和 `editing` 的 `onDismiss` 时读一次。
- 有草稿时组数用 `AutoRest.dayProgress`，下一组用 PR 1 的 `nextUp`；没有草稿但今天已存过，沿用现在「还差 N 组」的算法，不写下一组。
- `HeroTopBannerView` 加有默认值的 `progress: Double? = nil`，并加进 `==`。281 高度里放得下：进度条 5pt，放在说明文字和按钮之间。
- 练完后的按钮打开 PR 2 的小结（只读），取今天 `createdAt` 最新的一次训练。
- 按钮从「查看今天训练」改成「看小结」，要同步改 `startButtonTitle`、`TodayTrainingTests`（约 150 行）的文案断言，以及 `ScreenshotTests`（约 481 行）那段点按钮的流程。

### 3.3 模块

`HomeModule` 加 `week`（这周计划）和 `todo`（今天还差）。`musicGlobe` 这个存储值保留，内容变成一行音乐，标题改「最爱听」。默认顺序：

`week, today, coach, todo, musicGlobe, race, body, habits, friends, log`

**老用户存过顺序**：`HomeLayout.order(from:)` 现在会把新模块补到最后面，那样「这周计划」会跑到页面最底下。改成：存的顺序里有 `musicGlobe` 而没有 `week` / `todo` 时，把缺的插到 `musicGlobe` 前面，其他情况照旧补在最后。`TemplateAndHomeLayoutTests` 现有的断言不用改就应该通过。用户隐藏过的模块继续隐藏。

**这周计划**（新文件 `HomeWeekCard.swift`，替代 `HomeCyclePlanChip` 在首页的位置，它的静态函数继续用）：

- 标题「这周练了 1 次」，右边灰字「计划 5 次 ›」，点了开 `CycleEditor`。没开分化周期时右边写「设置计划 ›」。
- 外壳用 `HomeChipGroup`（标题、右侧灰字都用它自带的），颜色用 `HomeChipColor.activity`，不用强调色。
- 一排 7 格，格子 40pt：练过 = 活动橙填满，写**实际练的**部位；今天没练 = 活动橙描边；以后 = 细灰边，写计划部位；休息 = 灰字「休」；过去没练的 = 灰字「–」，不要写成「休」，也不要标红。
- 部位取首字（胸 肩 背 腿 臂 腹 氧），两个部位写两个字，三个以上写第一个加「+」。英文用 Ch / Sh / Ba / Le / Ar / Ab / Ca。
- 旁白每格读「周一，练了腿」「今天，计划练胸」。

**大队长**（`CoachHomeCard`）：

- 平时只占一行：头像、一句话（取 `rxText` 第一句，最多两行）、小字「睡眠 7:33 · 静息心率 58」（来自 `snapshot`，缺哪个就不写哪个）、右箭头。
- 点开用 `.sheet` 显示现在完整的 `prescriptionCard`，里面的按钮照旧。处方卡代码不删。
- 有待确认的事时，右边显示「1 件待确认」，点了直接进对话（现有 `openCoachToPendingOrLatest`）。
- 没有 API Key 时照旧用 `compactFallbackCard`。

**今天还差**（新文件 `HomeTodoCard.swift`）：

```swift
struct HomeTodoItem: Equatable, Identifiable {
    enum Kind: Equatable { case supplement(UUID), protein, water, steps }
    let kind: Kind; let title: String; let detail: String
    var id: String
}
```

- 外壳用 `HomeChipGroup`。每行图标用分类色：喝水沿用 `HabitTracker` 里现在的蓝色，蛋白质 `HomeChipColor.nutrition`，补剂 `HomeChipColor.medication`，步数 `HomeChipColor.activity`。行与行之间 0.5pt 分隔线，不再套小卡。按钮是灰底胶囊，文字用主色。
- 最多 3 行，用纯函数 `HomeTodo.items(...)` 生成，只放没完成的：
  - 喝水：「喝水 3 杯」，按钮「+ 一杯」，点一下加 250 ml，长按开现有的 `WaterQuickPickerSheet`。
  - 蛋白质：「蛋白质 44 g」，按钮「记一餐」→ `path.append(.diet)`。只在 `FeatureFlags.diet` 时有。
  - 补剂：到点还没吃的（`slot` 时间已过），圆圈打勾，调 `store.setIntake(for:status:.taken)`。练后补剂练之前排最后，练完排第一。只在 `FeatureFlags.healthLab` 时有。
  - 步数：没有按钮，排最后。
- 用户在习惯设置里隐藏的项目，这里也不出现。
- 顺序：练之前 = 到点的补剂、喝水、蛋白质、练后补剂、步数；练完 = 练后补剂、蛋白质、喝水、其他补剂、步数。标题练完后变「练后别忘了」。
- 右边「已完成 5 项 ›」，点了滚到习惯追踪。
- 全部完成时整张卡变一行「今天都做完了」。练到一半时不显示这张卡。
- 打勾后停 0.6 秒再收起这一行，并出现 PR 1 的 `UndoBar`。喝水的撤销：`HabitStore` 加 `removeWater(ml:day:)` 扣掉本地数字；写入 Apple 健康的动作推迟到撤销条消失之后，app 进后台时立刻写，这样撤销不用去删健康里的记录。补剂撤销就是 `setIntake(status: nil)`，它会把剩余量和饮食记录一起还原。

**最爱听**：一行，图标和标题用 `HomeChipColor.music`。练到一半而且 `TrainingMusicPlayer.shared.nowPlaying` 有值时，显示正在放的歌和暂停（`togglePlay()`）、下一首（`skip(1)`）；平时显示最爱听的歌和次数，点了进音乐页。没有记录时用现在的空状态文案，也是一行。

**练到一半**：`week`、`coach`、`todo` 先收起来，大卡下面依次是音乐一行、「今天的动作」（草稿里每个动作一行：缩略图、名字、重量、「4/4 组」，点了进记录页并滚到那个动作）。其余模块照旧在下面。

**练完后**：`todo` 后面加一张「明天」：`cycle.effectiveParts(at:)` 取明天的部位、动作数、组数和肌群图，点了进第二页并选中那天。明天休息就写「明天休息」。没开分化周期不显示。`today` 模块照旧显示今天每个动作。

**习惯追踪**：9 个都在，样式并到首页小卡：`HabitMiniCard` 去掉 `tintOpacity` 整块染色和完成时的彩色描边，底改用 `homeChipSurface(tint:)`，外层是 `HomeChipGroup`。图标、标题、小图、完成的勾保留分类色（标题现在是灰的，改成分类色）。不要改成单一强调色。10、11 号字改 12。喝水的「+」看得见 28，点击区域 44。

**身体数据、好友今天、训练记录、编辑首页**：不变。

### PR 3 测试（`HomePhaseTests.swift`）

1. `homePhase` 各种组合；有草稿优先。
2. 大卡四种状态下 `sizeThatFits` 高度都是 281（照 `TodayTrainingTests` 现有写法）。
3. 模块顺序：新用户是默认顺序；老用户存过完整旧顺序，`week` 和 `todo` 在 `musicGlobe` 前面；隐藏的还是隐藏。
4. 这周计划：练过的写实际部位；过去没练的不算次数；周一和周日边界；跨年那一周。
5. `HomeTodo.items`：完成的不出现；最多 3 条；练前练后顺序；补剂没到点不出现；开关关掉不出现；隐藏的习惯不出现。
6. 喝水撤销后数字还原，而且没有写进健康（用现有 `onWriteWaterToHealth` 钩子）。
7. 现有 `HomePushPopPerfTests`、`HomeTopPopPerfTests`、`HomeChipsTests` 都通过。

---

## PR 4：开始训练第二页、加动作、全 app 统一

### 4.1 开始训练（`StartTrainingView.swift`，`2-start.jpg`）

- 训练日改成一排小格，超过 4 天可以左右滑；选中的强调色描边。`accessibilityIdentifier("cycleDayCard_\(k)")` 保留。
- 提示文案「点一个就开练」改成「选一天，再点下面的开始」，因为点了只是选中，不会开练。
- 选中那天的概览：左边部位、动作数、组数、大约时长、「主要练 / 辅助」；右边 `BodyFigure` 正面和背面。主要 1，辅助 0.35。
- 每个动作一行：54pt `ExerciseThumb`、名字、三个灰色标签（组数、部位、器械）、右边目标次数和上次。`IdeaRowItem` 加原始动作名、组数、目标次数，`==` 会自动带上。动作库里没有的动作：缩略图位置放部位首字，不显示器械标签。
- 点动作行打开现有的 `ExerciseInfoSheet`。
- 底部按钮和四个小胶囊不变。

### 4.2 加动作（`EntryView`、新文件 `ExercisePickerSheet.swift`，`3-add.jpg`）

- 记录页里 `topCard`、`addCard`、`noteCard` 的米黄底（`paperCard`、`Paper.*`）换成 `GlassCard(cornerRadius: 28, padding: 16)` 和系统颜色。只改这一页，不要动 `Paper` 的定义，别的页面还在用。手写模式保留。
- 顺序：今天练什么（部位）→ 照着上次练（大按钮「带入 3 个动作」）→ 或者自己加（4 个常用动作缩略图 + 「打开动作库 ›」）→ 地点 → 备注。
- `ExercisePickerSheet`：搜索框、部位筛选、两列缩略图、可多选、底部「加到今天的训练 · 2 个」。按点选顺序加入。已经在训练里的显示「已加」，不能重复选。搜不到时显示「用「xxx」新建一个」，直接调现有 `add(_:)`。自己输入动作名的入口必须保留。
- 用户自己以前加过的动作（`store.allExerciseNames`）也要能搜到。

### 4.3 全 app 统一左滑和撤销

用 PR 1 的 `SwipeToDelete` 和 `UndoBar`：

| 地方 | 现在 | 改成 |
|---|---|---|
| `DietTodayViews.swift` 约 785（今天吃的） | 长按 | 左滑 + 撤销，保留长按 |
| `SupplementsViews.swift` 约 622（补剂） | 长按 | 左滑 + 撤销，保留长按 |
| `Prep.swift` 约 485（备赛每组） | 长按 | 左滑 + 撤销，保留长按 |
| `DietTabsViews.swift` 约 225、540 | 已有左滑 | 加撤销 |
| `Coach/CoachMemoryAndNotifyView.swift` 约 84 | 已有左滑 | 加撤销 |

补剂撤销要连打卡记录一起还原：`Store.deleteSupplement` 会同时删掉 `supplements` 里的这一项和它全部的 `intakeLogs`，删之前把两样都留一份，撤销时按原位置插回并调 `SupplementNotifier.rescheduleAll`。

**保留确认弹窗的**：删整次训练、清空数据（`MeView`）、`UGCSafety` 里的两个、结束或放弃有氧。选照片来源的菜单不是确认弹窗，不动。

点击区域：PR 1–4 改到的页面里，所有图标按钮的点击区域不小于 44×44，看得见的图标可以更小。

### PR 4 测试

1. 选择器：按点选顺序加入；已有的不重复；搜不到时能新建；自定义动作能搜到。
2. 选中训练日后肌群图的主要 / 辅助部位正确；动作库没有的动作不崩。
3. 表里每个地方删除再撤销，数据和删除前完全一样。

---

## 验收清单（Claude 用）

1. 首页大卡四种状态都是 281，X 图形没变。
2. 「开始训练」仍然先进第二页。
3. 打勾：高亮、休息条、锁屏三处的「下一组」一致；换动作时自动滚过去；先练后面的动作也对。
4. 上下滑动列表时不会误触左滑；长按拖动排序还能用。
5. 删除后 5 秒内能撤销，期间新填的数不丢。
6. 计时中锁屏 30 秒再回来，时间是对的。
7. 小结点「返回修改」没有存盘；点「完成」首页变成练完后的样子。
8. 老用户更新后，首页顺序不乱，隐藏的还隐藏，没有模块消失。
9. 送审版（非 INTERNAL）没有大队长、饮食、补剂的入口，「今天还差」只剩喝水和步数。
10. 白天、夜间、iPhone SE、最大字号四种截图没有截断和重叠。
11. 没有新增小于 12 号的字，中英文文案齐全。
12. 首页小卡用的是 `HomeChipGroup` / `HomeChipColor`，没有另写一套外壳和颜色。

需要用户在真机上试的：左滑手感、震动、锁屏显示、计时时切到别的 app。

## 这次不做

- 「进步」页和「我」页的改版（之前出过效果图，等这 4 个 PR 用顺了再排）。
- 自重 / 辅助重量、拉伸瑜伽、球类、功能性训练的记录。
