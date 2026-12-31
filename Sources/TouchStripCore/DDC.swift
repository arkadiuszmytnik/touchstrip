import Foundation

/// The DDC/CI messages that read and set one VCP feature of the display.
///
/// Only the bytes live here. Moving them over I2C is the job of the caller, which has to leave
/// `replyDelay` between a request and its reply and between two messages.
public enum DDC {
    /// 7-bit I2C address of the display.
    public static let chipAddress: UInt8 = 0x37
    /// Address the host writes to and reads from.
    public static let dataAddress: UInt8 = 0x51
    /// VCP feature code of the backlight.
    public static let brightness: UInt8 = 0x10
    /// Bytes of a reply to a read request.
    public static let replyLength = 11
    /// Shortest pause between a request and reading its reply, and between two messages.
    public static let replyDelay: TimeInterval = 0.05

    /// What the display reports about a feature with a continuous range.
    public struct Reading: Equatable, Sendable {
        public var current: Int
        public var maximum: Int

        public init(current: Int, maximum: Int) {
            self.current = current
            self.maximum = maximum
        }
    }

    /// The display's 8-bit write address. It enters the checksum of a request and is the source
    /// address of a reply.
    private static let displayAddress = chipAddress << 1
    /// Start value of a reply checksum: the virtual host address that DDC/CI prescribes for replies.
    private static let replyChecksumSeed: UInt8 = 0x50
    /// Marks a length byte; the low seven bits count the payload bytes.
    private static let lengthFlag: UInt8 = 0x80
    private static let getOpcode: UInt8 = 0x01
    private static let getReplyOpcode: UInt8 = 0x02
    private static let setOpcode: UInt8 = 0x03

    public static func readRequest(feature: UInt8) -> [UInt8] {
        request([getOpcode, feature])
    }

    /// The value is clamped to 0...65535.
    public static func writeRequest(feature: UInt8, value: Int) -> [UInt8] {
        let clamped = UInt16(clamping: value)
        return request([setOpcode, feature, UInt8(clamped >> 8), UInt8(truncatingIfNeeded: clamped)])
    }

    /// Nil unless the reply is complete, addressed correctly, free of an error code, about this feature and has a valid checksum.
    ///
    /// A maximum of zero is rejected too, because there is no range to set a value in.
    public static func reading(fromReply bytes: [UInt8], feature: UInt8) -> Reading? {
        // Source, length, opcode, result, feature, type, maximum (2), current (2), checksum.
        guard bytes.count >= replyLength,
              bytes[0] == displayAddress,
              bytes[1] == lengthFlag | UInt8(replyLength - 3),
              bytes[2] == getReplyOpcode,
              bytes[3] == 0,
              bytes[4] == feature,
              bytes[replyLength - 1] == checksum(bytes.prefix(replyLength - 1), seed: replyChecksumSeed)
        else { return nil }

        let maximum = Int(bytes[6]) << 8 | Int(bytes[7])
        guard maximum > 0 else { return nil }
        return Reading(current: Int(bytes[8]) << 8 | Int(bytes[9]), maximum: maximum)
    }

    /// Frames a payload as a request: length byte, payload, checksum.
    private static func request(_ payload: [UInt8]) -> [UInt8] {
        let message = [lengthFlag | UInt8(payload.count)] + payload
        // The addresses are not part of the message handed to I2C but the checksum covers them.
        return message + [checksum(message, seed: displayAddress ^ dataAddress)]
    }

    private static func checksum(_ bytes: some Sequence<UInt8>, seed: UInt8) -> UInt8 {
        bytes.reduce(seed, ^)
    }
}
