import Foundation
import Testing
@testable import TouchStrip

/// The translations live outside the package, in the folder the app bundle is assembled from.
@Suite struct TextTests {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("packaging/Resources")

    /// Every language the bundle carries, by the name of its folder.
    private static func languages() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: resources.path)
            .filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted()
    }

    /// The languages that are translations. English is the language the texts are written in.
    private static func translations() throws -> [String] {
        try languages().filter { $0 != "en" }
    }

    private static func table(_ language: String) throws -> [String: String] {
        let url = resources.appendingPathComponent("\(language).lproj/Localizable.strings")
        return try #require(NSDictionary(contentsOf: url) as? [String: String], "cannot read \(url.path)")
    }

    /// Everything `String(format:)` would take for a placeholder, in order: `%@`, `%ld`, `%+.0f`,
    /// `%08X`, and also what no text here uses, such as `%s`, which would read an argument that
    /// is not there.
    private static func placeholders(_ text: String) -> [String] {
        let pattern = #/%(?:\d+\$)?[-+ #0-9.*]*(?:hh|h|ll|l|q|z|j|t|L)?[@a-zA-Z%]/#
        return text.matches(of: pattern).map { String($0.output) }
    }

    @Test func recognisesEveryKindOfPlaceholder() {
        #expect(Self.placeholders("Display: %ld x %ld") == ["%ld", "%ld"])
        #expect(Self.placeholders(", off by %+.0f, %+.0f") == ["%+.0f", "%+.0f"])
        #expect(Self.placeholders("(0x%08X) %@") == ["%08X", "%@"])
        #expect(Self.placeholders("%s %lu %i %1$@ 100%%") == ["%s", "%lu", "%i", "%1$@", "%%"])
        #expect(Self.placeholders("no placeholder, 100 percent") == [])
    }

    @Test func thereIsATranslationToCheck() throws {
        #expect(try Self.translations().contains("pl"))
    }

    @Test func everyTextIsTranslatedIntoEveryLanguage() throws {
        for language in try Self.translations() {
            let table = try Self.table(language)
            let missing = Text.allCases.map(\.rawValue).filter { table[$0] == nil }
            #expect(missing == [], "\(language)")
        }
    }

    @Test func noTranslationIsLeftOverFromATextThatIsGone() throws {
        let keys = Set(Text.allCases.map(\.rawValue))
        for language in try Self.languages() {
            #expect(try Self.table(language).keys.filter { !keys.contains($0) }.sorted() == [], "\(language)")
        }
    }

    /// A translation with other placeholders would print garbage or crash when it is filled in.
    @Test func translationsKeepThePlaceholders() throws {
        for language in try Self.translations() {
            for (key, translation) in try Self.table(language) {
                #expect(Self.placeholders(translation) == Self.placeholders(key), "\(language): \(key)")
            }
        }
    }

    /// The texts that read the same in a language as in English, by language. A translation that
    /// equals the English text and is not named here was most likely forgotten.
    ///
    /// OK is OK in many languages, and some share a word with English. Accessibility and Input
    /// Monitoring stay English in the languages macOS itself does not speak: there the user finds
    /// the two permissions in System Settings under those names.
    private static let sameAsEnglish: [String: Set<String>] = [
        "be": ["Accessibility", "Input Monitoring"],
        "bg": ["OK", "Accessibility", "Input Monitoring"],
        "cs": ["OK"],
        "da": ["OK", "Controller: %@", "Version: %@"],
        "de": ["OK", "Controller: %@", "Display: %ld x %ld", "Version: %@"],
        "el": ["OK"],
        "et": ["OK", "Accessibility", "Input Monitoring"],
        "fi": ["OK"],
        "fr": ["OK"],
        "ga": ["OK", "Accessibility", "Input Monitoring"],
        "hu": ["OK"],
        "is": ["Accessibility", "Input Monitoring"],
        "it": ["OK", "Controller: %@"],
        "ja": ["OK"],
        "lt": ["Accessibility", "Input Monitoring"],
        "lv": ["Accessibility", "Input Monitoring"],
        "mk": ["Accessibility", "Input Monitoring"],
        "mt": ["Settings", "OK", "Accessibility", "Input Monitoring"],
        "nb": ["OK"],
        "nl": ["Later", "OK", "Controller: %@"],
        "pl": ["OK"],
        "pt-BR": ["OK"],
        "pt-PT": ["OK"],
        "ro": ["OK"],
        "sr": ["Accessibility", "Input Monitoring"],
        "sv": ["OK", "Version: %@"],
        "uk": ["OK"],
    ]

    @Test func noTextIsLeftInEnglishByMistake() throws {
        for language in try Self.translations() {
            let table = try Self.table(language)
            let allowed = Self.sameAsEnglish[language] ?? []
            #expect(table.filter { $0.key == $0.value && !allowed.contains($0.key) }.keys.sorted() == [],
                    "\(language): translate these, or name them in sameAsEnglish")
            #expect(table.values.allSatisfy { !$0.isEmpty && !$0.contains("\u{2014}") }, "\(language)")
        }
    }

    /// A run of Latin letters or numbers in a line written from right to left is wrapped in a pair
    /// of marks that keep it in its own order. A mark without its partner would turn the rest of
    /// the line around.
    @Test func theMarksAroundLeftToRightRunsComeInPairs() throws {
        let opening: Set<Unicode.Scalar> = ["\u{2066}", "\u{2067}", "\u{2068}"]
        for language in try Self.translations() {
            for (key, translation) in try Self.table(language) {
                var open = 0
                var closedTooOften = false
                for scalar in translation.unicodeScalars {
                    if opening.contains(scalar) { open += 1 }
                    if scalar == "\u{2069}" { open -= 1 }
                    if open < 0 { closedTooOften = true }
                }
                #expect(open == 0 && !closedTooOften, "\(language): \(key)")
            }
        }
    }

    /// What is written from right to left needs those marks, and nothing else does.
    @Test func onlyRightToLeftLanguagesUseThoseMarks() throws {
        for language in try Self.translations() {
            let marked = try Self.table(language).values.contains { $0.unicodeScalars.contains("\u{2066}") }
            #expect(marked == Language.isRightToLeft(language), "\(language)")
        }
    }

    /// The texts that hold a run written from left to right: numbers in an order, a version, a
    /// path, a code. Without the marks around it such a run is reordered inside a right-to-left
    /// line: "100, 250" would read "250 ,100". Paired marks alone would not notice a text that
    /// has lost both of its marks.
    private static let holdLeftToRightRuns: Set<Text> = [
        .updateAvailable, .updateAvailableDetail, .upToDateDetail, .cannotReplaceHere, .fullLogIn,
        .cannotOpen, .displaySize, .version, .scrolled, .eventAt, .offTarget,
    ]

    @Test func everyRightToLeftTextWithALeftToRightRunCarriesTheMarks() throws {
        let expected = Set(Self.holdLeftToRightRuns.map(\.rawValue))
        for language in try Self.translations() where Language.isRightToLeft(language) {
            let marked = try Self.table(language).filter { $0.value.unicodeScalars.contains("\u{2066}") }.keys
            #expect(Set(marked).symmetricDifference(expected).sorted() == [], "\(language)")
        }
    }

    /// The table is read as a dictionary, which keeps one value for a key and says nothing about
    /// a second one. A key written twice would silently replace a translation by the later line.
    @Test func noTextIsTranslatedTwiceInOneLanguage() throws {
        for language in try Self.translations() {
            let url = Self.resources.appendingPathComponent("\(language).lproj/Localizable.strings")
            let entries = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
                .filter { $0.drop { $0 == " " || $0 == "\t" }.hasPrefix("\"") }
            #expect(entries.count == (try Self.table(language)).count, "\(language)")
        }
    }

    @Test func theBundleDeclaresTheLanguagesItCarries() throws {
        let plist = Self.resources.deletingLastPathComponent().appendingPathComponent("Info.plist")
        let info = try #require(NSDictionary(contentsOf: plist) as? [String: Any])
        let declared = try #require(info["CFBundleLocalizations"] as? [String])
        #expect(try declared.sorted() == Self.languages())
        #expect(declared.contains("en") && declared.contains("pl"))
        #expect(info["CFBundleDevelopmentRegion"] as? String == "en")
    }

    @Test func fillsInNumbersAndNames() {
        #expect(Text.displaySize.localized(2560, 720) == "Display: 2560 x 720")
        #expect(Text.targetOf.localized(2, 5) == "Target 2 of 5")
        #expect(Text.permissionGranted.localized("Accessibility") == "Accessibility: granted")
        #expect(Text.offTarget.localized(-3.4, 12.0) == ", off target by -3, +12")
        #expect(Text.cannotOpen.localized(UInt32(0xE000_02C5)) == "cannot open (0xE00002C5)")
        #expect(Text.githubAnswered.english(403) == "GitHub answered with status 403.")
    }

    /// A text of a language with its placeholders filled in, as the app does it in that language.
    private static func filled(_ language: String, _ text: Text, _ arguments: CVarArg...) throws -> String {
        String(format: try #require(try table(language)[text.rawValue]), arguments: arguments)
    }

    /// The numbers of a line of Arabic stay in the order they were given, inside their marks.
    @Test func theArabicTextsKeepTheirNumbersInOrder() throws {
        #expect(try Self.filled("ar", .displaySize, 2560, 720) == "شاشة العرض: \u{2066}2560 x 720\u{2069}")
        #expect(try Self.filled("ar", .offTarget, -3.4, 12.0).hasSuffix("\u{2066}-3, +12\u{2069}"))
    }

    @Test func textsInOtherScriptsFillInTheSameWay() throws {
        #expect(try Self.filled("ja", .displaySize, 2560, 720) == "ディスプレイ: 2560 x 720")
        #expect(try Self.filled("zh-Hans", .targetOf, 2, 5) == "第2个目标，共5个")
        #expect(try Self.filled("el", .targetOf, 2, 5) == "Στόχος 2 από 5")
        #expect(try Self.filled("uk", .targetOf, 2, 5) == "Ціль 2 з 5")
        #expect(try Self.filled("hi", .targetOf, 2, 5) == "लक्ष्य 2/5")
        #expect(try Self.filled("de", .cannotOpen, UInt32(0xE000_02C5)) == "kann nicht geöffnet werden (0xE00002C5)")
    }

    /// Filled in from the Polish table, as the app does it under a Polish system.
    @Test func thePolishTextsFillInTheSameWay() throws {
        func filled(_ text: Text, _ arguments: CVarArg...) throws -> String {
            String(format: try #require(try Self.table("pl")[text.rawValue]), arguments: arguments)
        }
        #expect(try filled(.displaySize, 2560, 720) == "Ekran: 2560 x 720")
        #expect(try filled(.targetOf, 2, 5) == "Cel 2 z 5")
        #expect(try filled(.cannotOpen, UInt32(0xE000_02C5)) == "nie można otworzyć (0xE00002C5)")
        #expect(try filled(.permissionGranted, try filled(.accessibility)) == "Dostępność: przyznano")
        #expect(try filled(.permissionOpenSettings, try filled(.inputMonitoring))
            == "Monitorowanie wprowadzania: brak uprawnienia, otwórz Ustawienia systemowe…")
    }
}
