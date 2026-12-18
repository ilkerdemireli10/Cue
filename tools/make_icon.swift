// Draws the Cue app icon and writes all macOS AppIcon sizes.
// Usage: swift tools/make_icon.swift Resources/Assets.xcassets/AppIcon.appiconset [WatchResources/Assets.xcassets/AppIcon.appiconset]
// macOS sizes get the squircle + shadow; iOS/watchOS get a full-bleed square (the system masks it).
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let S: CGFloat = 1024

func render(_ px: Int, fullBleed: Bool = false) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(px) / S, y: CGFloat(px) / S)

    // macOS icon grid: 824pt squircle centred in 1024 with a soft shadow.
    if fullBleed {
        // Scale the 824pt design up to fill the whole canvas.
        ctx.translateBy(x: S / 2, y: S / 2); ctx.scaleBy(x: S / 824, y: S / 824); ctx.translateBy(x: -S / 2, y: -S / 2)
    }
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = fullBleed ? CGPath(rect: body, transform: nil)
                         : CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    if !fullBleed {
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let grad = CGGradient(colorsSpace: space, colors: [
        NSColor(srgbRed: 1.0, green: 0.62, blue: 0.22, alpha: 1).cgColor,
        NSColor(srgbRed: 0.93, green: 0.30, blue: 0.24, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])

    // Dark reading band across the middle.
    ctx.setFillColor(NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.fill(CGRect(x: 100, y: 452, width: 824, height: 120))

    // Lines of "text": faint above and below, bold in the band.
    let rows: [(y: CGFloat, w: CGFloat, a: CGFloat, h: CGFloat)] = [
        (760, 520, 0.45, 44), (672, 600, 0.6, 44), (490, 560, 1.0, 54),
        (352, 610, 0.6, 44), (264, 430, 0.45, 44),
    ]
    for r in rows {
        let rect = CGRect(x: 250, y: r.y + (r.h == 54 ? 0 : 0), width: r.w, height: r.h)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r.h / 2, cornerHeight: r.h / 2, transform: nil))
        ctx.setFillColor(NSColor.white.withAlphaComponent(r.a).cgColor)
        ctx.fillPath()
    }
    // Pointer triangle at the reading line.
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.move(to: CGPoint(x: 160, y: 470)); ctx.addLine(to: CGPoint(x: 222, y: 517)); ctx.addLine(to: CGPoint(x: 160, y: 564))
    ctx.closePath(); ctx.fillPath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try! render(px).write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(base)x\(base)", "scale": "\(scale)x", "filename": name])
    }
}
try! render(1024, fullBleed: true).write(to: URL(fileURLWithPath: outDir).appendingPathComponent("icon_ios_1024.png"))
images.append(["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "icon_ios_1024.png"])
if CommandLine.arguments.count > 2 {
    let watchDir = CommandLine.arguments[2]
    try! render(1024, fullBleed: true).write(to: URL(fileURLWithPath: watchDir).appendingPathComponent("icon_watch_1024.png"))
    let wj = try! JSONSerialization.data(withJSONObject: ["images": [["idiom": "universal", "platform": "watchos", "size": "1024x1024", "filename": "icon_watch_1024.png"]],
                                                          "info": ["author": "xcode", "version": 1]], options: [.prettyPrinted, .sortedKeys])
    try! wj.write(to: URL(fileURLWithPath: watchDir).appendingPathComponent("Contents.json"))
}
let json = try! JSONSerialization.data(withJSONObject: ["images": images, "info": ["author": "xcode", "version": 1]],
                                       options: [.prettyPrinted, .sortedKeys])
try! json.write(to: URL(fileURLWithPath: outDir).appendingPathComponent("Contents.json"))
print("wrote \(images.count) icons to \(outDir)")
