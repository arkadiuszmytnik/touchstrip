import CoreGraphics
import Foundation

/// Posts synthetic mouse and scroll events and puts the cursor back afterwards. A click has to
/// take the cursor to the finger, so the cursor can be kept out of sight while it is there.
///
/// All points are global display coordinates with a top-left origin, as `CGEvent` expects.
/// An interaction starts with the first call that posts an event and ends with `finishInteraction()`.
public final class EventInjector {
    /// Stored in `.eventSourceUserData` of every posted event so that they can be told apart
    /// from events of real input devices. The bytes spell "TSTP".
    public static let eventMarker: Int64 = 0x5453_5450

    /// Whether `finishInteraction()` returns the cursor to where the interaction found it.
    public var restoresCursor = true

    /// Whether the cursor is hidden while a gesture has it under the finger. It is shown again
    /// when the interaction has put it back, and at once when the user moves the mouse. Not put
    /// back, it stays hidden where the finger left it until the mouse moves.
    public var hidesCursor = true {
        didSet {
            if !hidesCursor { revealCursor() }
        }
    }

    /// False where macOS gives a background app no way to hide the cursor.
    public static var canHideCursor: Bool { CursorVisibility.isAvailable }

    /// What the injector asks of macOS. A test puts its own answers here, so that the order of
    /// events, warps and cursor changes can be checked without posting anything.
    struct System {
        var cursorPosition: () -> CGPoint?
        var post: (CGEvent) -> Void
        /// Puts the cursor somewhere without an event.
        var warp: (CGPoint) -> Void
        var setCursor: (CursorCloak.Change) -> Void
        var canHideCursor: () -> Bool
        /// A clock that only runs forward, in seconds.
        var now: () -> TimeInterval

        static let live = System(
            cursorPosition: { CGEvent(source: nil)?.location },
            post: { $0.post(tap: .cghidEventTap) },
            warp: { point in
                CGWarpMouseCursorPosition(point)
                // A warp briefly disconnects the physical mouse from the cursor. Reassociating ends that at once.
                CGAssociateMouseAndMouseCursorPosition(1)
            },
            setCursor: { CursorVisibility.apply($0) },
            canHideCursor: { CursorVisibility.isAvailable },
            now: { ProcessInfo.processInfo.systemUptime })
    }

    private let system: System
    private var cursor = CursorMemory()
    private var cloak = CursorCloak()
    /// Scroll distance not yet sent, because events carry whole pixels only.
    private var remainderX: Double = 0
    private var remainderY: Double = 0

    public convenience init() {
        self.init(system: .live)
    }

    init(system: System) {
        self.system = system
    }

    /// False once the user has moved the mouse away from where the injector left the pointer.
    public var isPointerUntouched: Bool {
        !cursor.userMovedPointer(current: system.cursorPosition())
    }

    /// Call when a finger lands, before any event of the new gesture is posted.
    public func beginGesture() {
        cursor.beginGesture(current: system.cursorPosition())
        cloak.gestureBegan()
    }

    public var isCursorHidden: Bool { cloak.isHidden }

    /// Call now and then while the cursor is hidden: shows it once the user has moved the mouse.
    public func revealCursorIfMoved() {
        setCursor(cloak.check(current: system.cursorPosition(), time: system.now()))
    }

    /// Shows the cursor if it is hidden, for when nothing may be left out of sight.
    public func revealCursor() {
        setCursor(cloak.reveal())
    }

    public func click(at point: CGPoint, count: Int) {
        postMouse(.mouseMoved, at: point, button: .left)
        postMouse(.leftMouseDown, at: point, button: .left, clickState: count)
        postMouse(.leftMouseUp, at: point, button: .left, clickState: count)
    }

    public func rightClick(at point: CGPoint) {
        postMouse(.mouseMoved, at: point, button: .left)
        postMouse(.rightMouseDown, at: point, button: .right, clickState: 1)
        postMouse(.rightMouseUp, at: point, button: .right, clickState: 1)
    }

    public func dragBegan(at point: CGPoint) {
        postMouse(.mouseMoved, at: point, button: .left)
        postMouse(.leftMouseDown, at: point, button: .left, clickState: 1)
    }

    public func dragMoved(to point: CGPoint) {
        postMouse(.leftMouseDragged, at: point, button: .left, clickState: 1)
    }

    public func dragEnded(at point: CGPoint) {
        postMouse(.leftMouseUp, at: point, button: .left, clickState: 1)
    }

    /// Moves the pointer under the finger so that the following scroll events reach that view.
    public func scrollBegan(at point: CGPoint) {
        remainderX = 0
        remainderY = 0
        postMouse(.mouseMoved, at: point, button: .left)
    }

    /// Scrolls by a finger movement in pixels. Positive values move the content right and down.
    public func scroll(deltaX: Double, deltaY: Double, phase: ScrollPhase) {
        let scrollPhase: CGScrollPhase
        switch phase {
        case .began: scrollPhase = .began
        case .changed: scrollPhase = .changed
        case .ended: scrollPhase = .ended
        }
        postScroll(deltaX: deltaX, deltaY: deltaY,
                   scrollPhase: scrollPhase.rawValue,
                   momentumPhase: CGMomentumScrollPhase.none.rawValue,
                   isBoundary: phase != .changed,
                   // The pointer move posted just before may not have been applied yet, and the
                   // first event decides which view receives the whole gesture.
                   location: phase == .began ? cursor.lastPlaced : nil)
    }

    /// Continues a scroll after the finger has lifted. Signs are the same as for `scroll`.
    public func momentumScroll(deltaX: Double, deltaY: Double, phase: MomentumPhase) {
        let momentumPhase: CGMomentumScrollPhase
        switch phase {
        case .began: momentumPhase = .begin
        case .changed: momentumPhase = .continuous
        case .ended: momentumPhase = .end
        }
        // A scroll phase of zero means that no finger is involved.
        postScroll(deltaX: deltaX, deltaY: deltaY,
                   scrollPhase: 0,
                   momentumPhase: momentumPhase.rawValue,
                   isBoundary: phase != .changed,
                   location: nil)
    }

    /// Ends the interaction. The cursor is left alone if the user has moved it in the meantime.
    public func finishInteraction() {
        let position = system.cursorPosition()
        let wasMovedByUser = cursor.userMovedPointer(current: position)
        // Asked in any case: it also ends what the memory holds of this interaction.
        let found = cursor.finish(current: position)
        let target = restoresCursor ? found : nil
        if let target {
            system.warp(target)
        }
        setCursor(cloak.interactionEnded(wasRestored: target != nil, wasMovedByUser: wasMovedByUser))
    }

    private func setCursor(_ change: CursorCloak.Change?) {
        if let change {
            system.setCursor(change)
        }
    }

    /// Before every event: the first one of a gesture takes the cursor out of sight.
    private func willPost(placingAt point: CGPoint?) {
        setCursor(cloak.willPost(placingAt: point, isEnabled: hidesCursor && system.canHideCursor(),
                                 time: system.now()))
    }

    private func postMouse(_ type: CGEventType, at point: CGPoint, button: CGMouseButton, clickState: Int? = nil) {
        cursor.remember(system.cursorPosition())
        willPost(placingAt: point)
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: point, mouseButton: button)
        else { return }
        if let clickState {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
        }
        // Some views drag by delta rather than by position. Rounding both ends before subtracting
        // makes the deltas add up to the distance covered, however slow and fractional the drag.
        if type == .leftMouseDragged, let previous = cursor.lastPlaced {
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(point.x.rounded() - previous.x.rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(point.y.rounded() - previous.y.rounded()))
        }
        post(event)
        cursor.place(at: point)
    }

    /// - Parameter isBoundary: Events that open or close a phase are sent even without any distance.
    private func postScroll(deltaX: Double, deltaY: Double,
                            scrollPhase: UInt32, momentumPhase: UInt32,
                            isBoundary: Bool, location: CGPoint?) {
        cursor.remember(system.cursorPosition())
        willPost(placingAt: nil)
        remainderX += deltaX
        remainderY += deltaY
        let wholeX = remainderX.rounded(.towardZero)
        let wholeY = remainderY.rounded(.towardZero)
        remainderX -= wholeX
        remainderY -= wholeY
        guard isBoundary || wholeX != 0 || wholeY != 0,
              // The first wheel is the vertical axis, the second the horizontal one.
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(wholeY), wheel2: Int32(wholeX), wheel3: 0)
        else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(scrollPhase))
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentumPhase))
        if let location {
            event.location = location
        }
        post(event)
    }

    private func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.eventMarker)
        system.post(event)
    }
}
