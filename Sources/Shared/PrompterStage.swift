import QuartzCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum CanvasRole { case primary, external }

/// GPU-composited prompter surface, shared by the Mac (NSView) and iPhone/iPad (UIView) canvases.
///
/// The text is rendered once into image tiles; scrolling only moves a layer, so Core Animation
/// composites it on the GPU instead of redrawing every glyph on the CPU each frame. Tiles are
/// re-rendered only when the text's look changes (style, width, voice-mode dimming).
@MainActor
final class PrompterStage {
    let root = CALayer()
    private let mirror = CALayer()        // flips for mirror rigs
    private let textHolder = CALayer()    // clipped + faded
    private let scroller = CALayer()      // moves with the scroll offset
    private let fade = CAGradientLayer()
    private let band = CALayer()
    private let guide = CAShapeLayer()

    private var tiles: [Int: CALayer] = [:]
    private var tileVersion = -1
    private var tileSpokenVersion = 0
    private var tilePixelScale: CGFloat = 0
    private var tileWidth: CGFloat = 0
    /// Tile height in layout points.
    private let tileHeight: CGFloat = 512

    private static let noAnimations: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "contents": NSNull(),
        "transform": NSNull(), "backgroundColor": NSNull(), "hidden": NSNull(), "path": NSNull(),
        "colors": NSNull(), "locations": NSNull(), "sublayers": NSNull(), "mask": NSNull(),
    ]

    init() {
        for l in [root, mirror, textHolder, scroller, fade, band, guide] as [CALayer] {
            l.actions = Self.noAnimations
        }
        root.masksToBounds = true
        root.addSublayer(mirror)
        mirror.addSublayer(textHolder)
        mirror.addSublayer(band)
        mirror.addSublayer(guide)
        textHolder.addSublayer(scroller)
        textHolder.masksToBounds = true
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        guide.fillColor = PlatformColor.srgb(1, 0.58, 0.16, 0.95).cgColor
        band.backgroundColor = PlatformColor.white.withAlphaComponent(0.07).cgColor
    }

    func update(bounds: CGRect, screenScale: CGFloat, engine e: PrompterEngine,
                role: CanvasRole, transparentBackground: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let s = e.settings
        let layout = e.layout
        root.frame = CGRect(origin: .zero, size: bounds.size)
        #if os(macOS)
        // Match UIKit inside the stage: origin top-left, y downwards — whatever the host layer does.
        root.isGeometryFlipped = !(root.superlayer?.contentsAreFlipped() ?? false)
        #endif
        let bgAlpha = transparentBackground ? min(s.backgroundOpacity, 0.35) : s.backgroundOpacity
        root.backgroundColor = s.backgroundColor.platformColor.withAlphaComponent(CGFloat(bgAlpha)).cgColor

        let flipH = role == .primary ? s.mirrorH : s.externalMirrorH
        let flipV = role == .primary ? s.mirrorV : s.externalMirrorV
        mirror.frame = CGRect(origin: .zero, size: bounds.size)
        mirror.transform = CATransform3DMakeScale(flipH ? -1 : 1, flipV ? -1 : 1, 1)
        textHolder.frame = mirror.bounds

        let scale = bounds.width / max(1, e.layoutWidth)          // view points per layout point
        let viewH = bounds.height / max(scale, 0.001)
        let guideY = viewH * CGFloat(s.guidePosition)
        let marginX = (e.layoutWidth - layout.containerWidth) / 2
        let cw = layout.containerWidth

        // Tiles: rebuild when the text's look or the pixel density changes.
        let px = scale * screenScale
        if layout.version != tileVersion || abs(px - tilePixelScale) > 0.001 || abs(cw - tileWidth) > 0.5 {
            tiles.values.forEach { $0.removeFromSuperlayer() }
            tiles.removeAll()
            tileVersion = layout.version
            tileSpokenVersion = layout.spokenVersion
            tilePixelScale = px
            tileWidth = cw
        } else if layout.spokenVersion != tileSpokenVersion {
            // Voice mode dimmed a few words: redraw just the tiles that contain them.
            let changes = layout.spokenChanges.filter { $0.version > tileSpokenVersion }
            if changes.count < layout.spokenVersion - tileSpokenVersion {
                tiles.values.forEach { $0.removeFromSuperlayer() }   // missed some: redraw all
                tiles.removeAll()
            } else {
                for change in changes {
                    guard let span = layout.ySpan(of: change.range) else { continue }
                    let a = Int(floor(span.lowerBound / tileHeight)), b = Int(floor(span.upperBound / tileHeight))
                    for i in a...max(a, b) {
                        tiles[i]?.removeFromSuperlayer()
                        tiles[i] = nil
                    }
                }
            }
            tileSpokenVersion = layout.spokenVersion
        }
        scroller.frame = CGRect(x: marginX * scale, y: (guideY - e.offset) * scale,
                                width: cw * scale, height: max(layout.usedHeight, 1) * scale)
        if !layout.isEmpty && px > 0 {
            let top = e.offset - guideY
            let first = max(0, Int(floor(top / tileHeight)))
            let last = max(first, Int(floor((top + viewH) / tileHeight)))
            let maxTile = Int(floor(max(0, layout.usedHeight - 1) / tileHeight))
            if first <= min(last, maxTile) {
                for i in first...min(last, maxTile) where tiles[i] == nil {
                    let l = CALayer()
                    l.actions = Self.noAnimations
                    l.frame = CGRect(x: 0, y: CGFloat(i) * tileHeight * scale, width: cw * scale, height: tileHeight * scale)
                    l.contents = renderTile(i, layout: layout, pixelScale: px)
                    l.contentsGravity = .resize
                    scroller.addSublayer(l)
                    tiles[i] = l
                }
            }
            // Keep one tile of slack either side; drop the rest.
            for (i, l) in tiles where i < first - 1 || i > last + 1 {
                l.removeFromSuperlayer()
                tiles[i] = nil
            }
        }

        // Fade text away from the reading guide.
        if s.fadeEdges && s.showGuide && bounds.height > 0 {
            fade.frame = textHolder.bounds
            let lineH = layout.lineStep
            let a = max(0, guideY - lineH * 1.2) / viewH
            let b = min(viewH, guideY + lineH * 2.2) / viewH
            fade.colors = [0.22, 1, 1, 0.45].map { PlatformColor.black.withAlphaComponent($0).cgColor }
            fade.locations = [0, NSNumber(value: Double(max(0.001, a))),
                              NSNumber(value: Double(min(0.999, max(a + 0.001, b)))), 1]
            if textHolder.mask !== fade { textHolder.mask = fade }
        } else if textHolder.mask != nil {
            textHolder.mask = nil
        }

        // Reading guide: triangle in the left margin plus a faint band.
        let showGuide = s.showGuide && !layout.isEmpty
        guide.isHidden = !showGuide
        band.isHidden = !showGuide
        if showGuide {
            let fs = CGFloat(s.fontSize)
            let size = max(10, min(fs * 0.38, marginX * 0.6))
            let x = max(3, marginX / 2 - size / 2)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x * scale, y: (guideY - size * 0.6) * scale))
            path.addLine(to: CGPoint(x: (x + size) * scale, y: guideY * scale))
            path.addLine(to: CGPoint(x: x * scale, y: (guideY + size * 0.6) * scale))
            path.closeSubpath()
            guide.frame = mirror.bounds
            guide.path = path
            band.frame = CGRect(x: 0, y: (guideY - fs * 0.62) * scale, width: bounds.width, height: fs * 1.24 * scale)
        }
    }

    /// Renders one horizontal slice of the laid-out text into a bitmap (top row = top of the slice).
    private func renderTile(_ index: Int, layout: PrompterLayout, pixelScale px: CGFloat) -> CGImage? {
        let cw = layout.containerWidth
        let w = max(1, Int(ceil(cw * px)))
        let h = max(1, Int(ceil(tileHeight * px)))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        // Top-left origin in layout points, positioned at this tile.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: px, y: -px)
        let y0 = CGFloat(index) * tileHeight
        ctx.translateBy(x: 0, y: -y0)
        let rect = CGRect(x: 0, y: y0, width: cw, height: tileHeight)
        let glyphs = layout.manager.glyphRange(forBoundingRect: rect, in: layout.container)
        guard glyphs.length > 0 else { return ctx.makeImage() }
        #if os(macOS)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        layout.manager.drawBackground(forGlyphRange: glyphs, at: .zero)
        layout.manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        #else
        UIGraphicsPushContext(ctx)
        layout.manager.drawBackground(forGlyphRange: glyphs, at: .zero)
        layout.manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        UIGraphicsPopContext()
        #endif
        return ctx.makeImage()
    }
}
