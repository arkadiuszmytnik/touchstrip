import CoreGraphics
import Foundation

/// Decides when the cursor is out of sight: from the first event a gesture posts until the
/// interaction ends, and beyond that for as long as the cursor stays where the finger left it.
/// The user moving the mouse brings it back. Positions and times are passed in, so this is plain
/// logic.
struct CursorCloak {
    enum Change: Equatable {
        case hide
        case show
    }

    /// How far the cursor may be from where it was put and still count as untouched by the user.
    private static let tolerance: CGFloat = 2
    /// Posting is asynchronous: for this long after an event that places the cursor it may not
    /// have arrived there, and must not be taken for moved by the user. An event that leaves
    /// the cursor where it is, such as a scroll, gives nothing to wait for.
    static let settleTime: TimeInterval = 0.05

    private(set) var isHidden = false
    /// Where the injector last put the cursor.
    private var anchor: CGPoint?
    /// When it last did so.
    private var lastPlacement: TimeInterval?
    /// The user took the mouse during this gesture, which then goes on with the cursor in sight.
    private var hasYielded = false

    /// A finger has landed.
    mutating func gestureBegan() {
        hasYielded = false
    }

    /// Call before an event is posted. `point` is where the event puts the cursor, nil for one
    /// that leaves it where it is.
    mutating func willPost(placingAt point: CGPoint?, isEnabled: Bool, time: TimeInterval) -> Change? {
        if let point {
            anchor = point
            lastPlacement = time
        }
        guard isEnabled, !hasYielded, !isHidden else { return nil }
        isHidden = true
        return .hide
    }

    /// The interaction has ended. Restored to where the interaction found it, or taken elsewhere
    /// by the user, the cursor is shown. Left under the finger it stays hidden.
    mutating func interactionEnded(wasRestored: Bool, wasMovedByUser: Bool) -> Change? {
        guard wasRestored || wasMovedByUser else { return nil }
        return reveal()
    }

    /// Call now and then while the cursor is hidden: away from where it was put, the user has
    /// moved it, and it is shown for the rest of the gesture.
    mutating func check(current: CGPoint?, time: TimeInterval) -> Change? {
        guard isHidden, let anchor, let current else { return nil }
        if let lastPlacement, time - lastPlacement < Self.settleTime { return nil }
        guard hypot(current.x - anchor.x, current.y - anchor.y) > Self.tolerance else { return nil }
        hasYielded = true
        return reveal()
    }

    /// Shows the cursor if it is hidden.
    mutating func reveal() -> Change? {
        guard isHidden else { return nil }
        isHidden = false
        return .show
    }
}

/// Hides and shows the cursor on behalf of an app that is not in front.
///
/// macOS lets only the frontmost app hide the cursor. The connection of an app to the window
/// server can be given the right to do it from the background, through a property that has no
/// public name, the way screen recorders and remote desktops do it. Where the functions for that
/// are missing, or the window server refuses, the cursor is left alone.
enum CursorVisibility {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    /// Whether this process can hide the cursor while another app is in front. Asking is what
    /// requests the right, once.
    static let isAvailable: Bool = {
        let symbols = dlopen(nil, RTLD_NOW)
        guard let connection = dlsym(symbols, "_CGSDefaultConnection"),
              let setProperty = dlsym(symbols, "CGSSetConnectionProperty") else { return false }
        let id = unsafeBitCast(connection, to: Connection.self)()
        return unsafeBitCast(setProperty, to: SetProperty.self)(
            id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    }()

    static func apply(_ change: CursorCloak.Change) {
        // The window server counts: every hide needs its show, which `CursorCloak` sees to.
        switch change {
        case .hide: CGDisplayHideCursor(CGMainDisplayID())
        case .show: CGDisplayShowCursor(CGMainDisplayID())
        }
    }
}
