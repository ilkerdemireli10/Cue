import SwiftUI

struct SettingsPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(RemoteHost.self) private var remote
    var onClose: () -> Void

    private static let voiceLanguages: [(id: String, name: String)] = [
        ("en-US", "English (US)"), ("en-GB", "English (UK)"), ("tr-TR", "Turkish"),
        ("es-ES", "Spanish"), ("fr-FR", "French"), ("de-DE", "German"),
        ("ar-SA", "Arabic"), ("it-IT", "Italian"), ("pt-BR", "Portuguese (Brazil)"),
    ]

    var body: some View {
        @Bindable var model = model
        let camera = model.camera
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.headline)
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            Form {
                Section("Text") {
                    LabeledSlider(title: "Text size", value: $model.settings.fontSize,
                                  range: PrompterSettings.fontRange, step: 2, format: { "\(Int($0))" })
                    Picker("Font", selection: $model.settings.typeface) {
                        ForEach(Typeface.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Bold", isOn: $model.settings.bold)
                    LabeledSlider(title: "Line spacing", value: $model.settings.lineSpacing, range: 1...2.2,
                                  step: 0.05, format: { String(format: "%.2f×", $0) })
                    LabeledSlider(title: "Side margins", value: $model.settings.margin, range: 0...0.3,
                                  step: 0.01, format: { "\(Int($0 * 100))%" })
                    Picker("Alignment", selection: $model.settings.alignment) {
                        ForEach(TextAlign.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Colours") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(ColorPreset.all) { p in
                            let selected = model.settings.textColor == p.text && model.settings.backgroundColor == p.background
                            Button {
                                model.settings.textColor = p.text
                                model.settings.backgroundColor = p.background
                            } label: {
                                HStack(spacing: 8) {
                                    Text("Aa").font(.callout.weight(.bold))
                                        .foregroundStyle(p.text.color)
                                        .frame(width: 34, height: 22)
                                        .background(p.background.color, in: RoundedRectangle(cornerRadius: 5))
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.5)))
                                    Text(p.name)
                                    Spacer()
                                    if selected { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ColorPicker("Text colour", selection: colorBinding(\.textColor), supportsOpacity: false)
                    ColorPicker("Background colour", selection: colorBinding(\.backgroundColor), supportsOpacity: false)
                }

                Section {
                    LabeledSlider(title: "Background opacity", value: $model.settings.backgroundOpacity,
                                  range: 0...1, step: 0.05, format: { "\(Int($0 * 100))%" })
                    Toggle("Keep above all windows", isOn: $model.settings.alwaysOnTop)
                } header: {
                    Text("Window")
                } footer: {
                    Text("Lower the opacity to see through the prompter, e.g. over a video call.")
                }

                Section("Scrolling") {
                    LabeledSlider(title: "Speed", value: $model.settings.speed,
                                  range: PrompterSettings.speedRange, step: 0.5, format: { String(format: "%.1f", $0) })
                    Picker("Countdown", selection: $model.settings.countdown) {
                        Text("Off").tag(0)
                        Text("3 seconds").tag(3)
                        Text("5 seconds").tag(5)
                        Text("10 seconds").tag(10)
                    }
                    Toggle("Reading guide (arrow)", isOn: $model.settings.showGuide)
                    if model.settings.showGuide {
                        LabeledSlider(title: "Guide position", value: $model.settings.guidePosition,
                                      range: 0.1...0.7, step: 0.01, format: { "\(Int($0 * 100))% down" })
                        Toggle("Fade text away from the guide", isOn: $model.settings.fadeEdges)
                    }
                }

                Section {
                    Picker("Language", selection: $model.settings.voiceLocale) {
                        ForEach(VoiceLanguage.all) { Text($0.label).tag($0.id) }
                    }
                    Picker("Second language", selection: $model.settings.secondaryVoiceLocale) {
                        Text("None").tag("")
                        ForEach(VoiceLanguage.all.filter { $0.id != model.settings.voiceLocale }) { Text($0.label).tag($0.id) }
                    }
                } header: {
                    Text("Voice scroll")
                } footer: {
                    Text("Speech is recognised on this Mac when the language supports it.")
                }

                Section("Mirroring") {
                    Toggle("Flip this window left–right", isOn: $model.settings.mirrorH)
                    Toggle("Flip this window upside down", isOn: $model.settings.mirrorV)
                    Toggle("Flip external display left–right", isOn: $model.settings.externalMirrorH)
                    Toggle("Flip external display upside down", isOn: $model.settings.externalMirrorV)
                }

                Section {
                    Toggle("Show camera behind the text", isOn: $model.settings.showCamera)
                    if camera.cameras.count > 1 {
                        Picker("Camera", selection: Binding(
                            get: { camera.selectedCameraID ?? "" },
                            set: { camera.switchCamera(to: $0) })) {
                            ForEach(camera.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                        }
                    }
                    Button("Show recordings in Finder") { camera.revealLastRecording() }
                } header: {
                    Text("Camera & recording")
                } footer: {
                    Text("Videos are saved to Movies › Cue with no watermark.")
                }

                Section {
                    Toggle("Allow iPhone & Apple Watch remote", isOn: Binding(get: { remote.enabled },
                                                                          set: { remote.enabled = $0 }))
                    if let name = remote.controllerName {
                        Label("Connected: \(name)", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    Button("Forget allowed iPhones") { remote.forgetApprovedDevices() }
                } header: {
                    Text("Remote control")
                } footer: {
                    Text("When on, Cue on your iPhone can find this Mac on the local network. Each new iPhone must be allowed here first.")
                }

                Section("Keyboard") {
                    shortcut("Space", "Play / pause")
                    shortcut("↑ ↓", "Speed up / slow down")
                    shortcut("← →", "Jump back / forward")
                    shortcut("+ −", "Bigger / smaller text")
                    shortcut("R", "Back to the start")
                    shortcut("M", "Mirror")
                    shortcut("V", "Scroll / voice mode")
                    shortcut("L", "Switch voice language")
                    shortcut("T", "Always on top")
                    shortcut("O", "See-through background")
                    shortcut("C", "Camera")
                    shortcut("F", "Full screen")
                    shortcut("S", "Settings")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .background(.regularMaterial)
        .environment(\.colorScheme, .dark)
        .onAppear { camera.refreshCameras() }
    }

    private func colorBinding(_ kp: WritableKeyPath<PrompterSettings, RGBA>) -> Binding<Color> {
        Binding(get: { model.settings[keyPath: kp].color },
                set: { model.settings[keyPath: kp] = RGBA($0) })
    }

    private func shortcut(_ key: String, _ what: String) -> some View {
        HStack {
            Text(key).font(.callout.monospaced().weight(.semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).stroke(.secondary))
            Spacer()
            Text(what).foregroundStyle(.secondary)
        }
    }
}
