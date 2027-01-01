import SwiftUI
import UIKit
import XCTest
@testable import XTraining

@MainActor
final class HomePhaseTests: XCTestCase {

    // MARK: - 点「今日训练」打开哪一页

    func testTodayCardOpensSummaryOnlyWhenFinished() {
        var strength = Workout()
        strength.exercises = [Exercise(name: "卧推", sets: [SetRow(w: "80", r: "8")])]
        XCTAssertTrue(HomeView.todayCardOpensSummary(strength, phase: .after))
        XCTAssertTrue(HomeView.todayCardOpensSummary(strength, phase: .rest))
        XCTAssertFalse(HomeView.todayCardOpensSummary(strength, phase: .during), "没练完接着练")

        var cardio = Workout()
        cardio.exercises = [Exercise(name: "跑步机", sets: [SetRow(min: "20")])]
        XCTAssertFalse(HomeView.todayCardOpensSummary(cardio, phase: .after), "纯有氧还是开有氧详情")
    }

    // MARK: - 1. HomePhase 状态机

    func testHomePhaseCombinationsAndDraftPriority() {
        XCTAssertEqual(HomeView.homePhase(hasDraft: false, trained: false, isRestOnly: true, done: false), .rest)
        XCTAssertEqual(HomeView.homePhase(hasDraft: false, trained: false, isRestOnly: false, done: false), .before)
        XCTAssertEqual(HomeView.homePhase(hasDraft: false, trained: true, isRestOnly: false, done: false), .during)
        XCTAssertEqual(HomeView.homePhase(hasDraft: false, trained: true, isRestOnly: false, done: true), .after)

        // 休息日最优先：有草稿、练过、练完了，点了休息都显示休息日
        XCTAssertEqual(HomeView.homePhase(hasDraft: true, trained: false, isRestOnly: true, done: false), .rest)
        XCTAssertEqual(HomeView.homePhase(hasDraft: false, trained: true, isRestOnly: true, done: false), .rest)
        XCTAssertEqual(HomeView.homePhase(hasDraft: true, trained: true, isRestOnly: true, done: true), .rest)
        // 没点休息时，有草稿优先判定为 .during（即使今天已标记 done）
        XCTAssertEqual(HomeView.homePhase(hasDraft: true, trained: true, isRestOnly: false, done: true), .during)

        // 草稿进度：已开始打勾时，未打勾但预填参考次数的组不算已完成
        let draftEx = Exercise(name: "蝴蝶机夹胸", sets: [
            SetRow(w: "65", r: "12", done: true),
            SetRow(w: "62.5", r: "12", done: false),
            SetRow(w: "60", r: "12", done: false),
        ])
        let dp = HomeView.draftProgress(in: [draftEx])
        XCTAssertEqual(dp.done, 1)
        XCTAssertEqual(dp.total, 3)
    }

    // MARK: - 点「今天休息」结束今天所有训练

    func testRestTodayEndsDraftKeepsDoneSetsAndShowsRest() {
        let store = Store()
        let origWorkouts = store.workouts, origRest = store.restDays, origDraft = EntryDraft.load()
        defer {
            store.workouts = origWorkouts
            store.restDays = origRest
            if let origDraft { EntryDraft.save(origDraft) } else { EntryDraft.clear() }
        }
        store.workouts = []
        store.restDays = []
        var draft = Workout()
        draft.id = "rest-ends-draft"
        draft.date = Day.today
        draft.exercises = [
            Exercise(name: "卧推", sets: [SetRow(w: "90", r: "8", done: true), SetRow(w: "90", r: "8")]),
            Exercise(name: "上斜卧推", sets: [SetRow(w: "60", r: "10")]),
        ]
        EntryDraft.save(draft)

        HomeView.endTodayForRest(store: store)

        XCTAssertFalse(EntryDraft.hasDraft)
        XCTAssertEqual(store.restDays, [Day.today])
        let saved = store.workouts.first { $0.id == "rest-ends-draft" }
        XCTAssertEqual(saved?.exercises.map(\.name), ["卧推"])
        XCTAssertEqual(saved?.exercises.first?.sets.count, 1)
        XCTAssertEqual(HomeView.homePhase(hasDraft: EntryDraft.hasDraft, trained: !store.todays.isEmpty, isRestOnly: true, done: false), .rest)
    }

    func testRestTodayDropsUntouchedTemplateButKeepsTypedSets() {
        let plan = [
            PrepEx(name: "深蹲", rows: [SetRow(w: "100", r: "8"), SetRow(w: "100", r: "8")]),
        ]
        // 模板刚打开、什么都没做：不留空记录
        let untouched = Cycle.workout(from: plan, parts: ["腿"])
        XCTAssertNil(FocusLogic.closedForRest(untouched, plans: [plan]))

        // 没打勾、但自己改过数字的组要留下
        var typed = untouched
        typed.exercises[0].sets[0] = SetRow(w: "110", r: "6")
        let kept = FocusLogic.closedForRest(typed, plans: [plan])
        XCTAssertEqual(kept?.exercises.first?.sets.map(\.w), ["110"])
    }

    // MARK: - 2. 首页大卡四种状态下高度严格等于 281

    func testHeroBannerHeightStays281AcrossAllFourPhases() {
        let store = Store()
        let origWorkouts = store.workouts
        let origRest = store.restDays
        let origDone = store.doneDays
        let origCycle = store.cycle
        let origDraft = EntryDraft.load()
        defer {
            store.workouts = origWorkouts
            store.restDays = origRest
            store.doneDays = origDone
            store.cycle = origCycle
            if let origDraft { EntryDraft.save(origDraft) } else { EntryDraft.clear() }
        }

        let today = Day.today
        store.cycle = Cycle(on: true, steps: [["胸"], ["背"]], start: today)
        let target = CGSize(width: 393, height: UIView.layoutFittingExpandedSize.height)

        func measureHeight() -> CGFloat {
            let host = UIHostingController(
                rootView: HomeView(testProbe: .homeHero)
                    .frame(width: 393)
                    .environmentObject(store)
            )
            return host.sizeThatFits(in: target).height
        }

        // 1) before
        EntryDraft.clear()
        store.workouts = []
        store.restDays = []
        store.doneDays = []
        XCTAssertEqual(measureHeight(), HomeView.heroBannerHeight, accuracy: 0.5)

        // 2) rest
        store.restDays = [today]
        XCTAssertEqual(measureHeight(), HomeView.heroBannerHeight, accuracy: 0.5)

        // 3) during（带进度条的草稿态）
        store.restDays = []
        var draft = Workout()
        draft.id = "phase-height-draft"
        draft.date = today
        draft.parts = ["胸"]
        draft.exercises = [Exercise(name: "卧推", sets: [
            SetRow(w: "90", r: "8", done: true),
            SetRow(w: "90", r: "8", done: false),
        ])]
        EntryDraft.save(draft)
        XCTAssertEqual(measureHeight(), HomeView.heroBannerHeight, accuracy: 0.5)

        // 4) after（练完态）
        EntryDraft.clear()
        store.workouts = [draft]
        store.doneDays = [today]
        XCTAssertEqual(measureHeight(), HomeView.heroBannerHeight, accuracy: 0.5)

        // 5) 带 5pt 进度条的 HeroTopBannerView 本身高度仍严格 281
        let bannerWithProgress = UIHostingController(
            rootView: HeroTopBannerView(
                tag: "正在练 · 40 分钟",
                title: "胸，还差 2 组",
                subtitle: "下一组：蝴蝶机夹胸 62.5 kg × 12",
                buttonTitle: "继续训练",
                restGlass: false,
                isDoneGlass: false,
                onStartTap: {},
                roundAllCorners: true,
                onOpenDetails: {},
                progress: 0.72
            )
            .frame(width: 393)
        )
        XCTAssertEqual(bannerWithProgress.sizeThatFits(in: target).height, HomeView.heroBannerHeight, accuracy: 0.5)
    }

    // MARK: - 3. 首页模块顺序（新用户 + 老用户升级迁移 + 隐藏保留）

    func testHomeLayoutDefaultLegacyUpgradeAndHiddenPreserved() {
        // 新用户默认顺序
        let fresh = HomeLayout.order(from: "")
        XCTAssertEqual(fresh, [.week, .today, .coach, .todo, .musicGlobe, .race, .body, .habits, .friends, .log])

        // 老用户存过完整旧顺序（无 week 和 todo）→ week 和 todo 插到 musicGlobe 前面
        let legacyRaw = "body,musicGlobe,today,coach,race,habits,friends,log"
        let migrated = HomeLayout.order(from: legacyRaw)
        let weekIdx = migrated.firstIndex(of: .week)!
        let todoIdx = migrated.firstIndex(of: .todo)!
        let mgIdx = migrated.firstIndex(of: .musicGlobe)!
        XCTAssertEqual(migrated[0], .body)
        XCTAssertLessThan(weekIdx, mgIdx)
        XCTAssertLessThan(todoIdx, mgIdx)
        XCTAssertEqual(migrated.count, HomeModule.allCases.count)

        // 用户隐藏过的模块继续隐藏
        let visible = HomeLayout.visible(orderRaw: legacyRaw, hiddenRaw: "friends,race")
        XCTAssertFalse(visible.contains(.friends))
        XCTAssertFalse(visible.contains(.race))
        XCTAssertTrue(visible.contains(.week))
    }

    // MARK: - 4. 这周计划（实际部位、过去未练不算、周一/周日边界、跨年周）

    func testHomeWeekPlanActualPartsMissedDaysBoundariesAndCrossYear() {
        var weekly = Cycle(on: true, steps: [["胸"], ["背"], [], ["腿"], ["肩", "手臂"], [], []], start: "2026-12-14")
        weekly.weekly = true

        // 2026-12-16 是周三：周一练了腿（与计划不同，应显示实际练的腿），周二没练（应为 .missed "–"，不算次数）
        var monWorkout = Workout()
        monWorkout.date = "2026-12-14"
        monWorkout.parts = ["腿"]
        monWorkout.exercises = [Exercise(name: "深蹲", sets: [SetRow(w: "100", r: "8", done: true)])]

        let plan = HomeWeekPlan.build(cycle: weekly, workouts: [monWorkout], today: "2026-12-16", isChinese: true)
        XCTAssertEqual(plan.days.count, 7)
        XCTAssertEqual(plan.days.first?.date, "2026-12-14") // 周一
        XCTAssertEqual(plan.days.last?.date, "2026-12-20")  // 周日
        XCTAssertEqual(plan.trainedCount, 1)
        XCTAssertEqual(plan.days[0].shortText, "腿")
        if case .trained(let parts) = plan.days[0].state {
            XCTAssertEqual(parts, ["腿"])
        } else {
            XCTFail("Monday should be .trained")
        }
        XCTAssertEqual(plan.days[1].state, .missed)
        XCTAssertEqual(plan.days[1].shortText, "–")
        if case .todayUnworked = plan.days[2].state {
            // Wednesday rest day today
        } else {
            XCTFail("Wednesday should be .todayUnworked")
        }
        XCTAssertEqual(plan.days[3].shortText, "腿")
        XCTAssertEqual(plan.days[4].shortText, "肩臂")
        XCTAssertEqual(plan.days[5].shortText, "休")

        // 周一边界（2026-12-14）与周日边界（2026-12-20）
        XCTAssertEqual(HomeWeekPlan.build(cycle: weekly, workouts: [], today: "2026-12-14").days.first?.date, "2026-12-14")
        XCTAssertEqual(HomeWeekPlan.build(cycle: weekly, workouts: [], today: "2026-12-20").days.last?.date, "2026-12-20")

        // 跨年周：2026-01-01 是周四，周一为 2025-12-29，周日为 2026-01-04
        let crossYear = HomeWeekPlan.build(cycle: weekly, workouts: [], today: "2026-01-01")
        XCTAssertEqual(crossYear.days.first?.date, "2025-12-29")
        XCTAssertEqual(crossYear.days.last?.date, "2026-01-04")

        // 三部位以上缩写
        XCTAssertEqual(HomeWeekPlan.shortPartText(["胸", "肩", "手臂"], isChinese: true), "胸+")
        XCTAssertEqual(HomeWeekPlan.shortPartText(["手臂"], isChinese: false), "Ar")
    }

    // MARK: - 5. HomeTodo.items（完成过滤、上限 3 条、练前/练后顺序、未到点补剂、开关、隐藏习惯）

    func testHomeTodoFilteringOrderingFeatureFlagsAndHiddenHabits() {
        let morningSupp = Supplement(name: "维生素D", nutrients: [], perServing: "粒", dose: 1, slot: .breakfast, doseSource: .custom)
        let nightSupp = Supplement(name: "镁", nutrients: [], perServing: "粒", dose: 1, slot: .bedtime, doseSource: .custom)
        let postSupp = Supplement(name: "蛋白粉", nutrients: [], perServing: "勺", dose: 1, slot: .postWorkout, doseSource: .custom)

        let reminders: [Supplement.Slot: Int] = [.breakfast: 8 * 60 + 30, .bedtime: 22 * 60 + 30]
        let now15 = 15 * 60 // 下午 3 点：早饭后到点，睡前未到点

        // 练前顺序：到点补剂 → 喝水 → 蛋白质 → 练后补剂 → 步数（最多 3 条）
        let beforeItems = HomeTodo.items(
            phase: .before,
            waterML: 1000,
            proteinG: 80,
            proteinGoalG: 140,
            steps: 3000,
            stepGoal: 8000,
            supplements: [morningSupp, nightSupp, postSupp],
            intakeStatuses: [:],
            reminderMinutes: reminders,
            nowMinutes: now15,
            hiddenHabits: [],
            dietEnabled: true,
            healthLabEnabled: true,
            isChinese: true
        )
        XCTAssertEqual(beforeItems.count, 3)
        XCTAssertEqual(beforeItems[0].kind, .supplement(morningSupp.id))
        XCTAssertEqual(beforeItems[1].kind, .water)
        XCTAssertEqual(beforeItems[2].kind, .protein)
        XCTAssertFalse(beforeItems.contains { $0.kind == .supplement(nightSupp.id) })

        // 练完后顺序：练后补剂 → 蛋白质 → 喝水
        let afterItems = HomeTodo.items(
            phase: .after,
            waterML: 1000,
            proteinG: 80,
            proteinGoalG: 140,
            steps: 3000,
            stepGoal: 8000,
            supplements: [morningSupp, nightSupp, postSupp],
            intakeStatuses: [:],
            reminderMinutes: reminders,
            nowMinutes: now15,
            hiddenHabits: [],
            dietEnabled: true,
            healthLabEnabled: true,
            isChinese: true
        )
        XCTAssertEqual(afterItems.map(\.kind), [.supplement(postSupp.id), .protein, .water])

        // 送审版关闭 diet & healthLab：只剩喝水和步数
        let reviewItems = HomeTodo.items(
            phase: .before,
            waterML: 1000,
            proteinG: 80,
            proteinGoalG: 140,
            steps: 3000,
            stepGoal: 8000,
            supplements: [morningSupp, postSupp],
            intakeStatuses: [:],
            reminderMinutes: reminders,
            nowMinutes: now15,
            hiddenHabits: [],
            dietEnabled: false,
            healthLabEnabled: false,
            isChinese: true
        )
        XCTAssertEqual(reviewItems.map(\.kind), [.water, .steps])

        // 隐藏的习惯 & 已达标的不出现
        let hiddenAndDone = HomeTodo.items(
            phase: .before,
            waterML: 2500, // 已达标
            proteinG: 150, // 已达标
            proteinGoalG: 140,
            steps: 3000,
            stepGoal: 8000,
            supplements: [morningSupp],
            intakeStatuses: [morningSupp.id: .taken],
            reminderMinutes: reminders,
            nowMinutes: now15,
            hiddenHabits: [.steps],
            dietEnabled: true,
            healthLabEnabled: true,
            isChinese: true
        )
        XCTAssertTrue(hiddenAndDone.isEmpty)
    }

    // MARK: - 6. 喝水撤销后数字还原且不写入 Apple 健康

    func testWaterUndoRestoresValueAndSkipsHealthWrite() async {
        let suiteName = "xt.test.water.undo.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        let habits = HabitStore(defaults: ud)
        var writtenToHealth: [Double] = []
        habits.onWriteWaterToHealth = { ml in
            writtenToHealth.append(ml)
        }

        let day = "2026-04-20"
        XCTAssertEqual(habits.todayWaterML(day: day), 0)

        // 延迟写健康 + 立刻撤销 → 本地回到 0 且 flush 后不写健康
        habits.addWater(ml: 250, day: day, deferHealthWrite: true)
        XCTAssertEqual(habits.todayWaterML(day: day), 250)
        habits.removeWater(ml: 250, day: day)
        XCTAssertEqual(habits.todayWaterML(day: day), 0)
        habits.flushPendingWaterToHealth()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(writtenToHealth.isEmpty)

        // 再次喝水但不撤销 → flush 后正常写入健康
        habits.addWater(ml: 250, day: day, deferHealthWrite: true)
        XCTAssertEqual(habits.todayWaterML(day: day), 250)
        habits.flushPendingWaterToHealth()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(writtenToHealth, [250])
    }

    // MARK: - 7. 大队长单行摘要与恢复副标题

    func testCoachCompactFirstSentenceAndRecoverySubtitle() {
        let s = CoachHomeCard.firstSentence(of: "昨晚睡得不错，今天正常推胸。重量可以加 2.5 kg。")
        XCTAssertEqual(s, "昨晚睡得不错，今天正常推胸。")

        let rec = CoachSnapshot.Recovery(lastSleepMin: 453, latestRHR: 58)
        XCTAssertEqual(CoachHomeCard.recoverySubtitle(from: rec, isChinese: true), "睡眠 7:33 · 静息心率 58")
        XCTAssertEqual(CoachHomeCard.recoverySubtitle(from: CoachSnapshot.Recovery(lastSleepMin: 453), isChinese: true), "睡眠 7:33")
        XCTAssertNil(CoachHomeCard.recoverySubtitle(from: CoachSnapshot.Recovery(), isChinese: true))
    }

    // MARK: - 8. REVIEW-2 #4：从首页看小结，过几个小时时长不变

    func testSummaryFromHomeKeepsStableMinutesHoursLater() {
        var w = Workout()
        w.id = "home-readonly-summary"
        w.date = "2026-04-20"
        w.parts = ["胸"]
        let startSec: Double = 1_710_000_000
        w.createdAt = startSec * 1000
        w.editedAt = startSec + 55 * 60
        w.exercises = [
            Exercise(name: "卧推", sets: [SetRow(w: "90", r: "8", done: true)])
        ]

        let immediately = HomeView.summaryForWorkout(w, history: [], now: Date(timeIntervalSince1970: startSec + 55 * 60), isChinese: true)
        let sixHoursLater = HomeView.summaryForWorkout(w, history: [], now: Date(timeIntervalSince1970: startSec + 6 * 3600), isChinese: true)

        XCTAssertEqual(immediately.minutes, 55)
        XCTAssertEqual(sixHoursLater.minutes, 55)
    }

    // MARK: - 9. REVIEW-2 #5：连加两杯后撤销，本地少一杯，写进健康的只有一杯

    func testConsecutiveTwoCupsThenUndoWritesOnlyOneCupToHealth() async {
        let suiteName = "xt.test.water.two.cups.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        let habits = HabitStore(defaults: ud)
        var writtenToHealth: [Double] = []
        habits.onWriteWaterToHealth = { ml in
            writtenToHealth.append(ml)
        }

        let day = "2026-04-20"
        // 第 1 杯
        habits.logWaterWithPendingFlush(ml: 250, day: day)
        XCTAssertEqual(habits.todayWaterML(day: day), 250)
        // 连续第 2 杯：先落盘第 1 杯，再延迟记录第 2 杯
        habits.logWaterWithPendingFlush(ml: 250, day: day)
        XCTAssertEqual(habits.todayWaterML(day: day), 500)
        // 撤销第 2 杯
        habits.removeWater(ml: 250, day: day)
        // 撤销条消失时触发 flush
        habits.flushPendingWaterToHealth()
        try? await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(habits.todayWaterML(day: day), 250)
        XCTAssertEqual(writtenToHealth, [250])
    }

    // MARK: - 10. REVIEW-2 #6 & #7 & #2 联动：只有有氧不显示「还差」且不收起模块；不编时长；练完大卡与小结一致

    func testCardioOnlyTodayNoRemainingCopyAndModulesStayVisible() {
        var cardio = Workout()
        cardio.id = "cardio-only"
        cardio.date = "2026-04-20"
        cardio.parts = ["有氧"]
        cardio.exercises = [Exercise(name: "跑步", sets: [SetRow(min: "35")])]

        XCTAssertTrue(HomeView.isCardioOnlyToday([cardio]))
        XCTAssertFalse(HomeView.shouldCollapseHomeModules(hasDraft: false))
        XCTAssertTrue(HomeView.shouldCollapseHomeModules(hasDraft: true))

        let content = HomeView.duringHeroContent(
            draft: nil,
            todays: [cardio],
            targetSetsForSaved: 16,
            isChinese: true
        )
        XCTAssertEqual(content.tag, "今天练过了")
        XCTAssertEqual(content.title, "有氧")
        XCTAssertEqual(content.subtitle, "35 分钟")
        XCTAssertNil(content.progress)
        XCTAssertFalse(content.title.contains("还差"))
        XCTAssertFalse((content.subtitle ?? "").contains("还差"))

        // 没有草稿且已练力量，拿不到时长时不编数，小字用「今天练过了」
        var strengthNoTime = Workout()
        strengthNoTime.id = "strength-no-time"
        strengthNoTime.date = "2026-04-20"
        strengthNoTime.parts = ["胸"]
        strengthNoTime.createdAt = 0
        strengthNoTime.editedAt = 0
        strengthNoTime.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "90", r: "8", done: true),
                SetRow(w: "90", r: "8", done: true),
                SetRow(w: "90", r: "8", done: false),
            ])
        ]
        let savedContent = HomeView.duringHeroContent(
            draft: nil,
            todays: [strengthNoTime],
            targetSetsForSaved: 12,
            isChinese: true
        )
        XCTAssertEqual(savedContent.tag, "今天练过了")
        XCTAssertFalse(savedContent.tag.contains("分钟"))

        // 有草稿但拿不到时长时，只写「正在练」，不编时长
        let draftContent = HomeView.duringHeroContent(
            draft: strengthNoTime,
            todays: [],
            targetSetsForSaved: 12,
            isChinese: true
        )
        XCTAssertEqual(draftContent.tag, "正在练")
        XCTAssertFalse(draftContent.tag.contains("分钟"))

        // 练完大卡与小结走同一口径：只算打勾的 2 组（1440 kg），不算第 3 组预填未打勾
        let prevUnit = UserDefaults.standard.string(forKey: WU.key)
        UserDefaults.standard.set("kg", forKey: WU.key)
        defer {
            if let prevUnit { UserDefaults.standard.set(prevUnit, forKey: WU.key) }
            else { UserDefaults.standard.removeObject(forKey: WU.key) }
        }
        let afterSub = HomeView.afterHeroSubtitle(todays: [strengthNoTime], isChinese: true)
        XCTAssertTrue(afterSub.contains("2 组"))
        XCTAssertTrue(afterSub.contains("1,440 kg"))
    }
}
