/// Decodes input report 0x07 of the controller's absolute pointer interface.
///
/// Layout: report ID, buttons (bit 0 is finger down), X and Y as little endian 16-bit values,
/// then a wheel byte that the panel never uses and that is therefore not required.
public enum TouchReportParser {
    public static let reportID: UInt8 = 0x07
    /// Shortest report that still carries both coordinates.
    public static let minimumLength = 6

    /// Returns the sample carried by `bytes`, or `nil` if this is not a complete report 0x07.
    /// Coordinates are clamped because the controller can exceed its declared maximum.
    public static func parse(_ bytes: UnsafeBufferPointer<UInt8>) -> TouchSample? {
        guard bytes.count >= minimumLength, bytes[0] == reportID else { return nil }
        let x = UInt16(bytes[2]) | UInt16(bytes[3]) << 8
        let y = UInt16(bytes[4]) | UInt16(bytes[5]) << 8
        return TouchSample(isDown: bytes[1] & 0x01 != 0,
                           x: min(x, TouchSample.maxX),
                           y: min(y, TouchSample.maxY))
    }

    /// Array convenience for `parse(_:)`.
    public static func parse(_ bytes: [UInt8]) -> TouchSample? {
        bytes.withUnsafeBufferPointer { parse($0) }
    }
}
