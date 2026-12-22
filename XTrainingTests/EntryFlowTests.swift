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
            justDoneSet: a1,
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
            justDoneSet: ex1Done.sets[1],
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
            justDoneSet: ex2Done.sets[0],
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
        XCTAssertEqual(rest.lockTitle, "卧推 · 下一组第 1 组")
        XCTAssertEqual(rest.lockSubtitle, "目标 上斜卧推 70 kg × 10")

        var inSet = rest
        inSet.phase = "set"
        XCTAssertEqual(inSet.lockTitle, "上斜卧推 · 第 1 组进行中")
        XCTAssertEqual(inSet.lockSubtitle, "70 kg × 10")
        XCTAssertEqual(inSet.compactSetText, "1/3")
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
