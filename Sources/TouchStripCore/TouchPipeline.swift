import Foundation

/// The whole chain from raw report to gesture as one value: parse, calibrate, map, recognize.
public struct TouchPipeline {
    public var calibration: Calibration
    /// Where the target display is, or `nil` while it is unknown.
    /// Changing it does not end a gesture: the host calls `reset()` when the display changes.
    public var geometry: DisplayGeometry?
    public var recognizer: GestureRecognizer
    /// Uncalibrated position of the most recent finger-down sample, for the calibration screen.
    public private(set) var lastRawUnitPoint: UnitPoint?

    public init(calibration: Calibration = .identity,
                geometry: DisplayGeometry? = nil,
                config: GestureConfig = GestureConfig()) {
        self.calibration = calibration
        self.geometry = geometry
        self.recognizer = GestureRecognizer(config: config)
    }

    /// Handles one HID report. Anything other than a touch report gives no actions.
    public mutating func handle(report bytes: UnsafeBufferPointer<UInt8>, time: TimeInterval) -> [GestureAction] {
        guard let sample = TouchReportParser.parse(bytes) else { return [] }
        return handle(sample: sample, time: time)
    }

    /// Array convenience for `handle(report:time:)`.
    public mutating func handle(report bytes: [UInt8], time: TimeInterval) -> [GestureAction] {
        bytes.withUnsafeBufferPointer { handle(report: $0, time: time) }
    }

    /// Handles one decoded sample. Without a geometry the sample has nowhere to go and is dropped.
    public mutating func handle(sample: TouchSample, time: TimeInterval) -> [GestureAction] {
        if sample.isDown { lastRawUnitPoint = sample.unitPoint }
        guard let geometry else { return [] }
        let point = DisplayMapper.globalPoint(for: calibration.apply(sample.unitPoint), in: geometry)
        return recognizer.process(isDown: sample.isDown, point: point, time: time)
    }

    /// Marks the touch in progress as one that caught a coasting scroll,
    /// see `GestureRecognizer.markTouchAsCatch()`.
    public mutating func markTouchAsCatch() {
        recognizer.markTouchAsCatch()
    }

    /// Ends the gesture in flight and ignores the rest of the touch, see `GestureRecognizer.cancel()`.
    public mutating func reset() -> [GestureAction] {
        recognizer.cancel()
    }
}
