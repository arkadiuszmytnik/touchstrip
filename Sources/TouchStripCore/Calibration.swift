/// A per-axis linear correction from where the panel reports a touch to where the finger was.
///
/// The axes are independent because the panel is linear and aligned with its picture: only
/// scale and offset errors are worth correcting.
public struct Calibration: Equatable, Codable, Sendable {
    public var xScale: Double
    public var xOffset: Double
    public var yScale: Double
    public var yOffset: Double

    public static let identity = Calibration(xScale: 1, xOffset: 0, yScale: 1, yOffset: 0)

    public init(xScale: Double, xOffset: Double, yScale: Double, yOffset: Double) {
        self.xScale = xScale
        self.xOffset = xOffset
        self.yScale = yScale
        self.yOffset = yOffset
    }

    /// Corrects a point, keeping it on the panel.
    public func apply(_ p: UnitPoint) -> UnitPoint {
        UnitPoint(x: Self.clamp(p.x * xScale + xOffset),
                  y: Self.clamp(p.y * yScale + yOffset))
    }

    /// Whether the correction is small enough to be believed.
    ///
    /// The panel is accurate to a few millimetres without calibration, so a larger correction means
    /// a bad tap, not a bad panel.
    public var isPlausible: Bool {
        let scales = 0.95...1.05
        let offsets = -0.05...0.05
        return scales.contains(xScale) && scales.contains(yScale)
            && offsets.contains(xOffset) && offsets.contains(yOffset)
    }

    /// How far the corrected taps still miss their targets: per axis, the largest absolute difference
    /// between `apply(measured)` and `expected`. Zero when there are no pairs.
    public func largestResidual(for pairs: [Pair]) -> UnitPoint {
        pairs.reduce(UnitPoint(x: 0, y: 0)) { largest, pair in
            let corrected = apply(pair.measured)
            return UnitPoint(x: max(largest.x, abs(corrected.x - pair.expected.x)),
                             y: max(largest.y, abs(corrected.y - pair.expected.y)))
        }
    }

    /// One calibration tap: the reported position and the position of the target that was tapped.
    public struct Pair: Equatable, Sendable {
        public var measured: UnitPoint
        public var expected: UnitPoint

        public init(measured: UnitPoint, expected: UnitPoint) {
            self.measured = measured
            self.expected = expected
        }
    }

    /// Least squares fit of `expected = scale * measured + offset`, one line per axis.
    ///
    /// Returns `nil` for fewer than two pairs, or when the measured values of an axis lie so close
    /// together that the slope would be decided by finger jitter.
    public static func fit(_ pairs: [Pair]) -> Calibration? {
        guard pairs.count >= 2,
              let x = fitLine(pairs.map { ($0.measured.x, $0.expected.x) }),
              let y = fitLine(pairs.map { ($0.measured.y, $0.expected.y) })
        else { return nil }
        return Calibration(xScale: x.scale, xOffset: x.offset, yScale: y.scale, yOffset: y.offset)
    }

    private static let minimumSpan = 0.05

    private static func fitLine(_ points: [(measured: Double, expected: Double)]) -> (scale: Double, offset: Double)? {
        let measured = points.map(\.measured)
        guard let low = measured.min(), let high = measured.max(), high - low >= minimumSpan else { return nil }

        let count = Double(points.count)
        let meanMeasured = measured.reduce(0, +) / count
        let meanExpected = points.reduce(0) { $0 + $1.expected } / count
        var covariance = 0.0
        var variance = 0.0
        for point in points {
            let deviation = point.measured - meanMeasured
            covariance += deviation * (point.expected - meanExpected)
            variance += deviation * deviation
        }
        let scale = covariance / variance
        return (scale, meanExpected - scale * meanMeasured)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
