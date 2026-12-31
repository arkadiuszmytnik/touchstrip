import AppKit
import ApplicationServices
import IOKit.hidsystem

/// The two privacy permissions the app depends on: Accessibility to post events,
/// Input Monitoring to read the touch controller.
public enum Permissions {
    /// macOS only answers yes or no here, so this is never `.unknown`.
    public static var accessibility: PermissionStatus {
        AXIsProcessTrusted() ? .granted : .denied
    }

    /// Shows the system prompt that leads to the Accessibility settings, if not yet trusted.
    public static func promptForAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    public static var inputMonitoring: PermissionStatus {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: return .granted
        case kIOHIDAccessTypeDenied: return .denied
        default: return .unknown
        }
    }

    /// Asks for Input Monitoring and returns whether it is granted.
    @discardableResult
    public static func requestInputMonitoring() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// A page of System Settings under Privacy and Security.
    public enum SettingsPane {
        case accessibility, inputMonitoring

        fileprivate var anchor: String {
            switch self {
            case .accessibility: return "Privacy_Accessibility"
            case .inputMonitoring: return "Privacy_ListenEvent"
            }
        }
    }

    public static func openSettings(_ pane: SettingsPane) {
        let address = "x-apple.systempreferences:com.apple.preference.security?\(pane.anchor)"
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }
}
