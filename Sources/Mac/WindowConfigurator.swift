import AppKit
import SwiftUI

/// Hands the hosting NSWindow to `configure` when attached and on every SwiftUI update.
struct WindowConfigurator: NSViewRepresentable {
    var configure: (NSWindow) -> Void

    func makeNSView(context: Context) -> HookView {
        let v = HookView()
        v.onWindow = configure
        return v
    }

    func updateNSView(_ v: HookView, context: Context) {
        v.onWindow = configure
        if let w = v.window { configure(w) }
    }

    final class HookView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let w = window { DispatchQueue.main.async { self.onWindow?(w) } }
        }
    }
}

/// Non-observed weak reference box, safe to fill during view updates.
final class WindowRef {
    weak var window: NSWindow?
}
