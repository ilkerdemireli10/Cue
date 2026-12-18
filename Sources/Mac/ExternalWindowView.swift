import AppKit
import SwiftUI

/// A second copy of the prompter, meant for an external monitor or a mirror rig.
/// Shares position and playback with the main prompter; flips independently.
struct ExternalWindowView: View {
    @Environment(AppModel.self) private var model
    @State private var placed = WindowRef()
    @State private var showHint = true

    var body: some View {
        let hasExternal = NSScreen.screens.count > 1
        ZStack {
            PrompterCanvasView(engine: model.engine, role: .external, settingsStamp: model.settings)
                .ignoresSafeArea()
            if showHint {
                VStack(spacing: 6) {
                    Text(hasExternal ? "External display" : "No second display found")
                        .font(.headline)
                    Text(hasExternal
                         ? "This window follows the main prompter. Press F to leave full screen."
                         : "Drag this window to the screen you want, then press F (or ⌃⌘F) for full screen.")
                        .font(.callout).multilineTextAlignment(.center)
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .environment(\.colorScheme, .dark)
                .padding(40)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .task {
                    try? await Task.sleep(for: .seconds(5))
                    showHint = false
                }
            }
        }
        .frame(minWidth: 320, minHeight: 200)
        .background(Color.black)
        .background(WindowConfigurator { w in
            guard placed.window !== w else { return }
            placed.window = w
            model.externalWindow.window = w
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            moveToExternalScreen(w)
        })
    }

    private func moveToExternalScreen(_ w: NSWindow) {
        let main = NSApp.windows.first { $0 !== w && $0.isVisible && $0.screen != nil }?.screen ?? NSScreen.main
        guard let target = NSScreen.screens.first(where: { $0 != main }) else { return }
        w.setFrame(target.visibleFrame, display: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if !w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        }
    }
}
