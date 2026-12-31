import CoreGraphics
import Foundation
@testable import TouchStripKit

/// The displays of a Mac as far as `DisplayScaler` asks about them, with a clock that only moves
/// when told to. It behaves as the strip was seen to: mirroring puts the panel into a mode of the
/// size of the mirrored desktop, and once the display made here is gone the strip is back in its
/// own mode.
final class ScalerWorld {
    static let stripID: CGDirectDisplayID = 5
    static let displayID: CGDirectDisplayID = 21
    static let nativeMode: Int32 = 28
    static let mirroredMode: Int32 = 74
    static let nativeSize = CGSize(width: 2560, height: 720)
    static let mirroredSize = CGSize(width: 3840, height: 1080)
    static let place = CGRect(x: -2560, y: 262, width: 2560, height: 720)

    static var stripAlone: DisplayScaler.Strip {
        DisplayScaler.Strip(id: stripID, bounds: place, pixelSize: nativeSize, isRotated: false,
                            mirrored: kCGNullDirectDisplay)
    }

    var strip: DisplayScaler.Strip? = ScalerWorld.stripAlone
    var main = CGRect(x: 0, y: 0, width: 1512, height: 982)
    var isAvailable = true
    /// True while the displays sleep.
    var isAsleep = false
    var refusesDisplay = false
    var displayComesOnline = true
    /// False for a macOS that does not tell the number of the mode the strip is in.
    var knowsTheMode = true
    /// False for a macOS that does not tell the size of that mode.
    var tellsTheSize = true
    /// A number that macOS tells whatever mode the strip is in.
    var staleMode: Int32?
    /// False for a macOS that undoes the mirroring as soon as it is made.
    var keepsTheMirror = true
    /// False for a strip that stays in the mode of the mirror after the display is gone.
    var returnsToItsMode = true
    /// Where macOS puts a display it knows no place for: beside the main display.
    static let newPlace = CGPoint(x: 1512, y: 0)
    /// Where the display made here is.
    var displayPlace = ScalerWorld.newPlace
    /// False for a macOS that will not have the display where it is moved to.
    var movesTheDisplay = true
    /// The displays that are connected besides the strip and the one made here.
    var others: Set<CGDirectDisplayID> = [1]

    /// What macOS does in return, for a test that needs more than the switches above.
    var whenMade: (() -> Void)?
    var whenMirrored: (() -> Void)?
    var whenGone: (() -> Void)?
    /// How often the strip was looked at.
    private(set) var looks = 0

    /// Every change asked for, in order.
    private(set) var log: [String] = []
    /// When each of them was asked for.
    private(set) var times: [TimeInterval] = []
    private(set) var displaysMade = 0
    private(set) var displaysGone = 0
    private(set) var time: TimeInterval = 0
    private var online: Set<CGDirectDisplayID> = []
    private var scheduled: [(at: TimeInterval, work: () -> Void)] = []

    var isDisplayThere: Bool { displaysMade > displaysGone }
    /// For tests that do not look into TouchStripKit.
    var showsTheEnlargedDesktop: Bool { strip?.mirrored == Self.displayID && strip?.pixelSize == Self.nativeSize }
    var isStripAsItWas: Bool { strip == Self.stripAlone }

    /// Lets go of the display when the scaler does.
    private final class Token {
        private let gone: () -> Void
        init(gone: @escaping () -> Void) { self.gone = gone }
        deinit { gone() }
    }

    func scaler() -> DisplayScaler {
        DisplayScaler(system: system)
    }

    private func note(_ text: String) {
        log.append(text)
        times.append(time)
    }

    private var system: DisplayScaler.System {
        DisplayScaler.System(
            isAvailable: { self.isAvailable },
            isAsleep: { self.isAsleep },
            strip: {
                self.looks += 1
                var strip = self.strip
                if !self.tellsTheSize { strip?.pixelSize = .zero }
                return strip
            },
            displays: { self.others.union(self.online).union(self.strip.map { [$0.id] } ?? []) },
            mainBounds: { self.main },
            makeDisplay: { size in
                guard !self.refusesDisplay else { return nil }
                self.note("make \(Int(size.width)) x \(Int(size.height))")
                self.displaysMade += 1
                if self.displayComesOnline { self.online.insert(Self.displayID) }
                self.displayPlace = Self.newPlace
                self.whenMade?()
                return DisplayScaler.Held(id: Self.displayID, object: Token { [weak self] in self?.displayWent() })
            },
            isOnline: { self.online.contains($0) },
            currentMode: { _ in
                guard self.knowsTheMode else { return -1 }
                if let stale = self.staleMode { return stale }
                return self.strip?.pixelSize == Self.mirroredSize ? Self.mirroredMode : Self.nativeMode
            },
            mirror: { strip, display, origin in
                self.note("mirror \(strip) onto \(display) at \(Int(origin.x)), \(Int(origin.y))")
                if self.keepsTheMirror {
                    self.strip?.mirrored = display
                    self.strip?.pixelSize = Self.mirroredSize
                    if self.movesTheDisplay { self.displayPlace = origin }
                }
                self.whenMirrored?()
                return true
            },
            place: { _ in self.displayPlace },
            move: { display, origin in
                self.note("move \(display) to \(Int(origin.x)), \(Int(origin.y))")
                if self.movesTheDisplay { self.displayPlace = origin }
                return true
            },
            unmirror: { strip in
                self.note("unmirror \(strip)")
                self.strip?.mirrored = kCGNullDirectDisplay
                self.strip?.pixelSize = self.returnsToItsMode ? Self.nativeSize : Self.mirroredSize
                return true
            },
            setMode: { strip, mode in
                self.note("mode \(mode) on \(strip)")
                if mode == Self.nativeMode { self.strip?.pixelSize = Self.nativeSize }
                return true
            },
            after: { delay, work in self.scheduled.append((self.time + delay, work)) },
            now: { self.time }
        )
    }

    private func displayWent() {
        note("gone")
        displaysGone += 1
        online.remove(Self.displayID)
        if strip?.mirrored == Self.displayID { strip?.mirrored = kCGNullDirectDisplay }
        if returnsToItsMode, strip?.mirrored == kCGNullDirectDisplay { strip?.pixelSize = Self.nativeSize }
        whenGone?()
    }

    /// Runs what is scheduled, in order, moving the clock along, until nothing is left.
    func settle() {
        var steps = 0
        while let next = scheduled.indices.min(by: { scheduled[$0].at < scheduled[$1].at }), steps < 500 {
            let (at, work) = scheduled.remove(at: next)
            time = max(time, at)
            work()
            steps += 1
        }
    }

    /// Runs what is scheduled within that time, in order, and moves the clock to its end.
    func run(for seconds: TimeInterval) {
        let end = time + seconds
        while let next = scheduled.indices.filter({ scheduled[$0].at <= end }).min(by: { scheduled[$0].at < scheduled[$1].at }) {
            let (at, work) = scheduled.remove(at: next)
            time = max(time, at)
            work()
        }
        time = end
    }

    /// Time in which nothing happens.
    func pass(_ seconds: TimeInterval) {
        time += seconds
    }
}
