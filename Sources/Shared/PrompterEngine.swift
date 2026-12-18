import Foundation
import CoreGraphics
import Observation
import QuartzCore

/// Owns the scroll position and playback state. Every prompter surface reads from it;
/// the display links of those surfaces drive `tick` (duplicate ticks are ignored).
@MainActor
@Observable
final class PrompterEngine {
    @ObservationIgnored let layout = PrompterLayout()
    @ObservationIgnored let voice = VoiceTracker()
    @ObservationIgnored private(set) var settings = PrompterSettings()
    @ObservationIgnored private(set) var offset: CGFloat = 0
    @ObservationIgnored private(set) var renderVersion = 0
    @ObservationIgnored private(set) var layoutWidth: CGFloat = 900
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private var voiceTarget: CGFloat?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var lastProgressPush: CFTimeInterval = 0
    @ObservationIgnored private var rawText = ""

    // Observed, low-frequency state for the SwiftUI chrome.
    private(set) var isPlaying = false
    private(set) var countdownValue: Int?
    private(set) var progress: Double = 0
    private(set) var remainingSeconds: Double = 0
    private(set) var voiceStatus: VoiceTracker.Status = .idle
    private(set) var hasText = false

    init() {
        voice.onMatch = { [weak self] index in self?.voiceMatched(wordIndex: index) }
        voice.onStatus = { [weak self] status in
            guard let self else { return }
            self.voiceStatus = status
            switch status {
            case .denied, .failed:
                // Nothing is listening any more: don't keep claiming to play.
                self.isPlaying = false
                self.voiceTarget = nil
                self.bump(forceProgress: true)
            default: break
            }
        }
    }

    var pointsPerSecond: CGFloat { CGFloat(settings.speed * settings.fontSize * 0.12) }
    var startOffset: CGFloat { layout.firstLineMid }
    var endOffset: CGFloat { max(startOffset, layout.lastLineMid) }
    var isBusy: Bool { isPlaying || countdownValue != nil }

    // MARK: Content & settings

    func load(text: String) {
        stop()
        rawText = text
        layout.clearSpoken()
        layout.configure(text: text, settings: settings, layoutWidth: layoutWidth)
        hasText = !layout.isEmpty
        offset = startOffset
        bump(forceProgress: true)
    }

    /// Live edit of the script while prompting: keep the reader's place.
    func updateText(_ text: String) {
        guard text != rawText else { return }
        rawText = text
        relayoutKeepingPlace()
        if voice.isActive {
            let ci = layout.charIndex(atY: offset)
            voice.updateWords(layout.words.map(\.key), from: layout.words.isEmpty ? 0 : layout.wordIndex(atChar: ci))
        }
    }

    func apply(_ newSettings: PrompterSettings) {
        let old = settings
        settings = newSettings
        if old.mode != newSettings.mode && isBusy { stop() }
        if Self.affectsLayout(old, newSettings) {
            relayoutKeepingPlace()
        } else {
            // Speed, mirroring, colours of the background, guide… only need a redraw, not a re-layout
            // (re-layout would snap the scroll position to a line).
            bump(forceProgress: true)
        }
        if old.voiceLocale != newSettings.voiceLocale && isPlaying && settings.mode == .voice {
            // Language switched mid-reading: keep going, listening in the new language from here.
            voice.stop()
            startListening()
        }
    }

    private static func affectsLayout(_ a: PrompterSettings, _ b: PrompterSettings) -> Bool {
        a.fontSize != b.fontSize || a.typeface != b.typeface || a.bold != b.bold
            || a.lineSpacing != b.lineSpacing || a.margin != b.margin || a.alignment != b.alignment
            || a.textColor != b.textColor
    }

    func setLayoutWidth(_ w: CGFloat) {
        guard w > 50, abs(w - layoutWidth) > 0.5 else { return }
        layoutWidth = w
        relayoutKeepingPlace()
    }

    private func relayoutKeepingPlace() {
        let anchor = layout.isEmpty ? 0 : layout.charIndex(atY: offset)
        let atStart = offset <= startOffset + 1
        layout.configure(text: rawText, settings: settings, layoutWidth: layoutWidth)
        hasText = !layout.isEmpty
        offset = atStart ? startOffset : clamp(layout.lineMid(forChar: anchor))
        if let t = voiceTarget { voiceTarget = clamp(t) }
        bump(forceProgress: true)
    }

    // MARK: Playback

    func toggle() { isBusy ? stop() : play() }

    func play() {
        guard hasText, !isBusy else { return }
        if offset >= endOffset - 1 { offset = startOffset; layout.clearSpoken() }
        countdownTask?.cancel()
        let seconds = settings.countdown
        guard seconds > 0 else { begin(); return }
        countdownTask = Task { [weak self] in
            for n in stride(from: seconds, through: 1, by: -1) {
                self?.countdownValue = n
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            self?.countdownValue = nil
            self?.begin()
        }
    }

    private func begin() {
        isPlaying = true
        lastTick = CACurrentMediaTime()
        if settings.mode == .voice { startListening() }
        bump(forceProgress: true)
    }

    private func startListening() {
        voiceTarget = nil
        let charAtGuide = layout.charIndex(atY: offset)
        let start = layout.words.isEmpty ? 0 : layout.wordIndex(atChar: charAtGuide)
        voice.start(words: layout.words.map(\.key), from: start, localeID: settings.voiceLocale)
    }

    func stop() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownValue = nil
        isPlaying = false
        voiceTarget = nil
        voice.stop()
    }

    func restart() {
        stop()
        layout.clearSpoken()
        offset = startOffset
        bump(forceProgress: true)
    }

    func jump(lines: Int) {
        move(by: CGFloat(lines) * layout.lineStep)
    }

    /// Manual scroll (wheel, trackpad, arrow keys).
    func move(by delta: CGFloat) {
        guard delta.isFinite else { return }
        offset = clamp(offset + delta)
        if settings.mode == .voice {
            voiceTarget = nil
            let ci = layout.charIndex(atY: offset)
            layout.markSpoken(upTo: layout.words.isEmpty ? 0 : layout.words[layout.wordIndex(atChar: ci)].range.location)
            if voice.isActive { voice.setCursor(layout.wordIndex(atChar: ci)) }
        }
        bump(forceProgress: true)
    }

    func tick(now: CFTimeInterval) {
        guard now > lastTick else { return }
        let dt = CGFloat(min(now - lastTick, 0.1))
        lastTick = now
        guard isPlaying else { return }
        switch settings.mode {
        case .scroll:
            offset = min(offset + pointsPerSecond * dt, endOffset)
            if offset >= endOffset {
                isPlaying = false
                pushProgress(now: now, force: true)   // show 100%, 0:00 left
                return
            }
        case .voice:
            if let t = voiceTarget, abs(t - offset) > 0.3 {
                offset += (t - offset) * min(1, dt * 4)
            }
        }
        pushProgress(now: now, force: false)
    }

    private func voiceMatched(wordIndex index: Int) {
        guard index < layout.words.count else { return }
        let w = layout.words[index]
        layout.markSpoken(upTo: NSMaxRange(w.range))
        voiceTarget = clamp(layout.lineMid(forChar: w.range.location))
        renderVersion &+= 1
    }

    // MARK: Helpers

    private func clamp(_ y: CGFloat) -> CGFloat { min(max(y, startOffset), endOffset) }

    private func bump(forceProgress: Bool) {
        renderVersion &+= 1
        pushProgress(now: CACurrentMediaTime(), force: forceProgress)
    }

    private func pushProgress(now: CFTimeInterval, force: Bool) {
        guard force || now - lastProgressPush > 0.25 else { return }
        lastProgressPush = now
        let span = endOffset - startOffset
        progress = span > 0 ? Double((offset - startOffset) / span) : 0
        remainingSeconds = pointsPerSecond > 0 ? Double((endOffset - offset) / pointsPerSecond) : 0
    }
}
