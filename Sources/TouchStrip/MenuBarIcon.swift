import AppKit

/// The picture in the menu bar: a hand in front of the wide strip display, its finger on the screen.
///
/// It is drawn here rather than loaded from a file, so the bare binary shows it as well as the app
/// bundle. It shows the display itself and no logo of its maker.
enum MenuBarIcon {
    static let size = NSSize(width: 30, height: 18)

    /// The display, the main shape, exactly in the middle of the picture: 4 points free above
    /// and below. Its outline is one point wide and lies on whole points, which keeps it sharp on
    /// the strip itself, where a point is a single pixel. 29 by 9 is close to the real panel.
    private static let strip = NSRect(x: 0.5, y: 4.5, width: 29, height: 9)
    private static let cornerRadius: CGFloat = 2
    private static let hand = "hand.tap"
    private static let handPointSize: CGFloat = 10
    /// Puts the fingertip and its tap marks on the middle of the screen. The wrist reaches a
    /// little below the display, which is what makes it a hand in front of a screen.
    private static let handOrigin = NSPoint(x: 11, y: 0)
    /// How far around the hand the outline of the display is cleared.
    private static let clearance: CGFloat = 1

    static func make() -> NSImage {
        let image = NSImage(size: size)
        // One bitmap per display density. Drawing once into bitmaps of our own keeps the clearing
        // around the hand away from whatever lies behind the menu bar.
        let bitmaps = [1, 2, 3].compactMap(bitmap)
        guard !bitmaps.isEmpty else { return symbol(hand) ?? image }
        bitmaps.forEach(image.addRepresentation)
        image.isTemplate = true
        image.accessibilityDescription = "TouchStrip"
        return image
    }

    private static func bitmap(scale: Int) -> NSBitmapImageRep? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        bitmap.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    private static func draw() {
        NSColor.black.set()
        let outline = NSBezierPath(roundedRect: strip, xRadius: cornerRadius, yRadius: cornerRadius)
        outline.lineWidth = 1
        outline.stroke()

        guard let hand = symbol(hand) else { return }
        let frame = NSRect(origin: handOrigin, size: hand.size)
        // The hand is an outline. Its filled twin clears the display behind it and a little around
        // it, so that the outline of the display does not show through the hand or touch it.
        if let solid = symbol(Self.hand + ".fill") {
            let directions = 16
            for step in 0..<directions {
                let angle = CGFloat(step) / CGFloat(directions) * 2 * .pi
                solid.draw(in: frame.offsetBy(dx: cos(angle) * clearance, dy: sin(angle) * clearance),
                           from: .zero, operation: .destinationOut, fraction: 1)
            }
            solid.draw(in: frame, from: .zero, operation: .destinationOut, fraction: 1)
        }
        hand.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1)
    }

    private static func symbol(_ name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: handPointSize, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }
}
