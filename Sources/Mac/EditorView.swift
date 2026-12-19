import SwiftUI

struct EditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let scriptID: Script.ID

    var body: some View {
        let script = model.script(scriptID)
        VStack(spacing: 0) {
            TextField("Title", text: Binding(
                get: { model.script(scriptID)?.title ?? "" },
                set: { model.update(scriptID, title: $0) }),
                prompt: Text(script?.displayTitle ?? String(localized: "Untitled Script")))
                .textFieldStyle(.plain)
                .font(.system(size: 26, weight: .bold))
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)

            TextEditor(text: Binding(
                get: { model.script(scriptID)?.body ?? "" },
                set: { model.update(scriptID, body: $0) }))
                .font(.system(size: 17))
                .lineSpacing(5)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 19)
                .overlay(alignment: .topLeading) {
                    if script?.body.isEmpty ?? true {
                        Text("Type or paste your script here…")
                            .font(.system(size: 17))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 24).padding(.top, 1)
                            .allowsHitTesting(false)
                    }
                }

            Divider()
            HStack(spacing: 16) {
                if let script {
                    Label("\(script.wordCount) words", systemImage: "text.word.spacing")
                    Label(readingTime(script), systemImage: "clock")
                        .help("At a typical speaking pace of 150 words per minute")
                }
                Spacer()
                Button {
                    model.startPrompting(scriptID)
                    openWindow(id: "prompter")
                } label: {
                    Label("Start Prompting", systemImage: "play.fill").padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled((script?.wordCount ?? 0) == 0)
                .help("Open this script in the prompter (⌘↩)")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func readingTime(_ s: Script) -> String {
        let secs = Int((s.readingMinutes() * 60).rounded())
        if secs < 60 { return String(localized: "about \(secs) sec read") }
        return String(localized: "about \(Int((Double(secs) / 60).rounded())) min read")
    }
}
