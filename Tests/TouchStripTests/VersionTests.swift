import Testing
@testable import TouchStrip

@Suite struct VersionTests {
    @Test func readsDottedNumbersWithOrWithoutTheVOfATag() {
        #expect(Version("0.1.0")?.description == "0.1.0")
        #expect(Version("v0.2.0")?.description == "0.2.0")
        #expect(Version("3")?.description == "3")
        #expect(Version("1.2.3.4")?.description == "1.2.3.4")
    }

    /// What is not a plain version is no version: guessing would install something by mistake.
    @Test func refusesEverythingElse() {
        for text in ["", "v", "1.x", "1.0-beta", "1..2", ".1", "1.", "-1", " 1.0", "1.0 ", "V1.0", "vv1",
                     "nightly", "1.0\n", "99999999999999999999", "١.٢"] {
            #expect(Version(text) == nil, "\(text)")
        }
    }

    @Test func comparesNumbersNotTexts() {
        #expect(Version("0.10.0")! > Version("0.9.0")!)
        #expect(Version("0.1.0")! < Version("0.2.0")!)
        #expect(Version("1.0.0")! > Version("0.99.99")!)
        #expect(Version("1.0.1")! > Version("1.0")!)
        #expect(!(Version("0.2.0")! < Version("0.2.0")!))
    }

    @Test func countsMissingPartsAsZero() {
        #expect(Version("1.0") == Version("1.0.0"))
        #expect(Version("v2") == Version("2.0.0"))
        #expect(!(Version("1.0")! < Version("1.0.0")!))
        #expect(!(Version("1.0.0")! < Version("1.0")!))
    }
}
