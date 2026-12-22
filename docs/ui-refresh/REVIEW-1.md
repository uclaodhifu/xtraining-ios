# PR 1（#89）验收：要改的地方

写给实施方（反重力）。验收的是 `ui-log @ 5ee6514`。单测 467 个全过，方案 1.1–1.5 都做了。下面 5 处改完再验一次，都在 `ui-log` 分支上接着改。

## 1. 锁屏「完成这组」记下的数和显示的不一样（必须改）

`EntryView.finishCurrentSetFromLiveActivity` 里，空格子先用**本次上一组**的数填，再用历史提示值。可是 `EntryFlowLogic.nextRestInfo` 现在是先取历史提示值。例如锁屏写「100 kg × 8」，点完成后存进去的却是上一组的「97.5 kg × 10」。

改成和显示、和页面里打勾同一个顺序：组里已填的 → 历史提示值（`prevHint`）→ 本次上一组 → `RestTimer.nextWeight / nextReps`。把取值抽成 `EntryFlowLogic` 里的一个纯函数，`nextRestInfo` 和锁屏完成共用，不要写两份。

测试：历史和本次上一组不同时，锁屏显示的数等于点完成后存的数。

## 2. 休息中改了训练，「下一组」不会跟着变（必须改）

下一组的信息只在 `RestTimer.begin` 时算一次。休息中加了动作、删了下一组、撤销、改了下一组重量，休息条和锁屏还是旧的。最常见的是：练完最后一组显示「都练完了」，用户接着加新动作，它还写「都练完了」。

- `RestTimer` 加 `updateNext(...)`：只更新 next 开头的几个字段和 `allSetsDone`，值真的变了才赋值并 `refreshLiveActivity()`，不动倒计时、`exercise`、`setIndex`。
- `EntryView` 记住最近触发休息的 `exID` / `setID`。`handleWorkoutChange` 里，在休息中或「做组中」时重算一次并调用 `updateNext`。打字时每个键都会触发，所以合并到 0.3 秒后算一次。
- 用户手动点时长开始的休息（没有触发组）不更新。

测试：全练完后加动作，`allSetsDone` 变 false 且有 `nextExercise`；删掉下一组后指向再下一组；倒计时的 `end` 不变。

## 3. 换动作休息时，锁屏标题是错的（必须改）

`RestAttributes.lockTitle` 休息中用的是**旧动作名**加**新动作的组号**，会写成「卧推 · 下一组第 1 组」，其实下一组是上斜卧推。`EntryFlowTests` 第 246 行把这个错的写法当成了正确结果，要一起改。

- 休息中且 `nextExercise` 有值：标题「上斜卧推 · 下一组第 1 组」，副标题「目标 70 kg × 10」（名字已在标题里，不用再写）。
- 灵动岛收起态有音乐时同样：`exTitle` 和 `compactSetText` 要是同一个动作。
- 灵动岛展开态左上角写的是刚做完的动作和组号，右下「下一组」带新动作名，这个是对的，不改。

## 4. 退出记录页后，锁屏点完成的组号会错

`RestTimer.finishCurrentSetFromLiveActivity` 的降级分支：动作和总组数用了下一个动作的，组号却是旧动作的 `setIndex + 1`，会出现「第 5 组 · 共 3 组」。改成有 `nextIndex` 时直接用 `nextIndex`。

## 5. 左滑被系统打断时会误删

`SwipeToDelete` 里 `.cancelled`、`.failed` 和 `.ended` 走同一个 `onEnded`。滑过 55% 时来电话或弹出系统窗口，这一组就被删了。`.cancelled` / `.failed` 只收回，不删。

## 和 PR 85 一起合并时

两个 PR 在 `EntryView.swift` 有一处冲突：#85 用 `showAutoRestNotice` 显示「心率已降到 110，休息提前结束」，#89 把整个浮条删了。

#85 合并后，把 `main` 合进 `ui-log`，**保留这个浮条，只给心率提前结束用**（`autoRestNotice`、`autoRestNoticeTask`、`showAutoRestNotice(_:seconds:)`、`autoRestBanner` 和 `hrHit` 的监听都留下），放在 `UndoBar` 上方。「第 N 组完成 · 已自动开始休息」仍然不要。`RestTimer.swift` 能自动合并，合完确认 `heartRateRecovered` 还在。

## 截图

除了自动出的那几张，要有这几种：打了勾带差值的一行、休息条两行、换到下一个动作、都练完了、左滑露出删除、撤销条、挂片动作在 375 宽手机上的一行。白天和夜间都要。

---

# 第二轮（`ui-log @ 2c71541`）

上面 5 处和 #85 的合并都改对了，心率提前结束的提示也保留了。还剩一处：

## 6. 只填了次数、没打勾的组，三处「下一组」不一致

填完次数按「完成」会自动开始休息，但这组没有打勾。这时休息条和锁屏写第 2 组，页面高亮还在第 1 组。用户在锁屏点「完成这组」，打勾的是第 1 组，锁屏仍然写第 2 组，看起来像没点到。

- 锁屏完成时：如果 `lastRestTrigger` 那组还没打勾，先给它补上勾（数字不动），再完成锁屏上写的那一组。`completeSetFromLiveActivity` 加参数 `pendingSetID`。
- 页面高亮：`currentActiveSetID` 也排除这一组，和休息条一致。
- `lastRestTrigger` 多记一个 `byCheck`。是打勾触发的，之后用户又取消了勾，说明点错了，这时不要排除，下一组要回到这组。只有填次数触发的才排除。

测试：填次数触发休息后，高亮、休息条、锁屏完成的都是第 2 组，第 1 组同时变成已打勾；打勾再取消后，三处都回到第 1 组。
