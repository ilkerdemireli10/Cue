import Foundation

/// What a remote (Apple Watch, or iPhone driving a Mac) can ask the prompter to do.
enum RemoteCommand: String, Codable, Sendable {
    case toggle, back, forward, restart, faster, slower, toggleRecord, toggleMode
    case start          // open the selected script in the prompter (if needed) and play
    case setSpeed       // value = new speed
    case switchLanguage // swap between the two voice languages
}

struct RemoteMessage: Codable, Sendable, Equatable {
    var command: RemoteCommand
    var value: Double? = nil
}

/// Snapshot of the prompter for a remote to display.
struct RemoteState: Codable, Sendable, Equatable {
    var title = ""
    var hasScript = false
    /// The prompter screen/window is open.
    var prompterOpen = false
    var isPlaying = false
    var countdown: Int?
    var progress = 0.0
    var remainingSeconds = 0.0
    var speed = 4.0
    var voiceMode = false
    /// Voice language now, and the other one a tap away ("" when only one is set).
    var language = ""
    var otherLanguage = ""
    var cameraOn = false
    var recording = false
    /// Which device is being controlled, e.g. "iPhone" or the Mac's name.
    var deviceName = ""

    static let speedRange: ClosedRange<Double> = 0.5...20
}

enum RemoteCodec {
    static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }
    static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
