import Foundation
import TouchStripKit

/// The `enlarge` command: shows the enlarged picture for a while and reports how it went, without
/// the app. For trying it, and for a bug report about a strip on which it does not work.
enum EnlargeCommand {
    static let defaultSeconds: TimeInterval = 20

    /// How long the words after `enlarge` ask for. Nil unless there are none, or exactly one
    /// whole number of seconds from 1 to 600.
    static func seconds(from words: [String]) -> TimeInterval? {
        guard let word = words.first else { return defaultSeconds }
        guard words.count == 1, let value = Int(word), (1...600).contains(value) else { return nil }
        return TimeInterval(value)
    }

    /// Returns false, with the reason on standard error, when the picture was not enlarged or the
    /// strip was not left as it had been.
    @MainActor static func run(seconds: TimeInterval) -> Bool {
        // Each line as it happens, also into a pipe or a file.
        setvbuf(stdout, nil, _IOLBF, 0)
        let scaler = DisplayScaler()
        guard scaler.isAvailable else {
            return fail("this macOS has no way to show an enlarged picture.")
        }
        guard let before = DisplayLocator().current() else {
            return fail("the strip display is not connected.")
        }
        if let reason = reasonToLeave(before) { return fail(reason) }
        scaler.onChange = { print("Picture: \($0)") }
        print(line("Before", before))

        scaler.setWanted(true)
        wait(atMost: 20) { scaler.state != .changing }
        guard scaler.state == .on, let enlarged = DisplayLocator().current() else {
            scaler.shutDown()
            return fail("the picture could not be enlarged.")
        }
        print(line("Enlarged", enlarged))
        print("Staying like this for \(Int(seconds)) seconds.")
        wait(atMost: seconds) { scaler.state != .on }
        let stayed = scaler.state == .on

        scaler.setWanted(false)
        wait(atMost: 20) { scaler.state == .off }
        guard let after = DisplayLocator().current() else {
            return fail("the strip display is gone.")
        }
        print(line("After", after))
        guard stayed else { return fail("the enlarged picture did not stay.") }
        guard after == before else { return fail("the strip is not as it was before.") }
        return true
    }

    /// Why a strip is left as it is, nil for one that can be enlarged.
    static func reasonToLeave(_ strip: DisplayInfo) -> String? {
        if strip.isMirroring {
            return "the strip already shows the desktop of another display. Quit TouchStrip, "
                + "or stop the mirroring under System Settings, and try again."
        }
        if strip.rotationDegrees != 0 {
            return "the strip is rotated, and the picture of a rotated strip is not enlarged."
        }
        let own = Hardware.panelPixelSize
        if strip.pixelSize != own || strip.bounds.size != own {
            return String(format: "the strip is in a mode of %.0f x %.0f points and %.0f x %.0f pixels. The picture is "
                              + "only enlarged from its own mode, %.0f x %.0f with a point for every pixel.",
                          strip.bounds.width, strip.bounds.height, strip.pixelSize.width, strip.pixelSize.height,
                          own.width, own.height)
        }
        return nil
    }

    static func line(_ title: String, _ display: DisplayInfo) -> String {
        let bounds = display.bounds
        return String(format: "%@: desktop %.0f x %.0f at %.0f, %.0f on a panel of %.0f x %.0f px",
                      title, bounds.width, bounds.height, bounds.minX, bounds.minY,
                      display.pixelSize.width, display.pixelSize.height)
            + (display.isMirroring ? ", through display \(display.desktopID)" : "")
    }

    /// The scaler works on the main queue, which only runs while the run loop does.
    @MainActor private static func wait(atMost seconds: TimeInterval, until done: () -> Bool) {
        let end = Date(timeIntervalSinceNow: seconds)
        while !done(), Date() < end {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
    }

    private static func fail(_ reason: String) -> Bool {
        FileHandle.standardError.write(Data("TouchStrip: \(reason)\n".utf8))
        return false
    }
}
