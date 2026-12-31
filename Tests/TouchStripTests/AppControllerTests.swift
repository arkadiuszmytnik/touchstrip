import AppKit
import Testing
import TouchStripKit
@testable import TouchStrip

@Suite struct AppControllerTests {
    @Test(arguments: [(true, PermissionStatus.granted, true, true), (true, .denied, true, false),
                      (true, .unknown, true, false), (false, .granted, true, false),
                      (true, .granted, false, false)])
    func seizesOnlyWhenTouchCanBeDelivered(isEnabled: Bool, accessibility: PermissionStatus,
                                           isSessionActive: Bool, expected: Bool) {
        #expect(AppController.shouldSeize(isEnabled: isEnabled, accessibility: accessibility,
                                          isSessionActive: isSessionActive) == expected)
    }

    @Test(arguments: [(PermissionStatus.granted, PermissionStatus.granted, 5.0), (.denied, .granted, 1),
                      (.granted, .denied, 1), (.granted, .unknown, 1)])
    func pollsFasterWhileAPermissionIsMissing(accessibility: PermissionStatus, inputMonitoring: PermissionStatus,
                                              expected: Double) {
        #expect(AppController.pollInterval(accessibility: accessibility,
                                           inputMonitoring: inputMonitoring) == expected)
    }

    /// A controller on settings kept in memory, an injector that only takes notes and displays
    /// that are played. It is never launched: launching asks for permissions and takes hold of
    /// the touch controller.
    @MainActor private struct Rig {
        let defaults = MemoryDefaults()
        let injector = RecordingInjector()
        let displays = ScalerWorld()
        /// Played as well: the real one would put the Mac to sleep that runs the tests.
        let mac = LidWorld()
        var settings: Settings { Settings(defaults: defaults) }

        func controller() -> AppController {
            AppController(opensTestScreen: false, settings: settings,
                          performer: ActionPerformer(injector: injector), scaler: displays.scaler(),
                          closedLid: mac.closedLid())
        }
    }

    /// What was switched off in an earlier run stays off in the next one.
    @MainActor @Test func theStoredCursorChoicesReachTheInjectorAtLaunch() {
        let rig = Rig()
        rig.settings.hidesCursor = false
        rig.settings.restoresCursor = false
        let controller = rig.controller()
        #expect(rig.injector.hidesCursor && rig.injector.restoresCursor)

        controller.applyGestureSettings()
        #expect(!rig.injector.hidesCursor)
        #expect(!rig.injector.restoresCursor)
    }

    @MainActor @Test func withNothingStoredTheCursorIsHiddenAndPutBack() {
        let rig = Rig()
        rig.injector.hidesCursor = false
        rig.injector.restoresCursor = false
        rig.controller().applyGestureSettings()
        #expect(rig.injector.hidesCursor)
        #expect(rig.injector.restoresCursor)
    }

    /// The menu switch has to do both: tell the injector now and remember it for the next run.
    @MainActor @Test func theMenuSwitchForHidingTheCursorTakesEffectAndIsKept() {
        let rig = Rig()
        let controller = rig.controller()
        controller.setHidesCursor(false)
        #expect(!rig.injector.hidesCursor)
        #expect(!rig.settings.hidesCursor)
        #expect(!controller.hidesCursor)

        controller.setHidesCursor(true)
        #expect(rig.injector.hidesCursor)
        #expect(rig.settings.hidesCursor)
    }

    @MainActor @Test func theMenuSwitchForPuttingTheCursorBackTakesEffectAndIsKept() {
        let rig = Rig()
        let controller = rig.controller()
        controller.setRestoresCursor(false)
        #expect(!rig.injector.restoresCursor)
        #expect(!rig.settings.restoresCursor)
        #expect(!controller.restoresCursor)
    }

    /// Nothing may be left out of sight or held down by an app that is gone.
    @MainActor @Test func quittingEndsTheInteractionAndShowsTheCursor() {
        let rig = Rig()
        let controller = rig.controller()
        rig.injector.isCursorHidden = true
        controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(rig.injector.calls.suffix(2) == ["finish", "reveal"])
        #expect(!rig.injector.isCursorHidden)
    }

    // MARK: The enlarged picture

    @MainActor @Test func withNothingStoredThePictureIsEnlarged() {
        let rig = Rig()
        let controller = rig.controller()
        #expect(controller.enlargesPicture)
        #expect(rig.displays.log.isEmpty)

        controller.applyPictureSetting()
        rig.displays.settle()
        #expect(controller.pictureState == .on)
        #expect(rig.displays.showsTheEnlargedDesktop)
    }

    @MainActor @Test func aPictureSwitchedOffStaysAsItIsInTheNextRun() {
        let rig = Rig()
        rig.settings.enlargesPicture = false
        let controller = rig.controller()
        controller.applyPictureSetting()
        rig.displays.settle()
        #expect(!controller.enlargesPicture)
        #expect(controller.pictureState == .off)
        #expect(rig.displays.log.isEmpty)
    }

    @MainActor @Test func theMenuSwitchForThePictureTakesEffectAndIsKept() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyPictureSetting()
        rig.displays.settle()

        controller.setEnlargesPicture(false)
        rig.displays.settle()
        #expect(!rig.settings.enlargesPicture)
        #expect(!controller.enlargesPicture)
        #expect(controller.pictureState == .off)
        #expect(!rig.displays.isDisplayThere)

        controller.setEnlargesPicture(true)
        rig.displays.settle()
        #expect(rig.settings.enlargesPicture)
        #expect(controller.pictureState == .on)
    }

    @MainActor @Test func whereMacOSCannotEnlargeThePictureTheControllerSaysSo() {
        let rig = Rig()
        let controller = rig.controller()
        #expect(controller.canEnlargePicture)
        rig.displays.isAvailable = false
        #expect(!controller.canEnlargePicture)
    }

    // MARK: A closed lid

    /// With nothing stored the strip is not the display of a closed MacBook.
    @MainActor @Test func withNothingStoredAClosedLidPutsTheMacToSleep() {
        let rig = Rig()
        let controller = rig.controller()
        #expect(!controller.usesStripWithLidClosed)
        #expect(controller.hasLid)

        controller.applyLidSetting()
        rig.mac.rest()
        #expect(rig.mac.sleeps == 0)
        rig.mac.closeTheLid()
        rig.mac.settle()
        #expect(rig.mac.sleeps == 1)
    }

    @MainActor @Test func theStoredChoiceToUseTheStripReachesTheLidAtLaunch() {
        let rig = Rig()
        rig.settings.usesStripWithLidClosed = true
        let controller = rig.controller()
        #expect(controller.usesStripWithLidClosed)

        controller.applyLidSetting()
        rig.mac.rest()
        rig.mac.closeTheLid()
        rig.mac.run(for: 60)
        #expect(rig.mac.sleeps == 0)
    }

    @MainActor @Test func theMenuSwitchForTheLidTakesEffectAndIsKept() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyLidSetting()
        rig.mac.rest()

        controller.setUsesStripWithLidClosed(true)
        #expect(rig.settings.usesStripWithLidClosed)
        #expect(controller.usesStripWithLidClosed)
        rig.mac.closeTheLid()
        rig.mac.run(for: 60)
        #expect(rig.mac.sleeps == 0)

        controller.setUsesStripWithLidClosed(false)
        #expect(!rig.settings.usesStripWithLidClosed)
        rig.mac.settle()
        #expect(rig.mac.sleeps == 1)
    }

    @MainActor @Test func aMacWithoutALidHasNoSuchChoice() {
        let rig = Rig()
        rig.mac.lid = .none
        #expect(!rig.controller().hasLid)
    }

    /// Nothing follows the lid until the app is launched, which no test does.
    @MainActor @Test func aControllerThatIsNotLaunchedLeavesTheLidAlone() {
        let rig = Rig()
        let controller = rig.controller()
        rig.mac.closeTheLid()
        controller.setUsesStripWithLidClosed(true)
        controller.setUsesStripWithLidClosed(false)
        rig.mac.run(for: 60)
        #expect(!rig.mac.isWatched)
        #expect(rig.mac.sleeps == 0)
    }

    /// A key wakes a closed MacBook, which tells the app either that the Mac woke up or that its
    /// displays did.
    @MainActor @Test func aMacWokenWithTheLidClosedGoesBackToSleep() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyLidSetting()
        rig.mac.rest()
        rig.mac.closeTheLid()
        rig.mac.settle()
        #expect(rig.mac.sleeps == 1)

        rig.mac.isAsleep = false
        controller.systemDidWake()
        rig.mac.rest()
        #expect(rig.mac.sleeps == 2)

        rig.mac.isAsleep = false
        controller.screensDidWake()
        rig.mac.rest()
        #expect(rig.mac.sleeps == 3)
    }

    /// A display unplugged from a closed MacBook at a desk comes with no other sign.
    @MainActor @Test func aChangeOfTheDisplaysReachesTheLid() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyLidSetting()
        rig.mac.connectAnotherDisplay()
        rig.mac.rest()
        rig.mac.closeTheLid()
        rig.mac.run(for: 60)
        #expect(rig.mac.sleeps == 0)

        rig.mac.disconnectAnotherDisplay()
        rig.mac.run(for: 60)
        #expect(rig.mac.sleeps == 0)
        controller.displaysDidChange()
        rig.mac.rest()
        #expect(rig.mac.sleeps == 1)
    }

    /// The look that waits has a clock that stands still while the Mac sleeps.
    @MainActor @Test func aMacThatGoesToSleepTakesNoLookThatWaited() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyLidSetting()
        rig.mac.rest()
        rig.mac.closeTheLid()
        rig.mac.run(for: 0.5)
        controller.systemWillSleep()
        rig.mac.run(for: 60)
        #expect(rig.mac.sleeps == 0)
    }

    @MainActor @Test func whileAnotherUserIsAtTheConsoleAClosedLidIsLeftToThem() {
        let rig = Rig()
        // With touch switched off the controller is not taken when the session comes back.
        rig.settings.isEnabled = false
        let controller = rig.controller()
        controller.applyLidSetting()
        rig.mac.rest()

        controller.sessionDidResignActive()
        rig.mac.closeTheLid()
        rig.mac.run(for: 60)
        #expect(rig.mac.sleeps == 0)

        controller.sessionDidBecomeActive()
        rig.mac.settle()
        #expect(rig.mac.sleeps == 1)
    }

    @Test func theSessionIsAtTheConsoleUnlessMacOSSaysOtherwise() {
        let key = kCGSessionOnConsoleKey as String
        #expect(AppController.isAtConsole([key: true]))
        #expect(!AppController.isAtConsole([key: false]))
        #expect(AppController.isAtConsole([:]))
        #expect(AppController.isAtConsole(nil))
        #expect(AppController.isAtConsole([key: "yes"]))
    }

    /// `TouchStrip testscreen` with the picture enlarged, which is the default: a test screen
    /// opened at once would be closed a second later, when the desktop under it changes.
    @MainActor @Test func theTestScreenAskedForAtLaunchWaitsForThePicture() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyPictureSetting()
        controller.openTestScreenWhenSettled()
        #expect(controller.isTestScreenPending)
        rig.displays.settle()
        #expect(controller.pictureState == .on)
        #expect(!controller.isTestScreenPending)
    }

    @MainActor @Test func withNothingToWaitForTheTestScreenOpensAtOnce() {
        let rig = Rig()
        rig.settings.enlargesPicture = false
        let controller = rig.controller()
        controller.applyPictureSetting()
        controller.openTestScreenWhenSettled()
        #expect(!controller.isTestScreenPending)
    }

    /// Before the icon leaves the menu bar, not a moment later when macOS notices.
    @MainActor @Test func quittingGivesTheStripItsOwnDesktopBack() {
        let rig = Rig()
        let controller = rig.controller()
        controller.applyPictureSetting()
        rig.displays.settle()
        controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(!rig.displays.isDisplayThere)
        #expect(rig.displays.isStripAsItWas)
    }
}
