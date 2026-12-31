import CoreGraphics
import Testing
import TouchStripCore

// The capture replay of docs/design.md section 4.4 also runs through `TouchPipeline`,
// see `GestureRecognizerCaptureTests`.
@Suite struct TouchPipelineTests {
    private let geometry = DisplayGeometry(bounds: CGRect(x: -2560, y: 262, width: 2560, height: 720))
    private let down: [UInt8] = [0x07, 0x01, 0x80, 0x03, 0xca, 0x05, 0x00]
    private let up: [UInt8] = [0x07, 0x00, 0x80, 0x03, 0xca, 0x05, 0x00]

    @Test func unparseableReportsGiveNothingAndDisturbNothing() {
        var pipeline = TouchPipeline(geometry: geometry)
        #expect(pipeline.handle(report: [0x0d, 0x01, 0, 0, 0, 0], time: 0) == [])
        #expect(pipeline.handle(report: [], time: 0) == [])
        #expect(pipeline.recognizer.isIdle)
        #expect(pipeline.lastRawUnitPoint == nil)
    }

    @Test func missingGeometryDropsSamples() {
        var pipeline = TouchPipeline()
        #expect(pipeline.handle(report: down, time: 0) == [])
        #expect(pipeline.handle(report: up, time: 0.008) == [])
        #expect(pipeline.recognizer.isIdle)
    }

    @Test func lastRawUnitPointTracksTheFingerUncalibrated() {
        var pipeline = TouchPipeline(calibration: Calibration(xScale: 0.5, xOffset: 0, yScale: 0.5, yOffset: 0),
                                     geometry: geometry)
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 16383, y: 9599), time: 0)
        #expect(pipeline.lastRawUnitPoint == UnitPoint(x: 1, y: 1))
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 0, y: 9599), time: 0.008)
        #expect(pipeline.lastRawUnitPoint == UnitPoint(x: 0, y: 1))
        _ = pipeline.handle(sample: TouchSample(isDown: false, x: 16383, y: 0), time: 0.016)
        #expect(pipeline.lastRawUnitPoint == UnitPoint(x: 0, y: 1))
    }

    @Test func lastRawUnitPointIsUpdatedWithoutAGeometry() {
        var pipeline = TouchPipeline()
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 16383, y: 0), time: 0)
        #expect(pipeline.lastRawUnitPoint == UnitPoint(x: 1, y: 0))
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 0, y: 9599), time: 0.008)
        #expect(pipeline.lastRawUnitPoint == UnitPoint(x: 0, y: 1))
    }

    @Test func calibrationIsAppliedBeforeMapping() {
        var pipeline = TouchPipeline(calibration: Calibration(xScale: 0.5, xOffset: 0, yScale: 0.5, yOffset: 0),
                                     geometry: geometry)
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 16383, y: 9599), time: 0)
        let actions = pipeline.handle(sample: TouchSample(isDown: false, x: 16383, y: 9599), time: 0.008)
        #expect(actions == [.click(at: CGPoint(x: -1280, y: 622), count: 1)])
    }

    @Test func configReachesTheRecognizer() {
        var config = GestureConfig()
        config.moveThreshold = 99
        #expect(TouchPipeline(config: config).recognizer.config == config)
    }

    @Test func resetFinishesTheGestureInFlight() {
        var pipeline = TouchPipeline(geometry: geometry)
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 100, y: 100), time: 0)
        _ = pipeline.handle(sample: TouchSample(isDown: true, x: 2000, y: 100), time: 0.008)
        #expect(pipeline.reset() == [.scrollEnded(velocity: .zero)])
        #expect(pipeline.recognizer.isIdle)
    }

    @Test func markTouchAsCatchReachesTheRecognizer() {
        var pipeline = TouchPipeline(geometry: geometry)
        _ = pipeline.handle(report: down, time: 0)
        pipeline.markTouchAsCatch()
        #expect(pipeline.handle(report: up, time: 0.008) == [])
        #expect(pipeline.recognizer.isIdle)
    }

    @Test func theRestOfATouchIsIgnoredAfterAReset() {
        var pipeline = TouchPipeline(geometry: geometry)
        _ = pipeline.handle(report: down, time: 0)
        _ = pipeline.reset()
        #expect(pipeline.handle(report: down, time: 0.008) == [])
        #expect(pipeline.handle(report: up, time: 0.016) == [])
        _ = pipeline.handle(report: down, time: 0.024)
        #expect(pipeline.handle(report: up, time: 0.032).count == 1)
    }
}
