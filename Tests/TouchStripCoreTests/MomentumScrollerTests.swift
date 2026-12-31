import CoreGraphics
import Foundation
import Testing
import TouchStripCore

@Suite struct MomentumScrollerTests {
    private let dt = 1.0 / 120

    private func run(_ scroller: inout MomentumScroller) -> [(step: CGVector, speed: Double)] {
        var steps: [(CGVector, Double)] = []
        while let step = scroller.step(dt: dt), steps.count < 10_000 {
            steps.append((step, hypot(scroller.velocity.dx, scroller.velocity.dy)))
        }
        return steps
    }

    @Test func directionIsPreserved() {
        var scroller = MomentumScroller(velocity: CGVector(dx: 300, dy: -400))
        for (step, _) in run(&scroller) {
            #expect(step.dx > 0 && step.dy < 0)
            #expect(abs(step.dy / step.dx - (-4.0 / 3)) < 1e-9)
        }
    }

    @Test func speedDecreasesMonotonically() {
        var scroller = MomentumScroller(velocity: CGVector(dx: 1000, dy: 0))
        let speeds = run(&scroller).map(\.speed)
        #expect(!speeds.isEmpty)
        #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $1 < $0 })
        #expect(scroller.isFinished)
    }

    @Test func travelsTheExpectedDistance() {
        var scroller = MomentumScroller(velocity: CGVector(dx: 1000, dy: 0))
        let distance = run(&scroller).reduce(0) { $0 + $1.step.dx }
        let expected = (1000.0 - 30) / 4
        #expect(abs(distance - expected) <= expected * 0.01)
    }

    @Test func theDecayRateSetsSpeedAndDistance() throws {
        var scroller = MomentumScroller(velocity: CGVector(dx: 1000, dy: 0), decayRate: 2)
        let travelled = scroller.step(dt: 0.5)
        let step = try #require(travelled)
        #expect(abs(step.dx - 1000 * (1 - exp(-1)) / 2) < 1e-9)
        #expect(abs(scroller.velocity.dx - 1000 * exp(-1)) < 1e-9)
    }

    @Test func zeroVelocityIsFinishedAtOnce() {
        var scroller = MomentumScroller(velocity: .zero)
        #expect(scroller.isFinished)
        #expect(scroller.step(dt: dt) == nil)
    }

    @Test(arguments: [0.0, -0.5])
    func noElapsedTimeChangesNothing(dt: Double) {
        var scroller = MomentumScroller(velocity: CGVector(dx: 1000, dy: 0))
        #expect(scroller.step(dt: dt) == CGVector.zero)
        #expect(scroller.velocity == CGVector(dx: 1000, dy: 0))
    }
}
