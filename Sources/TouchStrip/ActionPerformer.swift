import CoreGraphics
import Foundation
import TouchStripCore
import TouchStripKit

/// Turns gesture actions into injected events and runs the momentum that follows a flick.
@MainActor
final class ActionPerformer {
    /// Slower lift-offs are positioning movements, not flicks.
    private static let momentumThreshold = 250.0
    private static let momentumInterval: TimeInterval = 1.0 / 120
    /// Posting an event is asynchronous. The cursor is restored only after the events have had time
    /// to move it, otherwise the injector would take the old position for a movement by the user.
    private static let finishDelay: TimeInterval = 0.05
    /// How often a hidden cursor is looked at, to show it as soon as the user moves the mouse.
    /// Fast enough that the cursor seems to answer the hand at once.
    private static let cursorWatchInterval: TimeInterval = 1.0 / 30

    private let injector: any EventInjecting
    var scrollMultiplier: Double
    var restoresCursor: Bool {
        get { injector.restoresCursor }
        set { injector.restoresCursor = newValue }
    }
    var hidesCursor: Bool {
        get { injector.hidesCursor }
        set { injector.hidesCursor = newValue }
    }

    /// Whether the current scroll has sent its first event, which carries the `began` phase.
    private var scrollHasBegun = false
    private var momentum: Momentum?
    private var finishTimer: Timer?
    private var cursorWatch: Timer?

    private struct Momentum {
        var scroller: MomentumScroller
        var timer: Timer
        var lastStep: TimeInterval
        var hasBegun = false
    }

    init(injector: any EventInjecting = EventInjector(), scrollMultiplier: Double = 1) {
        self.injector = injector
        self.scrollMultiplier = scrollMultiplier
    }

    func perform(_ actions: [GestureAction]) {
        guard !actions.isEmpty else { return }
        stopMomentum()
        // The interaction goes on, so the cursor position saved for it must survive.
        cancelFinish()
        actions.forEach(perform)
        watchCursor()
    }

    /// A finger on the glass catches a coasting scroll, before it has produced any action.
    /// Returns whether it did, so that the host can keep the catching touch from clicking or dragging.
    func touchBegan() -> Bool {
        let caught = momentum != nil
        stopMomentum()
        injector.beginGesture()
        return caught
    }

    /// For when the touch can no longer be trusted to continue: ends coasting, which needs no
    /// finger and so produces no action of its own, and performs what the pipeline's reset returned.
    func interrupt(_ actions: [GestureAction]) {
        stopMomentum()
        perform(actions)
    }

    /// Ends everything at once, for when there is no later moment to do it in.
    func finishNow() {
        stopMomentum()
        cancelFinish()
        injector.finishInteraction()
        watchCursor()
    }

    /// Shows the cursor if a gesture has left it hidden, for when the app stops looking after it.
    func revealCursor() {
        injector.revealCursor()
        watchCursor()
    }

    /// While the cursor is hidden, the mouse is watched: the user moving it brings the cursor back.
    /// Nothing runs while the cursor is in sight.
    private func watchCursor() {
        guard injector.isCursorHidden else {
            cursorWatch?.invalidate()
            cursorWatch = nil
            return
        }
        guard cursorWatch == nil else { return }
        cursorWatch = Timer.onMain(every: Self.cursorWatchInterval, repeats: true) { [weak self] in
            self?.checkCursor()
        }
    }

    /// One look at a hidden cursor.
    func checkCursor() {
        injector.revealCursorIfMoved()
        watchCursor()
    }

    /// Whether a hidden cursor is being watched.
    var isWatchingCursor: Bool { cursorWatch != nil }

    private func perform(_ action: GestureAction) {
        switch action {
        case let .click(point, count):
            injector.click(at: point, count: count)
            scheduleFinish()
        case let .rightClick(point):
            injector.rightClick(at: point)
            scheduleFinish()
        case let .scrollBegan(point):
            scrollHasBegun = false
            injector.scrollBegan(at: point)
        case let .scrollChanged(delta):
            injector.scroll(deltaX: delta.dx * scrollMultiplier, deltaY: delta.dy * scrollMultiplier,
                            phase: scrollHasBegun ? .changed : .began)
            scrollHasBegun = true
        case let .scrollEnded(velocity):
            injector.scroll(deltaX: 0, deltaY: 0, phase: .ended)
            if hypot(velocity.dx, velocity.dy) >= Self.momentumThreshold {
                startMomentum(velocity)
            } else {
                scheduleFinish()
            }
        case let .dragBegan(point):
            injector.dragBegan(at: point)
        case let .dragMoved(point):
            injector.dragMoved(to: point)
        case let .dragEnded(point):
            injector.dragEnded(at: point)
            scheduleFinish()
        }
    }

    private func startMomentum(_ velocity: CGVector) {
        let timer = Timer.onMain(every: Self.momentumInterval, repeats: true) { [weak self] in
            self?.stepMomentum()
        }
        momentum = Momentum(scroller: MomentumScroller(velocity: velocity), timer: timer,
                            lastStep: ProcessInfo.processInfo.systemUptime)
    }

    /// One timer tick of the momentum scroll.
    func stepMomentum() {
        guard var current = momentum else { return }
        // Scroll events go to whatever is under the cursor, which the user has now taken elsewhere.
        guard injector.isPointerUntouched else { return stopMomentum() }
        let now = ProcessInfo.processInfo.systemUptime
        if let delta = current.scroller.step(dt: now - current.lastStep) {
            injector.momentumScroll(deltaX: delta.dx * scrollMultiplier, deltaY: delta.dy * scrollMultiplier,
                                    phase: current.hasBegun ? .changed : .began)
            current.hasBegun = true
        }
        current.lastStep = now
        momentum = current
        if current.scroller.isFinished { stopMomentum() }
    }

    private func stopMomentum() {
        guard let current = momentum else { return }
        current.timer.invalidate()
        momentum = nil
        if current.hasBegun {
            injector.momentumScroll(deltaX: 0, deltaY: 0, phase: .ended)
        }
        scheduleFinish()
    }

    private func scheduleFinish() {
        cancelFinish()
        finishTimer = Timer.onMain(every: Self.finishDelay, repeats: false) { [weak self] in
            self?.injector.finishInteraction()
            self?.watchCursor()
        }
    }

    private func cancelFinish() {
        finishTimer?.invalidate()
        finishTimer = nil
    }
}
