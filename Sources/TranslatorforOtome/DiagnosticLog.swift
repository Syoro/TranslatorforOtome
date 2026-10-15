import Foundation

/// Local JSON-lines diagnostics. Never pass screenshot data or dialogue text here.
final class DiagnosticLog: @unchecked Sendable {
    static let shared = DiagnosticLog()
    static var directoryURL: URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return library.appendingPathComponent("Logs/TranslatorforOtome", isDirectory: true)
    }
    static var fileURL: URL { directoryURL.appendingPathComponent("app.log") }
    private let lock = NSLock()
    private let session = UUID().uuidString
    private let formatter = ISO8601DateFormatter()
    private var handle: FileHandle?
    private let limit: UInt64 = 2 * 1024 * 1024

    private init() {
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
    }

    func record(_ event: String, level: String = "info", fields: [String: Any] = [:]) {
        lock.lock()
        defer { lock.unlock() }
        var entry: [String: Any] = [
            "time": formatter.string(from: Date()), "session": session,
            "pid": ProcessInfo.processInfo.processIdentifier, "level": level, "event": event
        ]
        entry["fields"] = fields
        do {
            var data = try JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys])
            data.append(0x0a)
            try prepareFile()
            if let handle, try handle.offset() + UInt64(data.count) > limit {
                try rotate()
            }
            try handle?.write(contentsOf: data)
        } catch {
            // Logging must never interrupt capture or translation.
            fputs("TranslatorforOtome: diagnostic log write failed: \((error as NSError).domain)/\((error as NSError).code)\n", stderr)
        }
    }

    func failure(_ event: String, error: Error, fields: [String: Any] = [:]) {
        var details = fields
        let nsError = error as NSError
        details["error_domain"] = nsError.domain
        details["error_code"] = nsError.code
        var chain: [[String: Any]] = []
        var current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        for _ in 0..<4 {
            guard let underlying = current else { break }
            chain.append(["domain": underlying.domain, "code": underlying.code])
            current = underlying.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if !chain.isEmpty { details["underlying_errors"] = chain }
        // Do not serialize userInfo or descriptions: those can include paths/content.
        record(event, level: "error", fields: details)
    }

    private func prepareFile() throws {
        guard handle == nil else { return }
        let manager = FileManager.default
        try manager.createDirectory(at: Self.directoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !manager.fileExists(atPath: Self.fileURL.path) {
            guard manager.createFile(atPath: Self.fileURL.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError)
            }
        }
        handle = try FileHandle(forWritingTo: Self.fileURL)
        try handle?.seekToEnd()
    }

    private func rotate() throws {
        try handle?.close()
        handle = nil
        let manager = FileManager.default
        let oldest = Self.directoryURL.appendingPathComponent("app.log.3")
        if manager.fileExists(atPath: oldest.path) { try manager.removeItem(at: oldest) }
        for index in stride(from: 2, through: 1, by: -1) {
            let source = Self.directoryURL.appendingPathComponent("app.log.\(index)")
            if manager.fileExists(atPath: source.path) {
                try manager.moveItem(at: source, to: Self.directoryURL.appendingPathComponent("app.log.\(index + 1)"))
            }
        }
        if manager.fileExists(atPath: Self.fileURL.path) {
            try manager.moveItem(at: Self.fileURL, to: Self.directoryURL.appendingPathComponent("app.log.1"))
        }
        try prepareFile()
    }

    static func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
}
