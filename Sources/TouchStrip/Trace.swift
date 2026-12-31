import Foundation
import TouchStripCore

/// A line-oriented log on standard error, switched on with `TOUCHSTRIP_TRACE=1`.
///
/// It exists for tuning thresholds against real touches and for bug reports. `R` lines are raw
/// reports, which can be replayed through the recognizer, `A` lines are the gestures it recognized
/// and `N` lines are notes about the device and the display.
enum Trace {
    static let isEnabled = ProcessInfo.processInfo.environment["TOUCHSTRIP_TRACE"] == "1"

    /// - Parameter time: When the report was received. The line also shows how much later it was
    ///   delivered, which is the delay the main thread added.
    static func report(_ bytes: UnsafeBufferPointer<UInt8>, time: TimeInterval) {
        guard isEnabled else { return }
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let delay = (ProcessInfo.processInfo.systemUptime - time) * 1000
        write("R", time, hex + String(format: " +%.1fms", delay))
    }

    static func actions(_ actions: [GestureAction], time: TimeInterval) {
        guard isEnabled else { return }
        actions.forEach { write("A", time, describe($0)) }
    }

    static func note(_ text: @autoclosure () -> String) {
        guard isEnabled else { return }
        write("N", ProcessInfo.processInfo.systemUptime, text())
    }

    private static func describe(_ action: GestureAction) -> String {
        switch action {
        case let .click(point, count): return "click \(text(point)) count \(count)"
        case let .rightClick(point): return "rightClick \(text(point))"
        case let .scrollBegan(point): return "scrollBegan \(text(point))"
        case let .scrollChanged(delta): return String(format: "scrollChanged %+.1f %+.1f", delta.dx, delta.dy)
        case let .scrollEnded(velocity): return String(format: "scrollEnded v %+.0f %+.0f", velocity.dx, velocity.dy)
        case let .dragBegan(point): return "dragBegan \(text(point))"
        case let .dragMoved(point): return "dragMoved \(text(point))"
        case let .dragEnded(point): return "dragEnded \(text(point))"
        }
    }

    private static func text(_ point: CGPoint) -> String {
        String(format: "%.1f %.1f", point.x, point.y)
    }

    private static func write(_ kind: String, _ time: TimeInterval, _ text: String) {
        FileHandle.standardError.write(Data("\(kind) \(String(format: "%.4f", time)) \(text)\n".utf8))
    }
}
