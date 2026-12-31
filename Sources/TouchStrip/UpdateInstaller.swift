import Foundation

/// Installs a release by running the installer the app carries, `scripts/install.sh`: the same
/// steps as a first installation, so an update is signed with the identity of this Mac and macOS
/// keeps the privacy permissions. That installer downloads the release and hands over to the
/// installer inside it, which ends by asking this app to quit and opening the new one.
enum UpdateInstaller {
    static var script: URL? {
        Bundle.main.url(forResource: "install", withExtension: "sh")
    }

    /// One run of an installer: the script, what it is told, and where its output goes.
    struct Job {
        var script: URL
        var environment: [String: String]
        var log: URL
    }

    /// Why nothing was installed: for the user in the language of the app, and for the log in
    /// English, like everything else in it.
    struct Failure: Equatable {
        var text: String
        var logText: String

        /// A reason that reads the same in both places, such as what the installer printed.
        init(_ text: String) {
            self.text = text
            logText = text
        }

        init(_ text: Text, _ arguments: CVarArg...) {
            self.text = text.localized(filledWith: arguments)
            logText = text.english(filledWith: arguments)
        }
    }

    /// What the installer inherits from the app: where the user's files and temporary files are,
    /// and nothing that could change what a shell or the programs it starts do.
    private static let inherited = ["HOME", "USER", "LOGNAME", "TMPDIR"]

    /// The environment of the installer: which release to fetch, which version it must hold, and
    /// the folder the app is replaced in.
    static func environment(base: [String: String], version: Version,
                            installDirectory: String) -> [String: String] {
        var environment = base.filter { inherited.contains($0.key) }
        // The tools of the system, wherever the app was started from.
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["TOUCHSTRIP_URL"] = UpdateCheck.archive(of: version).absoluteString
        environment["TOUCHSTRIP_EXPECT_VERSION"] = version.description
        environment["TOUCHSTRIP_INSTALL_DIR"] = installDirectory
        // A TouchStrip the user quits while the update is under way stays closed.
        environment["TOUCHSTRIP_OPEN_ONLY_IF_RUNNING"] = "1"
        return environment
    }

    /// The folder the running app can be replaced in, or nil when it cannot: under another name,
    /// in a folder this user may not write to, or started from the copy elsewhere that macOS makes
    /// of a quarantined app. Such a copy is not updated, because the update would end up as a
    /// second app somewhere else.
    static func installDirectory(of bundle: URL, isWritable: (String) -> Bool) -> String? {
        let directory = bundle.deletingLastPathComponent().path
        guard bundle.lastPathComponent == "TouchStrip.app", !directory.contains("/AppTranslocation/"),
              isWritable(directory) else { return nil }
        return directory
    }

    /// Whether the app sits in the build folder of a checkout of the source. That is somebody's
    /// own build, which a release must not replace.
    static func isBuild(_ bundle: URL, exists: (String) -> Bool) -> Bool {
        let checkout = bundle.deletingLastPathComponent().deletingLastPathComponent()
        return exists(checkout.appendingPathComponent("Package.swift").path)
    }

    /// Why the installer failed: what it said itself, which is English like all it prints, else
    /// its last line of output.
    static func failureReason(output: String, status: Int32) -> Failure {
        let prefix = "TouchStrip installer: "
        let lines = output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let own = lines.last(where: { $0.hasPrefix(prefix) }) { return Failure(String(own.dropFirst(prefix.count))) }
        return lines.last.map { Failure($0) } ?? Failure(.installerEnded, Int(status))
    }

    /// Installs a version over the running app. `finished` is called with nil when the installer
    /// ended well and this app is still running, and with the reason when nothing was installed.
    /// After a successful update it is never called, because the installer has made this app quit.
    @MainActor
    static func run(_ version: Version, finished: @escaping @MainActor (Failure?) -> Void) {
        guard let script else { return finished(Failure(.installerMissing)) }
        let bundle = Bundle.main.bundleURL
        guard let directory = installDirectory(of: bundle, isWritable: FileManager.default.isWritableFile(atPath:)) else {
            return finished(Failure(.cannotReplaceHere, bundle.deletingLastPathComponent().path))
        }
        UpdateLog.append("Installing TouchStrip \(version) in \(directory)")
        run(Job(script: script,
                environment: environment(base: ProcessInfo.processInfo.environment, version: version,
                                         installDirectory: directory),
                log: UpdateLog.url),
            finished: finished)
    }

    /// Starts the installer and returns at once.
    @MainActor
    static func run(_ job: Job, finished: @escaping @MainActor (Failure?) -> Void) {
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: job.log.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !manager.fileExists(atPath: job.log.path) { manager.createFile(atPath: job.log.path, contents: nil) }
            // A file, not a pipe: the installer outlives this app, and a pipe would break under it.
            let output = try FileHandle(forWritingTo: job.log)
            // Earlier runs are kept. What this run says begins here.
            let start = try output.seekToEnd()

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [job.script.path]
            process.environment = job.environment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = output
            // The handler holds on to the process and the file until the installer has ended.
            process.terminationHandler = { process in
                try? output.close()
                let status = process.terminationStatus
                let written = (try? Data(contentsOf: job.log))?.dropFirst(Int(start)) ?? Data()
                let reason = status == 0 ? nil
                    : failureReason(output: String(decoding: written, as: UTF8.self), status: status)
                Task { @MainActor in finished(reason) }
            }
            try process.run()
        } catch {
            // In the words of the system, which has no English of its own to offer.
            finished(Failure(error.localizedDescription))
        }
    }
}
