import Foundation

// MARK: - 大队长知识包：coach-kb.json（v6.0）+ coach-synonyms.json + 本机 BM25 加权检索
// 特性：
// - 分词：英文单词 + 中文单字与相邻两字
// - BM25(k1=1.5, b=0.75) + tags 索引权重 ×2
// - 同义词扩展（扩展词权重 ×0.6）
// - 分类加权：core 1.6x / paper 1.4x / guide 1.4x / comment 1.15x / video 1.0x
// - 去重：同标题最多 1 条 + 同抖音作品 id 的 video 切片最多 2 条

struct CoachSource: Decodable, Hashable {
    let kind: String?
    let url: String?
    let citation: String?
    let date: String?
}

struct CoachChunk: Decodable {
    let id: String
    let type: String
    let title: String
    let text: String
    let tags: [String]?
    let source: CoachSource?
}

struct CoachHit: Identifiable, Hashable {
    let id: String
    let title: String
    let type: String
    let text: String
    let score: Double
    let tags: [String]?
    let source: CoachSource?

    init(
        id: String,
        title: String,
        type: String,
        text: String,
        score: Double,
        tags: [String]? = nil,
        source: CoachSource? = nil
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.text = text
        self.score = score
        self.tags = tags
        self.source = source
    }
}

final class CoachKB: @unchecked Sendable {
    static let shared = CoachKB()

    private struct File: Decodable {
        let version: String?
        let corePrompt: String?
        let chunks: [CoachChunk]
    }

    private struct SynonymFile: Decodable {
        let groups: [[String]]
    }

    private struct Doc {
        let chunk: CoachChunk
        let tf: [String: Int]
        let len: Int
    }

    private struct SynonymRule {
        let triggers: [String]
        let groupTokens: [String: [String]]
    }

    static let typeBoost: [String: Double] = [
        "core": 1.6,
        "paper": 1.4,
        "guide": 1.4,
        "comment": 1.15,
        "video": 1.0,
    ]
    static func boost(for type: String) -> Double { typeBoost[type] ?? 1.0 }

    /// 提取 video 切片所属作品 id（v_<aweme_id>_<idx> -> <aweme_id>）
    static func videoWorkID(from chunkID: String) -> String? {
        guard chunkID.hasPrefix("v_") else { return nil }
        let parts = chunkID.split(separator: "_")
        guard parts.count >= 2 else { return nil }
        return String(parts[1])
    }

    private let lock = NSLock()
    private var docs: [Doc] = []
    private var idf: [String: Double] = [:]
    private var avgLen: Double = 1
    private var synonymRules: [SynonymRule] = []
    private(set) var corePrompt = ""
    private(set) var version = ""
    private var loaded = false

    var chunkCount: Int {
        load()
        return docs.count
    }

    var allChunks: [CoachChunk] {
        load()
        return docs.map(\.chunk)
    }

    private static func resourceURL(name: String, ext: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        for b in Bundle.allBundles where b.bundlePath.hasSuffix(".xctest") {
            if let u = b.url(forResource: name, withExtension: ext) { return u }
        }
        return nil
    }

    // 第一次用的时候在后台读（内部版优先读完整知识库；送审版主 App 排除 coach-kb.json 时静默返回空，绝不崩）
    func load() {
        lock.lock(); defer { lock.unlock() }
        if loaded { return }
        loaded = true
        let name = (FeatureFlags.isInternal && Self.resourceURL(name: "coach-kb-internal", ext: "json") != nil)
            ? "coach-kb-internal" : "coach-kb"
        guard let url = Self.resourceURL(name: name, ext: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return }
        corePrompt = f.corePrompt ?? ""
        version = f.version ?? ""
        var df: [String: Int] = [:]
        var total = 0
        docs = f.chunks.map { ch in
            // 建索引时将 tags 拼两遍（权重 ×2）
            let tagText = (ch.tags ?? []).joined(separator: " ")
            let fullText = tagText.isEmpty
                ? (ch.title + " " + ch.text)
                : (ch.title + " " + tagText + " " + tagText + " " + ch.text)
            let toks = CoachKB.tokenize(fullText)
            var tf: [String: Int] = [:]
            for t in toks { tf[t, default: 0] += 1 }
            for t in tf.keys { df[t, default: 0] += 1 }
            total += max(1, toks.count)
            return Doc(chunk: ch, tf: tf, len: max(1, toks.count))
        }
        let n = Double(max(1, docs.count))
        idf = df.mapValues { log((n + 1) / (Double($0) + 0.5)) + 1 }
        avgLen = Double(total) / n
        loadSynonyms()
    }

    private func loadSynonyms() {
        guard let url = Self.resourceURL(name: "coach-synonyms", ext: "json"),
              let data = try? Data(contentsOf: url),
              let sf = try? JSONDecoder().decode(SynonymFile.self, from: data) else {
            synonymRules = []
            return
        }
        synonymRules = sf.groups.compactMap { group in
            let cleaned = group.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard cleaned.count >= 2 else { return nil }
            var map: [String: [String]] = [:]
            for term in cleaned {
                map[term] = CoachKB.tokenize(term)
            }
            return SynonymRule(triggers: cleaned, groupTokens: map)
        }
    }

    /// 展开同义词：原始查询词权重 1.0，扩展词权重 0.6
    private func weightedQueryTokens(_ query: String) -> [(token: String, weight: Double)] {
        let baseToks = CoachKB.tokenize(query)
        guard !baseToks.isEmpty else { return [] }
        var out: [(String, Double)] = baseToks.map { ($0, 1.0) }
        guard !synonymRules.isEmpty else { return out }

        let qLower = query.lowercased()
        let baseSet = Set(baseToks)
        var addedExpanded = Set<String>()
        for rule in synonymRules {
            var matchedTerms: [String] = []
            for trig in rule.triggers where qLower.contains(trig) {
                matchedTerms.append(trig)
            }
            guard !matchedTerms.isEmpty else { continue }
            for (term, toks) in rule.groupTokens where !matchedTerms.contains(term) {
                for tok in toks where !baseSet.contains(tok) && !addedExpanded.contains(tok) {
                    addedExpanded.insert(tok)
                    out.append((tok, 0.6))
                }
            }
        }
        return out
    }

    func search(_ query: String, topK: Int = 5) -> [CoachHit] {
        load()
        let q = weightedQueryTokens(query)
        guard !q.isEmpty else { return [] }
        let k1 = 1.5, b = 0.75
        var scored: [(Double, Doc)] = []
        scored.reserveCapacity(docs.count / 2)
        for d in docs {
            var s = 0.0
            let denomBase = k1 * (1 - b + b * Double(d.len) / avgLen)
            for (t, qw) in q {
                guard let f = d.tf[t] else { continue }
                let tf = Double(f)
                let w = idf[t] ?? 1
                s += qw * w * (tf * (k1 + 1)) / (tf + denomBase)
            }
            if s > 0 { scored.append((s * Self.boost(for: d.chunk.type), d)) }
        }
        scored.sort { $0.0 > $1.0 }
        var out: [CoachHit] = []
        var seenTitle: [String: Int] = [:]
        var seenVideoWork: [String: Int] = [:]
        for (s, d) in scored {
            let titleCount = seenTitle[d.chunk.title, default: 0]
            if titleCount >= 1 { continue }
            if d.chunk.type == "video", let workID = Self.videoWorkID(from: d.chunk.id) {
                let vidCount = seenVideoWork[workID, default: 0]
                if vidCount >= 2 { continue }
                seenVideoWork[workID] = vidCount + 1
            }
            seenTitle[d.chunk.title] = titleCount + 1
            out.append(
                CoachHit(
                    id: d.chunk.id,
                    title: d.chunk.title,
                    type: d.chunk.type,
                    text: d.chunk.text,
                    score: (s * 100).rounded() / 100,
                    tags: d.chunk.tags,
                    source: d.chunk.source
                )
            )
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
