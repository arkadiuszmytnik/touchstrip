import Foundation
import Testing
import TouchStripCore
@testable import TouchStrip

/// The worker with its real queue, over a control that records instead of waiting.
@MainActor
@Suite struct BrightnessWorkerTests {
    private let recorder = BrightnessRecorder()

    private func worker(replies: [[UInt8]?] = []) -> BrightnessWorker {
        BrightnessWorker(control: BrightnessControl(FakeChannel(recorder, replies: replies), recorder))
    }

    private func reading(from worker: BrightnessWorker) async -> DDC.Reading? {
        await withCheckedContinuation { continuation in
            worker.read { continuation.resume(returning: $0) }
        }
    }

    /// Waits until `condition` holds, and fails the test when it never does.
    private func wait(for condition: @escaping () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(condition())
    }

    @Test func deliversAReadingOnTheMainThread() async {
        let reading = await reading(from: worker(replies: [Panel.reply]))
        #expect(reading == Panel.reading)
    }

    @Test func sendsTheLastValueOfADrag() async throws {
        let worker = worker()
        // All of these are requested before the first write can report back.
        for value in stride(from: 10, through: 90, by: 10) { worker.write(value) }
        try await wait { [recorder] in recorder.written.count == 2 }
        #expect(recorder.events.filter { $0 == Panel.set(10) || $0 == Panel.set(90) } == [Panel.set(10), Panel.set(90)])
    }

    @Test func takesNoReadingWhileAValueIsOnItsWay() async throws {
        let worker = worker(replies: [Panel.reply])
        var answers = 0
        worker.write(30)
        worker.read { _ in answers += 1 }

        // Once the write has reported back, readings are taken again.
        var later: DDC.Reading?
        for _ in 0..<500 where later == nil {
            worker.read { later = later ?? $0 }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(later == Panel.reading)
        #expect(answers == 0)
        #expect(recorder.events.first { $0 == Panel.askForBrightness || $0 == Panel.set(30) } == Panel.set(30))
    }

    @Test func invalidatingLeadsToANewChannel() async {
        let worker = worker(replies: [Panel.reply, Panel.reply])
        _ = await reading(from: worker)
        worker.invalidate()
        _ = await reading(from: worker)
        #expect(recorder.opened == 2)
    }
}
