import Testing
import TouchStripCore

/// The reply vectors were read from the real panel.
@Suite struct DDCTests {
    static let brightnessReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x14, 0xD4]
    static let contrastReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x12, 0x00, 0x00, 0x64, 0x00, 0x21, 0xE3]
    static let contrast: UInt8 = 0x12

    /// The brightness reply with one byte replaced and the checksum recomputed, so that only the
    /// replaced byte can be the reason for a rejection.
    static func brightnessReply(replacing index: Int, with value: UInt8) -> [UInt8] {
        var reply = brightnessReply
        reply[index] = value
        reply[10] = reply[0..<10].reduce(0x50, ^)
        return reply
    }

    /// DDC/CI asks for 40 ms before a reply is read and 50 ms after a set.
    @Test func thePauseIsLongEnoughForBothCases() {
        #expect(DDC.replyDelay >= 0.05)
    }

    @Test func readRequestForBrightness() {
        #expect(DDC.readRequest(feature: DDC.brightness) == [0x82, 0x01, 0x10, 0xAC])
    }

    @Test func writeRequestForBrightness() {
        #expect(DDC.writeRequest(feature: DDC.brightness, value: 50) == [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
    }

    @Test func writeRequestSendsTheHighByteFirst() {
        #expect(DDC.writeRequest(feature: DDC.brightness, value: 0x1234)[3...4] == [0x12, 0x34])
    }

    @Test(arguments: [(-1, 0), (Int.min, 0), (65536, 65535), (Int.max, 65535)])
    func writeRequestClampsTheValue(value: Int, clamped: Int) {
        #expect(DDC.writeRequest(feature: DDC.brightness, value: value)
                == DDC.writeRequest(feature: DDC.brightness, value: clamped))
    }

    @Test func brightnessReplyFromThePanel() {
        #expect(DDC.reading(fromReply: Self.brightnessReply, feature: DDC.brightness)
                == DDC.Reading(current: 20, maximum: 100))
    }

    @Test func contrastReplyFromThePanel() {
        #expect(DDC.reading(fromReply: Self.contrastReply, feature: Self.contrast)
                == DDC.Reading(current: 33, maximum: 100))
    }

    @Test func valuesAreBigEndian() {
        var reply = Self.brightnessReply
        reply.replaceSubrange(6...9, with: [0x01, 0x02, 0x03, 0x04])
        reply[10] = reply[0..<10].reduce(0x50, ^)
        #expect(DDC.reading(fromReply: reply, feature: DDC.brightness)
                == DDC.Reading(current: 0x0304, maximum: 0x0102))
    }

    @Test func replyForAnotherFeatureIsRejected() {
        #expect(DDC.reading(fromReply: Self.contrastReply, feature: DDC.brightness) == nil)
    }

    @Test(arguments: [
        (0, 0x6F),  // wrong source address
        (1, 0x80),  // null message: the display has nothing to say
        (2, 0x03),  // wrong opcode
        (3, 0x01),  // result code: unsupported feature
        (7, 0x00),  // maximum of zero
    ] as [(Int, UInt8)])
    func replyWithAWrongByteIsRejected(index: Int, value: UInt8) {
        let reply = Self.brightnessReply(replacing: index, with: value)
        #expect(DDC.reading(fromReply: reply, feature: DDC.brightness) == nil)
    }

    @Test func corruptedChecksumIsRejected() {
        var reply = Self.brightnessReply
        reply[10] ^= 0x01
        #expect(DDC.reading(fromReply: reply, feature: DDC.brightness) == nil)
    }

    @Test(arguments: [0, 1, DDC.replyLength - 1])
    func shortReplyIsRejected(length: Int) {
        let reply = Array(Self.brightnessReply.prefix(length))
        #expect(DDC.reading(fromReply: reply, feature: DDC.brightness) == nil)
    }

    @Test func silentBusIsRejected() {
        let reply = [UInt8](repeating: 0, count: DDC.replyLength)
        #expect(DDC.reading(fromReply: reply, feature: DDC.brightness) == nil)
    }

    @Test func bytesAfterTheReplyAreIgnored() {
        #expect(DDC.reading(fromReply: Self.brightnessReply + [0xFF, 0x00], feature: DDC.brightness)
                == DDC.Reading(current: 20, maximum: 100))
    }
}
