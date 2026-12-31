import CoreGraphics
import Testing
@testable import TouchStripKit

@Suite struct CursorCloakTests {
    private let finger = CGPoint(x: -1200, y: 400)
    private let elsewhere = CGPoint(x: 300, y: 500)

    /// A cloak that has hidden the cursor under the finger with its first event, at time 0.
    private func hidden() -> CursorCloak {
        var cloak = CursorCloak()
        cloak.gestureBegan()
        #expect(cloak.willPost(placingAt: finger, isEnabled: true, time: 0) == .hide)
        return cloak
    }

    @Test func theFirstEventOfAGestureHidesTheCursorAndTheNextOnesDoNot() {
        var cloak = hidden()
        #expect(cloak.isHidden)
        #expect(cloak.willPost(placingAt: finger, isEnabled: true, time: 0.01) == nil)
        #expect(cloak.willPost(placingAt: nil, isEnabled: true, time: 0.02) == nil)
        #expect(cloak.isHidden)
    }

    @Test func nothingIsHiddenWhileTheOptionIsOff() {
        var cloak = CursorCloak()
        cloak.gestureBegan()
        #expect(cloak.willPost(placingAt: finger, isEnabled: false, time: 0) == nil)
        #expect(!cloak.isHidden)
        #expect(cloak.interactionEnded(wasRestored: true, wasMovedByUser: false) == nil)
    }

    @Test func aCursorPutBackIsShown() {
        var cloak = hidden()
        #expect(cloak.interactionEnded(wasRestored: true, wasMovedByUser: false) == .show)
        #expect(!cloak.isHidden)
    }

    @Test func aCursorTheUserTookElsewhereIsShownWhenTheInteractionEnds() {
        var cloak = hidden()
        #expect(cloak.interactionEnded(wasRestored: false, wasMovedByUser: true) == .show)
        #expect(!cloak.isHidden)
    }

    /// Without Restore Cursor the cursor stays where the finger was, out of sight, until the
    /// mouse moves it: as on a tablet with a mouse attached.
    @Test func aCursorLeftUnderTheFingerStaysHiddenUntilTheMouseMoves() {
        var cloak = hidden()
        #expect(cloak.interactionEnded(wasRestored: false, wasMovedByUser: false) == nil)
        #expect(cloak.isHidden)
        #expect(cloak.check(current: finger, time: 5) == nil)
        #expect(cloak.check(current: elsewhere, time: 60) == .show)
        #expect(!cloak.isHidden)
        #expect(cloak.check(current: elsewhere, time: 61) == nil)
    }

    @Test func theMouseBringsTheCursorBackForTheRestOfTheGesture() {
        var cloak = hidden()
        #expect(cloak.check(current: elsewhere, time: 1) == .show)
        // The finger is still down and goes on posting: the cursor stays in sight.
        #expect(cloak.willPost(placingAt: finger, isEnabled: true, time: 1.1) == nil)
        #expect(!cloak.isHidden)
        // The next touch hides it again.
        cloak.gestureBegan()
        #expect(cloak.willPost(placingAt: finger, isEnabled: true, time: 2) == .hide)
    }

    /// Posting is asynchronous: right after an event the cursor is not yet where the event puts it.
    @Test func aCursorStillOnItsWayIsNotTakenForMovedByTheUser() {
        var cloak = hidden()
        #expect(cloak.willPost(placingAt: CGPoint(x: -1100, y: 400), isEnabled: true, time: 10) == nil)
        #expect(cloak.check(current: finger, time: 10.01) == nil)
        #expect(cloak.check(current: finger, time: 10 + CursorCloak.settleTime - 0.001) == nil)
        #expect(cloak.isHidden)
        #expect(cloak.check(current: finger, time: 10 + CursorCloak.settleTime) == .show)
    }

    /// A scroll event leaves the cursor where it is: there is nothing for it to wait for. A
    /// finger that goes on scrolling at the rate of the controller, 125 reports a second, must
    /// not hold back the hand on the mouse.
    @Test func aStreamOfScrollEventsDoesNotHoldBackTheMouse() {
        var cloak = hidden()
        for report in 1...100 {
            #expect(cloak.willPost(placingAt: nil, isEnabled: true, time: Double(report) * 0.008) == nil)
        }
        #expect(cloak.check(current: finger, time: 0.801) == nil)
        #expect(cloak.check(current: elsewhere, time: 0.801) == .show)
    }

    /// Nor does it forget where the cursor was put.
    @Test func anEventThatLeavesTheCursorAloneKeepsWhereItWasPut() {
        var cloak = hidden()
        #expect(cloak.willPost(placingAt: nil, isEnabled: true, time: 1) == nil)
        #expect(cloak.check(current: finger, time: 2) == nil)
        #expect(cloak.check(current: elsewhere, time: 2) == .show)
    }

    @Test func aRestingHandDoesNotCountAsMoving() {
        var cloak = hidden()
        #expect(cloak.check(current: CGPoint(x: finger.x + 1, y: finger.y - 1), time: 1) == nil)
        #expect(cloak.check(current: CGPoint(x: finger.x + 3, y: finger.y), time: 1) == .show)
    }

    @Test func withoutAPositionNothingIsConcluded() {
        var cloak = hidden()
        #expect(cloak.check(current: nil, time: 1) == nil)
        #expect(cloak.isHidden)
    }

    @Test func revealShowsOnlyAHiddenCursor() {
        var cloak = hidden()
        #expect(cloak.reveal() == .show)
        #expect(cloak.reveal() == nil)
        var untouched = CursorCloak()
        #expect(untouched.reveal() == nil)
    }

    /// The window server counts hides and shows. Whatever happens, the two must pair up, or the
    /// cursor would stay hidden for good or show while it should not.
    @Test func everyHideIsFollowedByExactlyOneShow() {
        var cloak = CursorCloak()
        var balance = 0
        func note(_ change: CursorCloak.Change?) {
            switch change {
            case .hide: balance += 1
            case .show: balance -= 1
            case nil: break
            }
        }
        var time = 0.0
        // Every step in every order that fits in six: 5 to the power of 6 sequences.
        for sequence in 0..<15_625 {
            cloak = CursorCloak()
            balance = 0
            var code = sequence
            for _ in 0..<6 {
                time += 0.1
                switch code % 5 {
                case 0: cloak.gestureBegan()
                case 1: note(cloak.willPost(placingAt: finger, isEnabled: true, time: time))
                case 2: note(cloak.interactionEnded(wasRestored: code % 2 == 0, wasMovedByUser: code % 3 == 0))
                case 3: note(cloak.check(current: code % 2 == 0 ? elsewhere : finger, time: time))
                default: note(cloak.reveal())
                }
                code /= 5
                #expect(balance == (cloak.isHidden ? 1 : 0), "sequence \(sequence)")
            }
            note(cloak.reveal())
            #expect(balance == 0, "sequence \(sequence)")
        }
    }
}
