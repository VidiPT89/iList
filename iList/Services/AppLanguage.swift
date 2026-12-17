import Foundation

/// Idioma escolhido na app (independente do sistema).
enum AppLanguage {
    static let key = "languagePreference"
    static let portuguese = "pt-PT"
    static let english = "en"

    static var current: String { UserDefaults.standard.string(forKey: key) ?? portuguese }
    static var locale: Locale { Locale(identifier: current) }
    static var isEnglish: Bool { current == english }

    /// Corre no arranque, antes da interface. Quem já usava a app fica com o português que via;
    /// numa instalação nova, segue o idioma do telemóvel.
    static func configure(defaults: UserDefaults = .standard,
                          preferred: [String] = Locale.preferredLanguages) {
        guard defaults.string(forKey: key) == nil else { return }
        let isUpgrade = defaults.object(forKey: "currentHouseholdId") != nil
        defaults.set(isUpgrade ? portuguese : preferredLanguage(preferred), forKey: key)
    }

    static func preferredLanguage(_ preferred: [String]) -> String {
        (preferred.first ?? "pt").lowercased().hasPrefix("pt") ? portuguese : english
    }
}

/// Texto localizado segundo o idioma escolhido na app (não o do sistema).
func L(_ key: String) -> String {
    guard let path = Bundle.main.path(forResource: AppLanguage.current, ofType: "lproj"),
          let bundle = Bundle(path: path) else {
        return NSLocalizedString(key, comment: "")
    }
    return bundle.localizedString(forKey: key, value: nil, table: nil)
}

/// Texto com contagem: com 1 usa a chave `<key>.one`.
func L(_ key: String, count: Int) -> String {
    count == 1 ? L(key + ".one") : String(format: L(key), count)
}
