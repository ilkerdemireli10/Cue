import SwiftUI

@main
struct CueApp: App {
    @State private var model: AppModel
    @State private var remote: RemoteHost

    init() {
        let m = AppModel()
        _model = State(initialValue: m)
        let r = RemoteHost(model: m)
        _remote = State(initialValue: r)
    }

    var body: some Scene {
        Window("Cue", id: "library") {
            LibraryView()
                .environment(model)
                .frame(minWidth: 720, minHeight: 460)
        }
        .defaultSize(width: 1000, height: 680)
        .commands { CueCommands(model: model) }

        Window("Prompter", id: "prompter") {
            PrompterWindowView()
                .environment(model)
                .environment(remote)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 960, height: 600)

        Window("External Display", id: "external") {
            ExternalWindowView()
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 960, height: 600)
    }
}

struct CueCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Script") {
                model.newScript()
                openWindow(id: "library")
            }
            .keyboardShortcut("n")
            Button("Import…") { model.importFiles() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandMenu("Prompter") {
            Button("Start Prompting Selected Script") {
                if let id = model.selection, (model.script(id)?.wordCount ?? 0) > 0 {
                    model.startPrompting(id)
                    openWindow(id: "prompter")
                }
            }
            .keyboardShortcut(.return, modifiers: .command)
            Button("Play / Pause") { model.engine.toggle() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Back to Start") { model.engine.restart() }
            Divider()
            Button("Open on External Display") { openWindow(id: "external") }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Show Scripts") { openWindow(id: "library") }
                .keyboardShortcut("0")
        }
    }
}
