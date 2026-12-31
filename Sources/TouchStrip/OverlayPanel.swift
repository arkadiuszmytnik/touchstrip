import AppKit

/// A borderless panel that covers a whole screen, menu bar and Dock included.
final class OverlayPanel: NSPanel {
    /// Called when the user presses Escape.
    var onCancel: (() -> Void)?

    init(screen: NSScreen, content: NSView) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        content.frame = NSRect(origin: .zero, size: screen.frame.size)
        contentView = content
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    /// AppKit would otherwise push the panel below the menu bar and shift every coordinate.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Base of the overlay contents: black, with a top-left origin like the global display coordinates.
class OverlayView: NSView {
    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }

    func drawCrosshair(at point: CGPoint, color: NSColor, radius: CGFloat = 18) {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: point.x - radius, y: point.y))
        path.line(to: CGPoint(x: point.x + radius, y: point.y))
        path.move(to: CGPoint(x: point.x, y: point.y - radius))
        path.line(to: CGPoint(x: point.x, y: point.y + radius))
        path.lineWidth = 2
        color.setStroke()
        path.stroke()
    }

    /// The default size is readable at arm's length on the strip, where a point is 0.14 mm.
    ///
    /// A text too wide for the view is wrapped and centred across it: on a strip turned upright a
    /// sentence that fits one line of the long side does not fit the short one.
    func drawText(_ text: String, centeredAt point: CGPoint, color: NSColor = .white, size: CGFloat = 22) {
        let width = textWidth(text, size: size)
        let limits = Self.textLimits(in: bounds.width, size: size)
        let room = limits.upperBound - limits.lowerBound
        guard width > room, room > 0 else {
            drawText(text, leftEdge: point.x - width / 2, midY: point.y, color: color, size: size)
            return
        }
        var attributes = Self.attributes(color: color, size: size)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        attributes[.paragraphStyle] = style
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin]
        let height = text.boundingRect(with: CGSize(width: room, height: .greatestFiniteMagnitude),
                                       options: options, attributes: attributes).height
        text.draw(with: CGRect(x: limits.lowerBound, y: point.y - height / 2, width: room, height: height),
                  options: options, attributes: attributes)
    }

    /// The left and right edge that texts of a size keep between in a view `width` wide: a
    /// margin of about one line height on either side.
    static func textLimits(in width: CGFloat, size: CGFloat) -> ClosedRange<CGFloat> {
        let margin = min(size, width / 2)
        return margin...(width - margin)
    }

    /// Draws a text from its left edge, for lines that share one. Measured and not counted in
    /// characters: a script without a fixed-width face is drawn in another one.
    func drawText(_ text: String, leftEdge: CGFloat, midY: CGFloat, color: NSColor = .white, size: CGFloat = 22) {
        let attributes = Self.attributes(color: color, size: size)
        let height = text.size(withAttributes: attributes).height
        text.draw(at: CGPoint(x: leftEdge, y: midY - height / 2), withAttributes: attributes)
    }

    func textWidth(_ text: String, size: CGFloat = 22) -> CGFloat {
        text.size(withAttributes: Self.attributes(color: .white, size: size)).width
    }

    private static func attributes(color: NSColor, size: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular), .foregroundColor: color]
    }
}
