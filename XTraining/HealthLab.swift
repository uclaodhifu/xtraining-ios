import Foundation
import SwiftUI
import Vision
import PDFKit
import UIKit

// MARK: - 3.1–3.10 体检解读核心模型与纯本地规则引擎（无 AI、不上传照片）

enum BodySystem: String, Codable, CaseIterable, Identifiable {
    case liver
    case kidney
    case metabolic
    case glucose
    case blood
    case nutrition
    case thyroid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liver: return AppLang.isChinese ? "肝脏" : String(localized: "Liver")
        case .kidney: return AppLang.isChinese ? "肾脏" : String(localized: "Kidney")
        case .metabolic: return AppLang.isChinese ? "代谢" : String(localized: "Metabolic")
        case .glucose: return AppLang.isChinese ? "血糖" : String(localized: "Glucose")
        case .blood: return AppLang.isChinese ? "血液" : String(localized: "Blood")
        case .nutrition: return AppLang.isChinese ? "营养" : String(localized: "Nutrition")
        case .thyroid: return AppLang.isChinese ? "甲状腺" : String(localized: "Thyroid")
        }
    }

    var icon: String {
        switch self {
        case .liver: return "cross.vial"
        case .kidney: return "drop"
        case .metabolic: return "waveform.path.ecg"
        case .glucose: return "cube"
        case .blood: return "drop.circle"
        case .nutrition: return "leaf"
        case .thyroid: return "sparkles.rectangle.stack"
        }
    }
}

enum LabStatus: String, Codable, Hashable {
    case normal
    case borderline
    case high
    case low

    var isAbnormal: Bool { self != .normal }

    var title: String {
        switch self {
        case .normal: return AppLang.isChinese ? "正常" : String(localized: "Normal")
        case .borderline: return AppLang.isChinese ? "临界" : String(localized: "Borderline")
        case .high: return AppLang.isChinese ? "偏高" : String(localized: "High")
        case .low: return AppLang.isChinese ? "偏低" : String(localized: "Low")
        }
    }

    var textColor: Color {
        switch self {
        case .normal: return .secondary
        case .borderline: return Color(.systemOrange)
        case .high, .low: return Color(.systemRed)
        }
    }
}

struct LabIndicatorResult: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var indicatorId: String         // 对应 health-kb.json indicators[].id，未匹配时为自定义 slug
    var name: String                // 展示名
    var system: BodySystem
    var rawValue: Double            // 报告原数值
    var rawUnit: String             // 报告原单位
    var value: Double               // 换算到标准单位后的数值
    var unit: String                // 标准单位
    var printedLow: Double?         // 报告印的参考下限（已换算到标准单位）
    var printedHigh: Double?        // 报告印的参考上限（已换算到标准单位）
    var printedFlag: String?        // "↑" / "↓"
    var status: LabStatus
    var rangeDiffNote: String?      // 报告区间与国标/指南不一致时的说明
}

struct LabReport: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var date: String                // "yyyy-MM-dd"
    var drawHour: Int = 8           // 默认早上 8:00 抽血（用于算抽血前 N 小时训练）
    var institution: String         // 体检机构名称
    var sex: String = "male"        // "male" | "female"
    var age: Int = 30
    var items: [LabIndicatorResult]

    var normalCount: Int { items.filter { $0.status == .normal }.count }
    var abnormalItems: [LabIndicatorResult] { items.filter { $0.status != .normal } }

    var drawDate: Date {
        let base = Day.date(date)
        return Calendar.current.date(bySettingHour: drawHour, minute: 0, second: 0, of: base) ?? base
    }
}

// MARK: - 3.8 8 周改善计划数据模型
struct HealthImprovementPlan: Codable, Identifiable, Hashable {
    struct Goal: Codable, Identifiable, Hashable {
        var id: String { indicatorId }
        var indicatorId: String
        var title: String
        var baselineValue: Double
        var targetText: String
        var targetBelow: Bool
        var targetThreshold: Double
        var unit: String
    }

    struct DailyTask: Codable, Identifiable, Hashable {
        enum Kind: String, Codable, Hashable {
            case supplement
            case daylight
            case water
            case training
            case habit
        }
        var id: String
        var title: String
        var subtitle: String
        var kind: Kind
    }

    var id: UUID = UUID()
    var sourceReportId: UUID
    var startDate: String
    var endDate: String             // startDate + 56 天（8 周）
    var goals: [Goal]
    var tasks: [DailyTask]
    var checkedTaskDates: [String: [String]] = [:]   // date -> [task.id]
}

// MARK: - 3.6 体检前问卷配置
struct PreCheckupProfile: Codable, Hashable {
    var examDate: String = Day.add(Day.today, 7)
    var age: Int = 30
    var sex: String = "male"            // "male" | "female"
    var vegetarian: Bool = false
    var lowSunlight: Bool = false
    var takingMetformin: Bool = false
    var takingPPI: Bool = false
    var takingOralContraceptive: Bool = false
    var takingBiotinOrBComplex: Bool = false
    var fatigueOrHairLoss: Bool = false
    var heavyMenstrualFlow: Bool = false
    var checkTestosterone: Bool = false
}

// MARK: - 3.10 知识库 health-kb.json 读取器

struct KBIndicatorMeta: Codable, Hashable, Identifiable {
    let id: String
    let system: BodySystem
    let nameZh: String
    let nameEn: String
    let unit: String
    let aliases: [String]
    let maleRange: [Double]
    let femaleRange: [Double]
    let borderlineHigh: Double?
    let borderlineLow: Double?
    let whatZh: String
    let whatEn: String
    let actionZh: String
    let actionEn: String
    let recheckPriority: String?
    let recheckWeeks: Int?
    let sources: [KBSupplementSource]

    var displayName: String { AppLang.isChinese ? nameZh : nameEn }
    func guidelineRange(sex: String) -> (low: Double, high: Double) {
        let arr = (sex == "female" ? femaleRange : maleRange)
        guard arr.count >= 2 else { return (0, 9999) }
        return (arr[0], arr[1])
    }
}

struct KBRiskRule: Codable, Hashable, Identifiable {
    let id: String
    let trigger: String
    let priority: String        // "mandatory" | "recommended" | "optional"
    let hospitalNameZh: String
    let hospitalNameEn: String
    let fasting: Bool
    let whyZh: String
    let whyEn: String
}

struct KBScreeningRule: Codable, Hashable, Identifiable {
    let id: String
    let minAge: Int
    let sex: String             // "all" | "male" | "female"
    let intervalMonths: Int
    let titleZh: String
    let titleEn: String
    let noteZh: String
    let noteEn: String
    let source: String
}

final class HealthKB: @unchecked Sendable {
    static let shared = HealthKB()

    private struct File: Decodable {
        let version: String
        let checkedAt: String
        let indicators: [KBIndicatorMeta]
        let riskToTests: [KBRiskRule]
        let screening: [KBScreeningRule]
    }

    let version: String
    let checkedAt: String
    let indicators: [KBIndicatorMeta]
    let byId: [String: KBIndicatorMeta]
    let riskRules: [KBRiskRule]
    let screeningRules: [KBScreeningRule]

    private static func resourceURL(name: String, ext: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        for b in Bundle.allBundles where b.bundlePath.hasSuffix(".xctest") {
            if let u = b.url(forResource: name, withExtension: ext) { return u }
        }
        return nil
    }

    init() {
        if let url = Self.resourceURL(name: "health-kb", ext: "json"),
           let data = try? Data(contentsOf: url),
           let f = try? JSONDecoder().decode(File.self, from: data) {
            self.version = f.version
            self.checkedAt = f.checkedAt
            self.indicators = f.indicators
            self.riskRules = f.riskToTests
            self.screeningRules = f.screening
        } else {
            self.version = "2026.12"
            self.checkedAt = "2026-12-07"
            self.indicators = []
            self.riskRules = []
            self.screeningRules = []
        }
        self.byId = Dictionary(uniqueKeysWithValues: self.indicators.map { ($0.id, $0) })
    }

    var footerText: String {
        let mmdd = checkedAt.count >= 10 ? String(checkedAt.suffix(5)) : checkedAt
        if AppLang.isChinese {
            return "资料库 \(version) · 最后核对 \(mmdd)"
        }
        return "Knowledge Base \(version) · Verified \(mmdd)"
    }

    func matchIndicator(name rawName: String) -> KBIndicatorMeta? {
        let cleaned = rawName
            .lowercased()
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        // 1. 完全相等优先
        for ind in indicators {
            if ind.aliases.contains(where: { $0.lowercased() == cleaned })
                || ind.nameZh.lowercased() == cleaned
                || ind.nameEn.lowercased() == cleaned {
                return ind
            }
        }

        // 2. 括号内缩写精确匹配，如 "谷丙转氨酶(ALT)" -> "alt"
        if let open = cleaned.firstIndex(of: "("),
           let close = cleaned[open...].firstIndex(of: ")"),
           close > cleaned.index(after: open) {
            let inside = String(cleaned[cleaned.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            for ind in indicators {
                if ind.aliases.contains(where: { $0.lowercased() == inside }) || ind.id == inside {
                    return ind
                }
            }
        }

        // 3. 最长子串匹配
        var best: (Int, KBIndicatorMeta)? = nil
        for ind in indicators {
            for al in ind.aliases {
                let a = al.lowercased()
                if a.count <= 2 && a.allSatisfy(\.isASCII) {
                    let pat = #"(?<![a-zA-Z0-9])"# + NSRegularExpression.escapedPattern(for: a) + #"(?![a-zA-Z0-9])"#
                    if cleaned.range(of: pat, options: .regularExpression) != nil {
                        if best == nil || a.count > best!.0 { best = (a.count, ind) }
                    }
                } else if cleaned.contains(a) {
                    if best == nil || a.count > best!.0 { best = (a.count, ind) }
                }
            }
        }
        return best?.1
    }
}

// MARK: - 3.2 单位换算与报告行解析器（纯本地代码判断，不用 AI）

enum LabUnitConverter {
    /// 将报告原数值换算到该指标的标准单位（3.2.3 精确系数）
    static func convert(indicatorId: String, value: Double, rawUnit: String, targetUnit: String) -> Double {
        let u = normalizeUnit(rawUnit)
        let t = normalizeUnit(targetUnit)
        if u.isEmpty || u == t { return roundSmart(value) }

        switch indicatorId {
        case "fasting_glucose":
            if u == "mg/dl" && t == "mmol/l" { return roundSmart(value / 18.0) }
            if u == "mmol/l" && t == "mg/dl" { return roundSmart(value * 18.0) }
        case "tc", "ldl", "hdl":
            if u == "mg/dl" && t == "mmol/l" { return roundSmart(value / 38.67) }
            if u == "mmol/l" && t == "mg/dl" { return roundSmart(value * 38.67) }
        case "tg":
            if u == "mg/dl" && t == "mmol/l" { return roundSmart(value / 88.57) }
            if u == "mmol/l" && t == "mg/dl" { return roundSmart(value * 88.57) }
        case "creatinine":
            if u == "mg/dl" && t == "μmol/l" { return roundSmart(value * 88.4) }
            if u == "μmol/l" && t == "mg/dl" { return roundSmart(value / 88.4) }
        case "uric_acid":
            if u == "mg/dl" && t == "μmol/l" { return roundSmart(value * 59.48) }
            if u == "μmol/l" && t == "mg/dl" { return roundSmart(value / 59.48) }
        case "vit_d":
            if u == "nmol/l" && t == "ng/ml" { return ((value / 2.496) * 10).rounded() / 10 }
            if u == "ng/ml" && t == "nmol/l" { return ((value * 2.496) * 10).rounded() / 10 }
        case "hs_crp":
            if u == "mg/dl" && t == "mg/l" { return roundSmart(value * 10.0) }
            if u == "mg/l" && t == "mg/dl" { return roundSmart(value / 10.0) }
        case "ferritin":
            // 1 μg/L == 1 ng/mL
            if (u == "μg/l" || u == "ug/l") && t == "ng/ml" { return roundSmart(value) }
        default:
            break
        }
        return roundSmart(value)
    }

    static func normalizeUnit(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "umol/l", with: "μmol/l")
            .replacingOccurrences(of: "µmol/l", with: "μmol/l")
            .replacingOccurrences(of: "ug/l", with: "μg/l")
            .replacingOccurrences(of: "µg/l", with: "μg/l")
            .replacingOccurrences(of: "uiu/ml", with: "miu/l")
            .replacingOccurrences(of: "μiu/ml", with: "miu/l")
            .replacingOccurrences(of: "×10^9/l", with: "10^9/l")
            .replacingOccurrences(of: "*10^9/l", with: "10^9/l")
            .replacingOccurrences(of: "10e9/l", with: "10^9/l")
    }

    private static func roundSmart(_ v: Double) -> Double {
        (v * 100).rounded() / 100
    }
}

enum LabReportParser {
    // 匹配典型化验单行：项目名 + 结果数值 + 可选箭头 + 可选单位 + 可选参考区间 + 可选箭头
    // 例："谷丙转氨酶(ALT) 68 U/L 9-50 ↑"
    // 例："25-羟基维生素D 35.4 nmol/L"
    // 例："尿酸 456 ↑ μmol/L 208--428"
    private static let lineRegex = try! NSRegularExpression(
        pattern: #"^([^\d<>≤≥↑↓]{2,36}|\d{2}[-]?[^\d<>≤≥↑↓]{2,30}?)\s+([<>]?\s*\d+(?:\.\d+)?)\s*(↑|↓|H|L)?\s*([a-zA-Zμµ%×*^0-9/]+(?:/[a-zA-Z]+|L|mL|dL)?)?\s*(?:(\d+(?:\.\d+)?)\s*(?:-|~|—|–|--|至)\s*(\d+(?:\.\d+)?)|[<>≤≥]\s*(\d+(?:\.\d+)?))?\s*(↑|↓|H|L)?$"#,
        options: []
    )

    static func recognizeImages(_ images: [CGImage], sex: String = "male") async -> [LabIndicatorResult] {
        await Task.detached(priority: .userInitiated) {
            var allLines: [String] = []
            for cg in images {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["zh-Hans", "en-US"]
                req.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                try? handler.perform([req])
                let obs = req.results ?? []
                allLines.append(contentsOf: reconstructTableRows(observations: obs))
            }
            return parse(lines: allLines, sex: sex)
        }.value
    }

    /// PDFKit 逐页渲染成高清图片再走 Vision 识别（3.1）
    static func recognizePDF(url: URL, sex: String = "male") async -> [LabIndicatorResult] {
        guard let doc = PDFDocument(url: url) else { return [] }
        var images: [CGImage] = []
        let pageCount = min(doc.pageCount, 12)
        for i in 0..<pageCount {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.0
            let size = CGSize(width: max(1, box.width * scale), height: max(1, box.height * scale))
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            let ui = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                ctx.cgContext.translateBy(x: 0, y: size.height)
                ctx.cgContext.scaleBy(x: scale, y: -scale)
                page.draw(with: .mediaBox, to: ctx.cgContext)
            }
            if let cg = ui.cgImage {
                images.append(cg)
            }
        }
        return await recognizeImages(images, sex: sex)
    }

    /// 将同一水平行（y 坐标接近）的文本框按 x 从左到右拼成一行化验单文本
    private static func reconstructTableRows(observations: [VNRecognizedTextObservation]) -> [String] {
        struct Box { let x: CGFloat; let y: CGFloat; let text: String }
        let boxes: [Box] = observations.compactMap { o in
            guard let t = o.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
            return Box(x: o.boundingBox.minX, y: o.boundingBox.midY, text: t)
        }
        let sortedY = boxes.sorted { $0.y > $1.y }
        var rows: [[Box]] = []
        for b in sortedY {
            if let idx = rows.indices.last, let refY = rows[idx].first?.y, abs(b.y - refY) < 0.014 {
                rows[idx].append(b)
            } else {
                rows.append([b])
            }
        }
        return rows.map { r in
            r.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ")
        }
    }

    static func parse(text: String, sex: String = "male") -> [LabIndicatorResult] {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parse(lines: lines, sex: sex)
    }

    static func parse(lines: [String], sex: String = "male") -> [LabIndicatorResult] {
        var results: [LabIndicatorResult] = []
        var seenIds = Set<String>()

        for rawLine in lines {
            let line = rawLine
                .replacingOccurrences(of: "\t", with: " ")
                .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = parseSingleLine(line, sex: sex) else { continue }
            if seenIds.insert(parsed.indicatorId).inserted {
                results.append(parsed)
            }
        }
        return results
    }

    static func parseSingleLine(_ line: String, sex: String = "male") -> LabIndicatorResult? {
        let kb = HealthKB.shared
        let ns = line as NSString
        if let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            let rawName = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let valStr = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "").trimmingCharacters(in: .whitespaces)
            guard let rawVal = Double(valStr) else { return nil }

            let flag1 = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : nil
            let rawUnitCandidate = m.range(at: 4).location != NSNotFound ? ns.substring(with: m.range(at: 4)) : ""
            let flag2 = m.range(at: 8).location != NSNotFound ? ns.substring(with: m.range(at: 8)) : nil
            let flag = flag1 ?? flag2

            // 若第 4 组意外捕获成纯数字，不算单位
            let rawUnit = rawUnitCandidate.allSatisfy({ $0.isNumber || $0 == "." }) ? "" : rawUnitCandidate

            var pLow: Double? = nil
            var pHigh: Double? = nil
            if m.range(at: 5).location != NSNotFound, m.range(at: 6).location != NSNotFound {
                pLow = Double(ns.substring(with: m.range(at: 5)))
                pHigh = Double(ns.substring(with: m.range(at: 6)))
            } else if m.range(at: 7).location != NSNotFound, let upper = Double(ns.substring(with: m.range(at: 7))) {
                if line.contains("<") || line.contains("≤") {
                    pLow = 0; pHigh = upper
                } else {
                    pLow = upper
                }
            }

            return evaluateItem(
                rawName: rawName,
                rawValue: rawVal,
                rawUnit: rawUnit,
                printedLowRaw: pLow,
                printedHighRaw: pHigh,
                printedFlag: flag,
                sex: sex,
                kb: kb
            )
        }

        // 宽松兜底：先匹配 KB 别名，再抽行内数字、单位与区间
        guard let meta = kb.matchIndicator(name: line) else { return nil }
        let unitPat = try! NSRegularExpression(pattern: #"(nmol/L|ng/mL|μmol/L|umol/L|mmol/L|mg/dL|mg/L|g/L|U/L|mIU/L|pmol/L|pg/mL|fL|10\^9/L|%)"#, options: [.caseInsensitive])
        let rawUnit: String = {
            if let um = unitPat.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                return ns.substring(with: um.range(at: 1))
            }
            return meta.unit
        }()
        // 去掉名称前缀里的数字（如 "25-羟基维生素D" 中的 25）
        var tail = line
        for al in meta.aliases.sorted(by: { $0.count > $1.count }) {
            if let r = tail.range(of: al, options: .caseInsensitive) {
                tail = String(tail[r.upperBound...])
                break
            }
        }
        let numPat = try! NSRegularExpression(pattern: #"\d+(?:\.\d+)?"#)
        let tailNS = tail as NSString
        let nums = numPat.matches(in: tail, range: NSRange(location: 0, length: tailNS.length)).compactMap {
            Double(tailNS.substring(with: $0.range))
        }
        guard let firstVal = nums.first else { return nil }
        let pLow: Double? = nums.count >= 3 ? nums[1] : nil
        let pHigh: Double? = nums.count >= 3 ? nums[2] : nil
        let flag: String? = tail.contains("↑") ? "↑" : (tail.contains("↓") ? "↓" : nil)

        return evaluateItem(
            rawName: meta.displayName,
            rawValue: firstVal,
            rawUnit: rawUnit,
            printedLowRaw: pLow,
            printedHighRaw: pHigh,
            printedFlag: flag,
            sex: sex,
            kb: kb
        )
    }

    static func evaluateItem(
        rawName: String,
        rawValue: Double,
        rawUnit: String,
        printedLowRaw: Double?,
        printedHighRaw: Double?,
        printedFlag: String?,
        sex: String,
        kb: HealthKB = .shared
    ) -> LabIndicatorResult? {
        let matched = kb.matchIndicator(name: rawName)
        // 若既未命中知识库，也没有印参考区间，跳过噪声行
        if matched == nil && printedLowRaw == nil && printedHighRaw == nil {
            return nil
        }

        let indId = matched?.id ?? "custom_" + rawName.lowercased().filter { $0.isLetter || $0.isNumber }
        let targetUnit = matched?.unit ?? (rawUnit.isEmpty ? "" : rawUnit)
        let effectiveRawUnit = rawUnit.isEmpty ? targetUnit : rawUnit

        let stdVal = LabUnitConverter.convert(indicatorId: indId, value: rawValue, rawUnit: effectiveRawUnit, targetUnit: targetUnit)
        let stdLow = printedLowRaw.map { LabUnitConverter.convert(indicatorId: indId, value: $0, rawUnit: effectiveRawUnit, targetUnit: targetUnit) }
        let stdHigh = printedHighRaw.map { LabUnitConverter.convert(indicatorId: indId, value: $0, rawUnit: effectiveRawUnit, targetUnit: targetUnit) }

        let status = judgeStatus(
            value: stdVal,
            printedLow: stdLow,
            printedHigh: stdHigh,
            meta: matched,
            sex: sex
        )

        var diffNote: String? = nil
        if let meta = matched, let pLo = stdLow, let pHi = stdHigh {
            let g = meta.guidelineRange(sex: sex)
            if abs(pLo - g.low) > 0.5 || abs(pHi - g.high) > 0.5 {
                let srcName = meta.sources.first?.displayName ?? "国家标准/指南"
                diffNote = AppLang.isChinese
                    ? "报告参考区间 \(fmtNum(pLo))–\(fmtNum(pHi)) \(targetUnit)，\(srcName) 成人区间为 \(fmtNum(g.low))–\(fmtNum(g.high)) \(targetUnit)"
                    : "Report range \(fmtNum(pLo))–\(fmtNum(pHi)) \(targetUnit) differs from guideline \(fmtNum(g.low))–\(fmtNum(g.high)) \(targetUnit)"
            }
        }

        return LabIndicatorResult(
            indicatorId: indId,
            name: matched?.displayName ?? rawName,
            system: matched?.system ?? .blood,
            rawValue: rawValue,
            rawUnit: effectiveRawUnit,
            value: stdVal,
            unit: targetUnit,
            printedLow: stdLow,
            printedHigh: stdHigh,
            printedFlag: printedFlag,
            status: status,
            rangeDiffNote: diffNote
        )
    }

    /// 3.2.4 优先用报告自己印的参考范围判断；无印制范围时用 health-kb.json 国标/指南（支持临界区间）
    static func judgeStatus(
        value: Double,
        printedLow: Double?,
        printedHigh: Double?,
        meta: KBIndicatorMeta?,
        sex: String
    ) -> LabStatus {
        if printedLow != nil || printedHigh != nil {
            if let lo = printedLow, value < lo - 1e-6 {
                return .low
            }
            if let hi = printedHigh, value > hi + 1e-6 {
                return .high
            }
            // 在报告正常范围内，但若指南标记为边缘升高/不足（如维 D 20–30、LDL 3.4–4.1），标临界提醒
            if let meta {
                let g = meta.guidelineRange(sex: sex)
                if value < g.low - 1e-6 || value > g.high + 1e-6 {
                    return .borderline
                }
            }
            return .normal
        }

        guard let meta else { return .normal }
        let g = meta.guidelineRange(sex: sex)
        if value < g.low - 1e-6 {
            if let bLow = meta.borderlineLow, value >= bLow - 1e-6 {
                return .borderline
            }
            return .low
        }
        if value > g.high + 1e-6 {
            if let bHigh = meta.borderlineHigh, value <= bHigh + 1e-6 {
                return .borderline
            }
            return .high
        }
        return .normal
    }
}

// MARK: - 3.7 血液年龄 PhenoAge（Levine et al., Aging 2018）

struct PhenoAgeResult: Equatable {
    struct InputItem: Identifiable, Equatable {
        var id: String { indicatorId }
        let indicatorId: String
        let name: String
        let value: Double
        let unit: String
    }

    let phenoAge: Double?
    let chronologicalAge: Int
    let delta: Double?              // phenoAge - chronologicalAge（负数代表更年轻）
    let presentInputs: [InputItem]
    let missingNames: [String]
    let missingIds: [String]
}

enum PhenoAgeCalculator {
    static let requiredIds: [(id: String, nameZh: String, nameEn: String)] = [
        ("albumin", "白蛋白", "Albumin"),
        ("creatinine", "肌酐", "Creatinine"),
        ("fasting_glucose", "空腹血糖", "Fasting Glucose"),
        ("hs_crp", "超敏 CRP", "hs-CRP"),
        ("lymphocyte_pct", "淋巴细胞 %", "Lymphocyte %"),
        ("mcv", "平均红细胞体积 MCV", "MCV"),
        ("rdw", "红细胞分布宽度 RDW", "RDW"),
        ("alp", "碱性磷酸酶 ALP", "ALP"),
        ("wbc", "白细胞计数 WBC", "WBC"),
    ]

    /// 纯数学公式（输入单位：alb g/L, crea μmol/L, glu mmol/L, crpMgdL mg/dL, lymPct %, mcv fL, rdw %, alp U/L, wbc 10^9/L, age 岁）
    static func computeFormula(
        albuminGL: Double,
        creatinineUmolL: Double,
        glucoseMmolL: Double,
        crpMgdL: Double,
        lymphocytePct: Double,
        mcvFL: Double,
        rdwPct: Double,
        alpUL: Double,
        wbc10e9L: Double,
        age: Double
    ) -> Double {
        let safeCRP = max(crpMgdL, 0.0001)
        let xb = -19.907
            - 0.0336 * albuminGL
            + 0.0095 * creatinineUmolL
            + 0.1953 * glucoseMmolL
            + 0.0954 * log(safeCRP)
            - 0.0120 * lymphocytePct
            + 0.0268 * mcvFL
            + 0.3306 * rdwPct
            + 0.00188 * alpUL
            + 0.0554 * wbc10e9L
            + 0.0804 * age
        let gamma = 0.0076927
        // ln(1 - M) = -exp(xb) * (exp(120 * gamma) - 1) / gamma
        let lnOneMinusM = -exp(xb) * (exp(120.0 * gamma) - 1.0) / gamma
        let pheno = 141.50225 + log(-0.00553 * lnOneMinusM) / 0.090165
        return (pheno * 10).rounded() / 10
    }

    static func evaluate(report: LabReport) -> PhenoAgeResult {
        let map = Dictionary(uniqueKeysWithValues: report.items.map { ($0.indicatorId, $0) })
        var present: [PhenoAgeResult.InputItem] = []
        var missingNames: [String] = []
        var missingIds: [String] = []

        for req in requiredIds {
            if let item = map[req.id] {
                present.append(
                    PhenoAgeResult.InputItem(
                        indicatorId: req.id,
                        name: AppLang.isChinese ? req.nameZh : req.nameEn,
                        value: item.value,
                        unit: item.unit
                    )
                )
            } else {
                missingIds.append(req.id)
                missingNames.append(AppLang.isChinese ? req.nameZh : req.nameEn)
            }
        }

        guard missingIds.isEmpty,
              let alb = map["albumin"]?.value,
              let crea = map["creatinine"]?.value,
              let glu = map["fasting_glucose"]?.value,
              let crpItem = map["hs_crp"],
              let lym = map["lymphocyte_pct"]?.value,
              let mcv = map["mcv"]?.value,
              let rdw = map["rdw"]?.value,
              let alp = map["alp"]?.value,
              let wbc = map["wbc"]?.value else {
            return PhenoAgeResult(
                phenoAge: nil,
                chronologicalAge: report.age,
                delta: nil,
                presentInputs: present,
                missingNames: missingNames,
                missingIds: missingIds
            )
        }

        // 报告中 hs-CRP 标准存储为 mg/L，PhenoAge 公式输入要求 mg/dL（÷10）
        let crpMgdL = LabUnitConverter.normalizeUnit(crpItem.unit) == "mg/dl" ? crpItem.value : (crpItem.value / 10.0)
        let ageVal = computeFormula(
            albuminGL: alb,
            creatinineUmolL: crea,
            glucoseMmolL: glu,
            crpMgdL: crpMgdL,
            lymphocytePct: lym,
            mcvFL: mcv,
            rdwPct: rdw,
            alpUL: alp,
            wbc10e9L: wbc,
            age: Double(report.age)
        )
        let delta = ((ageVal - Double(report.age)) * 10).rounded() / 10
        return PhenoAgeResult(
            phenoAge: ageVal,
            chronologicalAge: report.age,
            delta: delta,
            presentInputs: present,
            missingNames: [],
            missingIds: []
        )
    }
}

// MARK: - 3.3 「训练怎么调」（结合训练记录 + 补剂柜 + Apple 健康）

struct TrainingHealthAdvice: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
}

struct HealthKitSnapshot: Equatable {
    var avgDaylightMinutes7d: Double? = nil
    var avgWaterML7d: Double? = nil
    var avgSleepHours7d: Double? = nil
}

enum HealthTrainingAdvisor {
    static func generate(
        report: LabReport,
        workouts: [Workout],
        supplements: [Supplement],
        weights: [WeightRow],
        healthSnap: HealthKitSnapshot = HealthKitSnapshot()
    ) -> [TrainingHealthAdvice] {
        let byId = Dictionary(uniqueKeysWithValues: report.items.map { ($0.indicatorId, $0) })
        var out: [TrainingHealthAdvice] = []
        let drawTime = report.drawDate

        // 1. 抽血前 72 小时内有大重量训练（≥15 组或练腿）且 ALT / AST / CK 偏高
        let enzymeElevated = ["alt", "ast", "ck"].contains { key in
            if let it = byId[key] { return it.status == .high || it.status == .borderline }
            return false
        }
        if enzymeElevated {
            let recentHeavy = workouts
                .compactMap { w -> (workout: Workout, hoursBefore: Int)? in
                    let wDate: Date = {
                        if w.createdAt > 0 {
                            let ts = Date(timeIntervalSince1970: w.createdAt / 1000)
                            // 若 createdAt 与 w.date 在同一天则用精确时间，否则按当天 18:00 估算
                            if Day.str(ts) == w.date { return ts }
                        }
                        return Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Day.date(w.date)) ?? Day.date(w.date)
                    }()
                    let diffSec = drawTime.timeIntervalSince(wDate)
                    guard diffSec > 0 && diffSec <= 72 * 3600 else { return nil }
                    let hasLeg = w.parts.contains("腿") || w.exercises.contains { Parts.of($0.name) == "腿" }
                    let isHeavy = w.setCount >= 15 || hasLeg
                    guard isHeavy else { return nil }
                    return (w, max(1, Int((diffSec / 3600).rounded())))
                }
                .min(by: { $0.hoursBefore < $1.hoursBefore })

            if let hit = recentHeavy {
                let partStr = hit.workout.parts.isEmpty ? DataVocab.part("腿") : DataVocab.partsJoined(hit.workout.parts)
                let title = AppLang.isChinese ? "转氨酶/肌酶升高：可能是练出来的" : "Elevated Enzymes: Likely Exercise-Induced"
                let detail = AppLang.isChinese
                    ? "可能是练出来的：抽血前 \(hit.hoursBefore) 小时练了\(partStr)，复查前停练 3 天、空腹去抽。"
                    : "Likely from training: you trained \(partStr) \(hit.hoursBefore)h before blood draw. Rest 3 days and retest fasting."
                out.append(TrainingHealthAdvice(id: "exercise_enzyme", title: title, detail: detail))
            }
        }

        // 2. 肌酐偏高 + 补剂柜里有肌酸或体重大（≥ 80 kg）
        if let crea = byId["creatinine"], crea.status == .high || crea.status == .borderline {
            let takingCreatine = supplements.contains { $0.active && $0.nutrients.contains { $0.key == "creatine" } }
            let latestKg = weights.sorted(by: { $0.date < $1.date }).last?.kg ?? 0
            if takingCreatine || latestKg >= 80 {
                out.append(
                    TrainingHealthAdvice(
                        id: "creatinine_creatine",
                        title: AppLang.isChinese ? "肌酐偏高与肌酸/肌肉量" : "Creatinine vs. Creatine & Muscle Mass",
                        detail: AppLang.isChinese
                            ? "肌酸和肌肉量会让肌酐偏高，建议加查胱抑素 C（不受肌肉量与肌酸干扰）。"
                            : "Creatine and high muscle mass raise serum creatinine; order Cystatin C to check true kidney function."
                    )
                )
            }
        }

        // 3. 血红蛋白略低 + 近 4 周训练量大 / 铁蛋白 < 30 ng/mL
        let from28 = Day.add(report.date, -28)
        let recent4w = workouts.filter { $0.date >= from28 && $0.date <= report.date }
        let cardioMin4w = recent4w.reduce(0.0) { $0 + $1.cardioMin }
        if let hb = byId["hb"], (hb.status == .low || hb.status == .borderline), (recent4w.count >= 12 || cardioMin4w >= 120) {
            out.append(
                TrainingHealthAdvice(
                    id: "sports_dilution",
                    title: AppLang.isChinese ? "血红蛋白偏低：先区分运动性稀释与缺铁" : "Low Hemoglobin: Dilution vs. Iron Depletion",
                    detail: AppLang.isChinese
                        ? "近 4 周训练量较大，可能是运动性血液稀释，建议先查血清铁蛋白确认铁储备。"
                        : "High 4-week training load can expand plasma volume; check serum ferritin to rule out iron depletion."
                )
            )
        }
        if let fer = byId["ferritin"], fer.value < 30.0 {
            out.append(
                TrainingHealthAdvice(
                    id: "sports_ferritin",
                    title: AppLang.isChinese ? "运动人群铁储备偏低" : "Low Iron Stores for Lifters",
                    detail: AppLang.isChinese
                        ? "铁蛋白 \(fmtNum(fer.value)) ng/mL（< 30），运动人群容易早疲劳、恢复慢；可适当减大有氧冲击并在医生指导下补铁。"
                        : "Ferritin is \(fmtNum(fer.value)) ng/mL (<30), which can impair recovery and work capacity."
                )
            )
        }

        // 4. 维 D 偏低 + Apple 健康近 7 天日照时间少
        if let vd = byId["vit_d"], vd.status == .low || vd.status == .borderline {
            if let sun = healthSnap.avgDaylightMinutes7d, sun < 25 {
                out.append(
                    TrainingHealthAdvice(
                        id: "vitd_daylight",
                        title: AppLang.isChinese ? "维 D 偏低且日照不足" : "Low Vitamin D & Limited Daylight",
                        detail: AppLang.isChinese
                            ? "Apple 健康记录近 7 天日均日照仅 \(Int(sun.rounded())) 分钟；建议每天户外日照 15–20 分钟并随餐补充维 D3。"
                            : "Apple Health shows \(Int(sun.rounded())) min/day daylight over 7 days; add brief outdoor sun and Vitamin D3 with meals."
                    )
                )
            } else {
                out.append(
                    TrainingHealthAdvice(
                        id: "vitd_low",
                        title: AppLang.isChinese ? "补充维 D 支持肌肉与骨骼恢复" : "Restore Vitamin D for Muscle & Bone",
                        detail: AppLang.isChinese
                            ? "25-羟维 D 仅 \(fmtNum(vd.value)) ng/mL；可随有油的一餐补充维 D3 1000–2000 IU/天，3 个月后复查。"
                            : "25(OH)D is \(fmtNum(vd.value)) ng/mL; consider 1000–2000 IU/day Vitamin D3 with a fat-containing meal."
                    )
                )
            }
        }

        // 5. 尿酸偏高 → 喝水（有 Apple 健康饮水数据就带数字，没有就不显示数字）、少啤酒
        if let ua = byId["uric_acid"], ua.status == .high || ua.status == .borderline {
            let detail: String = {
                if let water = healthSnap.avgWaterML7d, water > 0 {
                    return AppLang.isChinese
                        ? "近期日均饮水 \(Int(water.rounded())) mL，建议提高到 2000–2500 mL/天、练后及时补水，少喝啤酒与含果糖饮料。"
                        : "Recent water intake averages \(Int(water.rounded())) mL/day; aim for 2000–2500 mL/day and avoid beer & sugary drinks."
                }
                return AppLang.isChinese
                    ? "每天多喝水（2000–2500 mL）、大强度训练后及时补水促进排泄，少喝啤酒与含果糖饮料。"
                    : "Stay well hydrated (2000–2500 mL/day), rehydrate promptly after heavy lifting, and cut beer & sugary drinks."
            }()
            out.append(
                TrainingHealthAdvice(
                    id: "uric_acid_hydration",
                    title: AppLang.isChinese ? "尿酸偏高：补水与饮食调整" : "Elevated Uric Acid: Hydration & Diet",
                    detail: detail
                )
            )
        }

        return out
    }

    /// 3.3 模板拼句总结（不用 AI）
    static func oneLineSummary(for report: LabReport) -> String {
        let abn = report.abnormalItems
        if abn.isEmpty {
            return AppLang.isChinese ? "全部 \(report.items.count) 项指标都在参考范围内，继续保持。" : "All \(report.items.count) biomarkers are within reference range."
        }
        let names = abn.prefix(3).map(\.name).joined(separator: AppLang.isChinese ? "、" : ", ")
        let suffix = abn.count > 3 ? (AppLang.isChinese ? " 等 \(abn.count) 项" : " (+\(abn.count - 3) more)") : ""
        return AppLang.isChinese ? "重点关注 \(names)\(suffix)，其余指标正常。" : "Focus on \(names)\(suffix); other markers look good."
    }
}

// MARK: - 3.5 复查清单 + 3.6 体检前清单 + 3.8 改善计划 + 3.9 体检日历生成器

struct RecheckItem: Identifiable, Equatable {
    var id: String { indicatorId }
    let indicatorId: String
    let name: String
    let priority: String        // "mandatory" | "recommended" | "optional"
    let recheckDate: String
    let reason: String

    var priorityTitle: String {
        switch priority {
        case "mandatory": return AppLang.isChinese ? "必做" : String(localized: "Must Recheck")
        case "recommended": return AppLang.isChinese ? "建议" : String(localized: "Recommended")
        default: return AppLang.isChinese ? "可选" : String(localized: "Optional")
        }
    }
}

struct PreCheckupTestItem: Identifiable, Equatable {
    let id: String
    let hospitalName: String
    let priority: String
    let fasting: Bool
    let why: String

    var priorityTitle: String {
        switch priority {
        case "mandatory": return AppLang.isChinese ? "必查" : String(localized: "Essential")
        case "recommended": return AppLang.isChinese ? "建议" : String(localized: "Recommended")
        default: return AppLang.isChinese ? "可选" : String(localized: "Optional")
        }
    }
}

struct PreCheckupPauseItem: Identifiable, Equatable {
    let id: String
    let title: String
    let stopDateText: String
    let notifyDate: Date?
    let detail: String
}

struct ScreeningScheduleItem: Identifiable, Equatable {
    let id: String
    let title: String
    let dueDate: String
    let note: String
    let source: String
}

enum HealthPlanner {
    static func buildRecheckList(for report: LabReport) -> [RecheckItem] {
        let kb = HealthKB.shared
        let order: [String: Int] = ["mandatory": 0, "recommended": 1, "optional": 2]
        return report.abnormalItems.map { item in
            let meta = kb.byId[item.indicatorId]
            let prio: String = {
                if item.status == .borderline { return "recommended" }
                return meta?.recheckPriority ?? "recommended"
            }()
            let weeks = meta?.recheckWeeks ?? 8
            let due = Day.add(report.date, weeks * 7)
            let reason = meta.map { AppLang.isChinese ? $0.actionZh : $0.actionEn }
                ?? (AppLang.isChinese ? "上次结果\(item.status.title)（\(fmtNum(item.value)) \(item.unit)），建议复核趋势" : "Previous result was \(item.status.title.lowercased())")
            return RecheckItem(
                indicatorId: item.indicatorId,
                name: item.name,
                priority: prio,
                recheckDate: due,
                reason: reason
            )
        }
        .sorted { (order[$0.priority] ?? 9) < (order[$1.priority] ?? 9) }
    }

    static func buildPreCheckup(
        profile: PreCheckupProfile,
        latestReport: LabReport?,
        workouts: [Workout],
        supplements: [Supplement]
    ) -> (tests: [PreCheckupTestItem], pauses: [PreCheckupPauseItem]) {
        let kb = HealthKB.shared
        let from28 = Day.add(Day.today, -28)
        let weeklyWorkouts = Double(Set(workouts.filter { $0.date >= from28 }.map(\.date)).count) / 4.0
        let takingCreatine = supplements.contains { $0.active && $0.nutrients.contains { $0.key == "creatine" } }
        let takingIron = supplements.contains { $0.active && $0.nutrients.contains { $0.key == "iron" } }
        let takingB = profile.takingBiotinOrBComplex || supplements.contains {
            $0.active && $0.nutrients.contains { ["b6", "b12", "folate"].contains($0.key) }
        }

        let lowVitDPrev = latestReport?.items.contains { $0.indicatorId == "vit_d" && $0.status != .normal } ?? false
        let phenoGap: Bool = {
            guard let r = latestReport else { return true }
            return !PhenoAgeCalculator.evaluate(report: r).missingIds.isEmpty
        }()

        var activeTriggers = Set<String>()
        if lowVitDPrev || profile.lowSunlight { activeTriggers.insert("lowVitDOrLowSun") }
        if weeklyWorkouts >= 4.0 { activeTriggers.insert("frequentTraining") }
        if profile.vegetarian || profile.takingMetformin || profile.takingPPI { activeTriggers.insert("b12Risk") }
        if takingCreatine { activeTriggers.insert("takingCreatine") }
        if phenoGap { activeTriggers.insert("phenoAgeGap") }
        if profile.fatigueOrHairLoss || (profile.sex == "female" && profile.heavyMenstrualFlow) {
            activeTriggers.insert("ironLossOrFatigue")
        }
        if profile.sex == "female" && profile.takingOralContraceptive {
            activeTriggers.insert("oralContraceptive")
        }

        let prioRank: [String: Int] = ["mandatory": 0, "recommended": 1, "optional": 2]
        let tests: [PreCheckupTestItem] = kb.riskRules
            .filter { activeTriggers.contains($0.trigger) }
            .map { r in
                PreCheckupTestItem(
                    id: r.id,
                    hospitalName: AppLang.isChinese ? r.hospitalNameZh : r.hospitalNameEn,
                    priority: r.priority,
                    fasting: r.fasting,
                    why: AppLang.isChinese ? r.whyZh : r.whyEn
                )
            }
            .sorted { (prioRank[$0.priority] ?? 9) < (prioRank[$1.priority] ?? 9) }

        // 抽血前要停（按体检日期自动排具体日期）
        let exam = profile.examDate
        let stop3d = Day.add(exam, -3)
        let stop2d = Day.add(exam, -2)
        let stop1d = Day.add(exam, -1)

        var pauses: [PreCheckupPauseItem] = [
            PreCheckupPauseItem(
                id: "pause_heavy_lifting",
                title: AppLang.isChinese ? "停大重量力量训练 3 天" : "Pause Heavy Lifting (3 days)",
                stopDateText: AppLang.isChinese ? "\(Day.shortDate(stop3d)) 起停练" : "From \(Day.shortDate(stop3d))",
                notifyDate: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Day.date(stop3d)),
                detail: AppLang.isChinese ? "防止肌肉微损伤导致 ALT、AST、肌酸激酶（CK）假性偏高" : "Prevents transient ALT, AST, and CK spikes from muscle micro-damage"
            )
        ]

        if takingCreatine {
            pauses.append(
                PreCheckupPauseItem(
                    id: "pause_creatine",
                    title: AppLang.isChinese ? "停肌酸补剂 3 天" : "Pause Creatine (3 days)",
                    stopDateText: AppLang.isChinese ? "\(Day.shortDate(stop3d)) 起暂停" : "From \(Day.shortDate(stop3d))",
                    notifyDate: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Day.date(stop3d)),
                    detail: AppLang.isChinese ? "减少外源肌酸对血肌酐读数的干扰" : "Reduces exogenous creatine elevation on serum creatinine"
                )
            )
        }

        if takingB {
            pauses.append(
                PreCheckupPauseItem(
                    id: "pause_biotin",
                    title: AppLang.isChinese ? "停生物素 / 复合维生素 B 2–3 天" : "Pause Biotin / B-Complex (2–3 days)",
                    stopDateText: AppLang.isChinese ? "\(Day.shortDate(stop2d)) 起暂停" : "From \(Day.shortDate(stop2d))",
                    notifyDate: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Day.date(stop2d)),
                    detail: AppLang.isChinese ? "生物素会干扰甲功（TSH/FT4）和激素的免疫化学检测读数" : "Biotin interferes with thyroid and hormone immunoassays"
                )
            )
        }

        if takingIron {
            pauses.append(
                PreCheckupPauseItem(
                    id: "pause_iron",
                    title: AppLang.isChinese ? "停铁剂 24 小时" : "Pause Iron Supplements (24h)",
                    stopDateText: AppLang.isChinese ? "\(Day.shortDate(stop1d)) 起暂停" : "From \(Day.shortDate(stop1d))",
                    notifyDate: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Day.date(stop1d)),
                    detail: AppLang.isChinese ? "避免刚吃的铁剂把血清铁与转铁蛋白饱和度拉高" : "Avoids transient serum iron spike from recent dose"
                )
            )
        }

        pauses.append(
            PreCheckupPauseItem(
                id: "fasting_22",
                title: AppLang.isChinese ? "前一晚 22:00 后禁食（可少量白水）" : "Fast After 22:00 Night Before",
                stopDateText: "\(Day.shortDate(stop1d)) 22:00",
                notifyDate: Calendar.current.date(bySettingHour: 21, minute: 30, second: 0, of: Day.date(stop1d)),
                detail: profile.sex == "male" && profile.checkTestosterone
                    ? (AppLang.isChinese ? "查睾酮请安排在早上 7:00–10:00 抽血（晨峰最准）" : "Draw testosterone between 7:00–10:00 AM for morning peak")
                    : (AppLang.isChinese ? "空腹 8–12 小时保证血糖、甘油三酯、肝胆指标准确" : "8–12h fast ensures accurate glucose and triglycerides")
            )
        )

        return (tests, pauses)
    }

    /// 3.8 从异常项一键生成 8 周改善计划
    static func buildImprovementPlan(from report: LabReport, supplements: [Supplement]) -> HealthImprovementPlan {
        var goals: [HealthImprovementPlan.Goal] = []
        var tasks: [HealthImprovementPlan.DailyTask] = []
        var seenTaskIds = Set<String>()

        func addTask(_ id: String, _ titleZh: String, _ titleEn: String, _ subZh: String, _ subEn: String, _ kind: HealthImprovementPlan.DailyTask.Kind) {
            guard seenTaskIds.insert(id).inserted else { return }
            tasks.append(
                HealthImprovementPlan.DailyTask(
                    id: id,
                    title: AppLang.isChinese ? titleZh : titleEn,
                    subtitle: AppLang.isChinese ? subZh : subEn,
                    kind: kind
                )
            )
        }

        for item in report.abnormalItems {
            switch item.indicatorId {
            case "vit_d":
                goals.append(.init(indicatorId: "vit_d", title: AppLang.isChinese ? "25-羟维 D ≥ 30 ng/mL" : "25(OH)D ≥ 30 ng/mL", baselineValue: item.value, targetText: "≥ 30 ng/mL", targetBelow: false, targetThreshold: 30, unit: "ng/mL"))
                addTask("daylight_20", "户外日照 20 分钟", "20 min Outdoor Daylight", "连接 Apple 健康日照时间自动打勾", "Auto-checked from Apple Health time in daylight", .daylight)
                addTask("supp_vitd", "随餐补充维生素 D3", "Take Vitamin D3 with Meal", "从补剂柜同步打卡", "Synced with Supplements Cabinet", .supplement)
            case "uric_acid":
                goals.append(.init(indicatorId: "uric_acid", title: AppLang.isChinese ? "尿酸 < 420 μmol/L" : "Uric Acid < 420 μmol/L", baselineValue: item.value, targetText: "< 420 μmol/L", targetBelow: true, targetThreshold: 420, unit: "μmol/L"))
                addTask("water_2200", "每日饮水 ≥ 2200 mL", "Drink ≥ 2200 mL Water", "读取 Apple 健康饮水或手动打勾，少啤酒果糖", "Auto-checked from Apple Health water intake", .water)
            case "ldl", "tc", "tg":
                let thresh = item.indicatorId == "ldl" ? 3.4 : (item.indicatorId == "tg" ? 1.7 : 5.2)
                goals.append(.init(indicatorId: item.indicatorId, title: "\(item.name) < \(fmtNum(thresh)) \(item.unit)", baselineValue: item.value, targetText: "< \(fmtNum(thresh)) \(item.unit)", targetBelow: true, targetThreshold: thresh, unit: item.unit))
                addTask("cardio_zone2", "每周 3 次 30 分钟有氧 + 控饱和脂肪", "3×30 min Cardio + Cut Saturated Fat", "训练日后顺带做 20–30 分钟坡度走或单车", "Incline walk or bike after strength sessions", .training)
            case "fasting_glucose", "hba1c":
                let thresh = item.indicatorId == "hba1c" ? 5.7 : 6.1
                goals.append(.init(indicatorId: item.indicatorId, title: "\(item.name) < \(fmtNum(thresh)) \(item.unit)", baselineValue: item.value, targetText: "< \(fmtNum(thresh)) \(item.unit)", targetBelow: true, targetThreshold: thresh, unit: item.unit))
                addTask("postmeal_walk", "餐后快走 15 分钟 + 规律抗阻训练", "15 min Post-Meal Walk + Strength Training", "肌肉收缩可直接提升葡萄糖摄取", "Skeletal muscle contraction clears post-meal glucose", .training)
            case "ferritin", "hb":
                let thresh = item.indicatorId == "ferritin" ? 30.0 : (report.sex == "female" ? 115.0 : 130.0)
                goals.append(.init(indicatorId: item.indicatorId, title: "\(item.name) ≥ \(fmtNum(thresh)) \(item.unit)", baselineValue: item.value, targetText: "≥ \(fmtNum(thresh)) \(item.unit)", targetBelow: false, targetThreshold: thresh, unit: item.unit))
                addTask("iron_intake", "红肉/补铁搭配维 C，错开咖啡浓茶", "Heme Iron / Iron + Vit C Away from Coffee", "咖啡和浓茶与补铁间隔 1 小时以上", "Separate coffee/tea from iron by ≥1 hour", .supplement)
            case "alt", "ast":
                let thresh = report.sex == "female" ? 40.0 : 50.0
                goals.append(.init(indicatorId: item.indicatorId, title: "\(item.name) ≤ \(fmtNum(thresh)) U/L", baselineValue: item.value, targetText: "≤ \(fmtNum(thresh)) U/L", targetBelow: true, targetThreshold: thresh, unit: "U/L"))
                addTask("liver_rest", "控酒少熬夜，复查前停大重量 3 天", "Zero Alcohol & Rest 3d Before Retest", "避免抽血前大重量练腿干扰肝酶读数", "Avoid heavy leg sessions within 72h of blood draw", .habit)
            default:
                break
            }
        }

        // 把补剂柜里的 active 补剂也带入每日任务
        if !supplements.filter(\.active).isEmpty {
            addTask("cabinet_all", "按时完成补剂柜今日打卡", "Complete Today's Supplements", "补剂柜全部勾完自动联动完成", "Auto-completed when today's cabinet slots are taken", .supplement)
        }
        if tasks.isEmpty {
            addTask("keep_routine", "保持每周规律力量训练与充足睡眠", "Maintain Weekly Strength & Sleep", "8 周后按期复核关键指标", "Recheck key biomarkers in 8 weeks", .training)
        }

        let start = Day.today
        let end = Day.add(start, 56)
        return HealthImprovementPlan(
            sourceReportId: report.id,
            startDate: start,
            endDate: end,
            goals: goals,
            tasks: tasks
        )
    }

    /// 新报告进来后与正在执行的 8 周计划对比（「计划有效：尿酸 436 → 398」）
    static func evaluatePlanProgress(plan: HealthImprovementPlan, newerReport: LabReport) -> [String] {
        let map = Dictionary(uniqueKeysWithValues: newerReport.items.map { ($0.indicatorId, $0) })
        var messages: [String] = []
        for g in plan.goals {
            guard let cur = map[g.indicatorId] else { continue }
            let improved = g.targetBelow ? (cur.value < g.baselineValue - 0.01) : (cur.value > g.baselineValue + 0.01)
            let reached = g.targetBelow ? (cur.value <= g.targetThreshold) : (cur.value >= g.targetThreshold)
            let name = cur.name
            if reached || improved {
                let prefix = reached
                    ? (AppLang.isChinese ? "已达标" : "Goal reached")
                    : (AppLang.isChinese ? "计划有效" : "Improving")
                messages.append("\(prefix)：\(name) \(fmtNum(g.baselineValue)) → \(fmtNum(cur.value)) \(g.unit)")
            }
        }
        return messages
    }

    /// 3.9 体检日历生成
    static func buildScreeningSchedule(age: Int, sex: String, latestReport: LabReport?) -> [ScreeningScheduleItem] {
        let kb = HealthKB.shared
        let baseDate = latestReport?.date ?? Day.today
        var list: [ScreeningScheduleItem] = []

        if let r = latestReport {
            let rechecks = buildRecheckList(for: r)
            if let earliest = rechecks.map(\.recheckDate).min() {
                let names = rechecks.prefix(3).map(\.name).joined(separator: AppLang.isChinese ? "、" : ", ")
                list.append(
                    ScreeningScheduleItem(
                        id: "abnormal_recheck",
                        title: AppLang.isChinese ? "异常项专项复查（\(names)）" : "Abnormal Biomarker Recheck (\(names))",
                        dueDate: earliest,
                        note: AppLang.isChinese ? "复查前停大重量训练 3 天，空腹抽血" : "Pause heavy lifting 3 days prior and fast overnight",
                        source: AppLang.isChinese ? "基于最近一份体检报告生成" : "Based on latest lab report"
                    )
                )
            }
        }

        for rule in kb.screeningRules {
            guard age >= rule.minAge else { continue }
            guard rule.sex == "all" || rule.sex == sex else { continue }
            let due = Day.add(baseDate, rule.intervalMonths * 30)
            list.append(
                ScreeningScheduleItem(
                    id: rule.id,
                    title: AppLang.isChinese ? rule.titleZh : rule.titleEn,
                    dueDate: due,
                    note: AppLang.isChinese ? rule.noteZh : rule.noteEn,
                    source: rule.source
                )
            )
        }
        return list.sorted { $0.dueDate < $1.dueDate }
    }
}
