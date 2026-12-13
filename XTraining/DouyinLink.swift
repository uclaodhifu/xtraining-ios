import Foundation
import UIKit

/// App 内统一的抖音链接跳转入口（优先跳抖音 App，不走失效的 universalLinksOnly，未装抖音才回退网页）
enum DouyinLink {
    /// 内存缓存：同一个 raw + uid + name 第二次点击直接跳
    @MainActor private static var schemeCache: [String: URL] = [:]

    static func isDouyinURL(_ raw: String?) -> Bool {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !s.isEmpty else {
            return false
        }
        return s.contains("douyin.com") || s.contains("iesdouyin.com") || s.contains("amemv.com")
    }

    /// 纯函数：由「重定向后的最终地址 / 数字 uid / 名字兜底」计算要打开的 `snssdk1128://` scheme URL
    static func target(finalURL: String?, uid: String? = nil, name: String? = nil) -> URL? {
        // 1. 有纯数字 uid → 直接进用户主页
        if let cleanUID = cleanedDigits(uid) {
            return URL(string: "snssdk1128://user/profile/\(cleanUID)")
        }

        // 2. 从最终地址提取视频 / 纯数字用户 / 直播间
        if let urlStr = finalURL?.trimmingCharacters(in: .whitespacesAndNewlines), !urlStr.isEmpty {
            if let direct = extractDirectScheme(from: urlStr) {
                return direct
            }
        }

        // 3. 只有 sec_uid（MS4w 开头）或没能解析出数字 ID：用名字在抖音 App 内搜索，停在抖音里不开网页
        if let keyword = cleanedKeyword(name),
           let enc = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           !enc.isEmpty {
            return URL(string: "snssdk1128://search?keyword=\(enc)")
        }

        return nil
    }

    /// 尝试从单个已知 URL 字符串直接提取无需搜索兜底的直达 scheme（视频 / 纯数字用户 / 直播间）
    static func extractDirectScheme(from urlString: String) -> URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 2a. 视频 ID：/video/<id>、/note/<id>、/share/video/<id>、modal_id=、aweme_id=、item_ids=
        if let vid = firstMatch(
            in: trimmed,
            patterns: [
                #"/(?:video|note|share/video)/(\d+)"#,
                #"[?&](?:modal_id|aweme_id|item_ids)=(\d+)"#,
            ]
        ) {
            return URL(string: "snssdk1128://aweme/detail/\(vid)")
        }

        // 2b. 直播间：live.douyin.com/<数字> 或参数 room_id=<数字>
        if let roomID = firstMatch(
            in: trimmed,
            patterns: [
                #"live\.douyin\.com/(?:h5/share/live/)?(\d+)"#,
                #"[?&]room_id=(\d+)"#,
            ]
        ) {
            return URL(string: "snssdk1128://live?room_id=\(roomID)")
        }

        // 2c. 用户数字 uid：路径 /share/user/<纯数字> 或 /user/<纯数字>，或参数 uid=<纯数字>，或重定向携带的 social_author_id
        var candidates = [trimmed]
        if let dec = trimmed.removingPercentEncoding, dec != trimmed {
            candidates.append(dec)
        }
        for s in candidates {
            if let numUID = firstMatch(
                in: s,
                patterns: [
                    #"/(?:share/)?user/(\d+)(?:[?/#&]|$)"#,
                    #"[?&]uid=(\d+)(?:[&#]|$)"#,
                    #""social_author_id"\s*:\s*"?(\d+)"?"#,
                ]
            ) {
                return URL(string: "snssdk1128://user/profile/\(numUID)")
            }
        }

        return nil
    }

    /// raw：后台填的抖音链接（v.douyin.com 短链 / www.douyin.com/... / live.douyin.com/...）
    /// uid：数字 uid（有的话）；name：抖音号名字，兜底用来在抖音里搜
    static func open(raw: String?, uid: String? = nil, name: String? = nil) {
        Task { @MainActor in
            await openAsync(raw: raw, uid: uid, name: name)
        }
    }

    @MainActor
    private static func openAsync(raw: String?, uid: String?, name: String?) async {
        let cleanRaw = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasDouyinApp: Bool = {
            guard let probe = URL(string: "snssdk1128://") else { return false }
            return UIApplication.shared.canOpenURL(probe)
        }()

        // 4. 没装抖音才开网页
        if !hasDouyinApp {
            if !cleanRaw.isEmpty, let webURL = URL(string: cleanRaw) {
                await UIApplication.shared.open(webURL)
            } else if let kw = cleanedKeyword(name),
                      let enc = kw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let searchWeb = URL(string: "https://www.douyin.com/search/\(enc)") {
                await UIApplication.shared.open(searchWeb)
            }
            return
        }

        // 1. 有纯数字 uid → 立即打开用户主页
        if let numUID = cleanedDigits(uid),
           let appURL = URL(string: "snssdk1128://user/profile/\(numUID)"),
           UIApplication.shared.canOpenURL(appURL) {
            await UIApplication.shared.open(appURL)
            return
        }

        let cacheKey = "\(cleanRaw)|\(uid ?? "")|\(name ?? "")"
        if let cached = schemeCache[cacheKey], UIApplication.shared.canOpenURL(cached) {
            await UIApplication.shared.open(cached)
            return
        }

        // 若 raw 本身已经是无需重定向的长链（如 /video/<id>、live.douyin.com/<id>、/user/<纯数字>）
        if !cleanRaw.isEmpty, let direct = extractDirectScheme(from: cleanRaw), UIApplication.shared.canOpenURL(direct) {
            schemeCache[cacheKey] = direct
            await UIApplication.shared.open(direct)
            return
        }

        // 2. raw 是短链或待解析链接 → 跟随重定向只读 Location（不下载网页，超时 3 秒）
        var resolvedFinal: String? = cleanRaw.isEmpty ? nil : cleanRaw
        if !cleanRaw.isEmpty, isDouyinURL(cleanRaw) {
            if let redir = await resolveFinalURL(from: cleanRaw) {
                resolvedFinal = redir
            }
        }

        // 2 & 3. 计算目标 scheme（视频 / 数字用户 / 直播间 / sec_uid 搜索兜底）
        if let appURL = target(finalURL: resolvedFinal, uid: uid, name: name),
           UIApplication.shared.canOpenURL(appURL) {
            schemeCache[cacheKey] = appURL
            await UIApplication.shared.open(appURL)
            return
        }

        // 极端兜底：已安装抖音，但既无数字 ID 也无 name，仍停留在抖音 App 内，不跳 Safari
        if let fallbackApp = URL(string: "snssdk1128://"), UIApplication.shared.canOpenURL(fallbackApp) {
            await UIApplication.shared.open(fallbackApp)
        }
    }

    /// 跟随 v.douyin.com 等短链重定向，只读 Location 头、立即取消响应体下载，超时 3 秒
    static func resolveFinalURL(from rawURL: String) async -> String? {
        guard let url = URL(string: rawURL) else { return nil }

        final class RedirectCatcher: NSObject, URLSessionDataDelegate, @unchecked Sendable {
            var latestURL: String?
            func urlSession(
                _ session: URLSession,
                task: URLSessionTask,
                willPerformHTTPRedirection response: HTTPURLResponse,
                newRequest request: URLRequest,
                completionHandler: @escaping (URLRequest?) -> Void
            ) {
                if let next = request.url?.absoluteString {
                    latestURL = next
                    if DouyinLink.extractDirectScheme(from: next) != nil {
                        completionHandler(nil)
                        return
                    }
                }
                completionHandler(request)
            }

            func urlSession(
                _ session: URLSession,
                dataTask: URLSessionDataTask,
                didReceive response: URLResponse,
                completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
            ) {
                if let u = response.url?.absoluteString {
                    latestURL = u
                }
                // 只读头和最终 URL，绝不下载网页正文
                completionHandler(.cancel)
            }
        }

        guard Net.allowed else { return nil }
        let catcher = RedirectCatcher()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.0
        config.timeoutIntervalForResource = 3.0
        let session = URLSession(configuration: config, delegate: catcher, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        _ = try? await session.data(for: req)
        return catcher.latestURL
    }

    private static func cleanedDigits(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines),
              !t.isEmpty,
              t.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return t
    }

    private static func cleanedKeyword(_ s: String?) -> String? {
        guard var t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else {
            return nil
        }
        if t.hasPrefix("@") {
            t = String(t.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t.isEmpty ? nil : t
    }

    private static func firstMatch(in text: String, patterns: [String]) -> String? {
        let nsRange = NSRange(text.startIndex..., in: text)
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: text, range: nsRange),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: text) {
                return String(text[range])
            }
        }
        return nil
    }
}
