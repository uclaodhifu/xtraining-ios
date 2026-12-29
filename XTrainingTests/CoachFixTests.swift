import XCTest
@testable import XTraining

/// 大队长两个老问题：改模板漏出 JSON、按住说话松开不发送
final class CoachFenceTests: XCTestCase {
    private let edit = #"{"type":"edit_template","day":"thu","summary":"周四改四肢日","exercises":[{"name":"哑铃弯举","sets":4,"reps":"8-10"}]}"#

    func testUnlabelledTemplateEditBecomesApprovalCard() {
        for tag in ["json", "JSON", "", "jsonc", " json", "javascript"] {
            let r = CoachAction.parseAll("周四这样排：\n```\(tag)\n\(edit)\n```\n你看行不行")
            XCTAssertEqual(r.approvalDrafts.count, 1, "标签「\(tag)」")
            XCTAssertFalse(r.clean.contains("edit_template"), "标签「\(tag)」漏出了 JSON")
            XCTAssertFalse(r.clean.contains("```"))
            XCTAssertTrue(r.clean.contains("你看行不行"))
            XCTAssertEqual(r.fenceFallbacks, 1)
        }
    }

    func testSameLineAndCRLF() {
        XCTAssertEqual(CoachAction.parseAll("好\n```json \(edit)```").approvalDrafts.count, 1)
        XCTAssertEqual(CoachAction.parseAll("好\r\n```xt-action\r\n\(edit)\r\n```").approvalDrafts.count, 1)
        let standard = CoachAction.parseAll("好\n```xt-action\n\(edit)\n```")
        XCTAssertEqual(standard.approvalDrafts.count, 1)
        XCTAssertEqual(standard.fenceFallbacks, 0)
    }

    func testOtherKindsAreRouted() {
        let r = CoachAction.parseAll("""
        ```json
        {"type":"diet_log","from":"2026-12-01","to":"2026-12-02"}
        ```
        ```json
        {"type":"log_weight","kg":72.4}
        ```
        ```
        {"op":"add","kind":"diet","text":"喝牛奶胀气"}
        ```
        ```json
        {"type":"plan_week","days":4}
        ```
        ```json
        {"type":"volume_week"}
        ```
        """)
        XCTAssertEqual(r.queries.count, 1)
        XCTAssertEqual(r.actions, [.logWeight(kg: 72.4)])
        XCTAssertEqual(r.memoryOps.count, 1)
        XCTAssertEqual(r.tasks.count, 1)
        XCTAssertEqual(r.cards, [.volumeWeek])
        XCTAssertEqual(r.clean, "")
    }

    func testOrdinaryCodeStaysVisible() {
        let config = "例子：\n```json\n{\"theme\":\"dark\"}\n```\n完"
        XCTAssertEqual(CoachAction.parseAll(config).clean, config)
        // 普通代码块的结尾不能被当成新的开头
        let plain = "表：\n```\n周一 腿\n```\n再来\n```swift\nlet a = 1\n```\n完"
        XCTAssertEqual(CoachAction.parseAll(plain).clean, plain)
    }

    func testStreamingNeverFlashesJSON() {
        let full = "周四这样排：\n```json\n\(edit)\n```"
        var end = full.startIndex
        while end < full.endIndex {
            end = full.index(after: end)
            let clean = CoachAction.parseAll(String(full[..<end])).clean
            XCTAssertFalse(clean.contains("{") || clean.contains("json"), "半截时露出：\(clean)")
        }
        XCTAssertEqual(CoachAction.parseAll(full).approvalDrafts.count, 1)
    }

    func testMixedQuickRepliesAndFallback() {
        let r = CoachAction.parseAll("行\n```json\n\(edit)\n```\n```xt-quick\n[\"就这么排\"]\n```")
        XCTAssertEqual(r.approvalDrafts.count, 1)
        XCTAssertEqual(r.quickReplies, ["就这么排"])
    }

    func testPromptShowsFenceExample() {
        let p = CoachClient.systemPrompt(mode: .coach, profile: [], hits: [], includeCoachChat: true)
        XCTAssertTrue(p.contains("```xt-action\n{\"type\":\"edit_template\""))
        XCTAssertTrue(p.contains("不要写 ```json"))
    }
}

@MainActor
private final class FakeSpeechEngine: CoachSpeechEngine {
    var startDelay = 0.0
    var startError: Error?
    var finishDelay = 0.0
    var finalText = ""
    var partialText = ""
    private(set) var captureStopped = false
    private(set) var cancelled = false
    private(set) var finished = false

    func start(onText: @escaping (String) -> Void, onLevel: @escaping (CGFloat) -> Void) async throws {
        try? await Task.sleep(nanoseconds: UInt64(startDelay * 1_000_000_000))
        if let startError { throw startError }
        if !partialText.isEmpty { onText(partialText) }
    }

    func stopCapture() { captureStopped = true }

    func finish() async -> String {
        stopCapture()
        finished = true
        try? await Task.sleep(nanoseconds: UInt64(finishDelay * 1_000_000_000))
        return finalText
    }

    func cancel() {
        stopCapture()
        cancelled = true
    }
}

@MainActor
final class CoachVoiceHoldTests: XCTestCase {
    private func make(
        _ engine: FakeSpeechEngine,
        permission: CoachVoiceManager.Permission = .granted,
        timeout: Double = 1.5
    ) -> CoachVoiceManager {
        CoachVoiceManager(makeEngine: { engine }, requestPermission: { permission }, finishTimeout: timeout)
    }

    private func wait(_ voice: CoachVoiceManager, for state: CoachVoiceManager.State) async {
        for _ in 0..<500 where voice.state != state {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(voice.state, state)
    }

    func testFinalResultArrivingAfterReleaseIsSent() async {
        let engine = FakeSpeechEngine()
        engine.finishDelay = 0.3
        engine.finalText = "卧推 80 公斤"
        let voice = make(engine)
        voice.startRecording()
        XCTAssertTrue(voice.isRecording, "按下就要有反馈，不等识别器")
        await wait(voice, for: .recording)
        var got: [String] = []
        voice.finishRecording(cancelled: false) { got.append($0) }
        XCTAssertEqual(voice.state, .finishing)
        await wait(voice, for: .idle)
        XCTAssertEqual(got, ["卧推 80 公斤"])
    }

    func testReleaseWhileStillStartingIsSent() async {
        let engine = FakeSpeechEngine()
        engine.startDelay = 0.3
        engine.finalText = "深蹲 100"
        let voice = make(engine)
        voice.startRecording()
        try? await Task.sleep(nanoseconds: 100_000_000)
        var got: [String] = []
        voice.finishRecording(cancelled: false) { got.append($0) }
        XCTAssertTrue(engine.captureStopped, "松手就要关麦")
        await wait(voice, for: .idle)
        XCTAssertEqual(got, ["深蹲 100"])
        XCTAssertTrue(engine.finished)
    }

    func testSlideUpCancels() async {
        for delay in [0.0, 0.2] {
            let engine = FakeSpeechEngine()
            engine.startDelay = delay
            engine.finalText = "不该发"
            let voice = make(engine)
            voice.startRecording()
            if delay == 0 { await wait(voice, for: .recording) }
            var got: [String] = []
            voice.finishRecording(cancelled: true) { got.append($0) }
            await wait(voice, for: .idle)
            XCTAssertTrue(got.isEmpty)
            XCTAssertNil(voice.notice)
        }
    }

    func testEmptyResultShowsNotice() async {
        let voice = make(FakeSpeechEngine())
        voice.startRecording()
        await wait(voice, for: .recording)
        var got: [String] = []
        voice.finishRecording(cancelled: false) { got.append($0) }
        await wait(voice, for: .idle)
        XCTAssertTrue(got.isEmpty)
        XCTAssertNotNil(voice.notice)
    }

    func testStuckRecognizerTimesOutAndKeepsPartialText() async {
        let engine = FakeSpeechEngine()
        engine.partialText = "硬拉 120"
        engine.finishDelay = 5
        let voice = make(engine, timeout: 0.2)
        voice.startRecording()
        await wait(voice, for: .recording)
        var got: [String] = []
        voice.finishRecording(cancelled: false) { got.append($0) }
        await wait(voice, for: .idle)
        XCTAssertEqual(got, ["硬拉 120"])
        XCTAssertTrue(engine.cancelled)
    }

    func testStartFailureShowsNoticeAndCanRetry() async {
        let engine = FakeSpeechEngine()
        engine.startError = CoachSpeechError.recognizerUnavailable
        let voice = make(engine)
        voice.startRecording()
        await wait(voice, for: .idle)
        XCTAssertNotNil(voice.notice)
        engine.startError = nil
        voice.startRecording()
        await wait(voice, for: .recording)
        voice.abortRecording()
        await wait(voice, for: .idle)
    }

    func testPermissionPromptDoesNotStartRecording() async {
        let engine = FakeSpeechEngine()
        let voice = make(engine, permission: .grantedAfterPrompt)
        voice.startRecording()
        await wait(voice, for: .idle)
        XCTAssertNotNil(voice.notice)
        XCTAssertFalse(voice.permissionDenied)

        let denied = make(engine, permission: .denied)
        denied.startRecording()
        await wait(denied, for: .idle)
        XCTAssertTrue(denied.permissionDenied)
    }
}
