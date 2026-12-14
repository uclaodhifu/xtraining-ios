import SwiftUI
import UIKit
import XCTest
@testable import XTraining

@MainActor
final class PR13LaunchAndTabPerfTests: XCTestCase {

    func testLaunchGateReleasesWaitersWhenSplashDone() async {
        let gate = LaunchGate()
        XCTAssertFalse(gate.splashDone)
        let exp = expectation(description: "waiter released")
        Task { @MainActor in
            await gate.waitUntilSplashDone()
            exp.fulfill()
        }
        await Task.yield()
        gate.markSplashDone()
        await fulfillment(of: [exp], timeout: 1.0)
        XTAssertTrueAfterDone(gate)
        // 已结束后再等，立即返回
        await gate.waitUntilSplashDone()
    }

    private func XTAssertTrueAfterDone(_ gate: LaunchGate) {
        XCTAssertTrue(gate.splashDone)
    }

    func testLatestSessionComputedFromSessions() {
        let older = WorkoutMusicSession(
            workoutID: "a", workoutTitle: "A", date: "2026-12-01",
            tracks: [WorkoutTrackPlay(trackID: "t1", title: "1", artist: "x", startedAt: Date(), endedAt: Date())]
        )
        let newer = WorkoutMusicSession(
            workoutID: "b", workoutTitle: "B", date: "2026-12-10",
            tracks: [WorkoutTrackPlay(trackID: "t2", title: "2", artist: "y", startedAt: Date(), endedAt: Date())]
        )
        let empty = WorkoutMusicSession(workoutID: "c", workoutTitle: "C", date: "2026-12-20", tracks: [])
        let latest = WorkoutMusicStore.computeLatest(["a": older, "b": newer, "c": empty])
        XCTAssertEqual(latest?.workoutID, "b", "空 session 不算，取日期最新的")
    }

    func testPersistStripsArtworkFromUserDefaultsAndWritesFile() throws {
        let key = WorkoutMusicStore.storageKey
        let backup = UserDefaults.standard.data(forKey: key)
        defer {
            if let backup { UserDefaults.standard.set(backup, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        let art = Data(repeating: 7, count: 2048)
        var track = WorkoutTrackPlay(trackID: "pr13-track", title: "T", artist: "A", startedAt: Date(), endedAt: Date())
        track.artworkData = art
        let session = WorkoutMusicSession(workoutID: "pr13-w", workoutTitle: "W", date: "2026-12-14", tracks: [track])
        WorkoutMusicStore.write(["pr13-w": session])

        let saved = try XCTUnwrap(UserDefaults.standard.data(forKey: key))
        let decoded = try JSONDecoder().decode([String: WorkoutMusicSession].self, from: saved)
        XCTAssertNil(decoded["pr13-w"]?.tracks.first?.artworkData, "UserDefaults 里不能再存封面二进制")
        let url = WorkoutMusicStore.artworkFileURL(workoutID: "pr13-w", trackID: "pr13-track")
        XCTAssertEqual(try Data(contentsOf: url), art)
        try? FileManager.default.removeItem(at: url)
    }

    func testArtworkImageCacheReturnsSameDecodedInstance() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300))
        let img = renderer.image { ctx in
            UIColor.systemPink.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        }
        let data = img.jpegData(compressionQuality: 0.8)
        let a = ArtworkImageCache.image(for: data, pointSize: 48)
        let b = ArtworkImageCache.image(for: data, pointSize: 48)
        XCTAssertNotNil(a)
        XCTAssertTrue(a === b, "同一张封面第二次必须直接命中缓存，不再解码")
        XCTAssertNil(ArtworkImageCache.image(for: nil, pointSize: 48))
    }

    func testMoodHealthRefreshIsThrottled() {
        XCTAssertGreaterThanOrEqual(MoodStore.healthRefreshThrottleSeconds, 600)
    }
}

final class PR13AirPodsCardioTests: XCTestCase {
    func testAirPodsModeIsSelectableWithLabels() {
        XCTAssertTrue(CardioDeviceMode.allCases.contains(.airpods))
        XCTAssertEqual(CardioDeviceMode.airpods.title(isChinese: true), "AirPods")
        XCTAssertEqual(CardioDeviceMode.airpods.pillSymbol, "airpodspro")
        XCTAssertEqual(CardioDeviceMode(rawValue: "airpods"), .airpods)
        XCTAssertEqual(
            CardioDeviceResolver.resolve(isWatchConnected: true, isBandPaired: true, savedPreferenceRaw: "airpods"),
            .airpods,
            "手动选过 AirPods 要记住"
        )
    }

    func testAirPodsBuilderSavedWorkoutIsNotWrittenTwice() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(1800)
        let saved = CardioWorkoutDedup.decide(
            deviceMode: .airpods, watchSavedWorkout: false, phoneBuilderSavedWorkout: true,
            sessionStart: start, sessionEnd: end,
            localDistanceMeters: 0, localEnergyKcal: 200, localAvgHR: 140,
            externalWorkouts: [], appBundleID: "com.kaigreen.xtraining"
        )
        XCTAssertFalse(saved.shouldWriteToHealthKit)
        XCTAssertEqual(saved.mergedAvgHeartRateBPM, 140)

        let notSaved = CardioWorkoutDedup.decide(
            deviceMode: .airpods, watchSavedWorkout: false, phoneBuilderSavedWorkout: false,
            sessionStart: start, sessionEnd: end,
            localDistanceMeters: 0, localEnergyKcal: 200, localAvgHR: 140,
            externalWorkouts: [], appBundleID: "com.kaigreen.xtraining"
        )
        XCTAssertTrue(notSaved.shouldWriteToHealthKit, "builder 没存成功时手机端兜底写一条")
    }
}
