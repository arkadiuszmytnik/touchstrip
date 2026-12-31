import Foundation
import Testing
@testable import TouchStrip

@Suite struct UpdateCheckTests {
    private let current = Version("0.1.0")!

    private func outcome(_ status: Int, _ body: String) -> Result<UpdateCheck.Outcome, UpdateCheck.Failure> {
        UpdateCheck.outcome(current: current, status: status, body: Data(body.utf8))
    }

    @Test func offersANewerRelease() {
        let body = #"{"url":"https://api.github.com/x","tag_name":"v0.2.0","name":"TouchStrip 0.2.0","draft":false}"#
        #expect(outcome(200, body) == .success(.available(Version("0.2.0")!)))
    }

    /// An older "latest" release would be a downgrade.
    @Test func keepsWhatIsInstalledWhenItIsTheSameOrNewer() {
        #expect(outcome(200, #"{"tag_name":"v0.1.0"}"#) == .success(.upToDate))
        #expect(outcome(200, #"{"tag_name":"v0.0.9"}"#) == .success(.upToDate))
        #expect(outcome(200, #"{"tag_name":"v0.1"}"#) == .success(.upToDate))
    }

    /// The archive of a version is looked for under the tag v<version>, so a release tagged in
    /// another way could be offered but never downloaded.
    @Test func onlyCountsATagWithTheV() {
        #expect(outcome(200, #"{"tag_name":"0.2.0"}"#) == .failure(.unreadable))
        #expect(outcome(200, #"{"tag_name":"0.1.0"}"#) == .failure(.unreadable))
    }

    @Test func saysWhyThereIsNoAnswer() {
        #expect(outcome(404, #"{"message":"Not Found"}"#) == .failure(.noRelease))
        #expect(outcome(403, #"{"message":"rate limit"}"#) == .failure(.status(403)))
        #expect(outcome(500, "") == .failure(.status(500)))
        #expect(outcome(200, "<html>") == .failure(.unreadable))
        #expect(outcome(200, #"{"name":"no tag"}"#) == .failure(.unreadable))
        #expect(outcome(200, #"{"tag_name":"nightly"}"#) == .failure(.unreadable))
        #expect(outcome(200, #"{"tag_name":7}"#) == .failure(.unreadable))
    }

    /// A body with a newer tag does not count under another status.
    @Test func onlyBelievesASuccessfulAnswer() {
        #expect(outcome(404, #"{"tag_name":"v9.0.0"}"#) == .failure(.noRelease))
        #expect(outcome(302, #"{"tag_name":"v9.0.0"}"#) == .failure(.status(302)))
    }

    @Test func checksOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(UpdateCheck.isDue(lastCheck: nil, now: now))
        #expect(!UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-23 * 3600), now: now))
        #expect(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-24 * 3600), now: now))
        #expect(!UpdateCheck.isDue(lastCheck: now, now: now))
        // The clock was set back: the last check lies in the future and would never come due.
        #expect(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }

    @Test func asksAndDownloadsOnlyAtGitHubOverHTTPS() {
        #expect(UpdateCheck.latestRelease.absoluteString
            == "https://api.github.com/repos/arkadiuszmytnik/touchstrip/releases/latest")
        #expect(UpdateCheck.archive(of: Version("v0.2.0")!).absoluteString
            == "https://github.com/arkadiuszmytnik/touchstrip/releases/download/v0.2.0/TouchStrip.zip")
    }

    /// What the system would add by itself tells GitHub the version of macOS and the languages
    /// of the user. The README promises less.
    @Test func tellsGitHubTheVersionOfTheAppAndNothingAboutTheMac() {
        let request = UpdateCheck.request(from: Version("0.1.0")!)
        #expect(request.url == UpdateCheck.latestRelease)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "TouchStrip/0.1.0")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "en")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func wordsAFailureForTheUserAndForTheLog() {
        #expect(UpdateCheck.Failure.status(429).text == "GitHub answered with status 429.")
        #expect(UpdateCheck.Failure.status(429).englishText == "GitHub answered with status 429.")
        #expect(UpdateCheck.Failure.noRelease.englishText == "No release has been published yet.")
        #expect(UpdateCheck.Failure.unreadable.englishText == "The answer from GitHub could not be read.")
        #expect(UpdateCheck.Failure.network("offline").englishText == "offline")
    }

    // MARK: Running the installer

    @Test func tellsTheInstallerWhichReleaseToFetchAndWhereToPutIt() {
        let environment = UpdateInstaller.environment(
            base: ["HOME": "/Users/someone", "TMPDIR": "/var/folders/x/T/", "USER": "someone", "LOGNAME": "someone",
                   "PATH": "/opt/odd/bin", "TOUCHSTRIP_URL": "https://example.com/x.zip",
                   "TOUCHSTRIP_INSTALL_DIR": "/elsewhere", "TOUCHSTRIP_REPO": "someone/else"],
            version: Version("0.2.0")!, installDirectory: "/Applications")
        #expect(environment == [
            "HOME": "/Users/someone", "TMPDIR": "/var/folders/x/T/", "USER": "someone", "LOGNAME": "someone",
            // The installer runs the tools of the system, wherever the app was started from.
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TOUCHSTRIP_URL": "https://github.com/arkadiuszmytnik/touchstrip/releases/download/v0.2.0/TouchStrip.zip",
            "TOUCHSTRIP_EXPECT_VERSION": "0.2.0",
            "TOUCHSTRIP_INSTALL_DIR": "/Applications",
            "TOUCHSTRIP_OPEN_ONLY_IF_RUNNING": "1",
        ])
    }

    /// The installer runs as a child of an app that holds privacy permissions. Whoever started
    /// the app must not get to steer the shell through its environment.
    @Test func passesNothingOnThatCouldSteerTheShell() {
        let environment = UpdateInstaller.environment(
            base: ["BASH_ENV": "/tmp/x", "ENV": "/tmp/x", "DYLD_INSERT_LIBRARIES": "/tmp/x.dylib",
                   "SIGN_IDENTITY": "Mine", "IFS": "x", "SHELLOPTS": "xtrace", "CDPATH": "/tmp"],
            version: Version("0.2.0")!, installDirectory: "/Applications")
        #expect(Set(environment.keys)
            == ["PATH", "TOUCHSTRIP_URL", "TOUCHSTRIP_EXPECT_VERSION", "TOUCHSTRIP_INSTALL_DIR",
                "TOUCHSTRIP_OPEN_ONLY_IF_RUNNING"])
    }

    @Test func leavesABuildInACheckoutAlone() {
        let build = URL(fileURLWithPath: "/Users/someone/code/touchstrip/build/TouchStrip.app")
        let installed = URL(fileURLWithPath: "/Users/someone/Applications/TouchStrip.app")
        let files: Set = ["/Users/someone/code/touchstrip/Package.swift"]
        #expect(UpdateInstaller.isBuild(build, exists: files.contains))
        #expect(!UpdateInstaller.isBuild(installed, exists: files.contains))
    }

    @Test func updatesTheAppWhereItIs() {
        let home = URL(fileURLWithPath: "/Users/someone/Applications/TouchStrip.app")
        #expect(UpdateInstaller.installDirectory(of: home, isWritable: { _ in true }) == "/Users/someone/Applications")
        #expect(UpdateInstaller.installDirectory(of: home, isWritable: { _ in false }) == nil)
        // The installer installs under this name only.
        let renamed = URL(fileURLWithPath: "/Applications/TouchStrip 2.app")
        #expect(UpdateInstaller.installDirectory(of: renamed, isWritable: { _ in true }) == nil)
        // macOS runs a quarantined app from a copy elsewhere, which is not where it lives.
        let moved = URL(fileURLWithPath: "/private/var/folders/ab/T/AppTranslocation/1234/d/TouchStrip.app")
        #expect(UpdateInstaller.installDirectory(of: moved, isWritable: { _ in true }) == nil)
    }

    @Test func quotesTheReasonTheInstallerGave() {
        let log = """
        Downloading https://github.com/arkadiuszmytnik/touchstrip/releases/download/v0.2.0/TouchStrip.zip
        curl: (22) The requested URL returned error: 404
        TouchStrip installer: could not download the release. Is there one yet?

        """
        #expect(UpdateInstaller.failureReason(output: log, status: 1).text == "could not download the release. Is there one yet?")
        #expect(UpdateInstaller.failureReason(output: "codesign: errSecInternalComponent\n\n", status: 1).text
            == "codesign: errSecInternalComponent")
        #expect(UpdateInstaller.failureReason(output: "", status: 9).text == "The installer ended with status 9.")
        #expect(UpdateInstaller.failureReason(output: " \n\n", status: 9).logText == "The installer ended with status 9.")
    }

    /// The installer of the app hands over to the one in the release, and both may complain.
    /// The last complaint is the one that ended it.
    @Test func quotesTheLastReasonOfSeveral() {
        let output = """
        TouchStrip installer: the first complaint
        something in between
        TouchStrip installer: the reason it ended
        a trailing line
        """
        #expect(UpdateInstaller.failureReason(output: output, status: 1) == UpdateInstaller.Failure("the reason it ended"))
    }

    /// What the app says itself is worded for the user and, in English, for the log.
    @Test func wordsAReasonOfItsOwnForTheUserAndForTheLog() {
        let failure = UpdateInstaller.Failure(.cannotReplaceHere, "/Applications")
        #expect(failure.text == Text.cannotReplaceHere.localized("/Applications"))
        #expect(failure.logText == "This copy of TouchStrip cannot be replaced where it is, in /Applications. "
            + "Install TouchStrip again with the installer.")
        #expect(UpdateInstaller.Failure(.installerMissing).logText == "The installer is missing from the app.")
        #expect(UpdateInstaller.Failure("as the installer said it").logText == "as the installer said it")
    }
}
