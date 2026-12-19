import Observation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
final class AppModel {
    var scripts: [Script] = []
    var selection: Script.ID? {
        didSet { if oldValue != selection, let old = oldValue { discardIfBlank(old) } }
    }
    private(set) var prompterScriptID: Script.ID?
    var settings: PrompterSettings {
        didSet {
            guard settings != oldValue else { return }
            engine.apply(settings)
            saveSettings()
        }
    }
    private(set) var toast: String?
    /// The prompter window/screen is showing (reported to remotes).
    var prompterOpen = false
    /// Set when a remote asks to start prompting while no prompter is open; the library opens it.
    private(set) var startRequest: UUID?
    func requestStart() {
        #if os(macOS)
        // Works even when the library window is closed: open the prompter window directly.
        if let open = openPrompterWindow,
           let id = [selection, sortedScripts.first?.id].compactMap({ $0 }).first(where: { (script($0)?.wordCount ?? 0) > 0 }) {
            startPrompting(id)
            open()
            engine.play()
            return
        }
        #endif
        startRequest = UUID()
    }

    #if os(macOS)
    /// Set by the app at launch (SwiftUI's openWindow for the prompter).
    @ObservationIgnored var openPrompterWindow: (() -> Void)?
    #endif

    // MARK: Onboarding & languages

    /// First-launch onboarding finished (or skipped).
    var hasOnboarded: Bool {
        get { access(keyPath: \.hasOnboarded); return UserDefaults.standard.bool(forKey: "onboarded") }
        set { withMutation(keyPath: \.hasOnboarded) { UserDefaults.standard.set(newValue, forKey: "onboarded") } }
    }

    /// Set to run the hands-on tour the next time the prompter opens.
    var tourRequested = false

    var currentVoiceLanguage: VoiceLanguage { VoiceLanguage.find(settings.voiceLocale) ?? VoiceLanguage.all[0] }
    var secondVoiceLanguage: VoiceLanguage? { VoiceLanguage.find(settings.secondaryVoiceLocale) }

    /// Adds a welcome script in each chosen language Cue has one for (currently Turkish), once.
    func addLanguageSamples() {
        let langs = [settings.voiceLocale, settings.secondaryVoiceLocale]
        if langs.contains("tr-TR"), !scripts.contains(where: { $0.title == Script.sampleTurkish.title }) {
            scripts.append(Script.sampleTurkish)
            if settings.voiceLocale == "tr-TR" { selection = Script.sampleTurkish.id }
            scheduleSave()
        }
    }

    /// One tap between the two chosen languages. Listening restarts in the new language, same place.
    func switchVoiceLanguage() {
        guard let other = secondVoiceLanguage, other.id != settings.voiceLocale else { return }
        let current = settings.voiceLocale
        settings.secondaryVoiceLocale = current
        settings.voiceLocale = other.id
        flash("Listening in \(other.name)")
    }

    @ObservationIgnored let engine = PrompterEngine()
    @ObservationIgnored let camera = CameraRecorder()
    #if os(macOS)
    /// The external-display window, so the prompter's keyboard shortcuts also work there.
    @ObservationIgnored let externalWindow = WindowRef()
    #endif
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: "settings"),
           let s = try? JSONDecoder().decode(PrompterSettings.self, from: data) {
            settings = s
        } else {
            settings = PrompterSettings()
        }
        engine.apply(settings)
        loadScripts()
        selection = scripts.first?.id
        #if os(macOS)
        let saveOn = NSApplication.willTerminateNotification
        #else
        let saveOn = UIApplication.didEnterBackgroundNotification
        #endif
        NotificationCenter.default.addObserver(forName: saveOn, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.writeScripts() }
        }
    }

    // MARK: Scripts

    func script(_ id: Script.ID?) -> Script? {
        guard let id else { return nil }
        return scripts.first { $0.id == id }
    }

    var prompterScript: Script? { script(prompterScriptID) }

    var sortedScripts: [Script] { scripts.sorted { $0.updatedAt > $1.updatedAt } }

    @discardableResult
    func newScript(title: String = "", body: String = "") -> Script.ID {
        let s = Script(title: title, body: body)
        scripts.append(s)
        selection = s.id
        scheduleSave()
        return s.id
    }

    /// A new script left without typing anything is removed, so "+" then Back leaves no empty entry.
    private func discardIfBlank(_ id: Script.ID) {
        guard id != prompterScriptID, let s = script(id), s.isBlank else { return }
        scripts.removeAll { $0.id == id }
        scheduleSave()
    }

    func update(_ id: Script.ID, title: String? = nil, body: String? = nil) {
        guard let i = scripts.firstIndex(where: { $0.id == id }) else { return }
        if let title { scripts[i].title = title }
        if let body { scripts[i].body = body }
        scripts[i].updatedAt = Date()
        if id == prompterScriptID, let body { engine.updateText(body) }
        scheduleSave()
    }

    func duplicate(_ id: Script.ID) {
        guard let s = script(id) else { return }
        newScript(title: String(localized: "\(s.displayTitle) copy"), body: s.body)
    }

    func delete(_ ids: Set<Script.ID>) {
        scripts.removeAll { ids.contains($0.id) }
        if let sel = selection, ids.contains(sel) { selection = sortedScripts.first?.id }
        if let p = prompterScriptID, ids.contains(p) { prompterScriptID = nil; engine.load(text: "") }
        scheduleSave()
    }

    func startPrompting(_ id: Script.ID) {
        guard let s = script(id) else { return }
        prompterScriptID = id
        engine.load(text: s.body)
    }

    static var importTypes: [UTType] {
        // No HTML: importing it can make the system fetch remote images/CSS.
        var types: [UTType] = [.plainText, .rtf, .pdf]
        #if os(macOS)
        types.append(.rtfd)
        if let docx = UTType("org.openxmlformats.wordprocessingml.document") { types.append(docx) }
        if let doc = UTType("com.microsoft.word.doc") { types.append(doc) }
        #endif
        return types
    }

    #if os(macOS)
    func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = Self.importTypes
        panel.message = String(localized: "Choose scripts to import (text, Word, RTF, PDF)")
        guard panel.runModal() == .OK else { return }
        importURLs(panel.urls)
    }
    #endif

    /// Adds one script per readable file. Returns how many were imported.
    @discardableResult
    func importURLs(_ urls: [URL]) -> Int {
        var count = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let text = Self.readText(url), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                newScript(title: url.deletingPathExtension().lastPathComponent, body: text)
                count += 1
            }
        }
        return count
    }

    private static func readText(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return pdfText(url) }
        // Always name the format: never let the system guess (and possibly load HTML from the web).
        let type: NSAttributedString.DocumentType?
        switch ext {
        case "rtf": type = .rtf
        case "rtfd": type = .rtfd
        #if os(macOS)
        case "docx": type = .officeOpenXML
        case "doc": type = .docFormat
        #endif
        default: type = nil
        }
        if let type,
           let a = try? NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil) {
            return a.string
        }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1))
    }

    private static func pdfText(_ url: URL) -> String? {
        PDFDocument(url: url)?.string
    }

    // MARK: Toast

    func flash(_ text: String.LocalizationValue) {
        toast = String(localized: text)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: Persistence

    private var scriptsURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cue", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("scripts.json")
    }

    private func loadScripts() {
        if let data = try? Data(contentsOf: scriptsURL),
           let list = try? JSONDecoder().decode([Script].self, from: data) {
            scripts = list.filter { !$0.isBlank }   // tidy up any left from before
            if scripts.count != list.count { writeScripts() }
        } else {
            scripts = [Script.sample]
            writeScripts()
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.writeScripts() }
        }
    }

    private func writeScripts() {
        guard let data = try? JSONEncoder().encode(scripts) else { return }
        #if os(iOS)
        try? data.write(to: scriptsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: scriptsURL, options: .atomic)
        #endif
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: "settings") }
    }
}
