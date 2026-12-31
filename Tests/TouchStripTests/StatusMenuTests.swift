import IOKit
import Testing
import TouchStripKit
@testable import TouchStrip

@Suite struct StatusMenuTests {
    private func status(_ device: TouchDeviceState, isEnabled: Bool = true,
                        accessibility: PermissionStatus = .granted,
                        inputMonitoring: PermissionStatus = .granted) -> ControllerStatus {
        StatusMenu.controllerStatus(isEnabled: isEnabled, accessibility: accessibility,
                                    inputMonitoring: inputMonitoring, device: device)
    }

    @Test func namesTheMissingPermissionInsteadOfItsErrorCode() {
        #expect(status(.failed(kIOReturnNotPermitted)) == .needsInputMonitoring)
        #expect(status(.failed(kIOReturnExclusiveAccess)) == .cannotOpen(code: 0xE000_02C5))
    }

    /// Seen on the panel: without the permission macOS does not show the pointer interface at all,
    /// so a connected controller looks like a missing one.
    @Test func doesNotCallAControllerMissingWhileItCannotBeSeen() {
        #expect(status(.disconnected, inputMonitoring: .denied) == .needsInputMonitoring)
        #expect(status(.disconnected, inputMonitoring: .unknown) == .needsInputMonitoring)
        #expect(status(.disconnected, inputMonitoring: .granted) == .notFound)
    }

    @Test func describesEveryOtherState() {
        #expect(status(.seized) == .connected)
        #expect(status(.disconnected) == .notFound)
        #expect(status(.seized, isEnabled: false) == .disabled)
        #expect(status(.disconnected, accessibility: .denied) == .needsAccessibility)
    }

    @Test func wordsEveryStateInEnglishWithoutTheBundle() {
        #expect(ControllerStatus.connected.text == "connected")
        #expect(ControllerStatus.notFound.text == "not found")
        #expect(ControllerStatus.disabled.text == "released (disabled)")
        #expect(ControllerStatus.needsAccessibility.text == "released (needs Accessibility)")
        #expect(ControllerStatus.needsInputMonitoring.text == "needs Input Monitoring")
        #expect(ControllerStatus.cannotOpen(code: 0xE000_02C5).text == "cannot open (0xE00002C5)")
    }

    // MARK: What the main menu puts on top

    private func attention(_ controller: ControllerStatus = .connected, hasDisplay: Bool = true,
                           accessibility: PermissionStatus = .granted,
                           inputMonitoring: PermissionStatus = .granted) -> [StatusMenu.Attention] {
        StatusMenu.attention(controller: controller, hasDisplay: hasDisplay,
                             accessibility: accessibility, inputMonitoring: inputMonitoring)
    }

    /// With everything in order the state is out of the way, under Diagnostics.
    @Test func showsNothingOnTopWhenAllIsWell() {
        #expect(attention() == [])
    }

    /// Switching touch off is a choice, and the Enabled item already shows it.
    @Test func doesNotCallSwitchingItOffAProblem() {
        #expect(attention(.disabled) == [])
    }

    @Test func asksForAMissingPermissionWhereItCannotBeOverlooked() {
        #expect(attention(.needsAccessibility, accessibility: .denied) == [.accessibility])
        #expect(attention(.needsAccessibility, accessibility: .unknown) == [.accessibility])
        // Granting Input Monitoring only takes effect in a new process, so the restart comes with it.
        #expect(attention(.needsInputMonitoring, inputMonitoring: .denied) == [.inputMonitoring, .restart])
        #expect(attention(.needsAccessibility, accessibility: .denied, inputMonitoring: .denied)
            == [.accessibility, .inputMonitoring, .restart])
    }

    @Test func asksForPermissionsEvenWhileSwitchedOff() {
        #expect(attention(.disabled, accessibility: .denied) == [.accessibility])
    }

    @Test func saysWhenTheControllerOrTheDisplayIsMissing() {
        #expect(attention(.notFound) == [.controller(.notFound)])
        #expect(attention(.cannotOpen(code: 5)) == [.controller(.cannotOpen(code: 5))])
        #expect(attention(hasDisplay: false) == [.display])
        #expect(attention(.notFound, hasDisplay: false) == [.controller(.notFound), .display])
    }

    /// The permission line already says what is wrong with the controller.
    @Test func doesNotRepeatAPermissionAsAControllerProblem() {
        #expect(attention(.needsInputMonitoring, inputMonitoring: .denied) == [.inputMonitoring, .restart])
    }

    /// macOS can refuse the controller for lack of Input Monitoring while it still tells the
    /// running app that the permission is granted. Touch is dead then, so the menu must say so.
    @Test func asksForInputMonitoringWhenTheControllerIsRefusedForItWhateverTheAnswerSays() {
        // And Diagnostics, which reads the same value, does not call it granted on the same menu.
        #expect(StatusMenu.inputMonitoring(asAnswered: .granted, controller: .needsInputMonitoring) == .denied)
        #expect(StatusMenu.inputMonitoring(asAnswered: .granted, controller: .connected) == .granted)
        #expect(StatusMenu.inputMonitoring(asAnswered: .unknown, controller: .notFound) == .unknown)
        #expect(attention(.needsInputMonitoring, inputMonitoring: .granted) == [.inputMonitoring, .restart])
        #expect(attention(.needsInputMonitoring, accessibility: .denied, inputMonitoring: .granted)
            == [.accessibility, .inputMonitoring, .restart])
    }

    /// Ticked while it is wanted, also on the way there and while no strip is connected. A dash
    /// where it is wanted and not there, because it failed or the strip is one that is left as
    /// it is: the tick must not claim a picture that is not enlarged.
    @Test func marksTheEnlargedPictureAsWantedAndSaysWhenItIsNotThere() {
        #expect(StatusMenu.enlargeMark(isWanted: true, state: .on) == .on)
        #expect(StatusMenu.enlargeMark(isWanted: true, state: .changing) == .on)
        #expect(StatusMenu.enlargeMark(isWanted: true, state: .off) == .on)
        #expect(StatusMenu.enlargeMark(isWanted: true, state: .failed) == .mixed)
        #expect(StatusMenu.enlargeMark(isWanted: true, state: .leftAlone) == .mixed)
        #expect(StatusMenu.enlargeMark(isWanted: false, state: .leftAlone) == .off)
        #expect(StatusMenu.enlargeMark(isWanted: false, state: .off) == .off)
        #expect(StatusMenu.enlargeMark(isWanted: false, state: .changing) == .off)
        #expect(StatusMenu.enlargeMark(isWanted: false, state: .failed) == .off)
    }

    /// Diagnostics names the panel. Under the enlarged desktop its bounds are those of that
    /// desktop, and the size of the panel is the one of its mode.
    @Test func givesTheSizeOfThePanelAlsoWhileItShowsAnotherDesktop() {
        let alone = DisplayInfo(id: 5, bounds: CGRect(x: -2560, y: 262, width: 2560, height: 720),
                                rotationDegrees: 0, pixelSize: CGSize(width: 2560, height: 720))
        #expect(StatusMenu.displaySize(of: alone) == CGSize(width: 2560, height: 720))

        let enlarged = DisplayInfo(id: 5, desktopID: 21, bounds: CGRect(x: -1920, y: 442, width: 1920, height: 540),
                                   rotationDegrees: 0, pixelSize: CGSize(width: 2560, height: 720))
        #expect(StatusMenu.displaySize(of: enlarged) == CGSize(width: 2560, height: 720))

        // A strip on its side has the bounds of its desktop, which is what the line always gave.
        let upright = DisplayInfo(id: 5, bounds: CGRect(x: 0, y: 0, width: 720, height: 2560),
                                  rotationDegrees: 90, pixelSize: CGSize(width: 2560, height: 720))
        #expect(StatusMenu.displaySize(of: upright) == CGSize(width: 720, height: 2560))
    }
}
