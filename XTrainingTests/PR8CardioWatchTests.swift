import XCTest
@testable import XTraining

final class PR8CardioWatchTests: XCTestCase {

    // MARK: - 1. 心率五区间划分

    func testHeartRateZoneCalculation() {
        XCTAssertEqual(CardioHRZone.zone(forBPM: 105, maxHR: 190), .zone1) // 55%
        XCTAssertEqual(CardioHRZone.zone(forBPM: 125, maxHR: 190), .zone2) // 65.8%
        XCTAssertEqual(CardioHRZone.zone(forBPM: 142, maxHR: 190), .zone3) // 74.7%
        XCTAssertEqual(CardioHRZone.zone(forBPM: 162, maxHR: 190), .zone4) // 85.3%
        XCTAssertEqual(CardioHRZone.zone(forBPM: 178, maxHR: 190), .zone5) // 93.7%
    }

    // MARK: - 2. 心率 10 秒断连检测

    func testHRDisconnectDetectionAtTenSecondThreshold() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(CardioMetricsFormatter.isHRDisconnected(lastHRDate: nil, now: t0, threshold: 10))
        XCTAssertFalse(CardioMetricsFormatter.isHRDisconnected(lastHRDate: t0, now: t0.addingTimeInterval(9.5), threshold: 10))
        XCTAssertFalse(CardioMetricsFormatter.isHRDisconnected(lastHRDate: t0, now: t0.addingTimeInterval(10.0), threshold: 10))
        XCTAssertTrue(CardioMetricsFormatter.isHRDisconnected(lastHRDate: t0, now: t0.addingTimeInterval(10.5), threshold: 10))
    }

    // MARK: - 3. 配速与时长格式化

    func testCardioMetricsFormatting() {
        XCTAssertEqual(CardioMetricsFormatter.elapsedMMSS(12 * 60 + 34), "12:34")
        XCTAssertEqual(CardioMetricsFormatter.elapsedMMSS(3665), "1:01:05")
        XCTAssertEqual(CardioMetricsFormatter.elapsedWatch(12 * 60 + 34.56), "12:34.56")
        XCTAssertEqual(CardioMetricsFormatter.paceString(distanceMeters: 1860, elapsedSeconds: 12 * 60 + 34), "6'45\"")
        XCTAssertEqual(CardioMetricsFormatter.paceString(distanceMeters: 10, elapsedSeconds: 10), "--'--\"")
        XCTAssertEqual(
            CardioMetricsFormatter.remainingGoalString(elapsedSeconds: 12 * 60 + 34, goalMinutes: 30, isChinese: true),
            "分钟目标 · 还差 17:26"
        )
        XCTAssertEqual(
            CardioMetricsFormatter.remainingGoalString(elapsedSeconds: 31 * 60, goalMinutes: 30, isChinese: true),
            "分钟目标 · 已达成"
        )
    }

    // MARK: - 4. HealthKit 写入去重 & 小米运动健康合并

    func testDedupSkipsHealthKitWriteWhenAppleWatchSavedWorkout() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(1800)
        let decision = CardioWorkoutDedup.decide(
            deviceMode: .appleWatch,
            watchSavedWorkout: true,
            sessionStart: start,
            sessionEnd: end,
            localDistanceMeters: 3000,
            localEnergyKcal: 260,
            localAvgHR: 145,
            externalWorkouts: [],
            appBundleID: "com.kaigreen.xtraining"
        )
        XCTAssertFalse(decision.shouldWriteToHealthKit, "Apple Watch 已通过 HKLiveWorkoutBuilder 写入，手机端不能重复写两条")
        XCTAssertEqual(decision.matchedExternalSource, "Apple Watch")
    }

    func testDedupMergesXiaomiMiFitnessWorkoutWithoutDuplicateWrite() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(1800)
        let miFitness = ExternalHKWorkoutSummary(
            startDate: start.addingTimeInterval(30),
            endDate: end.addingTimeInterval(-10),
            sourceBundleID: "com.xiaomi.mihealth",
            distanceMeters: 4250,
            activeEnergyKcal: 340,
            avgHeartRateBPM: 148
        )
        let decision = CardioWorkoutDedup.decide(
            deviceMode: .xiaomiBand,
            watchSavedWorkout: false,
            sessionStart: start,
            sessionEnd: end,
            localDistanceMeters: 1200,
            localEnergyKcal: 200,
            localAvgHR: 146,
            externalWorkouts: [miFitness],
            appBundleID: "com.kaigreen.xtraining"
        )
        XCTAssertFalse(decision.shouldWriteToHealthKit, "检测到小米运动健康同时段记录时应合并去重，不重复写入 HealthKit")
        XCTAssertEqual(decision.mergedDistanceMeters, 4250)
        XCTAssertEqual(decision.mergedEnergyKcal, 340)
        XCTAssertEqual(decision.mergedAvgHeartRateBPM, 146)
        XCTAssertEqual(decision.matchedExternalSource, "com.xiaomi.mihealth")
    }

    func testPhoneOnlyWritesSingleWorkoutWhenNoExternalOverlapExists() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(1500)
        let unrelatedEarlier = ExternalHKWorkoutSummary(
            startDate: start.addingTimeInterval(-7200),
            endDate: start.addingTimeInterval(-5400),
            sourceBundleID: "com.apple.health",
            distanceMeters: 2000,
            activeEnergyKcal: 180,
            avgHeartRateBPM: 130
        )
        let decision = CardioWorkoutDedup.decide(
            deviceMode: .phoneOnly,
            watchSavedWorkout: false,
            sessionStart: start,
            sessionEnd: end,
            localDistanceMeters: 2400,
            localEnergyKcal: 210,
            localAvgHR: nil,
            externalWorkouts: [unrelatedEarlier],
            appBundleID: "com.kaigreen.xtraining"
        )
        XCTAssertTrue(decision.shouldWriteToHealthKit, "纯手机计时且无重叠外部记录时应写入一条 HKWorkout")
        XCTAssertEqual(decision.mergedDistanceMeters, 2400)
        XCTAssertEqual(decision.mergedEnergyKcal, 210)
    }

    // MARK: - 5. 镜像数据包编解码往返

    func testCardioLivePacketCodableRoundTrip() throws {
        let pkt = CardioLivePacket(
            elapsedSeconds: 754.5,
            heartRateBPM: 142,
            distanceMeters: 1860,
            activeEnergyKcal: 148,
            isPaused: false,
            sportRaw: CardioSportKind.outdoorRun.rawValue,
            goalMinutes: 30,
            command: nil
        )
        let data = try JSONEncoder().encode(pkt)
        let decoded = try JSONDecoder().decode(CardioLivePacket.self, from: data)
        XCTAssertEqual(decoded, pkt)
    }
}
