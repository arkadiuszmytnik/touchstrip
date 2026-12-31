import CoreGraphics
import Testing
import TouchStripCore

@Suite struct DisplayMapperTests {
    struct Vector: Sendable {
        let bounds: CGRect
        let rotation: DisplayRotation
        let u, v: Double
        let expected: CGPoint
    }

    static let strip = CGRect(x: -2560, y: 262, width: 2560, height: 720)
    static let portrait = CGRect(x: 0, y: 0, width: 720, height: 2560)
    static let landscape = CGRect(x: 0, y: 0, width: 2560, height: 720)

    static let vectors: [Vector] = [
        Vector(bounds: strip, rotation: .none, u: 0, v: 0, expected: CGPoint(x: -2560, y: 262)),
        Vector(bounds: strip, rotation: .none, u: 1, v: 1, expected: CGPoint(x: -1, y: 981)),
        Vector(bounds: strip, rotation: .none, u: 0.5, v: 0.5, expected: CGPoint(x: -1280, y: 622)),
        Vector(bounds: portrait, rotation: .clockwise90, u: 1, v: 0, expected: CGPoint(x: 0, y: 0)),
        Vector(bounds: portrait, rotation: .clockwise90, u: 0, v: 0, expected: CGPoint(x: 0, y: 2559)),
        Vector(bounds: portrait, rotation: .clockwise90, u: 1, v: 1, expected: CGPoint(x: 719, y: 0)),
        Vector(bounds: portrait, rotation: .clockwise90, u: 0.5, v: 0.5, expected: CGPoint(x: 360, y: 1280)),
        Vector(bounds: landscape, rotation: .half, u: 0, v: 0, expected: CGPoint(x: 2559, y: 719)),
        Vector(bounds: portrait, rotation: .clockwise270, u: 0, v: 0, expected: CGPoint(x: 719, y: 0)),
        Vector(bounds: portrait, rotation: .clockwise270, u: 1, v: 0, expected: CGPoint(x: 719, y: 2559)),
    ]

    @Test(arguments: vectors)
    func designVector(_ vector: Vector) {
        let geometry = DisplayGeometry(bounds: vector.bounds, rotation: vector.rotation)
        let point = DisplayMapper.globalPoint(for: UnitPoint(x: vector.u, y: vector.v), in: geometry)
        #expect(point == vector.expected)
    }

    @Test func bothAxesClampAtBothEnds() {
        let geometry = DisplayGeometry(bounds: Self.strip)
        #expect(DisplayMapper.globalPoint(for: UnitPoint(x: -0.5, y: -0.5), in: geometry) == CGPoint(x: -2560, y: 262))
        #expect(DisplayMapper.globalPoint(for: UnitPoint(x: 1.5, y: 1.5), in: geometry) == CGPoint(x: -1, y: 981))
    }

    @Test func pointsOutsideTheUnitSquareStayOnTheDisplay() {
        let geometry = DisplayGeometry(bounds: Self.strip)
        #expect(DisplayMapper.globalPoint(for: UnitPoint(x: -1, y: 2), in: geometry) == CGPoint(x: -2560, y: 981))
    }
}

@Suite struct DisplayRotationTests {
    @Test(arguments: [(0.0, DisplayRotation.none), (90, .clockwise270), (180, .half), (270, .clockwise90),
                      (-90, .clockwise90), (360, .none), (89.6, .clockwise270)])
    func theImageTurnsAgainstTheDisplay(degrees: Double, expected: DisplayRotation) {
        #expect(DisplayRotation(displayRotationDegrees: degrees) == expected)
    }

    // CGDisplayConfiguration.h: at 90 degrees the physical bottom is the left side and the top is
    // the right side, so the panel's native top-left corner is at the top right.
    @Test func aDisplayTurnedClockwiseHasItsNativeCornerAtTheTopRight() {
        let geometry = DisplayGeometry(bounds: CGRect(x: 0, y: 0, width: 720, height: 2560),
                                       rotation: DisplayRotation(displayRotationDegrees: 90))
        #expect(DisplayMapper.globalPoint(for: UnitPoint(x: 0, y: 0), in: geometry) == CGPoint(x: 719, y: 0))
    }
}
