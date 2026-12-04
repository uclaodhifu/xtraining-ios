import Foundation

// MARK: - 大队长知识包：coach-kb.json（v5.0：770 条切片 + 940 字精简核心提示词）+ 本机 BM25 加权检索
// 移植自 steve-coach-client.js v5.0：分词（英文单词 + 中文单字和相邻两字）、BM25(k1=1.5, b=0.75)、分类加权（core 1.6x / paper 1.4x / comment 1.15x / video 1.0x）、同标题去重

struct CoachChunk: Decodable {
    let id: String
    let type: String
    let title: String
    let text: String
}

struct CoachHit: Identifiable, Hashable {
    let id: String
    let title: String
    let type: String
    let text: String
    let score: Double
}

final class CoachKB: @unchecked Sendable {
    static let shared = CoachKB()

    private struct File: Decodable {
        let version: String?
        let corePrompt: String?
        let chunks: [CoachChunk]
    }
    private struct Doc { let chunk: CoachChunk; let tf: [String: Int]; let len: Int }

    static let typeBoost: [String: Double] = [
        "core": 1.6,
        "paper": 1.4,
        "comment": 1.15,
        "video": 1.0,
    ]
    static func boost(for type: String) -> Double { typeBoost[type] ?? 1.0 }

    private let lock = NSLock()
    private var docs: [Doc] = []
    private var idf: [String: Double] = [:]
    private var avgLen: Double = 1
    private(set) var corePrompt = ""
    private(set) var version = ""
    private var loaded = false

    var chunkCount: Int {
        load()
        return docs.count
    }

    // 第一次用的时候在后台读（500KB，几十毫秒）
    func load() {
        lock.lock(); defer { lock.unlock() }
        if loaded { return }
        loaded = true
        guard let url = Bundle.main.url(forResource: "coach-kb", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return }
        corePrompt = f.corePrompt ?? ""
        version = f.version ?? ""
        var df: [String: Int] = [:]
        var total = 0
        docs = f.chunks.map { ch in
            let toks = CoachKB.tokenize(ch.title + " " + ch.text)
            var tf: [String: Int] = [:]
            for t in toks { tf[t, default: 0] += 1 }
            for t in tf.keys { df[t, default: 0] += 1 }
            total += max(1, toks.count)
            return Doc(chunk: ch, tf: tf, len: max(1, toks.count))
        }
        let n = Double(max(1, docs.count))
        idf = df.mapValues { log((n + 1) / (Double($0) + 0.5)) + 1 }
        avgLen = Double(total) / n
    }

    func search(_ query: String, topK: Int = 5) -> [CoachHit] {
        load()
        let q = CoachKB.tokenize(query)
        guard !q.isEmpty else { return [] }
        let k1 = 1.5, b = 0.75
        var scored: [(Double, Doc)] = []
        for d in docs {
            var s = 0.0
            for t in q {
                guard let f = d.tf[t] else { continue }
                let tf = Double(f)
                let w = idf[t] ?? 1
                s += w * (tf * (k1 + 1)) / (tf + k1 * (1 - b + b * Double(d.len) / avgLen))
            }
            if s > 0 { scored.append((s * Self.boost(for: d.chunk.type), d)) }
        }
        scored.sort { $0.0 > $1.0 }
        var out: [CoachHit] = []
        var seen: [String: Int] = [:]
        for (s, d) in scored {
            let c = seen[d.chunk.title, default: 0]
            if c >= 1 { continue }
            seen[d.chunk.title] = c + 1
            out.append(CoachHit(id: d.chunk.id, title: d.chunk.title, type: d.chunk.type, text: d.chunk.text, score: (s * 100).rounded() / 100))
            if out.count >= topK { break }
        }
        return out
    }

    static func tokenize(_ text: String) -> [String] {
        var toks: [String] = []
        var en = ""
        var zh: [Character] = []
        func flushEn() { if !en.isEmpty { toks.append(en); en = "" } }
        func flushZh() {
            guard !zh.isEmpty else { return }
            for i in zh.indices {
                toks.append(String(zh[i]))
                if i + 1 < zh.count { toks.append(String(zh[i...i + 1])) }
            }
            zh = []
        }
        for ch in text.lowercased() {
            guard let u = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { flushEn(); flushZh(); continue }
            let v = u.value
            if (v >= 0x61 && v <= 0x7a) || (v >= 0x30 && v <= 0x39) || v == 0x5f {
                flushZh(); en.append(ch)
            } else if v >= 0x4e00 && v <= 0x9fff {
                flushEn(); zh.append(ch)
            } else {
                flushEn(); flushZh()
            }
        }
        flushEn(); flushZh()
        return toks
    }
}
