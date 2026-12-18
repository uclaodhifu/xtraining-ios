#if INTERNAL
import XCTest
@testable import XTraining

final class InternalBuildTests: XCTestCase {
    func testInternalFeatureFlagsEnabled() {
        XCTAssertTrue(FeatureFlags.isInternal)
        XCTAssertFalse(FeatureFlags.hotTab)   // 12-18 热门页已关
        XCTAssertFalse(FeatureFlags.racesTab) // 12-18 赛事页已关
        XCTAssertTrue(FeatureFlags.coachChat)
        XCTAssertTrue(FeatureFlags.webSync)
        XCTAssertTrue(FeatureFlags.coach2)
        XCTAssertTrue(FeatureFlags.healthLab)
        XCTAssertTrue(FeatureFlags.diet)
    }

    func testInternalCoachKBLoadsFull971ChunksAndFindsVideoCommentSlices() {
        let kb = CoachKB.shared
        kb.load()
        XCTAssertEqual(kb.chunkCount, 971, "内部版应加载完整 971 切片知识库")
        let types = Set(kb.allChunks.map(\.type))
        XCTAssertTrue(types.contains("video"))
        XCTAssertTrue(types.contains("comment"))

        let hits = kb.search("卧推肩疼怎么办", topK: 5)
        XCTAssertEqual(hits.count, 5)
        let prompt = CoachClient.systemPrompt(mode: .coach, profile: [], hits: hits)
        XCTAssertFalse(prompt.contains("不是真人"))
        XCTAssertTrue(prompt.contains("你也以「大队长」自称"))
    }

    @MainActor
    func testHitchMonitorRecordsPopHitchesAndFlushesToBugLog() {
        let monitor = HitchMonitor.shared
        monitor.stop()
        HitchMonitor.currentPage = "步数详情"
        monitor.resetForTesting()
        defer {
            monitor.resetForTesting()
            monitor.start()
        }

        var emitted: [String] = []
        monitor.logSink = { line in
            emitted.append(line)
            BugLog.add(line)
        }
        monitor.isPoppingOverride = { true }

        let expected: CFTimeInterval = 1.0 / 120.0 // 8.333ms
        var t: CFTimeInterval = 100.0
        // 首帧建立基线
        monitor.recordFrame(timestamp: t, targetTimestamp: t + expected, expectedFrameDuration: expected, mediaNow: t)
        // 正常 120Hz 帧（8.3ms）：不记掉帧
        t += expected
        monitor.recordFrame(timestamp: t, targetTimestamp: t + expected, expectedFrameDuration: expected, mediaNow: t)
        // ProMotion 静止主动降频到 60Hz（targetTimestamp 已提前告诉是 16.7ms，且准时到达）：不误报
        let slowStep = 1.0 / 60.0
        monitor.recordFrame(timestamp: t + expected, targetTimestamp: t + expected + slowStep, expectedFrameDuration: expected, mediaNow: t + expected)
        t += expected + slowStep
        monitor.recordFrame(timestamp: t, targetTimestamp: t + expected, expectedFrameDuration: expected, mediaNow: t)

        // 连续 7 次真实掉帧（其中最长 48ms）
        let hitchDurations: [CFTimeInterval] = [0.020, 0.025, 0.048, 0.018, 0.030, 0.022, 0.019]
        for dt in hitchDurations {
            t += dt
            monitor.recordFrame(timestamp: t, targetTimestamp: t + expected, expectedFrameDuration: expected, mediaNow: t)
        }

        // 未满 5 秒前暂不刷出
        XCTAssertTrue(emitted.isEmpty)

        // 满 5 秒后自动汇总输出一行
        t = 105.5
        monitor.recordFrame(timestamp: t, targetTimestamp: t + expected, expectedFrameDuration: expected, mediaNow: t)

        XCTAssertEqual(emitted, ["卡顿 页面=步数详情 场景=返回 掉帧=7 最长=48ms"])
        let report = BugLog.report(note: "test", from: Date().addingTimeInterval(-60))
        XCTAssertTrue(report.contains("卡顿 页面=步数详情 场景=返回 掉帧=7 最长=48ms"))
    }
}
#endif
