import CoreGraphics
import Foundation

/// The inertial scroll that follows a flick: a velocity that decays exponentially.
///
/// Each step integrates the decay exactly, so the distance travelled does not depend on how
/// regularly the host's timer fires.
public struct MomentumScroller {
    public private(set) var velocity: CGVector
    private let decayRate: Double
    private let stopSpeed: Double

    /// - Parameters:
    ///   - velocity: Lift-off velocity in points per second.
    ///   - decayRate: Decay per second; larger values stop sooner.
    ///   - stopSpeed: Below this speed the movement is no longer worth continuing.
    public init(velocity: CGVector, decayRate: Double = 4.0, stopSpeed: Double = 30) {
        self.velocity = velocity
        self.decayRate = decayRate
        self.stopSpeed = stopSpeed
    }

    public var isFinished: Bool { velocity.length < stopSpeed }

    /// Advances by `dt` seconds and returns the distance travelled, or `nil` once finished.
    public mutating func step(dt: TimeInterval) -> CGVector? {
        guard !isFinished else { return nil }
        let decay = exp(-decayRate * max(dt, 0))
        let travelled = velocity.scaled(by: (1 - decay) / decayRate)
        velocity = velocity.scaled(by: decay)
        return travelled
    }
}
