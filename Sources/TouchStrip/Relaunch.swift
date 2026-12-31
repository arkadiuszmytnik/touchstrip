import AppKit

/// Starts the app again and ends this copy of it.
///
/// macOS keeps answering a running app about Input Monitoring the way it did when the app started,
/// so a grant only counts after a restart.
@MainActor
enum Relaunch {
    /// Only an app bundle can be opened again by the system.
    static var isPossible: Bool {
        Bundle.main.isApp
    }

    static func run() {
        let configuration = NSWorkspace.OpenConfiguration()
        // Without this the system would only bring the running copy to the front.
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            let failure = error?.localizedDescription
            Task { @MainActor in
                guard let failure else { return NSApp.terminate(nil) }
                _ = await ModalAlert.show(Text.couldNotRestart.localized, failure)
            }
        }
    }
}

extension Bundle {
    /// Whether this is an app bundle, as opposed to the folder of a bare binary.
    var isApp: Bool {
        bundleURL.pathExtension == "app"
    }
}
