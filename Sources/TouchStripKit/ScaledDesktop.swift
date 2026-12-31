import CoreGraphics

/// The arithmetic of showing the desktop of the strip enlarged: how large that desktop is, and
/// where it goes among the other displays.
///
/// macOS has no setting that enlarges what an external display of this kind shows. What it does
/// offer is a desktop drawn at double density and scaled down to the pixels of the panel. A desktop
/// of three quarters of the pixels each way, drawn at twice that, comes down by the same factor of
/// one and a half that the scaled resolutions of macOS itself use, and shows everything a third
/// larger.
public enum ScaledDesktop {
    /// macOS draws a desktop at double density only from about this short side up. Measured on
    /// macOS 27.2: 1888 by 531 points was drawn that way. 1707 by 480, 1600 by 450 and 1280 by
    /// 360 were not, and asking for 1280 by 360 ended in error 1001.
    static let smallestShortSide: CGFloat = 531

    /// The size in points of the enlarged desktop for a panel of that many pixels. Nil where that
    /// is no whole number of points, or less than macOS draws at double density: a panel in a
    /// smaller mode than its own is left as it is.
    public static func size(forPanel pixels: CGSize) -> CGSize? {
        let size = CGSize(width: pixels.width * 3 / 4, height: pixels.height * 3 / 4)
        guard size.width == size.width.rounded(), size.height == size.height.rounded(),
              min(size.width, size.height) >= smallestShortSide else { return nil }
        return size
    }

    /// Where the enlarged desktop goes, in global display coordinates: inside the place the strip
    /// had, against the main display the way the strip was, so that the pointer crosses between
    /// the two where it did before.
    public static func origin(of size: CGSize, inPlaceOf strip: CGRect, nextTo main: CGRect) -> CGPoint {
        CGPoint(x: start(of: size.width, within: strip.minX...strip.maxX, nextTo: main.minX...main.maxX),
                y: start(of: size.height, within: strip.minY...strip.maxY, nextTo: main.minY...main.maxY))
    }

    /// One axis of `origin`. A strip that lies before or after the main display on this axis keeps
    /// the side that faces it. One that lies beside it keeps an edge it shares with it, or else
    /// its centre, and as much of the stretch along which the two touch as its new length allows.
    static func start(of length: CGFloat, within strip: ClosedRange<CGFloat>,
                      nextTo main: ClosedRange<CGFloat>) -> CGFloat {
        let latest = max(strip.lowerBound, strip.upperBound - length)
        if strip.upperBound <= main.lowerBound { return latest }
        if strip.lowerBound >= main.upperBound { return strip.lowerBound }

        let wanted: CGFloat
        if strip.lowerBound == main.lowerBound {
            wanted = strip.lowerBound
        } else if strip.upperBound == main.upperBound {
            wanted = latest
        } else {
            wanted = ((strip.lowerBound + latest) / 2).rounded()
        }
        let shared = min(strip.upperBound, main.upperBound) - max(strip.lowerBound, main.lowerBound)
        let kept = min(length, shared)
        let earliestTouching = max(strip.lowerBound, main.lowerBound + kept - length)
        let latestTouching = min(latest, main.upperBound - kept)
        guard earliestTouching <= latestTouching else { return wanted }
        return min(max(wanted, earliestTouching), latestTouching)
    }
}
