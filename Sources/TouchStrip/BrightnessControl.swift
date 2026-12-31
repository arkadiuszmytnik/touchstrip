import Foundation
import TouchStripCore
import TouchStripKit

/// What `BrightnessControl` needs from the I2C channel, so that it can be tested without a display.
protocol DDCChannel: AnyObject {
    func write(_ bytes: [UInt8], chip: UInt8, address: UInt8) -> Bool
    func read(count: Int, chip: UInt8, address: UInt8) -> [UInt8]?
}

extension DisplayChannel: DDCChannel {}

/// Reads and sets the backlight of the strip over DDC/CI.
///
/// The methods block for the pauses DDC/CI requires, so the app calls them off the main thread,
/// through `BrightnessWorker`. It does no locking: it must be used from one thread or serial queue
/// at a time, which is what makes it safe to hand to one.
final class BrightnessControl: @unchecked Sendable {
    /// Displays sometimes answer with garbage or miss a message, and the next try succeeds.
    private static let attempts = 3

    private let openChannel: () -> DDCChannel?
    private let wait: (TimeInterval) -> Void
    /// Opened when first needed and dropped after a failure, so a replugged display is found again.
    private var channel: DDCChannel?
    /// From the last reading, to keep written values inside the range of the display.
    private var maximum: Int?

    init(openChannel: @escaping () -> DDCChannel? = { DisplayChannel() },
         wait: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        self.openChannel = openChannel
        self.wait = wait
    }

    /// Nil when the display is not there or does not give a usable answer.
    func read() -> DDC.Reading? {
        let reading = attempt { channel -> DDC.Reading? in
            guard send(DDC.readRequest(feature: DDC.brightness), over: channel) else { return nil }
            wait(DDC.replyDelay)
            return channel.read(count: DDC.replyLength, chip: DDC.chipAddress, address: DDC.dataAddress)
                .flatMap { DDC.reading(fromReply: $0, feature: DDC.brightness) }
        }
        if let reading { maximum = reading.maximum }
        return reading
    }

    /// True when the message was sent, which does not tell whether the display acted on it.
    func write(_ value: Int) -> Bool {
        let clamped = maximum.map { min(max(value, 0), $0) } ?? value
        let message = DDC.writeRequest(feature: DDC.brightness, value: clamped)
        let sent: Void? = attempt { channel in
            guard send(message, over: channel) else { return nil }
            // The display needs this pause after a set before the next message, whoever sends it.
            wait(DDC.replyDelay)
            return ()
        }
        return sent != nil
    }

    /// For when the displays have changed: the channel and the range may belong to a connection
    /// that no longer exists.
    func invalidate() {
        channel = nil
        maximum = nil
    }

    /// Runs `exchange` until it gives a result, three times at most.
    ///
    /// A failed try drops the channel, so the next one opens a new one: the failure may mean that
    /// the display was unplugged and plugged back in. Without the repeat, the last value of a drag
    /// on the slider would be lost with one failed transfer, and the slider would show a brightness
    /// the display does not have.
    private func attempt<Result>(_ exchange: (DDCChannel) -> Result?) -> Result? {
        for number in 1...Self.attempts {
            // A new try keeps the same distance from the failed one as any two messages.
            if number > 1 { wait(DDC.replyDelay) }
            guard let channel = open() else { return nil }
            if let result = exchange(channel) { return result }
            self.channel = nil
        }
        return nil
    }

    private func open() -> DDCChannel? {
        if channel == nil { channel = openChannel() }
        return channel
    }

    private func send(_ message: [UInt8], over channel: DDCChannel) -> Bool {
        channel.write(message, chip: DDC.chipAddress, address: DDC.dataAddress)
    }
}
