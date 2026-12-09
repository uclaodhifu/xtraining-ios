import Foundation
import UIKit

/// 食物照片本地存储（Application Support/FoodPhotos/），仅存本机，不上传、不进 CloudSync
final class FoodPhotoStore {
    static let shared = FoodPhotoStore()

    private let directory: URL
    private let cache = NSCache<NSString, UIImage>()
    private let thumbCache = NSCache<NSString, UIImage>()
    private let maxLongEdge: CGFloat = 800
    private let jpegQuality: CGFloat = 0.75

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.directory = appSup.appendingPathComponent("FoodPhotos", isDirectory: true)
        }
        cache.countLimit = 80
        thumbCache.countLimit = 200
    }

    var directoryURL: URL { directory }

    private func ensureDirectory() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    func fileURL(for file: String) -> URL {
        let safe = URL(fileURLWithPath: file).lastPathComponent
        return directory.appendingPathComponent(safe)
    }

    /// 缩放至长边 ≤ 800px 并以 JPEG 0.75 保存为 <uuid>.jpg
    @discardableResult
    func save(_ image: UIImage, for id: UUID) -> String? {
        ensureDirectory()
        let resized = Self.downscale(image, maxLongEdge: maxLongEdge)
        guard let data = resized.jpegData(compressionQuality: jpegQuality) else { return nil }
        let fileName = "\(id.uuidString).jpg"
        let url = fileURL(for: fileName)
        do {
            try data.write(to: url, options: .atomic)
            cache.setObject(resized, forKey: fileName as NSString)
            thumbCache.removeObject(forKey: fileName as NSString)
            return fileName
        } catch {
            return nil
        }
    }

    /// 读取原图（带内存缓存）；文件不存在时安全返回 nil 不崩
    func load(_ file: String?) -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let key = URL(fileURLWithPath: file).lastPathComponent as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let url = fileURL(for: file)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let img = UIImage(data: data) else {
            return nil
        }
        cache.setObject(img, forKey: key)
        return img
    }

    /// 列表缩略图读取（带独立缓存，保证滚动流畅）
    func loadThumbnail(_ file: String?, pixelSize: CGFloat = 132) -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let key = URL(fileURLWithPath: file).lastPathComponent as NSString
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }
        guard let full = load(file) else { return nil }
        let thumb = Self.downscale(full, maxLongEdge: pixelSize)
        thumbCache.setObject(thumb, forKey: key)
        return thumb
    }

    /// 删除指定照片文件并清除缓存
    func delete(_ file: String?) {
        guard let file, !file.isEmpty else { return }
        let safe = URL(fileURLWithPath: file).lastPathComponent
        cache.removeObject(forKey: safe as NSString)
        thumbCache.removeObject(forKey: safe as NSString)
        let url = fileURL(for: safe)
        try? FileManager.default.removeItem(at: url)
    }

    /// 清空全部本机食物照片目录（随 Store.eraseAllLocalData 调用）
    func clearAll() {
        cache.removeAllObjects()
        thumbCache.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }

    /// 将图片像素尺寸等比缩放到长边 ≤ maxLongEdge（scale = 1，确保输出像素精确可控）
    static func downscale(_ image: UIImage, maxLongEdge: CGFloat) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        guard pixelW > 0, pixelH > 0 else { return image }
        let longEdge = max(pixelW, pixelH)
        let targetSize: CGSize
        if longEdge <= maxLongEdge {
            targetSize = CGSize(width: pixelW.rounded(), height: pixelH.rounded())
        } else {
            let ratio = maxLongEdge / longEdge
            targetSize = CGSize(
                width: max(1, (pixelW * ratio).rounded()),
                height: max(1, (pixelH * ratio).rounded())
            )
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
