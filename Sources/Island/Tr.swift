import Foundation
import ObjectiveC

/// Langue de l'interface. Réglage « Langue » : Automatique (celle du Mac), Français ou English.
/// Le texte de l'app est écrit en français ; `Tr.english` donne la version anglaise de chaque phrase.
/// SwiftUI cherche chaque `Text("…")` dans le « bundle » : on y répond avec la traduction (voir TrBundle),
/// ce qui traduit tout l'écran sans toucher à chaque ligne. Pour un texte calculé : `tr("…")`.
enum Tr {
    /// "auto", "fr" ou "en".
    static var choice: String {
        get { ProcessInfo.processInfo.environment["ISLAND_LANG"] ?? UserDefaults.standard.string(forKey: "language") ?? "auto" }
        set { UserDefaults.standard.set(newValue, forKey: "language") }
    }

    /// La langue réellement utilisée : « fr » ou « en ».
    static var code: String {
        if choice == "fr" || choice == "en" { return choice }
        return (Locale.preferredLanguages.first ?? "en").hasPrefix("fr") ? "fr" : "en"
    }

    /// Installe la traduction (à appeler une fois au démarrage).
    static func install() { object_setClass(Bundle.main, TrBundle.self) }

    static func text(_ fr: String) -> String { code == "fr" ? fr : (english[fr] ?? fr) }
}

/// Le « bundle » de l'app, qui répond en anglais quand la langue est l'anglais.
private final class TrBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if Tr.code == "en", let en = Tr.english[key] { return en }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}

func tr(_ fr: String) -> String { Tr.text(fr) }
