import CoreGraphics
import Foundation
import IOKit.hid
import TouchStripCore
import TouchStripKit

/// A plain text report for bug reports. It deliberately reads no serial numbers, neither of the
/// controller nor of any display.
enum Diagnose {
    static func report() -> String {
        (controllerSection() + [""] + displaySection() + [""] + brightnessSection()
            + [""] + permissionSection() + [""] + calibrationSection())
            .joined(separator: "\n")
    }

    /// Lists the matching HID interfaces without opening them, so a running app is not disturbed.
    private static func controllerSection() -> [String] {
        let title = String(format: "Touch controller (%04x:%04x)", Hardware.touchVendorID, Hardware.touchProductID)
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching = [kIOHIDVendorIDKey: Hardware.touchVendorID, kIOHIDProductIDKey: Hardware.touchProductID]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        guard !devices.isEmpty else { return [title, "  not found"] }

        let interfaces = devices.map { device -> String in
            func number(_ key: String) -> Int {
                IOHIDDeviceGetProperty(device, key as CFString) as? Int ?? 0
            }
            let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "unnamed"
            return String(format: "  usage page 0x%04x, usage 0x%02x, max input report %d bytes, ",
                          number(kIOHIDPrimaryUsagePageKey), number(kIOHIDPrimaryUsageKey),
                          number(kIOHIDMaxInputReportSizeKey)) + "\"\(product)\""
        }
        return [title] + interfaces.sorted()
    }

    private static func displaySection() -> [String] {
        let chosen = DisplayLocator().current()
        let displays = DisplayLocator.allDisplays().map { display in
            let bounds = display.bounds
            return String(format: "  %04x:%04x  bounds (%.0f, %.0f, %.0f, %.0f)  %.0f x %.0f px  rotation %.0f",
                          CGDisplayVendorNumber(display.id), CGDisplayModelNumber(display.id),
                          bounds.minX, bounds.minY, bounds.width, bounds.height,
                          display.pixelSize.width, display.pixelSize.height, display.rotationDegrees)
                + (display.id == chosen?.id ? "  <- strip" : "")
                + (display.isMirroring ? ", shows the desktop of display \(display.desktopID)" : "")
                + (CGDisplayVendorNumber(display.id) == Hardware.enlargedDesktopVendorID
                    ? "  <- enlarged desktop, display \(display.id)" : "")
        }
        let summary = chosen == nil
            ? String(format: "Strip display (%04x:%04x): not found", Hardware.displayVendorID, Hardware.displayModelID)
            : "Strip display: found"
        return ["Displays"] + displays + [summary, "Lid: \(lid(Lid.read()))"]
    }

    static func lid(_ lid: Lid) -> String {
        switch lid {
        case .none: "none, a Mac without a lid"
        case .open: "open"
        case .closed: "closed"
        }
    }

    /// Only asks the display for its value, nothing is set.
    private static func brightnessSection() -> [String] {
        [BrightnessControl().read().map(BrightnessCommand.line) ?? "Brightness: not available"]
    }

    private static func permissionSection() -> [String] {
        [
            "Permissions (of this process, which from a terminal may be those of the terminal app)",
            "  Accessibility: \(Permissions.accessibility)",
            "  Input Monitoring: \(Permissions.inputMonitoring)",
        ]
    }

    private static func calibrationSection() -> [String] {
        let c = Settings().calibration
        guard c != .identity else { return ["Calibration: none (identity)"] }
        return [String(format: "Calibration: x * %.4f %+.4f, y * %.4f %+.4f",
                       c.xScale, c.xOffset, c.yScale, c.yOffset)]
    }
}
