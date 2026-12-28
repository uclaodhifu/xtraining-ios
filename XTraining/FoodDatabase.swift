import Foundation
import Combine

// MARK: - 内置常见食物库模型（数据托管于 xtraining-events/public/foods/，经 EventsCDN 多线路拉取）

struct BuiltinFood: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    var alias: [String]? = nil
    var en: String? = nil
    let kcal: Double
    let protein: Double
    let fat: Double
    let carb: Double
    var sodium: Double? = nil
    var unit: String? = nil
    var unitGrams: Double? = nil
    var src: String? = nil

    var nutrition: Nutrition {
        Nutrition(
            kcal: kcal,
            protein: protein,
            fat: fat,
            carb: carb,
            sodiumMg: sodium
        )
    }

    /// 展示名：中文环境优先中文名，英文环境优先英文名
    var displayName: String {
        if AppLang.isChinese { return name }
        if let en, !en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return en
        }
        return name
    }

    func toFoodItem() -> FoodItem {
        FoodItem(
            name: displayName,
            per: nutrition,
            unitName: unit,
            unitGrams: unitGrams,
            source: AppLang.isChinese ? "常见食物" : "Common food",
            edited: [],
            photoFile: nil,
            barcode: nil,
            builtinId: id,
            remoteImageURL: nil
        )
    }
}

struct FoodDBVersion: Codable, Equatable {
    let version: Int
    let count: Int
    var updated: String? = nil
}

// MARK: - 内置常见食物本地缓存与搜索引擎

@MainActor
final class FoodDatabase: ObservableObject {
    static let shared = FoodDatabase()

    @Published private(set) var items: [BuiltinFood] = [] { didSet { reindex() } }
    /// 食物库网格的分类（后台算好再显示，2,000 多条不在界面里现算）
    @Published private(set) var groups: [DietFoodGroup: [BuiltinFood]] = [:]
    private(set) var byId: [String: BuiltinFood] = [:]
    private(set) var byName: [String: BuiltinFood] = [:]
    private var groupTask: Task<Void, Never>? = nil
    @Published private(set) var cachedVersion: Int? = nil
    @Published private(set) var isRefreshing: Bool = false
    @Published private(set) var needsInitialNetwork: Bool = false

    private let cacheDir: URL
    private let lastCheckKey = "xt.foodDB.lastCheckAt"
    private let checkInterval: TimeInterval = 24 * 3600
    private var loadedFromDisk = false

    init(cacheDir: URL? = nil) {
        if let cacheDir {
            self.cacheDir = cacheDir
        } else {
            let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.cacheDir = appSup.appendingPathComponent("foods", isDirectory: true)
        }
    }

    private func reindex() {
        byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byName = Dictionary(
            items.map { (DietFoodKey.normalizedName($0.displayName), $0) },
            uniquingKeysWith: { a, _ in a }
        )
        let snapshot = items
        groupTask?.cancel()
        groupTask = Task { [weak self] in
            let built = await Task.detached(priority: .userInitiated) {
                DietFoodGroup.build(from: snapshot)
            }.value
            guard !Task.isCancelled else { return }
            self?.groups = built
        }
    }

    private var foodsURL: URL { cacheDir.appendingPathComponent("foods.json") }
    private var versionURL: URL { cacheDir.appendingPathComponent("version.json") }

    /// 纯函数：远端版本号大于本地缓存版本才下载
    nonisolated static func shouldDownload(cachedVersion: Int?, remoteVersion: Int) -> Bool {
        guard remoteVersion > 0 else { return false }
        return remoteVersion > (cachedVersion ?? 0)
    }

    /// 纯函数：本地线性搜索 + 相关性排序
    /// 匹配 name / alias / en（不区分大小写）
    /// 排序：名字以关键词开头 > 名字包含 > 别名/英文包含；同级按名字长度短优先
    nonisolated static func search(_ rawQuery: String, in list: [BuiltinFood], limit: Int = 50) -> [BuiltinFood] {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty, limit > 0 else { return [] }

        var scored: [(tier: Int, len: Int, item: BuiltinFood)] = []
        scored.reserveCapacity(min(128, list.count))

        for item in list {
            let nameLower = item.name.lowercased()
            if nameLower.hasPrefix(q) {
                scored.append((0, item.name.count, item))
                continue
            }
            if nameLower.contains(q) {
                scored.append((1, item.name.count, item))
                continue
            }
            let aliasHit = (item.alias ?? []).contains { $0.lowercased().contains(q) }
            let enHit = (item.en ?? "").lowercased().contains(q)
            if aliasHit || enHit {
                scored.append((2, item.name.count, item))
            }
        }

        scored.sort { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            if a.len != b.len { return a.len < b.len }
            return a.item.name < b.item.name
        }

        if scored.count > limit {
            return scored.prefix(limit).map(\.item)
        }
        return scored.map(\.item)
    }

    func search(_ query: String, limit: Int = 50) -> [BuiltinFood] {
        Self.search(query, in: items, limit: limit)
    }

    /// 测试或 Demo 模式直接注入内存条目
    func loadInMemoryForDemo(_ demoItems: [BuiltinFood]) {
        items = demoItems
        needsInitialNetwork = false
        loadedFromDisk = true
    }

    /// 读取本地缓存（Application Support/foods/foods.json + version.json）
    func loadCacheIfNeeded() {
        guard !loadedFromDisk else { return }
        loadedFromDisk = true
        let fm = FileManager.default
        if fm.fileExists(atPath: versionURL.path),
           let vData = try? Data(contentsOf: versionURL),
           let ver = try? JSONDecoder().decode(FoodDBVersion.self, from: vData) {
            cachedVersion = ver.version
        }
        if fm.fileExists(atPath: foodsURL.path),
           let fData = try? Data(contentsOf: foodsURL),
           let decoded = try? JSONDecoder().decode([BuiltinFood].self, from: fData),
           !decoded.isEmpty {
            items = decoded
            needsInitialNetwork = false
        }
    }

    /// 进入饮食页时调用：先读本地缓存，一天最多检查一次远端版本，version 变大才下载 foods.json
    func refreshIfNeeded(force: Bool = false) async {
        loadCacheIfNeeded()
        if DemoMode.active { return }
        guard !isRefreshing else { return }

        let now = Date().timeIntervalSince1970
        let lastCheck = UserDefaults.standard.double(forKey: lastCheckKey)
        if !force && !items.isEmpty && (now - lastCheck) < checkInterval {
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        guard let verData = await EventsCDN.fetch("/foods/version.json"),
              let remoteVer = try? JSONDecoder().decode(FoodDBVersion.self, from: verData) else {
            if items.isEmpty {
                needsInitialNetwork = true
            }
            return
        }

        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)

        guard Self.shouldDownload(cachedVersion: cachedVersion, remoteVersion: remoteVer.version) || items.isEmpty else {
            needsInitialNetwork = false
            return
        }

        guard let foodsData = await EventsCDN.fetch("/foods/foods.json"),
              let decoded = try? JSONDecoder().decode([BuiltinFood].self, from: foodsData),
              !decoded.isEmpty else {
            if items.isEmpty {
                needsInitialNetwork = true
            }
            return
        }

        // 原子写入缓存目录
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? foodsData.write(to: foodsURL, options: .atomic)
        try? verData.write(to: versionURL, options: .atomic)

        items = decoded
        cachedVersion = remoteVer.version
        needsInitialNetwork = false
    }
}

// MARK: - Open Food Facts 条码查询与解析（优先国内转发线路 api.linshan.cloud/api/off/{code}，失败直连 OFF）

struct OFFProductResult: Identifiable, Hashable {
    var id: String { barcode }
    let barcode: String
    let name: String
    let brand: String?
    let per: Nutrition
    let unitName: String?
    let unitGrams: Double?
    let remoteImageURL: String?

    func toFoodItem(customPhotoFile: String? = nil) -> FoodItem {
        FoodItem(
            name: name,
            per: per,
            unitName: unitName,
            unitGrams: unitGrams,
            source: AppLang.isChinese ? "扫码" : "Barcode",
            edited: [],
            photoFile: customPhotoFile,
            barcode: barcode,
            builtinId: nil,
            remoteImageURL: remoteImageURL
        )
    }
}

enum OFFLookupOutcome: Equatable {
    case found(OFFProductResult)
    case notFound
    case networkError
}

enum OpenFoodFacts {
    private static let fields = "code,product_name,product_name_zh,brands,nutriments,serving_size,serving_quantity,image_front_url,image_front_small_url"

    static var userAgent: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "XTraining/\(ver) (support@linshan.cloud)"
    }

    /// 优先国内转发线路 api.linshan.cloud，失败再直连 world.openfoodfacts.org；每次超时 8 秒
    static func lookup(barcode rawCode: String) async -> OFFLookupOutcome {
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { $0.isNumber }
        guard code.count >= 6 else { return .notFound }

        let proxyURL = URL(string: "https://api.linshan.cloud/api/off/\(code)")
        let directURL = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=\(fields)")
        let urls = [proxyURL, directURL].compactMap { $0 }

        var anyNetworkSucceeded = false

        for url in urls {
            var req = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 8)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")

            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse else { continue }
                if http.statusCode == 200 {
                    anyNetworkSucceeded = true
                    if let parsed = parse(data: data, fallbackBarcode: code) {
                        return .found(parsed)
                    }
                    // 若明确返回 status == 0 或缺少热量，视为未收录，不必再打下一条
                    if isExplicitlyNotFoundOrIncomplete(data: data) {
                        return .notFound
                    }
                } else if http.statusCode == 404 {
                    anyNetworkSucceeded = true
                    return .notFound
                }
            } catch {
                continue
            }
        }

        return anyNetworkSucceeded ? .notFound : .networkError
    }

    private static func isExplicitlyNotFoundOrIncomplete(data: Data) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        if let st = obj["status"] as? Int, st == 0 || st == 1 { return true }
        return false
    }

    /// 纯函数解析 OFF JSON（便于单元测试）
    static func parse(data: Data, fallbackBarcode: String = "") -> OFFProductResult? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let status = (root["status"] as? Int) ?? ((root["status"] as? NSNumber)?.intValue ?? 0)
        guard status == 1, let prod = root["product"] as? [String: Any] else { return nil }
        guard let nut = prod["nutriments"] as? [String: Any] else { return nil }

        // 能量：优先 energy-kcal_100g，缺失时取 energy_100g / energy-kj_100g (kJ) ÷ 4.184
        let kcalVal: Double?
        if let kc = numberValue(nut["energy-kcal_100g"]), kc > 0 {
            kcalVal = kc.rounded()
        } else if let kj = numberValue(nut["energy-kj_100g"]) ?? numberValue(nut["energy_100g"]), kj > 0 {
            kcalVal = (kj / 4.184).rounded()
        } else {
            kcalVal = nil
        }
        guard let kcal = kcalVal, kcal > 0 else { return nil }

        let protein = round1(max(0, numberValue(nut["proteins_100g"]) ?? 0))
        let fat = round1(max(0, numberValue(nut["fat_100g"]) ?? 0))
        let carb = round1(max(0, numberValue(nut["carbohydrates_100g"]) ?? 0))
        let sodiumMg: Double? = numberValue(nut["sodium_100g"]).map { max(0, ($0 * 1000.0).rounded()) }

        let nameZh = cleanString(prod["product_name_zh"])
        let nameEn = cleanString(prod["product_name"])
        let chosenName: String
        if AppLang.isChinese {
            chosenName = nameZh ?? nameEn ?? (AppLang.isChinese ? "未知商品" : "Unknown Product")
        } else {
            chosenName = nameEn ?? nameZh ?? "Unknown Product"
        }

        let brand = cleanString(prod["brands"])?.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = cleanString(prod["code"]) ?? cleanString(root["code"]) ?? fallbackBarcode

        let servingQty = numberValue(prod["serving_quantity"]).flatMap { $0 > 0 ? $0 : nil }
        let servingSize = cleanString(prod["serving_size"])
        let inferredUnit: String? = servingQty != nil ? inferUnitName(from: servingSize, productName: chosenName) : nil

        let imgURL = cleanString(prod["image_front_url"]) ?? cleanString(prod["image_front_small_url"])

        return OFFProductResult(
            barcode: code,
            name: chosenName,
            brand: (brand?.isEmpty == false) ? brand : nil,
            per: Nutrition(kcal: kcal, protein: protein, fat: fat, carb: carb, sodiumMg: sodiumMg),
            unitName: inferredUnit,
            unitGrams: servingQty,
            remoteImageURL: imgURL
        )
    }

    private static func inferUnitName(from servingSize: String?, productName: String) -> String {
        let s = "\(servingSize ?? "") \(productName)".lowercased()
        if AppLang.isChinese {
            if s.contains("bar") || s.contains("棒") || s.contains("根") { return "根" }
            if s.contains("bottle") || s.contains("瓶") { return "瓶" }
            if s.contains("can") || s.contains("罐") { return "罐" }
            if s.contains("cup") || s.contains("杯") { return "杯" }
            if s.contains("slice") || s.contains("片") { return "片" }
            if s.contains("pack") || s.contains("bag") || s.contains("袋") || s.contains("包") { return "包" }
            if s.contains("scoop") || s.contains("勺") { return "勺" }
            return "份"
        } else {
            if s.contains("bar") { return "bar" }
            if s.contains("bottle") { return "bottle" }
            if s.contains("can") { return "can" }
            if s.contains("cup") { return "cup" }
            if s.contains("slice") { return "slice" }
            if s.contains("scoop") { return "scoop" }
            return "serving"
        }
    }

    private static func numberValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double, d.isFinite { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber {
            let d = n.doubleValue
            return d.isFinite ? d : nil
        }
        if let s = raw as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)), d.isFinite {
            return d
        }
        return nil
    }

    private static func cleanString(_ raw: Any?) -> String? {
        guard let s = raw as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func round1(_ v: Double) -> Double {
        (v * 10).rounded() / 10
    }
}
