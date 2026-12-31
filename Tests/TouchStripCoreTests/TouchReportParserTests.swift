import Testing
import TouchStripCore

@Suite struct TouchReportParserTests {
    struct Vector: Sendable {
        let bytes: [UInt8]
        let expected: TouchSample?
    }

    static let vectors: [Vector] = [
        Vector(bytes: [0x07, 0x01, 0x80, 0x03, 0xca, 0x05, 0x00], expected: TouchSample(isDown: true, x: 896, y: 1482)),
        Vector(bytes: [0x07, 0x00, 0x80, 0x03, 0xca, 0x05, 0x00], expected: TouchSample(isDown: false, x: 896, y: 1482)),
        Vector(bytes: [0x07, 0x01, 0x00, 0x40, 0x00, 0x00, 0x00], expected: TouchSample(isDown: true, x: 16383, y: 0)),
        Vector(bytes: [0x07, 0x01, 0xff, 0xff, 0xff, 0xff, 0x00], expected: TouchSample(isDown: true, x: 16383, y: 9599)),
        Vector(bytes: [0x07, 0x01, 0x80, 0x03, 0xca, 0x05], expected: TouchSample(isDown: true, x: 896, y: 1482)),
        Vector(bytes: [0x07, 0x01, 0x80, 0x03, 0xca], expected: nil),
        Vector(bytes: [0x0d, 0x01, 0x80, 0x03, 0xca, 0x05, 0x00], expected: nil),
        Vector(bytes: [], expected: nil),
    ]

    @Test(arguments: vectors)
    func designVector(_ vector: Vector) {
        #expect(TouchReportParser.parse(vector.bytes) == vector.expected)
    }

    @Test func buttonBitsOtherThanTheFirstDoNotMeanDown() {
        let sample = TouchReportParser.parse([0x07, 0x02, 0, 0, 0, 0])
        #expect(sample?.isDown == false)
    }

    @Test func parsesFromARawBuffer() {
        let bytes: [UInt8] = [0x07, 0x01, 0x80, 0x03, 0xca, 0x05, 0x00]
        let sample = bytes.withUnsafeBufferPointer { TouchReportParser.parse($0) }
        #expect(sample == TouchSample(isDown: true, x: 896, y: 1482))
    }
}
