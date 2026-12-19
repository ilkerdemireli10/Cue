import MultipeerConnectivity
import SwiftUI

/// Find Cue on a nearby Mac and control its prompter from this iPhone.
struct MacRemoteScreen: View {
    @Environment(PhoneRemoteHub.self) private var hub
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let link = hub.macLink
        NavigationStack {
            Group {
                if link.isConnected {
                    RemoteDeck(state: hub.currentState) { hub.handle($0) }
                } else {
                    List {
                        Section {
                            if link.nearbyHosts.isEmpty {
                                HStack(spacing: 12) {
                                    ProgressView()
                                    Text("Looking for Cue on your Mac…")
                                }
                            }
                            ForEach(link.nearbyHosts, id: \.self) { peer in
                                Button { link.connect(to: peer) } label: {
                                    Label(peer.displayName, systemImage: "laptopcomputer")
                                }
                            }
                        } footer: {
                            Text("On your Mac, open Cue and turn on Settings › Remote control › Allow iPhone & Apple Watch remote. The first time, click Allow on the Mac. Your Apple Watch controls the Mac too while you're connected.")
                        }
                    }
                }
            }
            .navigationTitle(link.isConnected ? (link.connectedName ?? "Mac") : String(localized: "Control a Mac"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if link.isConnected {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Disconnect") { link.disconnect() }
                    }
                }
            }
            .onAppear { link.start() }
        }
    }
}

/// Big remote buttons driven by a RemoteState snapshot (used for controlling a Mac).
struct RemoteDeck: View {
    let state: RemoteState
    let send: (RemoteMessage) -> Void
    @State private var speed: Double = 4
    @State private var editingSpeed = false

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 4) {
                Text(state.title.isEmpty ? String(localized: "No script open") : state.title).font(.title3.bold()).lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(state.voiceMode ? String(localized: "Voice mode") : timeLeft(state.remainingSeconds))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: state.progress).tint(.orange)
                .accessibilityLabel("Progress \(Int(state.progress * 100)) percent")
            if let n = state.countdown {
                Text("Starting in \(n)").font(.headline)
            }
            HStack(spacing: 34) {
                big("gobackward", "Back a few lines", 64) { send(.init(command: .back)) }
                Button { send(.init(command: .toggle)) } label: {
                    Image(systemName: state.isPlaying || state.countdown != nil ? "pause.fill" : "play.fill")
                        .font(.system(size: 40, weight: .bold))
                        .frame(width: 104, height: 104)
                        .background(Circle().fill(Color.orange))
                        .foregroundStyle(.black)
                }
                .accessibilityLabel(state.isPlaying || state.countdown != nil ? "Pause" : "Play")
                big("goforward", "Forward a few lines", 64) { send(.init(command: .forward)) }
            }
            if !state.voiceMode {
                HStack {
                    Image(systemName: "tortoise").accessibilityHidden(true)
                    Slider(value: $speed, in: RemoteState.speedRange, step: 0.5) { editing in
                        editingSpeed = editing
                        if !editing { send(.init(command: .setSpeed, value: speed)) }
                    }
                    .accessibilityLabel("Speed")
                    Image(systemName: "hare").accessibilityHidden(true)
                    Text(String(format: "%.1f", speed)).monospacedDigit().frame(width: 44)
                }
            }
            HStack(spacing: 14) {
                Button { send(.init(command: .restart)) } label: { Label("Start over", systemImage: "backward.end.fill") }
                Button { send(.init(command: .toggleMode)) } label: {
                    Label(state.voiceMode ? "Use scroll" : "Use voice", systemImage: state.voiceMode ? "text.line.first.and.arrowtriangle.forward" : "mic")
                }
                if state.cameraOn {
                    Button { send(.init(command: .toggleRecord)) } label: {
                        Label(state.recording ? "Stop" : "Record", systemImage: state.recording ? "stop.fill" : "record.circle")
                    }
                    .tint(.red)
                }
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .padding(24)
        .tint(.orange)
        .onAppear { speed = state.speed }
        .onChange(of: state.speed) { _, v in if !editingSpeed { speed = v } }
    }

    private func big(_ symbol: String, _ label: LocalizedStringKey, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.45, weight: .semibold)).frame(width: size, height: size)
        }
        .buttonStyle(.bordered)
        .clipShape(Circle())
        .accessibilityLabel(label)
    }
}
