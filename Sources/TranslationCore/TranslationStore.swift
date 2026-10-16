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
    public let coverage: Double
    public let comparison: String

    public init(entry: TranslationEntry, score: Double, exact: Bool, partial: Bool = false, coverage: Double = 1, comparison: String? = nil) {
        self.entry = entry
        self.score = score
        self.exact = exact
        self.partial = partial
        self.coverage = coverage
        self.comparison = comparison ?? (exact ? "exact" : "fuzzy")
    }
}

/// Diagnostics contain scores and counts only, never dialogue or file content.
public struct MatchEvaluation {
    public let match: TranslationMatch?
    public let reason: String
    public let candidateCount: Int
    public let searchedCandidates: Int
    public let bestScore: Double?
    public let runnerUpScore: Double?
    public let bestCoverage: Double?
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
    private let exactIndex: [String: [Int]]
    private let friendlyIndex: [String: [Int]]
    private let friendly: [[UInt32]]
    private let representatives: [Int]

    private struct Identity: Hashable {
        let source: String
        let translation: String
    }

    public init(entries: [TranslationEntry]) throws {
        let usable = entries.filter { !Self.normalize($0.source).isEmpty && !$0.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !usable.isEmpty else { throw StoreError.invalid("文件中没有可用的原文与译文。") }
        self.entries = usable
        var exact: [String: [Int]] = [:]
        var index: [String: [Int]] = [:]
        var keys: [[UInt32]] = []
        var unique: [Int] = []
        var identities = Set<Identity>()
        for (i, entry) in usable.enumerated() {
            exact[Self.normalize(entry.source), default: []].append(i)
            let key = Self.ocrComparisonKey(entry.source)
            keys.append(key.unicodeScalars.map(\.value))
            if !key.isEmpty {
                index[key, default: []].append(i)
                if identities.insert(Identity(source: key, translation: entry.translation)).inserted { unique.append(i) }
            }
        }
        exactIndex = exact
        friendlyIndex = index
        friendly = keys
        representatives = unique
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

    /// A second comparison key, leaving the original and strict exact key intact.
    /// Do not erase internal quotation marks, kana distinctions or dakuten.
    public static func ocrComparisonKey(_ text: String) -> String {
        let input = Array(normalize(text))
        var output: [Character] = []
        var i = 0
        while i < input.count {
            let character = input[i]
            if character == "." || character == "・" || character == "⋯" || character == "…" {
                var end = i + 1
                while end < input.count && input[end] == character { end += 1 }
                if end - i >= 2 || character == "⋯" || character == "…" { output.append("…") }
                else { output.append(character) }
                i = end
            } else {
                output.append(character)
                i += 1
            }
        }
        let outerQuotes: Set<Character> = ["「", "」", "『", "』", "“", "”", "‘", "’", "\"", "'"]
        var start = 0, end = output.count
        while start < end && outerQuotes.contains(output[start]) { start += 1 }
        while end > start && outerQuotes.contains(output[end - 1]) { end -= 1 }
        return String(output[start..<end])
    }

    public func match(_ text: String, threshold: Double = 0.85, ambiguityMargin: Double = 0.04) -> TranslationMatch? {
        evaluate(text, allowPrefix: false, threshold: threshold, ambiguityMargin: ambiguityMargin).match
    }

    public func matchProgressive(_ text: String, minimumCoverage: Double = 0.70, threshold: Double = 0.85) -> TranslationMatch? {
        evaluate(text, allowPrefix: true, minimumCoverage: minimumCoverage, threshold: threshold).match
    }

    /// Start-anchored edit alignment. The unobserved source suffix is free;
    /// substitutions, missing and extra OCR characters inside the prefix cost 1.
    public func evaluate(_ text: String, allowPrefix: Bool, minimumCoverage: Double = 0.70,
                         threshold: Double = 0.85, ambiguityMargin: Double = 0.04) -> MatchEvaluation {
        func direct(_ indices: [Int], comparison: String) -> MatchEvaluation {
            guard Set(indices.map { entries[$0].translation }).count == 1 else {
                return MatchEvaluation(match: nil, reason: comparison + "_conflict", candidateCount: indices.count,
                                       searchedCandidates: indices.count, bestScore: 1, runnerUpScore: 1, bestCoverage: 1)
            }
            let result = TranslationMatch(entry: entries[indices[0]], score: 1, exact: comparison == "exact", comparison: comparison)
            return MatchEvaluation(match: result, reason: "matched", candidateCount: 1,
                                   searchedCandidates: indices.count, bestScore: 1, runnerUpScore: nil, bestCoverage: 1)
        }
        if let indices = exactIndex[Self.normalize(text)] { return direct(indices, comparison: "exact") }
        let key = Self.ocrComparisonKey(text)
        if let indices = friendlyIndex[key] { return direct(indices, comparison: "ocr_key") }
        let query = key.unicodeScalars.map(\.value)
        let effectiveCount = key.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        guard effectiveCount >= 8 else {
            return MatchEvaluation(match: nil, reason: "too_short", candidateCount: 0, searchedCandidates: 0,
                                   bestScore: nil, runnerUpScore: nil, bestCoverage: nil)
        }
        let cutoff = threshold.isFinite ? min(1, max(0.70, threshold)) : 0.85
        let margin = ambiguityMargin.isFinite ? min(0.20, max(0, ambiguityMargin)) : 0.04
        let coverageCutoff = minimumCoverage.isFinite ? min(0.95, max(0.50, minimumCoverage)) : 0.70
        let floor = max(0.60, cutoff - margin)
        let minLength = max(1, Int(ceil(Double(query.count) * floor)))
        let maxLength = Int(Foundation.floor(Double(query.count) / floor))
        struct Candidate {
            let index: Int
            let score: Double
            let consumed: Int
            let coverage: Double
        }
        var candidates: [Candidate] = []
        var searched = 0
        for index in representatives {
            let source = friendly[index]
            guard source.count >= minLength else { continue }
            if !allowPrefix && source.count > maxLength { continue }
            searched += 1
            let end = allowPrefix ? min(source.count, maxLength) : source.count
            let limit = Int(Foundation.floor((1 - floor) * Double(max(query.count, end)) + 1e-9))
            guard let row = Self.editRow(query, source, end: end, limit: limit) else { continue }
            let first = allowPrefix ? minLength : end
            var bestScore = -Double.infinity, consumed = end
            for length in first...end {
                let score = 1 - Double(row[length]) / Double(max(query.count, length))
                if score > bestScore + 1e-12 || (abs(score - bestScore) <= 1e-12 && length > consumed) {
                    bestScore = score
                    consumed = length
                }
            }
            if bestScore + 1e-12 >= floor {
                candidates.append(Candidate(index: index, score: bestScore, consumed: consumed,
                                            coverage: Double(consumed) / Double(source.count)))
            }
        }
        candidates.sort { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        let best = candidates.first
        let runner = candidates.dropFirst().first
        var reason = "no_candidate_above_search_floor"
        var result: TranslationMatch?
        if let best {
            if best.score + 1e-12 < cutoff { reason = "low_similarity" }
            else if let runner, best.score - runner.score < max(margin, 1e-9) { reason = "ambiguous" }
            else if allowPrefix && best.coverage + 1e-12 < coverageCutoff { reason = "low_coverage" }
            else {
                let partial = best.consumed < friendly[best.index].count
                result = TranslationMatch(entry: entries[best.index], score: best.score, exact: false,
                                          partial: partial, coverage: best.coverage,
                                          comparison: partial ? "fuzzy_prefix" : "fuzzy")
                reason = "matched"
            }
        }
        // Longer shared-prefix candidates participate even below the coverage
        // cutoff. Filtering them before ranking would incorrectly favor short lines.
        return MatchEvaluation(match: result, reason: reason, candidateCount: candidates.count,
                               searchedCandidates: searched, bestScore: best?.score,
                               runnerUpScore: runner?.score, bestCoverage: best?.coverage)
    }

    private static func editRow(_ query: [UInt32], _ source: [UInt32], end: Int, limit: Int) -> [Int]? {
        let unreachable = limit + 1
        var previous = (0...end).map { min($0, unreachable) }
        var current = Array(repeating: unreachable, count: end + 1)
        for i in 1...query.count {
            for j in 0...end { current[j] = unreachable }
            current[0] = min(i, unreachable)
            let low = max(1, i - limit), high = min(end, i + limit)
            if low > high { return nil }
            var rowMinimum = current[0]
            for j in low...high {
                current[j] = min(unreachable, min(current[j - 1] + 1, previous[j] + 1,
                                previous[j - 1] + (query[i - 1] == source[j - 1] ? 0 : 1)))
                rowMinimum = min(rowMinimum, current[j])
            }
            if rowMinimum > limit { return nil }
            swap(&previous, &current)
        }
        return previous
    }
}
