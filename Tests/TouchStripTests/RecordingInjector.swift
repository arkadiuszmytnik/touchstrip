import CoreGraphics
import TouchStripKit
@testable import TouchStrip

/// Stands in for `EventInjector` and only notes what was asked of it.
final class RecordingInjector: EventInjecting {
    enum Call: Equatable {
        case beginGesture
        case click(CGPoint, count: Int)
        case rightClick(CGPoint)
        case dragBegan(CGPoint)
        case dragMoved(CGPoint)
        case dragEnded(CGPoint)
        case scrollBegan(CGPoint)
        case scroll(deltaX: Double, deltaY: Double, ScrollPhase)
        case momentum(deltaX: Double, deltaY: Double, MomentumPhase)
        case finish
        case revealIfMoved
        case reveal

        /// The call without its arguments, for tests that only care about the sequence.
        var name: String {
            switch self {
            case .beginGesture: return "beginGesture"
            case .click: return "click"
            case .rightClick: return "rightClick"
            case .dragBegan: return "dragBegan"
            case .dragMoved: return "dragMoved"
            case .dragEnded: return "dragEnded"
            case .scrollBegan: return "scrollBegan"
            case let .scroll(_, _, phase): return "scroll \(phase)"
            case let .momentum(_, _, phase): return "momentum \(phase)"
            case .finish: return "finish"
            case .revealIfMoved: return "revealIfMoved"
            case .reveal: return "reveal"
            }
        }
    }

    var records: [Call] = []
    var calls: [String] { records.map(\.name) }
    var restoresCursor = true
    var hidesCursor = true
    var isPointerUntouched = true
    /// What a test says the cursor is. `revealCursor()` shows it, as the real one does.
    var isCursorHidden = false
    /// Whether the next look at a hidden cursor finds it moved by the user.
    var findsCursorMoved = false

    func beginGesture() { records.append(.beginGesture) }
    func click(at point: CGPoint, count: Int) { records.append(.click(point, count: count)) }
    func rightClick(at point: CGPoint) { records.append(.rightClick(point)) }
    func dragBegan(at point: CGPoint) { records.append(.dragBegan(point)) }
    func dragMoved(to point: CGPoint) { records.append(.dragMoved(point)) }
    func dragEnded(at point: CGPoint) { records.append(.dragEnded(point)) }
    func scrollBegan(at point: CGPoint) { records.append(.scrollBegan(point)) }
    func scroll(deltaX: Double, deltaY: Double, phase: ScrollPhase) {
        records.append(.scroll(deltaX: deltaX, deltaY: deltaY, phase))
    }
    func momentumScroll(deltaX: Double, deltaY: Double, phase: MomentumPhase) {
        records.append(.momentum(deltaX: deltaX, deltaY: deltaY, phase))
    }
    func finishInteraction() { records.append(.finish) }
    func revealCursorIfMoved() {
        records.append(.revealIfMoved)
        if findsCursorMoved { isCursorHidden = false }
    }
    func revealCursor() {
        records.append(.reveal)
        isCursorHidden = false
    }
}
