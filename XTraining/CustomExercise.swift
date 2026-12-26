import SwiftUI
import UIKit

/// 自己新建的动作：名字、部位、器械、要领，加一段 10 秒以内的视频。只存在这台手机上
struct CustomExercise: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var part: String
    var equip = ""
    var cues: [String] = []
    var hasVideo = false
    var hasCover = false
    var createdAt = Date()

    /// 当成动作库里的动作来显示
    var libEx: LibEx {
        let kinds = EquipKind.allCases.filter { $0.stored == equip }
        let shown = kinds.first?.title ?? equip
        return LibEx(name: name, enName: name, part: part, assist: [], equip: equip, enEquip: shown,
                     steps: cues, enSteps: cues, tips: [], enTips: [])
    }
}

enum CustomExerciseStore {
    static let maxVideoSeconds: Double = 10
    static let storageKey = "xt.customExercises"

    private(set) static var all: [CustomExercise] = {
        UserDefaults.standard.data(forKey: storageKey).flatMap { try? JSONDecoder().decode([CustomExercise].self, from: $0) } ?? []
    }()

    private static let covers = NSCache<NSString, UIImage>()

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("custom-exercises", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func find(_ name: String) -> CustomExercise? {
        guard !all.isEmpty else { return nil }
        let k = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.first { $0.name.lowercased() == k }
    }

    static func videoFile(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).mp4") }
    static func coverFile(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).jpg") }

    static func videoURL(for name: String) -> URL? {
        guard let x = find(name), x.hasVideo else { return nil }
        let u = videoFile(x.id)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    static func poster(for name: String) -> UIImage? {
        guard let x = find(name), x.hasCover else { return nil }
        let key = x.id.uuidString as NSString
        if let img = covers.object(forKey: key) { return img }
        guard let img = UIImage(contentsOfFile: coverFile(x.id).path) else { return nil }
        covers.setObject(img, forKey: key)
        return img
    }

    /// 视频先由新建页压好放在临时目录，这里搬进来；封面存成 jpg
    @MainActor
    static func save(_ item: CustomExercise, video: URL?, cover: UIImage?) throws {
        var x = item
        if let video {
            let dst = videoFile(x.id)
            if FileManager.default.fileExists(atPath: dst.path) { try FileManager.default.removeItem(at: dst) }
            try FileManager.default.moveItem(at: video, to: dst)
            x.hasVideo = true
        }
        if let cover, let data = cover.jpegData(compressionQuality: 0.85) {
            try data.write(to: coverFile(x.id), options: .atomic)
            x.hasCover = true
            covers.removeObject(forKey: x.id.uuidString as NSString)
        }
        if let i = all.firstIndex(where: { $0.id == x.id }) { all[i] = x } else { all.append(x) }
        persist()
    }

    @MainActor
    static func delete(_ id: UUID) {
        all.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: videoFile(id))
        try? FileManager.default.removeItem(at: coverFile(id))
        covers.removeObject(forKey: id.uuidString as NSString)
        persist()
    }

    /// 换成动作库动作时先只拿掉条目，视频和封面留着给撤销用；之后由 sweep 清掉
    @MainActor
    static func detach(_ id: UUID) {
        all.removeAll { $0.id == id }
        persist()
    }

    @MainActor
    static func attach(_ x: CustomExercise) {
        guard !all.contains(where: { $0.id == x.id }) else { return }
        all.append(x)
        persist()
    }

    /// 清掉已经没有对应动作的视频和封面
    @MainActor
    static func sweep() {
        let keep = Set(all.map(\.id.uuidString))
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for f in files where !keep.contains(f.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    /// 清空数据时用
    @MainActor
    static func wipe() {
        all = []
        covers.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
        persist()
    }

    private static func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: storageKey)
    }
}
