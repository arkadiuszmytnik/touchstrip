import AppKit
import TouchStripKit

/// Records the injected events that reach a window, in global display coordinates.
/// Events of real input devices are ignored, so a mouse moved during the test does not disturb it.
final class RecordingView: OverlayView {
    struct Record {
        var type: NSEvent.EventType
        var location: CGPoint
        var clickCount = 0
        var scroll = CGVector.zero
    }

    private let displayOrigin: CGPoint
    private(set) var records: [Record] = []

    init(displayOrigin: CGPoint) {
        self.displayOrigin = displayOrigin
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("This view is only created in code.")
    }

    func clear() {
        records = []
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawText(Text.selfTestRunning.localized,
                 centeredAt: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    override func mouseDown(with event: NSEvent) { record(event) }
    override func mouseUp(with event: NSEvent) { record(event) }
    override func mouseDragged(with event: NSEvent) { record(event) }
    override func rightMouseDown(with event: NSEvent) { record(event) }
    override func rightMouseUp(with event: NSEvent) { record(event) }
    override func scrollWheel(with event: NSEvent) { record(event) }

    private func record(_ event: NSEvent) {
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) == EventInjector.eventMarker else { return }
        let local = convert(event.locationInWindow, from: nil)
        var record = Record(type: event.type,
                            location: CGPoint(x: displayOrigin.x + local.x, y: displayOrigin.y + local.y))
        if event.type == .scrollWheel {
            record.scroll = CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        } else {
            record.clickCount = event.clickCount
        }
        records.append(record)
    }
}
