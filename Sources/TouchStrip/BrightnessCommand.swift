import Foundation
import TouchStripCore
import TouchStripKit

/// The `brightness` command: prints the brightness of the strip, after setting it when asked to.
enum BrightnessCommand {
    enum Request: Equatable {
        case read
        case set(Int)
    }

    /// What the words after `brightness` ask for. Nil unless there are none, or exactly one whole
    /// number from 0 to 100.
    static func request(from words: [String]) -> Request? {
        guard let word = words.first else { return .read }
        guard words.count == 1, let value = Int(word), (0...100).contains(value) else { return nil }
        return .set(value)
    }

    static func line(for reading: DDC.Reading) -> String {
        "Brightness: \(reading.current) of \(reading.maximum)"
    }

    /// Returns false, with the reason on standard error, when it cannot.
    static func run(_ request: Request) -> Bool {
        guard DisplayLocator().current() != nil else {
            return fail("the strip display is not connected.")
        }
        let control = BrightnessControl()
        if case .set(let value) = request {
            // The range is read first, so that the value is kept inside it.
            _ = control.read()
            guard control.write(value) else {
                return fail("the new brightness could not be sent to the strip display.")
            }
        }
        guard let reading = control.read() else {
            return fail("the strip display gave no brightness reading over DDC/CI.")
        }
        print(line(for: reading))
        return true
    }

    private static func fail(_ reason: String) -> Bool {
        FileHandle.standardError.write(Data("TouchStrip: \(reason)\n".utf8))
        return false
    }
}
