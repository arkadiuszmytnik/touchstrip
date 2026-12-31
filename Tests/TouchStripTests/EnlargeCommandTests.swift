import CoreGraphics
import Testing
import TouchStripKit
@testable import TouchStrip

@Suite struct EnlargeCommandTests {
    @Test func withoutAWordItStaysForTheDefault() {
        #expect(EnlargeCommand.seconds(from: []) == EnlargeCommand.defaultSeconds)
    }

    @Test(arguments: [("1", 1.0), ("20", 20), ("600", 600)])
    func takesAWholeNumberOfSeconds(word: String, seconds: Double) {
        #expect(EnlargeCommand.seconds(from: [word]) == seconds)
    }

    @Test(arguments: [["0"], ["601"], ["-5"], ["2.5"], ["soon"], [""], ["5", "6"]])
    func refusesAnythingElse(words: [String]) {
        #expect(EnlargeCommand.seconds(from: words) == nil)
    }

    private func strip(desktop: CGDirectDisplayID? = nil, size: CGSize = CGSize(width: 2560, height: 720),
                       rotation: Double = 0, pixels: CGSize = CGSize(width: 2560, height: 720)) -> DisplayInfo {
        DisplayInfo(id: 5, desktopID: desktop, bounds: CGRect(origin: CGPoint(x: -2560, y: 262), size: size),
                    rotationDegrees: rotation, pixelSize: pixels)
    }

    @Test func aStripInItsOwnModeCanBeEnlarged() {
        #expect(EnlargeCommand.reasonToLeave(strip()) == nil)
    }

    /// A bug report has to say which of them it was.
    @Test func saysWhyAStripIsLeftAsItIs() {
        #expect(EnlargeCommand.reasonToLeave(strip(desktop: 21))?.contains("another display") == true)
        #expect(EnlargeCommand.reasonToLeave(strip(rotation: 90))?.contains("rotated") == true)
        let low = EnlargeCommand.reasonToLeave(strip(size: CGSize(width: 1920, height: 1080),
                                                     pixels: CGSize(width: 1920, height: 1080)))
        #expect(low?.contains("1920 x 1080 points and 1920 x 1080 pixels") == true)
        #expect(low?.contains("2560 x 720") == true)
        let dense = EnlargeCommand.reasonToLeave(strip(size: CGSize(width: 1280, height: 360)))
        #expect(dense?.contains("1280 x 360 points and 2560 x 720 pixels") == true)
    }

    @Test func describesTheStripWithAndWithoutTheEnlargedDesktop() {
        let alone = DisplayInfo(id: 5, bounds: CGRect(x: -2560, y: 262, width: 2560, height: 720),
                                rotationDegrees: 0, pixelSize: CGSize(width: 2560, height: 720))
        #expect(EnlargeCommand.line("Before", alone)
            == "Before: desktop 2560 x 720 at -2560, 262 on a panel of 2560 x 720 px")

        let enlarged = DisplayInfo(id: 5, desktopID: 21, bounds: CGRect(x: -1920, y: 442, width: 1920, height: 540),
                                   rotationDegrees: 0, pixelSize: CGSize(width: 2560, height: 720))
        #expect(EnlargeCommand.line("Enlarged", enlarged)
            == "Enlarged: desktop 1920 x 540 at -1920, 442 on a panel of 2560 x 720 px, through display 21")
    }
}
