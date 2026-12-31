import CoreGraphics
import TouchStripKit

/// What `ActionPerformer` needs from the injector, so that its sequencing can be tested
/// without posting events.
protocol EventInjecting: AnyObject {
    var restoresCursor: Bool { get set }
    var hidesCursor: Bool { get set }
    var isPointerUntouched: Bool { get }
    var isCursorHidden: Bool { get }
    func revealCursorIfMoved()
    func revealCursor()
    func beginGesture()
    func click(at point: CGPoint, count: Int)
    func rightClick(at point: CGPoint)
    func dragBegan(at point: CGPoint)
    func dragMoved(to point: CGPoint)
    func dragEnded(at point: CGPoint)
    func scrollBegan(at point: CGPoint)
    func scroll(deltaX: Double, deltaY: Double, phase: ScrollPhase)
    func momentumScroll(deltaX: Double, deltaY: Double, phase: MomentumPhase)
    func finishInteraction()
}

extension EventInjector: EventInjecting {}
