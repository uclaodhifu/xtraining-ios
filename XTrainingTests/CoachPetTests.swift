import XCTest
@testable import XTraining

// 可交互像素大队长：吸附计算、随机不重复动作、8 秒空闲趴下、新状态与 HTML 钩子
final class CoachPetTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 390, height: 800)
    private let petSize = CGSize(width: 72, height: 72)

    func testSnapLeadingAndTrailing() {
        let minY: CGFloat = 60
        let maxY: CGFloat = 700

        let left = PetLogic.snap(point: CGPoint(x: 110, y: 380), petSize: petSize, bounds: bounds, minY: minY, maxY: maxY)
        XCTAssertTrue(left.leading)
        XCTAssertGreaterThanOrEqual(left.yRatio, 0)
        XCTAssertLessThanOrEqual(left.yRatio, 1)
        XCTAssertEqual(left.yRatio, 0.5, accuracy: 0.001)

        let right = PetLogic.snap(point: CGPoint(x: 290, y: 380), petSize: petSize, bounds: bounds, minY: minY, maxY: maxY)
        XCTAssertFalse(right.leading)
        XCTAssertGreaterThanOrEqual(right.yRatio, 0)
        XCTAssertLessThanOrEqual(right.yRatio, 1)
        XCTAssertEqual(right.yRatio, 0.5, accuracy: 0.001)
    }

    func testSnapClampsInsideVerticalBounds() {
        let minY: CGFloat = 60
        let maxY: CGFloat = 700

        // 拖到底栏里 → 被夹回 maxY 以内，yRatio = 1
        let intoBottomBar = PetLogic.snap(point: CGPoint(x: 320, y: 790), petSize: petSize, bounds: bounds, minY: minY, maxY: maxY)
        XCTAssertFalse(intoBottomBar.leading)
        XCTAssertEqual(intoBottomBar.yRatio, 1, accuracy: 0.0001)
        let bottomPos = PetLogic.position(leading: intoBottomBar.leading, yRatio: intoBottomBar.yRatio, petSize: petSize, bounds: bounds, minY: minY, maxY: maxY)
        XCTAssertLessThanOrEqual(bottomPos.y + petSize.height / 2, maxY + 0.001)

        // 拖到导航栏上方 → 被夹回 minY 以下，yRatio = 0
        let intoTopBar = PetLogic.snap(point: CGPoint(x: 40, y: 10), petSize: petSize, bounds: bounds, minY: minY, maxY: maxY)
        XCTAssertTrue(intoTopBar.leading)
        XCTAssertEqual(intoTopBar.yRatio, 0, accuracy: 0.0001)
        let topPos = PetLogic.position(leading: intoTopBar.leading, yRatio: intoTopBar.yRatio, petSize: petSize, bounds: bounds, minY: minY, maxY: maxY)
        XCTAssertGreaterThanOrEqual(topPos.y - petSize.height / 2, minY - 0.001)
    }

    func testPositionEncodeDecodeRoundTrip() {
        let encoded = PetLogic.encodePos(leading: true, yRatio: 0.375)
        let decoded = PetLogic.decodePos(encoded)
        XCTAssertTrue(decoded.leading)
        XCTAssertEqual(decoded.yRatio, 0.375, accuracy: 0.001)

        let fallback = PetLogic.decodePos("")
        XCTAssertFalse(fallback.leading)
        XCTAssertEqual(fallback.yRatio, 1, accuracy: 0.0001)
    }

    func testNextActionNeverRepeatsOver100Loops() {
        let allowed: Set<PetState> = [.lifting, .flexing, .jumping]
        var last: PetState? = nil
        for i in 0..<100 {
            let r = Double((i * 37) % 100) / 100.0
            let next = PetLogic.nextAction(after: last, random: r)
            XCTAssertTrue(allowed.contains(next), "动作必须是 lifting/flexing/jumping 之一")
            XCTAssertNotEqual(next, last, "连续两次点击动作不能重复")
            last = next
        }
        // 边界值不越界
        XCTAssertTrue(allowed.contains(PetLogic.nextAction(after: .lifting, random: 0)))
        XCTAssertTrue(allowed.contains(PetLogic.nextAction(after: .lifting, random: 1)))
        XCTAssertTrue(allowed.contains(PetLogic.nextAction(after: .lifting, random: -0.5)))
    }

    func testShouldLieThreshold() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(PetLogic.shouldLie(lastActivity: base, now: base.addingTimeInterval(7.9)))
        XCTAssertTrue(PetLogic.shouldLie(lastActivity: base, now: base.addingTimeInterval(8.0)))
        XCTAssertTrue(PetLogic.shouldLie(lastActivity: base, now: base.addingTimeInterval(15.0)))
    }

    func testNewPetStatesAndActionDurations() {
        XCTAssertEqual(PetState(rawValue: "lying"), .lying)
        XCTAssertEqual(PetState(rawValue: "flexing"), .flexing)
        XCTAssertEqual(PetState(rawValue: "jumping"), .jumping)

        XCTAssertEqual(PetLogic.actionDuration[.lifting], 1.6)
        XCTAssertEqual(PetLogic.actionDuration[.flexing], 1.2)
        XCTAssertEqual(PetLogic.actionDuration[.jumping], 1.0)
    }

    func testPetHTMLHooksAndAccessibilityLabel() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "coach-pet", withExtension: "html"), "coach-pet.html 没打进 App")
        let html = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(html.contains("<coach-pet"))
        XCTAssertTrue(html.contains("CoachPetElement"))
        XCTAssertTrue(html.contains("coach-poke"))
        XCTAssertTrue(html.contains("coach-state-change"))
        XCTAssertTrue(html.contains("window.xtFace"))
        XCTAssertTrue(html.contains("data-state=\"lying\""))
        XCTAssertTrue(html.contains("data-state=\"flexing\""))
        XCTAssertTrue(html.contains("data-state=\"jumping\""))
        XCTAssertTrue(html.contains("aria-label=\"大队长\""))
        XCTAssertFalse(html.lowercased().contains("steve"), "coach-pet.html 不应包含 steve")
        XCTAssertFalse(html.lowercased().contains("wolf"), "coach-pet.html 不应包含 wolf")
    }
}
