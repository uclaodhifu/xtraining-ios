import XCTest
@testable import XTraining

// 大队长变聪明（docs/coach-v3/SMART.md 全部 8 项核心单测）
final class CoachSmartTests: XCTestCase {

    // MARK: - 1. 老默认模型自动迁移 + 插入灰字提示；用户自定义模型名不动

    @MainActor
    func testDeprecatedDefaultModelsMigrateAndCustomModelsStayUntouched() {
        let suite = "CoachSmartTests.migrate.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        defer { ud.removePersistentDomain(forName: suite) }

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("coach-smart-mig-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let thread = CoachThreadStore(fileURL: tmp)

        // (a) DeepSeek 旧默认 deepseek-chat → 自动换成 deepseek-flash 并插灰字提示
        ud.set(CoachProvider.deepseek.rawValue, forKey: CoachConfig.providerKey)
        ud.set("deepseek-chat", forKey: CoachConfig.modelKey(.deepseek))
        let migratedDS = thread.migrateLegacyModelIfNeeded(for: .deepseek, defaults: ud, isChinese: true)
        XCTAssertTrue(migratedDS)
        XCTAssertEqual(CoachConfig.load(.deepseek, defaults: ud).model, "deepseek-flash")
        XCTAssertTrue(thread.items.contains {
            if case .notice(_, let t, _) = $0 { return t.contains("已经把模型换成 deepseek-flash") }
            return false
        }, "应插入切换模型灰字提示")

        // (b) Gemini 旧默认 gemini-3.5-flash-lite → 自动换成 gemini-helium
        ud.set("gemini-3.5-flash-lite", forKey: CoachConfig.modelKey(.gemini))
        let migratedGem = thread.migrateLegacyModelIfNeeded(for: .gemini, defaults: ud, isChinese: true)
        XCTAssertTrue(migratedGem)
        XCTAssertEqual(CoachConfig.load(.gemini, defaults: ud).model, "gemini-helium")
        XCTAssertTrue(thread.items.contains {
            if case .notice(_, let t, _) = $0 { return t.contains("已经把模型换成 gemini-helium") }
            return false
        })

        // (c) 用户自定义模型名不动，也不插提示
        let countBefore = thread.items.count
        ud.set("my-custom-finetuned-v4", forKey: CoachConfig.modelKey(.deepseek))
        let migratedCustom = thread.migrateLegacyModelIfNeeded(for: .deepseek, defaults: ud, isChinese: true)
        XCTAssertFalse(migratedCustom)
        XCTAssertEqual(CoachConfig.load(.deepseek, defaults: ud).model, "my-custom-finetuned-v4")
        XCTAssertEqual(thread.items.count, countBefore, "自定义模型名不应插入迁移提示")
    }

    // MARK: - 2. 模型不存在 / 已下线错误给出专门提示，且不误降级为离线重试

    func testModelUnavailableErrorGivesDedicatedMessageAndDoesNotFallbackOffline() async {
        XCTAssertTrue(CoachTransportRunner.isModelUnavailable(statusCode: 400, body: "{\"error\":\"Model deepseek-chat does not exist\"}"))
        XCTAssertTrue(CoachTransportRunner.isModelUnavailable(statusCode: 404, body: "models/gemini-old is not found"))
        XCTAssertFalse(CoachTransportRunner.isModelUnavailable(statusCode: 400, body: "tools parameter not supported"))
        XCTAssertFalse(CoachTransportRunner.isModelUnavailable(statusCode: 500, body: "model overloaded"))

        let zhMsg = CoachTransportRunner.friendlyHTTPMessage(404, "{\"error\":\"model not found\"}", isChinese: true)
        XCTAssertEqual(zhMsg, "这个模型已经停用了，去设置换一个")

        final class DeprecatedModelTransport: CoachTransport {
            var callCount = 0
            func stream(
                system: String,
                history: [CoachTurn],
                web: Bool,
                onEvent: @MainActor @escaping (CoachStreamEvent) -> Void
            ) async throws -> CoachReply {
                callCount += 1
                throw CoachHTTPError(
                    statusCode: 400,
                    body: "{\"error\":{\"message\":\"Model deepseek-chat has been retired\"}}",
                    friendlyMessage: CoachTransportRunner.friendlyHTTPMessage(400, "Model deepseek-chat has been retired", isChinese: true)
                )
            }
        }

        let mock = DeprecatedModelTransport()
        do {
            _ = try await CoachTransportRunner.streamWithFallback(
                transport: mock,
                system: "sys",
                history: [CoachTurn(role: "user", content: "hi")],
                web: true
            ) { _ in }
            XCTFail("应抛出模型停用错误")
        } catch let err as CoachHTTPError {
            XCTAssertTrue(err.isModelUnavailable)
            XCTAssertEqual(err.friendlyMessage, "这个模型已经停用了，去设置换一个")
            XCTAssertEqual(mock.callCount, 1, "模型停用 400 不应静默重试离线模式")
        } catch {
            XCTFail("意外错误类型: \(error)")
        }
    }

    // MARK: - 3. 系统提示第一段有当前日期与星期，换算表在跨月、跨年、周一/周日均准确

    func testDateContextAndSystemPromptDateTableAcrossBoundaries() {
        // (a) 周一 2026-12-21
        let mon = CoachDateContext.makeFromDay("2026-12-21", timeHHmm: "23:46", timeZoneID: "Asia/Taipei")
        XCTAssertEqual(mon.weekdayZh, "周一")
        XCTAssertEqual(mon.yesterday, "2026-12-20")
        XCTAssertEqual(mon.thisWeekStart, "2026-12-21")
        XCTAssertEqual(mon.thisWeekEnd, "2026-12-27")
        XCTAssertEqual(mon.lastWeekStart, "2026-12-14")
        XCTAssertEqual(mon.lastWeekEnd, "2026-12-20")
        XCTAssertEqual(mon.thisMonthStart, "2026-12-01")
        XCTAssertEqual(mon.lastMonthStart, "2026-11-01")
        XCTAssertEqual(mon.lastMonthEnd, "2026-11-30")
        XCTAssertEqual(mon.last30Start, "2026-11-22")

        // (b) 周日 2026-12-27（仍属于 12/21–12/27 这一周）
        let sun = CoachDateContext.makeFromDay("2026-12-27", timeHHmm: "09:10", timeZoneID: "Asia/Shanghai")
        XCTAssertEqual(sun.weekdayZh, "周日")
        XCTAssertEqual(sun.thisWeekStart, "2026-12-21")
        XCTAssertEqual(sun.thisWeekEnd, "2026-12-27")
        XCTAssertEqual(sun.lastWeekStart, "2026-12-14")
        XCTAssertEqual(sun.lastWeekEnd, "2026-12-20")

        // (c) 跨年 2027-01-01（周五）
        let newYear = CoachDateContext.makeFromDay("2027-01-01", timeHHmm: "08:00", timeZoneID: "Asia/Taipei")
        XCTAssertEqual(newYear.weekdayZh, "周五")
        XCTAssertEqual(newYear.yesterday, "2026-12-31")
        XCTAssertEqual(newYear.thisWeekStart, "2026-12-28")
        XCTAssertEqual(newYear.thisWeekEnd, "2027-01-03")
        XCTAssertEqual(newYear.lastWeekStart, "2026-12-21")
        XCTAssertEqual(newYear.lastWeekEnd, "2026-12-27")
        XCTAssertEqual(newYear.thisMonthStart, "2027-01-01")
        XCTAssertEqual(newYear.lastMonthStart, "2026-12-01")
        XCTAssertEqual(newYear.lastMonthEnd, "2026-12-31")
        XCTAssertEqual(newYear.last30Start, "2026-12-03")

        // (d) 跨月（2026-03-01，平年二月 28 天）
        let mar1 = CoachDateContext.makeFromDay("2026-03-01")
        XCTAssertEqual(mar1.yesterday, "2026-02-28")
        XCTAssertEqual(mar1.lastMonthStart, "2026-02-01")
        XCTAssertEqual(mar1.lastMonthEnd, "2026-02-28")

        // (e) 系统提示第一段带日期与星期
        var cal = Calendar(identifier: .gregorian)
        let tz = TimeZone(identifier: "Asia/Taipei")!
        cal.timeZone = tz
        let dt = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9, minute: 30))!
        let prompt = CoachClient.systemPrompt(profile: [], hits: [], now: dt, timeZone: tz)
        let firstParagraph = prompt.components(separatedBy: "\n\n").first ?? ""
        XCTAssertTrue(firstParagraph.contains("2027-01-01"))
        XCTAssertTrue(firstParagraph.contains("周五"))
        XCTAssertTrue(firstParagraph.contains("Asia/Taipei"))
        XCTAssertTrue(firstParagraph.contains("昨天=2026-12-31"))
    }

    // MARK: - 5. 预查：分享开关关闭时不预查；最多 3 个；没找到时隐藏消息写「没有找到」

    @MainActor
    func testPreQueryRespectsPrivacyCapsAtThreeAndMarksNotFound() {
        let store = Store()
        let origWorkouts = store.workouts
        let origMeals = store.mealLog
        defer {
            store.workouts = origWorkouts
            store.mealLog = origMeals
        }
        store.workouts = []
        store.mealLog = []

        // (a) 关掉训练与饮食分享 → 预查列表为空
        let blockedIntent = CoachIntent.detect(
            "上周练了几次腿？昨天吃了多少蛋白？",
            today: "2026-12-21",
            store: store,
            enabledGroups: [],
            allowDiet: true
        )
        XCTAssertTrue(blockedIntent.queries.isEmpty, "分享开关全关时不应生成任何预查")

        // (b) 问多个动作 → 最多 3 个预查
        let multiIntent = CoachIntent.detect(
            "卧推、深蹲、硬拉、引体向上最近进步咋样",
            today: "2026-12-21",
            store: store,
            enabledGroups: Set(CoachShareGroup.allCases),
            allowDiet: true
        )
        XCTAssertLessThanOrEqual(multiIntent.queries.count, 3)
        XCTAssertEqual(multiIntent.queries.count, 3)

        // (c) 查一个从未练过的动作 → 隐藏消息明确写「没有找到」
        let emptyIntent = CoachIntent.detect(
            "卧推咋还不涨",
            today: "2026-12-21",
            store: store,
            enabledGroups: Set(CoachShareGroup.allCases),
            allowDiet: true
        )
        var statuses: [String] = []
        let pre = CoachIntent.runPreQueries(
            for: emptyIntent,
            store: store,
            today: "2026-12-21",
            enabledGroups: Set(CoachShareGroup.allCases),
            allowDiet: true,
            isChinese: true
        ) { statuses.append($0) }
        XCTAssertFalse(statuses.isEmpty, "预查期间应触发状态提示")
        XCTAssertNotNil(pre.hiddenMessage)
        XCTAssertTrue(pre.hiddenMessage!.contains("【App 已经帮你查好的数据"))
        XCTAssertTrue(pre.hiddenMessage!.contains("没有找到"), "无记录时隐藏消息必须写「没有找到」，实际：\(pre.hiddenMessage ?? "")")
    }

    // MARK: - 6. 系统提示精简：无模式切换、diet 关时不列饮食动作、不含快照/检索时 < 2500 字

    func testSystemPromptStreamlinedNoManualModeAndRespectsDietFlag() {
        let promptWithDiet = CoachClient.systemPrompt(
            mode: .coach,
            profile: [],
            hits: [],
            webEnabled: true,
            intent: nil,
            allowDiet: true,
            includeCoachChat: true
        )
        XCTAssertFalse(promptWithDiet.contains("【模式："), "系统提示不应再出现手动模式切换")
        XCTAssertFalse(promptWithDiet.contains("1v1 动作问诊"))
        XCTAssertFalse(promptWithDiet.contains("计划与容量审计"))
        XCTAssertTrue(promptWithDiet.contains("log_meal"))
        XCTAssertLessThan(promptWithDiet.count, 2500, "不含快照与检索结果时系统提示应 < 2500 字，当前 \(promptWithDiet.count)")

        let promptNoDiet = CoachClient.systemPrompt(
            mode: .plan,
            profile: [],
            hits: [],
            webEnabled: false,
            intent: nil,
            allowDiet: false,
            includeCoachChat: true
        )
        XCTAssertFalse(promptNoDiet.contains("log_meal"))
        XCTAssertFalse(promptNoDiet.contains("set_diet_goal"))
        XCTAssertFalse(promptNoDiet.contains("diet_log"))
        XCTAssertFalse(promptNoDiet.contains("food_search"))
        XCTAssertFalse(promptNoDiet.contains("diet_plan"))
        XCTAssertLessThan(promptNoDiet.count, 2500)
    }

    // MARK: - 7. DeepSeek 请求体：复杂问题不带 thinking: disabled，闲聊带；联网同样；思考内容隐藏

    func testDeepSeekThinkingToggleAndReasoningContentHidden() throws {
        let cfg = CoachConfig(
            provider: .deepseek,
            baseURL: CoachProvider.deepseek.baseURL,
            model: "deepseek-flash",
            apiKey: "sk-test"
        )
        let history = [CoachTurn(role: "user", content: "测试")]

        // 复杂问题（不联网）→ 不带 thinking: disabled
        let (_, complexOff) = try DeepSeekTransport.buildRequest(config: cfg, system: "sys", history: history, web: false, thinking: true, temperature: 0.3)
        XCTAssertNil(complexOff["thinking"], "复杂问题不应关闭思考")

        // 复杂问题（联网）→ 不带 thinking: disabled，同时带 tools
        let (_, complexWeb) = try DeepSeekTransport.buildRequest(config: cfg, system: "sys", history: history, web: true, thinking: true, temperature: 0.5)
        XCTAssertNil(complexWeb["thinking"], "复杂问题联网时也不应强制关闭思考")
        XCTAssertNotNil(complexWeb["tools"])

        // 闲聊（不联网）→ 带 thinking: disabled
        let (_, chatOff) = try DeepSeekTransport.buildRequest(config: cfg, system: "sys", history: history, web: false, thinking: false, temperature: 0.7)
        XCTAssertEqual((chatOff["thinking"] as? [String: String])?["type"], "disabled")
        XCTAssertEqual(chatOff["temperature"] as? Double, 0.7)

        // 闲聊（联网）→ 带 thinking: disabled
        let (_, chatWeb) = try DeepSeekTransport.buildRequest(config: cfg, system: "sys", history: history, web: true, thinking: false, temperature: 0.7)
        XCTAssertEqual((chatWeb["thinking"] as? [String: String])?["type"], "disabled")

        // SSE 中的 reasoning_content 不进入正文，只发 .thinking 事件
        let sse = """
        data: {"choices":[{"index":0,"delta":{"reasoning_content":"先算一下最近4周卧推1RM趋势..."}}]}

        data: {"choices":[{"index":0,"delta":{"reasoning_content":"大概停在100kg。"}}]}

        data: {"choices":[{"index":0,"delta":{"content":"你卧推卡在 100kg 三周了。"}}]}

        data: [DONE]
        """
        var parser = DeepSeekSSEParser()
        let events = parser.feedSSE(sse)
        let reply = parser.finalize()
        XCTAssertEqual(events.filter { $0 == .thinking }.count, 1)
        XCTAssertEqual(reply.text, "你卧推卡在 100kg 三周了。", "思考内容绝不能混入正文")
        XCTAssertFalse(reply.text.contains("先算一下"))
    }

    // MARK: - 8. 历史裁剪：30 条 / 6000 字上限，从最旧开始砍 + 多轮延续

    func testHistoryTrimming30TurnsAnd6000CharsCap() {
        // (a) 40 条短消息 → 截成最近 30 条
        let shortTurns = (1...40).map { CoachTurn(role: $0 % 2 == 1 ? "user" : "assistant", content: "消息\($0)") }
        let trimmedCount = CoachThreadStore.trimTurns(shortTurns)
        XCTAssertEqual(trimmedCount.count, 30)
        XCTAssertEqual(trimmedCount.first?.content, "消息11")
        XCTAssertEqual(trimmedCount.last?.content, "消息40")

        // (b) 15 条每条 600 字（共 9000 字）→ 从最旧的开始砍到总字数 ≤ 6000（最多保留最新 10 条）
        let longChunk = String(repeating: "练", count: 600)
        let longTurns = (1...15).map { CoachTurn(role: "user", content: "\($0)-" + String(longChunk.dropFirst(2))) }
        let trimmedChars = CoachThreadStore.trimTurns(longTurns)
        let totalChars = trimmedChars.reduce(0) { $0 + $1.content.count }
        XCTAssertLessThanOrEqual(totalChars, 6000)
        XCTAssertEqual(trimmedChars.count, 10)
        XCTAssertTrue(trimmedChars.first!.content.hasPrefix("6-"), "应从最旧的开始裁剪")
        XCTAssertTrue(trimmedChars.last!.content.hasPrefix("15-"))
    }
}
