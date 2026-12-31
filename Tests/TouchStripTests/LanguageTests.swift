import Foundation
import Testing
@testable import TouchStrip

/// The languages are read from a bundle. The folder the app bundle gets its translations from
/// serves as one here.
@Suite struct LanguageTests {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("packaging/Resources")

    private func bundle() throws -> Bundle {
        try #require(Bundle(path: Self.resources.path))
    }

    /// Whatever languages there are: a new one is a new folder and nothing else.
    @Test func listsTheLanguagesTheBundleCarries() throws {
        let folders = try FileManager.default.contentsOfDirectory(atPath: Self.resources.path)
            .filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }
        let available = Language.available(in: try bundle())
        #expect(Set(available) == Set(folders))
        #expect(available.count == folders.count)
        #expect(available.contains("en") && available.contains("pl"))
    }

    /// An app bundle names its languages twice: as folders and in its Info.plist, as the app does
    /// with CFBundleLocalizations. Each language is still listed once.
    @Test func listsEachLanguageOfAnAppBundleOnce() throws {
        let app = FileManager.default.temporaryDirectory
            .appendingPathComponent("TouchStripTests-\(UUID().uuidString)/Some.app")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        for code in ["en", "pl"] {
            try FileManager.default.copyItem(at: Self.resources.appendingPathComponent("\(code).lproj"),
                                             to: resources.appendingPathComponent("\(code).lproj"))
        }
        let info: NSDictionary = ["CFBundleIdentifier": "test.some", "CFBundleLocalizations": ["en", "pl"],
                                  "CFBundleDevelopmentRegion": "en"]
        try #require(info.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true))

        let bundle = try #require(Bundle(path: app.path))
        #expect(Language.available(in: bundle) == ["en", "pl"])
        #expect(Text.testScreen.localized(in: Language.texts(for: "pl", in: bundle)) == "Ekran testowy")
        #expect(Text.testScreen.localized(in: Language.texts(for: "en", in: bundle)) == "Test Screen")
    }

    /// A bare binary has no translations, and then there is nothing to choose from.
    @Test func aBundleWithoutTranslationsHasNoLanguages() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TouchStripTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(Language.available(in: try #require(Bundle(path: folder.path))) == [])
    }

    @Test func callsEachLanguageByItsOwnName() {
        #expect(Language.name(of: "en") == "English")
        #expect(Language.name(of: "pl") == "Polski")
        #expect(Language.name(of: "de") == "Deutsch")
        #expect(Language.name(of: "pt-BR") == "Português (Brasil)")
        #expect(Language.name(of: "pt-PT") == "Português (Portugal)")
        #expect(Language.name(of: "nb") == "Norsk bokmål")
        #expect(Language.name(of: "el") == "Ελληνικά")
        #expect(Language.name(of: "uk") == "Українська")
        #expect(Language.name(of: "ar") == "العربية")
        #expect(Language.name(of: "hi") == "हिन्दी")
        #expect(Language.name(of: "ja") == "日本語")
        #expect(Language.name(of: "zh-Hans") == "简体中文")
    }

    /// Each one has a name of its own to be found under, which is not its code.
    @Test func everyLanguageCarriedHasAName() throws {
        let names = Language.available(in: try bundle()).map { (code: $0, name: Language.name(of: $0)) }
        for language in names {
            #expect(language.name != language.code && !language.name.isEmpty, "\(language.code)")
        }
        #expect(Set(names.map(\.name)).count == names.count)
    }

    @Test func knowsWhichLanguagesAreWrittenFromRightToLeft() {
        #expect(Language.isRightToLeft("ar"))
        #expect(Language.isRightToLeft("he"))
        for code in ["en", "pl", "el", "ru", "hi", "ja", "zh-Hans"] {
            #expect(!Language.isRightToLeft(code), "\(code)")
        }
    }

    @Test func tellsWhichLanguageASourceOfTextsIsIn() throws {
        let bundle = try bundle()
        #expect(Language.code(of: Language.texts(for: "ar", in: bundle)) == "ar")
        #expect(Language.code(of: Language.texts(for: "pt-BR", in: bundle)) == "pt-BR")
        // The bundle itself answers in whichever of its languages the system prefers.
        let preferred = try #require(Language.code(of: bundle))
        #expect(Language.available(in: bundle).contains(preferred))
    }

    /// What the menus and the test screen go by: the direction of the texts the app shows.
    @Test func tellsWhichWayASourceOfTextsIsWritten() throws {
        let bundle = try bundle()
        #expect(Text.isRightToLeft(in: Language.texts(for: "ar", in: bundle)))
        #expect(!Text.isRightToLeft(in: Language.texts(for: "pl", in: bundle)))
        #expect(!Text.isRightToLeft(in: Language.texts(for: "ja", in: bundle)))
    }

    /// The test process shows English, see below, and English runs from left to right.
    @Test func aProcessWithoutTranslationsIsLaidOutFromLeftToRight() {
        #expect(!Text.isRightToLeft)
    }

    @Test func sortsTheLanguagesByThoseNames() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TouchStripTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        // By code this would read de, en, fi, pl. By name it is Deutsch, English, Polski, Suomi,
        // and a Base folder is no language.
        for code in ["pl", "fi", "Base", "en", "de"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("\(code).lproj"),
                                                    withIntermediateDirectories: true)
            try "".write(to: folder.appendingPathComponent("\(code).lproj/Localizable.strings"),
                         atomically: true, encoding: .utf8)
        }
        #expect(Language.available(in: try #require(Bundle(path: folder.path))) == ["de", "en", "pl", "fi"])
    }

    @Test func takesAChoiceOnlyForALanguageThatIsThere() {
        #expect(Language.chosen("pl", among: ["en", "pl"]) == "pl")
        #expect(Language.chosen(nil, among: ["en", "pl"]) == nil)
        // Stored once, and the translation has since been removed.
        #expect(Language.chosen("zxx", among: ["en", "pl"]) == nil)
        #expect(Language.chosen("pl", among: []) == nil)
    }

    @Test func showsTheTextsOfTheChosenLanguage() throws {
        let bundle = try bundle()
        let polish = Language.texts(for: "pl", in: bundle)
        #expect(Text.brightness.localized(in: polish) == "Jasność")
        #expect(Text.language.localized(in: polish) == "Język")
        #expect(Text.systemLanguage.localized(in: polish) == "Język systemu")
        #expect(Text.ok.localized(in: polish) == "OK")

        // English is the language the texts are written in: its table is empty.
        let english = Language.texts(for: "en", in: bundle)
        #expect(english !== bundle)
        #expect(Text.brightness.localized(in: english) == "Brightness")
        #expect(Text.language.localized(in: english) == "Language")
    }

    /// Chosen explicitly, a language holds whatever the system would pick: every text comes from
    /// its own table.
    @Test func everyTextOfAChosenLanguageComesFromItsTable() throws {
        let bundle = try bundle()
        let table = try #require(NSDictionary(contentsOf: Self.resources
            .appendingPathComponent("pl.lproj/Localizable.strings")) as? [String: String])
        let polish = Language.texts(for: "pl", in: bundle)
        for text in Text.allCases {
            #expect(text.localized(in: polish) == table[text.rawValue], "\(text.rawValue)")
        }
        let english = Language.texts(for: "en", in: bundle)
        for text in Text.allCases {
            #expect(text.localized(in: english) == text.rawValue)
        }
    }

    @Test func followsTheSystemWithoutAChoice() throws {
        let bundle = try bundle()
        #expect(Language.texts(for: nil, in: bundle) === bundle)
        // "zxx" is the code for "no language", so no translation will ever carry it.
        #expect(Language.texts(for: "zxx", in: bundle) === bundle)
        #expect(Language.texts(for: "", in: bundle) === bundle)
    }

    /// The test process has no translations, like a bare binary: texts stay English there,
    /// whatever is asked for.
    @Test func aProcessWithoutTranslationsShowsEnglish() {
        #expect(Language.texts(for: "pl") === Bundle.main)
        #expect(Text.brightness.localized == "Brightness")
    }
}

@Suite struct LanguageSettingTests {
    @Test func remembersTheChoiceAndForgetsItAgain() {
        let defaults = MemoryDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.language == nil)
        settings.language = "pl"
        #expect(settings.language == "pl")
        #expect(Settings(defaults: defaults).language == "pl")
        settings.language = nil
        #expect(settings.language == nil)
    }

    @Test func listsTheSystemFirstAndMarksTheChoice() {
        typealias Choice = StatusMenu.LanguageChoice
        #expect(StatusMenu.languageChoices(available: ["en", "pl"], chosen: nil) == [
            Choice(code: nil, title: "System Language", isOn: true),
            Choice(code: "en", title: "English", isOn: false),
            Choice(code: "pl", title: "Polski", isOn: false),
        ])
        #expect(StatusMenu.languageChoices(available: ["en", "pl"], chosen: "pl").map(\.isOn) == [false, false, true])
        #expect(StatusMenu.languageChoices(available: ["en", "pl"], chosen: "en").map(\.isOn) == [false, true, false])
    }

    /// A choice for a language that is gone must not leave the list without a mark.
    @Test func marksTheSystemWhenTheChosenLanguageIsGone() {
        #expect(StatusMenu.languageChoices(available: ["en", "pl"], chosen: "zxx").map(\.isOn) == [true, false, false])
    }
}
