import Foundation
import Testing
@testable import TouchStrip

@MainActor @Suite struct UpdaterTests {
    /// What the updater did, and the answers it gets.
    @MainActor final class World {
        var answer: Result<(status: Int, body: Data), UpdateCheck.Failure> = .failure(.noRelease)
        var acceptsOffer = true
        var installResult: UpdateInstaller.Failure?
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var whileFetching: (@MainActor () async -> Void)?
        var whileInstalling: (@MainActor () async -> Void)?

        var fetches = 0
        var offers: [String] = []
        var installs: [String] = []
        var reports: [[String]] = []
        var notes: [String] = []

        func release(_ tag: String) {
            answer = .success((200, Data(#"{"tag_name":"\#(tag)"}"#.utf8)))
        }
    }

    private let world = World()
    // A store in memory, so that a test neither reads nor leaves anything on this Mac.
    private let settings = Settings(defaults: MemoryDefaults())

    private func updater() -> Updater {
        let world = world
        return Updater(current: Version("0.1.0")!, settings: settings, hooks: Updater.Hooks(
            fetch: {
                world.fetches += 1
                await world.whileFetching?()
                return world.answer
            },
            install: { version in
                world.installs.append(version.description)
                await world.whileInstalling?()
                return world.installResult
            },
            offer: { latest, current in
                world.offers.append("\(latest) over \(current)")
                return world.acceptsOffer
            },
            report: { message, detail in world.reports.append([message, detail]) },
            note: { world.notes.append($0) },
            now: { world.now }))
    }

    // MARK: Asked by the user

    @Test func offersANewerReleaseAndInstallsItWhenAccepted() async {
        world.release("v0.2.0")
        await updater().checkNow()
        #expect(world.offers == ["0.2.0 over 0.1.0"])
        #expect(world.installs == ["0.2.0"])
        #expect(world.reports == [])
    }

    @Test func installsNothingWhenTheOfferIsDeclined() async {
        world.release("v0.2.0")
        world.acceptsOffer = false
        let updater = updater()
        await updater.checkNow()
        #expect(world.offers.count == 1)
        #expect(world.installs == [])
        #expect(!updater.isBusy)
    }

    @Test func saysSoWhenThereIsNothingNewer() async {
        world.release("v0.1.0")
        await updater().checkNow()
        #expect(world.reports == [["TouchStrip is up to date", "Version 0.1.0 is the latest."]])
        #expect(world.offers == [] && world.installs == [])
    }

    @Test func saysWhyACheckFailed() async {
        world.answer = .failure(.network("The Internet connection appears to be offline."))
        await updater().checkNow()
        world.answer = .failure(.noRelease)
        await updater().checkNow()
        world.answer = .success((503, Data()))
        await updater().checkNow()
        #expect(world.reports == [
            ["Could not check for updates", "The Internet connection appears to be offline."],
            ["Could not check for updates", "No release has been published yet."],
            ["Could not check for updates", "GitHub answered with status 503."],
        ])
        // The user was told, so the log has nothing to add.
        #expect(world.notes == [])
    }

    @Test func saysWhyAnInstallationFailed() async {
        world.release("v0.2.0")
        world.installResult = UpdateInstaller.Failure("could not sign the app. Nothing was installed.")
        let updater = updater()
        await updater.checkNow()
        #expect(world.notes == [])
        #expect(world.reports.count == 1)
        #expect(world.reports.first?.first == "The update could not be installed")
        #expect(world.reports.first?.last?.hasPrefix("could not sign the app. Nothing was installed.\n\n") == true)
        #expect(world.reports.first?.last?.hasSuffix("Library/Logs/TouchStrip/update.log.") == true)
        #expect(!updater.isBusy)
    }

    @Test func doesNotStartASecondCheckWhileOneRuns() async {
        world.release("v0.1.0")
        settings.updatesAutomatically = true
        let updater = updater()
        world.whileFetching = { [world] in
            world.whileFetching = nil
            #expect(updater.isBusy)
            await updater.checkNow()
            await updater.checkIfDue()
        }
        await updater.checkNow()
        #expect(world.fetches == 1)
        #expect(world.reports.count == 1)
        #expect(!updater.isBusy)
    }

    /// The installer is one program working on one app: a second one would trip over the first.
    @Test func doesNotStartAnythingWhileAnInstallationRuns() async {
        world.release("v0.2.0")
        settings.updatesAutomatically = true
        let updater = updater()
        world.whileInstalling = { [world] in
            world.whileInstalling = nil
            #expect(updater.isBusy)
            world.now += 2 * 86400
            await updater.checkNow()
            await updater.checkIfDue()
            await updater.setUpdatesAutomatically(true)
        }
        await updater.checkNow()
        #expect(world.fetches == 1)
        #expect(world.installs == ["0.2.0"])
        #expect(!updater.isBusy)
    }

    // MARK: By itself

    @Test func doesNotTouchTheNetworkUnlessSwitchedOn() async {
        world.release("v0.2.0")
        #expect(!settings.updatesAutomatically)
        await updater().checkIfDue()
        #expect(world.fetches == 0)
        #expect(world.installs == [])
    }

    @Test func installsANewerReleaseWithoutAsking() async {
        world.release("v0.2.0")
        settings.updatesAutomatically = true
        await updater().checkIfDue()
        #expect(world.fetches == 1)
        #expect(world.offers == [])
        #expect(world.installs == ["0.2.0"])
        #expect(world.reports == [])
    }

    @Test func checksOnceADayHoweverOftenItIsAsked() async {
        world.release("v0.1.0")
        settings.updatesAutomatically = true
        let updater = updater()
        await updater.checkIfDue()
        await updater.checkIfDue()
        world.now += 23 * 3600
        await updater.checkIfDue()
        #expect(world.fetches == 1)
        world.now += 3600
        await updater.checkIfDue()
        #expect(world.fetches == 2)
    }

    /// The day counts from any check, so one the user just made is not repeated by the timer.
    @Test func countsACheckByTheUser() async {
        world.release("v0.1.0")
        settings.updatesAutomatically = true
        let updater = updater()
        await updater.checkNow()
        await updater.checkIfDue()
        #expect(world.fetches == 1)
    }

    /// The timer comes every hour. A check that fails must not be repeated with it.
    @Test func waitsADayAfterAFailedCheckToo() async {
        settings.updatesAutomatically = true
        world.answer = .failure(.network("offline"))
        let updater = updater()
        await updater.checkIfDue()
        world.now += 3600
        await updater.checkIfDue()
        #expect(world.fetches == 1)
        world.now += 23 * 3600
        await updater.checkIfDue()
        #expect(world.fetches == 2)
    }

    /// Two checks that overlap would run two installers.
    @Test func doesNotStartASecondCheckByItselfWhileOneRuns() async {
        world.release("v0.2.0")
        settings.updatesAutomatically = true
        let updater = updater()
        world.whileFetching = { [world] in
            world.whileFetching = nil
            #expect(updater.isBusy)
            world.now += 2 * 86400
            await updater.checkIfDue()
        }
        await updater.checkIfDue()
        #expect(world.fetches == 1)
        #expect(world.installs == ["0.2.0"])
    }

    /// Nobody asked, so nobody is interrupted. What went wrong is written down instead.
    @Test func staysQuietAndWritesDownWhatWentWrong() async {
        settings.updatesAutomatically = true
        world.answer = .failure(.network("offline"))
        await updater().checkIfDue()
        world.now += 86400
        world.answer = .success((403, Data()))
        await updater().checkIfDue()
        world.now += 86400
        world.release("v0.1.0")
        await updater().checkIfDue()
        world.now += 86400
        world.release("v0.2.0")
        // The log gets the English wording, whatever the user would be shown.
        var failure = UpdateInstaller.Failure("could not download the release.")
        failure.text = "nie udało się pobrać wydania."
        world.installResult = failure
        let updater = updater()
        await updater.checkIfDue()
        #expect(world.fetches == 4)
        #expect(world.installs == ["0.2.0"])
        #expect(world.reports == [])
        #expect(world.notes == [
            "The check for updates failed: offline",
            "The check for updates failed: GitHub answered with status 403.",
            "TouchStrip 0.2.0 was not installed: could not download the release.",
        ])
        #expect(!updater.isBusy)
    }

    @Test func doesNotInstallWhenSwitchedOffWhileItWasAsking() async {
        world.release("v0.2.0")
        settings.updatesAutomatically = true
        world.whileFetching = { [settings] in settings.updatesAutomatically = false }
        let updater = updater()
        await updater.checkIfDue()
        #expect(world.installs == [])
        #expect(!updater.isBusy)
    }

    @Test func checksAtOnceWhenSwitchedOn() async {
        world.release("v0.2.0")
        let updater = updater()
        await updater.setUpdatesAutomatically(true)
        #expect(settings.updatesAutomatically && updater.updatesAutomatically)
        #expect(world.installs == ["0.2.0"])
        await updater.setUpdatesAutomatically(false)
        #expect(!settings.updatesAutomatically)
        #expect(world.fetches == 1)
    }

    /// Switching it on is a request to update now, also right after an offer that was declined.
    @Test func checksWhenSwitchedOnEvenRightAfterAnotherCheck() async {
        world.release("v0.2.0")
        world.acceptsOffer = false
        let updater = updater()
        await updater.checkNow()
        #expect(world.installs == [])
        await updater.setUpdatesAutomatically(true)
        #expect(world.fetches == 2)
        #expect(world.installs == ["0.2.0"])
        #expect(world.offers.count == 1)
    }
}

/// `UserDefaults` that keeps everything in memory. `Settings` reads and writes through the
/// methods overridden here, so nothing reaches the preferences of this Mac.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    private var registered: [String: Any] = [:]

    init() {
        // Without a suite, and never asked for anything: every access is answered below.
        super.init(suiteName: nil)!
    }

    override func register(defaults registrationDictionary: [String: Any]) {
        registered.merge(registrationDictionary) { _, new in new }
    }

    override func object(forKey defaultName: String) -> Any? {
        values[defaultName] ?? registered[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }

    override func set(_ value: Bool, forKey defaultName: String) {
        values[defaultName] = value
    }

    override func removeObject(forKey defaultName: String) {
        values[defaultName] = nil
    }

    override func bool(forKey defaultName: String) -> Bool {
        object(forKey: defaultName) as? Bool ?? false
    }

    override func double(forKey defaultName: String) -> Double {
        object(forKey: defaultName) as? Double ?? 0
    }

    override func data(forKey defaultName: String) -> Data? {
        object(forKey: defaultName) as? Data
    }
}

@Suite struct MemoryDefaultsTests {
    /// The stand-in has to behave like the real thing where `Settings` relies on it.
    @Test func settingsWorkOnItAsOnTheRealStore() {
        let defaults = MemoryDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.isEnabled && settings.restoresCursor && settings.hidesCursor)
        #expect(settings.scrollMultiplier == 1)
        #expect(!settings.updatesAutomatically)
        #expect(settings.lastUpdateCheck == nil)

        settings.isEnabled = false
        settings.hidesCursor = false
        settings.updatesAutomatically = true
        settings.lastUpdateCheck = Date(timeIntervalSince1970: 5)
        #expect(!settings.isEnabled && !settings.hidesCursor)
        #expect(!Settings(defaults: defaults).hidesCursor)
        #expect(settings.updatesAutomatically)
        #expect(settings.lastUpdateCheck == Date(timeIntervalSince1970: 5))
        settings.lastUpdateCheck = nil
        #expect(settings.lastUpdateCheck == nil)
        // A second reader of the same store sees what the first one wrote.
        #expect(Settings(defaults: defaults).updatesAutomatically)
    }

    @Test func nothingReachesThePreferencesOfThisMac() {
        let key = "TouchStripTests.\(UUID().uuidString)"
        MemoryDefaults().set(true, forKey: key)
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }
}
