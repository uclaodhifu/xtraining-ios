import UIKit
import XCTest
@testable import XTraining

@MainActor
final class EntryFlowTests: XCTestCase {

    // MARK: - 1. AutoRest.nextUp

    func testNextUpSameExerciseNextSet() {
        let s1 = SetRow(w: "80", r: "8", done: true)
        let s2 = SetRow(w: "80", r: "8", done: false)
        let s3 = SetRow(w: "80", r: "8", done: false)
        let ex1 = Exercise(name: "卧推", sets: [s1, s2, s3])
        let ex2 = Exercise(name: "上斜卧推", sets: [SetRow(w: "60", r: "10")])

        let next = AutoRest.nextUp(in: [ex1, ex2], anchor: ex1.id)
        XCTAssertEqual(next, NextUp(exerciseID: ex1.id, setID: s2.id, exerciseIndex: 0, setIndex: 1))
    }

    func testNextUpJumpsToNextExerciseWhenAnchorFinished() {
        let ex1 = Exercise(name: "卧推", sets: [
            SetRow(w: "80", r: "8", done: true),
            SetRow(w: "80", r: "8", done: true),
        ])
        let sNext = SetRow(w: "60", r: "10", done: false)
        let ex2 = Exercise(name: "上斜卧推", sets: [sNext])

        let next = AutoRest.nextUp(in: [ex1, ex2], anchor: ex1.id)
        XCTAssertEqual(next, NextUp(exerciseID: ex2.id, setID: sNext.id, exerciseIndex: 1, setIndex: 0))
    }

    func testNextUpStaysOnSecondExerciseWhenStartedThere() {
        let ex1 = Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8", done: false)])
        let b1 = SetRow(w: "60", r: "10", done: true)
        let b2 = SetRow(w: "60", r: "10", done: false)
        let ex2 = Exercise(name: "上斜卧推", sets: [b1, b2])

        let next = AutoRest.nextUp(in: [ex1, ex2], anchor: ex2.id)
        XCTAssertEqual(next, NextUp(exerciseID: ex2.id, setID: b2.id, exerciseIndex: 1, setIndex: 1))
    }

    func testNextUpWrapsBackToSkippedEarlierExercise() {
        let a1 = SetRow(w: "80", r: "8", done: false)
        let ex1 = Exercise(name: "卧推", sets: [a1])
        let ex2 = Exercise(name: "上斜卧推", sets: [SetRow(w: "60", r: "10", done: true)])
        let ex3 = Exercise(name: "蝴蝶机夹胸", sets: [SetRow(w: "50", r: "12", done: true)])

        let next = AutoRest.nextUp(in: [ex1, ex2, ex3], anchor: ex2.id)
        XCTAssertEqual(next, NextUp(exerciseID: ex1.id, setID: a1.id, exerciseIndex: 0, setIndex: 0))
    }

    func testNextUpSkipsCardioReturnsNilWhenAllDoneAndHandlesDeletedAnchor() {
        let ex1 = Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8", done: true)])
        let cardio = Exercise(name: "跑步", sets: [SetRow(min: "20")])
        let s3 = SetRow(w: "60", r: "10", done: false)
        let ex3 = Exercise(name: "上斜卧推", sets: [s3])

        let skippedCardio = AutoRest.nextUp(in: [ex1, cardio, ex3], anchor: ex1.id)
        XCTAssertEqual(skippedCardio, NextUp(exerciseID: ex3.id, setID: s3.id, exerciseIndex: 2, setIndex: 0))

        // anchor 已被删掉（不存在的 UUID），不崩且正常回落到从头查找
        let deletedAnchor = AutoRest.nextUp(in: [ex1, cardio, ex3], anchor: UUID())
        XCTAssertEqual(deletedAnchor, NextUp(exerciseID: ex3.id, setID: s3.id, exerciseIndex: 2, setIndex: 0))

        // 全练完（只剩有氧）返回 nil
        let ex3Done = Exercise(name: "上斜卧推", sets: [SetRow(w: "60", r: "10", done: true)])
        XCTAssertNil(AutoRest.nextUp(in: [ex1, cardio, ex3Done], anchor: ex3Done.id))
        XCTAssertNil(AutoRest.nextUp(in: [], anchor: nil))
    }

    // MARK: - 2. 休息信息 & RestTimer 生命周期

    func testNextRestInfoSameExerciseSwitchExerciseAndAllDone() {
        let a1 = SetRow(w: "97.5", r: "8", done: true)
        let a2 = SetRow(w: "", r: "", done: false)
        let ex1 = Exercise(name: "卧推", sets: [a1, a2])

        let b1 = SetRow(w: "", r: "", done: false)
        let ex2 = Exercise(name: "上斜卧推", sets: [b1])

        let prevBench = Exercise(name: "卧推", sets: [
            SetRow(w: "95", r: "8"),
            SetRow(w: "97.5", r: "8"),
        ])
        let prevIncline = Exercise(name: "上斜卧推", sets: [
            SetRow(w: "70", r: "10"),
        ])
        let history: (String) -> Exercise? = { name in
            if name == "卧推" { return prevBench }
            if name == "上斜卧推" { return prevIncline }
            return nil
        }

        // 同动作：nextExercise 为 nil，空白组取历史灰字提示值
        let sameInfo = EntryFlowLogic.nextRestInfo(
            in: [ex1, ex2],
            justDoneExID: ex1.id,
            excludingSetID: nil,
            historyPrevExercise: history
        )
        XCTAssertNil(sameInfo.nextExercise)
        XCTAssertEqual(sameInfo.nextSetLabel, "2")
        XCTAssertEqual(sameInfo.nextIndex, 2)
        XCTAssertEqual(sameInfo.nextTotal, 2)
        XCTAssertNotNil(sameInfo.nextWeight)
        XCTAssertEqual(sameInfo.nextReps, 8)
        XCTAssertFalse(sameInfo.allSetsDone)

        // 换动作：nextExercise 有值，重量/次数来自下一个动作的历史
        let ex1Done = Exercise(name: "卧推", sets: [
            SetRow(w: "97.5", r: "8", done: true),
            SetRow(w: "97.5", r: "8", done: true),
        ])
        let switchInfo = EntryFlowLogic.nextRestInfo(
            in: [ex1Done, ex2],
            justDoneExID: ex1Done.id,
            excludingSetID: nil,
            historyPrevExercise: history
        )
        XCTAssertEqual(switchInfo.nextExercise, "上斜卧推")
        XCTAssertEqual(switchInfo.nextSetLabel, "1")
        XCTAssertEqual(switchInfo.nextIndex, 1)
        XCTAssertEqual(switchInfo.nextTotal, 1)
        XCTAssertNotNil(switchInfo.nextWeight)
        XCTAssertEqual(switchInfo.nextReps, 10)
        XCTAssertFalse(switchInfo.allSetsDone)

        // 全练完：nextWeight / nextReps / nextExercise 均为 nil，allSetsDone 为 true
        let ex2Done = Exercise(name: "上斜卧推", sets: [SetRow(w: "70", r: "10", done: true)])
        let allDoneInfo = EntryFlowLogic.nextRestInfo(
            in: [ex1Done, ex2Done],
            justDoneExID: ex2Done.id,
            excludingSetID: nil,
            historyPrevExercise: history
        )
        XCTAssertNil(allDoneInfo.nextExercise)
        XCTAssertNil(allDoneInfo.nextWeight)
        XCTAssertNil(allDoneInfo.nextReps)
        XCTAssertNil(allDoneInfo.nextSetLabel)
        XCTAssertTrue(allDoneInfo.allSetsDone)
    }

    func testRestTimerRetainsNextInfoAcrossStopAndClearsOnEndWorkout() {
        let timer = RestTimer.shared
        timer.endWorkoutActivity()
        defer { timer.endWorkoutActivity() }

        timer.beginWorkoutSession(exercise: "卧推", setIndex: 3, setTotal: 3)
        timer.begin(
            90,
            exercise: "卧推",
            setIndex: 3,
            setTotal: 3,
            nextWeight: "70 kg",
            nextReps: 10,
            nextExercise: "上斜卧推",
            nextSetLabel: "1",
            nextIndex: 1,
            nextTotal: 3
        )

        XCTAssertEqual(timer.nextExercise, "上斜卧推")
        XCTAssertEqual(timer.nextSetLabel, "1")
        XCTAssertEqual(timer.nextIndex, 1)
        XCTAssertEqual(timer.nextTotal, 3)
        XCTAssertEqual(timer.nextWeight, "70 kg")
        XCTAssertEqual(timer.nextReps, 10)

        let restState = timer.makeLiveState(start: timer.start!, end: timer.end!)
        XCTAssertEqual(restState.nextSetIndex, 1)
        XCTAssertEqual(restState.compactSetText, "1/3")
        XCTAssertTrue(restState.lockSubtitle?.contains("70 kg × 10") == true)

        // stop() 后切到「做组中」，下一组信息仍保留
        timer.stop()
        XCTAssertEqual(timer.phase, "set")
        XCTAssertEqual(timer.nextExercise, "上斜卧推")
        XCTAssertEqual(timer.nextSetLabel, "1")
        XCTAssertEqual(timer.nextWeight, "70 kg")
        XCTAssertEqual(timer.nextReps, 10)

        let now = Date()
        let setState = timer.makeLiveState(start: now, end: now.addingTimeInterval(3600))
        XCTAssertTrue(setState.isInSet)
        XCTAssertEqual(setState.nextSetIndex, 1)
        XCTAssertEqual(setState.compactSetText, "1/3")
        XCTAssertTrue(setState.lockTitle.contains(DataVocab.exercise("上斜卧推")))

        // endWorkoutActivity() 后全部清空
        timer.endWorkoutActivity()
        XCTAssertNil(timer.nextExercise)
        XCTAssertNil(timer.nextSetLabel)
        XCTAssertNil(timer.nextIndex)
        XCTAssertNil(timer.nextTotal)
        XCTAssertNil(timer.nextWeight)
        XCTAssertNil(timer.nextReps)
        XCTAssertFalse(timer.allSetsDone)
    }

    // MARK: - 3. 老 RestAttributes.ContentState JSON 解码兼容

    func testLegacyRestAttributesContentStateWithoutNextExerciseDecodesCleanly() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let t1 = t0.addingTimeInterval(90)
        let legacy: [String: Any] = [
            "start": t0.timeIntervalSinceReferenceDate,
            "end": t1.timeIntervalSinceReferenceDate,
            "exercise": "深蹲",
            "setIndex": 2,
            "setTotal": 4,
            "nextWeight": "120 kg",
            "nextReps": 6,
            "isChinese": true,
            "phase": "rest",
        ]
        let data = try JSONSerialization.data(withJSONObject: legacy)
        let decoded = try JSONDecoder().decode(RestAttributes.ContentState.self, from: data)

        XCTAssertNil(decoded.nextExercise)
        XCTAssertNil(decoded.nextIndex)
        XCTAssertNil(decoded.nextTotal)
        XCTAssertEqual(decoded.nextSetIndex, 3)
        XCTAssertEqual(decoded.compactSetText, "3/4")
        XCTAssertEqual(decoded.lockTitle, "深蹲 · 下一组第 3 组")
        XCTAssertEqual(decoded.lockSubtitle, "目标 120 kg × 6")
    }

    func testSwitchedExerciseContentStateFormatsRestAndInSet() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let rest = RestAttributes.ContentState(
            start: t0,
            end: t0.addingTimeInterval(90),
            exercise: "卧推",
            setIndex: 4,
            setTotal: 4,
            nextWeight: "70 kg",
            nextReps: 10,
            isChinese: true,
            phase: "rest",
            nextExercise: "上斜卧推",
            nextIndex: 1,
            nextTotal: 3
        )
        XCTAssertEqual(rest.nextSetIndex, 1)
        XCTAssertEqual(rest.compactSetText, "1/3")
        XCTAssertEqual(rest.displayExerciseName, "上斜卧推")
        XCTAssertEqual(rest.lockTitle, "上斜卧推 · 下一组第 1 组")
        XCTAssertEqual(rest.lockSubtitle, "目标 70 kg × 10")
        XCTAssertEqual(rest.nextSetWithExerciseText, "上斜卧推 70 kg × 10")

        var inSet = rest
        inSet.phase = "set"
        XCTAssertEqual(inSet.lockTitle, "上斜卧推 · 第 1 组进行中")
        XCTAssertEqual(inSet.lockSubtitle, "70 kg × 10")
        XCTAssertEqual(inSet.compactSetText, "1/3")
    }

    // MARK: - 3b. REVIEW-1 回归测试（锁屏一致取值 / 休息中实时更新 / 降级组号 / 左滑打断不误删）

    func testLiveActivityCompletionMatchesDisplayedNextValuesWhenHistoryDiffersFromPrevSet() throws {
        // 历史第 2 组是 100 kg × 8，而本次第 1 组做的是 97.5 kg × 10；锁屏显示与点完成存盘必须一致取历史提示值 100 kg × 8
        let s1 = SetRow(w: "97.5", r: "10", done: true)
        let s2 = SetRow(w: "", r: "", done: false)
        var exercises = [Exercise(name: "卧推", sets: [s1, s2])]
        let historyPrev = Exercise(name: "卧推", sets: [
            SetRow(w: "95", r: "10"),
            SetRow(w: "100", r: "8"),
        ])
        let lookup: (String) -> Exercise? = { $0 == "卧推" ? historyPrev : nil }

        let displayed = EntryFlowLogic.nextRestInfo(
            in: exercises,
            justDoneExID: exercises[0].id,
            historyPrevExercise: lookup
        )
        let unit = WU.symbol(for: "卧推")
        let expectedDispW = WU.displayString(fromStoredKg: "100", inLb: WU.lb(for: "卧推"))
        XCTAssertEqual(displayed.nextWeight, "\(expectedDispW) \(unit)")
        XCTAssertEqual(displayed.nextReps, 8)

        let completed = try XCTUnwrap(
            EntryFlowLogic.completeSetFromLiveActivity(
                in: &exercises,
                anchorID: exercises[0].id,
                fallbackWeight: displayed.nextWeight,
                fallbackReps: displayed.nextReps,
                historyPrevExercise: lookup
            )
        )
        XCTAssertEqual(completed.setID, s2.id)
        XCTAssertTrue(exercises[0].sets[1].isDone)
        let storedDispW = WU.displayString(fromStoredKg: exercises[0].sets[1].w, inLb: WU.lb(for: "卧推"))
        XCTAssertEqual("\(storedDispW) \(unit)", displayed.nextWeight)
        XCTAssertEqual(exercises[0].sets[1].r, "8")
    }

    func testRestTimerUpdateNextRefreshesOnAddOrDeleteWithoutMovingEndAndSkipsManualRest() {
        let timer = RestTimer.shared
        timer.endWorkoutActivity()
        defer { timer.endWorkoutActivity() }

        // 1. 全练完开始休息 → 接着新增一个动作 → allSetsDone 变 false 且有 nextExercise，倒计时 end 不变
        let s1 = SetRow(w: "80", r: "8", done: true)
        var exercises = [Exercise(name: "卧推", sets: [s1])]
        let allDone = EntryFlowLogic.nextRestInfo(
            in: exercises,
            justDoneExID: exercises[0].id,
            historyPrevExercise: { _ in nil }
        )
        XCTAssertTrue(allDone.allSetsDone)

        timer.beginWorkoutSession(exercise: "卧推", setIndex: 1, setTotal: 1)
        timer.begin(
            90,
            exercise: "卧推",
            setIndex: 1,
            setTotal: 1,
            nextWeight: allDone.nextWeight,
            nextReps: allDone.nextReps,
            nextExercise: allDone.nextExercise,
            nextSetLabel: allDone.nextSetLabel,
            nextIndex: allDone.nextIndex,
            nextTotal: allDone.nextTotal,
            allSetsDone: allDone.allSetsDone
        )
        let originalEnd = timer.end
        XCTAssertTrue(timer.allSetsDone)
        XCTAssertNil(timer.nextExercise)

        let newS1 = SetRow(w: "60", r: "10", done: false)
        let newS2 = SetRow(w: "65", r: "8", done: false)
        let newEx = Exercise(name: "上斜卧推", sets: [newS1, newS2])
        exercises.append(newEx)
        let afterAdd = EntryFlowLogic.nextRestInfo(
            in: exercises,
            justDoneExID: exercises[0].id,
            historyPrevExercise: { _ in nil }
        )
        timer.updateNext(
            nextWeight: afterAdd.nextWeight,
            nextReps: afterAdd.nextReps,
            nextExercise: afterAdd.nextExercise,
            nextSetLabel: afterAdd.nextSetLabel,
            nextIndex: afterAdd.nextIndex,
            nextTotal: afterAdd.nextTotal,
            allSetsDone: afterAdd.allSetsDone
        )
        XCTAssertFalse(timer.allSetsDone)
        XCTAssertEqual(timer.nextExercise, "上斜卧推")
        XCTAssertEqual(timer.nextReps, 10)
        XCTAssertEqual(timer.end, originalEnd)

        // 2. 删掉下一组（newS1）后指向再下一组（newS2），倒计时 end 不变
        exercises[1].sets.removeFirst()
        let afterDelete = EntryFlowLogic.nextRestInfo(
            in: exercises,
            justDoneExID: exercises[0].id,
            historyPrevExercise: { _ in nil }
        )
        timer.updateNext(
            nextWeight: afterDelete.nextWeight,
            nextReps: afterDelete.nextReps,
            nextExercise: afterDelete.nextExercise,
            nextSetLabel: afterDelete.nextSetLabel,
            nextIndex: afterDelete.nextIndex,
            nextTotal: afterDelete.nextTotal,
            allSetsDone: afterDelete.allSetsDone
        )
        XCTAssertEqual(timer.nextExercise, "上斜卧推")
        XCTAssertEqual(timer.nextReps, 8)
        XCTAssertEqual(timer.nextTotal, 1)
        XCTAssertEqual(timer.end, originalEnd)

        // 3. 手动点时长开始的休息（isManualRest）不更新
        timer.begin(60, exercise: "卧推")
        XCTAssertTrue(timer.isManualRest)
        timer.updateNext(
            nextWeight: "70 kg",
            nextReps: 10,
            nextExercise: "上斜卧推",
            nextSetLabel: "1",
            nextIndex: 1,
            nextTotal: 3,
            allSetsDone: false
        )
        XCTAssertNil(timer.nextExercise)
        XCTAssertNil(timer.nextWeight)
    }

    func testRestTimerFallbackFinishUsesNextIndexOnSwitchedExercise() {
        let timer = RestTimer.shared
        timer.endWorkoutActivity()
        defer { timer.endWorkoutActivity() }

        timer.begin(
            90,
            exercise: "卧推",
            setIndex: 4,
            setTotal: 4,
            nextWeight: "70 kg",
            nextReps: 10,
            nextExercise: "上斜卧推",
            nextSetLabel: "1",
            nextIndex: 1,
            nextTotal: 3
        )
        // 模拟离开记录页后回调已解除
        timer.onFinishCurrentSet = nil
        timer.finishCurrentSetFromLiveActivity()

        XCTAssertEqual(timer.currentExercise, "上斜卧推")
        XCTAssertEqual(timer.setIndex, 1)
        XCTAssertEqual(timer.setTotal, 3)
    }

    func testSwipeToDeleteOutcomeNeverDeletesOnCancelledOrFailed() {
        // 拉过 55% 但手势被系统打断（.cancelled / .failed）：只收回，绝不删除
        XCTAssertEqual(
            SwipeToDeleteLogic.outcome(state: .cancelled, pulled: 250, rowWidth: 320, velocityX: -900),
            .close
        )
        XCTAssertEqual(
            SwipeToDeleteLogic.outcome(state: .failed, pulled: 250, rowWidth: 320, velocityX: -900),
            .close
        )
        // 正常松手（.ended）过 55% → 删除；过 84pt → 停在露出删除；未达阈值 → 收回
        XCTAssertEqual(
            SwipeToDeleteLogic.outcome(state: .ended, pulled: 180, rowWidth: 320, velocityX: -100),
            .delete
        )
        XCTAssertEqual(
            SwipeToDeleteLogic.outcome(state: .ended, pulled: 90, rowWidth: 320, velocityX: 0),
            .open
        )
        XCTAssertEqual(
            SwipeToDeleteLogic.outcome(state: .ended, pulled: 30, rowWidth: 320, velocityX: 0),
            .close
        )
    }

    func testRepsTriggeredUncheckedSetKeepsHighlightRestBarAndLiveActivityAligned() throws {
        // 1. 填次数触发休息（byCheck: false），第 1 组未打勾：高亮、休息条、锁屏完成全部指向第 2 组，且锁屏完成时自动给第 1 组补勾（数字不动）
        let s1 = SetRow(w: "90", r: "8", done: false)
        let s2 = SetRow(w: "95", r: "6", done: false)
        var exercises = [Exercise(name: "卧推", sets: [s1, s2])]
        let exID = exercises[0].id
        let fired: Set<UUID> = [s1.id]
        let triggerByReps = EntryFlowLogic.RestTrigger(exID: exID, setID: s1.id, byCheck: false)

        let pending = EntryFlowLogic.pendingUncheckedSetID(trigger: triggerByReps, in: exercises, autoRestFired: fired)
        XCTAssertEqual(pending, s1.id)

        // 高亮 = 第 2 组
        let highlightID = EntryFlowLogic.currentActiveSetID(
            in: exercises,
            lastDoneExerciseID: exID,
            trigger: triggerByReps,
            autoRestFired: fired
        )
        XCTAssertEqual(highlightID, s2.id)

        // 休息条 / 锁屏 = 第 2 组
        let restInfo = EntryFlowLogic.nextRestInfo(
            in: exercises,
            justDoneExID: exID,
            excludingSetID: pending,
            historyPrevExercise: { _ in nil }
        )
        XCTAssertEqual(restInfo.nextSetLabel, "2")
        XCTAssertEqual(restInfo.nextIndex, 2)
        XCTAssertEqual(restInfo.nextReps, 6)

        // 锁屏点「完成这组」：先给第 1 组补勾（90 / 8 数字不变），再完成第 2 组
        let completed = try XCTUnwrap(
            EntryFlowLogic.completeSetFromLiveActivity(
                in: &exercises,
                anchorID: exID,
                pendingSetID: pending,
                fallbackWeight: restInfo.nextWeight,
                fallbackReps: restInfo.nextReps,
                historyPrevExercise: { _ in nil }
            )
        )
        XCTAssertEqual(completed.setID, s2.id)
        XCTAssertTrue(exercises[0].sets[0].isDone)
        XCTAssertEqual(exercises[0].sets[0].w, "90")
        XCTAssertEqual(exercises[0].sets[0].r, "8")
        XCTAssertTrue(exercises[0].sets[1].isDone)

        // 2. 打勾触发休息（byCheck: true），之后用户取消了第 1 组的勾：三处全部回到第 1 组
        let a1 = SetRow(w: "90", r: "8", done: false)   // 原本打勾后又取消
        let a2 = SetRow(w: "95", r: "6", done: false)
        var exCancel = [Exercise(name: "卧推", sets: [a1, a2])]
        let exCancelID = exCancel[0].id
        let triggerByCheck = EntryFlowLogic.RestTrigger(exID: exCancelID, setID: a1.id, byCheck: true)
        let firedCancel: Set<UUID> = [a1.id]

        let pendingAfterUncheck = EntryFlowLogic.pendingUncheckedSetID(
            trigger: triggerByCheck,
            in: exCancel,
            autoRestFired: firedCancel
        )
        XCTAssertNil(pendingAfterUncheck)

        XCTAssertEqual(
            EntryFlowLogic.currentActiveSetID(
                in: exCancel,
                lastDoneExerciseID: exCancelID,
                trigger: triggerByCheck,
                autoRestFired: firedCancel
            ),
            a1.id
        )
        let restAfterUncheck = EntryFlowLogic.nextRestInfo(
            in: exCancel,
            justDoneExID: exCancelID,
            excludingSetID: pendingAfterUncheck,
            historyPrevExercise: { _ in nil }
        )
        XCTAssertEqual(restAfterUncheck.nextSetLabel, "1")
        XCTAssertEqual(restAfterUncheck.nextIndex, 1)

        let completedAfterUncheck = try XCTUnwrap(
            EntryFlowLogic.completeSetFromLiveActivity(
                in: &exCancel,
                anchorID: exCancelID,
                pendingSetID: pendingAfterUncheck,
                fallbackWeight: restAfterUncheck.nextWeight,
                fallbackReps: restAfterUncheck.nextReps,
                historyPrevExercise: { _ in nil }
            )
        )
        XCTAssertEqual(completedAfterUncheck.setID, a1.id)
        XCTAssertTrue(exCancel[0].sets[0].isDone)
        XCTAssertFalse(exCancel[0].sets[1].isDone)
    }

    // MARK: - 4. 删组 / 删动作再撤销

    func testDeleteSetAndUndoPreservesAttributesAndConcurrentEdits() throws {
        let s0 = SetRow(w: "60", r: "10", done: true, tag: "W")
        let s1 = SetRow(w: "100", r: "8", p: [2, 1], done: true, tag: "D")
        let s2 = SetRow(w: "100", r: "8", done: false)
        var exercises = [Exercise(name: "坐姿推胸", sets: [s0, s1, s2])]
        var fired: Set<UUID> = [s0.id, s1.id]

        let undo = try XCTUnwrap(
            EntryFlowLogic.deleteSet(
                in: &exercises,
                autoRestFired: &fired,
                exID: exercises[0].id,
                setID: s1.id,
                isChinese: true
            )
        )
        XCTAssertEqual(undo.message, "已删除递减组")
        XCTAssertEqual(exercises[0].sets.map(\.id), [s0.id, s2.id])
        XCTAssertFalse(fired.contains(s1.id))

        // 中间修改另一组，撤销后改动不能丢
        exercises[0].sets[1].w = "105"
        exercises[0].sets[1].r = "10"

        EntryFlowLogic.restoreSet(undo.token, into: &exercises, autoRestFired: &fired)
        XCTAssertEqual(exercises[0].sets.map(\.id), [s0.id, s1.id, s2.id])
        let restored = exercises[0].sets[1]
        XCTAssertEqual(restored.id, s1.id)
        XCTAssertEqual(restored.w, "100")
        XCTAssertEqual(restored.r, "8")
        XCTAssertEqual(restored.done, true)
        XCTAssertEqual(restored.tag, "D")
        XCTAssertEqual(restored.p, [2, 1])
        XCTAssertTrue(fired.contains(s1.id))
        // 中间对 s2 的修改仍在
        XCTAssertEqual(exercises[0].sets[2].w, "105")
        XCTAssertEqual(exercises[0].sets[2].r, "10")

        // 文案检查：热身组与普通组
        XCTAssertEqual(EntryFlowLogic.deleteSetMessage(label: "W", isChinese: true), "已删除热身组")
        XCTAssertEqual(EntryFlowLogic.deleteSetMessage(label: "3", isChinese: true), "已删除第 3 组")
        XCTAssertEqual(EntryFlowLogic.deleteSetMessage(label: "W", isChinese: false), "Warm-up set deleted")
        XCTAssertEqual(EntryFlowLogic.deleteSetMessage(label: "D", isChinese: false), "Drop set deleted")
        XCTAssertEqual(EntryFlowLogic.deleteSetMessage(label: "3", isChinese: false), "Set 3 deleted")
    }

    func testUndoSetAfterExerciseDeletedDoesNotCrash() throws {
        let s1 = SetRow(w: "80", r: "8", done: true)
        var exercises = [Exercise(name: "卧推", sets: [s1])]
        var fired: Set<UUID> = [s1.id]

        let undo = try XCTUnwrap(
            EntryFlowLogic.deleteSet(
                in: &exercises,
                autoRestFired: &fired,
                exID: exercises[0].id,
                setID: s1.id
            )
        )
        exercises.removeAll()

        EntryFlowLogic.restoreSet(undo.token, into: &exercises, autoRestFired: &fired)
        XCTAssertTrue(exercises.isEmpty)
        XCTAssertFalse(fired.contains(s1.id))
    }

    func testDeleteExerciseAndUndoRestoresPositionAndFiredSets() throws {
        let s1 = SetRow(w: "80", r: "8", done: true)
        let ex1 = Exercise(name: "卧推", sets: [s1])
        let ex2 = Exercise(name: "上斜卧推", sets: [SetRow(w: "60", r: "10")])
        var exercises = [ex1, ex2]
        var fired: Set<UUID> = [s1.id]

        let undo = try XCTUnwrap(
            EntryFlowLogic.deleteExercise(
                in: &exercises,
                autoRestFired: &fired,
                exID: ex1.id,
                isChinese: true
            )
        )
        XCTAssertEqual(undo.message, "已删除\(ex1.displayName)")
        XCTAssertEqual(exercises.map(\.id), [ex2.id])
        XCTAssertFalse(fired.contains(s1.id))

        EntryFlowLogic.restoreExercise(undo.token, into: &exercises, autoRestFired: &fired)
        XCTAssertEqual(exercises.map(\.id), [ex1.id, ex2.id])
        XCTAssertTrue(fired.contains(s1.id))
    }

    // MARK: - 5. 导航栏左边按钮三种文字

    func testLeadingButtonThreeStates() {
        XCTAssertEqual(
            EntryView.leadingButtonTitle(isNew: true, hasExercises: false, note: ""),
            String(localized: "Cancel")
        )
        XCTAssertEqual(
            EntryView.leadingButtonTitle(isNew: true, hasExercises: false, note: "   \n "),
            String(localized: "Cancel")
        )
        XCTAssertEqual(
            EntryView.leadingButtonTitle(isNew: true, hasExercises: true, note: ""),
            String(localized: "Minimize")
        )
        XCTAssertEqual(
            EntryView.leadingButtonTitle(isNew: true, hasExercises: false, note: "今天状态不错"),
            String(localized: "Minimize")
        )
        XCTAssertEqual(
            EntryView.leadingButtonTitle(isNew: false, hasExercises: false, note: ""),
            String(localized: "Close")
        )
        XCTAssertEqual(
            EntryView.leadingButtonTitle(isNew: false, hasExercises: true, note: "已保存"),
            String(localized: "Close")
        )
    }
}
