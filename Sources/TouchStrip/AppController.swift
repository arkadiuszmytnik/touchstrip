import AppKit
import TouchStripCore
import TouchStripKit

/// The running app: connects the touch controller and the display to the gesture pipeline and owns
/// the state the menu shows.
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    private let opensTestScreen: Bool
    private let settings: Settings
    private let device = TouchDevice()
    private let locator = DisplayLocator()
    private let performer: ActionPerformer
    private let scaler: DisplayScaler
    private let closedLid: ClosedLid
    let brightness = BrightnessWorker()
    private let testScreen = TestScreenWindow()
    private var pipeline = TouchPipeline()
    private var statusMenu: StatusMenu?
    private var permissionTimer: Timer?
    /// False while fast user switching has handed the console to another user.
    private var isSessionActive = true {
        didSet { closedLid.isSessionActive = isSessionActive }
    }
    /// The touch in progress began on the calibration screen, so nothing of it may be injected,
    /// also not what follows after that screen has closed.
    private var discardsTouch = false
    private var signalTrap: SignalTrap?
    /// The test screen asked for at launch is still to be opened, see `openTestScreenWhenSettled()`.
    private(set) var isTestScreenPending = false
    private var activity: NSObjectProtocol?

    /// Nil for a bare binary, which cannot be updated.
    private(set) var updater: Updater?
    private(set) var display: DisplayInfo?
    private(set) var accessibility = Permissions.accessibility
    private(set) var inputMonitoring = Permissions.inputMonitoring

    var deviceState: TouchDeviceState { device.state }
    var isEnabled: Bool { settings.isEnabled }
    var restoresCursor: Bool { settings.restoresCursor }
    var hidesCursor: Bool { settings.hidesCursor }
    /// False where macOS gives a background app no way to hide the cursor.
    var canHideCursor: Bool { EventInjector.canHideCursor }
    var enlargesPicture: Bool { settings.enlargesPicture }
    /// False where this macOS has no way to show the desktop of the strip enlarged.
    var canEnlargePicture: Bool { scaler.isAvailable }
    var pictureState: DisplayScaler.State { scaler.state }
    var usesStripWithLidClosed: Bool { settings.usesStripWithLidClosed }
    /// False for a Mac without a lid, which has no such choice.
    var hasLid: Bool { closedLid.hasLid }

    /// Nothing is started here: that is left to `applicationDidFinishLaunching`.
    ///
    /// - Parameters:
    ///   - performer: Nil for the one that posts real events.
    ///   - scaler: Nil for the one that changes the real displays.
    ///   - closedLid: Nil for the one that puts the real Mac to sleep.
    init(opensTestScreen: Bool, settings: Settings = Settings(), performer: ActionPerformer? = nil,
         scaler: DisplayScaler? = nil, closedLid: ClosedLid? = nil) {
        self.opensTestScreen = opensTestScreen
        self.settings = settings
        self.performer = performer ?? ActionPerformer()
        self.scaler = scaler ?? DisplayScaler()
        self.closedLid = closedLid ?? ClosedLid()
        super.init()
    }

    /// Without Accessibility every injected event is discarded. Seizing then would only take away
    /// the pointer behaviour that macOS provides by itself. An inactive session must leave the
    /// controller to whoever is at the console.
    nonisolated static func shouldSeize(isEnabled: Bool, accessibility: PermissionStatus,
                                        isSessionActive: Bool) -> Bool {
        isEnabled && accessibility == .granted && isSessionActive
    }

    /// Whether the login session is the one at the console, from what
    /// `CGSessionCopyCurrentDictionary` gives. True where macOS does not tell.
    nonisolated static func isAtConsole(_ session: [String: Any]?) -> Bool {
        session?[kCGSessionOnConsoleKey as String] as? Bool ?? true
    }

    /// A missing permission is polled quickly, so that a grant takes effect at once. Granted ones
    /// are still watched, because they can be switched off again while the app runs.
    nonisolated static func pollInterval(accessibility: PermissionStatus,
                                         inputMonitoring: PermissionStatus) -> TimeInterval {
        accessibility == .granted && inputMonitoring == .granted ? 5 : 1
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ctrl-C and `kill` must not leave an injected drag holding the button down.
        signalTrap = SignalTrap(signals: [SIGINT, SIGTERM]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        // A menu bar app without windows is a candidate for App Nap, which would delay the timers
        // behind momentum scrolling and cursor restoring. The system may still go to sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Handling touch input")
        // Before anything puts a text on screen.
        Text.use(language: settings.language)
        applyGestureSettings()
        statusMenu = StatusMenu(controller: self)
        updater = Updater.forThisApp(settings: settings)
        updater?.start()

        Trace.note("permissions: accessibility \(accessibility), input monitoring \(inputMonitoring)")
        requestMissingPermissions()
        observeHardware()
        // The notices of fast user switching tell a change. An app started while another user is
        // at the console, as after an update, gets none.
        isSessionActive = Self.isAtConsole(CGSessionCopyCurrentDictionary() as? [String: Any])
        updateDisplay()
        applyPictureSetting()
        applyLidSetting()
        startDeviceIfAllowed()

        if opensTestScreen {
            if display == nil {
                FileHandle.standardError.write(Data("TouchStrip: the strip display is not connected.\n".utf8))
            }
            openTestScreenWhenSettled()
        }
    }

    /// Opens the test screen once the picture is no longer on its way to being enlarged. Opened
    /// before that, it would be closed a second later, when the desktop under it changes.
    func openTestScreenWhenSettled() {
        isTestScreenPending = true
        openPendingTestScreen()
    }

    private func openPendingTestScreen() {
        guard isTestScreenPending, scaler.state != .changing else { return }
        isTestScreenPending = false
        openTestScreen()
    }

    /// Takes over what earlier runs stored about how touches are turned into events.
    func applyGestureSettings() {
        pipeline.calibration = settings.calibration
        performer.scrollMultiplier = settings.scrollMultiplier
        performer.restoresCursor = settings.restoresCursor
        performer.hidesCursor = settings.hidesCursor
    }

    /// Takes over whether the strip shows its desktop enlarged, and starts on it.
    func applyPictureSetting() {
        scaler.onChange = { [weak self] state in
            Trace.note("picture \(state)")
            // The panel has been through a change of mode, after which it may not have answered.
            self?.brightness.invalidate()
            self?.statusMenu?.forgetBrightness()
            self?.openPendingTestScreen()
        }
        if Trace.isEnabled { scaler.onNote = { Trace.note($0) } }
        scaler.setWanted(settings.enlargesPicture)
    }

    /// Takes over what a closed lid means, and begins to follow the lid.
    func applyLidSetting() {
        if Trace.isEnabled { closedLid.onNote = { Trace.note($0) } }
        closedLid.usesStrip = settings.usesStripWithLidClosed
        closedLid.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        interruptGesture()
        performer.finishNow()
        performer.revealCursor()
        device.stop()
        // Not needed for the strip to get its own desktop back, which macOS sees to when the
        // process is gone. Done here it happens before the menu bar icon disappears.
        scaler.shutDown()
    }

    // MARK: Menu commands

    func setEnabled(_ enabled: Bool) {
        settings.isEnabled = enabled
        if enabled {
            startDeviceIfAllowed()
        } else {
            releaseDevice()
        }
    }

    func setRestoresCursor(_ restores: Bool) {
        settings.restoresCursor = restores
        performer.restoresCursor = restores
    }

    func setHidesCursor(_ hides: Bool) {
        settings.hidesCursor = hides
        performer.hidesCursor = hides
    }

    /// Takes a few seconds, in which the strip goes dark once or twice.
    func setEnlargesPicture(_ enlarges: Bool) {
        settings.enlargesPicture = enlarges
        scaler.setWanted(enlarges)
    }

    /// Unticked while the lid is closed and the strip is the only display, the Mac goes to sleep.
    func setUsesStripWithLidClosed(_ uses: Bool) {
        settings.usesStripWithLidClosed = uses
        closedLid.usesStrip = uses
    }

    /// The language picked under Settings, or nil while the app follows the system.
    var language: String? { Language.chosen(settings.language, among: Language.available()) }

    /// Takes effect at once: the menu is rebuilt when it opens, and an open overlay is redrawn.
    func setLanguage(_ code: String?) {
        settings.language = code
        Text.use(language: code)
        testScreen.redraw()
    }

    func openTestScreen() {
        guard let display else { return }
        testScreen.showTest(on: display)
    }

    func startCalibration() {
        guard let display else { return }
        // Nothing may stay pressed or coasting while the actions are being discarded.
        interruptGesture()
        testScreen.showCalibration(on: display) { [weak self] calibration in
            self?.apply(calibration)
        }
    }

    var isCalibrated: Bool { settings.calibration != .identity }

    func resetCalibration() {
        apply(.identity)
    }

    private func apply(_ calibration: Calibration) {
        settings.calibration = calibration
        pipeline.calibration = calibration
    }

    // MARK: Hardware

    private func observeHardware() {
        device.onReport = { [weak self] bytes, time in
            self?.handle(report: bytes, time: time)
        }
        device.onStateChange = { [weak self] state in
            Trace.note("controller \(state)")
            guard let self else { return }
            self.statusMenu?.updateIcon()
            guard state != .seized else { return }
            self.testScreen.closeCalibration()
            self.interruptGesture()
        }
        locator.onChange = { [weak self] in self?.displaysDidChange() }
        locator.startObserving()
        // The release report of a finger lifted during sleep never arrives.
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        // macOS may have dropped the mirroring or the mode of the panel while it slept.
        workspace.addObserver(
            self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        // While the displays sleep the picture is not looked after. It is looked at when they wake.
        workspace.addObserver(
            self, selector: #selector(screensDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        // Fast user switching.
        workspace.addObserver(
            self, selector: #selector(sessionDidResignActive),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(sessionDidBecomeActive),
            name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    }

    @objc func systemWillSleep() {
        Trace.note("the Mac goes to sleep")
        interruptGesture()
        closedLid.willSleep()
    }

    @objc func systemDidWake() {
        Trace.note("the Mac woke up")
        scaler.systemDidWake()
        closedLid.didWake()
    }

    @objc func screensDidWake() {
        Trace.note("the displays woke up")
        scaler.displaysDidWake()
        closedLid.didWake()
    }

    @objc func sessionDidResignActive() {
        isSessionActive = false
        releaseDevice()
    }

    @objc func sessionDidBecomeActive() {
        isSessionActive = true
        startDeviceIfAllowed()
    }

    private var mayHoldDevice: Bool {
        Self.shouldSeize(isEnabled: settings.isEnabled, accessibility: accessibility,
                         isSessionActive: isSessionActive)
    }

    private func startDeviceIfAllowed() {
        guard mayHoldDevice else { return }
        device.start()
    }

    /// Gives the controller back to macOS, ending whatever it had in flight.
    private func releaseDevice() {
        testScreen.closeCalibration()
        interruptGesture()
        device.stop()
    }

    /// Ends the gesture in flight. A discarded touch has injected no beginning, so nothing is
    /// injected to end it either.
    private func interruptGesture() {
        let actions = pipeline.reset()
        performer.interrupt(discardsTouch ? [] : actions)
        discardsTouch = false
    }

    private func handle(report: UnsafeBufferPointer<UInt8>, time: TimeInterval) {
        let wasIdle = pipeline.recognizer.isIdle
        let actions = pipeline.handle(report: report, time: time)
        let isIdle = pipeline.recognizer.isIdle
        Trace.report(report, time: time)
        Trace.actions(actions, time: time)

        if wasIdle && !isIdle {
            discardsTouch = testScreen.isCalibrating
            if performer.touchBegan() { pipeline.markTouchAsCatch() }
        }

        if testScreen.isCalibrating {
            // Calibration measures the raw panel position, so nothing is injected.
            if !wasIdle, isIdle, let point = pipeline.lastRawUnitPoint {
                testScreen.calibrationTapped(at: point)
            }
        } else if !discardsTouch {
            performer.perform(actions)
        }
        if isIdle { discardsTouch = false }
    }

    /// The displays were connected, disconnected or rearranged.
    func displaysDidChange() {
        Trace.note("displays changed")
        // Also when the strip keeps its place: it may have been unplugged and plugged back in.
        brightness.invalidate()
        statusMenu?.forgetBrightness()
        updateDisplay()
        scaler.displaysChanged()
        closedLid.displaysChanged()
    }

    private func updateDisplay() {
        display = locator.current()
        let geometry = display.map(DisplayGeometry.init)
        guard geometry != pipeline.geometry else { return }

        Trace.note("display \(geometry.map { "\($0.bounds) rotation \($0.rotation.rawValue)" } ?? "absent")")
        testScreen.close()
        interruptGesture()
        pipeline.geometry = geometry
        if let geometry {
            pipeline.recognizer.config = .forDisplay(bounds: geometry.bounds)
        }
    }

    // MARK: Permissions

    private func requestMissingPermissions() {
        // Asking also adds the app to the list in System Settings, so the user only has to switch it on.
        if accessibility != .granted { Permissions.promptForAccessibility() }
        if inputMonitoring != .granted { Permissions.requestInputMonitoring() }
        schedulePoll()
    }

    /// Reads the permissions again. Accessibility granted while the app runs is picked up here.
    /// Input Monitoring is not: on macOS 27.2 the answer stayed what it was at launch until the app
    /// was started again, which is why the menu offers a restart.
    func refreshPermissions() {
        let couldRead = inputMonitoring == .granted
        let (hadAccessibility, hadInputMonitoring) = (accessibility, inputMonitoring)
        accessibility = Permissions.accessibility
        inputMonitoring = Permissions.inputMonitoring
        if accessibility != hadAccessibility || inputMonitoring != hadInputMonitoring {
            Trace.note("permissions: accessibility \(accessibility), input monitoring \(inputMonitoring)")
        }
        // A controller whose events would be discarded is given back to macOS. One opened under
        // a different Input Monitoring answer is opened again: it neither starts reporting after a
        // grant nor is rightly held after the permission is switched off.
        if !mayHoldDevice || couldRead != (inputMonitoring == .granted) {
            device.stop()
        }
        startDeviceIfAllowed()
        schedulePoll()
    }

    /// Replaces the timer only when the interval changes, so there is never more than one.
    private func schedulePoll() {
        let interval = Self.pollInterval(accessibility: accessibility, inputMonitoring: inputMonitoring)
        guard permissionTimer?.timeInterval != interval else { return }
        permissionTimer?.invalidate()
        permissionTimer = .onMain(every: interval, repeats: true) { [weak self] in
            self?.refreshPermissions()
        }
    }
}
