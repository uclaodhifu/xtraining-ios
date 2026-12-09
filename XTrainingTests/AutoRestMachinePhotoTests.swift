import CoreGraphics
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import XTraining

final class AutoRestMachinePhotoTests: XCTestCase {

    // 1. AutoRest.isComplete：次数空 → false；只填次数 → true；重量 + 次数 → true
    func testAutoRestIsComplete() {
        XCTAssertFalse(AutoRest.isComplete(SetRow(w: "", r: "")))
        XCTAssertFalse(AutoRest.isComplete(SetRow(w: "80", r: "")))
        XCTAssertFalse(AutoRest.isComplete(SetRow(w: "80", r: "   ")))
        XCTAssertTrue(AutoRest.isComplete(SetRow(w: "", r: "12")))
        XCTAssertTrue(AutoRest.isComplete(SetRow(w: "82.5", r: "8")))
        XCTAssertTrue(AutoRest.isComplete(SetRow(w: "80", r: "10+5")))
    }

    // 2. AutoRest.shouldStart：开关关 → false；有氧 → false；id 已在 fired 里 → false；正常 → true
    func testAutoRestShouldStart() {
        let doneSet = SetRow(w: "80", r: "10")
        let emptySet = SetRow(w: "80", r: "")

        XCTAssertFalse(AutoRest.shouldStart(enabled: false, set: doneSet, isCardio: false, fired: []))
        XCTAssertFalse(AutoRest.shouldStart(enabled: true, set: doneSet, isCardio: true, fired: []))
        XCTAssertFalse(AutoRest.shouldStart(enabled: true, set: doneSet, isCardio: false, fired: [doneSet.id]))
        XCTAssertFalse(AutoRest.shouldStart(enabled: true, set: emptySet, isCardio: false, fired: []))
        XCTAssertTrue(AutoRest.shouldStart(enabled: true, set: doneSet, isCardio: false, fired: []))
    }

    // 3. 打开已有训练时，已填完的组全部算已触发；未填完的组与有氧动作不计入
    func testAutoRestInitialFired() {
        let s1 = SetRow(w: "80", r: "10")
        let s2 = SetRow(w: "82.5", r: "8")
        let s3 = SetRow(w: "82.5", r: "")
        let cardioSet = SetRow(min: "20")

        var w = Workout()
        w.exercises = [
            Exercise(name: "卧推", sets: [s1, s2, s3]),
            Exercise(name: "跑步", sets: [cardioSet]),
        ]

        let fired = AutoRest.initialFired(w)
        XCTAssertTrue(fired.contains(s1.id))
        XCTAssertTrue(fired.contains(s2.id))
        XCTAssertFalse(fired.contains(s3.id))
        XCTAssertFalse(fired.contains(cardioSet.id))
        XCTAssertEqual(fired.count, 2)
    }

    // 4. MachineInfo 编解码往返一致；旧版 CloudSync 数据没有 machineInfo 字段也能正常解码得到空字典
    @MainActor
    func testMachineInfoCodableAndLegacyCloudSyncDecoding() throws {
        let now = Date(timeIntervalSince1970: 1_765_324_800)
        let info = MachineInfo(
            name: "坐姿推胸机",
            brand: "ROSEN",
            model: "VERTICAL CHEST",
            photo: "abc.heic",
            confidence: 0.86,
            date: now
        )
        let data = try JSONEncoder().encode(info)
        let decoded = try JSONDecoder().decode(MachineInfo.self, from: data)
        XCTAssertEqual(decoded, info)

        // 旧版 CloudSync.Blob JSON（不含 machineInfo 字段）
        let legacyJSON = """
        {
          "t": 1765324800,
          "workouts": [],
          "weights": [],
          "food": {},
          "restDays": [],
          "doneDays": [],
          "cycle": { "on": false, "steps": [["胸"]], "start": "" },
          "liftCharts": {},
          "follow": [],
          "nickname": "Tester",
          "plateCfg": {},
          "deleted": []
        }
        """
        let blob = try JSONDecoder().decode(CloudSync.Blob.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(blob.machineInfo)
        XCTAssertEqual(blob.machineInfo ?? [:], [:])
    }

    // 5. MachinePhotoStore：4000×3000 含 GPS 原图 → 大图 ≤1600px 且 ≤400KB，缩略图 ≤240px，无 GPS，delete/clearAll 生效
    func testMachinePhotoStoreCompressionMetadataDeleteAndClearAll() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MachinePhotoStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let photoStore = MachinePhotoStore(directory: tempDir)
        let raw4000x3000WithGPS = try makeSolidJPEGWithGPS(width: 4000, height: 3000)

        let id = UUID()
        let savedFile = try XCTUnwrap(photoStore.save(data: raw4000x3000WithGPS, id: id))
        let fullURL = photoStore.fullURL(for: savedFile)
        let thumbURL = photoStore.thumbnailURL(for: savedFile)

        XCTAssertTrue(FileManager.default.fileExists(atPath: fullURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumbURL.path))

        // 大图长边 ≤ 1600px，文件 ≤ 400KB
        let fullSize = try XCTUnwrap(MachinePhotoStore.pixelSize(at: fullURL))
        XCTAssertLessThanOrEqual(max(fullSize.width, fullSize.height), 1600)
        let fullBytes = try Data(contentsOf: fullURL).count
        XCTAssertLessThanOrEqual(fullBytes, 400 * 1024)

        // 缩略图长边 ≤ 240px
        let thumbSize = try XCTUnwrap(MachinePhotoStore.pixelSize(at: thumbURL))
        XCTAssertLessThanOrEqual(max(thumbSize.width, thumbSize.height), 240)

        // 不含 GPS 元数据
        XCTAssertFalse(MachinePhotoStore.hasGPSMetadata(at: fullURL))
        XCTAssertFalse(MachinePhotoStore.hasGPSMetadata(at: thumbURL))

        // delete 删除两份文件
        photoStore.delete(savedFile)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fullURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: thumbURL.path))

        // 再存一张后 clearAll 清掉整个目录
        XCTAssertNotNil(photoStore.save(data: raw4000x3000WithGPS, id: UUID()))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.path))
        photoStore.clearAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.path))
    }

    // 6. Bundle.main 包含 MachineClassifier.mlmodelc，EquipmentClassifierService().isAvailable == true 且 classify 正常返回
    func testMachineClassifierBundledAndClassifiesSolidImage() async throws {
        let modelURL = Bundle.main.url(forResource: "MachineClassifier", withExtension: "mlmodelc")
        XCTAssertNotNil(modelURL, "Bundle.main should contain compiled MachineClassifier.mlmodelc")

        let service = EquipmentClassifierService(bundle: .main)
        XCTAssertTrue(service.isAvailable)

        let cg = try makeSolidCGImage(width: 299, height: 299)
        let preds = await service.classify(cg, orientation: .up)
        XCTAssertLessThanOrEqual(preds.count, 9)
        for idx in 1..<preds.count {
            XCTAssertGreaterThanOrEqual(preds[idx - 1].confidence, preds[idx].confidence)
        }
    }

    // 7. MachineCandidates.top3：不足 3 个返回实际数量；最高 < 0.3 返回空
    func testMachineCandidatesTop3() {
        let two = [
            EquipmentPrediction(label: "蝴蝶机", confidence: 0.20, profile: nil),
            EquipmentPrediction(label: "坐姿推胸", confidence: 0.72, profile: nil),
        ]
        let resTwo = MachineCandidates.top3(two)
        XCTAssertEqual(resTwo.count, 2)
        XCTAssertEqual(resTwo.first?.label, "坐姿推胸")

        let four = [
            EquipmentPrediction(label: "A", confidence: 0.12, profile: nil),
            EquipmentPrediction(label: "B", confidence: 0.55, profile: nil),
            EquipmentPrediction(label: "C", confidence: 0.25, profile: nil),
            EquipmentPrediction(label: "D", confidence: 0.08, profile: nil),
        ]
        let resFour = MachineCandidates.top3(four)
        XCTAssertEqual(resFour.map(\.label), ["B", "C", "A"])

        let low = [
            EquipmentPrediction(label: "史密斯机", confidence: 0.29, profile: nil),
            EquipmentPrediction(label: "卧推架", confidence: 0.18, profile: nil),
        ]
        XCTAssertTrue(MachineCandidates.top3(low).isEmpty)
        XCTAssertTrue(MachineCandidates.top3([]).isEmpty)
    }

    // MARK: - Helpers

    private func makeSolidCGImage(width: Int, height: Int) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "TestImage", code: 1)
        }
        ctx.setFillColor(red: 0.25, green: 0.32, blue: 0.42, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func makeSolidJPEGWithGPS(width: Int, height: Int) throws -> Data {
        let cg = try makeSolidCGImage(width: width, height: height)
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "TestImage", code: 2)
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.8,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 31.2304,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 121.4737,
                kCGImagePropertyGPSLongitudeRef: "E",
            ] as [CFString: Any],
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }
}
