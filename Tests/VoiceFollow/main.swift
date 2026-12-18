// Voice-follow test: recognises a spoken recording of the sample script and feeds every
// result into the real VoiceTracker matcher, through both engines the app uses:
//   - on-device SpeechAnalyzer (macOS 26+), via VoiceTracker.consumeModern
//   - legacy SFSpeechRecognizer, via VoiceTracker.feed
// Usage: ./run.sh   (builds this file together with the app's sources)
import Foundation
import Speech

let audioURL = URL(fileURLWithPath: CommandLine.arguments[1])
// Optional: argv[2] = script file, argv[3] = locale (default: the app's sample script in en-US).
let script = CommandLine.arguments.count > 2 ? (try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)) : Script.sample.body
let localeID = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "en-US"

struct Outcome { var furthest = -1; var backJumps = 0 }

@MainActor
func report(_ name: String, _ o: Outcome, _ total: Int) -> Bool {
    let pct = Double(o.furthest + 1) / Double(total) * 100
    let ok = pct >= 90 && o.backJumps == 0
    print(String(format: "%@ %@: reached word %d of %d (%.0f%%), big back-jumps: %d",
                 ok ? "PASS" : "FAIL", name, o.furthest + 1, total, pct, o.backJumps))
    return ok
}

@MainActor
func track(_ o: inout Outcome, _ idx: Int?, _ words: [String]) {
    guard let idx else { return }
    if idx < o.furthest - 2 { o.backJumps += 1 }
    if idx / 25 != o.furthest / 25 && idx > o.furthest { print("  … word \(idx + 1): \(words[idx])") }
    o.furthest = max(o.furthest, idx)
}

@MainActor
func runModern(_ words: [String]) async throws -> Bool? {
    guard #available(macOS 26.0, *), SpeechTranscriber.isAvailable,
          let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else { return nil }
    print("on-device SpeechAnalyzer:")
    let tracker = VoiceTracker()
    tracker.prime(words: words, from: 0)
    let tr = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    if let req = try await AssetInventory.assetInstallationRequest(supporting: [tr]) { try await req.downloadAndInstall() }
    let analyzer = SpeechAnalyzer(modules: [tr])
    var o = Outcome()
    let reader = Task { @MainActor in
        var out = Outcome()
        for try await r in tr.results {
            let tokens = String(r.text.characters).split(whereSeparator: { $0.isWhitespace })
                .map { TextKey.normalize(String($0)) }.filter { !$0.isEmpty }
            track(&out, tracker.consumeModern(tokens: tokens, isFinal: r.isFinal), words)
        }
        return out
    }
    try await analyzer.start(inputAudioFile: AVAudioFile(forReading: audioURL), finishAfterFile: true)
    o = try await reader.value
    return report("on-device", o, words.count)
}

@MainActor
func runLegacy(_ words: [String]) async -> Bool {
    print("SFSpeechRecognizer:")
    let tracker = VoiceTracker()
    tracker.prime(words: words, from: 0)
    let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID))!
    let req = SFSpeechURLRecognitionRequest(url: audioURL)
    req.shouldReportPartialResults = true
    req.contextualStrings = Array(Set(words)).filter { $0.count > 3 }.prefix(100).map { $0 }
    return await withCheckedContinuation { c in
        var o = Outcome()
        var done = false
        _ = rec.recognitionTask(with: req) { result, error in
            MainActor.assumeIsolated {
                guard !done else { return }
                if let error { print("  error:", error.localizedDescription); done = true; c.resume(returning: false); return }
                guard let result else { return }
                let tokens = result.bestTranscription.segments.map { TextKey.normalize($0.substring) }.filter { !$0.isEmpty }
                track(&o, tracker.feed(tokens), words)
                if result.isFinal { done = true; c.resume(returning: report("legacy", o, words.count)) }
            }
        }
    }
}

let words = MainActor.assumeIsolated { PrompterLayout.tokenize(script).map(\.key) }
Task { @MainActor in
    var ok = true
    do {
        if let m = try await runModern(words) { ok = ok && m } else { print("on-device SpeechAnalyzer doesn't support \(localeID); the app uses the system recogniser for it") }
    } catch { print("on-device error:", error); ok = false }
    ok = await runLegacy(words) && ok
    exit(ok ? 0 : 1)
}
RunLoop.main.run(until: Date().addingTimeInterval(180))
print("timeout"); exit(3)
