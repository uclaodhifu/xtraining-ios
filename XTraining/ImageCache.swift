import SwiftUI
import UIKit
import ImageIO

/// 图片降采样解码缓存 + 网络图内存/磁盘缓存，避免在 SwiftUI body 里反复 UIImage(data:) 或滑回重载闪烁
final class ImageCache {
    static let shared = ImageCache()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 160
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private let urlSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024,
            diskPath: "xt-image-cache"
        )
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()

    private init() {}

    private func storageKey(_ key: String, maxPixel: CGFloat) -> NSString {
        let px = max(1, Int(maxPixel.rounded()))
        return "\(key)@\(px)" as NSString
    }

    func cachedImage(key: String, maxPixel: CGFloat) -> UIImage? {
        memoryCache.object(forKey: storageKey(key, maxPixel: maxPixel))
    }

    /// 用 ImageIO 按显示像素降采样解码并写入 NSCache；key 推荐传 "\(id)-\(data.count)"
    func image(for data: Data, key: String, maxPixel: CGFloat) -> UIImage? {
        guard !data.isEmpty else { return nil }
        let sk = storageKey(key, maxPixel: maxPixel)
        if let hit = memoryCache.object(forKey: sk) {
            return hit
        }
        let decoded = Self.downsample(data: data, maxPixel: maxPixel) ?? UIImage(data: data)
        if let decoded {
            memoryCache.setObject(decoded, forKey: sk, cost: Self.pixelCost(of: decoded))
        }
        return decoded
    }

    /// 优先命中内存缓存，未命中则转到后台线程降采样解码
    func imageAsync(for data: Data, key: String, maxPixel: CGFloat) async -> UIImage? {
        if let hit = cachedImage(key: key, maxPixel: maxPixel) {
            return hit
        }
        return await Task.detached(priority: .userInitiated) {
            ImageCache.shared.image(for: data, key: key, maxPixel: maxPixel)
        }.value
    }

    func cachedRemoteImage(for url: URL, maxPixel: CGFloat) -> UIImage? {
        cachedImage(key: "url:\(url.absoluteString)", maxPixel: maxPixel)
    }

    func loadRemoteImage(from url: URL, maxPixel: CGFloat = 900) async -> UIImage? {
        guard Net.allowed else { return nil }
        let key = "url:\(url.absoluteString)"
        if let hit = cachedImage(key: key, maxPixel: maxPixel) {
            return hit
        }
        let req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        do {
            let (data, resp) = try await urlSession.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return await imageAsync(for: data, key: "\(key)-\(data.count)", maxPixel: maxPixel).map { img in
                memoryCache.setObject(img, forKey: storageKey(key, maxPixel: maxPixel), cost: Self.pixelCost(of: img))
                return img
            }
        } catch {
            return nil
        }
    }

    func clearMemory() {
        memoryCache.removeAllObjects()
    }

    private static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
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

    private static func pixelCost(of image: UIImage) -> Int {
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        let w = Int(image.size.width * image.scale)
        let h = Int(image.size.height * image.scale)
        return max(1, w * h * 4)
    }
}

/// Data 图片异步解码 + 内存缓存视图（未解码好之前显示占位图，已缓存直接命中零闪烁）
struct CachedDataImage<Content: View, Placeholder: View>: View {
    @Environment(\.displayScale) private var displayScale
    let data: Data
    let cacheKey: String
    let maxPointSize: CGFloat
    let content: (Image) -> Content
    let placeholder: () -> Placeholder

    @State private var loaded: UIImage? = nil
    @State private var loadedKey: String = ""

    init(
        data: Data,
        cacheKey: String,
        maxPointSize: CGFloat,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.data = data
        self.cacheKey = cacheKey
        self.maxPointSize = maxPointSize
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        let fullKey = "\(cacheKey)-\(data.count)"
        let maxPx = maxPointSize * max(displayScale, 2)
        let img: UIImage? = {
            if loadedKey == fullKey, let loaded { return loaded }
            return ImageCache.shared.cachedImage(key: fullKey, maxPixel: maxPx)
        }()

        Group {
            if let img {
                content(Image(uiImage: img))
            } else {
                placeholder()
            }
        }
        .task(id: "\(fullKey)@\(Int(maxPx.rounded()))") {
            if let hit = ImageCache.shared.cachedImage(key: fullKey, maxPixel: maxPx) {
                if loadedKey != fullKey || loaded !== hit {
                    loaded = hit
                    loadedKey = fullKey
                }
                return
            }
            let decoded = await ImageCache.shared.imageAsync(for: data, key: fullKey, maxPixel: maxPx)
            guard !Task.isCancelled else { return }
            loaded = decoded
            loadedKey = fullKey
        }
    }
}

/// 网络图缓存视图（NSCache 内存 + 32MB/200MB URLCache 磁盘），滑回时不闪烁重载
struct CachedAsyncImage<Content: View, Placeholder: View>: View {
    @Environment(\.displayScale) private var displayScale
    let url: URL?
    let maxPointSize: CGFloat
    let content: (Image) -> Content
    let placeholder: () -> Placeholder

    @State private var loaded: UIImage? = nil
    @State private var loadedURL: URL? = nil

    init(
        url: URL?,
        maxPointSize: CGFloat = 360,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.maxPointSize = maxPointSize
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        let maxPx = maxPointSize * max(displayScale, 2)
        let img: UIImage? = {
            guard let url else { return nil }
            if loadedURL == url, let loaded { return loaded }
            return ImageCache.shared.cachedRemoteImage(for: url, maxPixel: maxPx)
        }()

        Group {
            if let img {
                content(Image(uiImage: img))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else {
                loaded = nil
                loadedURL = nil
                return
            }
            if let hit = ImageCache.shared.cachedRemoteImage(for: url, maxPixel: maxPx) {
                loaded = hit
                loadedURL = url
                return
            }
            let fetched = await ImageCache.shared.loadRemoteImage(from: url, maxPixel: maxPx)
            guard !Task.isCancelled else { return }
            loaded = fetched
            loadedURL = url
        }
    }
}
