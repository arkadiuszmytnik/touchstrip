import Foundation
import Testing
@testable import TouchStrip

/// Runs small shell scripts in the place of the installer, to see what the app does with one.
@MainActor @Suite struct UpdateInstallerRunTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("TouchStripTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func run(_ script: String, environment: [String: String] = [:]) async throws -> (reason: String?, log: String) {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("installer.sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        // In a folder that does not exist yet, as on a Mac where the updater never ran.
        let log = folder.appendingPathComponent("Logs/update.log")
        let job = UpdateInstaller.Job(script: file, environment: environment, log: log)
        let failure = await withCheckedContinuation { continuation in
            UpdateInstaller.run(job) { continuation.resume(returning: $0) }
        }
        return (failure?.text, try String(contentsOf: log, encoding: .utf8))
    }

    @Test func reportsNothingWhenTheInstallerEndsWell() async throws {
        let result = try await run("echo fine\n")
        #expect(result.reason == nil)
        #expect(result.log == "fine\n")
    }

    @Test func reportsTheReasonOfAnInstallerThatFails() async throws {
        let result = try await run("echo working\necho 'TouchStrip installer: no luck today' >&2\nexit 3\n")
        #expect(result.reason == "no luck today")
        #expect(result.log.contains("working"))
    }

    @Test func reportsTheStatusOfAnInstallerThatSaysNothing() async throws {
        let result = try await run("exit 7\n")
        #expect(result.reason == "The installer ended with status 7.")
    }

    @Test func givesTheInstallerExactlyTheEnvironmentOfTheJob() async throws {
        let result = try await run("/usr/bin/env\n", environment: ["TOUCHSTRIP_INSTALL_DIR": "/some where", "ONLY": "this"])
        let names = Set(result.log.split(separator: "\n").compactMap { $0.split(separator: "=").first.map(String.init) })
        // bash adds these three by itself.
        #expect(names.subtracting(["PWD", "SHLVL", "_"]) == ["TOUCHSTRIP_INSTALL_DIR", "ONLY"])
        #expect(result.log.contains("TOUCHSTRIP_INSTALL_DIR=/some where\n"))
    }

    /// The log keeps earlier runs, and the reason must come from this one.
    @Test func readsTheReasonFromThisRunOnly() async throws {
        let log = folder.appendingPathComponent("Logs/update.log")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "TouchStrip installer: a reason from last week\n".write(to: log, atomically: true, encoding: .utf8)
        let result = try await run("echo 'something else went wrong'\nexit 1\n")
        #expect(result.reason == "something else went wrong")
        #expect(result.log.hasPrefix("TouchStrip installer: a reason from last week\n"))
    }

    @Test func reportsAnInstallerThatCannotBeStarted() async throws {
        let job = UpdateInstaller.Job(script: folder.appendingPathComponent("missing.sh"), environment: [:],
                                      log: URL(fileURLWithPath: "/dev/null/no/such/folder/update.log"))
        let failure = await withCheckedContinuation { continuation in
            UpdateInstaller.run(job) { continuation.resume(returning: $0) }
        }
        #expect(failure?.text.isEmpty == false)
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite struct UpdateLogTests {
    private let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("TouchStripTests-\(UUID().uuidString)/Logs/update.log")

    private func cleanUp() {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent())
    }

    @Test func addsDatedLinesAndKeepsWhatIsThere() throws {
        defer { cleanUp() }
        UpdateLog.append("first", to: file, now: Date(timeIntervalSince1970: 1_800_000_000))
        UpdateLog.append("second", to: file, now: Date(timeIntervalSince1970: 1_800_000_060))
        #expect(try String(contentsOf: file, encoding: .utf8)
            == "2027-01-15T08:00:00Z  first\n2027-01-15T08:01:00Z  second\n")
    }

    @Test func startsOverWhenTheFileHasGrownLarge() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try String(repeating: "x", count: UpdateLog.limit + 1).write(to: file, atomically: true, encoding: .utf8)
        UpdateLog.append("fresh", to: file, now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(try String(contentsOf: file, encoding: .utf8) == "2027-01-15T08:00:00Z  fresh\n")
    }
}
