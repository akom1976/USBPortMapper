import Foundation

/// Localizzazione dell'app.
///
/// Le chiavi sono le frasi italiane originali: se manca una traduzione viene mostrato l'italiano.
/// I file `Localizable.strings` stanno nelle cartelle `<lingua>.lproj` delle risorse dell'app.
/// Le frasi con valori variabili usano `%@` (tutti i valori vengono passati come testo).
public enum Loc {

    public struct Language: Identifiable, Hashable, Sendable {
        public let code: String   // codice della cartella .lproj
        public let name: String   // nome nella lingua stessa
        public var id: String { code }
        init(_ code: String, _ name: String) { self.code = code; self.name = name }
    }

    /// Lingue supportate.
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

    /// Bundle che contiene le cartelle .lproj (impostato dall'app all'avvio).
    public static var resourceBundle: Bundle? { didSet { reload() } }

    /// Lingua scelta nell'app; `nil` = segui la lingua di sistema.
    public static var languageOverride: String? { didSet { reload() } }

    /// Lingua effettivamente in uso.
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

    /// Traduce una frase (chiave = testo italiano). Con argomenti sostituisce i `%@`.
    public static func tr(_ key: String, _ args: [String] = []) -> String {
        let format = table?.localizedString(forKey: key, value: key, table: "Localizable") ?? key
        guard !args.isEmpty else { return format }
        return String(format: format, arguments: args.map { $0 as CVarArg })
    }

    public static var locale: Locale { Locale(identifier: currentLanguage) }
}

/// Scorciatoia: `L("Testo")` oppure `L("Porta %@ su %@", nome, controller)`.
public func L(_ key: String, _ args: CustomStringConvertible...) -> String {
    Loc.tr(key, args.map(\.description))
}
