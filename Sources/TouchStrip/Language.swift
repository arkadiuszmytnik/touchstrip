import Foundation

/// The languages the app can show its texts in. Which ones there are is read from the bundle: every
/// `<code>.lproj` folder in it is one, so a new translation appears under Settings by itself.
///
/// Without a choice the app follows the system, as every Mac app does: the language order of the
/// system, or the language set for this app under System Settings > General > Language & Region.
enum Language {
    /// The codes of the languages a bundle carries, sorted by the name each one calls itself.
    static func available(in bundle: Bundle = .main) -> [String] {
        // A set, because a bundle lists a language once for its folder and once more when its
        // Info.plist names it, as the app's does.
        Set(bundle.localizations).subtracting(["Base"])
            .sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }
    }

    /// The code, if it names a language that is there. A choice stored for a language that has
    /// since gone counts as no choice.
    static func chosen(_ code: String?, among available: [String]) -> String? {
        code.flatMap { available.contains($0) ? $0 : nil }
    }

    /// Where the texts of a language are: its folder in the bundle. Without a choice it is the
    /// bundle itself, which answers in the language of the system.
    static func texts(for code: String?, in bundle: Bundle = .main) -> Bundle {
        guard let code = chosen(code, among: available(in: bundle)),
              let path = bundle.path(forResource: code, ofType: "lproj"),
              let texts = Bundle(path: path) else { return bundle }
        return texts
    }

    /// The language a source of texts answers in: that of its folder, or for a whole bundle the one
    /// the system picked among those the bundle carries.
    static func code(of texts: Bundle) -> String? {
        let folder = texts.bundleURL
        return folder.pathExtension == "lproj" ? folder.deletingPathExtension().lastPathComponent
            : texts.preferredLocalizations.first
    }

    /// Whether a language is written from right to left, as Arabic is. The menu and the test screen
    /// are then laid out the other way round.
    static func isRightToLeft(_ code: String) -> Bool {
        Locale.Language(identifier: code).characterDirection == .rightToLeft
    }

    /// The name a language calls itself by, the way a list of languages shows it: "English",
    /// "Polski". Someone who cannot read the language the app is in still finds their own.
    static func name(of code: String) -> String {
        let locale = Locale(identifier: code)
        guard let name = locale.localizedString(forIdentifier: code), !name.isEmpty else { return code }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}
