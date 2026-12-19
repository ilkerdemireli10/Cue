import AVFoundation
import Observation
#if os(macOS)
import AppKit
#else
import Photos
import UIKit
#endif

/// Camera preview + movie recording, with no watermark.
/// Mac: files go to ~/Movies/Cue. iPhone/iPad: files go to Files › Cue › Recordings and are copied to Photos.
@MainActor
@Observable
final class CameraRecorder: NSObject {
    enum State: Equatable { case off, starting, ready, recording, failed(String) }

    private(set) var state: State = .off
    private(set) var recordingStarted: Date?
    private(set) var lastSavedURL: URL?
    private(set) var lastSaveMessage: String?
    var cameras: [AVCaptureDevice] = []
    var selectedCameraID: String?

    @ObservationIgnored nonisolated let session = AVCaptureSession()
    @ObservationIgnored nonisolated private let output = AVCaptureMovieFileOutput()
    // Only touched on `queue`.
    @ObservationIgnored nonisolated(unsafe) private var videoInput: AVCaptureDeviceInput?
    @ObservationIgnored nonisolated(unsafe) private var audioInput: AVCaptureDeviceInput?
    @ObservationIgnored private let queue = DispatchQueue(label: "cue.camera")
    /// Bumped by every start/stop so late work from an older one is ignored.
    @ObservationIgnored private var sessionGen = 0
    #if os(iOS)
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    #endif

    var isOn: Bool { state == .ready || state == .recording || state == .starting }
    var isRecording: Bool { state == .recording }
    var selectedDevice: AVCaptureDevice? { selectedCameraID.flatMap { AVCaptureDevice(uniqueID: $0) } }

    override init() {
        super.init()
        #if os(iOS)
        // The app owns the audio session so voice scroll and recording can share the mic.
        session.automaticallyConfiguresApplicationAudioSession = false
        #endif
    }

    func refreshCameras() {
        #if os(macOS)
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
        #else
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTrueDepthCamera, .external]
        #endif
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
        cameras = discovery.devices
        if selectedCameraID == nil || !cameras.contains(where: { $0.uniqueID == selectedCameraID }) {
            #if os(macOS)
            let preferred = cameras.first { $0.deviceType == .builtInWideAngleCamera }
            #else
            let preferred = cameras.first { $0.position == .front && $0.deviceType == .builtInWideAngleCamera }
                ?? cameras.first { $0.position == .front }
            #endif
            selectedCameraID = (preferred ?? cameras.first)?.uniqueID
        }
    }

    func start() {
        guard state == .off || isFailed else { return }
        state = .starting
        sessionGen += 1
        let gen = sessionGen
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                state = .failed(String(localized: "Camera access is off for Cue. Turn it on in \(Self.privacyPath(String(localized: "Camera")))."))
                return
            }
            let micOK = await AVCaptureDevice.requestAccess(for: .audio)
            guard gen == sessionGen else { return }   // turned off while the permission prompt was up
            refreshCameras()
            guard let device = selectedDevice else {
                state = .failed(String(localized: "No camera found."))
                return
            }
            #if os(iOS)
            AudioSessionManager.activate()
            #endif
            let result: Result<Void, Error> = await withCheckedContinuation { c in
                queue.async {
                    do {
                        try self.configureOnQueue(video: device, withAudio: micOK)
                        self.session.startRunning()
                        c.resume(returning: .success(()))
                    } catch {
                        c.resume(returning: .failure(error))
                    }
                }
            }
            guard gen == sessionGen, state == .starting else {
                // Stopped while starting: don't leave the camera light on.
                let session = self.session
                queue.async { if session.isRunning { session.stopRunning() } }
                return
            }
            switch result {
            case .failure(let error):
                state = .failed(String(localized: "Couldn't start the camera: \(error.localizedDescription)"))
            case .success:
                state = session.isRunning ? .ready : .failed(String(localized: "The camera didn't start."))
            }
        }
    }

    func switchCamera(to id: String) {
        selectedCameraID = id
        guard isOn, !isRecording, let device = AVCaptureDevice(uniqueID: id) else { return }
        queue.async { try? self.configureOnQueue(video: device, withAudio: true) }
    }

    #if os(iOS)
    /// Flip between front and back cameras.
    func flipCamera() {
        refreshCameras()
        let current = selectedDevice?.position ?? .front
        let want: AVCaptureDevice.Position = current == .front ? .back : .front
        if let d = cameras.first(where: { $0.position == want && $0.deviceType == .builtInWideAngleCamera })
            ?? cameras.first(where: { $0.position == want }) {
            switchCamera(to: d.uniqueID)
        }
    }
    #endif

    private var isFailed: Bool { if case .failed = state { return true } else { return false } }

    /// Runs on `queue` only. Session inputs/outputs are touched nowhere else.
    nonisolated private func configureOnQueue(video device: AVCaptureDevice, withAudio: Bool) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        if let v = videoInput { session.removeInput(v); videoInput = nil }
        let vIn = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(vIn) else { throw CocoaError(.featureUnsupported) }
        session.addInput(vIn)
        videoInput = vIn
        if withAudio, audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
           let aIn = try? AVCaptureDeviceInput(device: mic), session.canAddInput(aIn) {
            session.addInput(aIn)
            audioInput = aIn
        }
        if !session.outputs.contains(output), session.canAddOutput(output) {
            session.addOutput(output)
        }
    }

    func stop() {
        guard state != .off else { return }
        if isRecording { output.stopRecording() }
        state = .off
        sessionGen += 1
        let gen = sessionGen
        // Let SwiftUI remove the preview (which detaches its layer) before stopping the session:
        // releasing an attached preview layer while the session stops deadlocks inside AVFoundation.
        let session = self.session
        let queue = self.queue
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            // Turned back on within the delay: leave the new session running.
            guard let self, self.sessionGen == gen else { return }
            queue.async { session.stopRunning() }
        }
    }

    func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    func startRecording() {
        guard state == .ready else { return }
        let url: URL
        do { url = try Self.newMovieURL() } catch {
            state = .failed(String(localized: "Couldn't create the recordings folder: \(error.localizedDescription)"))
            return
        }
        if let conn = output.connection(with: .video) {
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = false          // save the true image, not a mirror image
            }
            #if os(iOS)
            if let device = selectedDevice {
                let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
                rotation = coordinator
                let angle = coordinator.videoRotationAngleForHorizonLevelCapture
                if conn.isVideoRotationAngleSupported(angle) { conn.videoRotationAngle = angle }
            }
            #endif
        }
        lastSaveMessage = nil
        output.startRecording(to: url, recordingDelegate: self)
        recordingStarted = Date()
        state = .recording
    }

    func stopRecording() {
        guard isRecording else { return }
        output.stopRecording()
    }

    #if os(macOS)
    func revealLastRecording() {
        if let url = lastSavedURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        else if let dir = try? Self.recordingsFolder() { NSWorkspace.shared.open(dir) }
    }
    #endif

    static func recordingsFolder() throws -> URL {
        #if os(macOS)
        // In the sandbox this resolves to the real ~/Movies thanks to the movies entitlement.
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first!
        let real = URL(fileURLWithPath: NSHomeDirectory().components(separatedBy: "/Library/Containers").first ?? NSHomeDirectory())
            .appendingPathComponent("Movies")
        let base = FileManager.default.fileExists(atPath: real.path) ? real : movies
        let dir = base.appendingPathComponent("Cue", isDirectory: true)
        #else
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Recordings", isDirectory: true)
        #endif
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func newMovieURL() throws -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return try recordingsFolder().appendingPathComponent("Cue \(f.string(from: Date())).mov")
    }

    static func privacyPath(_ item: String) -> String {
        #if os(macOS)
        String(localized: "System Settings › Privacy & Security › \(item)")
        #else
        String(localized: "Settings › Apps › Cue")
        #endif
    }

    fileprivate func finished(url: URL, error: Error?) {
        recordingStarted = nil
        let ok = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false)
        if ok { lastSavedURL = url }
        if state == .recording { state = ok ? .ready : .failed(String(localized: "Recording failed: \(error?.localizedDescription ?? "")")) }
        #if os(iOS)
        if ok { saveToPhotos(url) }
        #else
        if ok { lastSaveMessage = String(localized: "Saved to Movies › Cue") }
        #endif
    }

    #if os(iOS)
    private func saveToPhotos(_ url: URL) {
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                lastSaveMessage = String(localized: "Saved in Files › Cue › Recordings (Photos access is off)")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                lastSaveMessage = String(localized: "Saved to Photos")
            } catch {
                lastSaveMessage = String(localized: "Saved in Files › Cue › Recordings")
            }
        }
    }
    #endif
}

extension CameraRecorder: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                                from connections: [AVCaptureConnection], error: Error?) {
        let err = error
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.finished(url: outputFileURL, error: err) }
        }
    }
}

#if os(iOS)
/// One audio session shared by the camera (recording) and voice scroll (listening).
enum AudioSessionManager {
    static func activate() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .videoRecording,
                           options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers])
        try? s.setActive(true)
    }
}
#endif
