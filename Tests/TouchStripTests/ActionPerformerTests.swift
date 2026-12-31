import CoreGraphics
import Foundation
import Testing
@testable import TouchStrip

// The main run loop does not run in these tests, so momentum advances only through
// `stepMomentum()` and the cursor watch through `checkCursor()`. The one exception runs it itself.
@MainActor
@Suite struct ActionPerformerTests {
    private let injector = RecordingInjector()

    /// A performer that is coasting after a flick and has sent its first momentum event.
    private func coasting() -> ActionPerformer {
        let performer = ActionPerformer(injector: injector)
        performer.perform([.scrollBegan(at: .zero), .scrollChanged(delta: CGVector(dx: 0, dy: 20))])
        performer.perform([.scrollEnded(velocity: CGVector(dx: 0, dy: 1000))])
        performer.stepMomentum()
        #expect(injector.calls.last == "momentum began")
        injector.records = []
        return performer
    }

    @Test func aReportWithoutActionsLeavesMomentumRunning() {
        let performer = coasting()
        performer.perform([])
        performer.stepMomentum()
        #expect(injector.calls == ["momentum changed"])
    }

    @Test func anInterruptionWithoutActionsStopsMomentum() {
        let performer = coasting()
        performer.interrupt([])
        performer.stepMomentum()
        #expect(injector.calls == ["momentum ended"])
    }

    @Test func anInterruptionPerformsTheReleaseOfADrag() {
        let performer = ActionPerformer(injector: injector)
        performer.interrupt([.dragEnded(at: .zero)])
        #expect(injector.calls == ["dragEnded"])
    }

    @Test func momentumStopsOnceTheUserMovesTheMouse() {
        let performer = coasting()
        injector.isPointerUntouched = false
        performer.stepMomentum()
        performer.stepMomentum()
        #expect(injector.calls == ["momentum ended"])
    }

    @Test func aNewTouchStopsMomentumAndStartsAGesture() {
        let performer = coasting()
        #expect(performer.touchBegan())
        #expect(injector.calls == ["momentum ended", "beginGesture"])
    }

    @Test func onlyATouchThatStopsMomentumIsReportedAsACatch() {
        let performer = coasting()
        #expect(performer.touchBegan())
        #expect(!performer.touchBegan())
        #expect(!ActionPerformer(injector: injector).touchBegan())
    }

    @Test func aMomentumThatHasSentNothingYetCanBeCaught() {
        let performer = ActionPerformer(injector: injector)
        performer.perform([.scrollEnded(velocity: CGVector(dx: 0, dy: 1000))])
        #expect(performer.touchBegan())
    }

    @Test func scrollKeepsTheSignsOfTheFingerAndAppliesTheMultiplier() {
        let performer = ActionPerformer(injector: injector, scrollMultiplier: 2)
        performer.perform([.scrollBegan(at: CGPoint(x: -100, y: 300)),
                           .scrollChanged(delta: CGVector(dx: 3, dy: -5))])
        #expect(injector.records == [.scrollBegan(CGPoint(x: -100, y: 300)),
                                     .scroll(deltaX: 6, deltaY: -10, .began)])
    }

    @Test func aScrollGoesThroughBeganChangedAndEndedEveryTime() {
        let performer = ActionPerformer(injector: injector)
        for _ in 0..<2 {
            injector.records = []
            performer.perform([.scrollBegan(at: .zero), .scrollChanged(delta: CGVector(dx: 1, dy: 2))])
            performer.perform([.scrollChanged(delta: CGVector(dx: -3, dy: 4))])
            performer.perform([.scrollEnded(velocity: .zero)])
            #expect(injector.records == [.scrollBegan(.zero),
                                         .scroll(deltaX: 1, deltaY: 2, .began),
                                         .scroll(deltaX: -3, deltaY: 4, .changed),
                                         .scroll(deltaX: 0, deltaY: 0, .ended)])
        }
    }

    @Test(arguments: [(CGVector(dx: 0, dy: 250), true), (CGVector(dx: -150, dy: -200), true),
                      (CGVector(dx: 0, dy: 249), false), (CGVector(dx: 176, dy: 176), false)])
    func momentumStartsAtTheThresholdSpeed(velocity: CGVector, coasts: Bool) {
        let performer = ActionPerformer(injector: injector)
        performer.perform([.scrollEnded(velocity: velocity)])
        performer.stepMomentum()
        #expect(injector.calls.contains("momentum began") == coasts)
    }

    @Test func momentumKeepsTheSignsOfTheFlickAndAppliesTheMultiplier() {
        let performer = ActionPerformer(injector: injector, scrollMultiplier: 10)
        performer.perform([.scrollEnded(velocity: CGVector(dx: -1000, dy: 500))])
        // Long enough that the multiplied distance exceeds all an unmultiplied momentum could travel.
        Thread.sleep(forTimeInterval: 0.1)
        performer.stepMomentum()
        guard case let .momentum(deltaX, deltaY, .began)? = injector.records.last else {
            Issue.record("no momentum event: \(injector.records)")
            return
        }
        #expect(deltaX < -250)
        #expect(abs(deltaY + deltaX / 2) < 1e-9)
    }

    /// The run loop does not run here, so the watch advances only through `checkCursor()`.
    @Test func aHiddenCursorIsWatchedUntilTheUserMovesTheMouse() {
        let performer = ActionPerformer(injector: injector)
        // As the first event of a gesture leaves it.
        injector.isCursorHidden = true
        performer.perform([.click(at: .zero, count: 1)])
        #expect(performer.isWatchingCursor)

        performer.checkCursor()
        #expect(performer.isWatchingCursor)

        injector.findsCursorMoved = true
        performer.checkCursor()
        #expect(!performer.isWatchingCursor)
        #expect(injector.calls.filter { $0 == "revealIfMoved" }.count == 2)
    }

    /// The watch is a timer: with the run loop running it looks by itself, again and again, and
    /// ends once the cursor is back.
    @Test func theWatchLooksAtTheCursorByItself() {
        let injector = RecordingInjector()
        let performer = ActionPerformer(injector: injector)
        injector.isCursorHidden = true
        performer.perform([.dragBegan(at: .zero)])

        func runLoop(until isDone: () -> Bool) {
            let deadline = Date(timeIntervalSinceNow: 2)
            while !isDone(), Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            }
        }
        // More than one look, so the timer repeats, and soon, so it is not a slow one.
        runLoop { injector.calls.filter { $0 == "revealIfMoved" }.count >= 2 }
        #expect(injector.calls.filter { $0 == "revealIfMoved" }.count >= 2)
        #expect(performer.isWatchingCursor)

        injector.findsCursorMoved = true
        runLoop { !performer.isWatchingCursor }
        #expect(!performer.isWatchingCursor)
        #expect(!injector.isCursorHidden)
    }

    @Test func aCursorInSightIsNotWatched() {
        let performer = ActionPerformer(injector: injector)
        performer.perform([.click(at: .zero, count: 1)])
        #expect(!performer.isWatchingCursor)
        performer.finishNow()
        #expect(!performer.isWatchingCursor)
    }

    /// Left hidden under the finger, the cursor is still watched after the interaction has ended.
    @Test func theWatchOutlivesTheInteraction() {
        let performer = ActionPerformer(injector: injector)
        injector.isCursorHidden = true
        performer.perform([.click(at: .zero, count: 1)])
        performer.finishNow()
        #expect(performer.isWatchingCursor)
        performer.revealCursor()
        #expect(!performer.isWatchingCursor)
        #expect(injector.calls.last == "reveal")
    }

    @Test func theOptionReachesTheInjector() {
        let performer = ActionPerformer(injector: injector)
        #expect(performer.hidesCursor)
        performer.hidesCursor = false
        #expect(!injector.hidesCursor)
    }

    @Test func clicksAndDragsPassTheirPointsThroughUnchanged() {
        let performer = ActionPerformer(injector: injector, scrollMultiplier: 3)
        let a = CGPoint(x: -2293.25, y: 876.5), b = CGPoint(x: -261, y: 873), c = CGPoint(x: -271.75, y: 663)
        performer.perform([.click(at: a, count: 2), .rightClick(at: b)])
        performer.perform([.dragBegan(at: a), .dragMoved(to: b), .dragEnded(at: c)])
        #expect(injector.records == [.click(a, count: 2), .rightClick(b),
                                     .dragBegan(a), .dragMoved(b), .dragEnded(c)])
    }
}
