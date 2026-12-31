import Foundation

/// Every text the app shows on screen. The English wording is the text itself and also the key of
/// its translations, which live in `packaging/Resources/<language>.lproj/Localizable.strings` and
/// which only the app bundle carries. A bare binary has none and shows English.
///
/// The app follows the language of the system until the user picks one under Settings, see
/// `Language`. A text is looked up whenever it is shown, so a new choice holds from the next
/// menu and the next redraw on, without a restart.
///
/// What macOS words itself, the reason of a network or system error, is not among the texts and
/// stays in the language of the system. The app puts a title of its own above it.
///
/// The command line is not translated: usage, `diagnose`, `selftest` and what the other commands
/// print stay English, as the commands themselves are. So does what the installer prints, also
/// where the app quotes it as the reason an update failed.
enum Text: String, CaseIterable {
    // The menu.
    case brightness = "Brightness"
    case enlargePicture = "Enlarge Picture"
    case enabled = "Enabled"
    case restoreCursor = "Restore Cursor"
    case hideCursor = "Hide Cursor While Touching"
    case settings = "Settings"
    case diagnostics = "Diagnostics"
    case quit = "Quit TouchStrip"

    // Under Settings.
    case testScreen = "Test Screen"
    case calibrate = "Calibrate…"
    case resetCalibration = "Reset Calibration"
    /// Only on a Mac with a lid. Unticked, closing the lid puts the Mac to sleep where the strip
    /// is the only display.
    case useWithLidClosed = "Use as Display with Lid Closed"
    case launchAtLogin = "Launch at Login"
    case couldNotChangeLaunchAtLogin = "Launch at Login could not be changed"
    case language = "Language"
    /// The first entry under Language: no choice, the app follows the system.
    case systemLanguage = "System Language"
    case updateAutomatically = "Update Automatically"
    case checkForUpdates = "Check for Updates…"

    // Updates. The next two are filled in with a version.
    case updateAvailable = "TouchStrip %@ is available"
    case updateAvailableDetail = "You have version %@. Installing the update restarts TouchStrip."
    case install = "Install"
    case later = "Later"
    /// The one button of an alert that only tells something.
    case ok = "OK"
    case upToDate = "TouchStrip is up to date"
    /// Filled in with the version that is running.
    case upToDateDetail = "Version %@ is the latest."
    case couldNotCheck = "Could not check for updates"
    case noReleaseYet = "No release has been published yet."
    /// Filled in with the status code of the answer.
    case githubAnswered = "GitHub answered with status %ld."
    case answerNotUnderstood = "The answer from GitHub could not be read."
    case couldNotInstall = "The update could not be installed"
    case installerMissing = "The installer is missing from the app."
    /// Filled in with the exit status.
    case installerEnded = "The installer ended with status %ld."
    /// Filled in with the folder the app is in.
    case cannotReplaceHere = "This copy of TouchStrip cannot be replaced where it is, in %@. Install TouchStrip again with the installer."
    /// Filled in with the path of the file.
    case fullLogIn = "The full log is in %@."

    // The state of things, under Diagnostics and, when something is wrong, on top of the menu.
    /// Filled in with one of the controller states below.
    case controller = "Controller: %@"
    case connected = "connected"
    case notFound = "not found"
    case releasedDisabled = "released (disabled)"
    case releasedNeedsAccessibility = "released (needs Accessibility)"
    case needsInputMonitoring = "needs Input Monitoring"
    /// Filled in with the error code of the system.
    case cannotOpen = "cannot open (0x%08X)"
    /// Filled in with the width and height in points.
    case displaySize = "Display: %ld x %ld"
    case displayNotFound = "Display: not found"
    case accessibility = "Accessibility"
    case inputMonitoring = "Input Monitoring"
    /// The next three are filled in with the name of a permission.
    case permissionGranted = "%@: granted"
    case permissionMissing = "%@: missing"
    case permissionOpenSettings = "%@: missing, open System Settings…"
    case restartAfterGranting = "Granted it? Restart TouchStrip"
    case quitAfterGranting = "Granted it? Quit TouchStrip and start it again"
    case couldNotRestart = "TouchStrip could not restart itself."
    /// Filled in with the version that is running.
    case version = "Version: %@"

    // The test screen.
    case tap = "Tap"
    case doubleTap = "Double tap"
    case holdThenLift = "Hold, then lift"
    case swipe = "Swipe"
    case holdThenDrag = "Hold, then drag"
    case tryEachGesture = "Try each gesture"
    case allOfThemWork = "All of them work"
    case marksShowClicks = "Marks show where each click arrives."
    case close = "Close"
    case click = "Click"
    case doubleClick = "Double click"
    case rightClick = "Right click"
    case drag = "Drag"
    case scroll = "Scroll"
    /// Filled in with the horizontal and vertical total in points.
    case scrolled = "Scrolled  x %ld  y %ld"
    /// Filled in with the name of an event and where it arrived.
    case eventAt = "%@ at %ld, %ld"
    /// Appended to the line above, filled in with the distance to the nearest target.
    case offTarget = ", off target by %+.0f, %+.0f"

    // Calibration.
    case tapTheCross = "Tap the centre of the cross. Press Escape to cancel."
    case tapTooFar = "That tap was too far from the cross. Try again."
    /// Filled in with the number of the target and how many there are.
    case targetOf = "Target %ld of %ld"
    case calibrationSaved = "Calibration saved."
    case tapsDisagree = "The taps did not agree well enough. Start again with the first cross."

    // The window of `selftest`.
    case selfTestRunning = "TouchStrip self test, please do not touch the mouse"

    /// Where the texts come from, see `Language.texts`. Read from any thread, set from the main one.
    private final class Source: @unchecked Sendable {
        private let lock = NSLock()
        private var bundle = Bundle.main

        var current: Bundle {
            get { lock.withLock { bundle } }
            set { lock.withLock { bundle = newValue } }
        }
    }

    private static let source = Source()

    /// Shows the texts in a language of the bundle from now on, or in that of the system with nil.
    static func use(language code: String?) {
        source.current = Language.texts(for: code)
    }

    /// Whether the language the app shows is written from right to left.
    static var isRightToLeft: Bool {
        isRightToLeft(in: source.current)
    }

    /// Whether the language of a source of texts is written from right to left.
    static func isRightToLeft(in texts: Bundle) -> Bool {
        Language.code(of: texts).map(Language.isRightToLeft) ?? false
    }

    /// The text in the language the app shows.
    var localized: String {
        localized(in: Text.source.current)
    }

    /// The text as a bundle has it, or the English text where it has none.
    func localized(in bundle: Bundle) -> String {
        bundle.localizedString(forKey: rawValue, value: rawValue, table: nil)
    }

    /// The text with its placeholders filled in.
    func localized(_ arguments: CVarArg...) -> String {
        localized(filledWith: arguments)
    }

    func localized(filledWith arguments: [CVarArg]) -> String {
        String(format: localized, arguments: arguments)
    }

    /// The English text with its placeholders filled in, for the log.
    func english(_ arguments: CVarArg...) -> String {
        english(filledWith: arguments)
    }

    func english(filledWith arguments: [CVarArg]) -> String {
        String(format: rawValue, arguments: arguments)
    }
}
