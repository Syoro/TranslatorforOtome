import Foundation

// Standalone checks also run with Command Line Tools, without Xcode's XCTest SDK.
func XCTAssertEqual<T: Equatable>(_ left: T, _ right: T, file: StaticString = #file, line: UInt = #line) {
    precondition(left == right, "Expected \(right), got \(left)", file: file, line: line)
}
func XCTAssertNil<T>(_ value: T?, file: StaticString = #file, line: UInt = #line) {
    precondition(value == nil, "Expected nil", file: file, line: line)
}
func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T, file: StaticString = #file, line: UInt = #line) {
    do { _ = try expression() } catch { return }
    preconditionFailure("Expected an error", file: file, line: line)
}

import Foundation
import CSQLite
import TranslationCore

final class TranslationStoreTests {
    func testRetinaLineWrappingAndUnicodeNormalization() throws {
        let store = try TranslationStore(entries: [.init(source: "今日はいい天気ですね。", translation: "今天天气真好。")])
        let result = store.match("今日 はいい\n天気ですね。")
        XCTAssertEqual(result?.entry.translation, "今天天气真好。")
        XCTAssertEqual(result?.exact, true)
        XCTAssertEqual(TranslationStore.normalize("ＡＢＣ　ｶﾀｶﾅ"), "ABCカタカナ")
    }

    func testSingleOCRSubstitutionAndConservativeShortText() throws {
        let store = try TranslationStore(entries: [
            .init(source: "今日はとてもいい天気ですね。", translation: "今天天气很好。"),
            .init(source: "こんにちは", translation: "你好")
        ])
        XCTAssertEqual(store.match("今日はとてもいい天気ですれ。")?.entry.translation, "今天天气很好。")
        XCTAssertNil(store.match("こんいちは"))
        XCTAssertNil(store.match("完全に違う物語の文章です。"))
    }

    func testAmbiguousCandidatesAndConflictingDuplicates() throws {
        let store = try TranslationStore(entries: [
            .init(source: "今日はとてもいい天気ですね。", translation: "晴天"),
            .init(source: "今日はとても悪い天気ですね。", translation: "阴天"),
            .init(source: "同じ原文", translation: "译文一"),
            .init(source: "同じ原文", translation: "译文二")
        ])
        XCTAssertNil(store.match("今日はとてもXい天気ですね。"))
        XCTAssertNil(store.match("同じ原文"))
        XCTAssertEqual(store.match("今日はとてもいい天気ですね。")?.entry.translation, "晴天")
    }

    func testJSONFormatsAndReplaceableSnapshots() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let fixture: [String: Any] = [
            "原文一": "译文一",
            "原文二": ["userTrans": "人工", "machineTrans": "机器"],
            "原文三": ["machineTrans": ["rengong": "嵌套译文"]]
        ]
        try JSONSerialization.data(withJSONObject: fixture).write(to: url)
        let first = try TranslationStore.load(url: url)
        XCTAssertEqual(first.match("原文二")?.entry.translation, "人工")
        XCTAssertEqual(first.match("原文三")?.entry.translation, "嵌套译文")
        try JSONSerialization.data(withJSONObject: ["原文一": "替换译文"]).write(to: url)
        let replacement = try TranslationStore.load(url: url)
        XCTAssertEqual(replacement.match("原文一")?.entry.translation, "替换译文")
        XCTAssertEqual(first.match("原文一")?.entry.translation, "译文一")
    }

    func testSQLiteIsReadOnlyAndSupportsLegacyPlainText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        let sql = "CREATE TABLE artificialtrans(id INTEGER PRIMARY KEY, source TEXT, machineTrans TEXT, origin TEXT); INSERT INTO artificialtrans VALUES(1, '日文原文', '{\"rengong\":\"中文译文\"}', NULL); INSERT INTO artificialtrans VALUES(2, '旧版原文', '旧版译文', NULL);"
        XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)
        let before = try Data(contentsOf: url)
        let store = try TranslationStore.load(url: url)
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.match("日文原文")?.entry.translation, "中文译文")
        XCTAssertEqual(store.match("旧版原文")?.entry.translation, "旧版译文")
        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testInvalidInputFailsExplicitly() throws {
        XCTAssertThrowsError(try TranslationStore(entries: []))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("[]".utf8).write(to: url)
        XCTAssertThrowsError(try TranslationStore.load(url: url))
    }
}

let suite = TranslationStoreTests()
try suite.testRetinaLineWrappingAndUnicodeNormalization()
try suite.testSingleOCRSubstitutionAndConservativeShortText()
try suite.testAmbiguousCandidatesAndConflictingDuplicates()
try suite.testJSONFormatsAndReplaceableSnapshots()
try suite.testSQLiteIsReadOnlyAndSupportsLegacyPlainText()
try suite.testInvalidInputFailsExplicitly()
print("PASS: 6 translation core checks")
