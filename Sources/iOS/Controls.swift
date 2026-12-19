import SwiftUI

/// Floating controls over the text (any iPhone/iPad, Duo flat or closed).
struct CompactControls: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool

    var body: some View {
        @Bindable var model = model
        let e = model.engine
        let s = model.settings
        VStack(spacing: 10) {
            ProgressLine(progress: e.progress)
            HStack(spacing: 6) {
                ModeSwitch(mode: $model.settings.mode)
                    .tourAnchor(.mode)
                Spacer(minLength: 0)
                RoundIcon("gobackward", "Back a few lines") { e.jump(lines: -3) }
                PlayButton(size: 52).tourAnchor(.play)
                RoundIcon("goforward", "Forward a few lines") { e.jump(lines: 3) }
            }
            HStack(spacing: 4) {
                if s.mode == .scroll {
                    SpeedStepper()
                    Text(timeLeft(e.remainingSeconds))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    VoiceStatusLabel(status: e.voiceStatus, compact: model.secondVoiceLanguage != nil)
                    LanguageToggle()
                }
                Spacer(minLength: 0)
                ToggleIcon(on: s.mirrorH, "arrow.left.and.right.righttriangle.left.righttriangle.right",
                           s.mirrorH ? "Mirrored" : "Mirror text") { model.settings.mirrorH.toggle() }
                ToggleIcon(on: s.showCamera, s.showCamera ? "video.fill" : "video",
                           s.showCamera ? "Hide camera" : "Show camera") { model.settings.showCamera.toggle() }
                    .tourAnchor(.camera)
                if s.showCamera {
                    RoundIcon("arrow.triangle.2.circlepath.camera", "Switch camera") { model.camera.flipCamera() }
                        .disabled(model.camera.isRecording)
                    RecordButton()
                }
            }
            if let m = statusMessage { Text(m).font(.caption).foregroundStyle(.yellow).multilineTextAlignment(.center) }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .frame(maxWidth: 620)
    }

    private var statusMessage: String? {
        if case .failed(let m) = model.camera.state { return m }
        if case .denied(let m) = model.engine.voiceStatus { return m }
        if case .failed(let m) = model.engine.voiceStatus { return m }
        return model.camera.lastSaveMessage
    }
}

/// Big controls for the bottom half of a half-folded iPhone Duo: easy to hit while the phone stands.
struct ControlDeck: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool
    var onClose: () -> Void

    var body: some View {
        @Bindable var model = model
        let e = model.engine
        let s = model.settings
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            HStack {
                Button(action: onClose) { Label("Close", systemImage: "xmark") }
                Spacer()
                Text(model.prompterScript?.displayTitle ?? "").font(.headline).lineLimit(1)
                Spacer()
                Button { showSettings = true } label: { Label("Settings", systemImage: "slider.horizontal.3") }
                    .tourAnchor(.settings)
            }
            .labelStyle(.iconOnly)
            .font(.title3)

            ProgressLine(progress: e.progress)
            HStack {
                Text(s.mode == .scroll ? timeLeft(e.remainingSeconds) : String(localized: "Voice mode"))
                Spacer()
                Text("\(Int(e.progress * 100))%")
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)

            HStack(spacing: 28) {
                RoundIcon("gobackward", "Back a few lines", size: 54) { e.jump(lines: -3) }
                PlayButton(size: 84).tourAnchor(.play)
                RoundIcon("goforward", "Forward a few lines", size: 54) { e.jump(lines: 3) }
            }

            Picker("Mode", selection: $model.settings.mode) {
                ForEach(ScrollMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .tourAnchor(.mode)

            if s.mode == .scroll {
                HStack {
                    Image(systemName: "tortoise").accessibilityHidden(true)
                    Slider(value: $model.settings.speed, in: PrompterSettings.speedRange, step: 0.5)
                        .accessibilityLabel("Speed")
                        .accessibilityValue(String(format: "%.1f", s.speed))
                    Image(systemName: "hare").accessibilityHidden(true)
                        .tourAnchor(.faster)
                    Text(String(format: "%.1f", s.speed)).monospacedDigit().frame(width: 40)
                }
            } else {
                HStack {
                    VoiceStatusLabel(status: e.voiceStatus)
                    LanguageToggle(size: 44)
                }
            }

            HStack(spacing: 18) {
                ToggleIcon(on: s.mirrorH, "arrow.left.and.right.righttriangle.left.righttriangle.right",
                           s.mirrorH ? "Mirrored" : "Mirror text", size: 44) { model.settings.mirrorH.toggle() }
                ToggleIcon(on: s.showCamera, s.showCamera ? "video.fill" : "video",
                           s.showCamera ? "Hide camera" : "Show camera", size: 44) { model.settings.showCamera.toggle() }
                    .tourAnchor(.camera)
                if s.showCamera {
                    RoundIcon("arrow.triangle.2.circlepath.camera", "Switch camera", size: 44) { model.camera.flipCamera() }
                    RecordButton(size: 44)
                }
                RoundIcon("backward.end.fill", "Back to the start", size: 44) { e.restart() }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.08))
        .foregroundStyle(.white)
        .tint(.orange)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: Building blocks

struct PlayButton: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 56
    var body: some View {
        let busy = model.engine.isBusy
        Button { model.engine.toggle() } label: {
            Image(systemName: busy ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.4, weight: .bold))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.orange))
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .disabled(!model.engine.hasText)
        .accessibilityLabel(busy ? "Pause" : "Play")
    }
}

struct RoundIcon: View {
    let symbol: String
    let label: LocalizedStringKey
    var size: CGFloat = 40
    let action: () -> Void
    init(_ symbol: String, _ label: LocalizedStringKey, size: CGFloat = 40, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// On/off button: state shown by a filled symbol and an outlined box, never colour alone.
struct ToggleIcon: View {
    let on: Bool
    let symbol: String
    let label: LocalizedStringKey
    var size: CGFloat = 40
    let action: () -> Void
    init(on: Bool, _ symbol: String, _ label: LocalizedStringKey, size: CGFloat = 40, action: @escaping () -> Void) {
        self.on = on; self.symbol = symbol; self.label = label; self.size = size; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.white.opacity(0.22) : .clear))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(on ? Color.white.opacity(0.85) : .clear, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct RecordButton: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 40
    var body: some View {
        let cam = model.camera
        Button { cam.toggleRecording() } label: {
            Image(systemName: cam.isRecording ? "stop.fill" : "circle.fill")
                .font(.system(size: size * (cam.isRecording ? 0.32 : 0.45)))
                .foregroundStyle(cam.isRecording ? Color.white : Color.red)
                .frame(width: size, height: size)
                .background(Circle().fill(cam.isRecording ? Color.red : Color.clear))
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(!(cam.state == .ready || cam.isRecording))
        .accessibilityLabel(cam.isRecording ? "Stop recording" : "Start recording")
    }
}

/// One-tap switch between the two voice languages, e.g. "EN ⇄ TR". Hidden when only one is set.
struct LanguageToggle: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 34
    var body: some View {
        if let other = model.secondVoiceLanguage {
            let now = model.currentVoiceLanguage
            Button { model.switchVoiceLanguage() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe").accessibilityHidden(true)
                    Text(now.short).fontWeight(.bold)
                    Image(systemName: "arrow.left.arrow.right").font(.caption2).accessibilityHidden(true)
                    Text(other.short).foregroundStyle(.secondary)
                }
                .font(.system(size: size * 0.38))
                .padding(.horizontal, 10)
                .frame(height: size)
                .overlay(Capsule().stroke(Color.white.opacity(0.8), lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            .tourAnchor(.language)
            .accessibilityLabel("Listening in \(now.name). Switch to \(other.name)")
        }
    }
}

struct SpeedStepper: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let s = model.settings
        HStack(spacing: 0) {
            RoundIcon("minus", "Slower", size: 34) { model.settings.speed = max(0.5, s.speed - 0.5) }
            VStack(spacing: 0) {
                Text(String(format: "%.1f", s.speed)).font(.callout.monospacedDigit().weight(.semibold))
                Text("SPEED").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            .frame(width: 36)
            .accessibilityElement(children: .combine)
            RoundIcon("plus", "Faster", size: 34) { model.settings.speed = min(20, s.speed + 0.5) }
                .tourAnchor(.faster)
        }
    }
}

struct VoiceStatusLabel: View {
    let status: VoiceTracker.Status
    /// Icon only for the quiet states, to make room for the language button.
    var compact = false
    var body: some View {
        if compact && (status == .idle || status == .starting) {
            Image(systemName: "mic").font(.callout).foregroundStyle(.secondary)
                .accessibilityLabel(status == .idle ? "Voice mode: press play, then read" : "Starting microphone")
        } else {
            full
        }
    }

    @ViewBuilder private var full: some View {
        switch status {
        case .listening:
            Label("Listening", systemImage: "waveform").font(.callout.weight(.semibold))
                .symbolEffect(.variableColor.iterative, options: .repeating)
        case .starting:
            Label("Starting…", systemImage: "mic").font(.callout)
        case .downloading:
            Label("Getting voice model…", systemImage: "arrow.down.circle").font(.callout)
        case .denied, .failed:
            Label("Mic problem", systemImage: "mic.slash").font(.callout).foregroundStyle(.yellow)
        case .idle:
            Label("Press play, then read", systemImage: "mic").font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct ProgressLine: View {
    let progress: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white.opacity(0.9)).frame(width: max(0, g.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Progress \(Int(progress * 100)) percent")
    }
}

func timeLeft(_ secs: Double) -> String {
    let s = max(0, Int(secs.rounded()))
    let clock = String(format: "%d:%02d", s / 60, s % 60)
    return String(localized: "\(clock) left")
}

/// Scroll / Voice switch that sizes each half to its word, so longer translations fit.
/// The chosen mode is bold on a filled capsule — not colour alone.
struct ModeSwitch: View {
    @Binding var mode: ScrollMode
    var body: some View {
        HStack(spacing: 2) {
            ForEach(ScrollMode.allCases) { m in
                let on = m == mode
                Button { mode = m } label: {
                    Text(m.label)
                        .font(.subheadline.weight(on ? .bold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(on ? Color.white.opacity(0.25) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mode")
    }
}
