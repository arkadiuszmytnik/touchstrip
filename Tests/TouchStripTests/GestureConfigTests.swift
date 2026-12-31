import CoreGraphics
import Testing
import TouchStripCore
@testable import TouchStrip

@Suite struct GestureConfigTests {
    @Test(arguments: [(CGSize(width: 2560, height: 720), 2560.0), (CGSize(width: 1280, height: 360), 1280),
                      (CGSize(width: 720, height: 2560), 2560)])
    func distancesKeepTheirPhysicalSizeInEveryMode(size: CGSize, longSide: Double) {
        let config = GestureConfig.forDisplay(bounds: CGRect(origin: CGPoint(x: -size.width, y: 262), size: size))
        let pointsPerMM = longSide / 353.6
        #expect(abs(config.moveThreshold - 2 * pointsPerMM) < 1e-9)
        #expect(abs(config.holdSlop - pointsPerMM) < 1e-9)
        #expect(abs(config.doubleTapDistance - 6 * pointsPerMM) < 1e-9)
    }
}
