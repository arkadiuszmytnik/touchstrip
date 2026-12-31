import Foundation
import Testing
@testable import TouchStrip

@Suite struct SignalTrapTests {
    // SIGUSR1 stands in for the signals the app traps: nothing else in the test process uses it.
    @Test func aTrappedSignalReachesTheHandlerAndDoesNotKill() {
        let received = DispatchSemaphore(value: 0)
        let trap = SignalTrap(signals: [SIGUSR1], queue: DispatchQueue(label: "signal test")) {
            received.signal()
        }
        kill(getpid(), SIGUSR1)
        #expect(received.wait(timeout: .now() + 5) == .success)
        withExtendedLifetime(trap) {}
    }
}
