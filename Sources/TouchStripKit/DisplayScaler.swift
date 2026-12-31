import CoreGraphics
import Foundation
import PrivateDisplay

/// Shows the desktop of the strip enlarged, for as long as that is wanted and possible.
///
/// macOS gives the strip one desktop, a point for every pixel, on which everything is about two
/// thirds of the size it has on the display of a MacBook. This makes a display that exists in
/// software only, with the desktop of `ScaledDesktop` drawn at double density, and has the strip
/// mirror it. macOS then drives the panel in a mode of the size of that desktop, so the mode the
/// panel was in is asked for again: the picture arrives at the pixels of the panel, scaled down
/// once, by macOS.
///
/// Nothing of this is stored by macOS. The mirroring is set for the session, and the display goes
/// when this object does or the process ends, however it ends. The strip is then back on its own
/// desktop within a second, which was checked by killing a process that held it.
///
/// It works as a loop of looking and changing one thing: every step reads how the displays stand
/// and makes at most one change, then waits for the displays to settle before it looks again.
/// What macOS undoes, after sleep or after a cable was pulled, is so made again, and what it
/// keeps undoing is given up after a few rounds: every change blanks the strip for a moment, and
/// no chain of them may go on without end.
///
/// The place of the enlarged desktop is kept the same way. macOS stores none for it, and on
/// waking up puts the display where a new one goes, see `settle(_:)`.
///
/// Must be used from the main thread.
public final class DisplayScaler {
    public enum State: Equatable, Sendable {
        /// The strip shows its own desktop.
        case off
        /// On the way from one to the other.
        case changing
        /// The strip shows the enlarged desktop.
        case on
        /// It is wanted, and the strip is one that is left as it is: rotated, mirroring a display
        /// of the user's choosing, or in another mode than its own.
        case leftAlone
        /// It was wanted and did not work. Nothing more is tried until it is switched on again,
        /// the strip is plugged in again or the Mac wakes up.
        case failed
    }

    /// The strip as it stands when looked at.
    struct Strip: Equatable {
        var id: CGDirectDisplayID
        /// Its own bounds, which under a mirror are not those of the desktop it shows.
        var bounds: CGRect
        /// The size of the mode the panel is driven in, zero where macOS does not tell.
        var pixelSize: CGSize
        var isRotated: Bool
        /// The display it mirrors, `kCGNullDirectDisplay` for none.
        var mirrored: CGDirectDisplayID
    }

    /// A display made here. It is there for as long as `object` is.
    struct Held {
        var id: CGDirectDisplayID
        var object: AnyObject
    }

    /// What is asked of macOS, so that a test can stand in for it.
    struct System {
        /// Whether this macOS can make such a display and set the mode of the panel.
        var isAvailable: () -> Bool
        /// Whether the displays are asleep, the Mac itself awake or not.
        var isAsleep: () -> Bool
        var strip: () -> Strip?
        /// Every display that is connected.
        var displays: () -> Set<CGDirectDisplayID>
        var mainBounds: () -> CGRect
        /// Makes a display with a desktop of that many points, drawn at double density.
        var makeDisplay: (CGSize) -> Held?
        var isOnline: (CGDirectDisplayID) -> Bool
        /// The number of the mode a display is in, negative where it cannot be told.
        var currentMode: (CGDirectDisplayID) -> Int32
        /// Has the strip mirror a display, and puts that display at a place.
        var mirror: (_ strip: CGDirectDisplayID, _ display: CGDirectDisplayID, _ origin: CGPoint) -> Bool
        /// Where a display is among the others.
        var place: (CGDirectDisplayID) -> CGPoint
        /// Puts a display at a place, with whatever mirrors it.
        var move: (_ display: CGDirectDisplayID, _ origin: CGPoint) -> Bool
        var unmirror: (_ strip: CGDirectDisplayID) -> Bool
        var setMode: (_ strip: CGDirectDisplayID, _ mode: Int32) -> Bool
        /// Runs something on the main queue after a delay.
        var after: (TimeInterval, @escaping () -> Void) -> Void
        var now: () -> TimeInterval
    }

    /// The mode the strip was in before anything was changed.
    private struct Native {
        var mode: Int32
        var pixelSize: CGSize
    }

    // How long the displays are left alone after a change. These are the waits of the trials on
    // the strip, where each change had settled well within them.
    static let afterCreating: TimeInterval = 1
    static let afterChange: TimeInterval = 1.5
    static let afterRemoving: TimeInterval = 2.5
    static let afterWaking: TimeInterval = 2
    /// A display that is not online yet is looked for this often, this far apart.
    static let checksForDisplay = 10
    static let betweenChecks: TimeInterval = 0.5
    /// Changes made before giving up. Switching it on takes two.
    static let changes = 6
    /// Displays made before giving up. Switching it on takes one.
    static let displays = 3
    /// Times the display is put back in its place before it is left where it keeps going.
    static let moves = 3
    /// Looks at a mode of which macOS tells neither the size nor the number, a change apart,
    /// before it is taken to be right.
    static let reads = 10
    /// After this long without a change, without a display made or without a move, the count
    /// starts again: what macOS undoes once in a while is repaired every time, what it undoes at
    /// once is not fought over.
    static let calm: TimeInterval = 60

    /// Called when `state` has changed.
    public var onChange: ((State) -> Void)?

    /// Called with a line about every look at the displays and every change asked for, for a log.
    /// Nothing is put together where it is nil.
    public var onNote: ((String) -> Void)?

    public private(set) var state: State = .off {
        didSet {
            if state != oldValue { onChange?(state) }
        }
    }

    public private(set) var isWanted = false

    /// False where this macOS has no way to do it, whatever the strip is like.
    public var isAvailable: Bool { system.isAvailable() }

    private let system: System
    private var held: Held?
    /// Set from the start until the strip is back in that mode.
    private var native: Native?
    /// Where the enlarged desktop belongs: worked out at the start from the place of the strip.
    private var origin = CGPoint.zero
    /// The main display that place was worked out against.
    private var mainAtStart = CGRect.zero
    /// Another place, which it kept coming back to and is left at.
    private var leftAt: CGPoint?
    /// The displays that were connected when it was left there.
    private var leftAmong: Set<CGDirectDisplayID> = []
    private var movesLeft = DisplayScaler.moves
    private var lastMove: TimeInterval = -.infinity
    private var readsLeft = DisplayScaler.reads
    private var hasUnmirrored = false
    private var hasPutBack = false
    private var checksLeft = DisplayScaler.checksForDisplay
    private var changesLeft = DisplayScaler.changes
    private var lastChange: TimeInterval = -.infinity
    private var displaysLeft = DisplayScaler.displays
    private var lastDisplay: TimeInterval = -.infinity
    private var hasFailed = false
    private var lastStrip: CGDirectDisplayID?
    /// A look is scheduled, and nothing is done before it.
    private var isWaiting = false
    private var generation = 0

    public convenience init() {
        self.init(system: .live)
    }

    init(system: System) {
        self.system = system
    }

    /// Switches it on or off. Takes effect over the next seconds, see `state`.
    public func setWanted(_ wanted: Bool) {
        isWanted = wanted
        startAfresh()
        look()
    }

    /// To be called when the arrangement of the displays has changed.
    public func displaysChanged() {
        look()
    }

    /// To be called when the displays have woken up, with the Mac awake all along or not. Nothing
    /// was looked at while they slept, and macOS was not seen to tell of a change when they went
    /// dark. Like after the Mac woke up, it is looked at a little later, also where a look was
    /// due sooner: that one was scheduled before they slept.
    public func displaysDidWake() {
        wait(Self.afterWaking)
    }

    /// To be called when the Mac has woken up. The displays come back one by one, so it is looked
    /// at a little later, and not before that by a look scheduled before the sleep.
    public func systemDidWake() {
        leftAt = nil
        startAfresh()
        wait(Self.afterWaking)
    }

    /// Gives the strip its own desktop back at once, for when the app quits. Nothing is waited
    /// for: what is left is done by macOS when the display goes.
    public func shutDown() {
        generation += 1
        isWaiting = false
        isWanted = false
        if let held, let strip = system.strip(), strip.mirrored == held.id {
            _ = system.unmirror(strip.id)
        }
        held = nil
        native = nil
        state = .off
    }

    // MARK: The loop

    private func note(_ text: @autoclosure () -> String) {
        if let onNote { onNote(text()) }
    }

    /// How the displays stand, as one line.
    private func picture(of strip: Strip?) -> String {
        var parts: [String] = []
        if let strip {
            parts.append("strip \(strip.id) at \(Int(strip.bounds.minX)),\(Int(strip.bounds.minY))"
                + " \(Int(strip.pixelSize.width))x\(Int(strip.pixelSize.height)) mode \(system.currentMode(strip.id))"
                + " mirrors \(strip.mirrored)\(strip.isRotated ? " rotated" : "")")
        } else {
            parts.append("no strip")
        }
        if let held {
            let place = system.place(held.id)
            parts.append("display \(held.id) \(system.isOnline(held.id) ? "online" : "not online")"
                + " at \(Int(place.x)),\(Int(place.y)), belongs at \(Int(origin.x)),\(Int(origin.y))")
        }
        let main = system.mainBounds()
        parts.append("main \(Int(main.width))x\(Int(main.height))")
        parts.append("\(system.displays().count) displays")
        parts.append("left: \(changesLeft) changes, \(displaysLeft) displays, \(movesLeft) moves, \(checksLeft) checks, \(readsLeft) reads")
        if !isWanted { parts.append("not wanted") }
        if hasFailed { parts.append("failed") }
        return parts.joined(separator: "; ")
    }

    private func look() {
        if !isWaiting { step() }
    }

    private func wait(_ delay: TimeInterval) {
        isWaiting = true
        generation += 1
        let scheduled = generation
        system.after(delay) { [weak self] in
            guard let self, self.generation == scheduled else { return }
            self.isWaiting = false
            self.step()
        }
    }

    /// The user asked for it, or the Mac woke up: whatever was given up is tried again.
    private func startAfresh() {
        hasFailed = false
        changesLeft = Self.changes
        displaysLeft = Self.displays
        movesLeft = Self.moves
    }

    private func step() {
        // Displays that sleep say nothing about how they are set up: asked from another process,
        // the strip reported no mirroring then, and had it again on waking. A look in that time
        // would make the mirroring again for nothing, and use up the changes. So nothing is
        // looked at or changed until they are awake, which `displaysDidWake()` tells.
        guard !system.isAsleep() else {
            note("picture: the displays sleep, nothing is looked at")
            return
        }
        let strip = system.strip()
        if strip?.id != lastStrip {
            lastStrip = strip?.id
            // A strip that was plugged in may work where it failed. The count of displays is not
            // started again by it: a strip that drops out whenever its display is made, and comes
            // back when that display is gone, would otherwise be given one after another.
            if strip != nil {
                hasFailed = false
                changesLeft = Self.changes
            }
        }
        let now = system.now()
        if now - lastChange > Self.calm { changesLeft = Self.changes }
        if now - lastDisplay > Self.calm { displaysLeft = Self.displays }
        if now - lastMove > Self.calm { movesLeft = Self.moves }
        note("picture: \(picture(of: strip))")

        if let held {
            keep(held, on: strip)
        } else if let native {
            putBack(native, on: strip)
        } else if isWanted, !hasFailed, let strip, let size = Self.size(toShowOn: strip), system.isAvailable() {
            begin(on: strip, size: size)
        } else if isWanted, hasFailed {
            state = .failed
        } else if isWanted, strip != nil, system.isAvailable() {
            state = .leftAlone
        } else {
            state = .off
        }
    }

    /// The desktop to show on the strip, nil for a strip that is left as it is: one that is
    /// rotated, which was never tried, one that mirrors a display of the user's choosing, and one
    /// that is not in the mode of the panel itself. macOS lists other modes for the strip, of
    /// another shape or drawn at double density already, and none of them was tried.
    static func size(toShowOn strip: Strip) -> CGSize? {
        guard !strip.isRotated, strip.mirrored == kCGNullDirectDisplay,
              strip.pixelSize == Hardware.panelPixelSize, strip.bounds.size == strip.pixelSize else { return nil }
        return ScaledDesktop.size(forPanel: strip.pixelSize)
    }

    private func begin(on strip: Strip, size: CGSize) {
        let mode = system.currentMode(strip.id)
        // Without its number the mode of the panel could not be asked for again.
        guard displaysLeft > 0, mode >= 0, let made = system.makeDisplay(size) else {
            note("picture: no display made, mode \(mode), \(displaysLeft) displays left")
            hasFailed = true
            state = .failed
            return
        }
        displaysLeft -= 1
        lastDisplay = system.now()
        held = made
        note("picture: made display \(made.id), the strip is in mode \(mode)")
        native = Native(mode: mode, pixelSize: strip.pixelSize)
        mainAtStart = system.mainBounds()
        origin = ScaledDesktop.origin(of: size, inPlaceOf: strip.bounds, nextTo: mainAtStart)
        leftAt = nil
        readsLeft = Self.reads
        hasUnmirrored = false
        hasPutBack = false
        checksLeft = Self.checksForDisplay
        state = .changing
        wait(Self.afterCreating)
    }

    /// One step with the display in hand: towards the strip mirroring it in its own mode, or,
    /// where that is no longer wanted or possible, towards letting it go.
    private func keep(_ held: Held, on strip: Strip?) {
        guard isWanted, !hasFailed, let strip, !strip.isRotated,
              strip.mirrored == held.id || strip.mirrored == kCGNullDirectDisplay else {
            letGo(held, on: strip)
            return
        }
        // Wanted again, should it have been on its way out.
        hasUnmirrored = false
        guard system.isOnline(held.id) else {
            checksLeft -= 1
            if checksLeft > 0 {
                state = .changing
                wait(Self.betweenChecks)
            } else {
                giveUp()
            }
            return
        }
        checksLeft = Self.checksForDisplay

        if strip.mirrored != held.id {
            // With its place, where that still holds: whatever dropped the mirroring may have
            // moved the display too.
            leftAt = nil
            // It puts the panel into another mode, which is then to be read.
            readsLeft = Self.reads
            let place = isAmongTheDisplaysOfTheStart ? origin : system.place(held.id)
            change("mirror at \(Int(place.x)),\(Int(place.y))") { system.mirror(strip.id, held.id, place) }
        } else {
            switch isInItsMode(strip) {
            case false?:
                readsLeft = Self.reads
                change("mode \(native?.mode ?? -1)") { system.setMode(strip.id, native?.mode ?? -1) }
            case true?:
                readsLeft = Self.reads
                settle(held)
            case nil where readsLeft > 0:
                // What cannot be read is no reason for a change: it is looked at again, and the
                // state stays what it was. The place of the display does not wait for it.
                readsLeft -= 1
                if isInPlace(held) { wait(Self.afterChange) }
            case nil:
                settle(held)
            }
        }
    }

    /// Whether the panel is in the mode it was in at the start, nil where macOS does not tell.
    ///
    /// The size of the mode comes first, being public. After the displays had slept and woken up,
    /// macOS told this process none for the strip, for as long as it was looked at, while the
    /// strip was in its own mode and a process started then was told so. Taken for another mode,
    /// that was asked for again and again and the picture given up. The number of the mode was
    /// still told, so it decides then.
    private func isInItsMode(_ strip: Strip) -> Bool? {
        guard let native else { return true }
        if strip.pixelSize != .zero { return strip.pixelSize == native.pixelSize }
        let mode = system.currentMode(strip.id)
        return mode >= 0 ? mode == native.mode : nil
    }

    /// The place was worked out against the main display of the start. With another one, or
    /// with the enlarged desktop itself as the main display, it says nothing.
    private var isAmongTheDisplaysOfTheStart: Bool { system.mainBounds() == mainAtStart }

    /// The strip mirrors the display in its own mode. What is left is where that display is.
    ///
    /// macOS stores no place for it, since everything here is set for the session. After a sleep
    /// the display was found beside the main display, where a new one goes. So a display found
    /// elsewhere is put back, whoever moved it: its place is
    /// the one worked out from the place of the strip, and it is the strip that is arranged, with
    /// the picture switched off. That makes no difference between macOS and the user, which
    /// nothing here could tell apart.
    ///
    /// It is put back a few times only, with a count of its own: a move was seen to keep the
    /// mirroring and the mode, so it takes nothing from the changes the picture itself may need.
    /// A place it keeps coming back to is left to it until the Mac next wakes up, the mirroring is
    /// made again or other displays are connected than there were: macOS may refuse a place for a
    /// neighbour that is not back yet after waking, and have it once that display is.
    private func settle(_ held: Held) {
        if isInPlace(held) { state = .on }
    }

    /// False where the display was just moved and is looked at again after the wait for that.
    private func isInPlace(_ held: Held) -> Bool {
        let place = system.place(held.id)
        let displays = system.displays()
        if leftAt != nil, displays != leftAmong {
            leftAt = nil
            movesLeft = Self.moves
        }
        if place == origin {
            leftAt = nil
            return true
        }
        if place == leftAt || !isAmongTheDisplaysOfTheStart { return true }
        if movesLeft > 0 {
            movesLeft -= 1
            lastMove = system.now()
            state = .changing
            let done = system.move(held.id, origin)
            note("picture: move to \(Int(origin.x)),\(Int(origin.y)) \(done ? "taken" : "refused")")
            wait(Self.afterChange)
            return false
        }
        note("picture: left at \(Int(place.x)),\(Int(place.y))")
        leftAt = place
        leftAmong = displays
        return true
    }

    private func change(_ name: @autoclosure () -> String, _ action: () -> Bool) {
        guard changesLeft > 0 else { return giveUp() }
        changesLeft -= 1
        lastChange = system.now()
        state = .changing
        // A change that is refused shows in the next look, and is then made again or given up.
        let done = action()
        note("picture: \(name()) \(done ? "taken" : "refused")")
        wait(Self.afterChange)
    }

    private func giveUp() {
        note("picture: given up")
        hasFailed = true
        step()
    }

    /// First the mirroring, then the display: the order in which it was seen to leave the strip
    /// where and how it was.
    private func letGo(_ held: Held, on strip: Strip?) {
        state = .changing
        if let strip, strip.mirrored == held.id, !hasUnmirrored {
            hasUnmirrored = true
            let done = system.unmirror(strip.id)
            note("picture: unmirror \(done ? "taken" : "refused")")
            wait(Self.afterChange)
            return
        }
        note("picture: display \(held.id) let go")
        self.held = nil
        wait(Self.afterRemoving)
    }

    /// macOS puts the strip back into its mode by itself. Where it has not, it is asked once.
    private func putBack(_ native: Native, on strip: Strip?) {
        if let strip, strip.mirrored == kCGNullDirectDisplay, !strip.isRotated,
           isInItsMode(strip) == false, !hasPutBack {
            hasPutBack = true
            state = .changing
            let done = system.setMode(strip.id, native.mode)
            note("picture: mode \(native.mode) once more \(done ? "taken" : "refused")")
            wait(Self.afterChange)
            return
        }
        self.native = nil
        step()
    }
}

extension DisplayScaler.System {
    /// macOS itself.
    static let live = DisplayScaler.System(
        isAvailable: { TSVirtualDisplay.isAvailable && TSCanConfigureDisplayMode() },
        isAsleep: { CGDisplayIsAsleep(CGMainDisplayID()) != 0 },
        strip: {
            let ids = DisplayLocator.onlineDisplayIDs()
            guard let id = ids.first(where: {
                CGDisplayVendorNumber($0) == Hardware.displayVendorID && CGDisplayModelNumber($0) == Hardware.displayModelID
            }) else { return nil }
            let pixelSize = CGDisplayCopyDisplayMode(id).map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) }
            return DisplayScaler.Strip(id: id, bounds: CGDisplayBounds(id), pixelSize: pixelSize ?? .zero,
                                       isRotated: CGDisplayRotation(id) != 0, mirrored: CGDisplayMirrorsDisplay(id))
        },
        displays: { Set(DisplayLocator.onlineDisplayIDs()) },
        mainBounds: { CGDisplayBounds(CGMainDisplayID()) },
        makeDisplay: { size in
            TSVirtualDisplay(named: Hardware.enlargedDesktopName,
                             vendorID: Hardware.enlargedDesktopVendorID,
                             productID: Hardware.enlargedDesktopProductID,
                             serialNumber: 1,
                             sizeInMillimeters: Hardware.panelSizeMM,
                             sizeInPoints: size,
                             refreshRate: Hardware.panelRefreshRate)
                .map { DisplayScaler.Held(id: $0.displayID, object: $0) }
        },
        isOnline: { CGDisplayIsOnline($0) != 0 },
        currentMode: { TSCurrentDisplayMode($0) },
        mirror: { strip, display, origin in
            configure { config in
                CGConfigureDisplayMirrorOfDisplay(config, strip, display) == .success
                    && CGConfigureDisplayOrigin(config, display, Int32(origin.x), Int32(origin.y)) == .success
            }
        },
        place: { CGDisplayBounds($0).origin },
        move: { display, origin in
            configure { CGConfigureDisplayOrigin($0, display, Int32(origin.x), Int32(origin.y)) == .success }
        },
        unmirror: { strip in
            configure { CGConfigureDisplayMirrorOfDisplay($0, strip, kCGNullDirectDisplay) == .success }
        },
        setMode: { strip, mode in
            configure { TSConfigureDisplayMode($0, strip, mode) == .success }
        },
        after: { delay, work in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) },
        now: { ProcessInfo.processInfo.systemUptime }
    )

    /// One change of the display configuration, for this login session only: macOS stores nothing
    /// of it, so nothing is left behind by an app that is gone.
    private static func configure(_ changes: (CGDisplayConfigRef) -> Bool) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard changes(config) else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .forSession) == .success
    }
}
