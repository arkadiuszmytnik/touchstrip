import CoreGraphics
import Foundation

/// A MacBook with its lid closed stays awake while a display is connected, and macOS moves the
/// whole desktop to that display. Where the strip is the only one, a strip of widgets becomes the
/// one screen of the Mac. `ClosedLid` puts the Mac to sleep then, as closing the lid does where
/// no display is connected, unless the user chose to use the strip as the display.
///
/// Nothing is done on a Mac without a lid, where the strip may well be the only display, and
/// nothing while another display is connected, which is what the lid was closed for.
///
/// Must be used from the main thread.
public final class ClosedLid {
    /// A connected display, as far as it matters here.
    enum Display: Equatable {
        case strip
        /// The display made in software that the strip mirrors, see `DisplayScaler`.
        case enlargedDesktop
        /// The one under the lid.
        case builtIn
        /// Any other one.
        case other
    }

    /// What is asked of macOS, so that a test can stand in for it.
    struct System {
        var lid: () -> Lid
        /// Whether the displays are asleep, the Mac itself awake or not.
        var isAsleep: () -> Bool
        /// Every display that is connected.
        var displays: () -> [Display]
        /// Has something run on the main queue whenever the lid is opened or closed.
        var watchLid: (@escaping () -> Void) -> Void
        /// Puts the Mac to sleep. False where macOS refuses.
        var sleep: () -> Bool
        /// Runs something on the main queue after a delay.
        var after: (TimeInterval, @escaping () -> Void) -> Void
    }

    /// How long after the last sign of a change the lid and the displays are looked at. The lid
    /// tells before the built-in display is gone, and a Mac that wakes has its displays back one
    /// by one. Each of those signs starts the wait again, so the look comes after the last one.
    static let settling: TimeInterval = 1.5

    /// How long the displays have to stay as they are, with no sign of a change, before a second
    /// look takes them at their word. A display that is on its way back gives no sign until it
    /// is there: one behind a dock takes seconds after waking, and switching its input or its
    /// power takes it away for a while.
    static let confirming: TimeInterval = 15

    /// Told what was found at each look and what was done about it, for the trace.
    public var onNote: ((String) -> Void)?

    /// The user's choice: with the lid closed the strip is used as the display.
    public var usesStrip = false {
        didSet { if usesStrip != oldValue { look() } }
    }

    /// False while fast user switching has handed the console to another user, whose Mac it is
    /// to put to sleep or not.
    public var isSessionActive = true {
        didSet { if isSessionActive != oldValue { look() } }
    }

    /// False for a Mac without a lid, where there is nothing to choose.
    public var hasLid: Bool { system.lid() != .none }

    private let system: System
    private var isWatching = false
    /// Counts the signs of a change, so that only the look after the last one is taken.
    private var signs = 0
    /// Whether the strip found alone is taken for the only display at the first look. It is,
    /// once the lid was open for a while with the strip connected and no display besides it and
    /// the built-in one. Not after a start or a sleep, when another display may not be back yet,
    /// not once another display was seen, and not once the strip was gone. Then only a second
    /// look puts the Mac to sleep.
    private var trustsStripAlone = false

    public convenience init() {
        self.init(system: .live())
    }

    init(system: System) {
        self.system = system
    }

    /// Begins to follow the lid, and looks at it for the first time.
    public func start() {
        if !isWatching {
            isWatching = true
            system.watchLid { [weak self] in self?.look() }
        }
        look()
    }

    /// The displays were connected, disconnected or rearranged.
    public func displaysChanged() {
        // The trust ends now and not at the look, which the next sign calls off: a strip that is
        // gone for a moment, or a display that is there for one, may be a dock plugged in anew.
        if trustsStripAlone, !Self.isStripAlone(system.displays()) { trustsStripAlone = false }
        look()
    }

    /// The Mac goes to sleep. A look that waits is not taken any more: its clock stands still
    /// while the Mac sleeps, and it could come due before anything has told of the waking.
    public func willSleep() {
        trustsStripAlone = false
        signs += 1
    }

    /// The Mac or its displays woke up, which a key does also while the lid is closed.
    public func didWake() {
        trustsStripAlone = false
        look()
    }

    /// Whether the strip is connected with no display besides it and the built-in one, which is
    /// what the trust is in.
    static func isStripAlone(_ displays: [Display]) -> Bool {
        displays.contains(.strip) && !displays.contains(.other)
    }

    /// Whether the Mac is put to sleep.
    static func sleeps(usesStrip: Bool, isSessionActive: Bool, lid: Lid, isAsleep: Bool,
                       displays: [Display]) -> Bool {
        guard !usesStrip, isSessionActive, lid == .closed, !isAsleep else { return false }
        // Without the strip this is not about it: macOS sleeps by itself where no display is left.
        return displays.contains(.strip) && !displays.contains(.builtIn) && !displays.contains(.other)
    }

    private func look() {
        signs += 1
        let sign = signs
        system.after(Self.settling) { [weak self] in
            guard let self, self.signs == sign else { return }
            self.decide(isSecondLook: false)
        }
    }

    /// Asks for a second look, which any sign of a change calls off.
    private func lookAgain() {
        let sign = signs
        system.after(Self.confirming) { [weak self] in
            guard let self, self.signs == sign else { return }
            self.decide(isSecondLook: true)
        }
    }

    private func decide(isSecondLook: Bool) {
        // Until `start()` nothing is done: the choice of the user may not have been taken over yet.
        guard isWatching else { return }
        let lid = system.lid()
        // A Mac without a lid is not asked anything else.
        guard lid != .none else {
            note("lid: none")
            return
        }
        let displays = system.displays()
        let isAsleep = system.isAsleep()
        // A strip that has just been connected may have come with a dock and a display behind it.
        if !Self.isStripAlone(displays) { trustsStripAlone = false }
        if lid == .open {
            decideOpen(displays: displays, isAsleep: isAsleep, isSecondLook: isSecondLook)
        } else {
            decideClosed(displays: displays, isAsleep: isAsleep, isSecondLook: isSecondLook)
        }
    }

    /// Nothing is done about an open lid. It is where the strip alone gets to be trusted.
    private func decideOpen(displays: [Display], isAsleep: Bool, isSecondLook: Bool) {
        // Displays that sleep may have dropped one from the list.
        if !trustsStripAlone, Self.isStripAlone(displays), !isAsleep {
            if isSecondLook { trustsStripAlone = true } else { lookAgain() }
        }
        note("lid: open, displays \(Self.names(of: displays))\(isAsleep ? ", asleep" : "")"
            + "\(trustsStripAlone ? ", the strip alone is trusted" : "")")
    }

    private func decideClosed(displays: [Display], isAsleep: Bool, isSecondLook: Bool) {
        let sleeps = Self.sleeps(usesStrip: usesStrip, isSessionActive: isSessionActive, lid: .closed,
                                 isAsleep: isAsleep, displays: displays)
        note("lid: closed, displays \(Self.names(of: displays))\(isAsleep ? ", asleep" : "")"
            + "\(usesStrip ? ", the strip is used as the display" : "")"
            + "\(isSessionActive ? "" : ", another user is at the console")")
        guard sleeps else { return }
        // Another display may be on its way back. The Mac is put to sleep only when a second
        // look, with no sign of a change in between, finds the same.
        if !trustsStripAlone, !isSecondLook {
            note("lid: looking again in \(Int(Self.confirming)) s")
            lookAgain()
            return
        }
        let done = system.sleep()
        note("lid: sleep \(done ? "taken" : "refused")")
        // As when macOS tells of it, which may come late.
        if done { willSleep() }
    }

    /// For the trace: "builtIn + strip", or "none".
    static func names(of displays: [Display]) -> String {
        displays.isEmpty ? "none" : displays.map { "\($0)" }.joined(separator: " + ")
    }

    /// The text is only put together where somebody listens.
    private func note(_ text: @autoclosure () -> String) {
        onNote?(text())
    }
}

extension ClosedLid.System {
    /// macOS itself.
    static func live() -> ClosedLid.System {
        let observer = LidObserver()
        return ClosedLid.System(
            lid: { Lid.read() },
            isAsleep: {
                // The main display may be the one made in software, of which nothing is known.
                DisplayLocator.onlineDisplayIDs().contains {
                    CGDisplayIsAsleep($0) != 0 && ($0 == CGMainDisplayID()
                        || ClosedLid.Display(vendor: CGDisplayVendorNumber($0), model: CGDisplayModelNumber($0),
                                             isBuiltIn: false) == .strip)
                }
            },
            displays: {
                DisplayLocator.onlineDisplayIDs().map {
                    ClosedLid.Display(vendor: CGDisplayVendorNumber($0), model: CGDisplayModelNumber($0),
                                      isBuiltIn: CGDisplayIsBuiltin($0) != 0)
                }
            },
            watchLid: { work in
                observer.onChange = work
                observer.start()
            },
            sleep: { PowerManagement.sleep() },
            after: { delay, work in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
        )
    }
}

extension ClosedLid.Display {
    /// From what a display reports about itself.
    init(vendor: UInt32, model: UInt32, isBuiltIn: Bool) {
        switch (vendor, model) {
        case _ where isBuiltIn: self = .builtIn
        case (Hardware.displayVendorID, Hardware.displayModelID): self = .strip
        case (Hardware.enlargedDesktopVendorID, Hardware.enlargedDesktopProductID): self = .enlargedDesktop
        default: self = .other
        }
    }
}
