import XCTest
@testable import XTraining

final class PR7ConsolidationTests: XCTestCase {

    private func makeStrengthWorkout(
        date: String,
        parts: [String],
        exercises: [(name: String, sets: [(Double, Double)])]
    ) -> Workout {
        var w = Workout()
        w.date = date
        w.parts = parts
        w.exercises = exercises.map { item in
            var ex = Exercise(name: item.name)
            ex.sets = item.sets.map { SetRow(w: fmtNum($0.0), r: fmtNum($0.1)) }
            return ex
        }
        return w
    }

    // MARK: - 1. 花瓣进度计算（有进步 / 没练 / 待比较 / 多动作 / 整体百分比）

    func testPetalProgressAllSixPartsAndOverallPercent() {
        let workouts = [
            // 胸：同重量次数增加 → 1/1 有进步
            makeStrengthWorkout(date: "2026-11-29", parts: ["胸"], exercises: [("卧推", [(80, 8)])]),
            makeStrengthWorkout(date: "2026-12-03", parts: ["胸"], exercises: [("卧推", [(80, 10)])]),
            // 肩：重量更大次数略少但估算 1RM 更高（22×8 e1≈27.87 > 20×10 e1≈26.67）→ 1/1 有进步
            makeStrengthWorkout(date: "2026-11-30", parts: ["肩"], exercises: [("哑铃推举", [(20, 10)])]),
            makeStrengthWorkout(date: "2026-12-04", parts: ["肩"], exercises: [("哑铃推举", [(22, 8)])]),
            // 背：本月练 2 次，第 2 次未超过第 1 次 → 0/1
            makeStrengthWorkout(date: "2026-12-02", parts: ["背"], exercises: [("划船", [(70, 10)])]),
            makeStrengthWorkout(date: "2026-12-08", parts: ["背"], exercises: [("划船", [(70, 9)])]),
            // 腿：本月仅 1 次且无历史 → 待比较
            makeStrengthWorkout(date: "2026-12-05", parts: ["腿"], exercises: [("深蹲", [(100, 6)])]),
            // 手臂、腹肌：本月未练 → 没练
        ]

        let summary = PetalProgressCalculator.compute(workouts: workouts, monthPrefix: "2026-12")
        XCTAssertEqual(summary.parts.count, 6)
        XCTAssertEqual(summary.parts.map(\.part), ["胸", "肩", "背", "腿", "手臂", "腹肌"])

        let byPart = Dictionary(uniqueKeysWithValues: summary.parts.map { ($0.part, $0) })
        XCTAssertEqual(byPart["胸"]?.status, .measured(improved: 1, total: 1))
        XCTAssertEqual(byPart["肩"]?.status, .measured(improved: 1, total: 1))
        XCTAssertEqual(byPart["背"]?.status, .measured(improved: 0, total: 1))
        XCTAssertEqual(byPart["腿"]?.status, .pendingCompare)
        XCTAssertEqual(byPart["手臂"]?.status, .untrained)
        XCTAssertEqual(byPart["腹肌"]?.status, .untrained)

        // 总计 3 次可比训练，2 次进步 → 67%
        XCTAssertEqual(summary.totalImproved, 2)
        XCTAssertEqual(summary.totalSessions, 3)
        XCTAssertEqual(summary.overallPercent, 67)
    }

    // MARK: - 2. 身体年龄折算（周一更新 key、无手表估算、红项建议、异常指标加龄）

    func testBodyAgeMondayKeyEstimatedFallbackAndRiskFactors() {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let sun = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 12))!
        let mon = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        let tue = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!

        XCTAssertNotEqual(BodyAgeEngine.mondayKey(for: sun, calendar: cal), BodyAgeEngine.mondayKey(for: mon, calendar: cal))
        XCTAssertEqual(BodyAgeEngine.mondayKey(for: mon, calendar: cal), BodyAgeEngine.mondayKey(for: tue, calendar: cal))

        // 无手表数据时 vo2/rhr/hrv 标记为估算，且异常体检+睡眠不足使身体年龄大于实际年龄
        let report = BodyAgeEngine.compute(
            input: BodyAgeInput(
                chronologicalAge: 30,
                vo2Max: nil,
                restingHR: nil,
                hrvMS: nil,
                sleepMinutes: 340,
                weeklySets: 0,
                dailySteps: 3000,
                bodyFatPercent: nil,
                abnormalLabCount: 2,
                abnormalLabHint: "空腹血糖偏高",
                proteinGapGrams: 50
            ),
            updatedDay: "2026-12-14",
            isChinese: true
        )
        let byID = Dictionary(uniqueKeysWithValues: report.factors.map { ($0.id, $0) })
        XCTAssertEqual(byID["vo2"]?.isEstimated, true)
        XCTAssertEqual(byID["rhr"]?.isEstimated, true)
        XCTAssertEqual(byID["hrv"]?.isEstimated, true)
        XCTAssertGreaterThan(report.bodyAge, 30)
        XCTAssertNotNil(report.topImprovementTitle)
    }

    // MARK: - 3. 天气结论规则（中英文分支 + 边界值 + 无 ≥2 小时窗口返回 nil）

    func testOutdoorWeatherEnglishAndWindowEdgeCases() {
        let rainEn = OutdoorWeatherRule.evaluate(precipProb: 0.5, isSevereStormOrSnow: false, apparentTempC: 22, windSpeedMPS: 2, uvIndex: 2, isChinese: false)
        XCTAssertFalse(rainEn.suitable)
        XCTAssertEqual(rainEn.title, "Rain · Train Indoors")

        let coldBoundary = OutdoorWeatherRule.evaluate(precipProb: 0.0, isSevereStormOrSnow: false, apparentTempC: 0.0, windSpeedMPS: 2, uvIndex: 1, isChinese: false)
        XCTAssertFalse(coldBoundary.suitable)
        XCTAssertEqual(coldBoundary.title, "Cold · Train Indoors")

        let windBoundary = OutdoorWeatherRule.evaluate(precipProb: 0.0, isSevereStormOrSnow: false, apparentTempC: 20, windSpeedMPS: 10.0, uvIndex: 2, isChinese: false)
        XCTAssertFalse(windBoundary.suitable)
        XCTAssertEqual(windBoundary.title, "Windy · Train Indoors")

        let uvBoundary = OutdoorWeatherRule.evaluate(precipProb: 0.0, isSevereStormOrSnow: false, apparentTempC: 24, windSpeedMPS: 2, uvIndex: 8, isChinese: false)
        XCTAssertFalse(uvBoundary.suitable)
        XCTAssertEqual(uvBoundary.title, "High UV · Avoid Midday")

        let goodEn = OutdoorWeatherRule.evaluate(precipProb: 0.2, isSevereStormOrSnow: false, apparentTempC: 22, windSpeedMPS: 4, uvIndex: 4, isChinese: false)
        XCTAssertTrue(goodEn.suitable)
        XCTAssertEqual(goodEn.title, "Great for Outdoors")

        // 每隔一小时下雨，没有连续 ≥2 小时窗口 → nil
        let cal = Calendar(identifier: .gregorian)
        let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 8))!
        let alternating: [HourlyWeatherPoint] = (0..<4).map { i in
            HourlyWeatherPoint(
                id: "\(i)",
                date: cal.date(byAdding: .hour, value: i, to: base)!,
                tempC: 20,
                apparentTempC: 20,
                precipProb: i.isMultiple(of: 2) ? 0.1 : 0.8,
                windSpeedMPS: 2,
                uvIndex: 3,
                isStormOrSnow: false,
                symbolName: "cloud.rain"
            )
        }
        XCTAssertNil(OutdoorWeatherRule.bestOutdoorWindow(from: alternating, calendar: cal))
    }

    // MARK: - 4. 心情读写（覆盖更新 + 跨日隔离 + valence 映射边界）

    @MainActor
    func testMoodStoreOverwriteMultiDayAndValenceBoundaries() {
        let suite = UserDefaults(suiteName: "xt.test.pr7.mood.\(UUID().uuidString)")!
        let store = MoodStore(defaults: suite)

        store.record(level: .veryBad, tags: [MoodTag.tired.rawValue], on: "2026-12-12", syncHealth: false)
        store.record(level: .great, tags: [MoodTag.energetic.rawValue], on: "2026-12-13", syncHealth: false)
        // 当天再次记录覆盖旧档位
        store.record(level: .neutral, tags: [], on: "2026-12-13", syncHealth: false)

        XCTAssertEqual(store.entry(on: "2026-12-12")?.level, .veryBad)
        XCTAssertEqual(store.entry(on: "2026-12-13")?.level, .neutral)
        XCTAssertEqual(MoodLevel.from(valence: -0.9), .veryBad)
        XCTAssertEqual(MoodLevel.from(valence: 0.0), .neutral)
        XCTAssertEqual(MoodLevel.from(valence: 0.9), .great)
    }

    // MARK: - 5. 喝水记录写回（自定义量、跨天清零、仅首次达标返回 true）

    @MainActor
    func testWaterCustomAmountCrossDayAndSingleCompletionTrigger() async {
        let suite = UserDefaults(suiteName: "xt.test.pr7.water.\(UUID().uuidString)")!
        let store = HabitStore(defaults: suite)
        var writes: [Double] = []
        let exp = expectation(description: "Two HealthKit water writes")
        exp.expectedFulfillmentCount = 2
        store.onWriteWaterToHealth = { ml in
            writes.append(ml)
            exp.fulfill()
        }

        // 自定义 1200ml + 900ml = 2100ml（达标）
        XCTAssertFalse(store.addWater(ml: 1200, day: "2026-12-13"))
        XCTAssertTrue(store.addWater(ml: 900, day: "2026-12-13"))
        // 再次喝水不重复触发首次达标
        store.onWriteWaterToHealth = { _ in }
        XCTAssertFalse(store.addWater(ml: 250, day: "2026-12-13"))
        XCTAssertEqual(store.todayWaterML(day: "2026-12-13"), 2350)
        // 次日独立归零
        XCTAssertEqual(store.todayWaterML(day: "2026-12-14"), 0)

        await fulfillment(of: [exp], timeout: 2.0)
        XCTAssertEqual(writes, [1200, 900])
    }

    // MARK: - 6. 强度条分档（力量 4 档 + 有氧时长分档）

    func testIntensityBarScoreForStrengthAndCardioWorkouts() {
        let easyStrength = makeStrengthWorkout(date: "2026-12-10", parts: ["胸"], exercises: [("卧推", [(40, 8), (40, 8)])])
        let moderateStrength = makeStrengthWorkout(
            date: "2026-12-11",
            parts: ["胸"],
            exercises: [("卧推", Array(repeating: (80.0, 10.0), count: 8))]
        )
        let highStrength = makeStrengthWorkout(
            date: "2026-12-11",
            parts: ["背"],
            exercises: [("划船", Array(repeating: (80.0, 10.0), count: 11))]
        )
        let extremeStrength = makeStrengthWorkout(
            date: "2026-12-12",
            parts: ["腿"],
            exercises: [("深蹲", Array(repeating: (120.0, 10.0), count: 16))]
        )

        let avgVol = 80.0 * 10.0 * 8.0
        let avgSets = 8.0
        XCTAssertEqual(WorkoutIntensityTier.score(for: easyStrength, averageVolume: avgVol, averageSets: avgSets).tier, .easy)
        XCTAssertEqual(WorkoutIntensityTier.score(for: moderateStrength, averageVolume: avgVol, averageSets: avgSets).tier, .moderate)
        XCTAssertEqual(WorkoutIntensityTier.score(for: highStrength, averageVolume: avgVol, averageSets: avgSets).tier, .high)
        XCTAssertEqual(WorkoutIntensityTier.score(for: extremeStrength, averageVolume: avgVol, averageSets: avgSets).tier, .extreme)

        var cardioShort = Workout()
        cardioShort.parts = ["有氧"]
        cardioShort.exercises = [Exercise(name: "跑步", sets: [SetRow(min: "12")])]
        XCTAssertEqual(WorkoutIntensityTier.score(for: cardioShort, averageVolume: avgVol, averageSets: avgSets).tier, .easy)

        var cardioLong = Workout()
        cardioLong.parts = ["有氧"]
        cardioLong.exercises = [Exercise(name: "跑步", sets: [SetRow(min: "48")])]
        XCTAssertEqual(WorkoutIntensityTier.score(for: cardioLong, averageVolume: avgVol, averageSets: avgSets).tier, .extreme)
    }

    // MARK: - 7. 新特性开关在默认送审版与内部版均保持开启

    func testNewUIAndCardioFeatureFlagsEnabled() {
        XCTAssertTrue(FeatureFlags.newPalette)
        XCTAssertTrue(FeatureFlags.homeTopWeatherMood)
        XCTAssertTrue(FeatureFlags.habitTracker)
        XCTAssertTrue(FeatureFlags.progressRedesign)
        XCTAssertTrue(FeatureFlags.workoutMusic)
        XCTAssertTrue(FeatureFlags.cardioWatch)
    }
}
