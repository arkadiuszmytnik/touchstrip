import AppKit

/// Updates from the releases of the project on GitHub.
///
/// The user asks with Check for Updates and decides whether to install what is found. With Update
/// Automatically switched on, which it is not until the user does it, the app asks by itself once
/// a day and installs a newer release without a question. Switched off, the app makes no network
/// connection of its own.
///
/// A release is trusted because the repository published it and it arrived over HTTPS, the same
/// trust the first installation rests on. Nothing signs a release beyond that: the project has no
/// paid developer identity.
@MainActor
final class Updater {
    /// What the updater needs from the world outside, so that tests can stand in for all of it.
    struct Hooks {
        /// Asks GitHub for the latest release: the status and the body of the answer.
        var fetch: @MainActor () async -> Result<(status: Int, body: Data), UpdateCheck.Failure>
        /// Runs the installer for a version, see `UpdateInstaller.run`. It comes back with the
        /// reason when nothing was installed, with nil when the installer ended well and this app
        /// still runs, and not at all after a successful update, which ends this app.
        var install: @MainActor (Version) async -> UpdateInstaller.Failure?
        /// Offers a newer version to the user. True means: install it.
        var offer: @MainActor (_ latest: Version, _ current: Version) async -> Bool
        /// Tells the user something with a title and a line below it.
        var report: @MainActor (_ message: String, _ detail: String) async -> Void
        /// Writes down what happened when nobody was asked, see `UpdateLog`.
        var note: @MainActor (String) -> Void
        var now: @MainActor () -> Date
    }

    /// The version that is running.
    let current: Version
    private let settings: Settings
    private let hooks: Hooks
    private var timer: Timer?
    /// A check or an installation is under way. There is only ever one.
    private(set) var isBusy = false

    init(current: Version, settings: Settings, hooks: Hooks) {
        self.current = current
        self.settings = settings
        self.hooks = hooks
    }

    /// The updater of the app that is running. Nil for a bare binary, which has no version and no
    /// installer, and for an app in the build folder of a checkout, which is somebody's own build.
    static func forThisApp(settings: Settings) -> Updater? {
        guard Bundle.main.isApp, UpdateInstaller.script != nil,
              !UpdateInstaller.isBuild(Bundle.main.bundleURL, exists: FileManager.default.fileExists(atPath:)),
              let current = Bundle.main.version.flatMap(Version.init) else { return nil }
        return Updater(current: current, settings: settings, hooks: .live(current: current))
    }

    var updatesAutomatically: Bool {
        settings.updatesAutomatically
    }

    /// Switching it on looks for a newer release at once, whenever the last check was: that is
    /// what the user just asked for.
    func setUpdatesAutomatically(_ updates: Bool) async {
        settings.updatesAutomatically = updates
        if updates { await checkByItself(evenIfNotDue: true) }
    }

    /// Looks every hour whether a day has passed, which also holds after the Mac was asleep.
    func start() {
        let timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkIfDue() }
        }
        timer.tolerance = 300
        self.timer = timer
        // Soon after the start, but not in the way of it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            Task { @MainActor in await self?.checkIfDue() }
        }
    }

    /// The user asked: every outcome is shown.
    func checkNow() async {
        guard !isBusy else { return }
        isBusy = true
        switch await latest() {
        case .success(.upToDate):
            isBusy = false
            await hooks.report(Text.upToDate.localized, Text.upToDateDetail.localized(current.description))
        case .success(.available(let version)):
            guard await hooks.offer(version, current) else { return isBusy = false }
            let failure = await hooks.install(version)
            isBusy = false
            guard let failure else { return }
            let log = (UpdateLog.url.path as NSString).abbreviatingWithTildeInPath
            await hooks.report(Text.couldNotInstall.localized, failure.text + "\n\n" + Text.fullLogIn.localized(log))
        case .failure(let failure):
            isBusy = false
            await hooks.report(Text.couldNotCheck.localized, failure.text)
        }
    }

    /// The timer asked: nothing is shown, whatever happens. What went wrong is in the log, and the
    /// next day brings the next attempt.
    func checkIfDue() async {
        await checkByItself(evenIfNotDue: false)
    }

    private func checkByItself(evenIfNotDue: Bool) async {
        guard settings.updatesAutomatically, !isBusy,
              evenIfNotDue || UpdateCheck.isDue(lastCheck: settings.lastUpdateCheck, now: hooks.now()) else { return }
        isBusy = true
        let result = await latest()
        if case .failure(let failure) = result {
            hooks.note("The check for updates failed: \(failure.englishText)")
        }
        // The user may have switched it off while GitHub was being asked.
        guard case .success(.available(let version)) = result, settings.updatesAutomatically else {
            return isBusy = false
        }
        let failure = await hooks.install(version)
        isBusy = false
        if let failure { hooks.note("TouchStrip \(version) was not installed: \(failure.logText)") }
    }

    private func latest() async -> Result<UpdateCheck.Outcome, UpdateCheck.Failure> {
        // Noted before the answer, so that a failing check is not repeated every hour.
        settings.lastUpdateCheck = hooks.now()
        return await hooks.fetch().flatMap {
            UpdateCheck.outcome(current: current, status: $0.status, body: $0.body)
        }
    }

}

extension Updater.Hooks {
    /// GitHub, the installer in the app bundle, alerts and the log file.
    static func live(current: Version) -> Updater.Hooks {
        Updater.Hooks(
            fetch: {
                // Keeps neither cookies nor a cache.
                let session = URLSession(configuration: .ephemeral)
                defer { session.finishTasksAndInvalidate() }
                do {
                    let (body, response) = try await session.data(for: UpdateCheck.request(from: current))
                    guard let status = (response as? HTTPURLResponse)?.statusCode else {
                        return .failure(.unreadable)
                    }
                    return .success((status, body))
                } catch {
                    return .failure(.network(error.localizedDescription))
                }
            },
            install: { version in
                await withCheckedContinuation { continuation in
                    UpdateInstaller.run(version) { continuation.resume(returning: $0) }
                }
            },
            offer: { latest, current in
                await ModalAlert.show(Text.updateAvailable.localized(latest.description),
                                      Text.updateAvailableDetail.localized(current.description),
                                      buttons: [Text.install.localized, Text.later.localized]) == 0
            },
            report: { message, detail in _ = await ModalAlert.show(message, detail) },
            note: { UpdateLog.append($0) },
            now: { Date() })
    }
}

extension Bundle {
    /// The version of the app, which only an app bundle has.
    var version: String? {
        infoDictionary?["CFBundleShortVersionString"] as? String
    }
}
