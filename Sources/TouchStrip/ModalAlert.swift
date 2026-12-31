import AppKit

/// Alerts that leave the rest of the app running while they are open.
@MainActor
enum ModalAlert {
    /// Shows an alert with a title, a line below it and buttons (OK when none are named), and
    /// returns the index of the button that closed it. Every button gets its title from the app,
    /// also the OK that AppKit would add itself: that one would be in the language of the system,
    /// whatever language was picked under Settings.
    ///
    /// The alert is not started from where the caller is, which with Swift concurrency is a block
    /// of the main queue: a modal session started inside such a block keeps the main queue from
    /// running anything else until the alert is closed. That would hold up the request to quit
    /// that the installer sends, the display notifications and the brightness callbacks. Started
    /// from the run loop itself, the alert lets all of them through.
    static func show(_ message: String, _ detail: String, buttons: [String] = []) async -> Int {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated {
                    NSApp.activate()
                    let alert = NSAlert()
                    alert.messageText = message
                    alert.informativeText = detail
                    (buttons.isEmpty ? [Text.ok.localized] : buttons).forEach { alert.addButton(withTitle: $0) }
                    let response = alert.runModal()
                    continuation.resume(returning: response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue)
                }
            }
        }
    }
}
