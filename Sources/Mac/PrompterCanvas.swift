import AppKit
import SwiftUI

/// Hosts the GPU prompter stage. The primary canvas also defines the layout width; the external
/// one scales the same layout to fill its screen.
final class PrompterCanvas: NSView {
    var engine: PrompterEngine?
    var role: CanvasRole = .primary
    var transparentBackground = false { didSet { if oldValue != transparentBackground { refresh() } } }

    private let stage = PrompterStage()
    private var link: CADisplayLink?
    private var shownOffset: CGFloat = .nan
    private var shownVersion = -1

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(stage.root)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let l = displayLink(target: self, selector: #selector(step(_:)))
        // 60 fps is perfectly smooth for reading.
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        layoutWidthChanged()
        refresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refresh()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutWidthChanged()
        refresh()
    }

    private func layoutWidthChanged() {
        guard role == .primary, bounds.width > 50 else { return }
        MainActor.assumeIsolated { engine?.setLayoutWidth(bounds.width) }
    }

    /// Re-applies everything to the stage (after size, scale or setting changes).
    func refresh() {
        shownVersion = -1
        MainActor.assumeIsolated { apply() }
    }

    @objc private func step(_ l: CADisplayLink) {
        MainActor.assumeIsolated {
            guard let e = engine else { return }
            e.tick(now: CACurrentMediaTime())
            if e.offset != shownOffset || e.renderVersion != shownVersion { apply() }
        }
    }

    @MainActor private func apply() {
        guard let e = engine, bounds.width > 0 else { return }
        shownOffset = e.offset
        shownVersion = e.renderVersion
        stage.update(bounds: bounds, screenScale: window?.backingScaleFactor ?? 2, engine: e,
                     role: role, transparentBackground: transparentBackground)
    }

    override func scrollWheel(with event: NSEvent) {
        MainActor.assumeIsolated {
            guard let e = engine else { return }
            let scale = max(0.1, bounds.width / e.layoutWidth)
            let factor: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 12
            let flipV = role == .primary ? e.settings.mirrorV : e.settings.externalMirrorV
            e.move(by: -event.scrollingDeltaY * factor / scale * (flipV ? -1 : 1))
        }
    }
}

struct PrompterCanvasView: NSViewRepresentable {
    let engine: PrompterEngine
    let role: CanvasRole
    var transparentBackground = false
    /// Changes whenever drawing-relevant settings change, so SwiftUI pokes the view.
    var settingsStamp: PrompterSettings

    func makeNSView(context: Context) -> PrompterCanvas {
        let v = PrompterCanvas()
        v.engine = engine
        v.role = role
        v.transparentBackground = transparentBackground
        return v
    }

    func updateNSView(_ v: PrompterCanvas, context: Context) {
        v.engine = engine
        v.role = role
        v.transparentBackground = transparentBackground
        v.refresh()
    }
}
