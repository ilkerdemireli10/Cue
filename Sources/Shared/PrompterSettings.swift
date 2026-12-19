import SwiftUI
#if os(iOS)
import UIKit
#endif

struct RGBA: Codable, Equatable {
    var r: Double, g: Double, b: Double, a: Double = 1

    var platformColor: PlatformColor { .srgb(r, g, b, a) }
    var color: Color { Color(platform: platformColor) }

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init(_ color: Color) {
        let c = PlatformColor(color).srgbComponents
        r = c.r; g = c.g; b = c.b; a = c.a
    }

    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)
    static let yellow = RGBA(r: 1, g: 0.86, b: 0.2)
    static let green = RGBA(r: 0.35, g: 0.95, b: 0.45)
    static let navy = RGBA(r: 0.05, g: 0.08, b: 0.2)
    static let cyan = RGBA(r: 0.55, g: 0.9, b: 1)
}

/// Named colour pairs (names in words, so they never depend on seeing the colour).
struct ColorPreset: Identifiable {
    let name: String
    let text: RGBA
    let background: RGBA
    var id: String { name }

    static let all: [ColorPreset] = [
        .init(name: String(localized: "White on black"), text: .white, background: .black),
        .init(name: String(localized: "Yellow on black"), text: .yellow, background: .black),
        .init(name: String(localized: "Black on white"), text: .black, background: .white),
        .init(name: String(localized: "Green on black"), text: .green, background: .black),
        .init(name: String(localized: "Light blue on navy"), text: .cyan, background: .navy),
    ]
}

enum ScrollMode: String, Codable, CaseIterable, Identifiable {
    case scroll, voice
    var id: String { rawValue }
    var label: String { self == .scroll ? String(localized: "Scroll") : String(localized: "Voice") }
}

enum Typeface: String, Codable, CaseIterable, Identifiable {
    case system, rounded, serif, mono
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: String(localized: "System")
        case .rounded: String(localized: "Rounded")
        case .serif: String(localized: "Serif")
        case .mono: String(localized: "Monospaced")
        }
    }
}

enum TextAlign: String, Codable, CaseIterable, Identifiable {
    case left, center
    var id: String { rawValue }
    var label: String { self == .left ? String(localized: "Left") : String(localized: "Center") }
}

/// iPhone Duo: how to use the fold when the phone stands half-open.
enum DuoSplit: String, Codable, CaseIterable, Identifiable {
    case auto, always, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: String(localized: "When half-folded")
        case .always: String(localized: "Always at the fold")
        case .never: String(localized: "Never (full screen)")
        }
    }
}

struct PrompterSettings: Codable, Equatable {
    // Text
    var fontSize: Double = 64
    var typeface: Typeface = .system
    var bold = true
    var lineSpacing: Double = 1.25      // multiple of the font size
    var margin: Double = 0.08           // fraction of the width, per side
    var alignment: TextAlign = .left

    // Colours & window
    var textColor: RGBA = .white
    var backgroundColor: RGBA = .black
    var backgroundOpacity: Double = 1
    var alwaysOnTop = false

    // Scrolling
    var mode: ScrollMode = .scroll
    var speed: Double = 4               // 0.5 ... 20
    var countdown: Int = 3              // seconds, 0 = off
    var showGuide = true
    var guidePosition: Double = 0.33    // fraction of the height
    var fadeEdges = true

    // Mirroring
    var mirrorH = false
    var mirrorV = false
    var externalMirrorH = true
    var externalMirrorV = false

    // Voice
    var voiceLocale = "en-US"
    /// Optional second language for people who record in two languages ("" = none).
    var secondaryVoiceLocale = ""

    // Camera
    var showCamera = false

    // iPhone Duo
    var duoSplit: DuoSplit = .auto

    static let speedRange: ClosedRange<Double> = 0.5...20
    static let fontRange: ClosedRange<Double> = 20...180

    init() {
        #if os(iOS)
        // Phone-sized defaults: long words must fit a portrait line, and the guide sits near the camera.
        fontSize = UIDevice.current.userInterfaceIdiom == .pad ? 56 : 40
        guidePosition = 0.28
        margin = 0.06
        #endif
    }

    // Tolerant decoding: new fields fall back to defaults instead of wiping settings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PrompterSettings()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decode(T.self, forKey: k)) ?? def }
        fontSize = v(.fontSize, d.fontSize)
        typeface = v(.typeface, d.typeface)
        bold = v(.bold, d.bold)
        lineSpacing = v(.lineSpacing, d.lineSpacing)
        margin = v(.margin, d.margin)
        alignment = v(.alignment, d.alignment)
        textColor = v(.textColor, d.textColor)
        backgroundColor = v(.backgroundColor, d.backgroundColor)
        backgroundOpacity = v(.backgroundOpacity, d.backgroundOpacity)
        alwaysOnTop = v(.alwaysOnTop, d.alwaysOnTop)
        mode = v(.mode, d.mode)
        speed = v(.speed, d.speed)
        countdown = v(.countdown, d.countdown)
        showGuide = v(.showGuide, d.showGuide)
        guidePosition = v(.guidePosition, d.guidePosition)
        fadeEdges = v(.fadeEdges, d.fadeEdges)
        mirrorH = v(.mirrorH, d.mirrorH)
        mirrorV = v(.mirrorV, d.mirrorV)
        externalMirrorH = v(.externalMirrorH, d.externalMirrorH)
        externalMirrorV = v(.externalMirrorV, d.externalMirrorV)
        voiceLocale = v(.voiceLocale, d.voiceLocale)
        secondaryVoiceLocale = v(.secondaryVoiceLocale, d.secondaryVoiceLocale)
        showCamera = v(.showCamera, d.showCamera)
        duoSplit = v(.duoSplit, d.duoSplit)
        // Never trust stored numbers blindly: keep them in the ranges the UI allows.
        func clamp(_ x: Double, _ r: ClosedRange<Double>, _ def: Double) -> Double { x.isFinite ? min(max(x, r.lowerBound), r.upperBound) : def }
        fontSize = clamp(fontSize, Self.fontRange, d.fontSize)
        speed = clamp(speed, Self.speedRange, d.speed)
        lineSpacing = clamp(lineSpacing, 1...2.2, d.lineSpacing)
        margin = clamp(margin, 0...0.3, d.margin)
        guidePosition = clamp(guidePosition, 0.1...0.7, d.guidePosition)
        backgroundOpacity = clamp(backgroundOpacity, 0...1, d.backgroundOpacity)
        countdown = min(max(countdown, 0), 10)
    }
}
