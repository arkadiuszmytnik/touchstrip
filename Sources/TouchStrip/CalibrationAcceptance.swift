import Foundation
import TouchStripCore
import TouchStripKit

/// Decides which calibration taps count and whether their fit is good enough to keep. A bad
/// calibration moves every later touch, so it is better to ask for the taps again.
enum CalibrationAcceptance {
    /// Targets as fractions of the physical panel, which is the space calibration works in.
    static let targets = [
        UnitPoint(x: 0.1, y: 0.15), UnitPoint(x: 0.9, y: 0.15), UnitPoint(x: 0.5, y: 0.5),
        UnitPoint(x: 0.1, y: 0.85), UnitPoint(x: 0.9, y: 0.85),
    ]
    /// A tap further from its target than this was not aimed at it.
    private static let maximumTapDistanceMM = 12.0
    /// How far a corrected tap may still miss its target, on each axis.
    private static let maximumResidualMM = 5.0

    static func isAimed(_ measured: UnitPoint, at target: UnitPoint) -> Bool {
        let size = Hardware.panelSizeMM
        return hypot((measured.x - target.x) * size.width, (measured.y - target.y) * size.height)
            <= maximumTapDistanceMM
    }

    /// The calibration to store, or `nil` if the taps do not support one.
    static func calibration(from pairs: [Calibration.Pair]) -> Calibration? {
        guard let calibration = Calibration.fit(pairs), calibration.isPlausible else { return nil }
        // Plausibility alone misses a single bad tap, which the fit averages into a small correction.
        let residual = calibration.largestResidual(for: pairs)
        let size = Hardware.panelSizeMM
        guard residual.x * size.width <= maximumResidualMM,
              residual.y * size.height <= maximumResidualMM
        else { return nil }
        return calibration
    }
}
