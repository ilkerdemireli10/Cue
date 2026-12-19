import Foundation

struct Script: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var body: String
    var createdAt = Date()
    var updatedAt = Date()

    /// Nothing typed: no title and no text.
    var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var wordCount: Int {
        body.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    /// Title shown in lists: the explicit title, else the first line of the body.
    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let first = body.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? String(localized: "Untitled Script") : String(trimmed.prefix(60))
    }

    var preview: String {
        let flat = body.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return flat.isEmpty ? String(localized: "No text yet") : String(flat.prefix(120))
    }

    /// Minutes to read aloud at a typical speaking pace.
    func readingMinutes(wordsPerMinute: Double = 150) -> Double {
        Double(wordCount) / wordsPerMinute
    }

    static let sampleTurkish = Script(title: "Cue'ya hoş geldiniz", body: """
    Merhaba, Cue'ya hoş geldiniz. Bu metni yüksek sesle okuyarak uygulamayı tanıyın.

    Kaydırmayı başlatmak ve durdurmak için metne iki kez dokunun. Parmağınızla sürükleyerek metni elle kaydırabilirsiniz.

    Ekranın solundaki oka bakın. Bu sizin okuma kılavuzunuzdur. Gözlerinizi onun yakınında tutun, kelimeler size gelecektir.

    Metnin sesinizi takip etmesini ister misiniz? Modu Kaydırma'dan Ses'e geçirin. Cue siz konuşurken dinler ve sizinle birlikte ilerler.

    İki dilde mi kayıt yapıyorsunuz? Dil düğmesine bir kez dokunun, Cue diğer dilde dinlemeye devam eder.

    Video mu kaydediyorsunuz? Kamerayı açın, kırmızı kayıt düğmesine basın ve okuyun. Videonuz filigran olmadan kaydedilir.

    Hepsi bu kadar. Kendi metninizi yazın ve başlayın. Bol şans!
    """)

    static var sample: Script {
        #if os(iOS)
        Script(title: "Welcome to Cue", body: """
        Welcome to Cue, your teleprompter. Read this out loud to get a feel for it.

        Double-tap the text to start and stop scrolling. Drag to scroll by hand, and pinch to make the words bigger or smaller.

        Look at the arrow on the left side of the screen. That is your reading guide. Keep your eyes near it and the words will come to you.

        Want the script to follow your voice instead? Switch the mode from Scroll to Voice. Cue listens as you speak and moves along with you, pausing when you pause.

        Recording a video? Turn on the camera, tap the red record button, and read. Your video is saved to Photos, with no watermark.

        Got an Apple Watch? Open Cue on it to play, pause and change the speed from your wrist.

        On an iPhone Duo, stand the phone half-open. The script shows on the top half and big controls on the bottom half.

        That is everything. Write your own script, then tap Start. Good luck out there.
        """)
        #else
        Script(title: "Welcome to Cue", body: """
        Welcome to Cue, your teleprompter. Read this out loud to get a feel for it.

        Press the space bar to start and stop scrolling. The up and down arrow keys change the speed, and the left and right arrows jump back or forward a few lines.

        Look at the arrow on the left side of the screen. That is your reading guide. Keep your eyes near it and the words will come to you.

        Want the script to follow your voice instead? Switch the mode at the bottom from Scroll to Voice. Cue listens as you speak and moves along with you, pausing when you pause.

        Recording a video? Turn on the camera, press the red record button, and read. Your video is saved to the Cue folder inside Movies, with no watermark.

        Using a mirror rig? Flip the text horizontally from the settings panel, or send a flipped copy to an external display while your own screen stays readable.

        You can make the background see-through and keep this window above all others, so it floats right under your camera during a video call.

        That is everything. Write your own script in the main window, then press Start Prompting. Good luck out there.
        """)
        #endif
    }
}
