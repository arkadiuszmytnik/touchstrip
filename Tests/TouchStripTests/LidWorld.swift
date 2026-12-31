import Foundation
@testable import TouchStripKit

/// A Mac as far as `ClosedLid` asks about it, with a clock that only moves when a test says so.
/// It begins as a MacBook with its lid open and the strip next to its own display.
@MainActor final class LidWorld {
    var lid = Lid.open
    var isAsleep = false
    var displays: [ClosedLid.Display] = [.builtIn, .strip]
    var takesSleep = true
    /// How often the Mac was put to sleep, also where it refused.
    private(set) var sleeps = 0
    /// How often the displays were looked at.
    private(set) var looks = 0
    private var onLidMoved: (() -> Void)?
    private var time: TimeInterval = 0
    private var scheduled: [(at: TimeInterval, work: () -> Void)] = []
    /// Kept for as long as the world: what waits for its time holds them weakly, as the app does,
    /// and a test that expects nothing to happen must not pass because nobody is left.
    private var made: [ClosedLid] = []

    func closedLid() -> ClosedLid {
        let closedLid = ClosedLid(system: ClosedLid.System(
            lid: { self.lid },
            isAsleep: { self.isAsleep },
            displays: {
                self.looks += 1
                return self.displays
            },
            watchLid: { self.onLidMoved = $0 },
            sleep: {
                self.sleeps += 1
                // A Mac that sleeps has its displays asleep until something wakes it.
                if self.takesSleep { self.isAsleep = true }
                return self.takesSleep
            },
            after: { delay, work in self.scheduled.append((self.time + delay, work)) }
        ))
        made.append(closedLid)
        return closedLid
    }

    var isWatched: Bool { onLidMoved != nil }

    /// The lid is moved, and macOS tells.
    func move(_ lid: Lid) {
        self.lid = lid
        onLidMoved?()
    }

    /// The lid is closed and the built-in display is gone with it. All that macOS tells is that
    /// the lid moved.
    func closeTheLid() {
        displays.removeAll { $0 == .builtIn }
        move(.closed)
    }

    /// A display besides the strip is connected. Nothing tells of it by itself.
    func connectAnotherDisplay() {
        displays.insert(.other, at: 0)
    }

    /// And taken away again, of which nothing tells by itself either.
    func disconnectAnotherDisplay() {
        displays.removeAll { $0 == .other }
    }

    /// Runs what is scheduled within that time, in order, and moves the clock to its end.
    func run(for seconds: TimeInterval) {
        let end = time + seconds
        while let next = scheduled.enumerated().filter({ $0.element.at <= end }).min(by: { $0.element.at < $1.element.at }) {
            scheduled.remove(at: next.offset)
            time = next.element.at
            next.element.work()
        }
        time = end
    }

    /// Long enough for the look after the last sign of a change.
    func settle() {
        run(for: ClosedLid.settling)
    }

    /// Long enough for the second look as well, the one that takes the displays at their word.
    func rest() {
        run(for: ClosedLid.settling + ClosedLid.confirming)
    }
}
