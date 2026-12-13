import Foundation
import StoreKit

/// 商店地区判断：仅中国大陆区商店下载的非 INTERNAL 版本关闭用户联网功能并展示首次隐私同意页。
enum RegionGate {
    private static let key = "xt.storefrontCountry"

    #if DEBUG
    /// 仅供单元测试 / 截图模式注入国家码（如 "CHN" / "USA"），Release 构建不存在此入口
    static var override: String? = nil
    #endif

    /// 是否中国大陆商店。INTERNAL 构建永远 false。
    static var isChinaMainland: Bool {
        #if INTERNAL
        return false
        #else
        #if DEBUG
        if let mock = override, !mock.isEmpty {
            return mock.uppercased() == "CHN"
        }
        if let demo = DemoMode.regionOverride, !demo.isEmpty {
            return demo.uppercased() == "CHN"
        }
        #endif
        if let c = SKPaymentQueue.default().storefront?.countryCode {
            UserDefaults.standard.set(c, forKey: key)
            return c == "CHN"
        }
        if let c = UserDefaults.standard.string(forKey: key) {
            return c == "CHN"
        }
        // 还没取到商店信息：按系统地区兜底，宁可多关
        return Locale.current.region?.identifier == "CN"
        #endif
    }

    /// App 启动时调用一次：异步刷新 Storefront 并监听变化
    static func start() {
        #if !INTERNAL
        Task {
            if let s = await Storefront.current {
                UserDefaults.standard.set(s.countryCode, forKey: key)
                await MainActor.run {
                    PrivacyConsentStore.shared.refresh()
                }
            }
        }
        Task {
            for await s in Storefront.updates {
                UserDefaults.standard.set(s.countryCode, forKey: key)
                await MainActor.run {
                    PrivacyConsentStore.shared.refresh()
                }
            }
        }
        #endif
    }
}

/// 全局网络开关兜底：中国大陆区非 INTERNAL 版本完全离线，一个网络请求都不发（Apple 系统服务除外）。
enum Net {
    static var allowed: Bool { !RegionGate.isChinaMainland }
}

