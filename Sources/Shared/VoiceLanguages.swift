import Foundation

/// Languages voice scroll can follow. `native` is the name in that language, so people recognise it.
struct VoiceLanguage: Identifiable, Hashable {
    let id: String          // BCP-47, e.g. "tr-TR"
    let name: String        // English name
    let native: String      // name in the language itself
    let short: String       // two-letter tag for buttons, e.g. "TR"

    static let all: [VoiceLanguage] = [
        .init(id: "en-US", name: "English (US)", native: "English (US)", short: "EN"),
        .init(id: "en-GB", name: "English (UK)", native: "English (UK)", short: "EN"),
        .init(id: "tr-TR", name: "Turkish", native: "Türkçe", short: "TR"),
        .init(id: "es-ES", name: "Spanish", native: "Español", short: "ES"),
        .init(id: "fr-FR", name: "French", native: "Français", short: "FR"),
        .init(id: "de-DE", name: "German", native: "Deutsch", short: "DE"),
        .init(id: "ar-SA", name: "Arabic", native: "العربية", short: "AR"),
        .init(id: "it-IT", name: "Italian", native: "Italiano", short: "IT"),
        .init(id: "pt-BR", name: "Portuguese (Brazil)", native: "Português (Brasil)", short: "PT"),
    ]

    static func find(_ id: String) -> VoiceLanguage? { all.first { $0.id == id } }

    /// Best match for the device's language, else English (US).
    static var deviceDefault: VoiceLanguage {
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier ?? ""
        return all.first { $0.id == "\(lang)-\(region)" } ?? all.first { $0.id.hasPrefix(lang + "-") } ?? all[0]
    }

    /// Display label: "Turkish (Türkçe)", or just the name when they match.
    var label: String { native == name ? name : "\(name) · \(native)" }
}
