import Testing
import TouchStripCore
@testable import TouchStrip

@Suite struct CalibrationAcceptanceTests {
    /// Millimetres as a fraction of the panel.
    private func x(_ mm: Double) -> Double { mm / 353.6 }
    private func y(_ mm: Double) -> Double { mm / 99.5 }

    private func taps(_ error: (Int, UnitPoint) -> (x: Double, y: Double)) -> [Calibration.Pair] {
        CalibrationAcceptance.targets.enumerated().map { index, target in
            let offset = error(index, target)
            return Calibration.Pair(measured: UnitPoint(x: target.x + offset.x, y: target.y + offset.y),
                                    expected: target)
        }
    }

    @Test func aTapCountsWithinTwelveMillimetresOfItsTarget() {
        let target = UnitPoint(x: 0.5, y: 0.5)
        func isAimed(_ dx: Double, _ dy: Double) -> Bool {
            CalibrationAcceptance.isAimed(UnitPoint(x: 0.5 + dx, y: 0.5 + dy), at: target)
        }
        #expect(isAimed(x(11.9), 0))
        #expect(!isAimed(x(12.1), 0))
        #expect(isAimed(0, y(-11.9)))
        #expect(!isAimed(0, y(-12.1)))
        #expect(!isAimed(x(9), y(9)))
    }

    @Test func aSmallSteadyErrorIsCorrected() throws {
        let calibration = try #require(CalibrationAcceptance.calibration(from: taps { _, _ in (x(2), y(3)) }))
        #expect(abs(calibration.xOffset + x(2)) < 1e-9)
        #expect(abs(calibration.yOffset + y(3)) < 1e-9)
    }

    @Test func aCorrectionTooLargeToBeBelievedIsRefused() {
        // Every tap agrees, so only the plausibility limit can refuse it.
        #expect(CalibrationAcceptance.calibration(from: taps { _, _ in (0, y(6)) }) == nil)
    }

    @Test func oneBadTapIsRefusedOnEitherAxis() {
        // Index 2 is the centre, where a bad tap only shifts the offset and leaves a plausible fit.
        #expect(CalibrationAcceptance.calibration(from: taps { i, _ in (i == 2 ? x(8) : 0, 0) }) == nil)
        #expect(CalibrationAcceptance.calibration(from: taps { i, _ in (0, i == 2 ? y(7) : 0) }) == nil)
        #expect(CalibrationAcceptance.calibration(from: taps { i, _ in (i == 2 ? x(6) : 0, 0) }) != nil)
    }

    @Test func tapsThatCannotBeFittedAreRefused() {
        #expect(CalibrationAcceptance.calibration(from: []) == nil)
    }
}
