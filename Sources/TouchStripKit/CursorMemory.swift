import CoreGraphics

/// Remembers where an interaction found the cursor and where the injector last put it, to tell
/// whether the cursor may be moved back. The current position is passed in, so this is plain logic.
struct CursorMemory {
    /// How far the cursor may be from where it was left and still count as untouched by the user.
    private static let tolerance: CGFloat = 2

    private var saved: CGPoint?
    private var placed: CGPoint?

    /// Where the injector last put the pointer during this interaction.
    var lastPlaced: CGPoint? { placed }

    /// Call before posting an event. Only the first call of an interaction has an effect.
    mutating func remember(_ current: CGPoint?) {
        if saved == nil {
            saved = current
        }
    }

    /// Call after posting an event that moves the pointer.
    mutating func place(at point: CGPoint) {
        placed = point
    }

    /// Whether the pointer is no longer where the injector put it.
    func userMovedPointer(current: CGPoint?) -> Bool {
        guard let placed, let current else { return false }
        return hypot(current.x - placed.x, current.y - placed.y) > Self.tolerance
    }

    /// An interaction can go on into a new gesture. If the user has moved the mouse in between,
    /// the position to return to is the new one.
    ///
    /// Call it once per gesture and never between consecutive posts: posting is asynchronous,
    /// so the pointer may not have arrived yet.
    mutating func beginGesture(current: CGPoint?) {
        if userMovedPointer(current: current) {
            saved = current
        }
    }

    /// Ends the interaction and returns where to put the cursor, or `nil` to leave it alone.
    mutating func finish(current: CGPoint?) -> CGPoint? {
        defer {
            saved = nil
            placed = nil
        }
        guard placed != nil, current != nil, !userMovedPointer(current: current) else { return nil }
        return saved
    }
}
