import Foundation
import Testing
import TouchStripCore

@Suite struct CalibrationTests {
    private func pair(_ mx: Double, _ my: Double, _ ex: Double, _ ey: Double) -> Calibration.Pair {
        Calibration.Pair(measured: UnitPoint(x: mx, y: my), expected: UnitPoint(x: ex, y: ey))
    }

    @Test func identityLeavesPointsUnchanged() {
        for p in [UnitPoint(x: 0, y: 0), UnitPoint(x: 0.3, y: 0.7), UnitPoint(x: 1, y: 1)] {
            #expect(Calibration.identity.apply(p) == p)
        }
    }

    @Test func applyClampsToTheUnitSquare() {
        let c = Calibration(xScale: 2, xOffset: -0.5, yScale: 2, yOffset: -0.5)
        #expect(c.apply(UnitPoint(x: 0, y: 1)) == UnitPoint(x: 0, y: 1))
        #expect(c.apply(UnitPoint(x: 1, y: 0)) == UnitPoint(x: 1, y: 0))
    }

    @Test func fitRecoversAnExactTransform() throws {
        let truth = Calibration(xScale: 1.04, xOffset: -0.015, yScale: 0.97, yOffset: 0.02)
        let points = [(0.1, 0.2), (0.8, 0.3), (0.5, 0.9), (0.3, 0.6)]
        let pairs = points.map { x, y in
            pair(x, y, x * truth.xScale + truth.xOffset, y * truth.yScale + truth.yOffset)
        }
        let fitted = try #require(Calibration.fit(pairs))
        #expect(abs(fitted.xScale - truth.xScale) < 1e-9)
        #expect(abs(fitted.xOffset - truth.xOffset) < 1e-9)
        #expect(abs(fitted.yScale - truth.yScale) < 1e-9)
        #expect(abs(fitted.yOffset - truth.yOffset) < 1e-9)
    }

    // Worked by hand: the measured values have mean 0.5 and variance sum 0.2, both expected means are
    // 0.51, and the covariance sums are 0.196 and 0.204. A line through the end points would differ.
    @Test func fitOfNoisyPairsIsTheLeastSquaresLine() throws {
        let fitted = try #require(Calibration.fit([
            pair(0.2, 0.2, 0.20, 0.24),
            pair(0.4, 0.4, 0.44, 0.36),
            pair(0.6, 0.6, 0.60, 0.60),
            pair(0.8, 0.8, 0.80, 0.84),
        ]))
        #expect(abs(fitted.xScale - 0.98) < 1e-9)
        #expect(abs(fitted.xOffset - 0.02) < 1e-9)
        #expect(abs(fitted.yScale - 1.02) < 1e-9)
        #expect(abs(fitted.yOffset) < 1e-9)
    }

    @Test(arguments: [
        Calibration.identity,
        Calibration(xScale: 0.95, xOffset: -0.05, yScale: 1.05, yOffset: 0.05),
        Calibration(xScale: 1.05, xOffset: 0.05, yScale: 0.95, yOffset: -0.05),
    ])
    func smallCorrectionsArePlausible(calibration: Calibration) {
        #expect(calibration.isPlausible)
    }

    @Test(arguments: [
        Calibration(xScale: 0.94, xOffset: 0, yScale: 1, yOffset: 0),
        Calibration(xScale: 1.06, xOffset: 0, yScale: 1, yOffset: 0),
        Calibration(xScale: 1, xOffset: -0.06, yScale: 1, yOffset: 0),
        Calibration(xScale: 1, xOffset: 0.06, yScale: 1, yOffset: 0),
        Calibration(xScale: 1, xOffset: 0, yScale: 0.94, yOffset: 0),
        Calibration(xScale: 1, xOffset: 0, yScale: 1.06, yOffset: 0),
        Calibration(xScale: 1, xOffset: 0, yScale: 1, yOffset: -0.06),
        Calibration(xScale: 1, xOffset: 0, yScale: 1, yOffset: 0.06),
    ])
    func oneLargeCorrectionIsImplausible(calibration: Calibration) {
        #expect(!calibration.isPlausible)
    }

    @Test func largestResidualIsTakenPerAxisAfterTheCorrection() {
        let c = Calibration(xScale: 1, xOffset: 0.1, yScale: 1, yOffset: 0)
        let residual = c.largestResidual(for: [
            pair(0.2, 0.2, 0.33, 0.21), // off by -0.03 and -0.01
            pair(0.5, 0.5, 0.58, 0.46), // off by +0.02 and +0.04
        ])
        #expect(abs(residual.x - 0.03) < 1e-9)
        #expect(abs(residual.y - 0.04) < 1e-9)
    }

    @Test func largestResidualOfNoPairsIsZero() {
        #expect(Calibration.identity.largestResidual(for: []) == UnitPoint(x: 0, y: 0))
    }

    @Test func fitNeedsTwoPairs() {
        #expect(Calibration.fit([]) == nil)
        #expect(Calibration.fit([pair(0.1, 0.1, 0.1, 0.1)]) == nil)
    }

    @Test func fitRejectsClusteredPointsOnEitherAxis() {
        #expect(Calibration.fit([pair(0.50, 0.1, 0.5, 0.1), pair(0.54, 0.9, 0.6, 0.9)]) == nil)
        #expect(Calibration.fit([pair(0.1, 0.50, 0.1, 0.5), pair(0.9, 0.54, 0.9, 0.6)]) == nil)
    }

    @Test func fitOfTheCapturedTapsIsCloseToIdentity() throws {
        let capture = try CaptureFixture.load(.targets)
        let pairs = try (1...5).map { index in
            let target = try #require(capture.steps.first { $0.index == index }?.target)
            let report = try #require(capture.reports(inStep: index).first)
            let sample = try #require(TouchReportParser.parse(report.bytes))
            return Calibration.Pair(measured: sample.unitPoint, expected: UnitPoint(x: target.x, y: target.y))
        }
        let fitted = try #require(Calibration.fit(pairs))
        #expect((0.97...1.03).contains(fitted.xScale))
        #expect((0.97...1.03).contains(fitted.yScale))
        #expect((-0.02...0.02).contains(fitted.xOffset))
        #expect((-0.02...0.02).contains(fitted.yOffset))
    }

    @Test func survivesACodableRoundTrip() throws {
        let c = Calibration(xScale: 1.01, xOffset: -0.002, yScale: 0.99, yOffset: 0.004)
        let decoded = try JSONDecoder().decode(Calibration.self, from: JSONEncoder().encode(c))
        #expect(decoded == c)
    }
}
