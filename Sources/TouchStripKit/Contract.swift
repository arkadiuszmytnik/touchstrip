// Public value types of TouchStripKit.
// This file is the contract with the app target: change it only together with docs/design.md.

import CoreGraphics
import Foundation

/// USB and EDID identifiers of the supported hardware.
public enum Hardware {
    /// Touch controller (manufacturer string "wch.cn"), a separate USB device inside the panel.
    public static let touchVendorID = 0x27C0
    public static let touchProductID = 0x0859
    /// EDID identifiers the panel reports over USB-C DisplayPort.
    public static let displayVendorID: UInt32 = 0x0E58
    public static let displayModelID: UInt32 = 0xED00
    /// Active area of the 14.5 inch 32:9 panel in millimetres. The EDID value (340 x 200) is wrong.
    public static let panelSizeMM = CGSize(width: 353.6, height: 99.5)
    public static let panelRefreshRate = 60.0
    /// The mode of the panel itself, a point for every pixel. macOS lists others for it too.
    public static let panelPixelSize = CGSize(width: 2560, height: 720)

    /// The display made in software for the enlarged desktop, see `DisplayScaler`. macOS knows a
    /// display by these numbers, so they stay what they are: wallpaper and widgets are kept under
    /// them. The vendor is "TS" in ASCII, chosen so as not to be taken for the strip or for the
    /// display of the Mac. Whether a maker of displays holds that number was not looked up.
    public static let enlargedDesktopVendorID: UInt32 = 0x5453
    public static let enlargedDesktopProductID: UInt32 = 1
    /// The name it has under System Settings > Displays.
    public static let enlargedDesktopName = "Xeneon Edge (TouchStrip)"
}

/// A snapshot of the target display.
public struct DisplayInfo: Equatable, Sendable {
    public var id: CGDirectDisplayID
    /// The display whose desktop the panel shows: the panel itself, or the one it mirrors. A
    /// mirroring panel has no desktop and no `NSScreen` of its own.
    public var desktopID: CGDirectDisplayID
    /// Bounds of that desktop in global display coordinates (points, top-left origin, y down).
    /// This is where a touch on the panel lands.
    public var bounds: CGRect
    /// Rotation as reported by `CGDisplayRotation`, in degrees.
    public var rotationDegrees: Double
    /// Size of the current mode of the panel in pixels.
    public var pixelSize: CGSize

    /// - Parameter desktopID: Nil for a display that shows its own desktop.
    public init(id: CGDirectDisplayID, desktopID: CGDirectDisplayID? = nil, bounds: CGRect,
                rotationDegrees: Double, pixelSize: CGSize) {
        self.id = id
        self.desktopID = desktopID ?? id
        self.bounds = bounds
        self.rotationDegrees = rotationDegrees
        self.pixelSize = pixelSize
    }

    public var isMirroring: Bool { desktopID != id }
}

/// Connection state of the touch controller as seen by `TouchDevice`.
public enum TouchDeviceState: Equatable, Sendable {
    /// No matching device is attached.
    case disconnected
    /// The device is attached, seized, and delivering reports to us only.
    case seized
    /// The device is attached but could not be opened exclusively. Carries the `IOReturn` code.
    case failed(Int32)
}

/// Phase of a finger-driven scroll, mirroring the values macOS uses for trackpad scrolling.
public enum ScrollPhase: Sendable {
    case began, changed, ended
}

/// Phase of the inertial scroll that follows a flick.
public enum MomentumPhase: Sendable {
    case began, changed, ended
}

/// State of one privacy permission.
public enum PermissionStatus: Equatable, Sendable {
    case granted, denied, unknown
}
