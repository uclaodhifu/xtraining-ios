import Foundation
import ImageIO
import SwiftUI
import UIKit

/// 食物照片本地存储（Application Support/FoodPhotos/），仅存本机，不上传、不进 CloudSync
final class FoodPhotoStore: @unchecked Sendable {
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
        thumbCache.countLimit = 240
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

    private func thumbKey(for file: String, pixelSize: CGFloat) -> NSString {
        let safe = URL(fileURLWithPath: file).lastPathComponent
        let px = max(1, Int(pixelSize.rounded()))
        return "\(safe)@\(px)" as NSString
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
            thumbCache.removeAllObjects()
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
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        if let img = Self.downsampleFromURL(url, maxPixel: maxLongEdge) {
            cache.setObject(img, forKey: key)
            return img
        }
        return nil
    }

    /// 仅查内存缓存，绝不触碰磁盘与解码（用于 SwiftUI 首帧同步命中零闪烁）
    func cachedThumbnail(_ file: String?, pixelSize: CGFloat = 132) -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        return thumbCache.object(forKey: thumbKey(for: file, pixelSize: pixelSize))
    }

    /// 后台异步通过 ImageIO 直接解出指定像素缩略图并缓存（不在主线程解图）
    func thumbnail(_ file: String?, pixelSize: CGFloat = 132) async -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let key = thumbKey(for: file, pixelSize: pixelSize)
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }
        let url = fileURL(for: file)
        let store = self
        return await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: url.path),
                  let thumb = Self.downsampleFromURL(url, maxPixel: pixelSize) else {
                return nil
            }
            store.thumbCache.setObject(thumb, forKey: key)
            return thumb
        }.value
    }

    /// 兼容旧同步调用：直接走 ImageIO 按像素缩略图解码（不再先解原图再重绘）
    func loadThumbnail(_ file: String?, pixelSize: CGFloat = 132) -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let key = thumbKey(for: file, pixelSize: pixelSize)
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }
        let url = fileURL(for: file)
        guard FileManager.default.fileExists(atPath: url.path),
              let thumb = Self.downsampleFromURL(url, maxPixel: pixelSize) else {
            return nil
        }
        thumbCache.setObject(thumb, forKey: key)
        return thumb
    }

    /// 删除指定照片文件并清除缓存
    func delete(_ file: String?) {
        guard let file, !file.isEmpty else { return }
        let safe = URL(fileURLWithPath: file).lastPathComponent
        cache.removeObject(forKey: safe as NSString)
        thumbCache.removeAllObjects()
        let url = fileURL(for: safe)
        try? FileManager.default.removeItem(at: url)
    }

    /// 清空全部本机食物照片目录（随 Store.eraseAllLocalData 调用）
    func clearAll() {
        cache.removeAllObjects()
        thumbCache.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }

    /// 使用 ImageIO 从文件直接解码并降采样缩略图（kCGImageSourceShouldCacheImmediately = true，零中间全图拷贝）
    static func downsampleFromURL(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        let px = max(1, Int(maxPixel.rounded()))
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: px,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    /// 使用 ImageIO 从内存 Data 后台解码（供 PhotosPicker / 选图回调避免主线程 UIImage(data:)）
    static func decodeImage(from data: Data, maxPixel: CGFloat = 1600) -> UIImage? {
        let px = max(1, Int(maxPixel.rounded()))
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: px,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cg)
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

/// 异步食物照片缩略图视图：内存缓存命中时首帧同步显示不闪烁，未命中时先显示占位并在后台 ImageIO 解码后 0.15s 淡入
struct AsyncThumb<Placeholder: View>: View {
    @Environment(\.displayScale) private var displayScale
    let file: String?
    let pointSize: CGFloat
    let cornerRadius: CGFloat
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage? = nil
    @State private var loadedKey: String = ""

    private var targetPixelSize: CGFloat {
        max(64, (pointSize * max(displayScale, 2)).rounded())
    }

    private var taskKey: String {
        "\(file ?? "")@\(Int(targetPixelSize))"
    }

    var body: some View {
        let cached = FoodPhotoStore.shared.cachedThumbnail(file, pixelSize: targetPixelSize)
        let displayImg = cached ?? (loadedKey == taskKey ? loadedImage : nil)

        ZStack {
            if let img = displayImg {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .frame(width: pointSize, height: pointSize)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: taskKey) {
            guard let file, !file.isEmpty else {
                loadedImage = nil
                loadedKey = taskKey
                return
            }
            if FoodPhotoStore.shared.cachedThumbnail(file, pixelSize: targetPixelSize) != nil {
                return
            }
            let img = await FoodPhotoStore.shared.thumbnail(file, pixelSize: targetPixelSize)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.15)) {
                loadedImage = img
                loadedKey = taskKey
            }
        }
    }
}
