import SwiftUI
import WatchKit

/// Wrist remote: play/pause, jump, and the Digital Crown sets the speed.
struct WatchRemoteView: View {
    @Environment(WatchLink.self) private var link
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView {
            mainPage
            morePage
        }
        .tabViewStyle(.verticalPage)
        .onChange(of: phase) { _, p in if p == .active { link.refresh() } }
        #if DEBUG
        .task {
            // Simulator test hook: -cueSendToggle presses play/pause once the phone is reachable.
            guard ProcessInfo.processInfo.arguments.contains("-cueSendToggle") else { return }
            for _ in 0..<20 where !link.reachable { try? await Task.sleep(for: .milliseconds(500)) }
            try? await Task.sleep(for: .seconds(1))
            link.send(.toggle)
        }
        #endif
    }

    // MARK: Page 1 — transport

    private var mainPage: some View {
        let st = link.state ?? RemoteState()
        return VStack(spacing: 6) {
            header(st)
            if st.prompterOpen {
                HStack(spacing: 8) {
                    smallButton("gobackward", "Back a few lines") { link.send(.back) }
                    Button { tap(); link.send(.toggle) } label: {
                        Image(systemName: st.isPlaying || st.countdown != nil ? "pause.fill" : "play.fill")
                            .font(.system(size: 26, weight: .bold))
                            .frame(width: 62, height: 62)
                            .background(Circle().fill(Color.orange))
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(st.isPlaying || st.countdown != nil ? "Pause" : "Play")
                    smallButton("goforward", "Forward a few lines") { link.send(.forward) }
                }
                if st.voiceMode {
                    Label("Voice mode", systemImage: "waveform").font(.footnote)
                } else {
                    SpeedCrown(speed: st.speed) { link.send(.setSpeed, value: $0) }
                }
            } else {
                Button { tap(); link.send(.start) } label: {
                    Label("Start prompting", systemImage: "play.fill")
                }
                .tint(.orange)
                .disabled(!link.reachable)
            }
            if let err = link.lastError ?? (link.reachable ? nil : String(localized: "Open Cue on your iPhone")) {
                Text(err).font(.footnote).foregroundStyle(.yellow).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 4)
    }

    private func header(_ st: RemoteState) -> some View {
        VStack(spacing: 2) {
            if let n = st.countdown {
                Text("Starting in \(n)").font(.headline)
            } else {
                Text(st.title.isEmpty ? "Cue" : st.title).font(.headline).lineLimit(1)
            }
            HStack(spacing: 4) {
                Image(systemName: st.deviceName.lowercased().contains("iphone") || st.deviceName.lowercased().contains("ipad") ? "iphone" : "laptopcomputer")
                    .accessibilityHidden(true)
                Text(st.prompterOpen ? (st.voiceMode ? "\(Int(st.progress * 100))%" : timeLeftShort(st.remainingSeconds)) : st.deviceName)
                    .monospacedDigit()
            }
            .font(.caption2).foregroundStyle(.secondary)
            if st.prompterOpen {
                ProgressView(value: st.progress).tint(.orange)
                    .accessibilityLabel("Progress \(Int(st.progress * 100)) percent")
            }
        }
    }

    // MARK: Page 2 — extras

    private var morePage: some View {
        let st = link.state ?? RemoteState()
        return ScrollView {
            VStack(spacing: 8) {
                if st.cameraOn {
                    Button { tap(); link.send(.toggleRecord) } label: {
                        Label(st.recording ? "Stop recording" : "Record", systemImage: st.recording ? "stop.fill" : "record.circle")
                    }
                    .tint(.red)
                }
                if !st.otherLanguage.isEmpty {
                    Button { tap(); link.send(.switchLanguage) } label: {
                        Label("Switch to \(st.otherLanguage)", systemImage: "globe")
                    }
                }
                Button { tap(); link.send(.restart) } label: { Label("Start over", systemImage: "backward.end.fill") }
                Button { tap(); link.send(.toggleMode) } label: {
                    Label(st.voiceMode ? "Switch to scroll" : "Switch to voice", systemImage: st.voiceMode ? "arrow.down.to.line" : "mic")
                }
                Text(st.deviceName.isEmpty ? "" : String(localized: "Controlling \(st.deviceName)")).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .disabled(!st.prompterOpen)
    }

    private func smallButton(_ symbol: String, _ label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button { tap(); action() } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .background(Circle().fill(Color.white.opacity(0.15)))
        .accessibilityLabel(label)
    }

    private func tap() { WKInterfaceDevice.current().play(.click) }

    private func timeLeftShort(_ secs: Double) -> String {
        let s = max(0, Int(secs.rounded()))
        let clock = String(format: "%d:%02d", s / 60, s % 60)
        return String(localized: "\(clock) left")
    }
}

/// Speed readout you change by turning the Digital Crown; sends after the crown settles.
struct SpeedCrown: View {
    let speed: Double
    let onChange: (Double) -> Void
    @State private var value: Double = 4
    @State private var sendTask: Task<Void, Never>?
    @State private var turning = false
    /// Last speed the phone reported; values equal to it came from the phone, not the crown.
    @State private var lastRemote: Double = -1

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "tortoise").font(.caption2).accessibilityHidden(true)
            Text(String(format: "Speed %.1f", value)).font(.footnote.monospacedDigit().weight(.semibold))
            Image(systemName: "hare").font(.caption2).accessibilityHidden(true)
        }
        .focusable()
        .digitalCrownRotation($value, from: RemoteState.speedRange.lowerBound, through: RemoteState.speedRange.upperBound,
                              by: 0.5, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: value) { _, v in
            guard v != lastRemote else { return }   // not a crown turn: don't echo it back
            turning = true
            sendTask?.cancel()
            sendTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                onChange(v)
                try? await Task.sleep(for: .milliseconds(800))
                turning = false
            }
        }
        .onAppear { lastRemote = speed; value = speed }
        .onChange(of: speed) { _, v in
            lastRemote = v
            if !turning { value = v }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed")
        .accessibilityValue(String(format: "%.1f", value))
        .accessibilityAdjustableAction { dir in
            value = min(max(value + (dir == .increment ? 0.5 : -0.5), RemoteState.speedRange.lowerBound), RemoteState.speedRange.upperBound)
        }
    }
}
