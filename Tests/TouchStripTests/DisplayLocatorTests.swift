import CoreGraphics
import Testing
@testable import TouchStripKit

@Suite struct DisplayLocatorTests {
    @Test func aDisplayThatMirrorsNothingShowsItsOwnDesktop() {
        #expect(DisplayLocator.desktop(of: 5, mirrored: kCGNullDirectDisplay) == 5)
        let info = DisplayInfo(id: 5, bounds: .zero, rotationDegrees: 0, pixelSize: .zero)
        #expect(info.desktopID == 5)
        #expect(!info.isMirroring)
    }

    /// A panel that mirrors another display shows that display's desktop, which may have another
    /// size than the panel's own mode. Touches have to land in it.
    @Test func aMirroringDisplayShowsTheDesktopOfTheOther() {
        #expect(DisplayLocator.desktop(of: 5, mirrored: 6) == 6)
        let info = DisplayInfo(id: 5, desktopID: 6, bounds: .zero, rotationDegrees: 0, pixelSize: .zero)
        #expect(info.desktopID == 6)
        #expect(info.isMirroring)
    }

    /// As measured on the strip: mirroring a display of 1920 by 540 points, it went on reporting
    /// bounds of its own mode, 2560 by 720. A touch has to land in the 1920 by 540.
    @Test func aMirroringDisplayTakesTheBoundsOfTheDesktopItShows() {
        let own = CGRect(x: -1920, y: 442, width: 2560, height: 720)
        let shown = CGRect(x: -1920, y: 442, width: 1920, height: 540)
        let info = DisplayLocator.info(for: 5, mirrored: { $0 == 5 ? 6 : kCGNullDirectDisplay },
                                       bounds: { $0 == 6 ? shown : own })
        #expect(info.id == 5)
        #expect(info.desktopID == 6)
        #expect(info.bounds == shown)

        let alone = DisplayLocator.info(for: 5, mirrored: { _ in kCGNullDirectDisplay }, bounds: { _ in own })
        #expect(alone.desktopID == 5)
        #expect(alone.bounds == own)
    }

    /// On whatever displays this Mac has, mirrored or not.
    @Test func theBoundsAreThoseOfTheDesktopShown() {
        for display in DisplayLocator.allDisplays() {
            #expect(display.bounds == CGDisplayBounds(display.desktopID))
            #expect(display.desktopID == DisplayLocator.desktop(of: display.id, mirrored: CGDisplayMirrorsDisplay(display.id)))
        }
    }
}
