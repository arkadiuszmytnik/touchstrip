import CoreGraphics
import Foundation

/// Turns the samples of a single finger into clicks, scrolls and drags.
///
/// A deterministic state machine without timers or clock access: the controller streams reports
/// for as long as the finger is down, so all elapsed time comes from the samples. The rule numbers
/// below refer to the table in docs/design.md section 4.4.
public struct GestureRecognizer {
    public var config: GestureConfig

    private var state = State.idle
    /// The previous click, as long as nothing has broken the multi-click chain.
    private var lastClick: Click?

    private enum State {
        case idle
        case touching(Touch)
        case scrolling(Touch)
        case dragging(Touch)
        /// The finger of a gesture that was cancelled, or that already right clicked while it kept
        /// still, is still on the glass. Nothing it does counts any more.
        case ignoring(lastTime: TimeInterval)
    }

    private struct Touch {
        var start: CGPoint
        var startTime: TimeInterval
        /// The finger left the hold slop before the long press time elapsed, so it was never holding still.
        var strayedEarly = false
        /// The touch landed on a coasting scroll to stop it, see `markTouchAsCatch()`.
        var isCatch = false
        /// Recent finger-down samples, oldest first, never empty and no older than the velocity window.
        var samples: [Sample]

        var last: CGPoint { samples[samples.count - 1].point }
        var lastTime: TimeInterval { samples[samples.count - 1].time }

        init(point: CGPoint, time: TimeInterval) {
            start = point
            startTime = time
            samples = [Sample(point: point, time: time)]
        }

        mutating func append(_ point: CGPoint, time: TimeInterval, window: TimeInterval) {
            samples.append(Sample(point: point, time: time))
            samples.removeAll { time - $0.time > window }
        }

        /// Forgets the samples from before the finger set off, so that a rest does not dilute the
        /// velocity of the flick that follows it. The last still sample stays as the origin.
        mutating func dropRest(within slop: Double) {
            guard let origin = samples.lastIndex(where: { start.distance(to: $0.point) <= slop }) else { return }
            samples.removeFirst(origin)
        }

        /// Lift-off velocity. Zero when the samples cover too little time to tell, which includes
        /// a finger that rested before lifting: its samples in the window do not move.
        var velocity: CGVector {
            let oldest = samples[0]
            let span = lastTime - oldest.time
            // The tolerance keeps two samples exactly the minimum apart from failing on rounding.
            guard samples.count >= 2, span >= Self.minimumVelocitySpan - 1e-9 else { return .zero }
            let distance = oldest.point.vector(to: last)
            return CGVector(dx: distance.dx / span, dy: distance.dy / span)
        }

        private static let minimumVelocitySpan: TimeInterval = 0.016
    }

    private struct Sample {
        var point: CGPoint
        var time: TimeInterval
    }

    private struct Click {
        var point: CGPoint
        var time: TimeInterval
        var count: Int
    }

    public init(config: GestureConfig = GestureConfig()) {
        self.config = config
    }

    /// True when no finger is being tracked. That includes the rest of a touch that was cancelled
    /// or that already right clicked while it kept still.
    public var isIdle: Bool {
        switch state {
        case .idle, .ignoring: return true
        case .touching, .scrolling, .dragging: return false
        }
    }

    /// Consumes one sample. `point` is in global display coordinates, `time` in monotonic seconds.
    public mutating func process(isDown: Bool, point: CGPoint, time: TimeInterval) -> [GestureAction] {
        isDown ? fingerDown(at: point, time: time) : fingerUp(time: time)
    }

    /// Marks the touch in progress as one that caught a coasting scroll. Such a touch can only scroll:
    /// lifting it does nothing, so stopping a scroll does not also click what is under the finger.
    ///
    /// Call it right after the first sample of the touch. It has no effect once the finger has moved
    /// on to a scroll or a drag, or when no finger is being tracked.
    public mutating func markTouchAsCatch() {
        guard case .touching(var touch) = state else { return }
        touch.isCatch = true
        state = .touching(touch)
    }

    /// Ends the gesture in flight without clicking and breaks the multi-click chain.
    /// Call it when samples can no longer be trusted to continue, such as after a display change.
    ///
    /// A finger that is still on the glass is ignored until it lifts. Otherwise its next report
    /// would begin a new touch, and lifting it would click.
    public mutating func cancel() -> [GestureAction] {
        let next: State
        switch state {
        case .idle, .ignoring: next = state
        case .touching(let touch), .scrolling(let touch), .dragging(let touch):
            next = .ignoring(lastTime: touch.lastTime)
        }
        defer { state = next }
        return abandon()
    }

    /// Ends the gesture in flight and leaves the recognizer ready for a new touch.
    private mutating func abandon() -> [GestureAction] {
        defer {
            state = .idle
            lastClick = nil
        }
        switch state {
        case .idle, .ignoring, .touching: return []
        case .scrolling: return [.scrollEnded(velocity: .zero)]
        case .dragging(let touch): return [.dragEnded(at: touch.last)]
        }
    }

    private mutating func fingerDown(at point: CGPoint, time: TimeInterval) -> [GestureAction] {
        switch state {
        case .idle:
            state = .touching(Touch(point: point, time: time)) // R1
            return []

        case .ignoring(let lastTime):
            if time - lastTime > config.staleTouchGap { return restart(at: point, time: time) }
            state = .ignoring(lastTime: time) // R13
            return []

        case .touching(var touch):
            if time - touch.lastTime > config.staleTouchGap { return restart(at: point, time: time) }
            touch.append(point, time: time, window: config.velocityWindow)
            let distance = touch.start.distance(to: point)
            let isEarly = time - touch.startTime < config.longPressDuration
            if isEarly && distance > config.holdSlop { touch.strayedEarly = true }
            guard distance > config.moveThreshold else {
                if !touch.isCatch && time - touch.startTime >= config.autoRightClickDuration {
                    // The finger gets its menu without lifting. What it does until it lifts
                    // belongs to no gesture, or sliding to a menu item would start a new touch.
                    lastClick = nil
                    state = .ignoring(lastTime: time) // R16
                    return [.rightClick(at: touch.last)]
                }
                state = .touching(touch) // R2
                return []
            }
            lastClick = nil
            if isEarly || touch.strayedEarly || touch.isCatch {
                touch.dropRest(within: config.holdSlop)
                state = .scrolling(touch) // R3
                return [.scrollBegan(at: touch.start), .scrollChanged(delta: touch.start.vector(to: point))]
            }
            state = .dragging(touch) // R4
            return [.dragBegan(at: touch.start), .dragMoved(to: point)]

        case .scrolling(var touch):
            if time - touch.lastTime > config.staleTouchGap { return restart(at: point, time: time) }
            let delta = touch.last.vector(to: point)
            touch.append(point, time: time, window: config.velocityWindow)
            state = .scrolling(touch) // R7
            return delta == .zero ? [] : [.scrollChanged(delta: delta)]

        case .dragging(var touch):
            if time - touch.lastTime > config.staleTouchGap { return restart(at: point, time: time) }
            let moved = touch.last != point
            touch.append(point, time: time, window: config.velocityWindow)
            state = .dragging(touch) // R9
            return moved ? [.dragMoved(to: point)] : []
        }
    }

    /// R12: the release report was lost, so finish the old gesture and begin a new touch.
    /// This finger is a new one, which is why the old gesture is abandoned and not cancelled.
    private mutating func restart(at point: CGPoint, time: TimeInterval) -> [GestureAction] {
        abandon() + fingerDown(at: point, time: time)
    }

    /// The release report repeats the last coordinates, so the tracked point is the authority.
    private mutating func fingerUp(time: TimeInterval) -> [GestureAction] {
        defer { state = .idle }
        switch state {
        case .idle, .ignoring:
            return [] // R11, R14
        case .touching(let touch):
            if touch.isCatch {
                lastClick = nil
                return [] // R15
            }
            if time - touch.startTime < config.longPressDuration {
                return [click(for: touch, time: time)] // R5
            }
            lastClick = nil
            return [.rightClick(at: touch.last)] // R6
        case .scrolling(let touch):
            return [.scrollEnded(velocity: touch.velocity)] // R8
        case .dragging(let touch):
            return [.dragEnded(at: touch.last)] // R10
        }
    }

    private mutating func click(for touch: Touch, time: TimeInterval) -> GestureAction {
        var count = 1
        if let previous = lastClick,
           touch.startTime - previous.time <= config.doubleTapInterval,
           previous.point.distance(to: touch.last) <= config.doubleTapDistance {
            count = previous.count + 1
        }
        lastClick = Click(point: touch.last, time: time, count: count)
        return .click(at: touch.last, count: count)
    }
}

extension CGPoint {
    /// The displacement that leads from this point to `other`.
    func vector(to other: CGPoint) -> CGVector {
        CGVector(dx: other.x - x, dy: other.y - y)
    }

    func distance(to other: CGPoint) -> CGFloat {
        vector(to: other).length
    }
}

extension CGVector {
    var length: CGFloat { hypot(dx, dy) }

    func scaled(by factor: CGFloat) -> CGVector {
        CGVector(dx: dx * factor, dy: dy * factor)
    }
}
