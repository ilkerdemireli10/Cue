import SwiftUI
import UIKit

struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Text") {
                    LabeledSliderRow(title: "Text size", value: $model.settings.fontSize,
                                     range: PrompterSettings.fontRange, step: 2) { "\(Int($0))" }
                    Picker("Font", selection: $model.settings.typeface) {
                        ForEach(Typeface.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Bold", isOn: $model.settings.bold)
                    LabeledSliderRow(title: "Line spacing", value: $model.settings.lineSpacing, range: 1...2.2,
                                     step: 0.05) { String(format: "%.2f×", $0) }
                    LabeledSliderRow(title: "Side margins", value: $model.settings.margin, range: 0...0.3,
                                     step: 0.01) { "\(Int($0 * 100))%" }
                    Picker("Alignment", selection: $model.settings.alignment) {
                        ForEach(TextAlign.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Colours") {
                    ForEach(ColorPreset.all) { p in
                        let selected = model.settings.textColor == p.text && model.settings.backgroundColor == p.background
                        Button {
                            model.settings.textColor = p.text
                            model.settings.backgroundColor = p.background
                        } label: {
                            HStack(spacing: 10) {
                                Text("Aa").font(.callout.weight(.bold))
                                    .foregroundStyle(p.text.color)
                                    .frame(width: 40, height: 26)
                                    .background(p.background.color, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.5)))
                                Text(p.name).foregroundStyle(.primary)
                                Spacer()
                                if selected { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                            }
                        }
                    }
                    ColorPicker("Text colour", selection: colorBinding(\.textColor), supportsOpacity: false)
                    ColorPicker("Background colour", selection: colorBinding(\.backgroundColor), supportsOpacity: false)
                }

                Section("Scrolling") {
                    LabeledSliderRow(title: "Speed", value: $model.settings.speed,
                                     range: PrompterSettings.speedRange, step: 0.5) { String(format: "%.1f", $0) }
                    Picker("Countdown", selection: $model.settings.countdown) {
                        Text("Off").tag(0); Text("3 seconds").tag(3); Text("5 seconds").tag(5); Text("10 seconds").tag(10)
                    }
                    Toggle("Reading guide (arrow)", isOn: $model.settings.showGuide)
                    if model.settings.showGuide {
                        LabeledSliderRow(title: "Guide position", value: $model.settings.guidePosition,
                                         range: 0.1...0.7, step: 0.01) { String(localized: "\(Int($0 * 100))% down") }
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
                } header: { Text("Voice scroll") } footer: {
                    Text("With a second language, a language button appears in Voice mode: one tap switches between them and Cue keeps your place. Speech is recognised on this device where the language allows.")
                }

                Section("Mirroring") {
                    Toggle("Flip left–right", isOn: $model.settings.mirrorH)
                    Toggle("Flip upside down", isOn: $model.settings.mirrorV)
                }

                Section {
                    Toggle("Show camera behind the text", isOn: $model.settings.showCamera)
                } header: { Text("Camera & recording") } footer: {
                    Text("Videos save to Photos with no watermark. A copy stays in Files › Cue › Recordings.")
                }

                if UIDevice.current.userInterfaceIdiom == .phone {
                Section {
                    Picker("Split at the fold", selection: $model.settings.duoSplit) {
                        ForEach(DuoSplit.allCases) { Text($0.label).tag($0) }
                    }
                } header: { Text("iPhone Duo") } footer: {
                    Text("Stand your iPhone Duo half-open: the script shows on the upright half and big controls on the flat half.")
                }
                }

                Section {
                    Button {
                        model.tourRequested = true
                        dismiss()
                    } label: {
                        Label("Replay the tour", systemImage: "hand.point.up.left")
                    }
                } footer: {
                    Text("Walks you through the buttons again, one at a time.")
                }

                Section("Gestures") {
                    Label("Double-tap the text to play or pause", systemImage: "hand.tap")
                    Label("Drag to scroll by hand", systemImage: "hand.draw")
                    Label("Pinch to change the text size", systemImage: "arrow.up.left.and.arrow.down.right")
                    Label("Tap to show or hide the controls", systemImage: "hand.point.up.left")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func colorBinding(_ kp: WritableKeyPath<PrompterSettings, RGBA>) -> Binding<Color> {
        Binding(get: { model.settings[keyPath: kp].color },
                set: { model.settings[keyPath: kp] = RGBA($0) })
    }
}

struct LabeledSliderRow: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(format(value))
        }
    }
}
