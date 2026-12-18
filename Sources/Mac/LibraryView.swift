import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var search = ""

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selection) {
                ForEach(filtered) { s in
                    ScriptRow(script: s)
                        .tag(s.id)
                        .contextMenu {
                            Button("Duplicate") { model.duplicate(s.id) }
                            Divider()
                            Button("Delete", role: .destructive) { model.delete([s.id]) }
                        }
                }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "Search scripts")
            .navigationSplitViewColumnWidth(min: 220, ideal: 270)
            .onDeleteCommand { if let id = model.selection { model.delete([id]) } }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView(search.isEmpty ? "No scripts" : "No matches",
                                           systemImage: "doc.text",
                                           description: Text(search.isEmpty ? "Press + to write one." : "Try another word."))
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Button { model.importFiles() } label: { Label("Import", systemImage: "square.and.arrow.down") }
                        .help("Import text, Word, RTF or PDF files")
                    Button { model.newScript() } label: { Label("New Script", systemImage: "plus") }
                        .help("New script (⌘N)")
                }
            }
        } detail: {
            if let id = model.selection, model.script(id) != nil {
                EditorView(scriptID: id).id(id)
            } else {
                ContentUnavailableView("Choose a script", systemImage: "text.alignleft",
                                       description: Text("Pick one on the left or create a new one."))
            }
        }
        .onAppear { model.openPrompterWindow = { openWindow(id: "prompter") } }
        .onChange(of: model.startRequest) { _, req in
            // A remote (iPhone / Apple Watch) asked to start: open the selected script and play.
            guard req != nil, let id = model.selection ?? model.sortedScripts.first?.id else { return }
            model.startPrompting(id)
            openWindow(id: "prompter")
            model.engine.play()
        }
    }

    private var filtered: [Script] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let all = model.sortedScripts
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.body.localizedCaseInsensitiveContains(q) }
    }
}

struct ScriptRow: View {
    let script: Script
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(script.displayTitle).font(.headline).lineLimit(1)
            Text(script.preview).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            Text(script.updatedAt, format: .relative(presentation: .named))
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}
