import Foundation

/// Turns signals that would end the process on the spot into a call of `handler`, so that the app
/// can release whatever it holds down before it quits.
final class SignalTrap {
    private let sources: [any DispatchSourceSignal]

    init(signals: [Int32], queue: DispatchQueue = .main, handler: @escaping () -> Void) {
        sources = signals.map { number in
            // The default action would kill the process before the source gets to run.
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler(handler: handler)
            source.activate()
            return source
        }
    }
}
