import SwiftUI
import UIKit
import XCTest
@testable import XTraining

final class TodayTrainingTests: XCTestCase {
    private func sets(_ xs: [(String, String)]) -> [SetRow] { xs.map { SetRow(w: $0.0, r: $0.1) } }

    func testCompareUp() {
        let c = TodayTraining.compare(today: sets([("30", "10"), ("32.5", "8")]), previous: sets([("30", "10"), ("30", "8")]))
        XCTAssertEqual(c, .up(2.5))
    }
    func testCompareMoreSets() {
        let c = TodayTraining.compare(today: sets([("10", "15"), ("10", "15"), ("10", "12")]), previous: sets([("10", "15"), ("10", "15")]))
        XCTAssertEqual(c, .moreSets(1))
    }
    func testCompareSame() {
        let c = TodayTraining.compare(today: sets([("60", "10"), ("60", "8")]), previous: sets([("60", "9"), ("60", "8")]))
        XCTAssertEqual(c, .same)
    }
    func testCompareLower() {
        let c = TodayTraining.compare(today: sets([("50", "10")]), previous: sets([("60", "8")]))
        XCTAssertEqual(c, .down(10))
    }
    func testCompareFirst() {
        XCTAssertEqual(TodayTraining.compare(today: sets([("20", "10")]), previous: nil), .first)
        XCTAssertEqual(TodayTraining.compare(today: sets([("20", "10")]), previous: []), .first)
    }
    func testPreviousSetsSkipsToday() {
        var today = Workout(); today.date = "2026-12-04"
        today.exercises = [Exercise(name: "哑铃卧推", sets: sets([("35", "8")]))]
        var old = Workout(); old.date = "2026-12-02"
        old.exercises = [Exercise(name: "哑铃卧推", sets: sets([("30", "10")]))]
        var older = Workout(); older.date = "2026-11-28"
        older.exercises = [Exercise(name: "哑铃卧推", sets: sets([("25", "10")]))]
        let r = Store.previousSets("哑铃卧推", in: [today, older, old], before: "2026-12-04")
        XCTAssertEqual(r?.first?.w, "30")
        XCTAssertNil(Store.previousSets("深蹲", in: [today, old], before: "2026-12-04"))
    }
    func testDurationHiddenWithoutEditedAt() {
        let start = Date(timeIntervalSince1970: 1_800_000_000).timeIntervalSince1970
        XCTAssertNil(TodayTraining.minutes(startMs: start * 1000, endSec: 0))
        XCTAssertEqual(TodayTraining.minutes(startMs: start * 1000, endSec: start + 52 * 60), 52)
        XCTAssertNil(TodayTraining.minutes(startMs: start * 1000, endSec: start + 400 * 60))
        let sub = TodayTraining.subtitle(parts: ["胸", "肩"], startMs: start * 1000)
        XCTAssertTrue(sub.hasPrefix("\(Parts.display("胸")) + \(Parts.display("肩")) · "), sub)
        XCTAssertFalse(sub.isEmpty)
    }
    func testSetTrends() {
        let t = TodayTraining.trends(today: sets([("30", "10"), ("32.5", "8"), ("35", "6")]), previous: sets([("30", "10"), ("30", "8"), ("32.5", "6")]))
        XCTAssertEqual(t, [.flat, .up, .pr])
        let d = TodayTraining.trends(today: sets([("60", "10"), ("55", "9")]), previous: sets([("60", "10"), ("60", "9")]))
        XCTAssertEqual(d, [.flat, .down])
        XCTAssertEqual(TodayTraining.trends(today: sets([("20", "10")]), previous: nil), [.flat])
    }
    func testChipText() {
        XCTAssertEqual(TodayTraining.chip(SetRow(w: "", r: "12"), cardio: false), "0×12")
        XCTAssertEqual(TodayTraining.chip(SetRow(min: "20"), cardio: true), String(localized: "20 min"))
    }

    func testHomeChosenChestUpdatesStartButtonTitleAndNewWorkoutParts() {
        let chosen = HomeView.resolvedChosen(
            picked: ["胸"],
            cycleOn: false,
            cycleStep: [],
            todaysParts: []
        )
        XCTAssertEqual(chosen, ["胸"])

        // 选中「胸」后：中文按钮为「开始 · 胸」、大卡标题为「今天练胸」；英文为「Start · Chest」与「Today: Chest」
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: false, chosen: chosen, isChinese: true),
            "开始 · 胸"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: false, chosen: chosen, isChinese: false),
            "Start · Chest"
        )
        XCTAssertEqual(
            HomeView.heroTitleText(isRestOnly: false, todaysParts: [], chosen: chosen, isChinese: true),
            "今天练胸"
        )

        // 新建训练的部位与选中部位一致（现有部位 id 为 ["胸"]）
        let created = HomeView.makeWorkout(parts: chosen, draft: nil, existingWorkoutIDs: [])
        XCTAssertEqual(created.parts, ["胸"])

        // 多选部位同样保持 Parts.all 顺序与按钮文案
        let multi = ["胸", "肩"]
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: false, chosen: multi, isChinese: true),
            "开始 · 胸 + 肩"
        )
        XCTAssertEqual(HomeView.makeWorkout(parts: multi, draft: nil, existingWorkoutIDs: []).parts, ["胸", "肩"])
    }

    func testRestDayStartButtonTitleAndGlassState() {
        // 休息日（isRestOnly && !hasDraft && !trained）：不显示「开始训练」，显示玻璃样式的「照常训练 / Train Anyway」
        XCTAssertTrue(HomeView.isRestGlassButton(hasDraft: false, trained: false, isRestOnly: true))
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: true, chosen: [], isChinese: true),
            "照常训练"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: true, chosen: ["胸"], isChinese: true),
            "照常训练"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: true, chosen: [], isChinese: false),
            "Train Anyway"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: true, chosen: ["胸"], isChinese: false),
            "Train Anyway"
        )
        XCTAssertEqual(
            HomeView.heroTitleText(isRestOnly: true, todaysParts: [], chosen: ["胸"], isChinese: true),
            "休息日"
        )
        XCTAssertEqual(
            HomeView.heroTitleText(isRestOnly: true, todaysParts: [], chosen: ["胸"], isChinese: false),
            "Rest Day"
        )

        // 有草稿或今天已练时，优先显示「继续训练 / Continue Workout」且不用休息日玻璃按钮
        XCTAssertFalse(HomeView.isRestGlassButton(hasDraft: true, trained: false, isRestOnly: true))
        XCTAssertFalse(HomeView.isRestGlassButton(hasDraft: false, trained: true, isRestOnly: true))
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: true, trained: false, isRestOnly: true, chosen: [], isChinese: true),
            "继续训练"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: true, isRestOnly: true, chosen: [], isChinese: false),
            "Continue Workout"
        )

        // 取消休息或休息日手选部位（退出 isRestOnly）后恢复常规白色按钮文案
        XCTAssertFalse(HomeView.isRestGlassButton(hasDraft: false, trained: false, isRestOnly: false))
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: false, chosen: [], isChinese: true),
            "开始训练"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: false, isRestOnly: false, chosen: [], isChinese: false),
            "Start Workout"
        )
    }

    func testDoneWorkoutStartButtonTitleAndGlassState() {
        // 已完成今天训练（无草稿）：变成玻璃样式「查看今天训练 / View Today's Workout」
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: true, isRestOnly: false, chosen: [], done: true, isChinese: true),
            "查看今天训练"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: true, isRestOnly: false, chosen: [], done: true, isChinese: false),
            "View Today's Workout"
        )
        XCTAssertTrue(HomeView.isRestGlassButton(hasDraft: false, trained: true, isRestOnly: false, done: true))

        // 有未保存草稿时优先显示「继续训练」且仍用白色主按钮
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: true, trained: true, isRestOnly: false, chosen: [], done: true, isChinese: true),
            "继续训练"
        )
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: true, trained: true, isRestOnly: false, chosen: [], done: true, isChinese: false),
            "Continue Workout"
        )
        XCTAssertFalse(HomeView.isRestGlassButton(hasDraft: true, trained: true, isRestOnly: false, done: true))

        // 未点完成时保持原有「继续训练」行为不变
        XCTAssertEqual(
            HomeView.startButtonTitle(hasDraft: false, trained: true, isRestOnly: false, chosen: [], done: false, isChinese: true),
            "继续训练"
        )
        XCTAssertFalse(HomeView.isRestGlassButton(hasDraft: false, trained: true, isRestOnly: false, done: false))
    }

    @MainActor
    func testHeroBannerAndCardHeightMatchAcrossNormalAndRestDay() {
        let store = Store()
        let origWorkouts = store.workouts
        let origRest = store.restDays
        let origDone = store.doneDays
        let origCycle = store.cycle
        defer {
            store.workouts = origWorkouts
            store.restDays = origRest
            store.doneDays = origDone
            store.cycle = origCycle
        }

        store.workouts = []
        store.doneDays = []
        store.cycle = Cycle(on: true, steps: [["胸"], ["背"]], start: Day.today)

        for width: CGFloat in [400, 768] {
            let target = CGSize(width: width, height: UIView.layoutFittingExpandedSize.height)

            store.restDays = []
            let normalBannerHost = UIHostingController(
                rootView: HomeView(testProbe: .banner)
                    .frame(width: width)
                    .environmentObject(store)
            )
            let hNormalBanner = normalBannerHost.sizeThatFits(in: target).height

            let normalCardHost = UIHostingController(
                rootView: HomeView(testProbe: .card)
                    .frame(width: width)
                    .environmentObject(store)
            )
            let hNormalCard = normalCardHost.sizeThatFits(in: target).height

            store.restDays = [Day.today]
            let restBannerHost = UIHostingController(
                rootView: HomeView(testProbe: .banner)
                    .frame(width: width)
                    .environmentObject(store)
            )
            let hRestBanner = restBannerHost.sizeThatFits(in: target).height

            let restCardHost = UIHostingController(
                rootView: HomeView(testProbe: .card)
                    .frame(width: width)
                    .environmentObject(store)
            )
            let hRestCard = restCardHost.sizeThatFits(in: target).height

            XCTAssertEqual(hNormalBanner, HomeView.heroBannerHeight, accuracy: 0.5)
            XCTAssertEqual(hRestBanner, HomeView.heroBannerHeight, accuracy: 0.5)
            XCTAssertEqual(hNormalBanner, hRestBanner, accuracy: 0.01)
            XCTAssertEqual(hNormalCard, hRestCard, accuracy: 0.01)
        }
    }

    // 首页「开始训练」大卡：只有还没开练的普通日才进二级页，其余状态保持一键直达
    func testHomeHeroOpensStartPageOnlyWhenNotStarted() {
        XCTAssertTrue(HomeView.homeHeroOpensStartPage(hasDraft: false, trained: false, isRestOnly: false))
        XCTAssertFalse(HomeView.homeHeroOpensStartPage(hasDraft: true, trained: false, isRestOnly: false))
        XCTAssertFalse(HomeView.homeHeroOpensStartPage(hasDraft: false, trained: true, isRestOnly: false))
        XCTAssertFalse(HomeView.homeHeroOpensStartPage(hasDraft: false, trained: false, isRestOnly: true))
        XCTAssertFalse(HomeView.homeHeroOpensStartPage(hasDraft: false, trained: true, isRestOnly: false, done: true))
    }

    @MainActor
    func testHomeHeroKeepsBannerHeightAndStartPageRenders() {
        let store = Store()
        let origWorkouts = store.workouts
        let origRest = store.restDays
        let origDone = store.doneDays
        let origCycle = store.cycle
        defer {
            store.workouts = origWorkouts
            store.restDays = origRest
            store.doneDays = origDone
            store.cycle = origCycle
        }

        store.workouts = []
        store.doneDays = []
        store.restDays = []
        var cy = Cycle(on: true, steps: [["胸"], ["背"], [], ["腿"]], start: Day.today)
        cy.plans = [[], [], [], [PrepEx(name: "深蹲", sets: 4, reps: "6-8")]]
        store.cycle = cy

        for width: CGFloat in [400, 768] {
            let target = CGSize(width: width, height: UIView.layoutFittingExpandedSize.height)
            let heroHost = UIHostingController(
                rootView: HomeView(testProbe: .homeHero)
                    .frame(width: width)
                    .environmentObject(store)
            )
            // 大卡尺寸不变：和原来的品牌 X 大卡一样高
            XCTAssertEqual(heroHost.sizeThatFits(in: target).height, HomeView.heroBannerHeight, accuracy: 0.5)

            let pageHost = UIHostingController(
                rootView: HomeView(testProbe: .startPage)
                    .frame(width: width, height: 800)
                    .environmentObject(store)
            )
            pageHost.view.frame = CGRect(x: 0, y: 0, width: width, height: 800)
            pageHost.view.layoutIfNeeded()
            XCTAssertEqual(pageHost.sizeThatFits(in: CGSize(width: width, height: 800)).height, 800, accuracy: 0.5)
        }
    }
}
