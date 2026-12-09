import CoreGraphics
import Foundation
import ImageIO
import UIKit
import Vision

/// 器械本地识别候选整理与名称本地化
enum MachineCandidates {
    /// 最高把握低于此阈值时不列候选，直接走手动填写
    static let minTopConfidence: Double = 0.30

    /// 取按把握从高到低排好的前 3 个候选；不足 3 个返回实际数量；最高 < 30% 时返回空
    static func top3(_ preds: [EquipmentPrediction]) -> [EquipmentPrediction] {
        let sorted = preds.sorted { $0.confidence > $1.confidence }
        guard let best = sorted.first, best.confidence >= minTopConfidence else {
            return []
        }
        return Array(sorted.prefix(3))
    }

    /// 模型类别英文翻译（中文环境直接显示类别原文，英文环境优先翻译，找不到显示原文）
    static let labelEnglishMap: [String: String] = [
        "卧推架": "Bench Press Rack",
        "史密斯机": "Smith Machine",
        "坐姿推胸": "Seated Chest Press",
        "坐姿推胸机": "Seated Chest Press",
        "提踵机": "Calf Raise Machine",
        "深蹲架": "Squat Rack",
        "罗马椅": "Roman Chair",
        "腿弯举": "Leg Curl Machine",
        "高位下拉": "Lat Pulldown Machine",
        "龙门架绳索": "Cable Machine",
        "蝴蝶机": "Pec Deck",
        "蝴蝶机夹胸": "Pec Deck Fly",
        "坐姿划船": "Seated Row Machine",
        "坐姿肩推": "Shoulder Press Machine",
        "腿屈伸": "Leg Extension Machine",
        "倒蹬腿举": "Leg Press Machine",
        "哈克深蹲": "Hack Squat Machine",
        "T杠划船": "T-Bar Row Machine",
    ]

    static func displayName(
        for label: String,
        profile: MachineProfile? = nil,
        isChinese: Bool = AppLang.isChinese
    ) -> String {
        if isChinese { return label }
        if let mapped = labelEnglishMap[label] { return mapped }
        if let profile { return profile.displayName }
        let exEn = DataVocab.exerciseEnglish(label)
        if exEn != label { return exEn }
        return label
    }

    /// 手动填写时展示的常用器械快捷选项（来自 MachineProfileLibrary）
    static func quickPresets(
        library: MachineProfileLibrary = .load(),
        isChinese: Bool = AppLang.isChinese
    ) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for p in library.profiles {
            let title = isChinese ? p.name : p.displayName
            if !title.isEmpty, seen.insert(title).inserted {
                out.append(title)
            }
            if out.count >= 8 { break }
        }
        if out.isEmpty {
            let fallback = ["坐姿推胸机", "史密斯机", "蝴蝶机", "高位下拉", "坐姿划船", "腿屈伸", "腿弯举", "深蹲架"]
            out = fallback.map { displayName(for: $0, isChinese: isChinese) }
        }
        return out
    }
}

/// 机身文字本地 OCR（Vision，仅本机运行，不联网）：挑出字号最大的两段英文/中文作为品牌与型号
enum MachineTextOCR {
    private static let ignoredWords: Set<String> = [
        "KG", "LB", "LBS", "MAX", "MIN", "WARNING", "CAUTION", "NOTICE", "STOP",
        "PUSH", "PULL", "SEAT", "PIN", "WEIGHT", "LOAD", "DANGER", "MADE", "CHINA",
    ]

    static func extractBrandModel(
        from cgImage: CGImage,
        orientation: CGImagePropertyOrientation = .up
    ) async -> (brand: String?, model: String?) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["en-US", "zh-Hans"]
                req.usesLanguageCorrection = true
                req.minimumTextHeight = 0.02

                do {
                    try VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:]).perform([req])
                } catch {
                    cont.resume(returning: (nil, nil))
                    return
                }

                let observations = req.results ?? []
                let ranked: [(text: String, height: CGFloat)] = observations.compactMap { obs in
                    guard let raw = obs.topCandidates(1).first?.string else { return nil }
                    let cleaned = raw
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    guard Self.isCandidateText(cleaned) else { return nil }
                    return (cleaned, obs.boundingBox.height)
                }
                .sorted { $0.height > $1.height }

                var picked: [String] = []
                var seen = Set<String>()
                for item in ranked {
                    let key = item.text.lowercased()
                    if seen.insert(key).inserted {
                        picked.append(item.text)
                    }
                    if picked.count == 2 { break }
                }

                let brand = picked.first
                let model = picked.count > 1 ? picked[1] : nil
                cont.resume(returning: (brand, model))
            }
        }
    }

    static func isCandidateText(_ text: String) -> Bool {
        guard text.count >= 2, text.count <= 36 else { return false }
        let upper = text.uppercased()
        if ignoredWords.contains(upper) { return false }
        // 必须包含至少一个字母或汉字（排除纯数字/纯重量标牌）
        let hasLetter = text.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar)
        }
        guard hasLetter else { return false }
        // 过滤纯重量单位组合（例如 "20 KG" / "45 LBS"）
        let stripped = upper.replacingOccurrences(of: "[0-9.,\\s/+\\-]", with: "", options: .regularExpression)
        if stripped.count < 2 || ignoredWords.contains(stripped) { return false }
        return true
    }
}

/// 器械拍照/识别演示支持（供模拟器截图与预览使用，纯本地绘制，不联网）
enum MachineDemoSupport {
    /// 合成一张逼真的坐姿推胸机示意照片（带机身铭牌 ROSEN / VERTICAL CHEST）
    static func makeSamplePhoto(size: CGSize = CGSize(width: 960, height: 720)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // 健身房柔和背景
            let bgColors = [
                UIColor(red: 0.22, green: 0.23, blue: 0.25, alpha: 1).cgColor,
                UIColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1).cgColor,
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }

            // 地面与器械底座阴影
            UIColor(white: 0.16, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: size.height * 0.72, width: size.width, height: size.height * 0.28))

            // 背景哑铃架虚化剪影
            UIColor(white: 0.28, alpha: 0.55).setFill()
            for idx in 0..<5 {
                let rx = size.width * (0.68 + CGFloat(idx) * 0.055)
                cg.fill(CGRect(x: rx, y: size.height * 0.22, width: 22, height: size.height * 0.45))
            }

            // 器械主立柱（磨砂黑钢架）
            UIColor(white: 0.08, alpha: 1).setFill()
            let framePath = UIBezierPath(roundedRect: CGRect(x: 210, y: 70, width: 120, height: 550), cornerRadius: 16)
            framePath.fill()

            // 配重片堆叠
            for row in 0..<9 {
                let y = 260 + CGFloat(row) * 34
                UIColor(white: row % 2 == 0 ? 0.18 : 0.14, alpha: 1).setFill()
                UIBezierPath(roundedRect: CGRect(x: 228, y: y, width: 84, height: 26), cornerRadius: 5).fill()
            }

            // 推胸臂与把手
            cg.setStrokeColor(UIColor(white: 0.10, alpha: 1).cgColor)
            cg.setLineWidth(28)
            cg.setLineCap(.round)
            cg.move(to: CGPoint(x: 330, y: 210))
            cg.addLine(to: CGPoint(x: 560, y: 240))
            cg.addLine(to: CGPoint(x: 640, y: 450))
            cg.strokePath()

            // 座椅靠垫
            UIColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 420, y: 280, width: 66, height: 220), cornerRadius: 18).fill()
            UIBezierPath(roundedRect: CGRect(x: 430, y: 495, width: 150, height: 48), cornerRadius: 14).fill()

            // 铭牌白底（ROSEN · VERTICAL CHEST）
            let plateRect = CGRect(x: 226, y: 98, width: 88, height: 120)
            UIColor(white: 0.90, alpha: 1).setFill()
            UIBezierPath(roundedRect: plateRect, cornerRadius: 8).fill()

            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .black),
                .foregroundColor: UIColor(white: 0.12, alpha: 1),
            ]
            let modelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: UIColor(white: 0.25, alpha: 1),
            ]
            NSString(string: "ROSEN").draw(at: CGPoint(x: 234, y: 114), withAttributes: brandAttrs)
            NSString(string: "VERTICAL\nCHEST").draw(in: CGRect(x: 234, y: 148, width: 72, height: 50), withAttributes: modelAttrs)
        }
    }
}
