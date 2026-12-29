import Foundation
import UIKit
import Vision

// MARK: - 饮食拍照本地 OCR + 国标 GB 28050 解析 + AI 补充/热量表批量拆条（照片只在内存，不存不传）

struct DietOCRLine: Hashable {
    var text: String
    /// Vision 归一化坐标（左下角原点，0...1）
    var boundingBox: CGRect
}

struct DietOCRResult {
    var text: String
    var lines: [DietOCRLine]
    var energyBox: CGRect?
}

struct DietParseResult {
    var item: FoodItem
    var basisLabel: String       // 如 "每100克" / "每100毫升" / "每份(30克)"
    var rawEnergyKJ: Double?     // 非空时结果页副标题显示换算式 "1680 kJ ÷ 4.184"
    var estimated: Bool
    var needsAI: Bool
    var hasIngredientsOnly: Bool
    var hasMacroMismatch: Bool
}

enum DietScanError: LocalizedError {
    case missingAPIKey
    case needsAIConsent
    case emptyOCR
    case aiParseFailed

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return AppLang.isChinese
                ? "要用 AI 识别，先在 头像 → 训练设置 → 大队长 里填 Key"
                : "To use AI recognition, add your API Key in Profile → Workout Settings → Coach"
        case .needsAIConsent:
            return AppLang.isChinese
                ? "先在大队长里问一句话，同意把数据发给你选的 AI 服务商，再回来识别"
                : "Ask Coach a question first and allow sharing with your AI provider, then try again"
        case .emptyOCR:
            return AppLang.isChinese ? "照片里没有识别到文字，可以重拍或手动填" : "No text recognized in the photo. Retake or enter manually."
        case .aiParseFailed:
            return AppLang.isChinese ? "没认出来，可以手动填" : "Couldn't recognize items. You can enter manually."
        }
    }
}

enum DietScan {
    // MARK: 1. 本地 Vision OCR（免费、离线）

    static func recognizeText(from image: UIImage) async throws -> DietOCRResult {
        guard let cgImage = normalizedCGImage(from: image) else {
            throw DietScanError.emptyOCR
        }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["zh-Hans", "en-US"]
                req.usesLanguageCorrection = false

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([req])
                    let obs = req.results ?? []
                    // 按从上到下、从左到右排序，并把同一行合并
                    let sorted = obs.sorted { a, b in
                        if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.025 {
                            return a.boundingBox.midY > b.boundingBox.midY
                        }
                        return a.boundingBox.minX < b.boundingBox.minX
                    }
                    var grouped: [[VNRecognizedTextObservation]] = []
                    for o in sorted {
                        if let last = grouped.last?.first, abs(last.boundingBox.midY - o.boundingBox.midY) <= 0.025 {
                            grouped[grouped.count - 1].append(o)
                        } else {
                            grouped.append([o])
                        }
                    }

                    var lines: [DietOCRLine] = []
                    var energyBox: CGRect? = nil
                    for row in grouped {
                        let ordered = row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                        let lineText = ordered.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
                        let unionBox = ordered.dropFirst().reduce(ordered[0].boundingBox) { $0.union($1.boundingBox) }
                        if !lineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            lines.append(DietOCRLine(text: lineText, boundingBox: unionBox))
                            if energyBox == nil && (lineText.contains("能量") || lineText.localizedCaseInsensitiveContains("energy") || lineText.contains("千焦") || lineText.localizedCaseInsensitiveContains("kj")) {
                                energyBox = unionBox
                            }
                        }
                    }
                    let full = lines.map(\.text).joined(separator: "\n")
                    cont.resume(returning: DietOCRResult(text: full, lines: lines, energyBox: energyBox))
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private static func normalizedCGImage(from image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let fixed = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        return fixed.cgImage
    }

    // MARK: 2. 本地解析国标 GB 28050 营养成分表（纯函数，完全离线）

    static func parseLabel(ocrText: String) -> DietParseResult {
        let lines = ocrText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let full = lines.joined(separator: "\n")

        // 基准解析：每100克 / 每100毫升 / 每份(xx克)
        var basisGrams = 100.0
        var basisLabel = AppLang.isChinese ? "每100克" : "per 100g"
        var unitName: String? = nil
        var unitGrams: Double? = nil

        if let m = firstRegexMatch(in: full, pattern: #"每\s*份\s*[（(]?\s*(\d+(?:\.\d+)?)\s*(克|g|G|毫升|ml|mL|ML)\s*[）)]?"#),
           let v = Double(m[1]), v > 0 {
            basisGrams = v
            unitName = "份"
            unitGrams = v
            let u = (m[2].lowercased().contains("ml") || m[2].contains("毫升")) ? "毫升" : "克"
            basisLabel = "每份(\(fmtNum(v))\(u))"
        } else if firstRegexMatch(in: full, pattern: #"每\s*100\s*(毫升|ml|mL|ML)"#) != nil {
            basisGrams = 100
            basisLabel = AppLang.isChinese ? "每100毫升" : "per 100ml"
        } else if firstRegexMatch(in: full, pattern: #"每\s*100\s*(克|g|G)"#) != nil {
            basisGrams = 100
            basisLabel = AppLang.isChinese ? "每100克" : "per 100g"
        } else if let m = firstRegexMatch(in: full, pattern: #"每\s*(\d+(?:\.\d+)?)\s*(克|g|G|毫升|ml|mL|ML)"#),
                  let v = Double(m[1]), v > 0, abs(v - 100) > 0.1 {
            basisGrams = v
            unitName = "份"
            unitGrams = v
            let u = (m[2].lowercased().contains("ml") || m[2].contains("毫升")) ? "毫升" : "克"
            basisLabel = "每份(\(fmtNum(v))\(u))"
        }

        // 同时保留行内与跨行配对窗口
        var rawKcal: Double? = nil
        var rawKJ: Double? = nil
        var protein: Double? = nil
        var fat: Double? = nil
        var carb: Double? = nil
        var sodium: Double? = nil

        for (idx, line) in lines.enumerated() {
            let window = idx + 1 < lines.count ? "\(line) \(lines[idx + 1])" : line

            // 能量
            if rawKcal == nil && (line.contains("能量") || line.contains("热量") || line.localizedCaseInsensitiveContains("energy") || line.localizedCaseInsensitiveContains("calories")) {
                if let m = firstRegexMatch(in: line, pattern: #"(\d+(?:\.\d+)?)\s*(千焦|kJ|KJ|kj)"#)
                    ?? firstRegexMatch(in: window, pattern: #"(\d+(?:\.\d+)?)\s*(千焦|kJ|KJ|kj)"#),
                   let kj = Double(m[1]) {
                    rawKJ = kj
                    rawKcal = (kj / 4.184).rounded()
                } else if let m = firstRegexMatch(in: line, pattern: #"(\d+(?:\.\d+)?)\s*(千卡|大卡|kcal|KCAL|Kcal)"#)
                    ?? firstRegexMatch(in: window, pattern: #"(\d+(?:\.\d+)?)\s*(千卡|大卡|kcal|KCAL|Kcal)"#),
                          let kc = Double(m[1]) {
                    rawKcal = kc.rounded()
                }
            }
            // 无关键字但直接写了千焦/千卡
            if rawKcal == nil {
                if let m = firstRegexMatch(in: line, pattern: #"(\d+(?:\.\d+)?)\s*(千焦|kJ|KJ)"#), let kj = Double(m[1]) {
                    rawKJ = kj
                    rawKcal = (kj / 4.184).rounded()
                } else if let m = firstRegexMatch(in: line, pattern: #"(\d+(?:\.\d+)?)\s*(千卡|大卡|kcal|KCAL)"#), let kc = Double(m[1]) {
                    rawKcal = kc.rounded()
                }
            }

            // 蛋白质
            if protein == nil && (line.contains("蛋白质") || line.contains("蛋白") || line.localizedCaseInsensitiveContains("protein")) {
                if let v = extractGram(in: line) ?? extractGram(in: window) {
                    protein = v
                }
            }
            // 脂肪（避开反式脂肪/饱和脂肪优先取总脂肪）
            if fat == nil && (line.contains("脂肪") || line.localizedCaseInsensitiveContains("fat"))
                && !line.contains("反式") && !line.contains("饱和")
                && !line.localizedCaseInsensitiveContains("saturated") && !line.localizedCaseInsensitiveContains("trans") {
                if let v = extractGram(in: line) ?? extractGram(in: window) {
                    fat = v
                }
            }
            // 碳水化合物
            if carb == nil && (line.contains("碳水") || line.localizedCaseInsensitiveContains("carb")) {
                if let v = extractGram(in: line) ?? extractGram(in: window) {
                    carb = v
                }
            }
            // 钠
            if sodium == nil && (line.contains("钠") || line.localizedCaseInsensitiveContains("sodium")) {
                if let m = firstRegexMatch(in: line, pattern: #"(\d+(?:\.\d+)?)\s*(毫克|mg|MG)"#)
                    ?? firstRegexMatch(in: window, pattern: #"(\d+(?:\.\d+)?)\s*(毫克|mg|MG)"#),
                   let v = Double(m[1]) {
                    sodium = v
                }
            }
        }

        // 若每份需要换算到每 100g，同时保留换算后的 rawKJ 以便展示换算式
        let basisNutrition = Nutrition(
            kcal: rawKcal ?? 0,
            protein: protein ?? 0,
            fat: fat ?? 0,
            carb: carb ?? 0,
            sodiumMg: sodium
        )
        let per100: Nutrition
        let displayKJ: Double?
        if abs(basisGrams - 100) > 0.1 {
            per100 = basisNutrition.normalizedPer100(fromGrams: basisGrams)
            displayKJ = rawKJ.map { (($0 * 100.0 / basisGrams)).rounded() }
        } else {
            per100 = basisNutrition
            displayKJ = rawKJ
        }

        // 尝试从非营养表首行推测名称
        let guessedName = guessFoodName(from: lines)
        let hasIngredients = full.contains("配料") || full.localizedCaseInsensitiveContains("ingredients")
        let missingEnergy = (rawKcal == nil || (rawKcal ?? 0) <= 0)
        let hasIngredientsOnly = hasIngredients && missingEnergy

        let item = FoodItem(
            name: guessedName,
            per: per100,
            unitName: unitName,
            unitGrams: unitGrams,
            source: AppLang.isChinese ? "拍照" : "Scan",
            edited: []
        )
        return DietParseResult(
            item: item,
            basisLabel: basisLabel,
            rawEnergyKJ: displayKJ,
            estimated: false,
            needsAI: missingEnergy,
            hasIngredientsOnly: hasIngredientsOnly,
            hasMacroMismatch: !missingEnergy && per100.hasMacroMismatch
        )
    }

    private static func extractGram(in text: String) -> Double? {
        if let m = firstRegexMatch(in: text, pattern: #"(\d+(?:\.\d+)?)\s*(克|g|G)(?!\w)"#),
           let v = Double(m[1]) {
            return v
        }
        return nil
    }

    private static func guessFoodName(from lines: [String]) -> String {
        let skip = ["营养成分表", "项目", "每100", "每份", "NRV", "能量", "蛋白质", "脂肪", "碳水", "钠", "配料", "成分", "Nutrition", "Calories", "Energy", "Protein", "Fat", "Carb"]
        for l in lines.prefix(4) {
            let trimmed = l.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 && trimmed.count <= 20 else { continue }
            if skip.contains(where: { trimmed.localizedCaseInsensitiveContains($0) }) { continue }
            if Double(trimmed.filter { "0123456789.".contains($0) }) != nil && trimmed.count <= 6 { continue }
            return trimmed
        }
        return AppLang.isChinese ? "未命名食物" : "Scanned Food"
    }

    private static func firstRegexMatch(in text: String, pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, options: [], range: range) else { return nil }
        var out: [String] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            if r.location != NSNotFound, let sr = Range(r, in: text) {
                out.append(String(text[sr]))
            } else {
                out.append("")
            }
        }
        return out
    }

    // MARK: 3. AI 补充 / 配料表估算 / 热量表批量导入（只发 OCR 文字，不传图片）

    enum AIScanMode {
        case singleLabelOrIngredients
        case calorieTableImport
    }

    struct AIItemPayload: Decodable {
        struct Per100: Decodable {
            var kcal: Double?
            var protein: Double?
            var fat: Double?
            var carb: Double?
            var sodiumMg: Double?
        }
        var name: String?
        var per100: Per100?
        var unitName: String?
        var unitGrams: Double?
        var estimated: Bool?
    }

    struct AIResponsePayload: Decodable {
        var title: String?
        var items: [AIItemPayload]?
    }

    static func parseAIJSON(_ raw: String, defaultSource: String) throws -> (items: [FoodItem], estimated: Bool, title: String?) {
        let cleaned = extractJSONObject(from: raw)
        guard let data = cleaned.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(AIResponsePayload.self, from: data),
              let rawItems = decoded.items,
              !rawItems.isEmpty else {
            throw DietScanError.aiParseFailed
        }
        var anyEstimated = false
        let tableTitle = decoded.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let src: String = {
            if let t = tableTitle, !t.isEmpty, defaultSource.hasPrefix("热量表") {
                return "热量表·\(t)"
            }
            return defaultSource
        }()

        let foods: [FoodItem] = rawItems.compactMap { it in
            let name = (it.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let p = it.per100
            let per = Nutrition(
                kcal: max(0, (p?.kcal ?? 0).rounded()),
                protein: max(0, ((p?.protein ?? 0) * 10).rounded() / 10),
                fat: max(0, ((p?.fat ?? 0) * 10).rounded() / 10),
                carb: max(0, ((p?.carb ?? 0) * 10).rounded() / 10),
                sodiumMg: p?.sodiumMg.map { max(0, $0.rounded()) }
            )
            if it.estimated == true { anyEstimated = true }
            let uName = it.unitName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let uGrams = (it.unitGrams ?? 0) > 0 ? it.unitGrams : nil
            return FoodItem(
                name: name,
                per: per,
                unitName: (uName?.isEmpty == false) ? uName : nil,
                unitGrams: uGrams,
                source: src,
                edited: []
            )
        }
        guard !foods.isEmpty else { throw DietScanError.aiParseFailed }
        return (foods, anyEstimated, tableTitle)
    }

    private static func extractJSONObject(from raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 剥离 ```json ... ``` 或 ``` ... ```
        if let range = s.range(of: #"```(?:json)?\s*([\s\S]*?)```"#, options: .regularExpression) {
            let block = String(s[range])
            let stripped = block
                .replacingOccurrences(of: #"^```(?:json)?\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\s*```$"#, with: "", options: .regularExpression)
            s = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}") {
            return String(s[start...end])
        }
        return s
    }

    static func analyzeWithAI(ocrText: String, mode: AIScanMode) async throws -> (items: [FoodItem], estimated: Bool, title: String?) {
        // 上架版没有大队长，也就没有地方填 key：不提示去填，直接让用户手动填
        guard FeatureFlags.coachChat else { throw DietScanError.aiParseFailed }
        let cfg = CoachConfig.load()
        guard cfg.ready else {
            throw DietScanError.missingAPIKey
        }
        guard CoachPrivacy.hasAIConsent(cfg) else {
            throw DietScanError.needsAIConsent
        }
        let system: String
        let defaultSource: String
        switch mode {
        case .singleLabelOrIngredients:
            system = """
            你是营养成分解析助手。根据用户提供的包装 OCR 文字，提取或估算食物每 100g/100ml 的营养成分。
            - 如果文字含千焦(kJ)，按 千焦 ÷ 4.184 四舍五入换算成 kcal。
            - 如果只有配料表/食物名称没有能量数字，请根据常见配料合理估算每 100g 数值，并将 estimated 设为 true。
            - 只返回严格合法的 JSON，不要输出任何额外说明或 markdown：
            {"items":[{"name":"","per100":{"kcal":0,"protein":0,"fat":0,"carb":0},"unitName":"份","unitGrams":100,"estimated":false}]}
            """
            defaultSource = AppLang.isChinese ? "拍照" : "Scan"
        case .calorieTableImport:
            system = """
            你是热量表结构化助手。用户拍了一张食堂、外卖菜单或食物热量表，下面是 OCR 识别出的文字。
            请把表格拆成多条独立食物，每条换算为每 100g 的营养成分（若原表按份/碗/个标示热量，请填 unitName 和 unitGrams，并换算出对应每 100g 的 kcal/protein/fat/carb；如为千焦按 ÷4.184 换算 kcal）。
            如果表中有标题（如「食堂热量表」），写入顶层 title 字段。
            只返回严格合法的 JSON，不要输出任何额外说明或 markdown：
            {"title":"热量表","items":[{"name":"","per100":{"kcal":0,"protein":0,"fat":0,"carb":0},"unitName":"份","unitGrams":380,"estimated":false}]}
            """
            defaultSource = AppLang.isChinese ? "热量表" : "Menu Chart"
        }

        // 英文界面要英文的食物名和单位，提示词本身不变
        let languageRule = AppLang.isChinese ? "" : "\n- name、title、unitName 一律用英文填写（例如 unitName 填 serving / bowl / pc）。"

        // JSON 解析失败自动重试 1 次
        var lastError: Error = DietScanError.aiParseFailed
        for attempt in 0..<2 {
            let userPrompt = attempt == 0
                ? "OCR 文本：\n\(ocrText)"
                : "请只返回严格 JSON 对象（键名 items / name / per100 / kcal / protein / fat / carb / unitName / unitGrams / estimated），不要加任何解释：\n\(ocrText)"
            let reply = try await CoachClient.complete(config: cfg, system: system + languageRule, user: userPrompt)
            do {
                return try parseAIJSON(reply, defaultSource: defaultSource)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}
