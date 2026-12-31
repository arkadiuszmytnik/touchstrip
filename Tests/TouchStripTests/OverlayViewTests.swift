import AppKit
import Testing
@testable import TouchStrip

/// What the overlays draw, read back from a picture of the view.
@MainActor
@Suite struct OverlayViewTests {
    /// Draws one text around its middle, as the calibration screen does with its prompt.
    private final class Line: OverlayView {
        var text = ""

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            drawText(text, centeredAt: CGPoint(x: bounds.midX, y: bounds.midY))
        }
    }

    /// Where a view `width` wide has drawn anything but black, in points from its top left.
    private func ink(of text: String, width: CGFloat) throws -> CGRect {
        let view = Line(frame: NSRect(x: 0, y: 0, width: width, height: 400))
        view.text = text
        let picture = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        let data = try #require(picture.bitmapData)
        let scale = CGFloat(picture.pixelsWide) / width
        var columns: ClosedRange<Int>?
        var rows: ClosedRange<Int>?
        for y in 0..<picture.pixelsHigh {
            for x in 0..<picture.pixelsWide {
                let pixel = y * picture.bytesPerRow + x * picture.samplesPerPixel
                guard Int(data[pixel]) + Int(data[pixel + 1]) + Int(data[pixel + 2]) > 60 else { continue }
                columns = min(columns?.lowerBound ?? x, x)...max(columns?.upperBound ?? x, x)
                rows = min(rows?.lowerBound ?? y, y)...max(rows?.upperBound ?? y, y)
            }
        }
        let inked = try #require(columns.flatMap { columns in rows.map { (columns, $0) } }, "nothing was drawn")
        return CGRect(x: CGFloat(inked.0.lowerBound) / scale, y: CGFloat(inked.1.lowerBound) / scale,
                      width: CGFloat(inked.0.count) / scale, height: CGFloat(inked.1.count) / scale)
    }

    @Test func aTextThatFitsIsOneLineAroundItsPoint() throws {
        let ink = try ink(of: "Target 2 of 5", width: 720)
        #expect(ink.height < 30)
        #expect(abs(ink.midX - 360) < 4)
        #expect(abs(ink.midY - 200) < 8)
    }

    /// The strip turned upright is 720 points wide, and the prompts of the longer translations are
    /// well over 1000. Drawn on one line they would lose both ends.
    @Test func aTextTooWideForTheViewIsWrappedInsideIt() throws {
        let prompt = "Die Tipper haben nicht gut genug zusammengepasst. Beginne noch einmal mit dem ersten Kreuz."
        let ink = try ink(of: prompt, width: 720)
        #expect(ink.minX >= 20)
        #expect(ink.maxX <= 700)
        #expect(ink.height > 40)
        #expect(abs(ink.midY - 200) < 12)
        // The same sentence fits one line of the long side and is left alone there.
        #expect(try self.ink(of: prompt, width: 2560).height < 30)
    }

    @Test func textsKeepAMarginOfALineHeight() {
        #expect(OverlayView.textLimits(in: 720, size: 22) == 22...698)
        // A view too narrow for two margins still gets limits that make sense.
        #expect(OverlayView.textLimits(in: 30, size: 22) == 15...15)
        #expect(OverlayView.textLimits(in: 0, size: 22) == 0...0)
    }
}
