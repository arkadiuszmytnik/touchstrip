# TouchStrip design

TouchStrip is a menu bar app that makes the touch layer of a 14.5 inch 2560 x 720 strip display
(sold as the Xeneon Edge) usable on macOS. It also sets the brightness of the strip from its menu
and enlarges the picture, which macOS draws too small to read in comfort. It runs entirely in user
space: no kernel extension, no DriverKit, no paid developer account, no hardware or firmware
modification.

The goal is narrow on purpose: make the strip a good home for the native macOS desktop widgets.
TouchStrip does not draw its own dashboard.

## 1. Facts the design rests on

All of this was measured on one unit with macOS 27.2.1 on Apple Silicon. See `docs/hardware.md`.

- The touch controller is a separate USB HID device (vendor `0x27C0`, product `0x0859`) with three
  interfaces: a multi-touch digitizer, an absolute mouse and a vendor interface.
- On macOS only the absolute mouse interface sends data: input report `0x07`, 7 bytes, 125 Hz while a
  finger is down, one final report with the button bit cleared on lift-off. The digitizer stays
  silent, also with two fingers down. TouchStrip is therefore a single-finger driver.
- macOS treats that interface as a mouse with absolute coordinates and does not bind it to the strip,
  so untreated touches land on the wrong display.
- Opening the device with `kIOHIDOptionsTypeSeizeDevice` from an unprivileged process works and
  stops macOS from acting on the reports.
- Raw coordinates are linear in the panel: X `0...16383` left to right, Y `0...9599` top to bottom.
  The controller has been seen to send X = 16384, one above its declared maximum.

## 2. Architecture

```
USB HID report 0x07
      |  TouchDevice (Kit)            seize, deliver raw bytes + timestamp on the main run loop
      v
TouchReportParser (Core)             bytes -> TouchSample
      v
Calibration (Core)                   UnitPoint -> corrected UnitPoint
      v
DisplayMapper (Core)                 UnitPoint + DisplayGeometry -> global CGPoint
      v                               geometry comes from DisplayLocator (Kit)
GestureRecognizer (Core)             samples over time -> [GestureAction]
      v                               (the four Core stages are bundled as TouchPipeline)
ActionPerformer (App)                actions -> EventInjector calls, momentum timer
      v
EventInjector (Kit)                  CGEvent mouse and scroll events, cursor restore
```

Four SwiftPM targets:

| Target | Role | Depends on |
|---|---|---|
| `TouchStripCore` | Pure logic. Foundation and CoreGraphics value types only. Fully unit tested. | nothing |
| `PrivateDisplay` | Objective-C. The parts of CoreGraphics without a public header that the enlarged picture needs, looked up by name at run time. | nothing |
| `TouchStripKit` | Thin macOS adapters around IOKit HID, the display's I2C channel, Quartz Display Services, Quartz Event Services. | `PrivateDisplay` |
| `TouchStrip` | Executable: menu bar app and command line subcommands. Wires Core and Kit. | Core and Kit |

Core and Kit do not depend on each other. Gesture and coordinate logic lives in Core. Kit code is
kept small because it can only be verified on real hardware. The few decisions in Kit and in the app
that need no hardware (cursor restore, momentum sequencing, when to seize, signal handling, the
brightness exchange and write coalescing, the loop that keeps the enlarged picture, what a
closed lid leads to) are
covered by a second test target, `TouchStripTests`, which posts no events.

Shared value types are defined in `Sources/TouchStripCore/Contract.swift` and
`Sources/TouchStripKit/Contract.swift`. Those two files are the contract between modules.

Threading: touch handling runs on the main thread, HID callbacks are scheduled on the main run loop.
The one exception is brightness: a DDC/CI exchange blocks for tens of milliseconds, so the menu app
runs it on a serial queue of its own (section 6).

## 3. Gestures

| Finger | Result |
|---|---|
| Tap | Click |
| Tap, tap | Double click (click count 2), further taps keep counting |
| Move soon after touching down, even slowly | Scroll, content follows the finger, with momentum after a flick |
| Hold still, then lift | Right click |
| Hold still for 1.5 s | Right click while the finger is still down |
| Hold still, then move | Drag (primary button held) |

A click is posted when the finger lifts, not when it lands. Landing cannot post a mouse-down because
the touch may still turn into a scroll. Taps on this panel last 30 to 70 ms, so the delay is not
noticeable.

Touching the strip while a scroll is coasting stops it and does not click.

A long press therefore has three ends. Lifting right clicks. Moving within 1.5 s drags. Waiting
right clicks too, at 1.5 s, because a finger that expects a menu waits for it: in a trial on the
strip the finger rested for 2.5 s and then gave up and moved. The time is not shorter because the
wait before a drag was measured at 0.7 and 1.2 s, and a menu in place of a drag is the worse
mistake. After that right click the rest of the touch does nothing.

After each interaction the cursor is put back where it was, unless the user moved the mouse meanwhile.

## 4. TouchStripCore

### 4.1 TouchReportParser

```swift
public enum TouchReportParser {
    public static let reportID: UInt8 = 0x07
    public static let minimumLength = 6
    public static func parse(_ bytes: UnsafeBufferPointer<UInt8>) -> TouchSample?
    public static func parse(_ bytes: [UInt8]) -> TouchSample?
}
```

Layout: byte 0 report ID, byte 1 buttons (bit 0 = finger down), bytes 2-3 X little endian,
bytes 4-5 Y little endian, byte 6 wheel (unused, optional).

Rules: return `nil` if fewer than 6 bytes or byte 0 is not `0x07`. Clamp X to `TouchSample.maxX`
and Y to `TouchSample.maxY`.

Test vectors:

| Bytes | Result |
|---|---|
| `07 01 80 03 ca 05 00` | down, x 896, y 1482 |
| `07 00 80 03 ca 05 00` | up, x 896, y 1482 |
| `07 01 00 40 00 00 00` | down, x 16383 (clamped from 16384), y 0 |
| `07 01 ff ff ff ff 00` | down, x 16383, y 9599 |
| `07 01 80 03 ca 05` | down, x 896, y 1482 (6 bytes are enough) |
| `07 01 80 03 ca` | nil |
| `0d 01 80 03 ca 05 00` | nil |
| empty | nil |

### 4.2 Calibration

```swift
public struct Calibration: Equatable, Codable, Sendable {
    public var xScale: Double, xOffset: Double, yScale: Double, yOffset: Double
    public static let identity: Calibration
    public init(xScale: Double, xOffset: Double, yScale: Double, yOffset: Double)
    public func apply(_ p: UnitPoint) -> UnitPoint
    public struct Pair: Equatable, Sendable {
        public var measured: UnitPoint
        public var expected: UnitPoint
        public init(measured: UnitPoint, expected: UnitPoint)
    }
    public static func fit(_ pairs: [Pair]) -> Calibration?
    public var isPlausible: Bool { get }
    public func largestResidual(for pairs: [Pair]) -> UnitPoint
}
```

`apply` computes `x * xScale + xOffset` and `y * yScale + yOffset`, each clamped to `0...1`.

`fit` runs an independent least squares line fit per axis (`expected = scale * measured + offset`).
It returns `nil` when there are fewer than 2 pairs or when the measured values on either axis span
less than 0.05, because a fit from clustered points is meaningless.

`isPlausible` is true when both scales are within `0.95...1.05` and both offsets within
`-0.05...0.05`. The panel is accurate to a few millimetres without calibration, so a larger
correction means a bad tap, not a bad panel.

`largestResidual(for:)` returns, per axis, the largest absolute difference between `apply(measured)`
and `expected`, and `(0, 0)` for an empty array. It exposes a single bad tap that the fit has averaged
into a plausible correction.

Tests: identity leaves points unchanged; clamping; an exact synthetic transform is recovered to
1e-9; four noisy pairs give the least squares line worked out by hand; degenerate inputs return nil;
`isPlausible` at its limits and with each value out of range in turn; `largestResidual` per axis and
for no pairs; fitting the five taps of the capture fixture against their
targets gives scales within `0.97...1.03` and offsets within `-0.02...0.02`.

### 4.3 DisplayMapper

```swift
public enum DisplayMapper {
    public static func globalPoint(for p: UnitPoint, in geometry: DisplayGeometry) -> CGPoint
}
```

With panel point `(u, v)` and logical screen fractions `(s, t)`:

| Rotation | s | t |
|---|---|---|
| `.none` | u | v |
| `.clockwise90` | v | 1 - u |
| `.half` | 1 - u | 1 - v |
| `.clockwise270` | 1 - v | u |

Then `x = bounds.minX + s * bounds.width`, `y = bounds.minY + t * bounds.height`, clamped to
`bounds.minX ... bounds.maxX - 1` and `bounds.minY ... bounds.maxY - 1` so the point is always
inside the display.

Test vectors, bounds `(-2560, 262, 2560, 720)`, `.none`: `(0,0)` gives `(-2560, 262)`,
`(1,1)` gives `(-1, 981)`, `(0.5,0.5)` gives `(-1280, 622)`.
Bounds `(0, 0, 720, 2560)`, `.clockwise90`: `(1,0)` gives `(0, 0)`, `(0,0)` gives `(0, 2559)`,
`(1,1)` gives `(719, 0)`, `(0.5,0.5)` gives `(360, 1280)`.
Bounds `(0, 0, 2560, 720)`, `.half`: `(0,0)` gives `(2559, 719)`.
Bounds `(0, 0, 720, 2560)`, `.clockwise270`: `(0,0)` gives `(719, 0)`, `(1,0)` gives `(719, 2559)`.

`DisplayRotation(displayRotationDegrees:)` translates a `CGDisplayRotation` value. Quartz reports how
far the display itself is turned clockwise (`CGDisplayConfiguration.h`), so the image rotation is the
inverse: 0 gives `.none`, 90 `.clockwise270`, 180 `.half`, 270 `.clockwise90`. Only `.none` has been
verified on hardware, the other three follow from the header and must be checked with the test screen.

### 4.4 GestureRecognizer

```swift
public struct GestureRecognizer {
    public var config: GestureConfig
    public init(config: GestureConfig = GestureConfig())
    public var isIdle: Bool { get }
    public mutating func process(isDown: Bool, point: CGPoint, time: TimeInterval) -> [GestureAction]
    public mutating func markTouchAsCatch()
    public mutating func cancel() -> [GestureAction]
}
```

`point` is the mapped global point, `time` is monotonic seconds. The recognizer is a deterministic
state machine with no timers: the controller streams reports at 125 Hz for as long as the finger is
down, so elapsed time is always read from the samples themselves.

States: `idle`, `touching` (down, not yet moved), `scrolling`, `dragging`, `ignoring` (the finger of a
gesture that was cancelled, or that already right clicked by R16, is still on the glass). `isIdle` is
true in `idle` and `ignoring`, because no finger is being tracked in either.

Rules, where `start` is the first point of the touch, `last` the most recent finger-down point,
`held = time - startTime`, `moved = distance(point, start) > config.moveThreshold`. `strayed` is true
once a finger-down sample with `held < longPressDuration` was further than `holdSlop` from `start`.
`caught` is true once `markTouchAsCatch()` was called for the touch:

| # | State | Sample | Actions | Next |
|---|---|---|---|---|
| R1 | idle | down | none | touching |
| R2 | touching | down, not moved, `caught` or `held < autoRightClickDuration` | none | touching |
| R3 | touching | down, moved, `held < longPressDuration` or `strayed` or `caught` | `scrollBegan(at: start)`, `scrollChanged(delta: point - start)` | scrolling |
| R4 | touching | down, moved, otherwise | `dragBegan(at: start)`, `dragMoved(to: point)` | dragging |
| R5 | touching | up, not `caught`, `held < longPressDuration` | `click(at: last, count: n)` | idle |
| R6 | touching | up, not `caught`, `held >= longPressDuration` | `rightClick(at: last)` | idle |
| R7 | scrolling | down | `scrollChanged(delta: point - last)`, omitted when the delta is zero | scrolling |
| R8 | scrolling | up | `scrollEnded(velocity: v)` | idle |
| R9 | dragging | down | `dragMoved(to: point)`, omitted when the point is unchanged | dragging |
| R10 | dragging | up | `dragEnded(at: last)` | idle |
| R11 | idle | up | none | idle |
| R12 | any but idle | down, more than `staleTouchGap` after the previous sample | the actions `cancel()` would return, then R1 | touching |
| R13 | ignoring | down, otherwise | none | ignoring |
| R14 | ignoring | up | none | idle |
| R15 | touching | up, `caught` | none | idle |
| R16 | touching | down, not moved, not `caught`, `held >= autoRightClickDuration` | `rightClick(at: last)` | ignoring |

Details:

- The point carried by an up sample is ignored. The release report repeats the last coordinates, and
  `last` is the authority.
- Scroll or drag (R3, R4) depends on whether the finger was still while the hold matured, not on when
  it crosses `moveThreshold`. A scroll that starts slowly may cross the threshold only after
  `longPressDuration`, and must not move a window by accident. Straying decides nothing by itself:
  a finger that never crosses `moveThreshold` clicks or right clicks as usual, and one that strays
  early and comes back still scrolls when it moves on.
- R16 gives the right click to a finger that keeps still, without the lift. `last` includes the
  sample that triggered it. The click chain is broken as for R6. The state becomes `ignoring`, so
  that the rest of the touch, such as sliding towards a menu item, does nothing and the lift does
  not click. Straying does not matter, as for R6. It needs no timer, because the controller keeps
  reporting a resting finger: if the reports stop instead, R12 applies and nothing is clicked.
  Scrolling and dragging fingers never right click, however long they rest.
- `markTouchAsCatch()` has an effect only while `touching`. The host calls it right after the first
  sample of a touch that landed while momentum scrolling was running. Such a touch can only scroll,
  whatever the hold time, and lifting it does nothing (R15), so stopping a coasting scroll with a
  finger does not also click what is under it. The mark ends with the touch.
- Click count (R5): `n = previous count + 1` if the previous gesture was a click, this touch started
  at most `doubleTapInterval` after that click was emitted, and `last` is within `doubleTapDistance`
  of the previous click point. Otherwise `n = 1`. A right click, scroll, drag, caught touch or
  `cancel()` breaks the chain.
- Velocity (R8): take the finger-down samples of the scroll whose time is within `velocityWindow`
  of the last finger-down sample. If there are at least two and they span at least 0.016 s,
  `v = (newest point - oldest point) / (newest time - oldest time)`. Otherwise `v = .zero`. A finger
  that stops before lifting therefore yields zero and no momentum. When scrolling begins (R3), the
  samples older than the last one still within `holdSlop` of `start` are dropped, and that last still
  sample is kept as the origin. A rest before a flick therefore does not dilute the velocity.
- `cancel()`: scrolling gives `[scrollEnded(velocity: .zero)]`, dragging gives `[dragEnded(at: last)]`,
  the other states give `[]`. The click chain is broken. If a finger was being tracked, the state
  becomes `ignoring`: the finger may still be on the glass, and without this its next report would
  begin a new touch whose lift clicks. `idle` and `ignoring` stay as they are.
- While `ignoring`, the previous sample of R12 is the last one received, ignored samples included.
- R12 finishes the old gesture without entering `ignoring`: the sample belongs to a new finger, so its
  touch starts at once.

Tests (synthetic samples at 8 ms spacing unless stated):

1. Tap: 5 down samples at one point, then up. Exactly `[click(count: 1)]` at that point.
2. Repeated taps: the next touch starts 150 ms after the previous click. Counts 1, 2, 3, 4.
3. Second tap 400 ms later, or 60 points away: count 1 again.
4. Long press: down for 600 ms without moving, then up. Exactly `[rightClick]`.
5. Jitter: movement of 10 points during a 60 ms tap still gives a click, at the last down point.
6. Scroll: down at (100,100), reaching (100,130) after 48 ms. `scrollBegan(at: (100,100))`,
   `scrollChanged(delta: (0,30))`; later samples give one `scrollChanged` each; zero deltas are skipped.
7. Velocity: constant 500 points per second along x gives `scrollEnded` with vx within 5 percent of
   500 and vy 0. The same scroll followed by 150 ms without movement before lifting gives zero.
8. Drag: 500 ms still, then movement. `dragBegan(at: start)`, `dragMoved` per sample, `dragEnded(at: last)`.
9. A click after a scroll or a right click has count 1.
10. Stale gap: a touch with no up sample, then a down sample 300 ms later elsewhere: the first
    gesture is cancelled cleanly and the new touch behaves normally.
11. `cancel()` in every state, and `isIdle` after it.
12. An up sample while idle gives nothing.
13. Slow start: 250 ms still, then 60 points per second, scrolls. Straying early and coming back still
    scrolls when the finger moves on, and right clicks when it lifts after the hold. Straying only
    after `longPressDuration` still drags.
14. Catch: lifting gives nothing after a short and a long hold and breaks the click chain; moving
    scrolls after a short and a long hold; marking has no effect while idle or dragging; the touch
    after a lost release is not a catch.
15. After `cancel()` in every state with a finger down, the rest of the touch gives nothing and the next
    touch is normal. A second `cancel()` keeps ignoring, a stale gap starts a new touch, `cancel()`
    while idle ignores nothing.
16. Velocity after a rest: 200 ms still, then 48 ms at 750 points per second, reports 750. The last
    sample within `holdSlop` is the origin.
17. The default `GestureConfig` values; `moveThreshold` along both axes and the diagonals; the exact
    limits of the rule table, including `holdSlop`.
18. Keeping still: 1.4 s give nothing, the next 0.2 s give exactly one `rightClick` at the last
    point, and the rest of the touch (resting, moving, lifting) gives nothing; the next tap clicks
    with count 1 even inside the double tap interval. A drag may still begin after 1.2 s. A drag,
    a scroll or a catch that rests for 2 s does not right click. The limit is inclusive, a lift
    just before it right clicks once, and a pause in the reports is no hold.

Replay of `Fixtures/capture-2026-12-30.json` (see section 7) with identity calibration and bounds
`(-2560, 262, 2560, 720)`:

- Steps 1 to 5: exactly one `click(count: 1)` each, within 30 points of the step's target.
- Step 6 (slow swipe across the panel): `scrollBegan`, many `scrollChanged`, one `scrollEnded`.
  The deltas sum to x 2557 and y 37, each within 2 points. Lift-off velocity x is between 340 and 570.
- Step 7 (two fingers): one scroll gesture whose deltas sum to x 337 within 3 points. The recognizer
  ends idle.

Replay of `Fixtures/capture-2026-12-30-gestures.json` in one pass, with the same calibration and
bounds and the default `GestureConfig`. Points are within 2 points of the values given:

- Steps 1, 2, 3 and 7: exactly one click each, with counts 1, 1, 2 and 1. The last is near (-1266, 327).
- Step 4: `dragBegan` near (-261, 873), then `dragMoved` only, then `dragEnded` near (-271, 663).
- Step 5: exactly one `rightClick` near (-2293, 876).
- Step 6: `scrollBegan`, `scrollChanged` whose deltas sum to x 950 and y 57, each within 3 points, then
  `scrollEnded` with a lift-off velocity x between 6000 and 7500.
- The recognizer ends idle.

### 4.5 MomentumScroller

```swift
public struct MomentumScroller {
    public init(velocity: CGVector, decayRate: Double = 4.0, stopSpeed: Double = 30)
    public private(set) var velocity: CGVector
    public var isFinished: Bool { get }
    public mutating func step(dt: TimeInterval) -> CGVector?
}
```

Exponential decay with rate `k = decayRate` per second: over a step of `dt` the scroller travels
`velocity * (1 - exp(-k * dt)) / k` and its velocity becomes `velocity * exp(-k * dt)`.
`isFinished` is true once the speed is below `stopSpeed`. `step` returns `nil` when already finished.

Tests: direction is preserved; speed decreases monotonically; the summed distance for 1000 points
per second with the defaults is within 1 percent of `(1000 - 30) / 4`; zero velocity is finished at
once; `dt = 0` returns a zero vector and changes nothing.

### 4.6 TouchPipeline

```swift
public struct TouchPipeline {
    public var calibration: Calibration
    public var geometry: DisplayGeometry?
    public var recognizer: GestureRecognizer
    public private(set) var lastRawUnitPoint: UnitPoint?
    public init(calibration: Calibration = .identity,
                geometry: DisplayGeometry? = nil,
                config: GestureConfig = GestureConfig())
    public mutating func handle(report bytes: UnsafeBufferPointer<UInt8>, time: TimeInterval) -> [GestureAction]
    public mutating func handle(report bytes: [UInt8], time: TimeInterval) -> [GestureAction]
    public mutating func handle(sample: TouchSample, time: TimeInterval) -> [GestureAction]
    public mutating func markTouchAsCatch()
    public mutating func reset() -> [GestureAction]
}
```

The whole chain as one pure value: parse, calibrate, map, recognize. Reports that do not parse give
`[]`. While `geometry` is `nil` (target display unknown) samples are dropped and give `[]`.
`lastRawUnitPoint` is the uncalibrated unit point of the most recent finger-down sample, also while
`geometry` is `nil`; the calibration screen reads it. `markTouchAsCatch()` forwards to the recognizer.
`reset()` returns `recognizer.cancel()`, so the rest of a touch in progress is ignored. Assigning a new `geometry`
or `calibration` does not reset by itself; the host calls `reset()` when the display changes.

Tests: the capture replays of section 4.4 run through `TouchPipeline.handle(report:time:)`;
unparseable reports and a missing geometry give no actions; `lastRawUnitPoint` tracks the finger, with
and without a geometry; `markTouchAsCatch()` reaches the recognizer; the rest of a touch is ignored
after `reset()`.

### 4.7 DDC

```swift
public enum DDC {
    public static let chipAddress: UInt8 = 0x37
    public static let dataAddress: UInt8 = 0x51
    public static let brightness: UInt8 = 0x10
    public static let replyLength = 11
    public static let replyDelay: TimeInterval = 0.05
    public struct Reading: Equatable, Sendable {
        public var current: Int
        public var maximum: Int
        public init(current: Int, maximum: Int)
    }
    public static func readRequest(feature: UInt8) -> [UInt8]
    public static func writeRequest(feature: UInt8, value: Int) -> [UInt8]
    public static func reading(fromReply bytes: [UInt8], feature: UInt8) -> Reading?
}
```

The codec for the DDC/CI messages that read and set one VCP feature. It does no I/O: the caller moves
the bytes over I2C (chip address `0x37`, data address `0x51`) and waits `replyDelay` (50 ms) between a
request and its reply and between two messages.

A read request is `82 01 feature checksum` and a write request is `84 03 feature high low checksum`,
where the checksum is `0x6E` xor `0x51` xor all preceding bytes. The value of a write is clamped to
`0...65535`.

A reply is 11 bytes: source `0x6E`, length `0x88`, opcode `0x02`, result code, feature, type, maximum
(big endian), current (big endian) and a checksum equal to `0x50` xor bytes 0 to 9. Bytes after the
eleventh are ignored. `reading(fromReply:feature:)` returns `nil` for a short reply, a wrong source
address, length byte or opcode, a non-zero result code, another feature, a bad checksum, or a maximum
of 0, from which no slider can be built. A silent bus (all zeros) is therefore rejected.

Test vectors from the panel: brightness `6E 88 02 00 10 00 00 64 00 14 D4` reads 20 of 100, contrast
`6E 88 02 00 12 00 00 64 00 21 E3` reads 33 of 100.

## 5. TouchStripKit

Each type is small and has a single job. The cursor bookkeeping (`CursorMemory` and `CursorCloak`,
both internal) has unit tests, and so has `EventInjector`, on a stand-in for what it asks of
macOS. The rest needs the hardware.

```swift
public final class TouchDevice {
    public init(vendorID: Int = Hardware.touchVendorID, productID: Int = Hardware.touchProductID)
    public var onReport: ((UnsafeBufferPointer<UInt8>, TimeInterval) -> Void)?
    public var onStateChange: ((TouchDeviceState) -> Void)?
    public private(set) var state: TouchDeviceState
    public func start()
    public func stop()
}
```

- `IOHIDManager` matching vendor and product, scheduled on the main run loop, opened with
  `kIOHIDOptionsTypeSeizeDevice`. Reports from every interface are passed on unfiltered, first byte
  is the report ID. The timestamp is the time the report was received, as supplied by
  `IOHIDManagerRegisterInputReportWithTimeStampCallback`, converted to seconds. Stamping reports
  when the callback runs would be wrong: after a busy moment on the main thread the queued reports
  arrive in a burst, which would turn a slow movement into a flick and a long press into a tap.
- State is decided by the mouse interface alone (usage page `0x01`, usage `0x02`), because it is the
  only one that sends reports. It is `.disconnected` while no mouse interface is attached, `.seized`
  when opening it with `IOHIDDeviceOpen` succeeded and `.failed(code)` when it failed. The results of
  `IOHIDManagerOpen` and of the digitizer and vendor interfaces are ignored.
- A failed open is retried every 2 seconds, except `kIOReturnNotPermitted`: it means Input Monitoring
  is missing, so retrying cannot succeed and each attempt would request the permission again. The host
  restarts the device when it sees the permission arrive, which on macOS 27.2.1 only a newly started
  app does (see `StatusMenu` below). After the system wakes from sleep
  (`NSWorkspace.didWakeNotification`) the manager is closed and reopened so the seize is taken again.
- Before a live manager is closed and reopened, the state goes to `.disconnected`, so the host ends
  the gesture in flight. Without this a release report lost during the reopen would leave a button
  held down.
- `stop()` releases the device so macOS takes over again.

```swift
public final class DisplayLocator {
    public init(vendorID: UInt32 = Hardware.displayVendorID, modelID: UInt32 = Hardware.displayModelID)
    public func current() -> DisplayInfo?
    public static func allDisplays() -> [DisplayInfo]
    public var onChange: (() -> Void)?
    public func startObserving()
    public func stopObserving()
}
```

- Matches online displays by `CGDisplayVendorNumber` and `CGDisplayModelNumber`.
- `onChange` fires on the main queue after a display reconfiguration, debounced by 0.3 s.
- A panel that mirrors another display (`CGDisplayMirrorsDisplay`) shows that display's desktop.
  `DisplayInfo.desktopID` names it, and `bounds` are its bounds, so touches land in the picture
  the panel shows. A mirroring panel still reports bounds of its own, with the size of its own
  mode, which is not where its picture is: seen on the panel mirroring a virtual display of 1920
  by 540 points, where it reported 2560 by 720. It also has no `NSScreen`, so the overlays open
  on the screen of `desktopID`. Checked with `selftest` under such a mirror; a mirrored display of
  another shape than the panel leaves bars, which the mapping does not know about.

```swift
public enum ScaledDesktop {
    public static func size(forPanel pixels: CGSize) -> CGSize?
    public static func origin(of size: CGSize, inPlaceOf strip: CGRect, nextTo main: CGRect) -> CGPoint
}

public final class DisplayScaler {
    public enum State { case off, changing, on, leftAlone, failed }
    public init()
    public var isAvailable: Bool { get }
    public private(set) var isWanted: Bool
    public private(set) var state: State
    public var onChange: ((State) -> Void)?
    public var onNote: ((String) -> Void)?
    public func setWanted(_ wanted: Bool)
    public func displaysChanged()
    public func displaysDidWake()
    public func systemDidWake()
    public func shutDown()
}
```

The enlarged picture. macOS offers the strip one desktop that fills it, a point for every pixel
(docs/hardware.md, "Modes"), and no public way to add one.

- `ScaledDesktop.size(forPanel:)` is three quarters of the pixels each way, 1920 by 540 for the
  panel. Drawn at double density and scaled down to the panel that is a factor of one and a half,
  the one the scaled resolutions of macOS use. Nil for a size without whole points and for a short
  side under 531 points, below which macOS was not seen to draw at double density, and a refused
  desktop left the process unable to make another.
- `ScaledDesktop.origin(of:inPlaceOf:nextTo:)` puts that desktop inside the place the strip had. On
  each axis a strip before or after the main display keeps the side that faces it. One beside it
  keeps an edge it shares with it, or else its centre, moved as far as needed to go on touching
  the main display where the strip did.
- `DisplayScaler` makes a virtual display of that size (`TSVirtualDisplay` in `PrivateDisplay`,
  around the `CGVirtualDisplay` classes), has the strip mirror it
  (`CGConfigureDisplayMirrorOfDisplay`) and puts it at that origin. macOS then drives the panel in
  a mode of the size of the mirrored desktop, so the mode the panel was in before is asked for
  again by its number (`CGSConfigureDisplayMode`, also without a public header): the panel is back
  at 2560 by 720 and the mirroring stays. Whether that held is read from the public mode of the
  panel.
- Everything is configured for the session (`kCGConfigureForSession`), and the display is there
  only for as long as its object. macOS stores nothing. A process killed while it held the display
  left the strip on its own desktop, in its own mode and place, within a second.
- It is a loop of looking and changing one thing. A step reads how the strip stands and makes at
  most one change, then waits before the next step (1 s after making the display, 1.5 s after a
  change, 2.5 s after removing the display: the waits of the trials). Notifications about the
  displays in between do not bring a step forward. Switched on that is: make the display, mirror,
  mode. Switched off: unmirror, release the display, and the mode once more should macOS not have
  put it back.
- The same loop repairs: after `displaysChanged()`, `displaysDidWake()` and `systemDidWake()` a
  mirroring that is gone is made again, with the place, and a mode that changed is asked for
  again. The mirroring comes first, since it changes the mode. The two that tell of waking look
  2 s later, since the displays come back one by one, and put off a look that was due sooner:
  half a second after one waking the strip was not listed at all, and a look then would have
  released its display. Only the Mac waking up is a new start for what was given up.
- Nothing is looked at while the displays sleep (`CGDisplayIsAsleep` of the main display). Asked
  from another process, a sleeping strip reported no mirroring, and had it again on waking: a look
  in that time would make it again for nothing. macOS sent no notice of a change when the displays
  went dark, so `NSWorkspace.screensDidWakeNotification` is what brings the next look.
- Whether the panel is in its own mode is read from the size of its public mode. Where macOS
  tells none, the number of the mode decides (`CGSGetCurrentDisplayMode`). That is not a corner:
  after the displays had slept, `CGDisplayCopyDisplayMode` gave the running app nothing for the
  strip for as long as it was looked at, 16 s, with the strip in its own mode all the while. Read
  as a size of zero, that was taken for another mode, asked for four times, and the picture given
  up, every time the displays went dark. Where neither is told, nothing is changed: it is looked
  at ten more times, 1.5 s apart, with the state left as it was, and then taken to be right.
- The place is kept too. macOS stores none for the display, since everything is set for the
  session, and after a sleep of the Mac had it beside the main display, where a new display goes.
  A display found elsewhere than at the origin worked out at the
  start is moved back (`CGConfigureDisplayOrigin`, which was seen to keep mirroring and mode),
  whoever moved it: nothing tells macOS from the user here, and an earlier version that tried to
  by the clock could learn a wrong place for good. So the enlarged desktop cannot be arranged
  while it is shown, only the strip, with the picture switched off. Moves have a count of their
  own, three, anew after a minute without one, by `setWanted` and by the Mac waking up, so a place
  takes nothing from the changes the picture may need. A place the display keeps coming back to is
  remembered and left to it until the Mac wakes up, the mirroring is made again, a new display is
  made or other displays are connected than there were: a place can be refused for a neighbour
  that is not back yet. Nothing is moved while the bounds of the main display are not those of
  the start, as with another main display, another resolution of it, or a closed lid, when the
  enlarged desktop is the main display itself. The place then says nothing and is left to macOS.
- No chain of changes goes on without end, since each one blanks the strip. Six changes are
  allowed, counted anew after a minute without one, so what macOS undoes once in a while is
  repaired every time and what it undoes at once ends in `failed`. Three displays are allowed in
  the same way, counted anew after a minute without making one, by `setWanted` and by waking up,
  but not by the strip coming back: a strip that drops out whenever its display is made would
  otherwise get one after another. `failed` also ends a display that does not come online within
  5 s, one that macOS refuses, and a panel whose mode number cannot be read. It is left by
  `setWanted`, by the strip being plugged in again and by the Mac waking up.
- Left alone, state `leftAlone` while it is wanted: a rotated strip (never tried), a strip that
  mirrors a display of the user's choosing, and a strip in another mode than the panel's own,
  2560 by 720 with a point for every pixel (`Hardware.panelPixelSize`). macOS lists other modes
  for the strip, of another shape or at double density already, and none was tried. All three
  also hold when chosen while the enlarged picture is on: the display is released, and a rotated
  strip is not asked for its old mode. A strip that is not connected has its display released
  too, and the state is `off`.
- All of macOS it uses goes through `DisplayScaler.System` (internal), closures that the tests
  replace with `ScalerWorld`, played displays with a clock that moves only when told. The tests
  hold the order and timing of the changes and every way out of it. What macOS really answers was
  tried by hand with `TouchStrip enlarge`, and around sleep with the app itself and its trace:
  `onNote` gets a line for every look and every change, put together only where it is set.
- `PrivateDisplay` names no private class or function at link time. The classes are found with
  `NSClassFromString` and asked whether they answer every message sent to them, the two functions
  with `dlsym`. Where any is missing, `isAvailable` is false and nothing else changes. Making the
  display is wrapped in `@try`, which is why this part is Objective-C.

```swift
public enum Lid: Equatable, Sendable {
    case none      // a Mac without a lid
    case open
    case closed
    public static func read() -> Lid
}

public final class LidObserver {
    public init()
    public var onChange: (() -> Void)?
    @discardableResult public func start() -> Bool
    public func stop()
}

public final class ClosedLid {
    public init()
    public var onNote: ((String) -> Void)?
    public var usesStrip: Bool
    public var isSessionActive: Bool
    public var hasLid: Bool { get }
    public func start()
    public func displaysChanged()
    public func willSleep()
    public func didWake()
}
```

- A MacBook with its lid closed stays awake while a display is connected, and macOS moves the
  whole desktop to it. With the strip as the only display that makes a strip of widgets the one
  screen of the Mac. `ClosedLid` puts the Mac to sleep then, unless `usesStrip` is set, which is
  the user's choice under Settings and off by default.
- The Mac is put to sleep where all of this holds: `usesStrip` is off, the session is the one at
  the console, the lid is closed, the displays are awake, the strip is connected, and no display
  is connected besides the strip and the enlarged desktop it mirrors. So nothing is done on a Mac
  without a lid, nothing while the built-in display or another display is there, and nothing
  without the strip, where macOS sleeps by itself. The displays being awake keeps the app from
  sending a Mac back to sleep that is up with dark displays for work of its own, and from ending
  work that was left running behind displays that went dark. The price is a lid closed while the
  displays sleep: that Mac stays awake until they wake.
- Another display may be on its way: after waking the strip is listed at once and a display
  behind a dock seconds later, and a display whose input or power is switched is gone for a
  while. Nothing tells that it is coming. So the strip found alone is taken for the only display
  at the first look only where `ClosedLid` trusts it, and otherwise at a second look 15 s later
  (`confirming`), which any sign of a change calls off. Both looks ask everything anew.
- The trust is earned in one way: a second look with the lid open that finds the displays
  awake, the strip listed, and no display besides it and the built-in one. That is a lid open
  for 16.5 s without a sign of a change. It is lost when the Mac goes to sleep, by itself or
  through this rule, when the Mac or its displays wake up, and whenever another display is
  found or the strip is not: at a look, and already when a change of the displays is told,
  since the look after it may be called off by the next sign and the strip be back by then. A
  strip that has just been connected may have come with a dock and a display behind it, so
  what was earned without the strip would say nothing. It is not there at the start, since
  nothing is known of the time before the app ran. Displays that sleep may have dropped one
  from the list, so what is listed then earns nothing.
- So a MacBook that only ever has the strip is put to sleep 1.5 s after the last sign that
  followed the closing of its lid. One that was just started or woken, one brought closed to a
  desk with a display, and one whose other display went away are put to sleep after 16.5 s of
  the strip alone. Three earlier forms of this rule were given up after review: one look alone
  put a closed MacBook at a desk to sleep while its display was coming back, remembering only
  whether another display had been seen forgot it at the first look with the lid open, and
  trust earned without the strip put a MacBook to sleep that was closed right after docking.
- What this does not see: a display that was plugged in just before the lid was closed, next
  to a strip that was trusted, and is not listed yet. A display that stays unlisted for longer
  than the second look waits. A strip that is gone for less than the 0.3 s for which
  `DisplayLocator` waits for quiet. The first and the last cost one sleep that a key ends, the
  second is what macOS does with no display at all.
- `Lid.read()` gives what the entry `AppleClamshellState` of `IOPMrootDomain` holds, and `none`
  where there is no such entry. The kernel writes it only once a lid has told something
  (`sendClientClamshellNotification` of `IOPMrootDomain.cpp` returns early while no lid exists),
  so a desktop Mac has none. That is read from the source, not checked on such a Mac.
- `LidObserver` asks for the general interest messages of `IOPMrootDomain` and passes on
  `kIOPMMessageClamshellStateChange`, on the main queue. The lid is then read anew, the bits of
  the message are not used.
- It is a loop of the same kind as the one of `DisplayScaler`, only shorter: every sign of a
  change (the lid moved, the displays changed, the Mac or its displays woke up, the choice or
  the session changed, `start()`) starts a wait of 1.5 s (`settling`), and the look is taken
  after the last one. The lid tells before the built-in display is gone, and a Mac that wakes has its displays
  back one by one, so a look at the first sign would see a display that is about to go. A look
  that finds the built-in display still there does nothing, and the change of the displays that
  follows is the next sign.
- A closed MacBook that is woken with a key goes back to sleep after the second look, for as
  long as the lid stays closed and the choice is off. Sleep that macOS refuses is not asked for
  again until the next sign. Nothing is done before `start()`, so the choice of an earlier run
  is taken over first. `willSleep()` calls off every look that waits: the clock of such a look
  stands still while the Mac sleeps, and it could come due before anything has told of the
  waking.
- `isSessionActive` is false while fast user switching has another user at the console, whose
  Mac it then is. The app controller sets it from the notices of `NSWorkspace`, and at launch
  from `CGSessionCopyCurrentDictionary`, since an app started in a session that is not at the
  console, as after an update, gets no notice. The touch controller is not taken in such a
  session either.
- Sleep is `IOPMSleepSystem`, the call behind the Sleep item of the Apple menu, which the user
  at the console may make without a password. On the MacBook Pro of `docs/hardware.md` the
  connection to the power management opened and the interest was registered from an unprivileged
  process, and the call itself was taken.
- All of macOS it uses goes through `ClosedLid.System` (internal), which the tests replace with
  `LidWorld`, a played Mac with a clock that moves only when told. `onNote` gets a line for
  each look, for each wait for a second one and for each sleep, put together only where it is
  set.

```swift
public final class EventInjector {
    public static let eventMarker: Int64 = 0x5453_5450
    public init()
    public var restoresCursor: Bool
    public var hidesCursor: Bool
    public static var canHideCursor: Bool { get }
    public var isCursorHidden: Bool { get }
    public var isPointerUntouched: Bool { get }
    public func revealCursorIfMoved()
    public func revealCursor()
    public func beginGesture()
    public func click(at point: CGPoint, count: Int)
    public func rightClick(at point: CGPoint)
    public func dragBegan(at point: CGPoint)
    public func dragMoved(to point: CGPoint)
    public func dragEnded(at point: CGPoint)
    public func scrollBegan(at point: CGPoint)
    public func scroll(deltaX: Double, deltaY: Double, phase: ScrollPhase)
    public func momentumScroll(deltaX: Double, deltaY: Double, phase: MomentumPhase)
    public func finishInteraction()
}
```

- Events are posted to `.cghidEventTap` and carry `eventMarker` in `.eventSourceUserData`.
- The first call of an interaction remembers the cursor position. `finishInteraction()` warps the
  cursor back if `restoresCursor` is true and the cursor is still within 2 points of where the
  injector last put it. It then forgets the saved position.
- `beginGesture()` is called when a finger lands. If the interaction is still open and the user has
  moved the mouse since the last post, the current position replaces the saved one.
- `isPointerUntouched` is false once the cursor is more than 2 points from where the injector put it.
- With `hidesCursor`, the cursor is out of sight while a gesture has it under the finger. `CursorCloak` (internal)
  decides when, as plain logic over positions and times that are passed in: the first event a
  gesture posts hides the cursor, and `finishInteraction()` shows it again when it has been put
  back or the user has taken it elsewhere. Left under the finger, which is what happens without
  `restoresCursor`, it stays hidden until the mouse moves it, like the pointer of a tablet with a
  mouse attached. `revealCursorIfMoved()` is that check, for the caller to make now and then
  while `isCursorHidden`: a cursor more than 2 points from where it was put has been moved by the
  user and is shown for the rest of the gesture. For 50 ms after an event that places the cursor
  the check concludes nothing, because posting is asynchronous and the cursor may still be on its
  way. A scroll event leaves the cursor where it is and starts no such wait, or a finger that goes
  on scrolling would hold back the hand on the mouse. Every hide is
  followed by exactly one show, which matters because the window server counts them; a test runs
  every order of six steps to hold that. `revealCursor()` shows it whatever the state, for a
  switched off option and for quitting.
- macOS lets only the frontmost app hide the cursor, and this one never is in front.
  `CursorVisibility` (internal) asks the window server for the right to do it from the background
  by setting the property `SetsCursorInBackground` on its own connection
  (`_CGSDefaultConnection`, `CGSSetConnectionProperty`, both resolved with `dlsym` at run time),
  then uses the public `CGDisplayHideCursor` and `CGDisplayShowCursor`. Without the property a
  hide from the background does nothing. Checked on macOS 27.2 by comparing two pictures of the
  strip, taken with `screencapture -C` (which draws the cursor) during a swipe from the command
  line: with hiding the pictures are the same, without it they differ by the cursor. That is the
  check to repeat: `CGCursorIsVisible` read from another process was seen to answer 0 for minutes
  while the cursor was on screen. Where a function is missing or the window server refuses,
  `canHideCursor` is false, nothing is hidden and the menu does not offer the switch.
- What the injector asks of macOS (the cursor position, posting, warping, hiding and showing the
  cursor, the clock) goes through `EventInjector.System` (internal), a set of closures with the
  real calls as `System.live`. The tests put their own there and hold the order of events, warps
  and cursor changes that the pieces above only promise one by one.
- `click`: mouse moved to the point, left down, left up, both with `.mouseEventClickState = count`.
- `rightClick`: mouse moved, right down, right up.
- Drag: left down at the start point, `leftMouseDragged` per move, left up at the end. Each
  `leftMouseDragged` event carries the movement since the previous mouse event in
  `mouseEventDeltaX` and `mouseEventDeltaY`, computed as the rounded new coordinate minus the rounded
  previous one, so that slow drags neither lose nor gain distance, because some views drag by delta.
- `scrollBegan(at:)` moves the pointer to the point so that scroll events reach the view under the finger.
- `scroll` posts a pixel-unit scroll wheel event with two axes, marked continuous, with the scroll
  phase set. Positive `deltaY` moves content down, positive `deltaX` moves content right, which is
  what following a finger needs. Fractional remainders are carried over between events so slow
  movement is not lost to integer rounding.
- `momentumScroll` does the same with the momentum phase set and the scroll phase cleared.

```swift
public final class DisplayChannel {
    public init?(vendorID: UInt32 = Hardware.displayVendorID, productID: UInt32 = Hardware.displayModelID)
    public func write(_ bytes: [UInt8], chip: UInt8, address: UInt8) -> Bool
    public func read(count: Int, chip: UInt8, address: UInt8) -> [UInt8]?
}
```

- The I2C channel to one external display. It moves raw bytes and knows nothing about DDC/CI
  messages, so Kit stays independent of Core. `write` takes the 7-bit chip address and the data
  address, `read` returns the raw bytes without checking them. The caller keeps the DDC/CI timing: at
  least 40 ms between a request and reading the reply, and at least 50 ms after a set before the next
  message.
- Apple Silicon has no public API for DDC/CI. The private IOKit functions
  `IOAVServiceCreateWithService`, `IOAVServiceReadI2C` and `IOAVServiceWriteI2C` are resolved with
  `dlsym` at run time. If one is missing, `init` returns `nil` and the rest of the app, touch
  included, keeps working.
- Display selection: the `IOMobileFramebufferShim` whose `DisplayAttributes.ProductAttributes` carry
  `LegacyManufacturerID` and `ProductID` of the strip names the display controller through its parent
  entry. The channel uses the `DCPAVServiceProxy` with `Location` = `External` whose parent entry
  name starts with that name and a colon. With no match there is no fallback to another display.
- The type does no locking: its owner uses it from one serial queue. A channel is bound to the
  connection it was opened on, so the owner opens a new one after a display reconfiguration.

```swift
public enum Permissions {
    public static var accessibility: PermissionStatus { get }
    public static func promptForAccessibility()
    public static var inputMonitoring: PermissionStatus { get }
    @discardableResult public static func requestInputMonitoring() -> Bool
    public enum SettingsPane { case accessibility, inputMonitoring }
    public static func openSettings(_ pane: SettingsPane)
}
```

- Accessibility: `AXIsProcessTrusted` and `AXIsProcessTrustedWithOptions`.
- Input monitoring: `IOHIDCheckAccess` and `IOHIDRequestAccess` with `kIOHIDRequestTypeListenEvent`.
- `openSettings` opens the matching Privacy and Security pane through its
  `x-apple.systempreferences:` URL.

## 6. App target

Command line:

| Invocation | Behaviour |
|---|---|
| `TouchStrip` | Run the menu bar app |
| `TouchStrip testscreen` | Run the app and open the test screen, as soon as the picture is enlarged where that is switched on |
| `TouchStrip diagnose` | Print device, display, lid, brightness and permission state as text, exit 0 |
| `TouchStrip selftest` | End to end injection test without the touch hardware, exit 0 or 1 |
| `TouchStrip tap X Y` | One synthetic tap on the strip at fractions X and Y of its width and height, through the real pipeline and injector. Tells a controller problem from an app that ignores injected clicks |
| `TouchStrip hold X Y [SECONDS]` | One synthetic touch that rests at that position and lifts: for 0.6 s, which the recognizer takes for a long press and right clicks on the lift, or for the given time from 0.5 to 10 s. From 1.5 s the right click comes while the finger is still down (R16) and the lift adds nothing |
| `TouchStrip swipe X1 Y1 X2 Y2` | One synthetic slide of a finger between two such positions: 0.4 s of even movement, then a rest before the lift so that nothing coasts. Positions closer together than the move threshold plus one point are refused before anything is sent, because the recognizer would take such a touch for a long press |
| `TouchStrip brightness` | Print the brightness of the strip as `Brightness: 20 of 100`, exit 0, or the reason on standard error, exit 1 |
| `TouchStrip brightness N` | Set it to the whole number `N` from 0 to 100, then read it back and print the same line. Any other argument is a usage error |
| `TouchStrip enlarge [SECONDS]` | Run a `DisplayScaler` without the app: enlarge the picture, stay so for 20 seconds or the whole number given, from 1 to 600, switch it off again, and print the strip before, during and after. Exit 1, with the reason, where it cannot be done, did not stay, or the strip is not left as it was |
| `TouchStrip --version`, `--help` | Print and exit |

Types:

- The app owns one `TouchPipeline` (Core). `GestureConfig.forDisplay(bounds:)` sets its distances from
  physical sizes, using `Hardware.panelSizeMM` and the long side of the display in points:
  `moveThreshold` 2 mm, `holdSlop` 1 mm and `doubleTapDistance` 6 mm, so the feel is the same in
  every display mode. `CGDisplayRotation` degrees are translated as described in section 4.3.
- `ActionPerformer`: turns actions into `EventInjector` calls. Scroll deltas go through unchanged in
  sign (content follows the finger) times a user multiplier. On `scrollEnded` with a speed of at
  least 250 points per second it runs a `MomentumScroller` from a 120 Hz timer. A new touch stops
  momentum, and so does moving the mouse, because scroll events follow the cursor. `touchBegan()`
  returns whether it stopped a running momentum; the controller then marks the touch with
  `markTouchAsCatch()`, so the catching finger does not click or drag. `interrupt(_:)` stops
  momentum even when the recognizer's reset returns no actions, which is the normal case while
  coasting. `finishInteraction()` is called when a click, right click, drag or scroll including its
  momentum is over. For as long as the injector reports the cursor hidden, a 30 Hz timer asks it
  to show the cursor again if the user has moved the mouse (`revealCursorIfMoved()`). The timer
  does not run otherwise, and it outlives the interaction, because a cursor left under the finger
  stays hidden.
- `AppController`: starts `TouchDevice` and `DisplayLocator`, keeps the pipeline geometry current,
  publishes status for the menu. What earlier runs stored about gestures (calibration, scroll
  speed, the two cursor switches) is taken over in `applyGestureSettings()` at launch; the
  settings and the performer can be handed in, which is how the tests hold that a switch both
  takes effect and is kept. Disabling, sleep, an inactive session, a device or display change and
  starting a calibration interrupt the performer with the recognizer's reset. A touch that began on
  the calibration screen is discarded as a whole, also what follows after that screen has closed.
  Whether the picture is enlarged is taken over in `applyPictureSetting()`, which hands the
  setting to the `DisplayScaler` (it can be handed in too). The scaler is told about every change
  of the displays and about waking up, and is shut down on quitting, so the strip has its own
  desktop back before the icon leaves the menu bar. A change of its state makes the brightness be
  read anew, since the panel has been through a change of mode. The test screen that
  `TouchStrip testscreen` asks for is opened once the scaler is no longer `changing`
  (`openTestScreenWhenSettled()`): opened at launch it would be closed a second later, when the
  desktop under it changes.
  What a closed lid leads to is taken over in `applyLidSetting()`, which hands the setting to
  the `ClosedLid` and starts it. It can be handed in too, and the tests always hand in a played
  one: the real one would put the Mac to sleep that runs them. It is told about every change of
  the displays, about the Mac going to sleep, about the Mac and its displays waking up, and
  whether the session is the one at the console, at launch (`isAtConsole`) and whenever that
  changes.
  The controller is seized only while touch is enabled, Accessibility is granted and the login
  session is active. Without Accessibility macOS would discard every event and the stock pointer
  behaviour would be gone too. On fast user switching
  (`NSWorkspace.sessionDidResignActiveNotification`) the controller is released, and it is taken
  again when the session becomes active. Both permissions are polled every second while one is
  missing and every 5 seconds while both are granted. A change of the Input Monitoring answer
  reopens the device. On macOS 27.2.1 only Accessibility was seen to change in a running app; the
  Input Monitoring answer stayed as it was until the app was started again (docs/hardware.md,
  "Privacy permissions, as seen here"), which is why the menu offers a restart. `SIGINT` and `SIGTERM`
  terminate the app the normal way, so that an injected drag is released. For as long as it runs, the
  app holds a `ProcessInfo` activity that keeps App Nap away, because a napping app has its timers
  delayed and momentum scrolling and cursor restoring depend on them. Idle system sleep stays allowed.
- `StatusMenu`: `NSStatusItem` with a menu. From the top: whatever needs the user, the brightness
  row, an Enlarge picture switch under it (only where `DisplayScaler.isAvailable`; ticked while it
  is wanted, a dash when it is wanted and not there: failed, or a strip that is left alone), an Enabled switch, a Restore cursor switch, a Hide cursor while touching switch (only where
  the cursor can be hidden, see `EventInjector`), the Settings and Diagnostics submenus, Quit.
  Settings holds what is set up once: Test screen, Calibrate, Reset calibration (enabled while a
  calibration other than identity is stored; it stores identity and applies it at once), Use as
  display with lid closed (only where `ClosedLid.hasLid`, so not on a Mac without a lid), Launch
  at login (only when running from an app bundle, via `SMAppService.mainApp`), Language (only
  for a bundle that carries translations, see `Language`), and Update automatically and Check
  for updates (only for an app that can update itself, see `Updater`).
  Diagnostics holds the whole state as plain lines: controller, display size (of the panel in
  pixels while it shows the enlarged desktop), the two permissions, and the version of an app
  bundle. Every menu gets the layout direction of the
  language shown (`NSUserInterfaceLayoutDirection.ofTexts`): AppKit lays menus out for the
  language the app started in, and the one picked under Settings may run the other way. With 38
  languages the Language submenu is taller than the strip, and AppKit scrolls it.
  `attention(controller:hasDisplay:accessibility:inputMonitoring:)` decides what comes first in
  the menu, so that the state stays out of the way for as long as all is well: a missing
  permission as an item that opens its pane in System Settings, "Granted it? Restart TouchStrip"
  with a missing Input Monitoring, a controller that is not found or cannot be opened, and a
  missing display. Touch that the user switched off is not among them, and neither is a
  controller that only waits for a permission, which the line of that permission covers. The
  Input Monitoring line is also shown when the controller was refused for lack of that permission
  while macOS still answers that it is granted, since a running app keeps the answer from its
  start.
  The icon is dimmed whenever the device state is not `.seized` and follows every state change.
  `controllerStatus` gives a `ControllerStatus`: a `.failed` state with `kIOReturnNotPermitted`
  is `needsInputMonitoring`, and so is `.disconnected` while Input Monitoring is not granted:
  on the one unit measured, under macOS 27.2.1, the pointer interface was not presented at all
  without the permission, so its absence says nothing about the cable. The restart item is there
  because the answer a running app got did not change when the permission was granted
  (docs/hardware.md, "Privacy permissions, as seen here"). The item is of variable length, since
  a square one cuts off the icon.
- `Updater`, `UpdateCheck`, `UpdateInstaller`, `UpdateLog`, `Version`: updates from the releases
  of the project.
  - `UpdateCheck.outcome` turns the answer of `api.github.com/repos/<repository>/releases/latest`
    into "up to date", "version X is available" or a reason. Only status 200 with a `tag_name` of
    the form v<version> counts (digits and dots, and the v, because the archive is looked for under
    that tag), and only a version newer than the running one is offered. `UpdateCheck.request`
    sets the `User-Agent` to `TouchStrip/<version>` and `Accept-Language` to `en`, in place of what
    the system would send about itself and the user's languages.
  - `Updater.checkNow` is the menu item Check for Updates: it shows every outcome and installs
    after a yes. `Updater.checkIfDue` runs from an hourly timer and does nothing unless Update
    Automatically is on and the last check, of either kind and whether or not it got an answer, is
    a day old. It installs without a question and shows nothing, whatever happens: a check or an
    installation that fails becomes a dated line in the log. Switching the setting on checks at
    once. The setting is off by default, so the app makes no network connection the user did not
    ask for. One check or installation runs at a time, also across the two kinds.
  - `Updater.forThisApp` gives no updater, and the menu then has neither item, to a bare binary
    (no version, no installer) and to an app in the build folder of a checkout, which a release
    must not replace.
  - `UpdateInstaller.run` starts the installer the bundle carries
    (`Contents/Resources/install.sh`) with `/bin/bash`. Its environment is made from scratch:
    `HOME`, `USER`, `LOGNAME` and `TMPDIR` of the app, the tools of the system as `PATH`, and
    four variables. `TOUCHSTRIP_OPEN_ONLY_IF_RUNNING` keeps a TouchStrip closed that the user
    quit while the update was under way. `TOUCHSTRIP_URL` is the archive of exactly that version, built from the
    parsed version and never from text GitHub sent. `TOUCHSTRIP_EXPECT_VERSION` makes the
    installer refuse an archive that holds another version, so that a mislabelled release cannot
    be installed day after day. `TOUCHSTRIP_INSTALL_DIR` is the folder the running app is in. An
    app that cannot be replaced there (another name, a folder the user may not write to, the copy
    macOS runs a quarantined app from) is not updated, and the user is told why: the update would
    otherwise end up as a second app somewhere else.
  - The output of the installer goes to `~/Library/Logs/TouchStrip/update.log`, a file because
    the installer outlives the app. Earlier runs are kept, up to 200 kB, and the reason of a
    failure is read from what this run added. The carried installer downloads the release and
    hands over to the installer inside it, which signs, asks the app to quit and opens the new
    one, so after a successful update no code of the old app runs any more. If the installer
    fails, the app is still there and, when the user asked, shows the reason the installer gave,
    in English as the installer printed it. A reason the app words itself
    (`UpdateInstaller.Failure`) is shown in the language of the app and logged in English.
  - `ModalAlert` shows the two alerts. It starts the modal session from the run loop and not from
    the main queue block that a Swift task is: a session started inside such a block keeps the
    main queue from running anything else until the alert is closed, and that would hold up the
    request to quit that the installer sends, the display notifications and the brightness
    callbacks.
  - Everything outside the logic is behind `Updater.Hooks` (asking GitHub, installing, the two
    alerts, the log, the clock), and the tests replace all of it. `UpdateInstaller.run` is tested
    with small shell scripts in the place of the installer.
  - Releases are trusted for where they come from, the repository over HTTPS, as the first
    installation is. Sparkle was not used: it would replace the app with the downloaded one as it
    is, signed ad hoc, and macOS would then ask for the permissions again after every update.
- `Text`: every text the app shows on screen, as an enum whose raw value is the English wording.
  That wording is also the key of the translations in
  `packaging/Resources/<language>.lproj/Localizable.strings`. They are looked up in the bundle
  that `Language.texts` gives: `Bundle.main`, which answers in the language of the system, until
  a language is picked under Settings, and the folder of that language from then on. A bare
  binary has no such files and shows English. There are 37 translations. The command line is not
  translated. Tests hold every translation to the enum: every text has one, none is left over, the
  placeholders match, none is left in English without being named, and `CFBundleLocalizations`
  names exactly the languages that are carried. In the languages macOS itself does not have, the
  names of the two permissions and of System Settings stay English, as the user finds them there.
  In Arabic every run of Latin letters or numbers that has an order of its own, such as
  "2560 x 720" or a path, is wrapped in the marks U+2066 and U+2069, which keep it from being
  turned around inside a line written from right to left; a test checks that they come in pairs.
- `Language`: the choice of a language under Settings. The languages are the `.lproj` folders of
  the bundle (`Bundle.localizations`, each once: a bundle names a language a second time when its
  Info.plist lists it), shown under the name each calls itself ("English", "Polski"), so that the
  list reads the same in every language and a new translation appears without a change to the
  code. The first entry, System Language, is no choice: the app then follows the system, which
  includes a language set for this app in System Settings. A choice is stored as the code of the
  language (`Settings.language`), and `Text.use(language:)` makes the folder of that language the
  place texts are looked up in. One stored for a language that is gone counts as no choice.
  `Text.isRightToLeft` tells whether the language shown is written from right to left, from the
  folder the texts come from or, while the app follows the system, from the language the bundle
  answers in. The menus, the brightness row and the checklist of the test screen ask it each time
  they are built or drawn. Alerts keep the layout of the system.
  Nothing is restarted: a text is looked up whenever it is shown, the menu is rebuilt each time it
  opens, the brightness row gets its title anew for every menu, and the test screen and the
  calibration word their lines when they draw and are redrawn on a change. For that reason an
  alert names its OK button itself: the one AppKit adds would stay in the language of the
  system. So does the reason of an error that macOS words (no network, a login item that cannot
  be registered): the app shows it under a title of its own. `selftest` applies the choice for
  the one line in its window. The installer does not ask for a language. A script piped from `curl` has no good way
  to ask, and on macOS an app is expected to start in the language of the system.
- `MenuBarIcon`: the template image of the status item, 30 by 18 points: the outline of the strip
  exactly in the middle, with 4 points free above and below (29 by 9 points, one point wide, on
  whole points so that it stays sharp at one pixel per point) and the `hand.tap` symbol at 10 points in front of it, fingertip on the middle
  of the screen and the wrist a little below the display. The filled twin of the symbol
  clears the outline behind the hand and one point around it. It is drawn into bitmaps of its own
  for 1x, 2x and 3x, so the clearing cannot reach what lies behind the menu bar, and it needs no
  resource file, so the bare binary shows it too. It shows the display and no logo of its maker.
- `Relaunch`: opens the app bundle as a new instance through `NSWorkspace` and terminates the
  running one. Offered only when running from an app bundle.
- `BrightnessControl`: reads and sets VCP feature `0x10` through the `DDCChannel` protocol, which
  `DisplayChannel` conforms to in the app target, so that tests can use a fake. Its methods block.
  `read()` sends the request, waits `DDC.replyDelay`, reads and parses the reply. `write(_:)` clamps
  to the maximum of an earlier reading when there is one, sends and waits. Both try up to three
  times, with the same pause in between, because displays sometimes answer with garbage or miss a
  message: without the repeat, one failed transfer would lose the last value of a drag on the slider.
  The channel is opened when first needed and dropped after every failed try and on `invalidate()`,
  which also forgets the maximum, so a replugged display is found again. The wait is injected, so
  tests do not sleep.
- `BrightnessWorker`: runs `BrightnessControl` on a serial queue and delivers readings on the main
  thread. `WriteCoalescer` decides what is written: while one write is in flight only the latest
  value waits, so a dragged slider does not leave the display trailing behind. While a value is in
  flight or waiting no reading is taken, because it could be older than what the user just chose.
- `BrightnessRow`: the menu row with a "Brightness" label and a continuous slider from 0 to the
  maximum. The display is asked each time the menu opens. The row is hidden while there is no
  reading; afterwards it shows the last one until the new one arrives. A reading that arrives after
  the slider was moved is ignored. The row is made for a finger: it is taller than a menu
  item, and sideways scrolling anywhere on it moves the slider in proportion, because a finger that
  slides at once arrives as a scroll and only a hold followed by movement is a drag. Scroll events of
  the momentum phase are ignored, so the value stops with the finger. The knob follows the finger:
  scrolls that carry TouchStrip's own marker are used with their sign, and those of a trackpad are
  turned back when the scroll direction preference has inverted them
  (`isDirectionInvertedFromDevice`), so two fingers move the knob their way under either setting.
  Only the sideways part counts, so a plain mouse wheel does nothing. The slider itself passes
  scrolling on to the row, which keeps its built-in reaction to scrolling from interfering: on the
  panel that reaction turned slides with a little vertical movement into a dark screen. A tap on
  the slider still clicks it. Where the language shown is written from right to left the row
  starts on the right and the slider rises to the left, as AppKit turns a slider around with its
  layout direction (a test holds AppKit to that); a slide then counts with its sign reversed.
  `AppController` invalidates the channel and forgets the reading on every display reconfiguration.
- `TestScreenWindow`: a borderless panel covering the desktop the strip shows. In test mode it shows targets and marks
  where each click arrives, so mapping errors are visible, beside a checklist of the gestures seen so
  far. `ChecklistLayout` places that list: a column of marks and a column of titles, by the measured
  width of each line and not by its count of characters, which says nothing in Chinese, Hindi or
  Arabic, and mirrored where the language runs from right to left. It keeps the list between the
  edges of the screen: on a strip turned upright the longest titles are wider than their place.
  For the same reason `OverlayView` wraps a centred text that is wider than the view. In calibrate mode injection is paused, five
  targets are shown one at a time, the raw unit point of each tap is collected, and
  `Calibration.fit` produces the calibration.
- `CalibrationAcceptance`: a tap counts only within 12 mm of its target. The fit is stored only if
  `isPlausible` is true and the largest residual is at most 5 mm on each axis; otherwise the screen
  says so and starts again with the first target.
- `Diagnose`: text report of matching HID devices, all displays, the chosen display, its brightness
  (read only, "not available" without a reading), permissions and the stored calibration. It never prints serial numbers.
- `SelfTest`: opens a window on the target display (or the main display if the strip is absent),
  feeds synthetic samples into `TouchPipeline`, lets `EventInjector` post real events and checks what
  the window receives: five clicks at known points within 1 point, a double click with click count 2,
  a right click, a scroll with the expected summed deltas and signs, and a drag. Needs the
  Accessibility permission. Prints one line per check and exits 0 only if all pass. `SIGINT` and
  `SIGTERM` during the run release whatever is held down and exit 1.

- `Trace`: with `TOUCHSTRIP_TRACE=1` in the environment, every raw report (`R` lines, with the delay
  between reception and delivery), every recognized action (`A` lines) and device, display and
  permission changes (`N` lines) are written to standard error. The `N` lines that begin with
  `picture:` are those of `DisplayScaler`: how the displays stood at each look, and each change
  with whether macOS took it. Those that begin with `lid:` are those of `ClosedLid`: what was
  found at each look, and whether macOS took the sleep. The `R` lines can be replayed through
  the recognizer, which is how thresholds are tuned against real touches.

Settings live in `UserDefaults`: `enabled`, `restoresCursor`, `scrollMultiplier`, `calibration` (JSON),
and among others `enlargesPicture` and `usesStripWithLidClosed`.

## 7. Capture fixtures

`Tests/TouchStripCoreTests/Fixtures/capture-2026-12-30.json` is a recording of a real session on the
panel. Top-level keys: `meta` (display bounds at capture time), `steps` (seven prompts, the first five
with a `target` as fractions of the screen, y from the top) and `reports`, an array of
`{ "t": seconds, "step": 1...7, "up": usagePage, "id": reportID, "hex": "07018003ca0500" }`.
All 595 reports have `id` 7. The prompts inside are in Polish; they are data, not user interface.

`Tests/TouchStripCoreTests/Fixtures/capture-2026-12-30-gestures.json` has the same format, but no
targets. It was recorded through the app itself and holds 379 reports in seven steps:

| Step | Gesture |
|---|---|
| 1 | Tap |
| 2 | First tap of a double tap |
| 3 | Second tap of the double tap, 18 points away |
| 4 | Hold, then drag: the finger is still at first, then moves 214 points, mostly upward |
| 5 | Hold for 1.1 s, wandering up to 5 points, then lift |
| 6 | Fast flick to the right, 951 points in 0.36 s |
| 7 | Tap |

`CaptureFixture.load(_:)` in the tests loads either recording by name.

## 8. Build, packaging, distribution

- `swift build`, `swift test` (Swift Testing). CI runs both on a macOS runner.
- `scripts/bundle.sh` assembles `build/TouchStrip.app` (`LSUIElement`, bundle identifier
  `io.github.arkadiuszmytnik.TouchStrip`) and signs it. The signing identity comes from
  `SIGN_IDENTITY`. Without it, the identity `TouchStrip Local Signing` is used when the keychain
  holds it, certificate and private key, under exactly that name, and otherwise the ad hoc
  signature (`-`). The script prints which one it used. Every signature is made with the hardened
  runtime (`--options runtime`): without it any program of the same user could start the app with
  a library of its own loaded into it, and so use the Accessibility and Input Monitoring
  permissions the user gave to TouchStrip. What the build prints goes to standard error, so that
  a caller that only reads the path of the app from standard output still shows compiler errors. `scripts/make-signing-cert.sh`
  (`make cert`) creates that self-signed identity, so that the privacy permissions survive a
  rebuild. Both scripts take the default name and the check from `scripts/signing.sh`.
- macOS ties privacy permissions to the code signature. An ad hoc signature changes with every
  build, so permissions must be granted again after each rebuild. A stable self-signed certificate
  avoids that and costs nothing. The README explains both.
- No notarization, because that needs a paid developer account and the project is meant to be
  free for everyone. Distribution works around what that leaves: Gatekeeper only judges what is
  quarantined, and what `curl` fetches is not.
- `scripts/install.sh` is the installer, and the one way an app gets into `~/Applications` other
  than `make install`. It finds out how it was started. Next to `TouchStrip.app`, in an unpacked
  release, it installs that app. In a checkout it builds one first. On its own, piped from `curl`,
  it downloads `TouchStrip.zip` and `TouchStrip.zip.sha256` of the latest release over HTTPS,
  giving up on a connection that goes quiet for a minute, compares the checksum, unpacks and runs
  the installer that came inside. The checksum comes from the same place as the archive, so it
  catches a broken download and nothing more: the installer trusts what the repository publishes.
  Installing means, in this order: check that the bundle identifier is TouchStrip's, that the
  contents match the signature and, when a version is expected, that it is that version; create
  the signing identity if there is none (`create_identity` in `scripts/signing.sh`, shared with
  `make cert`; `SIGN_IDENTITY=-` signs ad hoc instead); sign a copy with it, with the hardened
  runtime; copy the signed app into a hidden folder next to the installed one; ask a running
  TouchStrip to quit and wait for it; exchange the two apps; open the new one. Everything that can
  fail for a reason of its own (a wrong app, no key, no space, no permission, an app that does not
  quit within five seconds) has happened before the first change to the installed app, and each
  of them ends the installer with the app as it was. The exchange is two renames in one folder.
  One function, `cleanup`, runs whenever the installer ends, also after a failure or a signal: it
  undoes the first rename if the second did not happen, and it opens the app again if the
  installer had asked it to quit and put nothing in its place. An old app that cannot be put back
  is left where it is and named, never removed. `pgrep` and `pkill` are called with `-a`: without
  it macOS leaves out the ancestors of the asking process, and an app that updates itself is the
  one that started the installer, so it would never be asked to quit. The installer never
  removes the quarantine mark: for a copy that came through a browser it says where Open Anyway
  is. The app bundle carries the script as well and runs it to update itself, see `Updater`.
- `scripts/package-release.sh` (`make package`) packs `build/TouchStrip.zip`: the app signed ad hoc,
  `install.sh`, `signing.sh` and a short `README.txt`. Extended attributes are left out, so that
  the signature also survives unpacking with `unzip`.
- `scripts/test-install.sh` (`make test-install`, and a CI step) runs the installer from end to end
  with `/bin/bash`, the bash 3.2 of macOS. Each run of the installer gets an environment made from
  scratch (a home folder and a temporary folder of its own, nothing inherited), and stand-ins on
  its `PATH` take the place of `security`, `codesign --sign`, `open`, `pgrep`, `pkill`, and of
  `ditto` and `mv` where a test makes them fail, so the test changes nothing on the Mac it runs
  on. It covers: a piped install from a `file://` address; a second install over a running app,
  which is asked to quit first and waited for; an installer that is interrupted after that; an app that does not quit, a copy that fails, a signature that
  fails and an exchange that fails, none of which may change the installed app or leave anything
  behind; an update by the installer the app carries, in the folder the app is in, with the app
  running and with an app that was quit in the meantime, which stays closed; an archive
  with another version than expected; a folder that cannot be written to; an ad hoc signature on
  request; a checksum that does not match; a missing release; an address that is not HTTPS; an
  app with another identifier; an app changed after signing; a quarantined copy; and that the
  settings of whoever runs the test do not reach the installer. The stand-ins for `pgrep` and
  `pkill` find the app only when they are called with `-a`, as the real ones do for an app that
  started the installer.
- `.github/workflows/release.yml` publishes a release for a pushed tag `v<version>`: it checks that
  the tag names the version in `packaging/Info.plist`, runs the tests, packs a universal build
  (arm64 and x86_64), tries the installer on that archive and uploads the archive, its checksum and
  `install.sh`. The page of the release opens with `.github/release-notes.md`, which says in three
  sentences what the app does and how to install it; the list of changes GitHub makes follows.

## 9. Out of scope

- Multi-touch. The stock controller does not deliver it to macOS.
- The undocumented native touch path of macOS 27. It needs a virtual HID device, and creating one
  needs the restricted entitlement `com.apple.developer.hid.virtual.device`. Apple's developer
  support writes that using it requires the paid developer program, because a free account cannot
  register the bundle identifier and the devices that a provisioning profile with such an
  entitlement is made from ([thread 820708](https://developer.apple.com/forums/thread/820708),
  [thread 847647](https://developer.apple.com/forums/thread/847647)). That conflicts with the aim
  of this project: free for everyone. Tried on macOS 27.2.1 with system protections left on:
  a process without the entitlement is refused the device, and a process that claims it under an
  ad hoc or a self-signed signature is stopped at launch.
- A custom widget dashboard.
- Other sizes of the enlarged picture, and a rotated strip under it. macOS does not draw a larger
  one at double density, and rotation was never tried.
- Other DDC/CI features than brightness.
