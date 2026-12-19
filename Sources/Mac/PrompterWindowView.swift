import AppKit
import SwiftUI

struct PrompterWindowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var showSettings = false
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var keyMonitor: Any?
    @State private var windowRef = WindowRef()

    var body: some View {
        let engine = model.engine
        let settings = model.settings
        let cameraOn = settings.showCamera && model.camera.isOn
        ZStack {
            if cameraOn {
                CameraPreview(session: model.camera.session).ignoresSafeArea()
            }
            PrompterCanvasView(engine: engine, role: .primary, transparentBackground: cameraOn,
                               settingsStamp: settings)
                .ignoresSafeArea()

            if !engine.hasText {
                emptyState
            }

            if let n = engine.countdownValue {
                Text("\(n)")
                    .font(.system(size: 160, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(radius: 12)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: n)
                    .accessibilityLabel("Starting in \(n)")
            }

            if let t = model.toast {
                Text(t)
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) { recordingBadge }
        .overlay(alignment: .bottom) {
            ControlBar(showSettings: $showSettings, onEdit: openEditor)
                .padding(.horizontal, 16).padding(.bottom, 14)
                .opacity(controlsVisible || showSettings ? 1 : 0)
                .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        }
        .overlay(alignment: .trailing) {
            if showSettings {
                SettingsPanel(onClose: { showSettings = false })
                    .frame(width: 320)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showSettings)
        .animation(.easeInOut(duration: 0.2), value: model.toast)
        .frame(minWidth: 520, minHeight: 320)
        .background(Color.clear)
        .background(WindowConfigurator { w in
            windowRef.window = w
            Self.configure(w, settings: settings)
        })
        .onContinuousHover { phase in
            if case .active = phase { pokeControls() }
        }
        .onChange(of: engine.isPlaying) { _, playing in
            playing ? pokeControls() : showControlsNow()
        }
        .onChange(of: settings.showCamera) { _, on in
            on ? model.camera.start() : model.camera.stop()
        }
        .onAppear {
            model.prompterOpen = true
            installKeys()
            if settings.showCamera { model.camera.start() }
        }
        .onDisappear {
            model.prompterOpen = false
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            engine.stop()
            model.camera.stop()
        }
        .navigationTitle(model.prompterScript?.displayTitle ?? String(localized: "Prompter"))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "text.alignleft").font(.system(size: 40))
            Text("No script loaded").font(.title2.weight(.semibold))
            Text("Pick a script in the main window and press Start Prompting.")
                .foregroundStyle(.secondary)
            Button("Open Scripts") { openEditor() }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var recordingBadge: some View {
        if model.camera.isRecording, let started = model.camera.recordingStarted {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let secs = Int(ctx.date.timeIntervalSince(started))
                Label(String(format: "REC %d:%02d", secs / 60, secs % 60), systemImage: "record.circle.fill")
                    .font(.callout.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.red.opacity(0.85), in: Capsule())
            }
            .padding(.top, 10)
            .accessibilityLabel("Recording")
        }
    }

    private func openEditor() {
        if let id = model.prompterScriptID { model.selection = id }
        openWindow(id: "library")
    }

    // MARK: Window

    static func configure(_ w: NSWindow, settings: PrompterSettings) {
        w.isOpaque = false
        w.backgroundColor = .clear
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.hasShadow = settings.backgroundOpacity > 0.9
        let level: NSWindow.Level = settings.alwaysOnTop ? .floating : .normal
        if w.level != level { w.level = level }
        var behavior = w.collectionBehavior
        if settings.alwaysOnTop {
            behavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
        } else {
            behavior.remove([.canJoinAllSpaces, .fullScreenAuxiliary])
        }
        if w.collectionBehavior != behavior { w.collectionBehavior = behavior }
    }

    // MARK: Controls auto-hide

    private func pokeControls() {
        controlsVisible = true
        hideTask?.cancel()
        guard model.engine.isPlaying else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled && model.engine.isPlaying { controlsVisible = false }
        }
    }

    private func showControlsNow() {
        hideTask?.cancel()
        controlsVisible = true
    }

    // MARK: Keyboard

    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            guard let w = event.window,
                  w === windowRef.window || w === model.externalWindow.window else { return event }
            if w.firstResponder is NSText { return event }   // typing in a field
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty == false { return event }
            if event.type == .keyUp {
                // Swallow releases of keys we use, so focused buttons don't also react.
                return [49, 123, 124, 125, 126].contains(event.keyCode) ? nil : event
            }
            return handleKey(event) ? nil : event
        }
    }

    /// Returns true when the key was used.
    private func handleKey(_ event: NSEvent) -> Bool {
        let e = model.engine
        switch event.keyCode {
        case 49: e.toggle(); return true                                       // space
        case 126: changeSpeed(by: 0.5); return true                            // up
        case 125: changeSpeed(by: -0.5); return true                           // down
        case 123: e.jump(lines: -2); return true                               // left
        case 124: e.jump(lines: 2); return true                                // right
        case 53: if e.isBusy { e.stop(); return true }; return false           // escape
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "r": e.restart(); model.flash("Back to the start")
        case "m": model.settings.mirrorH.toggle(); model.flash(model.settings.mirrorH ? "Mirrored" : "Not mirrored")
        case "=", "+": changeFont(by: 4)
        case "-", "_": changeFont(by: -4)
        case "t":
            model.settings.alwaysOnTop.toggle()
            model.flash(model.settings.alwaysOnTop ? "Always on top" : "Normal window")
        case "f": event.window?.toggleFullScreen(nil)
        case "v":
            model.settings.mode = model.settings.mode == .scroll ? .voice : .scroll
            model.flash("\(model.settings.mode.label) mode")
        case "c": model.settings.showCamera.toggle()
        case "l": model.switchVoiceLanguage()
        case "o":
            let steps = [1.0, 0.7, 0.4, 0.1]
            let cur = model.settings.backgroundOpacity
            let next = steps.first { $0 < cur - 0.01 } ?? 1.0
            model.settings.backgroundOpacity = next
            model.flash("Background \(Int(next * 100))%")
        case "s": showSettings.toggle()
        default: return false
        }
        return true
    }

    private func changeSpeed(by d: Double) {
        let r = PrompterSettings.speedRange
        model.settings.speed = min(max(model.settings.speed + d, r.lowerBound), r.upperBound)
        let speed = String(format: "%.1f", model.settings.speed)
        model.flash("Speed \(speed)")
    }

    private func changeFont(by d: Double) {
        let r = PrompterSettings.fontRange
        model.settings.fontSize = min(max(model.settings.fontSize + d, r.lowerBound), r.upperBound)
        model.flash("Text size \(Int(model.settings.fontSize))")
    }
}
