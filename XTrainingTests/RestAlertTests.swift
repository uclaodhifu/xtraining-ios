import AVFoundation
import XCTest
@testable import XTraining

@MainActor
final class RestAlertTests: XCTestCase {
    func testShouldSound() {
        XCTAssertFalse(RestAlert.shouldSound(mode: .off, headphones: true))
        XCTAssertTrue(RestAlert.shouldSound(mode: .headphones, headphones: true))
        XCTAssertFalse(RestAlert.shouldSound(mode: .headphones, headphones: false))
        XCTAssertTrue(RestAlert.shouldSound(mode: .always, headphones: false))
    }

    func testHeadphonePorts() {
        XCTAssertTrue(RestAlert.isHeadphones([.bluetoothA2DP]))
        XCTAssertTrue(RestAlert.isHeadphones([.headphones]))
        XCTAssertFalse(RestAlert.isHeadphones([.builtInSpeaker]))
        XCTAssertFalse(RestAlert.isHeadphones([]))
    }

    func testSpeechTextChinese() {
        let t = RestAlert.speechText(exercise: "卧推", nextWeight: "60 kg", nextReps: 8, isChinese: true)
        XCTAssertEqual(t, "休息结束，下一组 卧推 60 公斤 8 次")
        XCTAssertEqual(RestAlert.speechText(exercise: "", nextWeight: nil, nextReps: nil, isChinese: true), "休息结束，下一组")
    }

    func testSpeechTextEnglish() {
        let t = RestAlert.speechText(exercise: "Bench Press", nextWeight: "135 lb", nextReps: 5, isChinese: false)
        XCTAssertEqual(t, "Rest is over. Next set, Bench Press, 135 pounds, 5 reps")
    }

    func testDefaults() {
        UserDefaults.standard.removeObject(forKey: RestAlert.vibrateKey)
        UserDefaults.standard.removeObject(forKey: RestAlert.voiceKey)
        XCTAssertTrue(RestAlert.vibrateOn)
        XCTAssertEqual(RestAlert.voiceMode, .headphones)
    }

    func testGeneratedTonesArePlayable() throws {
        for data in [RestAlert.chimeWAV(), RestAlert.toneWAV(freq: 880, seconds: 0.12, volume: 0.5)] {
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
            let p = try AVAudioPlayer(data: data)
            XCTAssertGreaterThan(p.duration, 0.05)
        }
    }
}
