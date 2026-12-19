import SwiftUI
import UniformTypeIdentifiers

struct LibraryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PhoneRemoteHub.self) private var hub
    @State private var search = ""
    @State private var importing = false
    @State private var showMacRemote = false
    @State private var prompting = false
    @State private var onboarding = false
    @State private var startAfterOnboarding = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selection) {
                ForEach(filtered) { s in
                    NavigationLink(value: s.id) { ScriptRowView(script: s) }
                        .swipeActions {
                            Button(role: .destructive) { model.delete([s.id]) } label: { Label("Delete", systemImage: "trash") }
                            Button { model.duplicate(s.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        }
                        .contextMenu {
                            Button { start(s.id) } label: { Label("Start Prompting", systemImage: "play.fill") }
                                .disabled(s.wordCount == 0)
                            Button { model.duplicate(s.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { model.delete([s.id]) } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            }
            .searchable(text: $search, prompt: "Search scripts")
            .navigationTitle("Cue")
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView(search.isEmpty ? "No scripts" : "No matches", systemImage: "doc.text",
                                           description: Text(search.isEmpty ? "Tap + to write one." : "Try another word."))
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showMacRemote = true } label: {
                        Label("Control a Mac", systemImage: hub.controllingMac ? "laptopcomputer.and.iphone" : "laptopcomputer")
                    }
                    .accessibilityLabel(hub.controllingMac ? "Controlling a Mac" : "Control Cue on a Mac")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { importing = true } label: { Label("Import", systemImage: "square.and.arrow.down") }
                    Button { model.newScript() } label: { Label("New Script", systemImage: "plus") }
                }
            }
        } detail: {
            if let id = model.selection, model.script(id) != nil {
                EditorScreen(scriptID: id, onStart: { start(id) }).id(id)
            } else {
                ContentUnavailableView("Choose a script", systemImage: "text.alignleft",
                                       description: Text("Pick one from the list or create a new one."))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: AppModel.importTypes,
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.importURLs(urls) }
        }
        .sheet(isPresented: $showMacRemote) { MacRemoteScreen() }
        #if DEBUG
        .task { debugLaunchHooks() }
        #endif
        .fullScreenCover(isPresented: $prompting) { PrompterScreen() }
        .fullScreenCover(isPresented: $onboarding, onDismiss: {
            // Open the prompter only once onboarding has fully gone, then run the tour there.
            guard startAfterOnboarding else { return }
            startAfterOnboarding = false
            if let id = model.selection ?? model.sortedScripts.first?.id, (model.script(id)?.wordCount ?? 0) > 0 {
                model.tourRequested = true
                start(id)
            }
        }) {
            OnboardingView { startTour in
                startAfterOnboarding = startTour
                onboarding = false
            }
        }
        .onAppear { if !model.hasOnboarded { onboarding = true } }
        .onChange(of: model.startRequest) { _, req in
            // A remote (Apple Watch) asked to start prompting: open the selected script and play.
            guard req != nil, !onboarding, !prompting else { return }
            guard let id = [model.selection, model.sortedScripts.first?.id].compactMap({ $0 })
                    .first(where: { (model.script($0)?.wordCount ?? 0) > 0 }) else { return }
            showMacRemote = false
            DispatchQueue.main.async {
                start(id)
                model.engine.play()
            }
        }
    }

    #if DEBUG
    /// Test hooks for simulator screenshots: -cueAutoStart opens the first script, -cueAutoPlay also plays it.
    private func debugLaunchHooks() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-cueConnectMac") { showMacRemote = true }
        if args.contains("-cueSkipOnboarding") { model.hasOnboarded = true; onboarding = false }
        if let i = args.firstIndex(of: "-cueSetSecond"), i + 1 < args.count { model.settings.secondaryVoiceLocale = args[i + 1] }
        // Test: tap + then Back without typing; the blank script should vanish.
        if args.contains("-cueNewThenBack") {
            let before = model.scripts.count
            model.newScript()
            let during = model.scripts.count
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                model.selection = nil
                print("CUE-TEST blank: before \(before) during \(during) after \(model.scripts.count)")
            }
        }
        if args.contains("-cueTour") {
            model.hasOnboarded = true; onboarding = false
            model.tourRequested = true
            if let id = model.sortedScripts.first?.id { start(id) }
            // Test the tour advancing on a real action: press play a moment after it starts.
            if args.contains("-cueAutoPlay") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { model.engine.play() }
            }
            return
        }
        guard args.contains("-cueAutoStart"), let id = model.sortedScripts.first?.id else { return }
        start(id)
        if args.contains("-cueAutoPlay") { model.engine.play() }
    }
    #endif

    private func start(_ id: Script.ID) {
        model.selection = id
        model.startPrompting(id)
        prompting = true
    }

    private var filtered: [Script] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let all = model.sortedScripts
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.body.localizedCaseInsensitiveContains(q) }
    }
}

struct ScriptRowView: View {
    let script: Script
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(script.displayTitle).font(.headline).lineLimit(1)
            Text(script.preview).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            Text(script.updatedAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
    }
}

struct EditorScreen: View {
    @Environment(AppModel.self) private var model
    let scriptID: Script.ID
    var onStart: () -> Void
    @FocusState private var editing: Bool

    var body: some View {
        let script = model.script(scriptID)
        VStack(spacing: 0) {
            TextField("Title", text: Binding(get: { model.script(scriptID)?.title ?? "" },
                                             set: { model.update(scriptID, title: $0) }),
                      prompt: Text(script?.displayTitle ?? String(localized: "Untitled Script")))
                .font(.title2.bold())
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 6)
            TextEditor(text: Binding(get: { model.script(scriptID)?.body ?? "" },
                                     set: { model.update(scriptID, body: $0) }))
                .font(.body)
                .focused($editing)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 15)
                .overlay(alignment: .topLeading) {
                    if script?.body.isEmpty ?? true {
                        Text("Type or paste your script here…").foregroundStyle(.tertiary)
                            .padding(.horizontal, 20).padding(.top, 8).allowsHitTesting(false)
                    }
                }
            HStack {
                if let script {
                    Text("\(script.wordCount) words · \(readingTime(script))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    editing = false
                    onStart()
                } label: {
                    Label("Start", systemImage: "play.fill").font(.headline).padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.large)
                .disabled((script?.wordCount ?? 0) == 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = false }
            }
        }
    }

    private func readingTime(_ s: Script) -> String {
        let secs = Int((s.readingMinutes() * 60).rounded())
        return secs < 60 ? String(localized: "about \(secs) sec") : String(localized: "about \(Int((Double(secs) / 60).rounded())) min")
    }
}
