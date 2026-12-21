import UIKit
import XCTest
@testable import XTraining

/// 锁屏训练音乐卡第二版单测：做组中状态切换、旧 JSON 兼容、4KB 限制、真实封面缓存（最多 5 张）、10 秒兜底不重复 update
@MainActor
final class LockMusicCardV2Tests: XCTestCase {

    // MARK: - 1. 旧版 ContentState JSON（缺 phase / setStartedAt / workoutStartedAt / artworkFile）正常解码，默认休息中

    func testLegacyContentStateJSONDecodesAsResting() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let t1 = t0.addingTimeInterval(120)
        let legacy: [String: Any] = [
            "start": t0.timeIntervalSinceReferenceDate,
            "end": t1.timeIntervalSinceReferenceDate,
            "exercise": "深蹲",
            "setIndex": 2,
            "setTotal": 4,
            "nextWeight": "102.5 kg",
            "nextReps": 8,
            "isChinese": true,
            "daySetsDone": 7,
            "daySetsTotal": 22,
            "music": [
                "title": "Midnight Engine",
                "artist": "Neon Rail",
                "isPlaying": true,
                "tintHex": 0xE5337A,
                "hadPR": true,
                "elapsed": 60.0,
                "duration": 180.0,
                "sampledAt": t0.timeIntervalSinceReferenceDate,
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: legacy)
        let decoded = try JSONDecoder().decode(RestAttributes.ContentState.self, from: data)

        XCTAssertNil(decoded.phase)
        XCTAssertNil(decoded.setStartedAt)
        XCTAssertNil(decoded.workoutStartedAt)
        XCTAssertFalse(decoded.isInSet, "旧数据缺少 phase 字段时必须默认休息中")
        XCTAssertNil(decoded.music?.artworkFile)
        XCTAssertEqual(decoded.lockTitle, "深蹲 · 下一组第 3 组")
        XCTAssertEqual(decoded.lockSubtitle, "目标 102.5 kg × 8")
        XCTAssertEqual(decoded.bottomLeftText(at: t1), "休息中 · 共 2:00")
    }

    // MARK: - 2. 做组中标题、副标题、左下文案中英文全部正确

    func testInSetCopyInChineseAndEnglish() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let workoutStart = now.addingTimeInterval(-38 * 60)
        let setStart = now.addingTimeInterval(-25)

        let zhState = RestAttributes.ContentState(
            start: setStart,
            end: setStart.addingTimeInterval(3 * 3600),
            exercise: "深蹲",
            setIndex: 2,
            setTotal: 4,
            nextWeight: "102.5 kg",
            nextReps: 8,
            isChinese: true,
            daySetsDone: 7,
            daySetsTotal: 22,
            phase: "set",
            setStartedAt: setStart,
            workoutStartedAt: workoutStart
        )
        XCTAssertTrue(zhState.isInSet)
        XCTAssertEqual(zhState.lockTitle, "深蹲 · 第 3 组进行中")
        XCTAssertEqual(zhState.lockSubtitle, "102.5 kg × 8")
        XCTAssertEqual(zhState.bottomLeftText(at: now), "本组用时 · 训练 38 分钟")
        XCTAssertEqual(zhState.dayProgressText, "今天 7 / 22 组")
        XCTAssertEqual(zhState.compactSetText, "3/4")
        XCTAssertEqual(zhState.setProgressFraction, 0.5, accuracy: 0.0001)

        var enState = zhState
        enState.exercise = "Squat"
        enState.isChinese = false
        XCTAssertEqual(enState.lockTitle, "Squat · Set 3 in progress")
        XCTAssertEqual(enState.lockSubtitle, "102.5 kg × 8")
        XCTAssertEqual(enState.bottomLeftText(at: now), "Set time · 38 min workout")
        XCTAssertEqual(enState.dayProgressText, "Today 7 / 22 sets")
    }

    // MARK: - 3. 加上 artworkFile 和做组中字段后整包编码仍小于 4KB

    func testEncodedContentStateWithArtworkFileRemainsUnder4KB() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let music = RestMusicState(
            title: "A Very Long Workout Track Name For Stress Testing Payload Size",
            artist: "Electronic Synthwave Orchestra",
            isPlaying: true,
            tintHex: 0xE5337A,
            hadPR: true,
            elapsed: 82,
            duration: 245,
            sampledAt: now,
            artworkFile: RestArtworkStore.fileName(for: "apple-music-store-id-1440928371")
        )
        let state = RestAttributes.ContentState(
            start: now,
            end: now.addingTimeInterval(120),
            exercise: "哑铃上斜卧推",
            bpm: 138,
            line: 115,
            setIndex: 2,
            setTotal: 4,
            nextWeight: "102.5 kg",
            nextReps: 8,
            isChinese: true,
            daySetsDone: 7,
            daySetsTotal: 22,
            music: music,
            phase: "set",
            setStartedAt: now.addingTimeInterval(-35),
            workoutStartedAt: now.addingTimeInterval(-38 * 60)
        )
        let data = try JSONEncoder().encode(state)
        XCTAssertLessThan(data.count, 4096, "带 artworkFile 与做组中字段的整包编码必须 < 4KB，实际 \(data.count) bytes")
        let decoded = try JSONDecoder().decode(RestAttributes.ContentState.self, from: data)
        XCTAssertEqual(decoded, state)
    }

    // MARK: - 4. 封面缓存只保留最近 5 张且缩放到 120×120

    func testArtworkCacheKeepsOnlyLatestFiveImages() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("xt-artwork-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let baseDate = Date(timeIntervalSince1970: 1_800_000_000)
        var savedNames: [String] = []
        for idx in 1...8 {
            let img = makeSolidImage(size: CGSize(width: 300, height: 200), color: .systemPink)
            let name = try XCTUnwrap(
                RestArtworkStore.saveArtwork(
                    img,
                    trackID: "track-\(idx)",
                    baseURL: tmp,
                    maxFiles: 5,
                    now: baseDate.addingTimeInterval(TimeInterval(idx * 10))
                )
            )
            savedNames.append(name)
        }

        let dir = try XCTUnwrap(RestArtworkStore.directoryURL(baseURL: tmp))
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".jpg") }
        XCTAssertEqual(files.count, 5, "封面缓存必须只保留最近 5 张")

        // 最早的 3 张被删，最新的 5 张可读回且尺寸为 120×120
        for oldName in savedNames.prefix(3) {
            XCTAssertNil(RestArtworkStore.loadArtwork(fileName: oldName, baseURL: tmp))
        }
        for recentName in savedNames.suffix(5) {
            let loaded = try XCTUnwrap(RestArtworkStore.loadArtwork(fileName: recentName, baseURL: tmp))
            XCTAssertEqual(Int(loaded.size.width * loaded.scale), 120)
            XCTAssertEqual(Int(loaded.size.height * loaded.scale), 120)
        }
        // 不存在的封面安全返回 nil，不崩溃
        XCTAssertNil(RestArtworkStore.loadArtwork(fileName: "nonexistent.jpg", baseURL: tmp))
    }

    // MARK: - 5. 歌没变时兜底轮询不触发 update，歌变或播放状态变才触发

    func testFallbackPollingSkipsUpdateWhenTrackUnchanged() {
        let a = LiveMusicFingerprint(
            trackID: "1001",
            title: "Midnight Engine",
            artist: "Neon Rail",
            isPlaying: true,
            artworkFile: "abc.jpg"
        )
        let same = LiveMusicFingerprint(
            trackID: "1001",
            title: "Midnight Engine",
            artist: "Neon Rail",
            isPlaying: true,
            artworkFile: "abc.jpg"
        )
        let paused = LiveMusicFingerprint(
            trackID: "1001",
            title: "Midnight Engine",
            artist: "Neon Rail",
            isPlaying: false,
            artworkFile: "abc.jpg"
        )
        let nextTrack = LiveMusicFingerprint(
            trackID: "1002",
            title: "Redline",
            artist: "Neon Rail",
            isPlaying: true,
            artworkFile: "def.jpg"
        )

        XCTAssertFalse(TrainingMusicPlayer.shouldRefreshLiveActivity(previous: a, current: same))
        XCTAssertFalse(TrainingMusicPlayer.shouldRefreshLiveActivity(previous: nil, current: nil))
        XCTAssertTrue(TrainingMusicPlayer.shouldRefreshLiveActivity(previous: a, current: paused))
        XCTAssertTrue(TrainingMusicPlayer.shouldRefreshLiveActivity(previous: a, current: nextTrack))
        XCTAssertTrue(TrainingMusicPlayer.shouldRefreshLiveActivity(previous: nil, current: a))
    }

    // MARK: - 6. 训练中休息结束切到「做组中」，点「完成这组」切回休息中，结束训练清空

    func testRestTimerTransitionsBetweenRestAndInSetDuringWorkout() {
        let timer = RestTimer.shared
        timer.endWorkoutActivity()
        defer { timer.endWorkoutActivity() }

        let workoutStart = Date().addingTimeInterval(-1200)
        timer.beginWorkoutSession(
            startedAt: workoutStart,
            exercise: "深蹲",
            setIndex: 2,
            setTotal: 4,
            nextWeight: "102.5 kg",
            nextReps: 8,
            daySetsDone: 7,
            daySetsTotal: 22
        )
        timer.begin(90, exercise: "深蹲", setIndex: 2, setTotal: 4, nextWeight: "102.5 kg", nextReps: 8, daySetsDone: 7, daySetsTotal: 22)
        XCTAssertTrue(timer.running)
        XCTAssertEqual(timer.phase, "rest")

        // 休息结束 → 不销毁训练会话，切到做组中
        timer.stop()
        XCTAssertFalse(timer.running)
        XCTAssertTrue(timer.workoutActive)
        XCTAssertEqual(timer.phase, "set")
        XCTAssertTrue(timer.hasActiveWorkoutCard)
        let setState = timer.makeLiveState(start: Date(), end: Date().addingTimeInterval(3600))
        XCTAssertTrue(setState.isInSet)
        let expectedTitle = AppLang.isChinese ? "深蹲 · 第 3 组进行中" : "Squat · Set 3 in progress"
        XCTAssertEqual(setState.lockTitle, expectedTitle)
        XCTAssertNotNil(setState.setStartedAt)
        XCTAssertEqual(setState.workoutStartedAt, workoutStart)

        // 锁屏点「完成这组 · 开始休息」：优先走记录页打勾回调
        var finishCallbackCount = 0
        timer.onFinishCurrentSet = {
            finishCallbackCount += 1
            timer.begin(90, exercise: "深蹲", setIndex: 3, setTotal: 4, nextWeight: "102.5 kg", nextReps: 8, daySetsDone: 8, daySetsTotal: 22)
            return true
        }
        timer.finishCurrentSetFromLiveActivity()
        XCTAssertEqual(finishCallbackCount, 1)
        XCTAssertTrue(timer.running)
        XCTAssertEqual(timer.phase, "rest")
        XCTAssertEqual(timer.setIndex, 3)

        // 找不到当前组时降级：只开始休息并在 BugLog 记一行
        timer.stop()
        XCTAssertEqual(timer.phase, "set")
        timer.onFinishCurrentSet = { false }
        let since = Date().addingTimeInterval(-1)
        timer.finishCurrentSetFromLiveActivity()
        XCTAssertTrue(timer.running)
        XCTAssertEqual(timer.phase, "rest")
        XCTAssertTrue(BugLog.report(note: "", from: since).contains("FinishSetIntent fallback"))

        // 3 小时无操作判定
        XCTAssertFalse(timer.isIdleExpired(now: Date().addingTimeInterval(2 * 3600)))
        XCTAssertTrue(timer.isIdleExpired(now: Date().addingTimeInterval(3 * 3600 + 1)))

        // 结束训练 → 卡片清空
        timer.endWorkoutActivity()
        XCTAssertFalse(timer.workoutActive)
        XCTAssertFalse(timer.hasActiveWorkoutCard)
    }

    private func makeSolidImage(size: CGSize, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }
}
