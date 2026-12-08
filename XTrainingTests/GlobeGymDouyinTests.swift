import XCTest
@testable import XTraining

// 首页「打卡地球」横条副标题 + 健身房抖音主页解码与粉丝数格式化
final class GlobeGymDouyinTests: XCTestCase {
    func testGymInfoDecodesLegacyJSONWithoutDouyinFields() throws {
        let json = """
        {
          "id": "g1",
          "name": "铁馆健身（望京店）",
          "city": "北京",
          "lat": 39.99,
          "lon": 116.47,
          "by": "阿强",
          "uid": "u1",
          "total": 126,
          "checkins": 240,
          "week": 5,
          "month": 18,
          "top": ["胸", "背"],
          "cover": null,
          "photos": [],
          "pending": [],
          "recent": []
        }
        """
        let g = try JSONDecoder().decode(GymInfo.self, from: Data(json.utf8))
        XCTAssertEqual(g.id, "g1")
        XCTAssertEqual(g.name, "铁馆健身（望京店）")
        XCTAssertNil(g.dy)
        XCTAssertNil(g.dyu)
        XCTAssertNil(g.dyuid)
        XCTAssertNil(g.dyn)
        XCTAssertNil(g.dya)
        XCTAssertNil(g.dyf)
    }

    func testGymInfoDecodesWithDouyinFields() throws {
        let json = """
        {
          "id": "g2",
          "name": "铁馆训练营",
          "city": "大理",
          "lat": 25.61,
          "lon": 100.23,
          "by": "阿强",
          "uid": "u2",
          "total": 88,
          "checkins": 150,
          "week": 12,
          "month": 35,
          "top": ["背"],
          "cover": "https://api.linshan.cloud/api/img?id=1",
          "photos": [],
          "pending": [],
          "recent": [],
          "dy": "https://v.douyin.com/abc123/",
          "dyu": "MS4wLjABAAAAxyz",
          "dyuid": "2742641269176064",
          "dyn": "铁馆Gym",
          "dya": "https://p3.douyinpic.com/avatar.jpg",
          "dyf": 12000
        }
        """
        let g = try JSONDecoder().decode(GymInfo.self, from: Data(json.utf8))
        XCTAssertEqual(g.dy, "https://v.douyin.com/abc123/")
        XCTAssertEqual(g.dyu, "MS4wLjABAAAAxyz")
        XCTAssertEqual(g.dyuid, "2742641269176064")
        XCTAssertEqual(g.dyn, "铁馆Gym")
        XCTAssertEqual(g.dya, "https://p3.douyinpic.com/avatar.jpg")
        XCTAssertEqual(g.dyf, 12000)
    }

    func testGlobeHomeCardSubtitleRules() {
        // 1. 还没拉到 world
        XCTAssertEqual(
            GlobeHomeCard.subtitle(world: nil, hasLastGym: false, myGymWeek: 0),
            String(localized: "See where others train")
        )
        XCTAssertEqual(
            GlobeHomeCard.subtitle(world: nil, hasLastGym: true, myGymWeek: 5),
            String(localized: "See where others train")
        )

        let world = GymWorld(t: 1, weekPeople: 23, weekGyms: 6, monthPeople: 40, monthGyms: 9, allPeople: 100, gyms: [])

        // 2. 没选过健身房
        XCTAssertEqual(
            GlobeHomeCard.subtitle(world: world, hasLastGym: false, myGymWeek: 0),
            String(localized: "\(23) checked in this week · Explore")
        )

        // 3. 有数据且有常去健身房
        XCTAssertEqual(
            GlobeHomeCard.subtitle(world: world, hasLastGym: true, myGymWeek: 5),
            String(localized: "\(23) checked in this week · \(5) at my gym")
        )
    }

    func testDouyinFollowerFormattingAndSubtitle() {
        XCTAssertEqual(GymDouyinCard.formatFollowers(0), "0")
        XCTAssertEqual(GymDouyinCard.formatFollowers(999), "999")
        XCTAssertEqual(GymDouyinCard.formatFollowers(9999), "9999")
        XCTAssertEqual(GymDouyinCard.formatFollowers(10000), "1.0 万")
        XCTAssertEqual(GymDouyinCard.formatFollowers(12000), "1.2 万")

        XCTAssertEqual(GymDouyinCard.subtitle(dyn: nil, dyf: nil), "点开看看")
        XCTAssertEqual(GymDouyinCard.subtitle(dyn: "  ", dyf: 12000), "点开看看")
        XCTAssertEqual(GymDouyinCard.subtitle(dyn: "铁馆健身望京", dyf: 12000), "@铁馆健身望京 · 1.2 万 粉丝")
        XCTAssertEqual(GymDouyinCard.subtitle(dyn: "@铁馆健身望京", dyf: 999), "@铁馆健身望京 · 999 粉丝")
        XCTAssertEqual(GymDouyinCard.subtitle(dyn: "铁馆健身望京", dyf: nil), "@铁馆健身望京")
    }

    func testFriendsTodayCardRecentPeopleCarryGymIDAndFilterBlocked() {
        let now: Double = 1_700_000_000
        let gymA = GymInfo(
            id: "gym-alpha",
            name: "Alpha Iron",
            city: "北京",
            lat: 39.9,
            lon: 116.4,
            by: "Kai",
            uid: "u1",
            total: 10,
            checkins: 20,
            week: 4,
            month: 9,
            top: ["胸"],
            cover: nil,
            photos: [],
            pending: [],
            recent: [
                GymPerson(uid: "u-blocked", nick: "BlockedGuy", parts: ["腿"], t: now - 300),
                GymPerson(uid: "u-kai", nick: "Kai", parts: ["胸"], t: now - 600),
            ]
        )
        let gymB = GymInfo(
            id: "gym-beta",
            name: "Beta Barbell",
            city: "上海",
            lat: 31.2,
            lon: 121.4,
            by: "Mia",
            uid: "u2",
            total: 8,
            checkins: 15,
            week: 3,
            month: 7,
            top: ["背"],
            cover: nil,
            photos: [],
            pending: [],
            recent: [
                GymPerson(uid: "u-mia", nick: "Mia", parts: ["背"], t: now - 1200),
            ]
        )
        let world = GymWorld(
            t: now,
            weekPeople: 7,
            weekGyms: 2,
            monthPeople: 16,
            monthGyms: 2,
            allPeople: 18,
            gyms: [gymA, gymB]
        )

        let rows = FriendsTodayCard.buildRecentPeople(world: world, now: now) { uid in
            uid == "u-blocked"
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertFalse(rows.contains { $0.id == "u-blocked" })
        XCTAssertEqual(rows[0].id, "u-kai")
        XCTAssertEqual(rows[0].gymID, "gym-alpha")
        XCTAssertEqual(rows[1].id, "u-mia")
        XCTAssertEqual(rows[1].gymID, "gym-beta")
    }
}
