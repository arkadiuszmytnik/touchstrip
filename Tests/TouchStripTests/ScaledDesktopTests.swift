import CoreGraphics
import Testing
@testable import TouchStripKit

@Suite struct ScaledDesktopTests {
    @Test func thePanelOfTheStripGetsADesktopOfThreeQuarters() {
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 2560, height: 720)) == CGSize(width: 1920, height: 540))
    }

    /// What would be left of a smaller mode, macOS does not draw at double density. Asking for
    /// such a desktop was seen to end in error 1001, after which no further display came up.
    @Test func aPanelInAModeTooSmallToEnlargeGetsNone() {
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 1280, height: 360)) == nil)
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 1920, height: 540)) == nil)
        #expect(ScaledDesktop.size(forPanel: .zero) == nil)
    }

    @Test func theSmallestDesktopIsTheOneSeenToWork() {
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 2832, height: 708)) == CGSize(width: 2124, height: 531))
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 2816, height: 704)) == nil)
    }

    @Test func aSizeThatLeavesNoWholePointsGetsNone() {
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 2562, height: 720)) == nil)
        #expect(ScaledDesktop.size(forPanel: CGSize(width: 2560, height: 722)) == nil)
    }

    private static let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private static let size = CGSize(width: 1920, height: 540)

    private func origin(inPlaceOf strip: CGRect, nextTo main: CGRect = ScaledDesktopTests.main) -> CGPoint {
        ScaledDesktop.origin(of: Self.size, inPlaceOf: strip, nextTo: main)
    }

    /// As on the Mac it was tried on: the strip to the left, its lower edge level with that of
    /// the MacBook.
    @Test func toTheLeftItStaysAgainstTheMainDisplayAndKeepsTheSharedEdge() {
        let strip = CGRect(x: -2560, y: 262, width: 2560, height: 720)
        #expect(origin(inPlaceOf: strip) == CGPoint(x: -1920, y: 442))
    }

    @Test func toTheRightItStaysAgainstTheMainDisplay() {
        let strip = CGRect(x: 1512, y: 0, width: 2560, height: 720)
        #expect(origin(inPlaceOf: strip) == CGPoint(x: 1512, y: 0))
    }

    @Test func belowItStaysAgainstTheMainDisplayAndCentredAsItWas() {
        let strip = CGRect(x: -524, y: 982, width: 2560, height: 720)
        #expect(origin(inPlaceOf: strip) == CGPoint(x: -204, y: 982))
    }

    @Test func aboveItStaysAgainstTheMainDisplay() {
        let strip = CGRect(x: -524, y: -720, width: 2560, height: 720)
        #expect(origin(inPlaceOf: strip) == CGPoint(x: -204, y: -540))
    }

    /// Neither edge shared: the middle of the strip stays where it was.
    @Test func besideItWithNoSharedEdgeItKeepsItsCentre() {
        let strip = CGRect(x: -2560, y: 100, width: 2560, height: 720)
        #expect(origin(inPlaceOf: strip) == CGPoint(x: -1920, y: 190))
    }

    /// The strip reaches the main display with its lowest 100 points only. Centred, the smaller
    /// desktop would end 10 points above the main display and touch it nowhere.
    @Test func itKeepsTouchingTheMainDisplayWhereTheStripDid() {
        let strip = CGRect(x: -2560, y: -620, width: 2560, height: 720)
        let origin = origin(inPlaceOf: strip)
        #expect(origin == CGPoint(x: -1920, y: -440))
        #expect(origin.y + Self.size.height - Self.main.minY == 100)
    }

    @Test func aStripThatIsTheMainDisplayKeepsItsOrigin() {
        let strip = CGRect(x: 0, y: 0, width: 2560, height: 720)
        #expect(origin(inPlaceOf: strip, nextTo: strip) == .zero)
    }

    @Test func theDesktopNeverLeavesThePlaceOfTheStrip() {
        let places = [CGRect(x: -2560, y: 262, width: 2560, height: 720), CGRect(x: 1512, y: 500, width: 2560, height: 720),
                      CGRect(x: 100, y: 982, width: 2560, height: 720), CGRect(x: -3000, y: -720, width: 2560, height: 720),
                      CGRect(x: -2560, y: -700, width: 2560, height: 720), CGRect(x: 1512, y: 970, width: 2560, height: 720)]
        for strip in places {
            let desktop = CGRect(origin: origin(inPlaceOf: strip), size: Self.size)
            #expect(strip.contains(desktop), "\(strip) -> \(desktop)")
        }
    }
}
