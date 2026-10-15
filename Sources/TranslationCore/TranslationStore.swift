import Foundation
import CSQLite

public struct TranslationEntry {
    public let source: String
    public let translation: String
    public init(source: String, translation: String) {
        self.source = source
        self.translation = translation
    }
}

public struct TranslationMatch {
    public let entry: TranslationEntry
    public let score: Double
    public let exact: Bool
    public let partial: Bool

    public init(entry: TranslationEntry, score: Double, exact: Bool, partial: Bool = false) {
        self.entry = entry
        self.score = score
        self.exact = exact
        self.partial = partial
    }
}

public enum StoreError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

/// Owns an in-memory snapshot. Opening a replacement never writes to the source file.
public final class TranslationStore {
    public let entries: [TranslationEntry]
    private let normalized: [[Character]]
    private let exactIndex: [String: [Int]]
    private let lengths: [Int: [Int]]
    private let prefixIndex: [String: [Int]]

    public init(entries: [TranslationEntry]) throws {
        let usable = entries.filter { !Self.normalize($0.source).isEmpty && !$0.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !usable.isEmpty else { throw StoreError.invalid("文件中没有可用的原文与译文。") }
        self.entries = usable
        normalized = usable.map { Array(Self.normalize($0.source)) }
        var index: [String: [Int]] = [:]
        var buckets: [Int: [Int]] = [:]
        var prefixes: [String: [Int]] = [:]
        for (i, text) in normalized.enumerated() {
            index[String(text), default: []].append(i)
            buckets[text.count, default: []].append(i)
            if text.count >= 8 { prefixes[String(text.prefix(8)), default: []].append(i) }
        }
        exactIndex = index
        lengths = buckets
        prefixIndex = prefixes
    }

    public static func load(url: URL) throws -> TranslationStore {
        if url.pathExtension.lowercased() == "json" {
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
            guard let dictionary = object as? [String: Any] else {
                throw StoreError.invalid("JSON 顶层需要是原文到译文的对象。")
            }
            return try TranslationStore(entries: dictionary.keys.sorted().compactMap { source in
                guard let translation = decode(dictionary[source]!) else { return nil }
                return TranslationEntry(source: source, translation: translation)
            })
        }
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "无法打开文件"
            if let database { sqlite3_close(database) }
            throw StoreError.invalid("无法读取 SQLite：\(message)")
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT source, machineTrans FROM artificialtrans ORDER BY id", -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.invalid("SQLite 缺少 artificialtrans 表或 source、machineTrans、id 列。")
        }
        defer { sqlite3_finalize(statement) }
        var entries: [TranslationEntry] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            if let s = sqlite3_column_text(statement, 0), let t = sqlite3_column_text(statement, 1) {
                let source = String(cString: s)
                let raw = String(cString: t)
                let object = raw.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) }
                if let translation = object.flatMap(decode) ?? (object == nil ? raw : nil) {
                    entries.append(TranslationEntry(source: source, translation: translation))
                }
            }
            step = sqlite3_step(statement)
        }
        guard step == SQLITE_DONE else {
            throw StoreError.invalid("读取 SQLite 失败：\(String(cString: sqlite3_errmsg(database)))")
        }
        return try TranslationStore(entries: entries)
    }

    private static func decode(_ object: Any) -> String? {
        if let text = object as? String { return text.isEmpty ? nil : text }
        guard let dictionary = object as? [String: Any] else { return nil }
        for key in ["userTrans", "machineTrans", "rengong"] {
            if let value = dictionary[key], let result = decode(value) { return result }
        }
        return dictionary.keys.sorted().compactMap { dictionary[$0] as? String }.first { !$0.isEmpty }
    }

    public static func normalize(_ text: String) -> String {
        let compatible = text.precomposedStringWithCompatibilityMapping
        return String(compatible.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
    }

    public func match(_ text: String, threshold: Double = 0.90, ambiguityMargin: Double = 0.04) -> TranslationMatch? {
        let key = Self.normalize(text)
        if let indices = exactIndex[key] {
            // Duplicate originals with conflicting translations cannot be resolved from OCR alone.
            guard Set(indices.map { entries[$0].translation }).count == 1 else { return nil }
            return TranslationMatch(entry: entries[indices[0]], score: 1, exact: true)
        }
        let query = Array(key)
        // Short names and fragments must match exactly; fuzzy matching is for complete dialogue.
        guard query.count >= 8 else { return nil }
        let cutoff = min(1, max(0.80, threshold))
        let searchCutoff = max(0.75, cutoff - max(0, ambiguityMargin))
        let low = Int(ceil(Double(query.count) * searchCutoff))
        let high = Int(floor(Double(query.count) / searchCutoff))
        var candidates: [(Int, Double)] = []
        for length in low...max(low, high) {
            for i in lengths[length] ?? [] {
                let maxLength = max(query.count, length)
                let limit = Int(floor((1 - searchCutoff) * Double(maxLength) + 1e-9))
                let distance = Self.distance(query, normalized[i], limit: limit)
                if distance <= limit { candidates.append((i, 1 - Double(distance) / Double(maxLength))) }
            }
        }
        candidates.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        guard let best = candidates.first, best.1 >= cutoff else { return nil }
        if let next = candidates.dropFirst().first(where: {
            Self.normalize(entries[$0.0].source) != Self.normalize(entries[best.0].source) || entries[$0.0].translation != entries[best.0].translation
        }), best.1 - next.1 < ambiguityMargin { return nil }
        return TranslationMatch(entry: entries[best.0], score: best.1, exact: false)
    }

    /// For typewriter dialogue: only a unique, exact normalized prefix is safe
    /// to expand. Coverage is how much of the stored sentence is already visible,
    /// not a fuzzy similarity score. Shorter candidates do not win over longer
    /// alternatives that share the same prefix, even below the coverage cutoff.
    public func matchProgressive(_ text: String, minimumCoverage: Double = 0.70) -> TranslationMatch? {
        let key = Self.normalize(text)
        if let indices = exactIndex[key] {
            guard Set(indices.map { entries[$0].translation }).count == 1 else { return nil }
            return TranslationMatch(entry: entries[indices[0]], score: 1, exact: true)
        }
        let query = Array(key)
        guard query.count >= 8 else { return nil }
        var candidate: Int?
        for index in prefixIndex[String(query.prefix(8))] ?? [] {
            let source = normalized[index]
            guard source.count > query.count, source.starts(with: query) else { continue }
            if let previous = candidate {
                guard normalized[previous] == source,
                      entries[previous].translation == entries[index].translation else { return nil }
            } else { candidate = index }
        }
        guard let index = candidate else { return nil }
        let coverage = Double(query.count) / Double(normalized[index].count)
        let cutoff = minimumCoverage.isFinite ? min(0.95, max(0.50, minimumCoverage)) : 0.70
        guard coverage >= cutoff else { return nil }
        return TranslationMatch(entry: entries[index], score: coverage, exact: false, partial: true)
    }

    private static func distance(_ a: [Character], _ b: [Character], limit: Int) -> Int {
        guard abs(a.count - b.count) <= limit else { return limit + 1 }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = Array(repeating: limit + 1, count: b.count + 1)
            current[0] = i
            let low = max(1, i - limit), high = min(b.count, i + limit)
            if low > high { return limit + 1 }
            for j in low...high {
                current[j] = min(current[j - 1] + 1, previous[j] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            if current.min()! > limit { return limit + 1 }
            previous = current
        }
        return previous[b.count]
    }
}
