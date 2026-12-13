import XCTest
@testable import XTraining

final class PR3WeatherMoodTests: XCTestCase {
    func testOutdoorWeatherRulesAllBranches() {
        let rain = OutdoorWeatherRule.evaluate(precipProb: 0.6, isSevereStormOrSnow: false, apparentTempC: 20, windSpeedMPS: 3, uvIndex: 3, isChinese: true)
        XCTAssertFalse(rain.suitable)
        XCTAssertEqual(rain.title, "雨 · 室内练")

        let storm = OutdoorWeatherRule.evaluate(precipProb: 0.1, isSevereStormOrSnow: true, apparentTempC: 18, windSpeedMPS: 3, uvIndex: 2, isChinese: true)
        XCTAssertFalse(storm.suitable)
        XCTAssertEqual(storm.title, "雨 · 室内练")

        let hot = OutdoorWeatherRule.evaluate(precipProb: 0.1, isSevereStormOrSnow: false, apparentTempC: 34, windSpeedMPS: 3, uvIndex: 5, isChinese: true)
        XCTAssertFalse(hot.suitable)
        XCTAssertEqual(hot.title, "太热 · 早晚练")

        let cold = OutdoorWeatherRule.evaluate(precipProb: 0.1, isSevereStormOrSnow: false, apparentTempC: -1, windSpeedMPS: 3, uvIndex: 2, isChinese: true)
        XCTAssertFalse(cold.suitable)
        XCTAssertEqual(cold.title, "太冷 · 室内练")

        let windy = OutdoorWeatherRule.evaluate(precipProb: 0.1, isSevereStormOrSnow: false, apparentTempC: 18, windSpeedMPS: 11.2, uvIndex: 3, isChinese: true)
        XCTAssertFalse(windy.suitable)
        XCTAssertEqual(windy.title, "风大 · 室内练")

        let uv = OutdoorWeatherRule.evaluate(precipProb: 0.1, isSevereStormOrSnow: false, apparentTempC: 24, windSpeedMPS: 3, uvIndex: 9, isChinese: true)
        XCTAssertFalse(uv.suitable)
        XCTAssertEqual(uv.title, "紫外线强 · 避开中午")

        let ok = OutdoorWeatherRule.evaluate(precipProb: 0.1, isSevereStormOrSnow: false, apparentTempC: 21, windSpeedMPS: 3, uvIndex: 5, isChinese: true)
        XCTAssertTrue(ok.suitable)
        XCTAssertEqual(ok.title, "适合户外")
    }

    func testBestOutdoorWindowFindsLongestContiguousAtLeastTwoHours() {
        let cal = Calendar(identifier: .gregorian)
        let base = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 8))!
        let hours: [HourlyWeatherPoint] = (0..<6).map { i in
            let d = cal.date(byAdding: .hour, value: i, to: base)!
            // 08:00 适合(1h), 09:00 雨, 10:00~12:00 连续 3h 适合, 13:00 暴热
            let rain: Double = (i == 1) ? 0.8 : 0.1
            let temp: Double = (i == 5) ? 36 : 20
            return HourlyWeatherPoint(
                id: "\(i)",
                date: d,
                tempC: temp,
                apparentTempC: temp,
                precipProb: rain,
                windSpeedMPS: 2,
                uvIndex: 3,
                isStormOrSnow: false,
                symbolName: "sun.max.fill"
            )
        }
        let win = OutdoorWeatherRule.bestOutdoorWindow(from: hours, calendar: cal)
        XCTAssertNotNil(win)
        XCTAssertEqual(cal.component(.hour, from: win!.start), 10)
        XCTAssertEqual(cal.component(.hour, from: win!.end), 13)
    }

    @MainActor
    func testMoodStoreReadWriteAndValenceRoundTrip() {
        let suite = UserDefaults(suiteName: "xt.test.mood.\(UUID().uuidString)")!
        let store = MoodStore(defaults: suite)
        XCTAssertNil(store.entry(on: "2026-12-13"))

        store.record(level: .good, tags: [MoodTag.sleptWell.rawValue], on: "2026-12-13", syncHealth: false)
        let saved = store.entry(on: "2026-12-13")
        XCTAssertEqual(saved?.level, .good)
        XCTAssertEqual(saved?.tags, [MoodTag.sleptWell.rawValue])

        let reloaded = MoodStore(defaults: suite)
        XCTAssertEqual(reloaded.entry(on: "2026-12-13")?.level, .good)

        for lvl in MoodLevel.allCases {
            XCTAssertEqual(MoodLevel.from(valence: lvl.valence), lvl)
        }
    }

    func testBodyRecoveryStatusEvaluation() {
        XCTAssertEqual(
            BodyRecoveryStatus.evaluate(sleepMinutes: 480, avgSleepMinutes: 430, hrvMS: 58, avgHRVMS: 48, rhrBPM: 54, avgRHRBPM: 58),
            .good
        )
        XCTAssertEqual(
            BodyRecoveryStatus.evaluate(sleepMinutes: 350, avgSleepMinutes: 430, hrvMS: 36, avgHRVMS: 48, rhrBPM: 63, avgRHRBPM: 58),
            .tired
        )
        XCTAssertEqual(
            BodyRecoveryStatus.evaluate(sleepMinutes: nil, avgSleepMinutes: nil, hrvMS: nil, avgHRVMS: nil, rhrBPM: nil, avgRHRBPM: nil),
            .unknown
        )
    }
}
