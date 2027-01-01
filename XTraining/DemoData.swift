import SwiftUI
import PencilKit

/// App Store 截图与演示模式（启动参数 `-demoData YES` 开启）
enum DemoMode {
    static let fixedToday = "2026-12-08"

    static var active: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoData") else { return false }
        if i + 1 < args.count {
            let v = args[i + 1].uppercased()
            return v == "YES" || v == "TRUE" || v == "1"
        }
        return true
    }

    /// 可选：指定直接打开的页面（home / log / progress / races / globe / resistance / me / privacy）
    static var screen: String? {
        guard active else { return nil }
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoScreen"), i + 1 < args.count else { return nil }
        return args[i + 1].lowercased()
    }

    /// 可选：强制主题（light / dark）
    static var colorSchemeOverride: ColorScheme? {
        guard active else { return nil }
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoTheme"), i + 1 < args.count else { return nil }
        switch args[i + 1].lowercased() {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    /// 可选：强制动态字号（例如 `ax5` 对应系统最大辅助功能字号），供截图验证用
    static var dynamicTypeSizeOverride: DynamicTypeSize? {
        guard active else { return nil }
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoDynamicType"), i + 1 < args.count else { return nil }
        switch args[i + 1].lowercased() {
        case "ax5", "xxxl", "max": return .accessibility5
        case "ax3": return .accessibility3
        default: return nil
        }
    }
}

enum DemoData {
    static let followedRaceIDs = ["hj-bj-pro", "austria", "india"]

    /// 生成 8 周训练（胸/背/腿/肩/手臂，固定日期 2026-12-08，含当日胸推 PR）、体重 78 → 75 kg、3 场追赛
    static func buildWorkouts(today: String = DemoMode.fixedToday) -> [Workout] {
        var list: [Workout] = []
        let gym = GymRef(id: "demo-sh-1", name: "Iron Lab", city: "上海", lat: 31.2304, lon: 121.4737)
        let baseTs = Day.date(today).timeIntervalSince1970 * 1000

        // 8 周（w = 0 最早，w = 7 最近，最后一天落在 2026-12-08）
        for w in 0..<8 {
            let weeksBack = 7 - w
            let bump = Double(w) * 2.5

            // 1) 胸（落在周一 / 今天 2026-12-08）
            let chestDay = Day.add(today, -weeksBack * 7)
            var chest = Workout()
            chest.id = "demo-chest-\(w)"
            chest.date = chestDay
            chest.parts = ["胸"]
            chest.mood = w >= 6 ? 4 : 3
            chest.gym = gym
            chest.createdAt = baseTs - Double(weeksBack * 7) * 86400_000 + 3600_000
            let benchTop = 75.0 + bump
            let incTop = 26.0 + Double(w / 2) * 2.0
            let flyTop = 45.0 + Double(w) * 2.5
            chest.exercises = [
                Exercise(name: "卧推", sets: [
                    SetRow(w: fmt(benchTop - 10), r: "10"),
                    SetRow(w: fmt(benchTop - 5), r: "8"),
                    SetRow(w: fmt(benchTop), r: w == 7 ? "8" : "7"),
                    SetRow(w: fmt(benchTop), r: w == 7 ? "7" : "6"),
                ]),
                Exercise(name: "上斜卧推", sets: [
                    SetRow(w: fmt(incTop), r: "10"),
                    SetRow(w: fmt(incTop), r: "10"),
                    SetRow(w: fmt(incTop + 2), r: w == 7 ? "9" : "8"),
                ]),
                Exercise(name: "蝴蝶机夹胸", sets: [
                    SetRow(w: fmt(flyTop), r: "12"),
                    SetRow(w: fmt(flyTop), r: "12"),
                    SetRow(w: fmt(flyTop), r: w == 7 ? "12" : "10"),
                ]),
            ]
            list.append(chest)

            // 2) 背（每次胸前 5 天，确保都在 today 之前）
            let backOffset = weeksBack * 7 + 5
            if backOffset <= 56 {
                let backDay = Day.add(today, -backOffset)
                var back = Workout()
                back.id = "demo-back-\(w)"
                back.date = backDay
                back.parts = ["背"]
                back.mood = 3
                back.gym = gym
                back.createdAt = baseTs - Double(backOffset) * 86400_000 + 3600_000
                let latW = 55.0 + bump
                let rowW = 65.0 + bump
                back.exercises = [
                    Exercise(name: "高位下拉", sets: [
                        SetRow(w: fmt(latW - 5), r: "10"),
                        SetRow(w: fmt(latW), r: "10"),
                        SetRow(w: fmt(latW), r: "9"),
                    ]),
                    Exercise(name: "杠铃划船", sets: [
                        SetRow(w: fmt(rowW), r: "8"),
                        SetRow(w: fmt(rowW), r: "8"),
                        SetRow(w: fmt(rowW), r: "8"),
                    ]),
                    Exercise(name: "坐姿划船", sets: [
                        SetRow(w: fmt(50 + Double(w) * 2.5), r: "12"),
                        SetRow(w: fmt(50 + Double(w) * 2.5), r: "11"),
                    ]),
                ]
                list.append(back)
            }

            // 3) 腿（每次胸前 3 天）
            let legOffset = weeksBack * 7 + 3
            if legOffset <= 56 {
                let legDay = Day.add(today, -legOffset)
                var leg = Workout()
                leg.id = "demo-leg-\(w)"
                leg.date = legDay
                leg.parts = ["腿"]
                leg.mood = 4
                leg.gym = gym
                leg.createdAt = baseTs - Double(legOffset) * 86400_000 + 20 * 3600_000
                let sqW = 95.0 + Double(w) * 5.0
                let rdlW = 80.0 + bump
                leg.exercises = [
                    Exercise(name: "深蹲", sets: [
                        SetRow(w: fmt(sqW - 10), r: "8"),
                        SetRow(w: fmt(sqW), r: "6"),
                        SetRow(w: fmt(sqW), r: "6"),
                        SetRow(w: fmt(sqW), r: "6"),
                    ]),
                    Exercise(name: "罗马尼亚硬拉", sets: [
                        SetRow(w: fmt(rdlW), r: "8"),
                        SetRow(w: fmt(rdlW), r: "8"),
                        SetRow(w: fmt(rdlW), r: "8"),
                    ]),
                    Exercise(name: "腿屈伸", sets: [
                        SetRow(w: fmt(50 + Double(w) * 2.5), r: "12"),
                        SetRow(w: fmt(50 + Double(w) * 2.5), r: "12"),
                    ]),
                ]
                list.append(leg)
            }

            // 4) 肩 + 手臂（每次胸前 1 天）
            let armOffset = weeksBack * 7 + 1
            if armOffset <= 56 {
                let armDay = Day.add(today, -armOffset)
                var sa = Workout()
                sa.id = "demo-shoulder-arm-\(w)"
                sa.date = armDay
                sa.parts = ["肩", "手臂"]
                sa.mood = 3
                sa.gym = gym
                sa.createdAt = baseTs - Double(armOffset) * 86400_000 + 3600_000
                let ohpW = 42.5 + Double(w) * 1.25
                sa.exercises = [
                    Exercise(name: "推举", sets: [
                        SetRow(w: fmt(ohpW), r: "8"),
                        SetRow(w: fmt(ohpW), r: "8"),
                        SetRow(w: fmt(ohpW), r: "8"),
                    ]),
                    Exercise(name: "侧平举", sets: [
                        SetRow(w: "12", r: "15"),
                        SetRow(w: "12", r: "14"),
                        SetRow(w: "12", r: "14"),
                    ]),
                    Exercise(name: "二头弯举", sets: [
                        SetRow(w: fmt(14 + Double(w / 3) * 2), r: "10"),
                        SetRow(w: fmt(14 + Double(w / 3) * 2), r: "10"),
                    ]),
                    Exercise(name: "三头下压", sets: [
                        SetRow(w: fmt(27.5 + Double(w / 2) * 2.5), r: "12"),
                        SetRow(w: fmt(27.5 + Double(w / 2) * 2.5), r: "12"),
                    ]),
                ]
                list.append(sa)
            }
        }
        return list.sorted { $0.date < $1.date }
    }

    /// 8 周体重记录：78.0 kg 平稳下降至 75.0 kg
    static func buildWeights(today: String = DemoMode.fixedToday) -> [WeightRow] {
        var rows: [WeightRow] = []
        let totalPoints = 16
        for i in 0...totalPoints {
            let daysAgo = (totalPoints - i) * 3
            let progress = Double(i) / Double(totalPoints)
            let wave = (i % 2 == 0 ? 0.1 : -0.1) * (i == 0 || i == totalPoints ? 0 : 1)
            let kg = ((78.0 - 3.0 * progress + wave) * 10).rounded() / 10
            rows.append(WeightRow(date: Day.add(today, -daysAgo), kg: kg))
        }
        return rows
    }

    static var demoNickname: String { AppLang.isChinese ? "X" : "Alex" }

    /// 演示用打卡地球数据（纯虚拟像素小人，无真人照片、无第三方链接）
    static func buildGymWorld() -> GymWorld {
        let now = Day.date(DemoMode.fixedToday).timeIntervalSince1970
        let meNick = demoNickname
        let gyms: [GymInfo] = [
            GymInfo(
                id: "demo-sh-1", name: "Iron Lab", city: "上海", lat: 31.2304, lon: 121.4737,
                by: meNick, uid: "demo-u1", total: 148, checkins: 42, week: 24, month: 68,
                top: ["胸", "背", "腿"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u1", nick: meNick, parts: ["胸"], t: now - 1200, a: "boy", p: nil),
                    GymPerson(uid: "demo-u2", nick: "Kai", parts: ["背"], t: now - 3600, a: "cap", p: nil),
                    GymPerson(uid: "demo-u3", nick: "Mia", parts: ["腿"], t: now - 7200, a: "girl", p: nil),
                ]
            ),
            GymInfo(
                id: "demo-bj-1", name: "Power House", city: "北京", lat: 39.9042, lon: 116.4074,
                by: "Leo", uid: "demo-u4", total: 120, checkins: 36, week: 19, month: 54,
                top: ["腿", "背"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u4", nick: "Leo", parts: ["腿"], t: now - 2400, a: "bald", p: nil),
                    GymPerson(uid: "demo-u5", nick: "Rin", parts: ["肩"], t: now - 5400, a: "panda", p: nil),
                ]
            ),
            GymInfo(
                id: "demo-sz-1", name: "Apex Barbell", city: "深圳", lat: 22.5431, lon: 114.0579,
                by: "Sam", uid: "demo-u6", total: 96, checkins: 28, week: 15, month: 41,
                top: ["背", "胸"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u6", nick: "Sam", parts: ["背"], t: now - 4000, a: "robot", p: nil),
                ]
            ),
            GymInfo(
                id: "demo-cd-1", name: "Metro Strength", city: "成都", lat: 30.5728, lon: 104.0668,
                by: "Noa", uid: "demo-u7", total: 84, checkins: 21, week: 12, month: 33,
                top: ["胸", "手臂"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u7", nick: "Noa", parts: ["手臂"], t: now - 6000, a: "cap", p: nil),
                ]
            ),
            GymInfo(
                id: "demo-tyo-1", name: "Gold Iron Tokyo", city: "东京", lat: 35.6762, lon: 139.6503,
                by: "Ken", uid: "demo-u8", total: 112, checkins: 31, week: 18, month: 49,
                top: ["胸", "肩"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u8", nick: "Ken", parts: ["胸"], t: now - 2800, a: "boy", p: nil),
                ]
            ),
            GymInfo(
                id: "demo-nyc-1", name: "Hudson Barbell", city: "纽约", lat: 40.7128, lon: -74.0060,
                by: "Max", uid: "demo-u9", total: 132, checkins: 35, week: 21, month: 58,
                top: ["腿", "胸"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u9", nick: "Max", parts: ["腿"], t: now - 3100, a: "bald", p: nil),
                ]
            ),
            GymInfo(
                id: "demo-ldn-1", name: "Thames Strength", city: "伦敦", lat: 51.5074, lon: -0.1278,
                by: "Eva", uid: "demo-u10", total: 79, checkins: 19, week: 11, month: 29,
                top: ["背", "腿"], cover: nil, photos: [], pending: [],
                recent: [
                    GymPerson(uid: "demo-u10", nick: "Eva", parts: ["背"], t: now - 4900, a: "girl", p: nil),
                ]
            ),
        ]
        return GymWorld(
            t: now,
            weekPeople: 120,
            weekGyms: gyms.count,
            monthPeople: 332,
            monthGyms: gyms.count,
            allPeople: 771,
            gyms: gyms
        )
    }

    /// 演示用阻力曲线结果（挂片上斜推胸：拉长位与中段强，与胸大肌发力曲线高匹配）
    static func sampleResistanceResult() -> ResistanceAnalysisResult {
        let nodes: [Double] = [
            92, 95, 98, 100, 99,
            96, 92, 88, 84, 79,
            75, 71, 67, 64, 61,
            58, 56, 54, 53, 52, 51
        ]
        var res = ResistancePhysicsEngine.buildResult(
            modality: .plateLoadedLever,
            nodes: nodes,
            muscle: .chestPress,
            matchedMachineId: nil,
            camWarning: nil,
            stability: 0.96,
            reps: 3,
            startResistancePct: 92,
            endResistancePct: 51
        )
        res.startAngleDeg = -14
        res.endAngleDeg = 58
        res.rotationDeg = 72
        res.algorithmLabel = String(localized: "Moment-arm analysis")
        res.explanation = [
            String(localized: "Near horizontal at the start (-14°), giving peak moment arm and strong lengthened-position tension."),
            String(localized: "At lockout (58°), the moment arm drops to ~51%, matching the pecs' natural strength drop near peak contraction."),
            String(localized: "High lengthened-position match — ideal as a primary chest compound movement.")
        ]
        return res
    }

    /// 将演示数据灌入 Store 与 GymStore（仅在 -demoData YES 时调用）
    @MainActor
    static func seed(store: Store) {
        let today = DemoMode.fixedToday
        // 让演示模式自动遵循当前语言/地区的默认单位（en_US → lb，zh_CN → kg）
        UserDefaults.standard.removeObject(forKey: WU.key)
        UserDefaults.standard.set(false, forKey: WU.perExerciseKey)
        UserDefaults.standard.removeObject(forKey: WU.exerciseUnitsKey)
        UserDefaults.standard.set(true, forKey: WU.storageV2Key)
        if DemoMode.screen == "ex-unit-me" || DemoMode.screen == "ex-unit-log" {
            WU.perExerciseEnabled = true
            WU.setUnit("lb", for: "上斜卧推")
            WU.setUnit("lb", for: "蝴蝶机夹胸")
        }
        var workouts = buildWorkouts(today: today)
        if DemoMode.screen == "home-untrained" || DemoMode.screen == "log-empty" || DemoMode.screen == "tpl-home" || DemoMode.screen == "tpl-plan" || DemoMode.screen == "home-start" || DemoMode.screen == "home-pr3-before" || DemoMode.screen == "home-pr3-before-scroll" || DemoMode.screen == "home-pr3-during" || DemoMode.screen == "home-pr3-habits" || DemoMode.screen == "home-pr3-rest" {
            workouts.removeAll { $0.date == today }
        }
        if let s = DemoMode.screen, ["exlib-own", "exlib-mine", "exlib-replace", "focus-mine"].contains(s) {
            // 几个动作装成自己手写的名字
            for i in workouts.indices {
                for j in workouts[i].exercises.indices {
                    if let own = ownNames[workouts[i].exercises[j].name] { workouts[i].exercises[j].name = own }
                }
            }
        }
        store.workouts = workouts
        store.weights = buildWeights(today: today)
        store.restDays = DemoMode.screen == "home-pr3-rest" || DemoMode.screen == "home-rest-trained" ? [today] : []
        store.doneDays = (DemoMode.screen == "home-pr3-after" || DemoMode.screen == "home-pr3-after-scroll") ? [today] : []
        EntryDraft.clear()
        if DemoMode.screen == "home-pr3-during" {
            var draft = Workout()
            draft.id = "demo-pr3-during-draft"
            draft.date = today
            draft.parts = ["胸"]
            draft.createdAt = Date().addingTimeInterval(-40 * 60).timeIntervalSince1970 * 1000
            draft.exercises = [
                Exercise(name: "卧推", sets: [
                    SetRow(w: "97.5", r: "8", done: true),
                    SetRow(w: "97.5", r: "7", done: true),
                    SetRow(w: "95", r: "8", done: true),
                    SetRow(w: "90", r: "9", done: true),
                ]),
                Exercise(name: "上斜哑铃卧推", sets: [
                    SetRow(w: "35", r: "10", done: true),
                    SetRow(w: "35", r: "9", done: true),
                    SetRow(w: "32.5", r: "10", done: true),
                ]),
                Exercise(name: "蝴蝶机夹胸", sets: [
                    SetRow(w: "65", r: "12", done: true),
                    SetRow(w: "62.5", r: "12", done: false),
                    SetRow(w: "60", r: "12", done: false),
                ]),
            ]
            EntryDraft.save(draft)
            TrainingMusicPlayer.shared.seedDemoIfNeeded()
        }
        store.machineInfo = [:]
        if DemoMode.screen == "log-machine-saved" {
            let sample = MachineDemoSupport.makeSamplePhoto()
            if let file = MachinePhotoStore.shared.save(sample) {
                store.machineInfo["蝴蝶机夹胸"] = MachineInfo(
                    name: AppLang.isChinese ? "坐姿推胸机" : "Seated Chest Press",
                    brand: "ROSEN",
                    model: "VERTICAL CHEST",
                    photo: file,
                    confidence: 0.86,
                    date: Day.date(today)
                )
            }
        }
        store.follow = followedRaceIDs
        store.nickname = demoNickname
        store.avatar = nil
        if DemoMode.screen == "tpl-home" || DemoMode.screen == "tpl-plan" || DemoMode.screen == "home-start" || DemoMode.screen == "home-layout" || DemoMode.screen?.hasPrefix("home-pr3-") == true {
            UserDefaults.standard.removeObject(forKey: HomeLayout.orderKey)
            UserDefaults.standard.removeObject(forKey: HomeLayout.hiddenKey)
            UserDefaults.standard.removeObject(forKey: HomeLayout.friendsStyleKey)
            UserDefaults.standard.removeObject(forKey: HomeLayout.friendsCountKey)
        }
        if DemoMode.screen == "tpl-home" || DemoMode.screen == "tpl-plan" || DemoMode.screen == "home-start" || DemoMode.screen?.hasPrefix("home-pr3-") == true {
            var walk = PrepEx(name: "快走", sets: 1, reps: "")
            walk.rows = [SetRow(min: "20")]
            // 写了重量的模板：首页动作卡会显示比上次多多少
            var barbellRow = PrepEx(name: "杠铃划船", sets: 4, reps: "8-10")
            barbellRow.rows = (0..<4).map { _ in SetRow(w: "85", r: "8") }
            var cy = Cycle(
                on: true,
                steps: [["胸", "手臂"], ["背"], [], ["腿"], ["肩"], [], []],
                start: today
            )
            cy.weekly = true
            cy.plans = [
                [
                    PrepEx(name: "上斜卧推", sets: 4, reps: "8-12"),
                    PrepEx(name: "卧推", sets: 4, reps: "8-10"),
                    PrepEx(name: "蝴蝶机夹胸", sets: 3, reps: "12-15"),
                    PrepEx(name: "三头下压", sets: 4, reps: "12"),
                    walk,
                ],
                [
                    PrepEx(name: "引体向上", sets: 4, reps: "8-10"),
                    barbellRow,
                    PrepEx(name: "高位下拉", sets: 3, reps: "10-12"),
                    PrepEx(name: "坐姿划船", sets: 3, reps: "12"),
                ],
                [],
                [
                    PrepEx(name: "深蹲", sets: 4, reps: "6-8"),
                    PrepEx(name: "罗马尼亚硬拉", sets: 3, reps: "8-10"),
                    PrepEx(name: "腿举", sets: 4, reps: "10"),
                    PrepEx(name: "腿屈伸", sets: 3, reps: "12-15"),
                ],
                [
                    PrepEx(name: "推举", sets: 4, reps: "8-10"),
                    PrepEx(name: "侧平举", sets: 4, reps: "12-15"),
                    PrepEx(name: "反向飞鸟", sets: 3, reps: "15"),
                ],
                [],
                [],
            ]
            store.cycle = cy
        } else {
            store.cycle = Cycle(
                on: true,
                steps: [["胸"], ["背"], ["腿"], [], ["肩", "手臂"], []],
                start: today
            )
        }
        store.liftCharts = ["胸": ["卧推"], "背": ["高位下拉"], "腿": ["深蹲"], "肩": ["推举"], "手臂": ["二头弯举"]]
        UserDefaults.standard.set(false, forKey: "xt.avatarPending")
        LifterChar.mine = .boy
        AvatarCache.shared.clearMine()

        let gs = GymStore.shared
        gs.world = buildGymWorld()
        gs.failed = false
        gs.loading = false
        gs.lastGym = GymRef(id: "demo-sh-1", name: "Iron Lab", city: "上海", lat: 31.2304, lon: 121.4737)

        UserDefaults.standard.removeObject(forKey: Health.stepGoalKey)
        UserDefaults.standard.removeObject(forKey: Health.sleepGoalMinKey)
        UserDefaults.standard.removeObject(forKey: Health.sleepBedKey)
        UserDefaults.standard.removeObject(forKey: Health.sleepWakeKey)
        Health.shared.stepGoal = 10000
        Health.shared.sleepGoalMin = 480
        Health.shared.sleepBedMin = 23 * 60 + 30
        Health.shared.sleepWakeMin = 7 * 60 + 30
        if DemoMode.screen == "me" || DemoMode.screen == "me-calendar" {
            Health.shared.connected = false
            Health.shared.days = [:]
        } else {
            Health.shared.connected = true
        }

        if FeatureFlags.diet {
            seedDiet(store: store, today: today)
            UserDefaults.standard.set(true, forKey: "xt.homeTilesAutoDietDone")
        } else {
            store.foods = []
            store.mealLog = []
            store.dietGoal = DietGoal()
        }

        if FeatureFlags.healthLab {
            seedSupplements(store: store, today: today)
            seedLabReports(store: store, today: today)
            if DemoMode.screen == "home-datawall-color" {
                store.homeTiles = ["weight", "volume", "pr", "streak", "supplements"]
            } else if DemoMode.screen == "home-chips" {
                // 2026.12.21 home-chips-v3 效果图：体重 / 本周组数 / 个人纪录 / 补剂 / 饮食 / 睡眠
                store.homeTiles = FeatureFlags.diet
                    ? ["weight", "volume", "pr", "supplements", "diet", "sleep"]
                    : ["weight", "volume", "pr", "supplements", "sleep", "steps"]
            } else if DemoMode.screen == "home-sleep-steps" {
                store.homeTiles = ["weight", "volume", "sleep", "steps", "pr", "supplements"]
            } else if DemoMode.screen == "sleep-steps-flow" {
                store.homeTiles = DataWallConfig.defaults
            } else if DemoMode.screen == "diet-home" || DemoMode.screen == "diet-flow" || DemoMode.screen == "diet-scan" {
                store.homeTiles = FeatureFlags.diet
                    ? ["weight", "volume", "pr", "diet", "supplements"]
                    : ["weight", "volume", "pr", "supplements"]
            } else {
                store.homeTiles = ["weight", "volume", "pr", "supplements"]
            }
            UserDefaults.standard.set(true, forKey: "xt.homeTilesAutoSuppDone")
        } else {
            store.supplements = []
            store.intakeLogs = []
            store.labReports = []
            store.improvementPlan = nil
            if DemoMode.screen == "home-sleep-steps" {
                store.homeTiles = ["weight", "volume", "sleep", "steps", "pr", "streak"]
            } else {
                store.homeTiles = DataWallConfig.defaults
            }
        }
    }

    @MainActor
    static func seedDiet(store: Store, today: String = DemoMode.fixedToday) {
        let baseDate = Day.date(today)
        let chicken = FoodItem(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333301")!,
            name: AppLang.isChinese ? "鸡胸肉饭" : "Chicken Breast Bowl",
            per: Nutrition(kcal: 205, protein: 14.7, fat: 3.3, carb: 25.8),
            unitName: AppLang.isChinese ? "份" : "serving",
            unitGrams: 380,
            source: AppLang.isChinese ? "食堂热量表" : "Canteen Menu"
        )
        let cracker = FoodItem(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333302")!,
            name: AppLang.isChinese ? "全麦苏打饼干" : "Whole Wheat Crackers",
            per: Nutrition(kcal: 402, protein: 8.0, fat: 16.5, carb: 52.0),
            source: AppLang.isChinese ? "拍照" : "Scan",
            edited: ["name", "fat"]
        )
        let oatMilk = FoodItem(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333303")!,
            name: AppLang.isChinese ? "燕麦牛奶" : "Oat Milk",
            per: Nutrition(kcal: 112, protein: 4.4, fat: 3.8, carb: 14.8),
            unitName: "ml",
            unitGrams: 250,
            source: AppLang.isChinese ? "拍照" : "Scan"
        )
        let egg = FoodItem(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333304")!,
            name: AppLang.isChinese ? "鸡蛋" : "Boiled Egg",
            per: Nutrition(kcal: 150, protein: 13.0, fat: 10.5, carb: 1.2),
            unitName: AppLang.isChinese ? "个" : "egg",
            unitGrams: 60,
            source: AppLang.isChinese ? "我的食物库" : "Food Library"
        )
        store.foods = [chicken, cracker, oatMilk, egg]
        store.dietGoal = DietGoal(kcal: 2200, protein: 140, carb: 250, fat: 70)

        var entries: [MealEntry] = [
            // 今日早餐 460 kcal
            MealEntry(
                id: UUID(uuidString: "44444444-4444-4444-4444-444444444401")!,
                day: today,
                meal: .breakfast,
                name: AppLang.isChinese ? "燕麦牛奶" : "Oat Milk",
                grams: 250,
                total: Nutrition(kcal: 280, protein: 11.0, fat: 9.5, carb: 37.0),
                foodId: oatMilk.id,
                source: AppLang.isChinese ? "拍照" : "Scan",
                createdAt: baseDate.addingTimeInterval(8 * 3600)
            ),
            MealEntry(
                id: UUID(uuidString: "44444444-4444-4444-4444-444444444402")!,
                day: today,
                meal: .breakfast,
                name: AppLang.isChinese ? "鸡蛋 ×2" : "Eggs ×2",
                grams: 120,
                total: Nutrition(kcal: 180, protein: 15.6, fat: 12.6, carb: 1.4),
                foodId: egg.id,
                source: AppLang.isChinese ? "我的食物库" : "Food Library",
                createdAt: baseDate.addingTimeInterval(8 * 3600 + 300)
            ),
            // 今日午餐 960 kcal → 今日合计 1420 kcal，蛋白 86g，碳水 160g，脂肪 42g
            MealEntry(
                id: UUID(uuidString: "44444444-4444-4444-4444-444444444403")!,
                day: today,
                meal: .lunch,
                name: AppLang.isChinese ? "鸡胸肉饭" : "Chicken Breast Bowl",
                grams: 380,
                total: Nutrition(kcal: 779, protein: 55.8, fat: 12.5, carb: 98.2),
                foodId: chicken.id,
                source: AppLang.isChinese ? "食堂热量表 · 1 份" : "Canteen Menu · 1 serving",
                createdAt: baseDate.addingTimeInterval(12 * 3600)
            ),
            MealEntry(
                id: UUID(uuidString: "44444444-4444-4444-4444-444444444404")!,
                day: today,
                meal: .lunch,
                name: AppLang.isChinese ? "全麦苏打饼干" : "Whole Wheat Crackers",
                grams: 45,
                total: Nutrition(kcal: 181, protein: 3.6, fat: 7.4, carb: 23.4),
                foodId: cracker.id,
                source: AppLang.isChinese ? "拍照" : "Scan",
                createdAt: baseDate.addingTimeInterval(12 * 3600 + 600)
            ),
        ]

        // 过去 6 天历史记录，用于「记录」柱状图
        let pastKcals: [Double] = [2080, 2260, 1960, 2180, 2320, 2110]
        for back in 1...6 {
            let d = Day.add(today, -back)
            let kc = pastKcals[back - 1]
            entries.append(
                MealEntry(
                    day: d,
                    meal: .lunch,
                    name: AppLang.isChinese ? "当日主餐汇总" : "Daily Meals",
                    grams: 500,
                    total: Nutrition(kcal: kc, protein: 138, fat: 64, carb: 240),
                    source: AppLang.isChinese ? "我的食物库" : "Food Library",
                    createdAt: Day.date(d).addingTimeInterval(13 * 3600)
                )
            )
        }
        store.mealLog = entries
    }

    @MainActor
    static func seedSupplements(store: Store, today: String = DemoMode.fixedToday) {
        if DemoMode.screen == "diet-v4-supplement" {
            let whey = Supplement(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
                name: AppLang.isChinese ? "乳清蛋白粉" : "Whey Protein",
                nutrients: [],
                perServing: "勺",
                dose: 1,
                slot: .postWorkout,
                doseSource: .custom,
                remaining: 30,
                active: true,
                nutrition: Nutrition(kcal: 120, protein: 24, fat: 1.5, carb: 3)
            )
            let creatine = Supplement(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111112")!,
                name: AppLang.isChinese ? "肌酸" : "Creatine",
                nutrients: [Nutrient(key: "creatine", amount: 1, unit: "g")],
                perServing: "g",
                dose: 5,
                slot: .postWorkout,
                doseSource: .custom,
                remaining: 180,
                active: true
            )
            let vitD = Supplement(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111113")!,
                name: AppLang.isChinese ? "维生素 D3" : "Vitamin D3",
                nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
                perServing: "粒",
                dose: 2,
                slot: .breakfast,
                doseSource: .custom,
                remaining: 96,
                active: true
            )
            let fishOil = Supplement(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111114")!,
                name: AppLang.isChinese ? "鱼油" : "Fish Oil",
                nutrients: [Nutrient(key: "fishOil", amount: 1000, unit: "mg")],
                perServing: "粒",
                dose: 2,
                slot: .breakfast,
                doseSource: .custom,
                remaining: 80,
                active: true,
                nutrition: Nutrition(kcal: 18, protein: 0, fat: 2, carb: 0)
            )
            let magnesium = Supplement(
                id: UUID(uuidString: "11111111-1111-1111-1111-111111111115")!,
                name: AppLang.isChinese ? "甘氨酸镁" : "Magnesium Glycinate",
                nutrients: [Nutrient(key: "magnesium", amount: 200, unit: "mg")],
                perServing: "粒",
                dose: 1,
                slot: .bedtime,
                doseSource: .custom,
                remaining: 54,
                active: true
            )
            store.supplements = [whey, creatine, vitD, fishOil, magnesium]
            store.intakeLogs = [
                IntakeLog(date: today, supplementId: whey.id, status: .taken),
                IntakeLog(date: today, supplementId: creatine.id, status: .taken),
                IntakeLog(date: today, supplementId: vitD.id, status: .taken),
            ]
            return
        }

        let iron = Supplement(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111101")!,
            name: AppLang.isChinese ? "铁" : "Iron",
            nutrients: [Nutrient(key: "iron", amount: 18, unit: "mg")],
            perServing: "粒",
            dose: 1,
            slot: .wake,
            doseSource: .custom,
            remaining: 6,
            active: true
        )
        let vitD = Supplement(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111102")!,
            name: AppLang.isChinese ? "维生素 D3" : "Vitamin D3",
            nutrients: [Nutrient(key: "vitD", amount: 1000, unit: "IU")],
            perServing: "粒",
            dose: 2,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 96,
            active: true
        )
        let fishOil = Supplement(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111103")!,
            name: AppLang.isChinese ? "鱼油" : "Fish Oil",
            nutrients: [Nutrient(key: "fishOil", amount: 1000, unit: "mg")],
            perServing: "粒",
            dose: 2,
            slot: .breakfast,
            doseSource: .custom,
            remaining: 80,
            active: true
        )
        let creatine = Supplement(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111104")!,
            name: AppLang.isChinese ? "肌酸" : "Creatine",
            nutrients: [Nutrient(key: "creatine", amount: 1, unit: "g")],
            perServing: "g",
            dose: 5,
            slot: .postWorkout,
            doseSource: .custom,
            remaining: 200,
            active: true
        )
        let magnesium = Supplement(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111105")!,
            name: AppLang.isChinese ? "甘氨酸镁" : "Magnesium Glycinate",
            nutrients: [Nutrient(key: "magnesium", amount: 200, unit: "mg")],
            perServing: "粒",
            dose: 1,
            slot: .bedtime,
            doseSource: .custom,
            remaining: 54,
            active: true
        )
        let calcium = Supplement(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111106")!,
            name: AppLang.isChinese ? "钙" : "Calcium",
            nutrients: [Nutrient(key: "calcium", amount: 300, unit: "mg")],
            perServing: "片",
            dose: 2,
            slot: .bedtime,
            doseSource: .custom,
            remaining: 72,
            active: true
        )
        let list = [iron, vitD, fishOil, creatine, magnesium, calcium]
        store.supplements = list

        var logs: [IntakeLog] = [
            IntakeLog(date: today, supplementId: iron.id, status: .taken),
            IntakeLog(date: today, supplementId: vitD.id, status: .taken),
            IntakeLog(date: today, supplementId: fishOil.id, status: .taken),
        ]
        // 过去 6 天打卡历史（使本周按时率约为 86%）
        for back in 1...6 {
            let d = Day.add(today, -back)
            for (idx, s) in list.enumerated() {
                let st: IntakeLog.Status = (back == 3 && idx >= 4) ? .missed : .taken
                logs.append(IntakeLog(date: d, supplementId: s.id, status: st))
            }
        }
        store.intakeLogs = logs
    }

    @MainActor
    static func seedLabReports(store: Store, today: String = DemoMode.fixedToday) {
        let sex = "male"
        struct Spec {
            let id: String
            let v1: Double
            let v2: Double
            let v3: Double
            let lo: Double
            let hi: Double
        }
        let specs: [Spec] = [
            // 肝脏 (6)
            .init(id: "alt", v1: 38, v2: 41, v3: 68, lo: 9, hi: 50),
            .init(id: "ast", v1: 24, v2: 26, v3: 34, lo: 15, hi: 40),
            .init(id: "ggt", v1: 22, v2: 21, v3: 23, lo: 10, hi: 60),
            .init(id: "alp", v1: 72, v2: 70, v3: 68, lo: 45, hi: 125),
            .init(id: "tbil", v1: 12.4, v2: 11.8, v3: 12.1, lo: 3.4, hi: 20.5),
            .init(id: "albumin", v1: 46.2, v2: 46.8, v3: 47.2, lo: 40, hi: 55),
            // 肾脏 (2)
            .init(id: "creatinine", v1: 87, v2: 85, v3: 84, lo: 57, hi: 97),
            .init(id: "urea", v1: 5.6, v2: 5.8, v3: 5.5, lo: 3.1, hi: 8.0),
            // 代谢 (5)
            .init(id: "uric_acid", v1: 410, v2: 436, v3: 458, lo: 150, hi: 420),
            .init(id: "tc", v1: 4.6, v2: 4.7, v3: 4.8, lo: 2.8, hi: 5.19),
            .init(id: "ldl", v1: 3.1, v2: 3.3, v3: 3.6, lo: 1.0, hi: 3.8),
            .init(id: "hdl", v1: 1.42, v2: 1.45, v3: 1.48, lo: 1.0, hi: 2.5),
            .init(id: "tg", v1: 1.08, v2: 1.02, v3: 0.96, lo: 0.4, hi: 1.69),
            // 血糖 (2)
            .init(id: "fasting_glucose", v1: 5.1, v2: 5.0, v3: 4.9, lo: 3.9, hi: 6.09),
            .init(id: "hba1c", v1: 5.2, v2: 5.1, v3: 5.1, lo: 4.0, hi: 5.6),
            // 血液 (7)
            .init(id: "wbc", v1: 6.3, v2: 6.0, v3: 5.8, lo: 3.5, hi: 9.5),
            .init(id: "hb", v1: 154, v2: 155, v3: 156, lo: 130, hi: 175),
            .init(id: "plt", v1: 228, v2: 224, v3: 230, lo: 125, hi: 350),
            .init(id: "lymphocyte_pct", v1: 33.2, v2: 34.1, v3: 35.0, lo: 20, hi: 50),
            .init(id: "mcv", v1: 89.4, v2: 89.0, v3: 88.5, lo: 82, hi: 100),
            .init(id: "rdw", v1: 12.7, v2: 12.5, v3: 12.3, lo: 11.5, hi: 14.5),
            .init(id: "hs_crp", v1: 0.9, v2: 0.7, v3: 0.5, lo: 0.0, hi: 3.0),
            // 营养 (3)
            .init(id: "vit_d", v1: 21.5, v2: 17.8, v3: 14.2, lo: 30, hi: 100),
            .init(id: "ferritin", v1: 118, v2: 112, v3: 108, lo: 30, hi: 400),
            .init(id: "b12", v1: 480, v2: 505, v3: 520, lo: 200, hi: 900),
        ]

        let kb = HealthKB.shared
        func buildItems(_ pick: (Spec) -> Double) -> [LabIndicatorResult] {
            specs.compactMap { sp in
                guard let meta = kb.byId[sp.id] else { return nil }
                let val = pick(sp)
                let flag: String? = val > sp.hi ? "↑" : (val < sp.lo ? "↓" : nil)
                return LabReportParser.evaluateItem(
                    rawName: meta.displayName,
                    rawValue: val,
                    rawUnit: meta.unit,
                    printedLowRaw: sp.lo,
                    printedHighRaw: sp.hi,
                    printedFlag: flag,
                    sex: sex,
                    kb: kb
                )
            }
        }

        let inst = AppLang.isChinese ? "协和体检中心" : "Metro Health Lab"
        let r1 = LabReport(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222201")!,
            date: "2026-05-16",
            drawHour: 8,
            institution: inst,
            sex: sex,
            age: 29,
            items: buildItems(\.v1)
        )
        let r2 = LabReport(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222202")!,
            date: "2026-08-23",
            drawHour: 8,
            institution: inst,
            sex: sex,
            age: 29,
            items: buildItems(\.v2)
        )
        // 最新报告抽血时间：today 前 1 天（2026-12-07 08:00），距 2026-12-05 20:00 练腿恰好 36 小时
        let latestDate = Day.add(today, -1)
        let r3 = LabReport(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222203")!,
            date: latestDate,
            drawHour: 8,
            institution: inst,
            sex: sex,
            age: 29,
            items: buildItems(\.v3)
        )
        store.labReports = [r3, r2, r1]
        store.preCheckupProfile = PreCheckupProfile(
            examDate: Day.add(today, 10),
            age: 29,
            sex: sex,
            vegetarian: false,
            lowSunlight: true,
            takingMetformin: false,
            takingPPI: false,
            takingOralContraceptive: false,
            takingBiotinOrBComplex: false,
            fatigueOrHairLoss: false,
            heavyMenstrualFlow: false,
            checkTestosterone: true
        )
        store.improvementPlan = HealthPlanner.buildImprovementPlan(from: r3, supplements: store.supplements)
    }

    /// 内部版大队长对话截图演示数据（真实调用 CoachKB 检索「卧推肩疼怎么办」）
    @MainActor
    static func seedCoachDemoChat() {
        let hits = CoachKB.shared.search("卧推肩疼怎么办", topK: 5)
        let answer = AppLang.isChinese
            ? "**先停掉让你疼的行程与握距，无痛训练永远排第一。**\n\n1. **检查大臂外展角与肩胛位置**：平板杠铃卧推大臂别架成 90°，收回到约 45°–60°，下放时让前臂垂直地面，减少肩峰下撞击与肩前侧剪切。\n2. **换更友好的器械或角度**：先试上斜 15°–30° 哑铃卧推（对握或半对握）或收敛轨迹推胸机，底部留 1–2 指安全余量，不必强求触胸。\n3. **容量先减半观察 1–2 周**：保留无痛角度做 2–3 组高质量组；如果空杆或抬手就有刺痛，先去骨科/运动医学科排查肩袖与二头长头腱。"
            : "**Stop forcing the painful range or grip width—pain-free training always comes first.**\n\n1. **Check humerus angle & scapular path**: Tuck elbows to ~45°–60° instead of flaring to 90°, keeping forearms stacked vertically at the bottom.\n2. **Switch to joint-friendly variations**: Try a 15°–30° low-incline neutral-grip dumbbell press or converging chest press, stopping 1–2 cm shy of painful end-range.\n3. **Halve pressing volume for 1–2 weeks**: Keep 2–3 crisp pain-free sets; if sharp pain persists even unloaded, see a sports-medicine clinician."
        CoachChat.shared.msgs = [
            CoachMsg(role: "user", content: AppLang.isChinese ? "卧推肩疼怎么办" : "How do I fix shoulder pain on bench press?"),
            CoachMsg(role: "assistant", content: answer, hits: hits),
        ]
    }

    /// 用于“训记式表格记录页”演示截图的训练草稿（含热身 W、已打勾绿底与涨跌 ↑、当前组强调色描边）
    static func tableLogWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-table-log"
        w.date = DemoMode.fixedToday
        w.parts = ["腿"]
        w.title = AppLang.isChinese ? "周四 · 腿" : "Thu · Legs"
        w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "深蹲", sets: [
                SetRow(w: "120", r: "8", done: true, tag: "W"),
                SetRow(w: "132.5", r: "6", done: true),
                SetRow(w: "132.5", r: "6", done: true),
                SetRow(w: "", r: ""),
            ]),
            Exercise(name: "罗马尼亚硬拉", sets: [
                SetRow(w: "", r: ""),
                SetRow(w: "", r: ""),
                SetRow(w: "", r: ""),
            ]),
        ]
        return w
    }

    /// 「拍这一组」结果页的示例：六次，最后两次变慢
    static let barSet = BarSet(id: "demo-bar", reps: zip([1.1, 1.1, 1.2, 1.2, 1.5, 1.9], [1.9, 1.8, 1.8, 1.9, 2.0, 2.2]).enumerated().map { i, t in
        BarSet.Rep(up: t.0, down: t.1, v: 0.55 / t.0, start: Double(i) * 4 + 2, end: Double(i) * 4 + 2 + t.0)
    })

    /// 演示用：动作库里的名字 → 自己随手写的名字
    static var ownNames: [String: String] {
        AppLang.isChinese
            ? ["高位下拉": "宽把下拉", "蝴蝶机夹胸": "夹胸器械", "腿屈伸": "伸腿机"]
            : ["高位下拉": "Wide Bar Pull Down", "蝴蝶机夹胸": "Pec Fly Machine", "腿屈伸": "Leg Ext Station"]
    }

    /// 正在练一个自己写的动作（没有动画）
    static func focusMineWorkout() -> Workout {
        var w = tableLogWorkout()
        w.parts = ["背"]
        w.exercises = [
            Exercise(name: ownNames["高位下拉"] ?? "", sets: [
                SetRow(w: "60", r: "12", done: true),
                SetRow(w: "60", r: ""),
                SetRow(w: "60", r: ""),
            ]),
            Exercise(name: "坐姿划船", sets: [SetRow(w: "", r: ""), SetRow(w: "", r: "")]),
        ]
        return w
    }

    /// 新记录页手写的样子：做完的两组和当前组都带笔迹
    static func focusInkWorkout() -> Workout {
        var w = tableLogWorkout()
        w.id = "demo-focus-ink"
        for (id, text) in [("demo-ink-1325", "132.5"), ("demo-ink-6", "6"), ("demo-ink-135", "135")] {
            InkStore.save(inkDrawing(text), id: id)
        }
        for i in 1...2 {
            w.exercises[0].sets[i].inkW = "demo-ink-1325"
            w.exercises[0].sets[i].inkR = "demo-ink-6"
        }
        w.exercises[0].sets[3].w = "135"
        w.exercises[0].sets[3].inkW = "demo-ink-135"
        return w
    }

    /// 用几条折线写出数字，当截图里的手写笔迹
    private static func inkDrawing(_ text: String) -> PKDrawing {
        let glyphs: [Character: [(CGFloat, CGFloat)]] = [
            "1": [(8, 14), (18, 3), (17, 30), (15, 58)],
            "2": [(3, 14), (12, 3), (26, 8), (24, 24), (12, 42), (2, 56), (16, 54), (32, 56)],
            "3": [(4, 8), (18, 2), (28, 12), (22, 24), (12, 28), (26, 34), (28, 48), (14, 58), (2, 52)],
            "5": [(28, 3), (8, 4), (6, 26), (20, 24), (30, 38), (22, 55), (3, 55)],
            "6": [(24, 2), (10, 18), (3, 40), (12, 57), (26, 50), (25, 36), (12, 34), (5, 44)],
            ".": [(4, 54), (6, 57), (4, 57)],
        ]
        var x: CGFloat = 0
        var strokes: [PKStroke] = []
        for ch in text {
            guard let g = glyphs[ch] else { continue }
            let pts = g.enumerated().map { i, p in
                PKStrokePoint(
                    location: CGPoint(x: x + p.0, y: p.1), timeOffset: Double(i) * 0.05,
                    size: CGSize(width: 5, height: 5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
                )
            }
            strokes.append(PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: pts, creationDate: Date(timeIntervalSince1970: 0))))
            x += ch == "." ? 14 : (ch == "1" ? 28 : 42)
        }
        return PKDrawing(strokes: strokes)
    }

    /// 用于“记录训练”演示截图的训练草稿（2 个动作含正负涨跌对比）
    static func activeLogWorkout(from storeWorkouts: [Workout]) -> Workout {
        var w = Workout()
        w.id = "demo-active-log"
        w.date = DemoMode.fixedToday
        w.parts = ["胸", "肩"]
        w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "蝴蝶机夹胸", sets: [
                SetRow(w: "65", r: "12"),
                SetRow(w: "62.5", r: "11"),
            ]),
            Exercise(name: "三头下压", sets: [
                SetRow(w: "35", r: "14"),
                SetRow(w: "", r: ""),
            ]),
        ]
        let _ = storeWorkouts
        return w
    }

    /// 用于 PR 1 验收截图的记录页场景（换动作 / 全练完 / 左滑+撤销 / 挂片动作 375 宽）
    static func pr1SwitchExerciseWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-pr1-switch"
        w.date = DemoMode.fixedToday
        w.parts = ["腿"]
        w.title = AppLang.isChinese ? "周四 · 腿" : "Thu · Legs"
        w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "深蹲", sets: [
                SetRow(w: "120", r: "8", done: true, tag: "W"),
                SetRow(w: "132.5", r: "6", done: true),
                SetRow(w: "132.5", r: "6", done: true),
                SetRow(w: "130", r: "6", done: true),
            ]),
            Exercise(name: "罗马尼亚硬拉", sets: [
                SetRow(w: "97.5", r: "8", done: false),
                SetRow(w: "", r: ""),
                SetRow(w: "", r: ""),
            ]),
        ]
        return w
    }

    static func pr1AllDoneWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-pr1-alldone"
        w.date = DemoMode.fixedToday
        w.parts = ["胸"]
        w.title = AppLang.isChinese ? "周一 · 胸" : "Mon · Chest"
        w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "97.5", r: "8", done: true),
                SetRow(w: "97.5", r: "7", done: true),
                SetRow(w: "95", r: "8", done: true),
            ]),
            Exercise(name: "上斜卧推", sets: [
                SetRow(w: "70", r: "10", done: true),
                SetRow(w: "70", r: "9", done: true),
            ]),
        ]
        return w
    }

    static func pr1SwipeUndoWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-pr1-swipe-undo"
        w.date = DemoMode.fixedToday
        w.parts = ["腿"]
        w.title = AppLang.isChinese ? "周四 · 腿" : "Thu · Legs"
        w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "深蹲", sets: [
                SetRow(w: "132.5", r: "8", done: true),
                SetRow(w: "132.5", r: "7", done: true),
                SetRow(w: "130", r: "6", done: false),
                SetRow(w: "130", r: "6", done: false),
            ]),
            Exercise(name: "罗马尼亚硬拉", sets: [
                SetRow(w: "97.5", r: "8", done: false),
            ]),
        ]
        return w
    }

    static func pr1PlateWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-pr1-plate"
        w.date = DemoMode.fixedToday
        w.parts = ["胸", "腿"]
        w.title = AppLang.isChinese ? "胸 · 挂片" : "Chest · Plates"
        w.createdAt = Day.date(DemoMode.fixedToday).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "坐姿推胸", sets: [
                SetRow(w: "70", r: "10", p: [2, 1], done: true),
                SetRow(w: "70", r: "8", p: [2, 1], done: false),
            ]),
            Exercise(name: "深蹲", sets: [
                SetRow(w: "132.5", r: "6", done: true),
                SetRow(w: "130", r: "6", done: false),
            ]),
        ]
        return w
    }

    static func pr2TimedWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-pr2-timed"
        w.date = DemoMode.fixedToday
        w.parts = ["腹"]
        w.title = AppLang.isChinese ? "核心 · 计时" : "Core · Timed"
        w.createdAt = Date().addingTimeInterval(-25 * 60).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "平板支撑", sets: [
                SetRow(w: "", r: "60", done: true),
                SetRow(w: "", r: "", done: false),
                SetRow(w: "", r: "", done: false),
            ]),
            Exercise(name: "侧平板", sets: [
                SetRow(w: "", r: "", done: false),
                SetRow(w: "", r: "", done: false),
            ]),
        ]
        return w
    }

    static func pr2SummaryWorkout() -> Workout {
        var w = Workout()
        w.id = "demo-pr2-summary"
        w.date = DemoMode.fixedToday
        w.parts = ["胸", "肩"]
        w.title = AppLang.isChinese ? "周一 · 胸" : "Mon · Chest"
        w.mood = 3
        w.createdAt = Date().addingTimeInterval(-55 * 60).timeIntervalSince1970 * 1000
        w.exercises = [
            Exercise(name: "卧推", sets: [
                SetRow(w: "97.5", r: "8", done: true),
                SetRow(w: "97.5", r: "7", done: true),
                SetRow(w: "95", r: "8", done: true),
                SetRow(w: "90", r: "9", done: true),
            ]),
            Exercise(name: "上斜哑铃卧推", sets: [
                SetRow(w: "35", r: "10", done: true),
                SetRow(w: "35", r: "9", done: true),
                SetRow(w: "32.5", r: "10", done: true),
            ]),
            Exercise(name: "蝴蝶机夹胸", sets: [
                SetRow(w: "65", r: "12", done: true),
                SetRow(w: "62.5", r: "12", done: true),
                SetRow(w: "60", r: "12", done: true),
            ]),
            Exercise(name: "平板支撑", sets: [
                SetRow(w: "", r: "65", done: true),
                SetRow(w: "", r: "60", done: true),
            ]),
        ]
        return w
    }

    private static func fmt(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
