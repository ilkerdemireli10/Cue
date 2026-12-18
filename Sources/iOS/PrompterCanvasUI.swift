import SwiftUI
import UIKit

/// iPhone/iPad prompter surface: hosts the GPU prompter stage and moves it every display frame.
final class PrompterUICanvas: UIView {
    var engine: PrompterEngine?
    var transparentBackground = false { didSet { if oldValue != transparentBackground { refresh() } } }

    private let stage = PrompterStage()
    private var link: CADisplayLink?
    private var shownOffset: CGFloat = .nan
    private var shownVersion = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false   // gestures live in SwiftUI
        layer.addSublayer(stage.root)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        // 60 fps is perfectly smooth for reading and saves battery on ProMotion screens.
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        refresh()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 50 { engine?.setLayoutWidth(bounds.width) }
        refresh()
    }

    func refresh() {
        shownVersion = -1
        apply()
    }

    @objc private func step(_ l: CADisplayLink) {
        guard let e = engine else { return }
        e.tick(now: CACurrentMediaTime())
        if e.offset != shownOffset || e.renderVersion != shownVersion { apply() }
    }

    private func apply() {
        guard let e = engine, bounds.width > 0 else { return }
        shownOffset = e.offset
        shownVersion = e.renderVersion
        stage.update(bounds: bounds, screenScale: traitCollection.displayScale, engine: e,
                     role: .primary, transparentBackground: transparentBackground)
    }
}

struct PrompterCanvasRepresentable: UIViewRepresentable {
    let engine: PrompterEngine
    var transparentBackground = false
    var settingsStamp: PrompterSettings

    func makeUIView(context: Context) -> PrompterUICanvas {
        let v = PrompterUICanvas()
        v.engine = engine
        v.transparentBackground = transparentBackground
        return v
    }

    func updateUIView(_ v: PrompterUICanvas, context: Context) {
        v.engine = engine
        v.transparentBackground = transparentBackground
        v.refresh()
    }

    static func dismantleUIView(_ v: PrompterUICanvas, coordinator: ()) {
        v.engine = nil
    }
}
