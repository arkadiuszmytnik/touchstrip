import CoreGraphics
import Foundation
import Testing
import TouchStripCore

/// Drives a recognizer with synthetic samples at the controller's 8 ms spacing.
private struct Finger {
    static let spacing = 0.008

    var recognizer = GestureRecognizer()
    var time: TimeInterval = 10

    /// One finger-down sample, `dt` after the previous sample.
    mutating func down(_ x: Double, _ y: Double, after dt: TimeInterval = spacing) -> [GestureAction] {
        time += dt
        return recognizer.process(isDown: true, point: CGPoint(x: x, y: y), time: time)
    }

    mutating func up(_ x: Double = 0, _ y: Double = 0) -> [GestureAction] {
        time += Self.spacing
        return recognizer.process(isDown: false, point: CGPoint(x: x, y: y), time: time)
    }

    /// Stationary finger for `duration`, sampled like the real controller.
    mutating func hold(_ x: Double, _ y: Double, for duration: TimeInterval) -> [GestureAction] {
        var actions: [GestureAction] = []
        for _ in 0..<Int((duration / Self.spacing).rounded(.up)) {
            actions += down(x, y)
        }
        return actions
    }

    /// A short tap whose first sample comes `pause` after the previous sample.
    mutating func tap(_ x: Double, _ y: Double, after pause: TimeInterval = spacing) -> [GestureAction] {
        var actions = down(x, y, after: pause)
        for _ in 0..<4 { actions += down(x, y) }
        return actions + up(x, y)
    }
}

private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
private func v(_ dx: Double, _ dy: Double) -> CGVector { CGVector(dx: dx, dy: dy) }

private func endVelocity(_ actions: [GestureAction]) -> CGVector? {
    guard actions.count == 1, case let .scrollEnded(velocity) = actions[0] else { return nil }
    return velocity
}

@Suite struct GestureRecognizerTests {
    // 1
    @Test func tapClicksOnceAtThePoint() {
        var finger = Finger()
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
        #expect(finger.recognizer.isIdle)
    }

    @Test func theShippedThresholds() {
        let config = GestureConfig()
        #expect(config.moveThreshold == 14)
        #expect(config.holdSlop == 7)
        #expect(config.longPressDuration == 0.45)
        #expect(config.autoRightClickDuration == 1.5)
        #expect(config.doubleTapInterval == 0.35)
        #expect(config.doubleTapDistance == 40)
        #expect(config.staleTouchGap == 0.25)
        #expect(config.velocityWindow == 0.10)
    }

    // 2
    @Test func quickTapsCountUp() {
        var finger = Finger()
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
        #expect(finger.tap(100, 100, after: 0.150) == [.click(at: p(100, 100), count: 2)])
        #expect(finger.tap(100, 100, after: 0.150) == [.click(at: p(100, 100), count: 3)])
        #expect(finger.tap(100, 100, after: 0.150) == [.click(at: p(100, 100), count: 4)])
    }

    // 3
    @Test func aLateOrDistantSecondTapStartsOver() {
        var late = Finger()
        _ = late.tap(100, 100)
        #expect(late.tap(100, 100, after: 0.400) == [.click(at: p(100, 100), count: 1)])

        var far = Finger()
        _ = far.tap(100, 100)
        #expect(far.tap(160, 100, after: 0.150) == [.click(at: p(160, 100), count: 1)])
    }

    // 4
    @Test func longPressWithoutMovementRightClicks() {
        var finger = Finger()
        #expect(finger.hold(100, 100, for: 0.600) == [])
        #expect(finger.up() == [.rightClick(at: p(100, 100))])
    }

    // 5
    @Test func jitterIsStillAClickAtTheLastDownPoint() {
        var finger = Finger()
        var actions = finger.down(100, 100)
        for offset in [3.0, 6, 8, 10, 9, 8, 10] {
            actions += finger.down(100 + offset, 100)
        }
        actions += finger.up(500, 500)
        #expect(actions == [.click(at: p(110, 100), count: 1)])
    }

    // 6
    @Test func movingSoonScrolls() {
        var finger = Finger()
        #expect(finger.hold(100, 100, for: 0.040) == [])
        #expect(finger.down(100, 130) == [.scrollBegan(at: p(100, 100)), .scrollChanged(delta: v(0, 30))])
        #expect(finger.down(100, 140) == [.scrollChanged(delta: v(0, 10))])
        #expect(finger.down(100, 140) == [])
        #expect(finger.down(95, 150) == [.scrollChanged(delta: v(-5, 10))])
    }

    private func constantScroll(_ finger: inout Finger) {
        // 500 points per second is 4 points per 8 ms sample.
        for step in 0..<40 {
            _ = finger.down(100 + 4 * Double(step), 100)
        }
    }

    // 7
    @Test func liftOffReportsTheVelocity() throws {
        var finger = Finger()
        constantScroll(&finger)
        let velocity = try #require(endVelocity(finger.up()))
        #expect(abs(velocity.dx - 500) <= 25)
        #expect(velocity.dy == 0)
    }

    // 7
    @Test func aPauseBeforeLiftingMeansNoVelocity() {
        var finger = Finger()
        constantScroll(&finger)
        #expect(finger.hold(256, 100, for: 0.150) == [])
        #expect(finger.up() == [.scrollEnded(velocity: .zero)])
    }

    @Test func aScrollTooShortToMeasureHasNoVelocity() {
        var finger = Finger()
        _ = finger.down(100, 100)
        _ = finger.down(130, 100)
        #expect(finger.up() == [.scrollEnded(velocity: .zero)])
    }

    // 8
    @Test func movingAfterALongPressDrags() {
        var finger = Finger()
        #expect(finger.hold(100, 100, for: 0.500) == [])
        #expect(finger.down(120, 100) == [.dragBegan(at: p(100, 100)), .dragMoved(to: p(120, 100))])
        #expect(finger.down(130, 105) == [.dragMoved(to: p(130, 105))])
        #expect(finger.down(130, 105) == [])
        #expect(finger.down(140, 110) == [.dragMoved(to: p(140, 110))])
        #expect(finger.up() == [.dragEnded(at: p(140, 110))])
        #expect(finger.recognizer.isIdle)
    }

    // 9
    @Test func aScrollOrRightClickBreaksTheClickChain() {
        var scrolled = Finger()
        _ = scrolled.tap(100, 100)
        _ = scrolled.down(100, 100, after: 0.050)
        _ = scrolled.down(100, 130)
        _ = scrolled.up()
        #expect(scrolled.tap(100, 100, after: 0.050) == [.click(at: p(100, 100), count: 1)])

        var pressed = Finger()
        // A long interval, so only the right click itself can be what resets the count.
        pressed.recognizer.config.doubleTapInterval = 5
        _ = pressed.tap(100, 100)
        _ = pressed.hold(100, 100, for: 0.500)
        _ = pressed.up()
        #expect(pressed.tap(100, 100, after: 0.050) == [.click(at: p(100, 100), count: 1)])
    }

    @Test func aDragBreaksTheClickChain() {
        // A long interval, so only the drag itself can be what resets the count.
        var finger = Finger()
        finger.recognizer.config.doubleTapInterval = 5
        _ = finger.tap(100, 100)
        _ = finger.hold(100, 100, for: 0.500)
        _ = finger.down(130, 100)
        _ = finger.up()
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
    }

    // 10
    @Test func aLostReleaseIsCancelledByTheNextTouch() {
        var finger = Finger()
        _ = finger.down(100, 100)
        _ = finger.down(100, 130)
        #expect(finger.down(400, 400, after: 0.300) == [.scrollEnded(velocity: .zero)])
        #expect(!finger.recognizer.isIdle)
        #expect(finger.up() == [.click(at: p(400, 400), count: 1)])
    }

    @Test func aLostReleaseOfADragEndsTheDrag() {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.500)
        _ = finger.down(130, 100)
        #expect(finger.down(400, 400, after: 0.300) == [.dragEnded(at: p(130, 100))])
        #expect(finger.down(400, 440) == [.scrollBegan(at: p(400, 400)), .scrollChanged(delta: v(0, 40))])
    }

    @Test func aLostReleaseOfAStationaryTouchGivesNoClickForIt() {
        var finger = Finger()
        _ = finger.down(100, 100)
        #expect(finger.down(400, 400, after: 0.300) == [])
        #expect(finger.up() == [.click(at: p(400, 400), count: 1)])
    }

    // 11
    @Test func cancelInEveryState() {
        var idle = Finger()
        #expect(idle.recognizer.isIdle)
        #expect(idle.recognizer.cancel() == [])
        #expect(idle.recognizer.isIdle)

        var touching = Finger()
        _ = touching.down(100, 100)
        #expect(!touching.recognizer.isIdle)
        #expect(touching.recognizer.cancel() == [])
        #expect(touching.recognizer.isIdle)

        var scrolling = Finger()
        constantScroll(&scrolling)
        #expect(scrolling.recognizer.cancel() == [.scrollEnded(velocity: .zero)])
        #expect(scrolling.recognizer.isIdle)

        var dragging = Finger()
        _ = dragging.hold(100, 100, for: 0.500)
        _ = dragging.down(130, 100)
        #expect(dragging.recognizer.cancel() == [.dragEnded(at: p(130, 100))])
        #expect(dragging.recognizer.isIdle)
    }

    @Test func cancelBreaksTheClickChain() {
        var finger = Finger()
        _ = finger.tap(100, 100)
        _ = finger.recognizer.cancel()
        #expect(finger.tap(100, 100, after: 0.050) == [.click(at: p(100, 100), count: 1)])
    }

    // 12
    @Test func upWhileIdleDoesNothing() {
        var finger = Finger()
        #expect(finger.up(100, 100) == [])
        #expect(finger.recognizer.isIdle)
    }

    // 13
    @Test func aSlowStartStillScrolls() {
        var finger = Finger()
        #expect(finger.hold(100, 100, for: 0.250) == [])
        // 60 points per second: past the slop after 0.37 s, past the move threshold only after 0.48 s.
        var actions: [GestureAction] = []
        for step in 1...50 {
            actions += finger.down(100, 100 + 0.48 * Double(step))
        }
        #expect(actions.first == .scrollBegan(at: p(100, 100)))
        #expect(actions.dropFirst().allSatisfy { if case .scrollChanged = $0 { true } else { false } })
        actions = finger.up()
        #expect(endVelocity(actions) != nil)
    }

    // 13
    @Test func strayingEarlyCountsEvenIfTheFingerComesBack() {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.100)
        _ = finger.down(100, 110)
        _ = finger.hold(100, 100, for: 0.500)
        #expect(finger.down(100, 130) == [.scrollBegan(at: p(100, 100)), .scrollChanged(delta: v(0, 30))])
    }

    // 13
    @Test func strayingEarlyWithoutMovingOnIsStillARightClick() {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.100)
        _ = finger.hold(100, 110, for: 0.500)
        #expect(finger.up() == [.rightClick(at: p(100, 110))])
    }

    // 13
    @Test func strayingAfterTheHoldMaturedStillDrags() {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.500)
        _ = finger.hold(100, 110, for: 0.050)
        #expect(finger.down(100, 130) == [.dragBegan(at: p(100, 100)), .dragMoved(to: p(100, 130))])
    }

    // 14
    @Test(arguments: [0.040, 0.600])
    func liftingACatchDoesNothing(hold: TimeInterval) {
        var finger = Finger()
        _ = finger.down(100, 100)
        finger.recognizer.markTouchAsCatch()
        #expect(finger.hold(100, 105, for: hold) == [])
        #expect(finger.up() == [])
        #expect(finger.recognizer.isIdle)
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
    }

    // 14
    @Test func aCatchBreaksTheClickChain() {
        // A long interval, so only the catch itself can be what resets the count.
        var finger = Finger()
        finger.recognizer.config.doubleTapInterval = 5
        _ = finger.tap(100, 100)
        _ = finger.down(100, 100)
        finger.recognizer.markTouchAsCatch()
        _ = finger.up()
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
    }

    // 14
    @Test(arguments: [0.040, 0.600])
    func movingACatchAlwaysScrolls(hold: TimeInterval) {
        var finger = Finger()
        _ = finger.down(100, 100)
        finger.recognizer.markTouchAsCatch()
        _ = finger.hold(100, 100, for: hold)
        #expect(finger.down(100, 130) == [.scrollBegan(at: p(100, 100)), .scrollChanged(delta: v(0, 30))])
        #expect(finger.up() != [])
    }

    // 14
    @Test func markingOutsideAStationaryTouchHasNoEffect() {
        var idle = Finger()
        idle.recognizer.markTouchAsCatch()
        #expect(idle.recognizer.isIdle)
        #expect(idle.tap(100, 100) == [.click(at: p(100, 100), count: 1)])

        var dragging = Finger()
        _ = dragging.hold(100, 100, for: 0.500)
        _ = dragging.down(130, 100)
        dragging.recognizer.markTouchAsCatch()
        #expect(dragging.down(140, 100) == [.dragMoved(to: p(140, 100))])
        #expect(dragging.up() == [.dragEnded(at: p(140, 100))])
    }

    // 14
    @Test func theTouchAfterALostReleaseIsNoCatch() {
        var finger = Finger()
        _ = finger.down(100, 100)
        finger.recognizer.markTouchAsCatch()
        #expect(finger.down(400, 400, after: 0.300) == [])
        #expect(finger.up() == [.click(at: p(400, 400), count: 1)])
    }

    // 15
    @Test func theRestOfACancelledTouchIsIgnored() {
        var touching = Finger()
        _ = touching.down(100, 100)
        _ = touching.recognizer.cancel()
        // Longer than the stale gap in total: only the pause between two samples may count.
        #expect(touching.hold(100, 100, for: 0.600) == [])
        #expect(touching.down(100, 200) == [])
        #expect(touching.recognizer.isIdle)
        #expect(touching.up() == [])
        #expect(touching.recognizer.isIdle)
        #expect(touching.tap(100, 100) == [.click(at: p(100, 100), count: 1)])

        var scrolling = Finger()
        constantScroll(&scrolling)
        _ = scrolling.recognizer.cancel()
        #expect(scrolling.down(300, 100) == [])
        #expect(scrolling.up() == [])

        var dragging = Finger()
        _ = dragging.hold(100, 100, for: 0.500)
        _ = dragging.down(130, 100)
        _ = dragging.recognizer.cancel()
        #expect(dragging.down(160, 100) == [])
        #expect(dragging.up() == [])
    }

    // 15
    @Test func aSecondCancelKeepsIgnoringTheTouch() {
        var finger = Finger()
        _ = finger.down(100, 100)
        _ = finger.recognizer.cancel()
        _ = finger.down(100, 100)
        #expect(finger.recognizer.cancel() == [])
        #expect(finger.down(100, 100) == [])
        #expect(finger.up() == [])
    }

    // 15
    @Test func aStaleGapEndsIgnoring() {
        var finger = Finger()
        _ = finger.down(100, 100)
        _ = finger.recognizer.cancel()
        _ = finger.down(100, 100)
        #expect(finger.down(400, 400, after: 0.300) == [])
        #expect(!finger.recognizer.isIdle)
        #expect(finger.up() == [.click(at: p(400, 400), count: 1)])
    }

    // 15
    @Test func cancelWhileIdleDoesNotIgnoreTheNextTouch() {
        var finger = Finger()
        _ = finger.recognizer.cancel()
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
    }

    // 16
    @Test func aRestBeforeAFlickDoesNotDiluteTheVelocity() throws {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.200)
        // 48 ms at 750 points per second.
        for step in 1...6 {
            _ = finger.down(100 + 6 * Double(step), 100)
        }
        let velocity = try #require(endVelocity(finger.up()))
        #expect(abs(velocity.dx - 750) <= 1)
        #expect(velocity.dy == 0)
    }

    // 16
    @Test func theLastStillSampleIsTheOriginOfTheVelocity() throws {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.040)
        _ = finger.down(107, 100)
        _ = finger.down(123, 100)
        _ = finger.down(139, 100)
        let velocity = try #require(endVelocity(finger.up()))
        #expect(abs(velocity.dx - 2000) <= 1)
    }

    @Test(arguments: [p(100, 114), p(100, 86), p(86, 100), p(109, 109)])
    func movementWithinTheThresholdIsStationaryInEveryDirection(point: CGPoint) {
        var finger = Finger()
        _ = finger.down(100, 100)
        #expect(finger.down(point.x, point.y) == [])
        #expect(finger.up() == [.click(at: point, count: 1)])
    }

    // On the diagonal each axis alone stays below the threshold: the distance decides.
    @Test(arguments: [p(100, 115), p(100, 85), p(85, 100), p(110, 110), p(90, 90)])
    func movementBeyondTheThresholdScrollsInEveryDirection(point: CGPoint) {
        var finger = Finger()
        _ = finger.down(100, 100)
        #expect(finger.down(point.x, point.y) == [
            .scrollBegan(at: p(100, 100)), .scrollChanged(delta: v(point.x - 100, point.y - 100)),
        ])
    }

    @Test func movementOfExactlyTheThresholdIsStationary() {
        var finger = Finger()
        _ = finger.down(100, 100)
        #expect(finger.down(114, 100) == [])
        #expect(finger.up() == [.click(at: p(114, 100), count: 1)])
    }

    // 18
    @Test func aFingerThatKeepsStillRightClicksWithoutLifting() {
        var finger = Finger()
        #expect(finger.hold(100, 100, for: 1.400) == [])
        #expect(!finger.recognizer.isIdle)
        // The menu comes while the finger is still down, once.
        #expect(finger.hold(100, 100, for: 0.200) == [.rightClick(at: p(100, 100))])
        #expect(finger.recognizer.isIdle)
        // The rest of that touch counts for nothing: resting on, sliding away, lifting.
        #expect(finger.hold(100, 100, for: 0.600) == [])
        #expect(finger.down(200, 100) == [])
        #expect(finger.up() == [])
        #expect(finger.recognizer.isIdle)
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
    }

    // 18
    @Test func theRightClickOfAStillFingerLandsWhereTheFingerIs() {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.600)
        let actions = finger.hold(104, 103, for: 1.000)
        #expect(actions == [.rightClick(at: p(104, 103))])
    }

    /// Measured on the strip: a finger rested for up to 1.2 s before it set off to drag.
    // 18
    @Test func aDragMayStartAfterMoreThanASecondOfHolding() {
        var finger = Finger()
        #expect(finger.hold(100, 100, for: 1.200) == [])
        #expect(finger.down(130, 100) == [.dragBegan(at: p(100, 100)), .dragMoved(to: p(130, 100))])
        // Once it drags, resting does not right click any more.
        #expect(finger.hold(130, 100, for: 2.000) == [])
        #expect(finger.up() == [.dragEnded(at: p(130, 100))])
    }

    // 18
    @Test func aScrollThatRestsNeverRightClicks() {
        var finger = Finger()
        _ = finger.down(100, 100)
        _ = finger.down(100, 130)
        #expect(finger.hold(100, 130, for: 2.000) == [])
        #expect(finger.up() == [.scrollEnded(velocity: .zero)])
    }

    // 18
    @Test func aCatchNeverRightClicks() {
        var finger = Finger()
        _ = finger.down(100, 100)
        finger.recognizer.markTouchAsCatch()
        #expect(finger.hold(100, 100, for: 2.000) == [])
        #expect(!finger.recognizer.isIdle)
        #expect(finger.up() == [])
    }

    // 18
    @Test func strayingEarlyAndThenKeepingStillRightClicksToo() {
        var finger = Finger()
        _ = finger.hold(100, 100, for: 0.100)
        #expect(finger.hold(100, 110, for: 1.600) == [.rightClick(at: p(100, 110))])
        #expect(finger.up() == [])
    }

    // 18
    @Test func theRightClickOfAStillFingerBreaksTheClickChain() {
        var finger = Finger()
        // With an interval this long, only the right click can be what breaks the chain.
        finger.recognizer.config.doubleTapInterval = 10
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
        #expect(finger.hold(100, 100, for: 1.600) == [.rightClick(at: p(100, 100))])
        _ = finger.up()
        #expect(finger.tap(100, 100) == [.click(at: p(100, 100), count: 1)])
    }
}

/// The exact limits of the rule table. Every duration here is exact in binary, so rounding
/// cannot decide an outcome.
@Suite struct GestureRecognizerBoundaryTests {
    private var recognizer: GestureRecognizer = {
        var config = GestureConfig()
        config.longPressDuration = 0.5
        config.autoRightClickDuration = 1
        config.doubleTapInterval = 0.25
        config.staleTouchGap = 0.25
        return GestureRecognizer(config: config)
    }()

    private mutating func send(_ isDown: Bool, _ time: TimeInterval,
                               _ point: CGPoint = p(100, 100)) -> [GestureAction] {
        recognizer.process(isDown: isDown, point: point, time: time)
    }

    @Test mutating func aLiftExactlyAtTheLongPressDurationIsARightClick() {
        _ = send(true, 0)
        _ = send(true, 0.25)
        #expect(send(false, 0.5) == [.rightClick(at: p(100, 100))])
    }

    @Test mutating func movingExactlyAtTheLongPressDurationDrags() {
        _ = send(true, 0)
        _ = send(true, 0.25)
        #expect(send(true, 0.5, p(130, 100)) == [.dragBegan(at: p(100, 100)), .dragMoved(to: p(130, 100))])
    }

    @Test mutating func strayingByExactlyTheHoldSlopIsHoldingStill() {
        _ = send(true, 0)
        _ = send(true, 0.25, p(107, 100))
        _ = send(true, 0.375)
        #expect(send(true, 0.5, p(130, 100)) == [.dragBegan(at: p(100, 100)), .dragMoved(to: p(130, 100))])
    }

    @Test mutating func strayingExactlyAtTheLongPressDurationIsNotEarly() {
        _ = send(true, 0)
        _ = send(true, 0.25)
        _ = send(true, 0.5, p(110, 100))
        #expect(send(true, 0.625, p(130, 100)) == [.dragBegan(at: p(100, 100)), .dragMoved(to: p(130, 100))])
    }

    @Test mutating func aGapOfExactlyTheStaleLimitKeepsIgnoring() {
        _ = send(true, 0)
        _ = recognizer.cancel()
        _ = send(true, 0.25)
        #expect(recognizer.isIdle)
        #expect(send(false, 0.375) == [])
    }

    @Test(arguments: [(0.375, 2), (0.3828125, 1)])
    mutating func theDoubleTapIntervalIsInclusive(secondStart: TimeInterval, count: Int) {
        _ = send(true, 0)
        _ = send(false, 0.125)
        _ = send(true, secondStart)
        #expect(send(false, secondStart + 0.0625) == [.click(at: p(100, 100), count: count)])
    }

    @Test mutating func theDoubleTapDistanceIsInclusive() {
        _ = send(true, 0)
        _ = send(false, 0.125)
        _ = send(true, 0.25, p(140, 100))
        #expect(send(false, 0.3125) == [.click(at: p(140, 100), count: 2)])
    }

    @Test mutating func aGapOfExactlyTheStaleLimitContinuesTheTouch() {
        _ = send(true, 0)
        _ = send(true, 0.125, p(130, 100))
        #expect(send(true, 0.375, p(140, 100)) == [.scrollChanged(delta: v(10, 0))])
    }

    @Test mutating func aFingerStillForExactlyTheDurationRightClicksAtOnce() {
        for time in [0, 0.25, 0.5, 0.75] { #expect(send(true, time) == []) }
        #expect(send(true, 1) == [.rightClick(at: p(100, 100))])
        #expect(send(false, 1.125) == [])
    }

    @Test mutating func aLiftJustBeforeThatIsTheOnlyRightClick() {
        for time in [0, 0.25, 0.5, 0.75, 0.875] { #expect(send(true, time) == []) }
        #expect(send(false, 0.9375) == [.rightClick(at: p(100, 100))])
    }

    @Test mutating func movementOfExactlyTheThresholdStillCountsAsStill() {
        for time in [0, 0.25, 0.5, 0.75] { _ = send(true, time) }
        #expect(send(true, 1, p(114, 100)) == [.rightClick(at: p(114, 100))])
    }

    /// A pause in the reports is a lost release, not a finger that kept still.
    @Test mutating func aStaleGapIsNotHolding() {
        _ = send(true, 0)
        #expect(send(true, 2) == [])
        #expect(!recognizer.isIdle)
        #expect(send(false, 2.125) == [.click(at: p(100, 100), count: 1)])
    }

    @Test mutating func aRightClickLandsAtTheLastDownPoint() {
        _ = send(true, 0)
        _ = send(true, 0.25, p(106, 103))
        _ = send(true, 0.375, p(104, 103))
        #expect(send(false, 0.5) == [.rightClick(at: p(104, 103))])
    }
}

@Suite struct GestureRecognizerCaptureTests {
    /// Replays a whole recording in one pass and sorts the actions by step.
    private func replay(_ recording: CaptureFixture.Recording) throws
        -> (capture: CaptureFixture, actions: [Int: [GestureAction]], idle: Bool) {
        let capture = try CaptureFixture.load(recording)
        var pipeline = TouchPipeline(geometry: DisplayGeometry(bounds: capture.bounds))
        var actions: [Int: [GestureAction]] = [:]
        for report in capture.reports {
            actions[report.step, default: []] += pipeline.handle(report: report.bytes, time: report.t)
        }
        return (capture, actions, pipeline.recognizer.isIdle)
    }

    /// Splits a step into its scroll: the number of begins, the summed deltas and the end velocities.
    private func scroll(_ actions: [GestureAction]) -> (begins: Int, changes: Int, sum: CGVector, ends: [CGVector], others: Int) {
        var result = (begins: 0, changes: 0, sum: CGVector.zero, ends: [CGVector](), others: 0)
        for action in actions {
            switch action {
            case .scrollBegan: result.begins += 1
            case let .scrollChanged(delta):
                result.changes += 1
                result.sum.dx += delta.dx
                result.sum.dy += delta.dy
            case let .scrollEnded(velocity): result.ends.append(velocity)
            default: result.others += 1
            }
        }
        return result
    }

    @Test(arguments: 1...5)
    func tapStepClicksOnceNearItsTarget(step: Int) throws {
        let (capture, actions, _) = try replay(.targets)
        let target = try #require(capture.steps.first { $0.index == step }?.target)
        let produced = try #require(actions[step])
        try #require(produced.count == 1)
        guard case let .click(point, count) = produced[0] else {
            Issue.record("expected a click, got \(produced[0])")
            return
        }
        #expect(count == 1)
        let expected = CGPoint(x: capture.bounds.minX + target.x * capture.bounds.width,
                               y: capture.bounds.minY + target.y * capture.bounds.height)
        #expect(hypot(point.x - expected.x, point.y - expected.y) <= 30)
    }

    @Test func slowSwipeScrollsAcrossThePanel() throws {
        let (_, actions, _) = try replay(.targets)
        let result = scroll(try #require(actions[6]))
        #expect(result.begins == 1)
        #expect(result.changes > 100)
        #expect(result.others == 0)
        #expect(abs(result.sum.dx - 2557) <= 2)
        #expect(abs(result.sum.dy - 37) <= 2)
        try #require(result.ends.count == 1)
        #expect((340.0...570.0).contains(result.ends[0].dx))
    }

    @Test func twoFingersGiveOneScrollAndEndIdle() throws {
        let (_, actions, idle) = try replay(.targets)
        let result = scroll(try #require(actions[7]))
        #expect(result.begins == 1)
        #expect(result.ends.count == 1)
        #expect(result.others == 0)
        #expect(abs(result.sum.dx - 337) <= 3)
        #expect(idle)
    }

    private func isNear(_ point: CGPoint, _ x: Double, _ y: Double) -> Bool {
        hypot(point.x - x, point.y - y) <= 2
    }

    @Test(arguments: [(1, 1), (2, 1), (3, 2), (7, 1)])
    func recordedTapsClickWithTheRightCount(step: Int, expected: Int) throws {
        let (_, actions, idle) = try replay(.gestures)
        let produced = try #require(actions[step])
        try #require(produced.count == 1)
        guard case let .click(point, count) = produced[0] else {
            Issue.record("expected a click, got \(produced[0])")
            return
        }
        #expect(count == expected)
        if step == 7 { #expect(isNear(point, -1266, 327)) }
        #expect(idle)
    }

    @Test func recordedHoldThenMoveDrags() throws {
        let (_, actions, _) = try replay(.gestures)
        let produced = try #require(actions[4])
        try #require(produced.count > 2)
        guard case let .dragBegan(start) = produced[0], case let .dragEnded(end) = produced[produced.count - 1] else {
            Issue.record("expected a drag, got \(produced[0]) to \(produced[produced.count - 1])")
            return
        }
        #expect(isNear(start, -261, 873))
        #expect(isNear(end, -271, 663))
        #expect(produced.dropFirst().dropLast().allSatisfy { if case .dragMoved = $0 { true } else { false } })
    }

    @Test func recordedHoldThenLiftRightClicks() throws {
        let (_, actions, _) = try replay(.gestures)
        let produced = try #require(actions[5])
        try #require(produced.count == 1)
        guard case let .rightClick(point) = produced[0] else {
            Issue.record("expected a right click, got \(produced[0])")
            return
        }
        #expect(isNear(point, -2293, 876))
    }

    @Test func recordedFlickScrollsWithItsVelocity() throws {
        let (_, actions, _) = try replay(.gestures)
        let produced = try #require(actions[6])
        guard case .scrollBegan = produced.first, case .scrollEnded = produced.last else {
            Issue.record("expected a scroll from begin to end")
            return
        }
        let result = scroll(produced)
        #expect(result.begins == 1)
        #expect(result.others == 0)
        #expect(abs(result.sum.dx - 950) <= 3)
        #expect(abs(result.sum.dy - 57) <= 3)
        try #require(result.ends.count == 1)
        #expect((6000.0...7500.0).contains(result.ends[0].dx))
    }
}
