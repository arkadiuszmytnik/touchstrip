import Foundation

/// The file that says what the updater did when nobody was asked: `~/Library/Logs/TouchStrip/update.log`.
/// The installer writes its output there, and the app adds a dated line for what it does by itself.
enum UpdateLog {
    static var url: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/TouchStrip/update.log")
    }

    /// Beyond this size the file starts over, so that it cannot grow for ever.
    static let limit = 200_000

    /// Adds a line with the time in front. A log that cannot be written is not worth a failure.
    static func append(_ text: String, to url: URL = url, now: Date = Date()) {
        let line = "\(ISO8601DateFormatter().string(from: now))  \(text)\n"
        let manager = FileManager.default
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let size = (try? manager.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > limit { try? manager.removeItem(at: url) }
        guard let handle = try? FileHandle(forWritingTo: url) else {
            manager.createFile(atPath: url.path, contents: Data(line.utf8))
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }
}
