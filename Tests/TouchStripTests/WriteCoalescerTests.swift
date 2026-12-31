import Testing
@testable import TouchStrip

@Suite struct WriteCoalescerTests {
    private var coalescer = WriteCoalescer()

    @Test mutating func sendsTheFirstValueAtOnce() {
        #expect(coalescer.request(10) == 10)
    }

    @Test mutating func keepsOnlyTheLatestValueWhileAWriteIsInFlight() {
        _ = coalescer.request(10)
        #expect(coalescer.request(11) == nil)
        #expect(coalescer.request(12) == nil)
        #expect(coalescer.writeFinished() == 12)
        #expect(coalescer.writeFinished() == nil)
    }

    @Test mutating func holdsBackNewValuesWhileTheWaitingOneIsWritten() {
        _ = coalescer.request(10)
        _ = coalescer.request(11)
        _ = coalescer.writeFinished()
        #expect(coalescer.request(12) == nil)
        #expect(coalescer.writeFinished() == 12)
    }

    @Test mutating func isBusyFromTheFirstRequestUntilTheLastWriteHasFinished() {
        #expect(coalescer.isIdle)
        _ = coalescer.request(10)
        _ = coalescer.request(11)
        #expect(!coalescer.isIdle)
        _ = coalescer.writeFinished()
        #expect(!coalescer.isIdle)
        _ = coalescer.writeFinished()
        #expect(coalescer.isIdle)
    }

    @Test mutating func sendsAtOnceAgainAfterAllIsWritten() {
        _ = coalescer.request(10)
        #expect(coalescer.writeFinished() == nil)
        #expect(coalescer.request(10) == 10)
    }
}
