import AppKit

/// Shows targets, where the injected events actually arrive, and a checklist of the gestures seen
/// so far. It only listens to ordinary mouse events, exactly like any other app.
final class TestView: OverlayView {
    /// Called when the Close button is tapped.
    var onClose: (() -> Void)?

    private enum Gesture: CaseIterable {
        case tap, doubleTap, hold, swipe, drag

        var title: String {
            switch self {
            case .tap: return Text.tap.localized
            case .doubleTap: return Text.doubleTap.localized
            case .hold: return Text.holdThenLift.localized
            case .swipe: return Text.swipe.localized
            case .drag: return Text.holdThenDrag.localized
            }
        }
    }

    private static let targetFractions: [CGPoint] = [
        CGPoint(x: 0.1, y: 0.15), CGPoint(x: 0.9, y: 0.15), CGPoint(x: 0.5, y: 0.5),
        CGPoint(x: 0.1, y: 0.85), CGPoint(x: 0.9, y: 0.85),
    ]
    private static let markLimit = 20
    /// How far a swipe or drag has to go, on a 720 point tall strip, to count as deliberate.
    private static let deliberateDistance: CGFloat = 100
    private var seen: Set<Gesture> = []
    private var marks: [(point: CGPoint, color: NSColor)] = []
    private var dragTrail: [CGPoint] = []
    private var downPoint: CGPoint?
    private var isDragging = false
    private var scrollTotal = CGVector.zero
    private var scrollDistance: CGFloat = 0
    /// What happened last, worded when it is drawn: in the language shown then.
    private var lastEvent: () -> String = { Text.marksShowClicks.localized }

    /// Everything is sized for a 720 point tall strip and scales with the display mode, so that it
    /// keeps its physical size. Fingers need large targets: the Close button is 12 mm tall.
    private var scale: CGFloat { min(bounds.width, bounds.height) / 720 }

    private var targets: [CGPoint] {
        Self.targetFractions.map { CGPoint(x: $0.x * bounds.width, y: $0.y * bounds.height) }
    }

    private var closeRect: CGRect {
        let size = CGSize(width: 260 * scale, height: 88 * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: 24 * scale, width: size.width, height: size.height)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawCloseButton()
        targets.forEach { drawCrosshair(at: $0, color: .white, radius: 24 * scale) }
        marks.forEach { drawCrosshair(at: $0.point, color: $0.color, radius: 10 * scale) }
        drawDragTrail()
        drawChecklist()
        drawText(lastEvent(), centeredAt: CGPoint(x: bounds.midX, y: bounds.height * 0.74), size: 22 * scale)
        drawText(Text.scrolled.localized(Int(scrollTotal.dx), Int(scrollTotal.dy)),
                 centeredAt: CGPoint(x: bounds.midX, y: bounds.height * 0.84), color: .lightGray, size: 20 * scale)
    }

    private func drawCloseButton() {
        NSColor(white: 0.22, alpha: 1).setFill()
        NSBezierPath(roundedRect: closeRect, xRadius: 16 * scale, yRadius: 16 * scale).fill()
        drawText(Text.close.localized, centeredAt: CGPoint(x: closeRect.midX, y: closeRect.midY), size: 30 * scale)
    }

    private func drawDragTrail() {
        guard let first = dragTrail.first, dragTrail.count > 1 else { return }
        let path = NSBezierPath()
        path.move(to: first)
        dragTrail.dropFirst().forEach { path.line(to: $0) }
        path.lineWidth = 3 * scale
        NSColor.systemYellow.setStroke()
        path.stroke()
    }

    /// A heading and under it one line for each gesture: its mark and its name, see
    /// `ChecklistLayout`. Laid out anew whenever it is drawn, for the language shown then.
    private func drawChecklist() {
        let size = 22 * scale
        let headings = (open: Text.tryEachGesture.localized, complete: Text.allOfThemWork.localized)
        let marks = (open: "\u{25CB}", seen: "\u{2713}")
        let layout = ChecklistLayout(
            titleWidths: ([headings.open, headings.complete] + Gesture.allCases.map(\.title))
                .map { textWidth($0, size: size) },
            markWidth: max(textWidth(marks.open, size: size), textWidth(marks.seen, size: size)),
            gap: textWidth(" ", size: size), centre: bounds.width * 0.3, isRightToLeft: Text.isRightToLeft,
            limits: Self.textLimits(in: bounds.width, size: size))
        func drawTitle(_ title: String, y: CGFloat, color: NSColor) {
            drawText(title, leftEdge: layout.titleLeft(width: textWidth(title, size: size)), midY: y,
                     color: color, size: size)
        }

        var y = bounds.height * 0.3
        let isComplete = seen.count == Gesture.allCases.count
        drawTitle(isComplete ? headings.complete : headings.open, y: y, color: isComplete ? .systemGreen : .white)
        for gesture in Gesture.allCases {
            y += 42 * scale
            let isSeen = seen.contains(gesture)
            let color: NSColor = isSeen ? .systemGreen : .gray
            drawText(isSeen ? marks.seen : marks.open, centeredAt: CGPoint(x: layout.markCentre, y: y),
                     color: color, size: size)
            drawTitle(gesture.title, y: y, color: color)
        }
    }

    // MARK: Events

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        downPoint = point
        dragTrail = [point]
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        isDragging = true
        dragTrail.append(point)
        if let start = dragTrail.first, distance(start, point) >= Self.deliberateDistance * scale {
            seen.insert(.drag)
        }
        lastEvent = { Text.drag.localized }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            downPoint = nil
            needsDisplay = true
        }
        guard !isDragging, let point = downPoint else { return }
        if closeRect.contains(point) {
            // Not from inside the event: closing releases the window that is delivering it.
            DispatchQueue.main.async { [onClose] in onClose?() }
            return
        }
        let isDouble = event.clickCount >= 2
        seen.insert(isDouble ? .doubleTap : .tap)
        record(point, isDouble ? .doubleClick : .click, color: .systemGreen)
    }

    override func rightMouseDown(with event: NSEvent) {
        seen.insert(.hold)
        record(convert(event.locationInWindow, from: nil), .rightClick, color: .systemOrange)
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        scrollTotal.dx += event.scrollingDeltaX
        scrollTotal.dy += event.scrollingDeltaY
        scrollDistance += hypot(event.scrollingDeltaX, event.scrollingDeltaY)
        if scrollDistance >= Self.deliberateDistance * scale {
            seen.insert(.swipe)
        }
        lastEvent = { Text.scroll.localized }
        needsDisplay = true
    }

    private func record(_ point: CGPoint, _ name: Text, color: NSColor) {
        marks = Array((marks + [(point, color)]).suffix(Self.markLimit))
        dragTrail = []
        // The offset is only meaningful for a tap that was evidently aimed at a target.
        let nearest = targets.min { distance($0, point) < distance($1, point) }
        let aimedAt = nearest.flatMap { distance($0, point) < 80 * scale ? $0 : nil }
        lastEvent = {
            let event = Text.eventAt.localized(name.localized, Int(point.x), Int(point.y))
            guard let aimedAt else { return event }
            return event + Text.offTarget.localized(Double(point.x - aimedAt.x), Double(point.y - aimedAt.y))
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
