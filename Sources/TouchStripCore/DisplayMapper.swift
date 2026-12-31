import CoreGraphics

/// Places a point of the physical panel on the display, taking the picture's rotation into account.
public enum DisplayMapper {
    /// Returns the global display point under the panel point `p`.
    ///
    /// The result is always inside the display: its far edges belong to the neighbouring display,
    /// so the largest coordinate is one point short of them.
    public static func globalPoint(for p: UnitPoint, in geometry: DisplayGeometry) -> CGPoint {
        let (s, t): (Double, Double)
        switch geometry.rotation {
        case .none: (s, t) = (p.x, p.y)
        case .clockwise90: (s, t) = (p.y, 1 - p.x)
        case .half: (s, t) = (1 - p.x, 1 - p.y)
        case .clockwise270: (s, t) = (1 - p.y, p.x)
        }
        let bounds = geometry.bounds
        let x = bounds.minX + s * bounds.width
        let y = bounds.minY + t * bounds.height
        return CGPoint(x: min(max(x, bounds.minX), bounds.maxX - 1),
                       y: min(max(y, bounds.minY), bounds.maxY - 1))
    }
}

extension DisplayRotation {
    /// The image rotation that goes with a `CGDisplayRotation` value, rounded to a quarter turn.
    ///
    /// The two are inverses of each other. Quartz reports how far the display itself is turned
    /// clockwise, so the picture has to be turned the other way relative to the panel to stay upright.
    public init(displayRotationDegrees: Double) {
        let quarterTurns = Int((displayRotationDegrees / 90).rounded())
        let imageDegrees = (4 - (quarterTurns % 4 + 4) % 4) % 4 * 90
        self = DisplayRotation(rawValue: imageDegrees) ?? .none
    }
}
