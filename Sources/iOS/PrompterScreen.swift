import SwiftUI
import UIKit

/// Full-screen prompter. On an iPhone Duo standing half-folded, the text sits above (or beside)
/// the fold and a large control deck sits on the other side; flat or closed it uses the whole screen.
struct PrompterScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showSettings = false
    @State private var dragLast: CGFloat = 0
    @State private var pinchBase: Double?
    @State private var tour: TourController?
    @State private var drags = 0
    /// Mode/camera/speed before the tour, put back when it ends.
    @State private var beforeTour: (mode: ScrollMode, camera: Bool, speed: Double)?
    @State private var settingsClosedCount = 0
    /// The device's real safe area (Dynamic Island, notch, home indicator). The prompter draws edge to
    /// edge, which zeroes the safe area for everything inside it, so it is read here first and applied by hand.
    @State private var insets = EdgeInsets()

    var body: some View {
        GeometryReader { proxy in
            let fold = FoldLayout.region(in: proxy, mode: model.settings.duoSplit)
            Group {
                if let fold {
                    splitLayout(fold: fold, size: proxy.size)
                } else {
                    fullLayout
                }
            }
            .animation(.snappy, value: fold)
            .overlayPreferenceValue(TourAnchorKey.self) { anchors in
                if let tour {
                    GeometryReader { p in
                        TourOverlay(tour: tour, anchors: anchors, proxy: p,
                                    secondLanguage: model.secondVoiceLanguage?.name, onFinish: endTour)
                    }
                    .ignoresSafeArea()
                }
            }
        }
        .ignoresSafeArea()
        .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { insets = $0 }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showSettings, onDismiss: { settingsClosedCount += 1 }) {
            SettingsSheet().presentationDetents([.medium, .large])
        }
        .onChange(of: signals) { _, now in tour?.observe(now) }
        .onChange(of: model.tourRequested) { _, requested in if requested { startTour() } }
        .onAppear {
            if model.tourRequested { startTour() }
            model.prompterOpen = true
            UIApplication.shared.isIdleTimerDisabled = true
            if model.settings.showCamera { model.camera.start() }
        }
        .onDisappear {
            model.prompterOpen = false
            UIApplication.shared.isIdleTimerDisabled = false
            model.engine.stop()
            model.camera.stop()
        }
        .onChange(of: model.settings.showCamera) { _, on in
            on ? model.camera.start() : model.camera.stop()
        }
        .onChange(of: model.engine.isPlaying) { _, playing in
            playing ? scheduleHide() : showControls()
        }
    }

    // MARK: Layouts

    /// Phone flat, closed, or any non-folding device: text fills the screen, controls float over it.
    private var fullLayout: some View {
        ZStack {
            stage
            VStack {
                topBar
                Spacer()
                CompactControls(showSettings: $showSettings)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
            .padding(insets)
            .opacity(controlsVisible || tour != nil ? 1 : 0)
            .allowsHitTesting(controlsVisible || tour != nil)
            .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        }
    }

    /// iPhone Duo half-folded (or any device reporting an active division region).
    @ViewBuilder
    private func splitLayout(fold: CGRect, size: CGSize) -> some View {
        if fold.width >= fold.height {
            // Horizontal fold, like a small laptop: text on the upright half, controls on the bottom half.
            VStack(spacing: 0) {
                stage.frame(height: max(0, fold.minY))
                Color.black.frame(height: fold.height)
                ControlDeck(showSettings: $showSettings, onClose: close)
                    .padding(EdgeInsets(top: 0, leading: insets.leading, bottom: insets.bottom, trailing: insets.trailing))
                    .frame(maxHeight: .infinity)
            }
        } else {
            // Vertical fold, like a book: text on one page, controls on the other.
            HStack(spacing: 0) {
                stage.frame(width: max(0, fold.minX))
                Color.black.frame(width: fold.width)
                ControlDeck(showSettings: $showSettings, onClose: close)
                    .padding(EdgeInsets(top: insets.top, leading: 0, bottom: insets.bottom, trailing: insets.trailing))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Pieces

    private var stage: some View {
        let cameraOn = model.settings.showCamera && model.camera.isOn
        return ZStack {
            if cameraOn {
                CameraPreviewUI(session: model.camera.session, device: model.camera.selectedDevice)
            }
            PrompterCanvasRepresentable(engine: model.engine, transparentBackground: cameraOn,
                                        settingsStamp: model.settings)
            if let n = model.engine.countdownValue {
                Text("\(n)")
                    .font(.system(size: 140, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(radius: 10)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: n)
                    .accessibilityLabel("Starting in \(n)")
            }
            if let t = model.toast {
                Text(t)
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.colorScheme, .dark)
            }
            recordingBadge
        }
        .clipped()
        .contentShape(Rectangle())
        .gesture(scrollGesture)
        .simultaneousGesture(pinchGesture)
        .tourAnchor(.stage)
        .onTapGesture(count: 2) { model.engine.toggle() }
        .onTapGesture {
            if !controlsVisible { showControls(thenHide: true) }
            else if model.engine.isPlaying { hideNow() }
        }
        .accessibilityAddTraits(.allowsDirectInteraction)
        .accessibilityHint("Double-tap to play or pause. Drag to scroll.")
    }

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark").font(.headline).frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close prompter")
            Spacer()
            Text(model.prompterScript?.displayTitle ?? "")
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.headline).frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Settings")
            .tourAnchor(.settings)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var recordingBadge: some View {
        if model.camera.isRecording, let started = model.camera.recordingStarted {
            VStack {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let secs = Int(ctx.date.timeIntervalSince(started))
                    Label(String(format: "REC %d:%02d", secs / 60, secs % 60), systemImage: "record.circle.fill")
                        .font(.callout.monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.red.opacity(0.85), in: Capsule())
                }
                Spacer()
            }
            // Below the top bar (40 pt buttons) and the Dynamic Island / notch.
            .padding(.top, insets.top + 48)
            .allowsHitTesting(false)
        }
    }

    // MARK: Gestures

    private var scrollGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                let dy = v.translation.height - dragLast
                dragLast = v.translation.height
                let flip: CGFloat = model.settings.mirrorV ? -1 : 1
                model.engine.move(by: -dy * flip)
            }
            .onEnded { _ in
                dragLast = 0
                drags += 1
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if pinchBase == nil { pinchBase = model.settings.fontSize }
                let r = PrompterSettings.fontRange
                model.settings.fontSize = min(max((pinchBase ?? 64) * v.magnification, r.lowerBound), r.upperBound).rounded()
            }
            .onEnded { _ in
                pinchBase = nil
                model.flash("Text size \(Int(model.settings.fontSize))")
            }
    }

    // MARK: Controls visibility

    private func showControls(thenHide: Bool = false) {
        hideTask?.cancel()
        controlsVisible = true
        if thenHide { scheduleHide() }
    }

    private func hideNow() {
        hideTask?.cancel()
        controlsVisible = false
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard model.engine.isPlaying else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled && model.engine.isPlaying && !showSettings && tour == nil { controlsVisible = false }
        }
    }

    // MARK: Tour

    private var signals: TourSignals {
        TourSignals(busy: model.engine.isBusy, speed: model.settings.speed, drags: drags,
                    voiceMode: model.settings.mode == .voice, language: model.settings.voiceLocale,
                    cameraOn: model.settings.showCamera, settingsOpen: showSettings,
                    settingsClosed: settingsClosedCount)
    }

    private func startTour() {
        model.tourRequested = false
        beforeTour = beforeTour ?? (model.settings.mode, model.settings.showCamera, model.settings.speed)
        // Start from a known state so every step has something to do.
        model.engine.restart()
        model.settings.mode = .scroll
        model.settings.showCamera = false
        if model.settings.speed > PrompterSettings.speedRange.upperBound - 2 { model.settings.speed = 4 }
        let t = TourController(hasSecondLanguage: model.secondVoiceLanguage != nil)
        t.begin(with: signals)
        tour = t
        #if DEBUG
        // Screenshot hook: -cueTourStep N jumps ahead N steps.
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-cueTourStep"), i + 1 < a.count, let n = Int(a[i + 1]) {
            for _ in 0..<n { t.advance() }
            if t.step == .language || t.step == .done { model.settings.mode = .voice }
        }
        #endif
        showControls()
    }

    private func endTour() {
        tour = nil
        model.hasOnboarded = true
        model.engine.stop()
        model.engine.restart()
        // Leave things as they were before the tour (it switched to Voice and turned the camera on).
        if let b = beforeTour {
            model.settings.mode = b.mode
            model.settings.showCamera = b.camera
            model.settings.speed = b.speed
        }
        beforeTour = nil
    }

    private func close() {
        if tour != nil { endTour() }
        model.engine.stop()
        dismiss()
    }
}

/// Finds the fold on devices that report one (iPhone Duo, iOS 27.1+).
enum FoldLayout {
    static func region(in proxy: GeometryProxy, mode: DuoSplit) -> CGRect? {
        guard mode != .never else { return nil }
        if #available(iOS 27.1, *) {
            let regions = proxy.reservedRegions(kind: .division, options: mode == .always ? [.includeInactive] : [])
            if let r = regions.first(where: { mode == .always || $0.isActive }) {
                let f = r.frame
                // Ignore a division that would leave either side unusably small.
                let size = proxy.size
                let horizontal = f.width >= f.height
                let first = horizontal ? f.minY : f.minX
                let second = horizontal ? size.height - f.maxY : size.width - f.maxX
                guard first > 120, second > 120 else { return nil }
                return f
            }
        }
        return nil
    }
}
