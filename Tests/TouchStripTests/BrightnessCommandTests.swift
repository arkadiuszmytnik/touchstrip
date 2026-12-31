import Testing
import TouchStripCore
@testable import TouchStrip

@Suite struct BrightnessCommandTests {
    @Test func readsWithoutAWord() {
        #expect(BrightnessCommand.request(from: []) == .read)
    }

    @Test(arguments: [("0", 0), ("35", 35), ("100", 100)])
    func setsAWholeNumberFrom0To100(word: String, value: Int) {
        #expect(BrightnessCommand.request(from: [word]) == .set(value))
    }

    @Test(arguments: [["101"], ["-1"], ["35.5"], ["half"], [""], ["35", "40"]])
    func rejectsEverythingElse(words: [String]) {
        #expect(BrightnessCommand.request(from: words) == nil)
    }

    @Test func describesAReading() {
        #expect(BrightnessCommand.line(for: DDC.Reading(current: 20, maximum: 100)) == "Brightness: 20 of 100")
    }
}
