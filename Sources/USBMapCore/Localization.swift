import Foundation

/// Application localization.
///
/// The original Italian strings serve as lookup keys and fallbacks for missing translations.
/// Each language has a Localizable.strings file in its own .lproj resource folder.
/// Format strings use %@ placeholders. The caller passes each value as text.
public enum Loc {

    public struct Language: Identifiable, Hashable, Sendable {
        public let code: String   // codice della cartella .lproj
        public let name: String   // nome nella lingua stessa
        public var id: String { code }
        init(_ code: String, _ name: String) { self.code = code; self.name = name }
    }

    /// Languages available in the app.
    public static let supportedLanguages: [Language] = [
        Language("it", "Italiano"),
        Language("en", "English"),
        Language("es", "Español"),
        Language("fr", "Français"),
        Language("de", "Deutsch"),
        Language("pt", "Português"),
        Language("ru", "Русский"),
        Language("zh-Hans", "简体中文"),
        Language("ja", "日本語")
    ]

    /// Resource bundle containing the .lproj folders, configured at launch.
    public static var resourceBundle: Bundle? { didSet { reload() } }

    /// User preference. A nil value follows the system language.
    public static var languageOverride: String? { didSet { reload() } }

    /// The language currently in use.
    public private(set) static var currentLanguage = "it"
    private static var table: Bundle?

    private static func reload() {
        let codes = supportedLanguages.map(\.code)
        if let o = languageOverride, codes.contains(o) {
            currentLanguage = o
        } else {
            currentLanguage = Bundle.preferredLocalizations(from: codes, forPreferences: Locale.preferredLanguages).first ?? "it"
        }
        if let base = resourceBundle,
           let path = base.path(forResource: currentLanguage, ofType: "lproj")
                ?? base.path(forResource: currentLanguage.lowercased(), ofType: "lproj") {
            table = Bundle(path: path)
        } else {
            table = nil
        }
    }

    /// Looks up the Italian key and substitutes any arguments into %@ placeholders.
    public static func tr(_ key: String, _ args: [String] = []) -> String {
        let format = table?.localizedString(forKey: key, value: key, table: "Localizable") ?? key
        guard !args.isEmpty else { return format }
        return String(format: format, arguments: args.map { $0 as CVarArg })
    }

    public static var locale: Locale { Locale(identifier: currentLanguage) }
}

/// Shorthand for translating a key with optional formatting arguments.
public func L(_ key: String, _ args: CustomStringConvertible...) -> String {
    Loc.tr(key, args.map(\.description))
}
