import CoreGraphics
import Foundation
import Testing
@testable import TouchStripKit

/// The injector on a stand-in for macOS: nothing is posted, and the cursor is wherever the last
/// event or warp put it, at once.
@Suite struct EventInjectorTests {
    /// What the stand-in was asked to do, in order.
    private final class World {
        var cursor = CGPoint(x: 700, y: 500)
        var time: TimeInterval = 100
        var canHideCursor = true
        var cursorChanges: [CursorCloak.Change] = []
        var posted: [CGEventType] = []
        var warps: [CGPoint] = []

        var system: EventInjector.System {
            EventInjector.System(
                cursorPosition: { self.cursor },
                post: { event in
                    self.posted.append(event.type)
                    // A scroll event leaves the cursor where it is.
                    if event.type != .scrollWheel { self.cursor = event.location }
                },
                warp: { point in
                    self.warps.append(point)
                    self.cursor = point
                },
                setCursor: { self.cursorChanges.append($0) },
                canHideCursor: { self.canHideCursor },
                now: { self.time })
        }
    }

    private let start = CGPoint(x: 700, y: 500)
    private let finger = CGPoint(x: -1200, y: 400)
    private let elsewhere = CGPoint(x: 300, y: 300)

    @Test func aTapHidesTheCursorAndPuttingItBackShowsIt() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.beginGesture()
        injector.click(at: finger, count: 1)
        #expect(world.posted == [.mouseMoved, .leftMouseDown, .leftMouseUp])
        #expect(world.cursorChanges == [.hide])
        #expect(injector.isCursorHidden)

        injector.finishInteraction()
        #expect(world.warps == [start])
        #expect(world.cursorChanges == [.hide, .show])
        #expect(!injector.isCursorHidden)
    }

    /// Without Restore Cursor the cursor stays under the finger, out of sight, until the mouse
    /// takes it away.
    @Test func aCursorLeftUnderTheFingerStaysHiddenUntilTheMouseMoves() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.restoresCursor = false
        injector.beginGesture()
        injector.click(at: finger, count: 1)
        injector.finishInteraction()
        #expect(world.warps == [])
        #expect(world.cursorChanges == [.hide])
        #expect(injector.isCursorHidden)

        world.time += 1
        injector.revealCursorIfMoved()
        #expect(world.cursorChanges == [.hide])

        world.cursor = elsewhere
        injector.revealCursorIfMoved()
        #expect(world.cursorChanges == [.hide, .show])
    }

    @Test func nothingIsHiddenWhileTheOptionIsOff() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.hidesCursor = false
        injector.beginGesture()
        injector.click(at: finger, count: 1)
        injector.finishInteraction()
        #expect(world.cursorChanges == [])
        #expect(world.warps == [start])
    }

    @Test func nothingIsHiddenWhereMacOSOffersNoWayToDoIt() {
        let world = World()
        world.canHideCursor = false
        let injector = EventInjector(system: world.system)
        injector.beginGesture()
        injector.click(at: finger, count: 1)
        #expect(world.cursorChanges == [])
        #expect(!injector.isCursorHidden)
    }

    /// Switched off in the middle of a gesture, the option may not leave the cursor out of sight.
    @Test func switchingTheOptionOffShowsAHiddenCursorAtOnce() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.beginGesture()
        injector.dragBegan(at: finger)
        #expect(world.cursorChanges == [.hide])
        injector.hidesCursor = false
        #expect(world.cursorChanges == [.hide, .show])
        injector.dragMoved(to: CGPoint(x: finger.x + 40, y: finger.y))
        #expect(world.cursorChanges == [.hide, .show])
    }

    /// The mouse takes the cursor for the rest of one gesture only: the next touch hides it again.
    @Test func afterTheMouseTookTheCursorTheNextTouchHidesItAgain() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.beginGesture()
        injector.dragBegan(at: finger)
        world.time += 1
        world.cursor = elsewhere
        injector.revealCursorIfMoved()
        #expect(world.cursorChanges == [.hide, .show])

        // The finger is still down and goes on dragging: the cursor stays in sight.
        injector.dragMoved(to: finger)
        #expect(world.cursorChanges == [.hide, .show])
        injector.dragEnded(at: finger)
        injector.finishInteraction()

        world.time += 1
        injector.beginGesture()
        injector.click(at: finger, count: 1)
        #expect(world.cursorChanges == [.hide, .show, .hide])
    }

    /// A finger that goes on scrolling does not hold back the hand on the mouse: scroll events
    /// leave the cursor where it is, so there is nothing to wait for.
    @Test func theMouseBringsTheCursorBackWhileAFingerScrolls() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.beginGesture()
        injector.scrollBegan(at: finger)
        #expect(world.cursorChanges == [.hide])
        injector.scroll(deltaX: 0, deltaY: 4, phase: .began)

        world.cursor = elsewhere
        for _ in 0..<20 {
            world.time += 0.008
            injector.scroll(deltaX: 0, deltaY: 4, phase: .changed)
            injector.revealCursorIfMoved()
        }
        #expect(world.cursorChanges == [.hide, .show])
        #expect(world.posted.filter { $0 == .scrollWheel }.count == 21)
    }

    /// The user's own position is the one to return to, also when it changed between two
    /// gestures of one interaction.
    @Test func theCursorTheUserMovedIsLeftWhereItIs() {
        let world = World()
        let injector = EventInjector(system: world.system)
        injector.beginGesture()
        injector.click(at: finger, count: 1)
        world.cursor = elsewhere
        injector.finishInteraction()
        #expect(world.warps == [])
        #expect(world.cursorChanges == [.hide, .show])
        #expect(world.cursor == elsewhere)
    }

    @Test func everyPostedEventCarriesTheMarkOfTheApp() {
        var marks: [Int64] = []
        var system = World().system
        system.post = { marks.append($0.getIntegerValueField(.eventSourceUserData)) }
        let injector = EventInjector(system: system)
        injector.beginGesture()
        injector.click(at: finger, count: 2)
        injector.scroll(deltaX: 0, deltaY: 3, phase: .began)
        #expect(marks == Array(repeating: EventInjector.eventMarker, count: 4))
    }
}
