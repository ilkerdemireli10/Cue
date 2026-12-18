import SwiftUI

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
typealias PlatformFontDesign = NSFontDescriptor.SystemDesign
typealias PlatformFontDescriptor = NSFontDescriptor
extension Color {
    init(platform c: PlatformColor) { self.init(nsColor: c) }
}
#else
import UIKit
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
typealias PlatformFontDesign = UIFontDescriptor.SystemDesign
typealias PlatformFontDescriptor = UIFontDescriptor
extension Color {
    init(platform c: PlatformColor) { self.init(uiColor: c) }
}
#endif

extension PlatformColor {
    static func srgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> PlatformColor {
        #if os(macOS)
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        #else
        UIColor(red: r, green: g, blue: b, alpha: a)
        #endif
    }

    /// sRGB components, for saving colours.
    var srgbComponents: (r: Double, g: Double, b: Double, a: Double) {
        #if os(macOS)
        let c = usingColorSpace(.sRGB) ?? .white
        return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
        #else
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #endif
    }
}

extension PlatformFont {
    /// Height of one line of text (no extra spacing).
    var lineHeightValue: CGFloat {
        #if os(macOS)
        ceil(ascender - descender + leading)
        #else
        lineHeight
        #endif
    }
}
