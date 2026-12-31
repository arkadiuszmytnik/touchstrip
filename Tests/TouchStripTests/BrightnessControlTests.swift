import Foundation
import Testing
import TouchStripCore
@testable import TouchStrip

/// One thing the control did to the outside world. The order matters: DDC/CI is a matter of timing.
enum BrightnessEvent: Equatable {
    case open
    case write([UInt8], chip: UInt8, address: UInt8)
    case wait(TimeInterval)
    case read(count: Int, chip: UInt8, address: UInt8)
}

/// Collects the events of a test. It is locked because `BrightnessWorker` uses the control on a
/// queue of its own while the test looks on from the main thread.
final class BrightnessRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [BrightnessEvent] = []

    var events: [BrightnessEvent] { lock.withLock { recorded } }

    func record(_ event: BrightnessEvent) {
        lock.withLock { recorded.append(event) }
    }

    /// The messages that were sent, without the rest.
    var written: [[UInt8]] {
        events.compactMap {
            if case .write(let bytes, _, _) = $0 { return bytes }
            return nil
        }
    }

    var opened: Int { events.filter { $0 == .open }.count }
}

/// Answers reads from a script and records everything that is asked of it.
final class FakeChannel: DDCChannel, @unchecked Sendable {
    private let recorder: BrightnessRecorder
    private let lock = NSLock()
    /// One entry per read, nil is a failed transfer. Reads beyond the script fail.
    private var replies: [[UInt8]?]
    /// How many writes are refused before the channel starts to accept them.
    private var refusedWrites: Int

    init(_ recorder: BrightnessRecorder, replies: [[UInt8]?] = [], refusedWrites: Int = 0) {
        self.recorder = recorder
        self.replies = replies
        self.refusedWrites = refusedWrites
    }

    var unreadReplies: Int { lock.withLock { replies.count } }

    func write(_ bytes: [UInt8], chip: UInt8, address: UInt8) -> Bool {
        recorder.record(.write(bytes, chip: chip, address: address))
        return lock.withLock {
            guard refusedWrites > 0 else { return true }
            refusedWrites -= 1
            return false
        }
    }

    func read(count: Int, chip: UInt8, address: UInt8) -> [UInt8]? {
        recorder.record(.read(count: count, chip: chip, address: address))
        return lock.withLock { replies.isEmpty ? nil : replies.removeFirst() }
    }
}

extension BrightnessControl {
    /// A control over `channel` that records instead of waiting.
    convenience init(_ channel: FakeChannel?, _ recorder: BrightnessRecorder) {
        self.init(openChannel: {
            recorder.record(.open)
            return channel
        }, wait: {
            recorder.record(.wait($0))
        })
    }
}

enum Panel {
    /// Brightness 20 of 100, as the panel answers.
    static let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x14, 0xD4]
    /// What a silent bus returns.
    static let garbage = [UInt8](repeating: 0, count: 11)
    static let reading = DDC.Reading(current: 20, maximum: 100)

    static let askForBrightness = BrightnessEvent.write([0x82, 0x01, 0x10, 0xAC], chip: 0x37, address: 0x51)
    static let readReply = BrightnessEvent.read(count: 11, chip: 0x37, address: 0x51)
    /// The pause DDC/CI demands, as a number of its own: a test that compared with the constant
    /// would still pass if somebody set that constant to zero.
    static let pause = BrightnessEvent.wait(0.05)

    static func set(_ value: UInt8) -> BrightnessEvent {
        .write(DDC.writeRequest(feature: 0x10, value: Int(value)), chip: 0x37, address: 0x51)
    }
}

@Suite struct BrightnessControlTests {
    private let recorder = BrightnessRecorder()

    private func channel(replies: [[UInt8]?] = [], refusedWrites: Int = 0) -> FakeChannel {
        FakeChannel(recorder, replies: replies, refusedWrites: refusedWrites)
    }

    @Test func asksThenWaitsThenReadsTheReply() {
        let control = BrightnessControl(channel(replies: [Panel.reply]), recorder)
        #expect(control.read() == Panel.reading)
        #expect(recorder.events == [.open, Panel.askForBrightness, Panel.pause, Panel.readReply])
    }

    @Test func asksAgainOnANewChannelAfterGarbage() {
        let control = BrightnessControl(channel(replies: [Panel.garbage, nil, Panel.reply]), recorder)
        #expect(control.read() == Panel.reading)
        let attempt = [BrightnessEvent.open, Panel.askForBrightness, Panel.pause, Panel.readReply]
        #expect(recorder.events == attempt + [Panel.pause] + attempt + [Panel.pause] + attempt)
    }

    @Test func givesUpReadingAfterThreeAttempts() {
        let channel = channel(replies: [Panel.garbage, Panel.garbage, Panel.garbage, Panel.reply])
        #expect(BrightnessControl(channel, recorder).read() == nil)
        #expect(recorder.written.count == 3)
        #expect(channel.unreadReplies == 1)
    }

    @Test func doesNotReadTheReplyToARequestThatWasNotSent() {
        let channel = channel(replies: [Panel.reply], refusedWrites: 3)
        #expect(BrightnessControl(channel, recorder).read() == nil)
        #expect(!recorder.events.contains(Panel.readReply))
        #expect(channel.unreadReplies == 1)
    }

    @Test func writesTheValueThenWaits() {
        #expect(BrightnessControl(channel(), recorder).write(50))
        #expect(recorder.written == [[0x84, 0x03, 0x10, 0x00, 0x32, 0x9A]])
        #expect(recorder.events == [.open, Panel.set(50), Panel.pause])
    }

    @Test func sendsTheValueAgainOnANewChannelWhenTheTransferFails() {
        #expect(BrightnessControl(channel(refusedWrites: 1), recorder).write(50))
        #expect(recorder.events == [.open, Panel.set(50), Panel.pause, .open, Panel.set(50), Panel.pause])
    }

    @Test func givesUpWritingAfterThreeAttempts() {
        #expect(!BrightnessControl(channel(refusedWrites: 3), recorder).write(50))
        #expect(recorder.written.count == 3)
    }

    @Test(arguments: [(150, UInt8(100)), (-5, 0), (100, 100), (0, 0)])
    func clampsToTheKnownMaximum(value: Int, sent: UInt8) {
        let control = BrightnessControl(channel(replies: [Panel.reply]), recorder)
        _ = control.read()
        #expect(control.write(value))
        #expect(recorder.events.suffix(2) == [Panel.set(sent), Panel.pause])
    }

    @Test func keepsTheChannelWhileItWorks() {
        let control = BrightnessControl(channel(replies: [Panel.reply, Panel.reply]), recorder)
        _ = control.read()
        _ = control.write(30)
        _ = control.read()
        #expect(recorder.opened == 1)
    }

    @Test func startsAfreshAfterGivingUp() {
        let control = BrightnessControl(channel(replies: [nil, nil, nil, Panel.reply]), recorder)
        #expect(control.read() == nil)
        #expect(control.read() == Panel.reading)
        #expect(recorder.opened == 4)
    }

    @Test func opensTheChannelAgainAfterInvalidating() {
        let control = BrightnessControl(channel(replies: [Panel.reply, Panel.reply]), recorder)
        _ = control.read()
        control.invalidate()
        _ = control.read()
        #expect(recorder.opened == 2)
    }

    @Test func forgetsTheMaximumOfADisplayThatMayHaveChanged() {
        let control = BrightnessControl(channel(replies: [Panel.reply]), recorder)
        _ = control.read()
        control.invalidate()
        _ = control.write(150)
        #expect(recorder.written.last == DDC.writeRequest(feature: DDC.brightness, value: 150))
    }

    @Test func doesNothingWithoutAChannel() {
        let control = BrightnessControl(nil, recorder)
        #expect(control.read() == nil)
        #expect(!control.write(30))
        #expect(recorder.events == [.open, .open])
    }
}
