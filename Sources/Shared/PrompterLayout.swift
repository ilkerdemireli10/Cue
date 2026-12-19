import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum TextKey {
    /// Lowercased, accent-free, letters and digits only. Used to match speech to script words.
    static func normalize(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "ı", with: "i")
            .replacingOccurrences(of: "İ", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
        return String(String.UnicodeScalarView(t.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }
}

/// TextKit layout of the script, shared by every prompter surface (main window and external display).
/// Coordinates are "layout points": the width of the primary prompter view.
@MainActor
final class PrompterLayout {
    struct Word { let range: NSRange; let key: String }

    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: 800, height: CGFloat.greatestFiniteMagnitude))

    private(set) var words: [Word] = []
    private(set) var font = PlatformFont.systemFont(ofSize: 64)
    private(set) var baseLineHeight: CGFloat = 76
    private(set) var lineStep: CGFloat = 90
    private(set) var text = ""
    private(set) var spokenUpTo = 0
    /// Bumped whenever the whole text's look changes (content, style, width).
    private(set) var version = 0
    /// Bumped on each spoken-word dimming change; `spokenChanges` says which characters changed,
    /// so the renderer only redraws the tiles that contain them.
    private(set) var spokenVersion = 0
    private(set) var spokenChanges: [(version: Int, range: NSRange)] = []
    private var dimColor = PlatformColor.gray

    init() {
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    var containerWidth: CGFloat { container.size.width }
    var isEmpty: Bool { storage.length == 0 }

    /// Direction of the script itself, from its first letter that has one (Arabic, Hebrew, Persian … are right-to-left).
    static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
            default: return false
            }
        }
        return false
    }

    func configure(text rawText: String, settings: PrompterSettings, layoutWidth: CGFloat) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        font = Self.makeFont(settings)
        let para = NSMutableParagraphStyle()
        // "Left" means the start of the line, so Arabic scripts line up on the right, whatever the app's language.
        para.baseWritingDirection = Self.isRightToLeft(text) ? .rightToLeft : .leftToRight
        para.alignment = settings.alignment == .center ? .center : .natural
        para.lineSpacing = font.pointSize * CGFloat(max(0, settings.lineSpacing - 1))
        para.paragraphSpacing = font.pointSize * 0.55
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: settings.textColor.platformColor,
            .paragraphStyle: para,
        ]
        container.size = CGSize(width: max(120, layoutWidth * CGFloat(1 - 2 * settings.margin)),
                                height: .greatestFiniteMagnitude)
        storage.setAttributedString(NSAttributedString(string: text, attributes: attrs))
        if text != self.text {
            self.text = text
            words = Self.tokenize(text)
            spokenUpTo = min(spokenUpTo, storage.length)
        }
        baseLineHeight = font.lineHeightValue
        lineStep = baseLineHeight + para.lineSpacing
        dimColor = settings.textColor.platformColor.withAlphaComponent(0.4)
        baseColor = settings.textColor.platformColor
        appliedSpoken = 0
        manager.ensureLayout(for: container)
        applySpoken()
        version &+= 1
    }

    // MARK: Spoken-word dimming (voice mode)

    func markSpoken(upTo charIndex: Int) {
        let target = min(max(0, charIndex), storage.length)
        guard target != spokenUpTo else { return }
        let lo = min(target, spokenUpTo), hi = max(target, spokenUpTo)
        spokenUpTo = target
        applySpoken()
        spokenVersion &+= 1
        spokenChanges.append((spokenVersion, NSRange(location: lo, length: hi - lo)))
        if spokenChanges.count > 64 { spokenChanges.removeFirst(spokenChanges.count - 64) }
    }

    var usedHeight: CGFloat { manager.usedRect(for: container).height }

    /// Vertical span (layout points) covered by a character range.
    func ySpan(of range: NSRange) -> ClosedRange<CGFloat>? {
        guard storage.length > 0, range.length > 0 else { return nil }
        let a = min(range.location, storage.length - 1)
        let b = min(NSMaxRange(range) - 1, storage.length - 1)
        let ga = manager.glyphIndexForCharacter(at: a), gb = manager.glyphIndexForCharacter(at: b)
        let ra = manager.lineFragmentRect(forGlyphAt: ga, effectiveRange: nil)
        let rb = manager.lineFragmentRect(forGlyphAt: gb, effectiveRange: nil)
        return min(ra.minY, rb.minY)...max(ra.maxY, rb.maxY)
    }

    func clearSpoken() { markSpoken(upTo: 0) }

    private var baseColor = PlatformColor.white
    private var appliedSpoken = 0

    private func applySpoken() {
        #if os(macOS)
        let full = NSRange(location: 0, length: storage.length)
        manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        if spokenUpTo > 0 {
            manager.addTemporaryAttribute(.foregroundColor, value: dimColor,
                                          forCharacterRange: NSRange(location: 0, length: spokenUpTo))
        }
        #else
        // UIKit has no temporary attributes: recolour the changed span in the text itself.
        // Colour-only edits don't change layout.
        let target = min(spokenUpTo, storage.length)
        let lo = min(appliedSpoken, target), hi = max(appliedSpoken, target)
        if hi > lo {
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: target > appliedSpoken ? dimColor : baseColor,
                                 range: NSRange(location: lo, length: hi - lo))
            storage.endEditing()
        }
        appliedSpoken = target
        #endif
    }

    // MARK: Geometry

    /// Vertical centre of the glyphs on the line containing `charIndex`.
    func lineMid(forChar charIndex: Int) -> CGFloat {
        guard manager.numberOfGlyphs > 0, storage.length > 0 else { return baseLineHeight / 2 }
        let c = min(max(0, charIndex), storage.length - 1)
        let g = manager.glyphIndexForCharacter(at: c)
        let r = manager.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
        return r.minY + baseLineHeight / 2
    }

    func charIndex(atY y: CGFloat) -> Int {
        guard manager.numberOfGlyphs > 0 else { return 0 }
        var fraction: CGFloat = 0
        let g = manager.glyphIndex(for: CGPoint(x: 1, y: y), in: container,
                                   fractionOfDistanceThroughGlyph: &fraction)
        return manager.characterIndexForGlyph(at: g)
    }

    var firstLineMid: CGFloat { lineMid(forChar: 0) }
    var lastLineMid: CGFloat { lineMid(forChar: storage.length - 1) }

    /// Index of the first word at or after `charIndex`.
    func wordIndex(atChar charIndex: Int) -> Int {
        var lo = 0, hi = words.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if NSMaxRange(words[mid].range) <= charIndex { lo = mid + 1 } else { hi = mid }
        }
        return min(lo, max(0, words.count - 1))
    }

    // MARK: Helpers

    static func makeFont(_ s: PrompterSettings) -> PlatformFont {
        let size = CGFloat(s.fontSize)
        let base = PlatformFont.systemFont(ofSize: size, weight: s.bold ? .bold : .regular)
        let design: PlatformFontDesign? = switch s.typeface {
        case .system: nil
        case .rounded: .rounded
        case .serif: .serif
        case .mono: .monospaced
        }
        if let design, let desc = base.fontDescriptor.withDesign(design),
           let f = Self.font(desc, size) {
            return f
        }
        return base
    }

    private static func font(_ d: PlatformFontDescriptor, _ size: CGFloat) -> PlatformFont? {
        #if os(macOS)
        NSFont(descriptor: d, size: size)
        #else
        UIFont(descriptor: d, size: size)
        #endif
    }

    static func tokenize(_ text: String) -> [Word] {
        var out: [Word] = []
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byWords) { sub, range, _, _ in
            guard let sub else { return }
            let key = TextKey.normalize(sub)
            if !key.isEmpty { out.append(Word(range: range, key: key)) }
        }
        return out
    }
}
