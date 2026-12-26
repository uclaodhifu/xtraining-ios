import XCTest
@testable import XTraining

@MainActor
final class ExerciseLibraryTests: XCTestCase {
    func testLibraryGrewWithoutRenamingTheOriginalForty() {
        let names = Set(ExerciseLib.all.map(\.name))
        XCTAssertEqual(ExerciseLib.builtIn.count, 40)
        XCTAssertTrue(ExerciseLib.builtIn.allSatisfy { names.contains($0.name) }, "原来的名字不能改，历史记录靠它对上")
        XCTAssertEqual(names.count, ExerciseLib.all.count, "动作名不能重复")
        for x in ExerciseLib.all {
            XCTAssertTrue(Parts.strength.contains(x.part), "\(x.name) 的部位不对：\(x.part)")
            XCTAssertFalse(x.steps.isEmpty, "\(x.name) 没有要领")
            XCTAssertEqual(x.steps.count, x.enSteps.count, "\(x.name) 中英文步骤数不一致")
        }
    }

    func testEveryExerciseHasAnimationAndCoverInBothModes() {
        for x in ExerciseLib.all {
            guard let art = ExerciseArtLib.byName[x.name] else { XCTFail("缺素材：\(x.name)"); continue }
            for dark in [false, true] {
                XCTAssertNotNil(ExerciseArtLib.url(art, dark: dark, video: true), "缺视频：\(x.name)")
                XCTAssertNotNil(ExerciseArtLib.poster(art, dark: dark), "缺封面：\(x.name)")
            }
        }
    }

    func testFindIsExactPlusAliases() {
        XCTAssertEqual(ExerciseLib.find(" 卧推 ")?.name, "卧推")
        XCTAssertEqual(ExerciseLib.find("bench press")?.name, "卧推")
        XCTAssertEqual(ExerciseLib.find("平板卧推")?.name, "卧推", "别名也能认")
        XCTAssertNil(ExerciseLib.find("我自己发明的卧推"), "不再用包含匹配，免得认错")
        XCTAssertTrue(ExerciseLib.matches(ExerciseLib.find("卧推")!, "平板"))
    }

    func testEquipKinds() {
        XCTAssertEqual(EquipKind.kinds(of: "杠铃 · 平凳"), [.barbell])
        XCTAssertEqual(EquipKind.kinds(of: "杠铃/哑铃"), [.barbell, .dumbbell])
        XCTAssertEqual(EquipKind.kinds(of: "龙门架"), [.cable])
        XCTAssertEqual(EquipKind.kinds(of: "蝴蝶机"), [.machine])
        XCTAssertEqual(EquipKind.kinds(of: "单杠"), [.bodyweight])
        XCTAssertEqual(EquipKind.kinds(of: "史密斯机"), [.smith])
    }

    func testClipIsAtMostTenSeconds() {
        XCTAssertEqual(CustomVideoClip.range(start: 0, total: 8).length, 8)
        XCTAssertEqual(CustomVideoClip.range(start: 0, total: 25).length, 10)
        XCTAssertEqual(CustomVideoClip.range(start: 22, total: 25).start, 15, "起点太靠后就往前挪，始终截满 10 秒")
        XCTAssertEqual(CustomVideoClip.range(start: -3, total: 25).start, 0)
    }

    func testCustomExerciseWinsOverLibraryAndCanBeDeleted() throws {
        let name = "测试自建动作-\(UUID().uuidString.prefix(6))"
        let x = CustomExercise(name: name, part: "腿", equip: "杠铃", cues: ["停三秒"])
        try CustomExerciseStore.save(x, video: nil, cover: nil)
        XCTAssertEqual(ExerciseLib.find(name)?.part, "腿")
        XCTAssertEqual(ExerciseLib.find(name)?.steps, ["停三秒"])
        CustomExerciseStore.delete(x.id)
        XCTAssertNil(ExerciseLib.find(name))
    }
}
