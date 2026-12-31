import CoreGraphics
import Foundation
import Testing
import TouchStripCore
@testable import TouchStrip

@Suite struct SyntheticTouchTests {
    @Test func readsOnePointAsTwoFractionsOfTheStrip() {
        #expect(SyntheticTouch.points(from: ["0.25", "0.5"], count: 1) == [UnitPoint(x: 0.25, y: 0.5)])
    }

    @Test func readsTheTwoEndsOfASwipe() {
        #expect(SyntheticTouch.points(from: ["0", "1", "0.5", "0.25"], count: 2)
            == [UnitPoint(x: 0, y: 1), UnitPoint(x: 0.5, y: 0.25)])
    }

    @Test(arguments: [
        [], ["0.5"], ["0.5", "0.5", "0.5"], ["left", "0.5"], ["1.1", "0.5"], ["0.5", "-0.1"], ["nan", "0.5"],
    ])
    func rejectsEverythingElseForOnePoint(words: [String]) {
        #expect(SyntheticTouch.points(from: words, count: 1) == nil)
    }

    @Test func rejectsASwipeWithAMissingNumber() {
        #expect(SyntheticTouch.points(from: ["0", "1", "0.5"], count: 2) == nil)
    }

    @Test func aSwipeMovesEvenlyAndThenRests() {
        let path = SyntheticTouch.swipePath(from: UnitPoint(x: 0.2, y: 0.5), to: UnitPoint(x: 0.4, y: 0.5),
                                            moving: 4, resting: 3)
        #expect(path.count == 8)
        #expect(path.first == UnitPoint(x: 0.2, y: 0.5))
        #expect(abs(path[2].x - 0.3) < 1e-12)
        // The finger rests before it lifts, so that nothing coasts afterwards.
        #expect(path.suffix(4) == Array(repeating: UnitPoint(x: 0.4, y: 0.5), count: 4))
    }

    /// Below the move threshold a touch is a tap or, held as long as a swipe lasts, a long press.
    @Test func aSwipeHasToTravelFartherThanATouchMayWobble() {
        let threshold = 14.48
        #expect(SyntheticTouch.travelsFarEnough(from: .zero, to: CGPoint(x: 16, y: 0), moveThreshold: threshold))
        #expect(SyntheticTouch.travelsFarEnough(from: CGPoint(x: 5, y: 5), to: CGPoint(x: -7, y: 17),
                                                moveThreshold: threshold))
        #expect(!SyntheticTouch.travelsFarEnough(from: .zero, to: CGPoint(x: 12.8, y: 0), moveThreshold: threshold))
        #expect(!SyntheticTouch.travelsFarEnough(from: CGPoint(x: 5, y: 5), to: CGPoint(x: 5, y: 5),
                                                 moveThreshold: threshold))
        // Just above the threshold is not enough either: the positions are rounded on their way.
        #expect(!SyntheticTouch.travelsFarEnough(from: .zero, to: CGPoint(x: 15, y: 0), moveThreshold: threshold))
    }

    private let strip = DisplayGeometry(bounds: CGRect(x: -2560, y: 262, width: 2560, height: 720))

    /// What the recognizer makes of a touch that the command line sends, on the strip.
    private func actions(touchingAlong path: [UnitPoint]) -> [GestureAction] {
        steps(touchingAlong: path).map(\.action)
    }

    /// The same, with whether the finger was down in the sample that brought each action about.
    private func steps(touchingAlong path: [UnitPoint]) -> [(action: GestureAction, fingerIsDown: Bool)] {
        var pipeline = TouchPipeline()
        pipeline.geometry = strip
        pipeline.recognizer.config = .forDisplay(bounds: strip.bounds)
        var steps: [(action: GestureAction, fingerIsDown: Bool)] = []
        var time: TimeInterval = 1000
        for sample in SyntheticTouch.samples(along: path) {
            steps += pipeline.handle(sample: sample, time: time).map { ($0, sample.isDown) }
            time += SyntheticTouch.sampleInterval
        }
        return steps
    }

    private func actions(swipingFrom start: UnitPoint, to end: UnitPoint) -> [GestureAction] {
        actions(touchingAlong: SyntheticTouch.swipePath(from: start, to: end))
    }

    @Test func readsAHoldWithOrWithoutItsDuration() throws {
        let plain = try #require(SyntheticTouch.hold(from: ["0.25", "0.5"]))
        #expect(plain.point == UnitPoint(x: 0.25, y: 0.5))
        #expect(plain.duration == 0.6)
        let timed = try #require(SyntheticTouch.hold(from: ["0.25", "0.5", "2"]))
        #expect(timed.point == UnitPoint(x: 0.25, y: 0.5))
        #expect(timed.duration == 2)
    }

    @Test(arguments: [
        [], ["0.5"], ["0.5", "0.5", "long"], ["0.5", "0.5", "0"], ["0.5", "0.5", "0.4"], ["0.5", "0.5", "11"],
        ["0.5", "0.5", "nan"], ["0.5", "0.5", "1", "1"], ["1.5", "0.5", "1"],
    ])
    func rejectsEverythingElseForAHold(words: [String]) {
        #expect(SyntheticTouch.hold(from: words) == nil)
    }

    /// A finger that rests and lifts is a right click, and nothing else: no click before it and
    /// no drag. A short hold gets it when the finger lifts. A hold of the time after which a
    /// resting finger right clicks by itself, or longer, gets it while the finger is still down.
    @Test(arguments: [(0.6, false), (1.2, false), (1.4, false), (1.5, true), (2.5, true)])
    func theHoldOfTheCommandLineIsARightClickWhereItRested(duration: TimeInterval, beforeTheLift: Bool) throws {
        let point = UnitPoint(x: 0.5, y: 0.25)
        let steps = steps(touchingAlong: SyntheticTouch.holdPath(at: point, for: duration))

        try #require(steps.count == 1)
        guard case .rightClick(let position) = steps[0].action else {
            Issue.record("expected a right click, got \(steps[0].action)")
            return
        }
        let expected = DisplayMapper.globalPoint(for: point, in: strip)
        #expect(abs(position.x - expected.x) < 0.5)
        #expect(abs(position.y - expected.y) < 0.5)
        #expect(steps[0].fingerIsDown == beforeTheLift)
    }

    /// The plain hold has to outlast the long press time by a margin, or a slow run loop could
    /// turn it into a click, and it has to lift before the finger would right click by itself.
    @Test func thePlainHoldLiftsBetweenTheTwoTimes() throws {
        let hold = try #require(SyntheticTouch.hold(from: ["0.5", "0.5"]))
        let samples = SyntheticTouch.holdPath(at: hold.point, for: hold.duration).count
        #expect(Double(samples) * SyntheticTouch.sampleInterval >= GestureConfig().longPressDuration + 0.1)
        #expect(Double(samples) * SyntheticTouch.sampleInterval <= GestureConfig().autoRightClickDuration - 0.5)
    }

    /// The finger is down from the first sample to the last, and that has to span the time asked
    /// for, by no more than a few samples.
    @Test(arguments: [0.5, 0.6, 1.5, 1.6, 2.0, 10.0])
    func aHoldLastsAsLongAsItWasAskedTo(duration: TimeInterval) {
        let samples = SyntheticTouch.holdPath(at: UnitPoint(x: 0.5, y: 0.5), for: duration).count
        let held = Double(samples - 1) * SyntheticTouch.sampleInterval
        #expect(held >= duration)
        #expect(held < duration + 3 * SyntheticTouch.sampleInterval)
    }

    @Test(arguments: [
        (UnitPoint(x: 0.70, y: 0.25), UnitPoint(x: 0.74, y: 0.25)),   // 102 points to the right
        (UnitPoint(x: 0.74, y: 0.25), UnitPoint(x: 0.70, y: 0.25)),   // and back
        (UnitPoint(x: 0.50, y: 0.50), UnitPoint(x: 0.508, y: 0.50)),  // 20 points, a short one
        (UnitPoint(x: 0.10, y: 0.10), UnitPoint(x: 0.90, y: 0.90)),   // across the strip
    ])
    func theSwipeOfTheCommandLineScrollsToItsEndAndDoesNotCoast(start: UnitPoint, end: UnitPoint) throws {
        let actions = actions(swipingFrom: start, to: end)

        guard case .scrollBegan = try #require(actions.first) else {
            Issue.record("expected a scroll, got \(actions.first!)")
            return
        }
        #expect(actions.last == .scrollEnded(velocity: .zero))
        var travelled = CGVector.zero
        for action in actions.dropFirst().dropLast() {
            guard case .scrollChanged(let delta) = action else {
                Issue.record("expected only scrolling, got \(action)")
                return
            }
            travelled.dx += delta.dx
            travelled.dy += delta.dy
        }
        #expect(abs(travelled.dx - (end.x - start.x) * 2560) < 0.5)
        #expect(abs(travelled.dy - (end.y - start.y) * 720) < 0.5)
    }
}
