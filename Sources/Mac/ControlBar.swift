import SwiftUI

struct ControlBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(RemoteHost.self) private var remote
    @Binding var showSettings: Bool
    var onEdit: () -> Void
    @State private var showText = false

    var body: some View {
        @Bindable var model = model
        let e = model.engine
        let s = model.settings
        let camera = model.camera

        VStack(spacing: 8) {
            progressBar(e.progress)

            HStack(spacing: 10) {
                Picker("Mode", selection: $model.settings.mode) {
                    ForEach(ScrollMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 130)
                .focusable(false)
                .help("Scroll: moves at a steady speed. Voice: follows you as you read aloud. (V)")

                Spacer(minLength: 4)

                barButton("gobackward", "Back a few lines (←)") { e.jump(lines: -3) }
                Button { e.toggle() } label: {
                    Image(systemName: e.isBusy ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.orange))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .help(e.isBusy ? "Pause (Space)" : "Play (Space)")
                .accessibilityLabel(e.isBusy ? "Pause" : "Play")
                barButton("goforward", "Forward a few lines (→)") { e.jump(lines: 3) }
                barButton("backward.end.fill", "Back to the start (R)") { e.restart() }

                Spacer(minLength: 4)

                if s.mode == .scroll {
                    HStack(spacing: 4) {
                        barButton("minus", "Slower (↓)") { model.settings.speed = max(0.5, s.speed - 0.5) }
                        VStack(spacing: 0) {
                            Text(String(format: "%.1f", s.speed)).font(.callout.monospacedDigit().weight(.semibold))
                            Text("SPEED").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        }
                        .frame(width: 38)
                        barButton("plus", "Faster (↑)") { model.settings.speed = min(20, s.speed + 0.5) }
                    }
                    Text(timeLeft(e.remainingSeconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .leading)
                        .help("Time left at this speed")
                } else {
                    voiceStatus(e.voiceStatus)
                }

                if let name = remote.controllerName {
                    Image(systemName: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 15, weight: .semibold))
                        .help("Remote connected: \(name)")
                        .accessibilityLabel("Remote connected: \(name)")
                }

                Divider().frame(height: 26)

                barButton("textformat.size", "Text size and font") { showText.toggle() }
                    .popover(isPresented: $showText) { TextQuickSettings().padding().frame(width: 260) }
                toggleButton(on: s.mirrorH, "arrow.left.and.right.righttriangle.left.righttriangle.right",
                             s.mirrorH ? "Mirrored – click to unmirror (M)" : "Mirror the text (M)") {
                    model.settings.mirrorH.toggle()
                }
                toggleButton(on: s.alwaysOnTop, s.alwaysOnTop ? "pin.fill" : "pin",
                             s.alwaysOnTop ? "Always on top – click to turn off (T)" : "Keep above all windows (T)") {
                    model.settings.alwaysOnTop.toggle()
                }
                toggleButton(on: s.showCamera, s.showCamera ? "video.fill" : "video",
                             s.showCamera ? "Hide camera (C)" : "Show camera behind the text (C)") {
                    model.settings.showCamera.toggle()
                }
                if s.showCamera {
                    Button { camera.toggleRecording() } label: {
                        Image(systemName: camera.isRecording ? "stop.circle.fill" : "record.circle")
                            .font(.system(size: 22))
                            .foregroundStyle(camera.isRecording ? Color.white : Color.red)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(camera.isRecording ? Color.red : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .disabled(!(camera.state == .ready || camera.isRecording))
                    .help(camera.isRecording ? "Stop recording" : "Start recording (saved to Movies › Cue)")
                    .accessibilityLabel(camera.isRecording ? "Stop recording" : "Start recording")
                }
                barButton("rectangle.on.rectangle", "Open on an external display") { openWindow(id: "external") }
                toggleButton(on: showSettings, "slider.horizontal.3", "Settings (S)") { showSettings.toggle() }
                barButton("square.and.pencil", "Edit scripts") { onEdit() }
            }
            if let msg = cameraMessage(camera.state) {
                Text(msg).font(.caption).foregroundStyle(.yellow)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: 980)
    }

    private func progressBar(_ p: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(.white.opacity(0.85)).frame(width: max(0, g.size.width * min(1, max(0, p))))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Progress \(Int(p * 100)) percent")
    }

    private func barButton(_ symbol: String, _ help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .help(help)
        .accessibilityLabel(help)
    }

    /// Toggle state shown by a filled symbol and a box outline, never by colour alone.
    private func toggleButton(on: Bool, _ symbol: String, _ help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.white.opacity(0.22) : .clear))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? Color.white.opacity(0.8) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func voiceStatus(_ st: VoiceTracker.Status) -> some View {
        switch st {
        case .listening:
            Label("Listening", systemImage: "waveform").font(.callout.weight(.semibold))
                .symbolEffect(.variableColor.iterative, options: .repeating)
        case .starting:
            Label("Starting…", systemImage: "mic").font(.callout)
        case .downloading:
            Label("Getting voice model…", systemImage: "arrow.down.circle").font(.callout)
        case .denied(let m), .failed(let m):
            Label("Mic problem", systemImage: "mic.slash").font(.callout).foregroundStyle(.yellow)
                .help(m)
        case .idle:
            Label("Press play, then read", systemImage: "mic").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func cameraMessage(_ st: CameraRecorder.State) -> String? {
        if case .failed(let m) = st { return m }
        if case .denied(let m) = model.engine.voiceStatus { return m }
        if case .failed(let m) = model.engine.voiceStatus { return m }
        return nil
    }

    private func timeLeft(_ secs: Double) -> String {
        let s = max(0, Int(secs.rounded()))
        let clock = String(format: "%d:%02d", s / 60, s % 60)
        return String(localized: "\(clock) left")
    }
}

/// Small popover from the "Aa" button.
struct TextQuickSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            LabeledSlider(title: "Text size", value: $model.settings.fontSize, range: PrompterSettings.fontRange,
                          step: 2, format: { "\(Int($0))" })
            Picker("Font", selection: $model.settings.typeface) {
                ForEach(Typeface.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Bold", isOn: $model.settings.bold)
            LabeledSlider(title: "Line spacing", value: $model.settings.lineSpacing, range: 1...2.2,
                          step: 0.05, format: { String(format: "%.2f×", $0) })
        }
    }
}

struct LabeledSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    var format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            if step > 0 {
                Slider(value: $value, in: range, step: step).labelsHidden()
            } else {
                Slider(value: $value, in: range).labelsHidden()
            }
        }
    }
}
