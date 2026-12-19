import Foundation

/// Languages voice scroll can follow. `native` is the name in that language, so people recognise it.
struct VoiceLanguage: Identifiable, Hashable {
    let id: String          // BCP-47, e.g. "tr-TR"
    let english: String     // English name, used when the system has no name for it
    let native: String      // name in the language itself
    let short: String       // two-letter tag for buttons, e.g. "TR"

    static let all: [VoiceLanguage] = [
        .init(id: "en-US", english: "English (US)", native: "English (US)", short: "EN"),
        .init(id: "en-GB", english: "English (UK)", native: "English (UK)", short: "EN"),
        .init(id: "tr-TR", english: "Turkish", native: "Türkçe", short: "TR"),
        .init(id: "es-ES", english: "Spanish", native: "Español", short: "ES"),
        .init(id: "fr-FR", english: "French", native: "Français", short: "FR"),
        .init(id: "de-DE", english: "German", native: "Deutsch", short: "DE"),
        .init(id: "ar-SA", english: "Arabic", native: "العربية", short: "AR"),
        .init(id: "it-IT", english: "Italian", native: "Italiano", short: "IT"),
        .init(id: "pt-BR", english: "Portuguese (Brazil)", native: "Português (Brasil)", short: "PT"),
    ]

    /// The language's name in the phone's own language ("Turkish" in English, "Türkçe" in Turkish).
    var name: String {
        let n = Locale.current.localizedString(forIdentifier: id) ?? english
        return n.prefix(1).uppercased() + n.dropFirst()
    }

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
