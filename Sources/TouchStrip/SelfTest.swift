import AppKit
import TouchStripCore
import TouchStripKit

/// End to end test without the touch hardware: synthetic samples go through the real pipeline and
/// injector, and a window checks what arrives.
///
/// This is the only code path that injects events without a finger on the panel.
@MainActor
final class SelfTest {
    private static let sampleInterval: TimeInterval = 0.008
    /// Time for posted events to travel through the window server and for the cursor to be restored.
    private static let settleTime: TimeInterval = 0.4
    private static let tolerance = 1.0
    /// Scroll events carry whole pixels, so the sum may be short by the last fraction.
    private static let scrollTolerance = 2.0

    private let performer = ActionPerformer()
    private var pipeline = TouchPipeline()
    private var view: RecordingView?
    /// Sample time. It is independent of the wall clock, so pauses between gestures cost nothing.
    private var time: TimeInterval = 0
    private var failures = 0

    /// Runs all checks, printing one line for each. Returns whether every one passed.
    func run() -> Bool {
        // The line in the test window is in the language picked for the app. What is printed
        // stays English.
        Text.use(language: Settings().language)
        guard Permissions.accessibility == .granted else {
            return check("Accessibility permission", false, expected: "granted", actual: "missing")
        }
        // Ctrl-C during the drag check must not leave the mouse button held down.
        let trap = SignalTrap(signals: [SIGINT, SIGTERM]) { [unowned self] in
            MainActor.assumeIsolated {
                performer.interrupt(pipeline.reset())
                performer.finishNow()
                exit(EXIT_FAILURE)
            }
        }
        defer { withExtendedLifetime(trap) {} }
        guard let window = openWindow() else {
            return check("test window", false, expected: "visible", actual: "not shown")
        }
        defer {
            performer.finishNow()
            window.orderOut(nil)
        }

        // If the first click does not arrive, further events would land in other apps.
        guard testClicks() else { return false }
        testDoubleClick()
        testRightClick()
        testScroll()
        testDrag()
        return failures == 0
    }

    private func openWindow() -> OverlayPanel? {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        let locator = DisplayLocator()
        let mainID = CGMainDisplayID()
        guard let display = locator.current() ?? DisplayLocator.allDisplays().first(where: { $0.id == mainID }),
              let screen = NSScreen.screen(for: display.desktopID)
        else { return nil }

        let geometry = DisplayGeometry(display)
        pipeline.geometry = geometry
        pipeline.recognizer.config = .forDisplay(bounds: geometry.bounds)

        let view = RecordingView(displayOrigin: display.bounds.origin)
        let panel = OverlayPanel(screen: screen, content: view)
        app.activate()
        panel.makeKeyAndOrderFront(nil)
        self.view = view
        pump(1)
        return panel.isVisible ? panel : nil
    }

    // MARK: Checks

    private func testClicks() -> Bool {
        let points = [
            UnitPoint(x: 0.1, y: 0.2), UnitPoint(x: 0.9, y: 0.2), UnitPoint(x: 0.5, y: 0.5),
            UnitPoint(x: 0.1, y: 0.8), UnitPoint(x: 0.9, y: 0.8),
        ]
        for (index, point) in points.enumerated() {
            let cursorBefore = CGEvent(source: nil)?.location ?? .zero
            begin()
            tap(point)
            settle()
            let downs = records(.leftMouseDown)
            let arrived = check("click \(index + 1)",
                                downs.count == 1 && isNear(downs.first?.location, global(point)),
                                expected: "one click at \(text(global(point)))",
                                actual: "\(downs.count) at \(text(downs.first?.location))")
            guard index == 0 else { continue }
            guard arrived else { return false }
            let cursorAfter = CGEvent(source: nil)?.location
            check("cursor restored", isNear(cursorAfter, cursorBefore),
                  expected: text(cursorBefore), actual: text(cursorAfter))
        }
        return true
    }

    private func testDoubleClick() {
        let point = UnitPoint(x: 0.3, y: 0.5)
        begin()
        tap(point)
        pump(0.15)
        time += 0.15
        tap(point)
        settle()
        let counts = records(.leftMouseDown).map(\.clickCount)
        check("double click", counts == [1, 2], expected: "click counts [1, 2]", actual: "\(counts)")
    }

    private func testRightClick() {
        let point = UnitPoint(x: 0.7, y: 0.5)
        begin()
        // Held longer than the long press duration.
        hold(point, samples: 75)
        lift(point)
        settle()
        let downs = records(.rightMouseDown)
        let ups = records(.rightMouseUp)
        let leftDowns = records(.leftMouseDown)
        check("right click",
              downs.count == 1 && ups.count == 1 && leftDowns.isEmpty && isNear(downs.first?.location, global(point)),
              expected: "one right click at \(text(global(point)))",
              actual: "\(downs.count) down, \(ups.count) up, \(leftDowns.count) left at \(text(downs.first?.location))")
    }

    private func testScroll() {
        let start = UnitPoint(x: 0.5, y: 0.3)
        let end = UnitPoint(x: 0.55, y: 0.6)
        begin()
        move(from: start, to: end, samples: 20)
        // Resting before the lift gives no velocity, so momentum does not add to the sum.
        hold(end, samples: 20)
        lift(end)
        settle()
        let events = records(.scrollWheel)
        let sum = events.reduce(CGVector.zero) {
            CGVector(dx: $0.dx + $1.scroll.dx, dy: $0.dy + $1.scroll.dy)
        }
        let expected = CGVector(dx: global(end).x - global(start).x, dy: global(end).y - global(start).y)
        check("scroll",
              abs(sum.dx - expected.dx) <= Self.scrollTolerance && abs(sum.dy - expected.dy) <= Self.scrollTolerance,
              expected: String(format: "sum (%+.0f, %+.0f)", expected.dx, expected.dy),
              actual: String(format: "sum (%+.0f, %+.0f) in %d events", sum.dx, sum.dy, events.count))
    }

    private func testDrag() {
        let start = UnitPoint(x: 0.3, y: 0.3)
        let end = UnitPoint(x: 0.4, y: 0.7)
        begin()
        hold(start, samples: 75)
        move(from: start, to: end, samples: 20)
        lift(end)
        settle()
        let down = records(.leftMouseDown).first?.location
        let up = records(.leftMouseUp).first?.location
        let drags = records(.leftMouseDragged)
        check("drag",
              isNear(down, global(start)) && isNear(up, global(end)) && !drags.isEmpty,
              expected: "down \(text(global(start))), moves, up \(text(global(end)))",
              actual: "down \(text(down)), \(drags.count) moves, up \(text(up))")
    }

    // MARK: Synthetic touches

    /// Starts a gesture that cannot chain with the one before it.
    private func begin() {
        time += 1
        view?.clear()
    }

    private func send(_ point: UnitPoint, isDown: Bool) {
        let sample = TouchSample(isDown: isDown,
                                 x: UInt16((point.x * Double(TouchSample.maxX)).rounded()),
                                 y: UInt16((point.y * Double(TouchSample.maxY)).rounded()))
        performer.perform(pipeline.handle(sample: sample, time: time))
        time += Self.sampleInterval
        pump(Self.sampleInterval)
    }

    private func hold(_ point: UnitPoint, samples: Int) {
        for _ in 0..<samples { send(point, isDown: true) }
    }

    private func move(from start: UnitPoint, to end: UnitPoint, samples: Int) {
        for step in 0...samples {
            let fraction = Double(step) / Double(samples)
            send(UnitPoint(x: start.x + (end.x - start.x) * fraction,
                           y: start.y + (end.y - start.y) * fraction),
                 isDown: true)
        }
    }

    private func lift(_ point: UnitPoint) {
        send(point, isDown: false)
    }

    private func tap(_ point: UnitPoint) {
        hold(point, samples: 5)
        lift(point)
    }

    // MARK: Helpers

    /// Delivers events and runs timers for `duration`, as the application's run loop would.
    private func pump(_ duration: TimeInterval) {
        let deadline = Date(timeIntervalSinceNow: duration)
        repeat {
            if let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        } while Date() < deadline
    }

    private func settle() {
        pump(Self.settleTime)
    }

    private func records(_ type: NSEvent.EventType) -> [RecordingView.Record] {
        view?.records.filter { $0.type == type } ?? []
    }

    private func global(_ point: UnitPoint) -> CGPoint {
        // `openWindow` sets the geometry before any check runs.
        pipeline.geometry.map { DisplayMapper.globalPoint(for: point, in: $0) } ?? .zero
    }

    private func isNear(_ actual: CGPoint?, _ expected: CGPoint) -> Bool {
        guard let actual else { return false }
        return abs(actual.x - expected.x) <= Self.tolerance && abs(actual.y - expected.y) <= Self.tolerance
    }

    private func text(_ point: CGPoint?) -> String {
        guard let point else { return "nowhere" }
        return String(format: "(%.1f, %.1f)", point.x, point.y)
    }

    @discardableResult
    private func check(_ name: String, _ passed: Bool, expected: String, actual: String) -> Bool {
        if !passed { failures += 1 }
        print("\(passed ? "PASS" : "FAIL")  \(name): expected \(expected), actual \(actual)")
        return passed
    }
}
