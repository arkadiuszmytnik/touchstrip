import Foundation
import TouchStripCore

/// The user's choices, persisted in `UserDefaults`.
struct Settings {
    private enum Key {
        static let enabled = "enabled"
        static let restoresCursor = "restoresCursor"
        static let hidesCursor = "hidesCursor"
        static let enlargesPicture = "enlargesPicture"
        static let usesStripWithLidClosed = "usesStripWithLidClosed"
        static let scrollMultiplier = "scrollMultiplier"
        static let calibration = "calibration"
        static let updatesAutomatically = "updatesAutomatically"
        static let lastUpdateCheck = "lastUpdateCheck"
        static let language = "language"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.enabled: true,
            Key.restoresCursor: true,
            Key.hidesCursor: true,
            Key.enlargesPicture: true,
            Key.scrollMultiplier: 1.0,
        ])
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Key.enabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.enabled) }
    }

    var restoresCursor: Bool {
        get { defaults.bool(forKey: Key.restoresCursor) }
        nonmutating set { defaults.set(newValue, forKey: Key.restoresCursor) }
    }

    /// Whether the cursor is hidden while a finger is using it.
    var hidesCursor: Bool {
        get { defaults.bool(forKey: Key.hidesCursor) }
        nonmutating set { defaults.set(newValue, forKey: Key.hidesCursor) }
    }

    /// Whether the strip shows its desktop enlarged, see `DisplayScaler`.
    var enlargesPicture: Bool {
        get { defaults.bool(forKey: Key.enlargesPicture) }
        nonmutating set { defaults.set(newValue, forKey: Key.enlargesPicture) }
    }

    /// Whether a MacBook with its lid closed uses the strip as its display, see `ClosedLid`. Off
    /// until the user switches it on: closing the lid then puts the Mac to sleep.
    var usesStripWithLidClosed: Bool {
        get { defaults.bool(forKey: Key.usesStripWithLidClosed) }
        nonmutating set { defaults.set(newValue, forKey: Key.usesStripWithLidClosed) }
    }

    /// Scroll distance per point of finger movement. A value that is not positive would freeze or
    /// invert scrolling, so it is read as 1.
    var scrollMultiplier: Double {
        let value = defaults.double(forKey: Key.scrollMultiplier)
        return value > 0 ? value : 1
    }

    /// Whether the app looks for a newer release by itself and installs it. Off until the user
    /// switches it on: without that the app makes no network connection of its own.
    var updatesAutomatically: Bool {
        get { defaults.bool(forKey: Key.updatesAutomatically) }
        nonmutating set { defaults.set(newValue, forKey: Key.updatesAutomatically) }
    }

    /// The code of the language picked under Settings, or nil while the app follows the system.
    var language: String? {
        get { defaults.object(forKey: Key.language) as? String }
        nonmutating set { defaults.set(newValue, forKey: Key.language) }
    }

    /// When GitHub was last asked for the latest release, by the user or by the app.
    var lastUpdateCheck: Date? {
        get { defaults.object(forKey: Key.lastUpdateCheck) as? Date }
        nonmutating set { defaults.set(newValue, forKey: Key.lastUpdateCheck) }
    }

    /// The stored calibration, or identity if none has been saved.
    var calibration: Calibration {
        get {
            defaults.data(forKey: Key.calibration)
                .flatMap { try? JSONDecoder().decode(Calibration.self, from: $0) } ?? .identity
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.calibration)
        }
    }
}
