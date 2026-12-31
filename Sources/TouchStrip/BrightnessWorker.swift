import Foundation
import TouchStripCore

/// Decides which values of a fast changing setting are written when writing is slow.
///
/// A dragged slider produces dozens of values per second, and each write takes at least 50 ms.
/// Queuing them all would leave the display trailing far behind the finger, so while one write is in
/// flight only the latest value waits.
struct WriteCoalescer {
    private var isWriting = false
    private var waiting: Int?

    /// The value to write now, or nil when it has to wait for the write in flight.
    mutating func request(_ value: Int) -> Int? {
        guard !isWriting else {
            waiting = value
            return nil
        }
        isWriting = true
        return value
    }

    /// False while a value is in flight or waiting.
    var isIdle: Bool { !isWriting }

    /// The value to write next, or nil when nothing is waiting.
    mutating func writeFinished() -> Int? {
        let next = waiting
        waiting = nil
        isWriting = next != nil
        return next
    }
}

/// Runs a `BrightnessControl` on a serial queue of its own, so that the user interface never waits
/// for the display.
@MainActor
final class BrightnessWorker {
    private let control: BrightnessControl
    private let queue = DispatchQueue(label: "TouchStrip.brightness", qos: .userInitiated)
    private var coalescer = WriteCoalescer()

    init(control: BrightnessControl = BrightnessControl()) {
        self.control = control
    }

    /// `completion` runs on the main thread, also while a menu is open.
    ///
    /// While a written value is still on its way no reading is taken and `completion` is not called:
    /// the display could answer with a value older than the one the user just chose.
    func read(_ completion: @escaping @MainActor (DDC.Reading?) -> Void) {
        guard coalescer.isIdle else { return }
        queue.async { [control] in
            let reading = control.read()
            DispatchQueue.main.async {
                MainActor.assumeIsolated { completion(reading) }
            }
        }
    }

    func write(_ value: Int) {
        if let value = coalescer.request(value) { send(value) }
    }

    func invalidate() {
        queue.async { [control] in control.invalidate() }
    }

    private func send(_ value: Int) {
        queue.async { [control, weak self] in
            // The control has already tried again by itself. A value that still could not be sent
            // is given up: the next reading puts the slider back to what the display has.
            _ = control.write(value)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let next = self.coalescer.writeFinished() else { return }
                    self.send(next)
                }
            }
        }
    }
}
