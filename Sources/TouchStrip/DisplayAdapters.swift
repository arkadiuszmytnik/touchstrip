import AppKit
import TouchStripCore
import TouchStripKit

// Translations between what Kit reports about a display and what Core and AppKit need.
// They live here because Core and Kit do not know about each other.

extension DisplayGeometry {
    /// Only the unrotated case has been verified on hardware, see docs/design.md section 6.
    init(_ display: DisplayInfo) {
        self.init(bounds: display.bounds,
                  rotation: DisplayRotation(displayRotationDegrees: display.rotationDegrees))
    }
}

extension GestureConfig {
    /// Finger jitter and aim are physical distances, so the distances are fixed in millimetres and
    /// converted to points of the current display mode.
    static func forDisplay(bounds: CGRect) -> GestureConfig {
        // The long side of the display is the panel width, whichever way the picture is rotated.
        let pointsPerMM = max(bounds.width, bounds.height) / Hardware.panelSizeMM.width
        var config = GestureConfig()
        config.moveThreshold = 2 * pointsPerMM
        config.holdSlop = 1 * pointsPerMM
        config.doubleTapDistance = 6 * pointsPerMM
        return config
    }
}

extension NSScreen {
    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
    }
}

extension Timer {
    /// A main thread timer that also fires while a menu is open or a window is being dragged.
    @MainActor
    static func onMain(every interval: TimeInterval, repeats: Bool,
                       _ action: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats) { _ in
            MainActor.assumeIsolated { action() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
