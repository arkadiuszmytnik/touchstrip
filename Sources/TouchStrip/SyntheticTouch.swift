import AppKit
import TouchStripCore
import TouchStripKit

/// A touch on the strip without the touch hardware: synthetic samples go through the real pipeline
/// and injector and land on whatever is on screen at that position.
///
/// It tells two failures apart that look the same from the outside: the controller not delivering
/// a touch, and the app under the finger not accepting an injected event.
@MainActor
enum SyntheticTouch {
    nonisolated static let sampleInterval: TimeInterval = 0.008
    /// Finger-down samples of a tap. Five make 40 ms, a typical tap on this panel.
    private static let tapSamples = 5
    /// How long a hold rests unless it is told otherwise: well past the long press time, and well
    /// before the finger would right click without lifting.
    private nonisolated static let plainHoldDuration: TimeInterval = 0.6
    /// The durations a hold may be asked for, in seconds.
    private nonisolated static let holdDurations: ClosedRange<TimeInterval> = 0.5...10
    /// Samples of a swipe: 0.4 s of movement, then a rest of 0.16 s, which is longer than the
    /// window the lift-off speed is measured over, so that nothing coasts.
    private nonisolated static let swipeSamples = (moving: 50, resting: 20)
    /// What a swipe has to exceed the move threshold by, in points. The positions are rounded to
    /// raw panel coordinates on their way, so a swipe just over the threshold may fall under it.
    private nonisolated static let travelMargin = 1.0
    /// Time for the events to travel through the window server and for the cursor to be restored.
    private static let settleTime: TimeInterval = 0.4

    /// The positions named on the command line, each as two fractions of the strip's width and height.
    /// Nil unless `words` are exactly `count` pairs of numbers from 0 to 1.
    nonisolated static func points(from words: [String], count: Int) -> [UnitPoint]? {
        let numbers = words.compactMap(Double.init).filter { (0...1).contains($0) }
        guard words.count == 2 * count, numbers.count == words.count else { return nil }
        return (0..<count).map { UnitPoint(x: numbers[2 * $0], y: numbers[2 * $0 + 1]) }
    }

    /// Where the finger is at each sample of a swipe. It moves evenly and then rests before it lifts,
    /// so that the swipe ends where it was sent and nothing coasts afterwards.
    nonisolated static func swipePath(from start: UnitPoint, to end: UnitPoint,
                                      moving: Int, resting: Int) -> [UnitPoint] {
        let movement = (0...moving).map { step -> UnitPoint in
            let fraction = Double(step) / Double(moving)
            return UnitPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
        }
        return movement + Array(repeating: end, count: resting)
    }

    /// The path of the swipe that the command line sends.
    nonisolated static func swipePath(from start: UnitPoint, to end: UnitPoint) -> [UnitPoint] {
        swipePath(from: start, to: end, moving: swipeSamples.moving, resting: swipeSamples.resting)
    }

    /// The hold named on the command line: a position as for a tap, and optionally for how many
    /// seconds the finger rests there. Nil for anything else.
    nonisolated static func hold(from words: [String]) -> (point: UnitPoint, duration: TimeInterval)? {
        guard let point = points(from: Array(words.prefix(2)), count: 1)?.first else { return nil }
        switch words.count {
        case 2: return (point, plainHoldDuration)
        case 3:
            guard let duration = Double(words[2]), holdDurations.contains(duration) else { return nil }
            return (point, duration)
        default: return nil
        }
    }

    /// Where the finger is at each sample of a hold: it rests on one spot, and the last sample
    /// with the finger down comes no sooner than `duration` after the first. So a hold of the time
    /// after which a resting finger right clicks by itself does get that click before it lifts.
    nonisolated static func holdPath(at point: UnitPoint, for duration: TimeInterval) -> [UnitPoint] {
        // One sample more than there are intervals, and one for what rounding takes away.
        Array(repeating: point, count: Int((duration / sampleInterval).rounded(.up)) + 2)
    }

    /// The samples of one touch: the finger down at every position of `path`, then lifted at the
    /// last one. They are `sampleInterval` apart.
    nonisolated static func samples(along path: [UnitPoint]) -> [TouchSample] {
        guard let last = path.last else { return [] }
        return (path.map { ($0, true) } + [(last, false)]).map { point, isDown in
            TouchSample(isDown: isDown,
                        x: UInt16((point.x * Double(TouchSample.maxX)).rounded()),
                        y: UInt16((point.y * Double(TouchSample.maxY)).rounded()))
        }
    }

    /// Whether a touch between two points of the display is a movement to the recognizer. A shorter
    /// one is no swipe: held as long as a swipe lasts, it would be taken for a long press.
    nonisolated static func travelsFarEnough(from start: CGPoint, to end: CGPoint, moveThreshold: Double) -> Bool {
        hypot(end.x - start.x, end.y - start.y) > moveThreshold + travelMargin
    }

    /// Taps the strip at `point`. Returns false, with the reason on standard error, when it cannot.
    static func tap(at point: UnitPoint) -> Bool {
        touch(along: Array(repeating: point, count: tapSamples)) { ends in
            "Tapped the strip at \(text(ends.first))."
        }
    }

    /// Rests a finger on the strip at `point` for `duration` and lifts it, which is a right click:
    /// on the lift, or before it when the finger rests long enough to right click by itself.
    /// Returns false, with the reason, when it cannot.
    static func hold(at point: UnitPoint, for duration: TimeInterval) -> Bool {
        touch(along: holdPath(at: point, for: duration)) { ends in
            String(format: "Held the strip at \(text(ends.first)) for %.1f s.", duration)
        }
    }

    /// Slides a finger from `start` to `end`. Returns false, with the reason, when it cannot.
    static func swipe(from start: UnitPoint, to end: UnitPoint) -> Bool {
        touch(along: swipePath(from: start, to: end), mustMove: true) { ends in
            "Swiped the strip from \(text(ends.first)) to \(text(ends.last))."
        }
    }

    /// One finger down along `path`, then up. `report` gets the two ends in display coordinates.
    /// With `mustMove`, a path too short to count as movement is refused before anything is sent.
    private static func touch(along path: [UnitPoint], mustMove: Bool = false,
                              report: ((first: CGPoint, last: CGPoint)) -> String) -> Bool {
        guard Permissions.accessibility == .granted else {
            return fail("the Accessibility permission is missing, so the events would be discarded.")
        }
        guard let display = DisplayLocator().current(), let first = path.first, let last = path.last else {
            return fail("the strip display is not connected.")
        }
        let geometry = DisplayGeometry(display)
        var pipeline = TouchPipeline()
        pipeline.geometry = geometry
        pipeline.recognizer.config = .forDisplay(bounds: geometry.bounds)
        let ends = (first: DisplayMapper.globalPoint(for: first, in: geometry),
                    last: DisplayMapper.globalPoint(for: last, in: geometry))
        let threshold = pipeline.recognizer.config.moveThreshold
        guard !mustMove || travelsFarEnough(from: ends.first, to: ends.last, moveThreshold: threshold) else {
            return fail(String(format: "the two positions are %.1f points apart. A swipe has to cover more than %.1f, "
                               + "or it would be a tap or a long press.",
                               hypot(ends.last.x - ends.first.x, ends.last.y - ends.first.y), threshold + travelMargin))
        }
        let performer = ActionPerformer()

        var time = ProcessInfo.processInfo.systemUptime
        _ = performer.touchBegan()
        for sample in samples(along: path) {
            performer.perform(pipeline.handle(sample: sample, time: time))
            time += sampleInterval
            wait(sampleInterval)
        }
        wait(settleTime)
        performer.finishNow()
        performer.revealCursor()

        print(report(ends))
        return true
    }

    private static func text(_ point: CGPoint) -> String {
        String(format: "(%.1f, %.1f)", point.x, point.y)
    }

    /// Lets the run loop serve the timer that puts the cursor back.
    private static func wait(_ duration: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    }

    private static func fail(_ reason: String) -> Bool {
        FileHandle.standardError.write(Data("TouchStrip: \(reason)\n".utf8))
        return false
    }
}
