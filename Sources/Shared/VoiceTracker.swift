import AVFoundation
import Speech
import os

let voiceLog = Logger(subsystem: "com.demireli.cue", category: "voice")

/// Thread-safe sink for microphone buffers; the audio tap runs off the main thread.
/// Feeds either the modern on-device analyzer stream or the legacy recognition request.
final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var converter: AVAudioConverter?
    private var targetFormat: AVAudioFormat?
    private var yield: ((AVAudioPCMBuffer) -> Void)?

    func setLegacy(_ r: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); request = r; lock.unlock()
    }

    func setModern(from input: AVAudioFormat, to target: AVAudioFormat, yield: @escaping (AVAudioPCMBuffer) -> Void) {
        lock.lock()
        converter = AVAudioConverter(from: input, to: target)
        targetFormat = target
        self.yield = yield
        lock.unlock()
    }

    func clear() {
        lock.lock(); request = nil; converter = nil; targetFormat = nil; yield = nil; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(buffer)
        guard let converter, let targetFormat, let yield else { return }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0 { yield(out) }
    }
}

/// Listens to the microphone and reports which script word the reader has reached.
/// Uses Apple's on-device SpeechAnalyzer when available (macOS/iOS 26+), else SFSpeechRecognizer.
@MainActor
final class VoiceTracker {
    enum Status: Equatable {
        case idle, starting, downloading, listening
        case denied(String)
        case failed(String)

        var message: String? {
            switch self {
            case .idle: nil
            case .starting: String(localized: "Starting microphone…")
            case .downloading: String(localized: "Downloading speech model…")
            case .listening: String(localized: "Listening")
            case .denied(let m), .failed(let m): m
            }
        }
    }

    enum Engine: String { case onDevice = "on-device", legacy = "system" }

    var onMatch: ((Int) -> Void)?
    var onStatus: ((Status) -> Void)?

    private(set) var isActive = false
    private(set) var engineInUse: Engine?
    private var words: [String] = []
    private var cursor = 0
    private var localeID = "en-US"
    private let audio = AVAudioEngine()
    private let sink = AudioSink()
    private var generation = 0

    // Legacy
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var legacyFailures = 0

    // Modern
    private var modernTask: Task<Void, Never>?
    private var finishModern: (() async -> Void)?
    private var finalizedTail: [String] = []

    init() {
        // AirPods plugged in, camera taking the mic, sample-rate change: the audio engine stops by itself.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isActive else { return }
                voiceLog.info("audio configuration changed; restarting listening")
                self.restartListening()
            }
        }
    }

    /// Start again from where the reader is, same words and language.
    func restartListening() {
        guard isActive else { return }
        start(words: words, from: cursor, localeID: localeID)
    }

    /// The script changed while listening: keep listening with the new words.
    func updateWords(_ newWords: [String], from index: Int) {
        guard isActive else { return }
        words = newWords
        cursor = max(0, min(index, max(0, newWords.count - 1)))
    }

    func setCursor(_ index: Int) { cursor = max(0, index) }

    /// Loads the script words without touching audio (also used by tests).
    func prime(words: [String], from index: Int) {
        self.words = words
        self.cursor = max(0, index)
    }

    /// Feeds one recognition update; returns the matched word index, if any.
    @discardableResult
    func feed(_ tokens: [String]) -> Int? {
        guard let idx = match(Array(tokens.suffix(5))) else { return nil }
        cursor = idx + 1
        return idx
    }

    func start(words: [String], from index: Int, localeID: String) {
        stop()
        prime(words: words, from: index)
        self.localeID = localeID
        isActive = true
        generation += 1
        let gen = generation
        onStatus?(.starting)
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                return fail(gen, .denied(String(localized: "Microphone access is off for Cue. Turn it on in \(CameraRecorder.privacyPath(String(localized: "Microphone"))).")) )
            }
            guard self.isActive, gen == self.generation else { return }
            if #available(macOS 26.0, iOS 26.0, *), await startModern(gen) { return }
            guard self.isActive, gen == self.generation else { return }
            await startLegacy(gen)
        }
    }

    func stop() {
        guard isActive || audio.isRunning || task != nil || modernTask != nil else { return }
        isActive = false
        generation += 1
        task?.cancel()
        task = nil
        modernTask?.cancel()
        modernTask = nil
        if let finish = finishModern { finishModern = nil; Task { await finish() } }
        sink.clear()
        if audio.isRunning {
            audio.stop()
            audio.inputNode.removeTap(onBus: 0)
        }
        engineInUse = nil
        onStatus?(.idle)
    }

    private func fail(_ gen: Int, _ status: Status) {
        guard gen == generation else { return }
        stop()
        onStatus?(status)
    }

    // MARK: Audio

    private func startMicrophone(_ gen: Int) -> AVAudioFormat? {
        #if os(iOS)
        AudioSessionManager.activate()
        #endif
        let input = audio.inputNode
        if audio.isRunning { audio.stop() }
        input.removeTap(onBus: 0)   // never two taps on one bus (that throws)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            fail(gen, .failed(String(localized: "No microphone found.")))
            return nil
        }
        input.installTap(onBus: 0, bufferSize: 2048, format: format, block: Self.makeTap(sink))
        audio.prepare()
        do {
            try audio.start()
        } catch {
            input.removeTap(onBus: 0)
            fail(gen, .failed(String(localized: "Couldn't start the microphone: \(error.localizedDescription)")))
            return nil
        }
        return format
    }

    nonisolated private static func makeTap(_ sink: AudioSink) -> AVAudioNodeTapBlock {
        { buffer, _ in sink.append(buffer) }
    }

    // MARK: On-device SpeechAnalyzer (macOS / iOS 26+)

    @available(macOS 26.0, iOS 26.0, *)
    private func startModern(_ gen: Int) async -> Bool {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            return false
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        do {
            if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                onStatus?(.downloading)
                try await install.downloadAndInstall()
            }
        } catch {
            voiceLog.error("speech assets: \(error.localizedDescription, privacy: .public)")
            return false
        }
        guard isActive, gen == generation else { return true }      // stopped meanwhile: nothing to do
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return false }
        guard isActive, gen == generation else { return true }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            voiceLog.error("analyzer start: \(error.localizedDescription, privacy: .public)")
            continuation.finish()
            return false
        }
        // Every await above may have raced a stop or a newer start: only this start's own pieces are torn down.
        guard isActive, gen == generation, let micFormat = startMicrophone(gen) else {
            continuation.finish()
            await analyzer.cancelAndFinishNow()
            return true
        }
        sink.setModern(from: micFormat, to: target) { continuation.yield(AnalyzerInput(buffer: $0)) }
        finishModern = {
            continuation.finish()
            await analyzer.cancelAndFinishNow()
        }
        finalizedTail = []
        engineInUse = .onDevice
        onStatus?(.listening)
        voiceLog.info("listening on-device (\(locale.identifier, privacy: .public))")
        modernTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let tokens = String(result.text.characters).split(whereSeparator: { $0.isWhitespace })
                        .map { TextKey.normalize(String($0)) }.filter { !$0.isEmpty }
                    self?.handleModern(tokens: tokens, isFinal: result.isFinal, gen: gen)
                }
            } catch {
                voiceLog.error("results: \(error.localizedDescription, privacy: .public)")
            }
            // The results stream ended while we should still be listening: start again from here.
            guard let self, !Task.isCancelled, self.isActive, gen == self.generation else { return }
            self.restartListening()
        }
        return true
    }

    private func handleModern(tokens: [String], isFinal: Bool, gen: Int) {
        guard isActive, gen == generation else { return }
        if let idx = consumeModern(tokens: tokens, isFinal: isFinal) { onMatch?(idx) }
    }

    /// One SpeechAnalyzer result → matched word index. Volatile results cover only the words since
    /// the last final one, so a short tail of finalised words gives the matcher context across
    /// segment boundaries. Internal so the voice-follow test drives exactly this logic.
    func consumeModern(tokens: [String], isFinal: Bool) -> Int? {
        let combined = finalizedTail + tokens
        let idx = feed(combined)
        if isFinal { finalizedTail = Array(combined.suffix(8)) }
        return idx
    }

    // MARK: Legacy SFSpeechRecognizer

    private func startLegacy(_ gen: Int) async {
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else {
            return fail(gen, .denied(String(localized: "Speech recognition is off for Cue. Turn it on in \(CameraRecorder.privacyPath(String(localized: "Speech Recognition"))).")))
        }
        guard isActive, gen == generation else { return }
        let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)) ?? SFSpeechRecognizer()
        guard let rec, rec.isAvailable else {
            return fail(gen, .failed(String(localized: "Speech recognition isn't available for this language right now.")))
        }
        recognizer = rec
        guard startMicrophone(gen) != nil else { return }
        engineInUse = .legacy
        legacyFailures = 0
        startLegacyTask()
        onStatus?(.listening)
    }

    private func startLegacyTask() {
        guard isActive, let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        #if os(iOS)
        // Keep speech on the device whenever the language supports it.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        #else
        // On-device-only streaming stalls on macOS 27 builds; let the system choose there.
        request.requiresOnDeviceRecognition = false
        #endif
        request.contextualStrings = Array(Set(words.prefix(800))).filter { $0.count > 3 }.prefix(100).map { $0 }
        sink.setLegacy(request)
        generation += 1
        let gen = generation
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeHandler(self, gen))
    }

    nonisolated private static func makeHandler(_ tracker: VoiceTracker, _ gen: Int)
        -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak tracker] result, error in
            let tokens = result?.bestTranscription.segments.map { TextKey.normalize($0.substring) }.filter { !$0.isEmpty }
            let isFinal = result?.isFinal ?? false
            if let error { voiceLog.error("recognition error: \(error.localizedDescription, privacy: .public)") }
            let failed = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    tracker?.handleLegacy(tokens: tokens ?? [], isFinal: isFinal || failed, failed: failed, gen: gen)
                }
            }
        }
    }

    private func handleLegacy(tokens: [String], isFinal: Bool, failed: Bool, gen: Int) {
        guard isActive, gen == generation else { return }
        if !tokens.isEmpty { legacyFailures = 0 }
        if let idx = feed(tokens) { onMatch?(idx) }
        if failed && tokens.isEmpty {
            legacyFailures += 1
            if legacyFailures >= 3 {
                // Don't loop forever pretending to listen (offline, dictation off, …).
                return fail(generation, .failed(String(localized: "Voice scroll stopped: speech recognition isn't working right now. Check your internet connection, or use Scroll mode.")))
            }
        }
        if isFinal {
            // Recognition tasks end after a pause or a time limit; keep listening with a fresh one.
            task = nil
            let delay = 0.15 + Double(legacyFailures) * 0.5   // back off after errors
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isActive, gen == self.generation else { return }
                self.startLegacyTask()
            }
        }
    }

    // MARK: Matching

    /// Finds the script word the reader just said, by aligning the last few recognised
    /// words against a window of the script around the cursor.
    func match(_ tail: [String]) -> Int? {
        let n = tail.count
        guard n > 0, !words.isEmpty else { return nil }
        let lo = max(0, cursor - 8)
        let hi = min(words.count - 1, cursor + 30)
        guard lo <= hi else { return nil }
        var best: (index: Int, score: Double)?
        for e in lo...hi {
            // The most recent spoken word must match this position.
            let last = Self.similarity(tail[n - 1], words[e])
            guard last > 0 else { continue }
            var score = last
            for k in 1..<max(1, n) where k < n {
                let si = e - k
                guard si >= 0 else { break }
                score += Self.similarity(tail[n - 1 - k], words[si])
            }
            score -= 0.03 * Double(abs(e - cursor))
            if best == nil || score > best!.score { best = (e, score) }
        }
        guard let best else { return nil }
        let needed: Double = n >= 3 ? 1.9 : Double(n) * 0.9
        // Short phrases only count when they're right next to where we are.
        if n < 3 && abs(best.index - cursor) > 3 { return nil }
        return best.score >= needed ? best.index : nil
    }

    static func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1 }
        if a.count >= 4 && b.count >= 4 && (a.hasPrefix(b) || b.hasPrefix(a)) { return 0.8 }
        if a.count >= 4 && b.count >= 4 && editDistance(a, b) <= max(1, min(a.count, b.count) / 4) { return 0.7 }
        return 0
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }
}
