import XCTest
@testable import XTraining

final class DeviceKeyAndPIDTests: XCTestCase {

    func testDeviceKeyGenerationFormatAndPersistence() {
        let testAccount = "xt.deviceKey.unitTest.\(UUID().uuidString)"
        DeviceKeyStore.delete(account: testAccount)
        defer { DeviceKeyStore.delete(account: testAccount) }

        let first = DeviceKeyStore.current(account: testAccount)
        XCTAssertEqual(first.count, 64, "deviceKey 应为 32 字节的 64 位十六进制字符串")
        XCTAssertTrue(DeviceKeyStore.isValidKey(first), "deviceKey 应满足服务端 32~128 位字母数字校验")
        XCTAssertTrue(first.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "0123456789abcdef").contains($0) })

        let second = DeviceKeyStore.current(account: testAccount)
        XCTAssertEqual(first, second, "首次生成 deviceKey 后，再次读取应返回同一个值")

        let rotated = DeviceKeyStore.regenerate(account: testAccount)
        XCTAssertTrue(DeviceKeyStore.isValidKey(rotated))
        XCTAssertNotEqual(first, rotated, "重新生成后应得到新的 deviceKey")
        XCTAssertEqual(DeviceKeyStore.current(account: testAccount), rotated, "重新生成后的 deviceKey 也应持久可读")
    }

    @MainActor
    func testIsMeMatchesUIDAndPIDAndRejectsEmptyOrOther() {
        let gs = GymStore.shared
        let prevPID = gs.pid
        defer {
            if prevPID.isEmpty {
                gs.clearPID()
            } else {
                gs.updatePID(prevPID)
            }
        }

        gs.clearPID()
        XCTAssertTrue(gs.isMe(gs.uid), "isMe 应匹配当前 uid")
        XCTAssertFalse(gs.isMe(""), "pid 为空时，isMe(\"\") 必须返回 false")
        XCTAssertFalse(gs.isMe("p_otheruser0000000000"))

        let samplePID = "p_0123456789abcdef0123"
        gs.updatePID(samplePID)
        XCTAssertEqual(gs.pid, samplePID)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "xt.pid"), samplePID)
        XCTAssertTrue(gs.isMe(gs.uid), "设置 pid 后仍应匹配原始 uid")
        XCTAssertTrue(gs.isMe(samplePID), "isMe 应匹配服务器返回的 pid")
        XCTAssertFalse(gs.isMe("p_ffffffffffffffffffff"))
        XCTAssertFalse(gs.isMe(""))
    }

    @MainActor
    func testResetIdentityRotatesUIDAndDeviceKeyAndClearsPID() {
        let gs = GymStore.shared
        let oldUID = gs.uid
        let oldKey = gs.deviceKey
        let blockedSample = "legacy-blocked-uid-keep"
        gs.updatePID("p_11112222333344445555")
        gs.blockUser(uid: blockedSample, nick: "OldBlocked")
        defer { gs.unblockUser(blockedSample) }

        gs.resetIdentityAfterDelete()

        XCTAssertNotEqual(gs.uid, oldUID, "重置后应生成新的 uid")
        XCTAssertNotEqual(gs.deviceKey, oldKey, "重置后应同时生成新的 deviceKey")
        XCTAssertTrue(DeviceKeyStore.isValidKey(gs.deviceKey))
        XCTAssertTrue(gs.pid.isEmpty, "重置后应清空 xt.pid")
        XCTAssertNil(UserDefaults.standard.string(forKey: "xt.pid"))
        XCTAssertTrue(gs.isBlocked(blockedSample), "本地已保存的拉黑名单应保留")
    }

    func testRequestsIncludeDeviceKeyHeader() {
        let key = DeviceKeyStore.current()
        XCTAssertTrue(DeviceKeyStore.isValidKey(key))

        let gymReq = GymAPI.req("gyms")
        XCTAssertEqual(gymReq.value(forHTTPHeaderField: "X-App"), "xtraining")
        XCTAssertEqual(gymReq.value(forHTTPHeaderField: "X-Key"), key)

        let bugReq = BugUpload.makeRequest("test report", to: BugUpload.urls[0])
        XCTAssertEqual(bugReq.value(forHTTPHeaderField: "X-App"), "xtraining")
        XCTAssertEqual(bugReq.value(forHTTPHeaderField: "X-Key"), key)
    }
}
