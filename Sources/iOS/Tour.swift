import SwiftUI

// MARK: Anchors

/// Controls the tour can point at. Views mark themselves with `.tourAnchor(_:)`.
enum TourTarget: Hashable {
    case play, faster, stage, mode, language, camera, settings
}

struct TourAnchorKey: PreferenceKey {
    static let defaultValue: [TourTarget: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TourTarget: Anchor<CGRect>], nextValue: () -> [TourTarget: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func tourAnchor(_ target: TourTarget) -> some View {
        anchorPreference(key: TourAnchorKey.self, value: .bounds) { [target: $0] }
    }
}

// MARK: Steps

/// What the tour watches to know a step was done.
struct TourSignals: Equatable {
    var busy = false
    var speed = 0.0
    var drags = 0
    var voiceMode = false
    var language = ""
    var cameraOn = false
    var settingsOpen = false
    var settingsClosed = 0
}

enum TourStep: Equatable {
    case play, pause, faster, drag, voice, language, camera, settings, done

    var target: TourTarget? {
        switch self {
        case .play, .pause: .play
        case .faster: .faster
        case .drag: .stage
        case .voice: .mode
        case .language: .language
        case .camera: .camera
        case .settings: .settings
        case .done: nil
        }
    }

    var title: String {
        switch self {
        case .play: String(localized: "Start reading")
        case .pause: String(localized: "Pause any time")
        case .faster: String(localized: "Change the speed")
        case .drag: String(localized: "Move it by hand")
        case .voice: String(localized: "Let Cue follow your voice")
        case .language: String(localized: "Switch language")
        case .camera: String(localized: "Film yourself")
        case .settings: String(localized: "Make it yours")
        case .done: String(localized: "You're ready!")
        }
    }

    func body(second: String?) -> String {
        switch self {
        case .play: String(localized: "Tap the play button. The text counts down, then scrolls up.")
        case .pause: String(localized: "Tap it again to pause. You can also double-tap the text.")
        case .faster: String(localized: "Tap plus (or slide towards the hare) to scroll faster. Minus slows it down.")
        case .drag: String(localized: "Drag the text up or down with your finger to find your place.")
        case .voice: String(localized: "Tap Voice. When you press play, Cue listens and moves along as you read.")
        case .language: String(localized: "Reading in two languages? Tap here to switch to \(second ?? String(localized: "your other language")). Cue keeps your place.")
        case .camera: String(localized: "Tap the camera button to see yourself behind the text. The round record button then films you — with no watermark.")
        case .settings: String(localized: "Tap Settings for text size, colours, mirroring and more, then close it. You can replay this tour from there.")
        case .done: String(localized: "That's everything. Pick a script, tap Start, and read. Good luck!")
        }
    }

    /// Is this step finished, comparing now with how things were when it began?
    func isDone(now: TourSignals, start: TourSignals) -> Bool {
        switch self {
        case .play: now.busy
        case .pause: !now.busy
        case .faster: now.speed != start.speed
        case .drag: now.drags > start.drags
        case .voice: now.voiceMode
        case .language: now.language != start.language
        case .camera: now.cameraOn
        case .settings: now.settingsClosed > start.settingsClosed
        case .done: false
        }
    }
}

/// Runs the hands-on tour: one step at a time, advancing only when the person does the thing.
@MainActor
@Observable
final class TourController {
    private(set) var steps: [TourStep]
    private(set) var index = 0
    private(set) var finished = false
    @ObservationIgnored private var startSignals = TourSignals()
    @ObservationIgnored private var lastSignals = TourSignals()

    init(hasSecondLanguage: Bool) {
        var s: [TourStep] = [.play, .pause, .faster, .drag, .voice]
        if hasSecondLanguage { s.append(.language) }
        s += [.camera, .settings, .done]
        steps = s
    }

    var step: TourStep { steps[min(index, steps.count - 1)] }
    var stepNumber: Int { min(index + 1, steps.count - 1) }
    var stepCount: Int { steps.count - 1 }   // "done" isn't counted

    func begin(with signals: TourSignals) {
        startSignals = signals
        lastSignals = signals
    }

    func observe(_ signals: TourSignals) {
        lastSignals = signals
        guard !finished, step != .done, step.isDone(now: signals, start: startSignals) else { return }
        advance()
    }

    func advance() {
        guard index < steps.count - 1 else { finish(); return }
        index += 1
        startSignals = lastSignals
    }

    func finish() { finished = true }
}

// MARK: Overlay

/// Dims the screen except the control being taught, points an arrow at it, and explains it.
/// Taps pass through to the real controls — the tour only watches what you do.
struct TourOverlay: View {
    let tour: TourController
    let anchors: [TourTarget: Anchor<CGRect>]
    let proxy: GeometryProxy
    let secondLanguage: String?
    var onFinish: () -> Void

    @State private var bounce = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let step = tour.step
        let target = step.target.flatMap { anchors[$0] }.map { proxy[$0] }
        let hole = target?.insetBy(dx: -8, dy: -8)
        ZStack {
          // Anchor rects are in left-to-right space; keep the drawing there so it isn't mirrored in Arabic.
          ZStack {
            // Dim everything except the spotlight (non-interactive so taps reach the app).
            Path { p in
                p.addRect(CGRect(origin: .zero, size: proxy.size))
                if let hole { p.addRoundedRect(in: hole, cornerSize: CGSize(width: 14, height: 14)) }
            }
            .fill(Color.black.opacity(step == .drag ? 0.25 : 0.6), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            if let hole {
                // Spotlight ring: a thick white outline, so it never relies on colour.
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 3, dash: step == .drag ? [10, 6] : []))
                    .frame(width: hole.width, height: hole.height)
                    .position(x: hole.midX, y: hole.midY)
                    .allowsHitTesting(false)
                arrow(to: hole)
            }
          }
          .environment(\.layoutDirection, .leftToRight)

            card(step: step, targetMidY: hole?.midY)
        }
        .animation(.snappy, value: tour.index)
        .onAppear { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { bounce = true } }
    }

    /// Big arrow above the target (or below it when the target is near the top).
    private func arrow(to hole: CGRect) -> some View {
        let below = hole.minY < 150
        let symbol = step == .drag ? "hand.draw.fill" : (below ? "arrowshape.up.fill" : "arrowshape.down.fill")
        let y = below ? hole.maxY + 34 : hole.minY - 34
        return Image(systemName: symbol)
            .font(.system(size: 40, weight: .bold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 4)
            .position(x: hole.midX, y: (step == .drag ? hole.midY : y) + (bounce ? (below ? 6 : -6) : 0))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var step: TourStep { tour.step }

    @ViewBuilder
    private func card(step: TourStep, targetMidY: CGFloat?) -> some View {
        // Keep the card on the other half of the screen from the control.
        let atTop = (targetMidY ?? 0) > proxy.size.height * 0.5
        VStack(alignment: .leading, spacing: 10) {
            if step != .done {
                Text("Step \(tour.stepNumber) of \(tour.stepCount)")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(step.title).font(.title2.bold())
            Text(step.body(second: secondLanguage)).font(.body)
            HStack {
                if step == .done {
                    Spacer()
                    Button("Done") { onFinish() }
                        .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
                } else {
                    Button("Skip tour") { onFinish() }
                    Spacer()
                    if step == .drag || step == .camera || voiceOver {
                        Button("Next") { tour.advance() }   // in case the gesture/camera isn't possible right now
                    }
                }
            }
            .font(.callout.weight(.semibold))
        }
        .padding(18)
        .frame(maxWidth: 440, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.5)))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: atTop ? .top : .bottom)
        .padding(.top, atTop ? 70 : 0)
        .padding(.bottom, atTop ? 0 : (step == .done ? proxy.size.height * 0.35 : 40))
        .accessibilityElement(children: .contain)
    }
}
