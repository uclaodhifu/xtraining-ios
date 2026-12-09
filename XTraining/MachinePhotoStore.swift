import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// 器械照片本机存储（Application Support/MachinePhotos/）
/// - 仅存本机，不上传、不进 CloudSync、不进备份 JSON
/// - 保存时通过 ImageIO 直接缩图生成两份文件（大图 ≤1600px HEIC/JPEG ≤400KB，缩略图 ≤240px JPEG）
/// - 写入时不携带 EXIF/GPS 元数据
/// - 列表只读缩略图，并在后台线程解码 + preparingForDisplay，保障滑动流畅
final class MachinePhotoStore {
    static let shared = MachinePhotoStore()

    static let fullMaxPixelSize: Int = 1600
    static let thumbMaxPixelSize: Int = 240
    static let fullTargetMaxBytes: Int = 400 * 1024

    private let directory: URL
    private let thumbCache = NSCache<NSString, UIImage>()
    private let fullCache = NSCache<NSString, UIImage>()

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.directory = appSup.appendingPathComponent("MachinePhotos", isDirectory: true)
        }
        thumbCache.countLimit = 200
        fullCache.countLimit = 24
    }

    var directoryURL: URL { directory }

    private func ensureDirectory() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    func fullURL(for file: String) -> URL {
        let safe = URL(fileURLWithPath: file).lastPathComponent
        return directory.appendingPathComponent(safe)
    }

    static func thumbnailFileName(for fullFile: String) -> String {
        let safe = URL(fileURLWithPath: fullFile).lastPathComponent
        let stem = (safe as NSString).deletingPathExtension
        return "\(stem)_t.jpg"
    }

    func thumbnailURL(for fullFile: String) -> URL {
        directory.appendingPathComponent(Self.thumbnailFileName(for: fullFile))
    }

    func hasPhoto(_ file: String?) -> Bool {
        guard let file, !file.isEmpty else { return false }
        let fm = FileManager.default
        return fm.fileExists(atPath: thumbnailURL(for: file).path)
            || fm.fileExists(atPath: fullURL(for: file).path)
    }

    /// 从原始照片字节流直接按 ImageIO 缩图保存（不把 4000×3000 原图整张解码到内存）
    @discardableResult
    func save(data: Data, id: UUID = UUID()) -> String? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else {
            return nil
        }
        return save(from: source, id: id)
    }

    /// 从 UIImage 保存（同样走 ImageIO 缩图管线并剥离所有元数据）
    @discardableResult
    func save(_ image: UIImage, id: UUID = UUID()) -> String? {
        if let jpeg = image.jpegData(compressionQuality: 0.92),
           let file = save(data: jpeg, id: id) {
            return file
        }
        guard let cg = image.cgImage else { return nil }
        let raw = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(raw, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return save(data: raw as Data, id: id)
    }

    private func save(from source: CGImageSource, id: UUID) -> String? {
        ensureDirectory()

        guard let fullCG = Self.createThumbnail(from: source, maxPixelSize: Self.fullMaxPixelSize),
              let thumbCG = Self.createThumbnail(from: source, maxPixelSize: Self.thumbMaxPixelSize) else {
            return nil
        }

        // 大图：优先 HEIC（质量 0.7），不支持时退回 JPEG（质量 0.75）；超过 400KB 时自动降质量
        let encodedFull: (data: Data, ext: String)? = {
            if let heic = Self.encodeImage(fullCG, type: UTType.heic, qualities: [0.7, 0.55, 0.4], maxBytes: Self.fullTargetMaxBytes) {
                return (heic, "heic")
            }
            if let jpg = Self.encodeImage(fullCG, type: UTType.jpeg, qualities: [0.75, 0.6, 0.45, 0.35], maxBytes: Self.fullTargetMaxBytes) {
                return (jpg, "jpg")
            }
            return nil
        }()

        guard let full = encodedFull,
              let thumbData = Self.encodeImage(thumbCG, type: UTType.jpeg, qualities: [0.7], maxBytes: nil) else {
            return nil
        }

        let fullFileName = "\(id.uuidString).\(full.ext)"
        let fullDest = fullURL(for: fullFileName)
        let thumbDest = thumbnailURL(for: fullFileName)

        do {
            try full.data.write(to: fullDest, options: .atomic)
            try thumbData.write(to: thumbDest, options: .atomic)
            let thumbImg = UIImage(cgImage: thumbCG)
            thumbCache.setObject(thumbImg.preparingForDisplay() ?? thumbImg, forKey: fullFileName as NSString)
            fullCache.removeObject(forKey: fullFileName as NSString)
            return fullFileName
        } catch {
            try? FileManager.default.removeItem(at: fullDest)
            try? FileManager.default.removeItem(at: thumbDest)
            return nil
        }
    }

    /// 同步读取缩略图内存缓存（零磁盘 I/O）
    func cachedThumbnail(_ file: String?) -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let key = URL(fileURLWithPath: file).lastPathComponent as NSString
        return thumbCache.object(forKey: key)
    }

    /// 列表专用：只读缩略图文件，在后台线程解码并 preparingForDisplay
    func loadThumbnailAsync(_ file: String?) async -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let safe = URL(fileURLWithPath: file).lastPathComponent
        let key = safe as NSString
        if let cached = thumbCache.object(forKey: key) {
            return cached
        }
        let thumbURL = thumbnailURL(for: safe)
        let decoded: UIImage? = await Task.detached(priority: .utility) {
            guard FileManager.default.fileExists(atPath: thumbURL.path),
                  let data = try? Data(contentsOf: thumbURL),
                  let img = UIImage(data: data) else {
                return nil
            }
            return img.preparingForDisplay() ?? img
        }.value
        if let decoded {
            thumbCache.setObject(decoded, forKey: key)
        }
        return decoded
    }

    /// 全屏看大图专用：按需异步读取大图文件
    func loadFullAsync(_ file: String?) async -> UIImage? {
        guard let file, !file.isEmpty else { return nil }
        let safe = URL(fileURLWithPath: file).lastPathComponent
        let key = safe as NSString
        if let cached = fullCache.object(forKey: key) {
            return cached
        }
        let url = fullURL(for: safe)
        let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let img = UIImage(data: data) else {
                return nil
            }
            return img.preparingForDisplay() ?? img
        }.value
        if let decoded {
            fullCache.setObject(decoded, forKey: key)
        }
        return decoded
    }

    /// 删除指定照片的大图和缩略图两份文件
    func delete(_ file: String?) {
        guard let file, !file.isEmpty else { return }
        let safe = URL(fileURLWithPath: file).lastPathComponent
        thumbCache.removeObject(forKey: safe as NSString)
        fullCache.removeObject(forKey: safe as NSString)
        let fm = FileManager.default
        try? fm.removeItem(at: fullURL(for: safe))
        try? fm.removeItem(at: thumbnailURL(for: safe))
    }

    /// 清空本机全部器械照片目录（「清空所有数据」时调用）
    func clearAll() {
        thumbCache.removeAllObjects()
        fullCache.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }

    /// ImageIO 原地缩图（不将完整高像素原图解码进内存，同时自动应用 EXIF 方向）
    static func createThumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 编码并剥离所有原图元数据（不包含 GPS / EXIF 字典）
    private static func encodeImage(
        _ cgImage: CGImage,
        type: UTType,
        qualities: [CGFloat],
        maxBytes: Int?
    ) -> Data? {
        var lastGood: Data?
        for q in qualities {
            let out = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else {
                return nil
            }
            let props: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: q,
            ]
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { continue }
            let data = out as Data
            lastGood = data
            if let maxBytes, data.count > maxBytes {
                continue
            }
            return data
        }
        return lastGood
    }

    /// 供测试检查：读取图片文件像素尺寸（不整张解码）
    static func pixelSize(at url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat else {
            return nil
        }
        return CGSize(width: w, height: h)
    }

    /// 供测试检查：图片文件是否含 GPS 元数据
    static func hasGPSMetadata(at url: URL) -> Bool {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            return false
        }
        return props[kCGImagePropertyGPSDictionary] != nil
    }
}
