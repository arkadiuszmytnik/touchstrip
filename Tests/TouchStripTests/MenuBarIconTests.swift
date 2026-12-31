import AppKit
import Testing
@testable import TouchStrip

@Suite struct MenuBarIconTests {
    /// The picture as the strip shows it, where a point is one pixel.
    private let pixels = MenuBarIcon.make().representations
        .compactMap { $0 as? NSBitmapImageRep }
        .first { $0.pixelsWide == 30 }

    /// How opaque the pixel is that lies `x` points from the left and `y` points from the bottom.
    private func opacity(x: Int, y: Int) -> CGFloat {
        pixels?.colorAt(x: x, y: 17 - y)?.alphaComponent ?? -1
    }

    @Test func isATemplateThatFitsTheMenuBar() {
        let icon = MenuBarIcon.make()
        #expect(icon.isTemplate)
        #expect(icon.size == NSSize(width: 30, height: 18))
    }

    @Test func outlinesTheStripAroundAnEmptyScreen() {
        #expect(opacity(x: 0, y: 9) > 0.9)
        #expect(opacity(x: 29, y: 9) > 0.9)
        #expect(opacity(x: 4, y: 13) > 0.9)
        #expect(opacity(x: 4, y: 4) > 0.9)
        #expect(opacity(x: 4, y: 9) == 0)
    }

    /// The strip is the main shape, so it sits exactly in the middle of the picture: the menu bar
    /// centres the picture, and with it the strip.
    @Test func putsTheStripInTheMiddle() {
        let rows = (0..<18).filter { y in opacity(x: 4, y: y) > 0.9 }
        #expect(rows == [4, 13])
        let columns = (0..<30).filter { x in opacity(x: x, y: 9) > 0.9 }
        #expect(columns.first == 0)
        #expect(columns.last == 29)
    }

    @Test func putsTheFingertipInTheMiddleOfTheScreen() {
        #expect((13...16).contains { x in (7...11).contains { y in opacity(x: x, y: y) > 0.5 } })
    }

    @Test func putsTheHandInFrontOfTheLowerEdge() {
        // Below the strip there is only the hand, and the edge is cleared where the hand crosses it.
        let columnsBelow = (0..<30).map { x in (0..<4).contains { y in opacity(x: x, y: y) > 0.5 } }
        #expect(columnsBelow[2] == false)
        #expect(columnsBelow[27] == false)
        #expect(columnsBelow[12...22].contains(true))
        #expect((10...24).contains { x in opacity(x: x, y: 4) < 0.1 })
    }
}
