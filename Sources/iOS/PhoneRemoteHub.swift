import Foundation
import Observation
import UIKit
import WatchConnectivity

/// The iPhone's remote-control switchboard.
/// - Apple Watch → iPhone over WatchConnectivity.
/// - iPhone → Mac over the local network (PeerLink), when you choose to control a Mac.
/// Watch commands go to whichever prompter is active: the Mac if connected, otherwise this iPhone.
@MainActor
@Observable
final class PhoneRemoteHub: NSObject {
    let macLink: PeerLink
    private(set) var watchReachable = false
    private(set) var watchPaired = false

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSentToWatch: RemoteState?
    @ObservationIgnored private var session: WCSession?

    init(model: AppModel) {
        self.model = model
        macLink = PeerLink(role: .controller, displayName: UIDevice.current.name)
        super.init()
        // A random id the Mac remembers once you allow this phone (never the device's real identifier).
        let key = "remotePairingToken"
        if let t = UserDefaults.standard.string(forKey: key) {
            macLink.pairingToken = t
        } else {
            let t = UUID().uuidString
            UserDefaults.standard.set(t, forKey: key)
            macLink.pairingToken = t
        }
        macLink.onState = { [weak self] state in self?.pushToWatch(state, force: false) }
        if WCSession.isSupported() {
            let s = WCSession.default
            s.delegate = self
            s.activate()
            session = s
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-cueConnectMac") { debugConnectToMac() }
        #endif
    }

    #if DEBUG
    /// Simulator test hook: find the first Mac, connect, then ask it to start prompting.
    private func debugConnectToMac() {
        macLink.start()
        Task {
            for _ in 0..<40 where macLink.nearbyHosts.isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
            guard let host = macLink.nearbyHosts.first else { return }
            macLink.connect(to: host)
            for _ in 0..<40 where !macLink.isConnected { try? await Task.sleep(for: .milliseconds(500)) }
            try? await Task.sleep(for: .seconds(1))
            handle(RemoteMessage(command: .start))
        }
    }
    #endif

    var controllingMac: Bool { macLink.isConnected }

    /// What a remote should show right now.
    var currentState: RemoteState {
        if controllingMac {
            return macLink.lastState ?? RemoteState(deviceName: macLink.connectedName ?? "Mac")
        }
        return model?.remoteState(deviceName: UIDevice.current.model) ?? RemoteState()
    }

    /// Applies a command from the watch (or this phone's Mac-remote screen).
    func handle(_ m: RemoteMessage) {
        if controllingMac {
            macLink.send(m)
        } else {
            model?.perform(m)
        }
        pushToWatch(currentState, force: true)
    }

    private func tick() {
        pushToWatch(currentState, force: false)
    }

    private func pushToWatch(_ state: RemoteState, force: Bool) {
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        guard force || state != lastSentToWatch else { return }
        lastSentToWatch = state
        guard let data = RemoteCodec.encode(state) else { return }
        if session.isReachable {
            session.sendMessage(["state": data], replyHandler: nil, errorHandler: nil)
        } else {
            try? session.updateApplicationContext(["state": data])
        }
    }

    fileprivate func refreshWatchStatus() {
        guard let session else { return }
        watchReachable = session.isReachable
        watchPaired = session.isPaired
        lastSentToWatch = nil
        tick()
    }
}

extension PhoneRemoteHub: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.refreshWatchStatus() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshWatchStatus() }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshWatchStatus() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let msg = RemoteCodec.decode(RemoteMessage.self, message["cmd"] as? Data)
        Task { @MainActor in if let msg { self.handle(msg) } else { self.refreshWatchStatus() } }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let msg = RemoteCodec.decode(RemoteMessage.self, message["cmd"] as? Data)
        // WatchConnectivity calls this on a background queue: hop to the main actor.
        Task { @MainActor in
            if let msg { self.handle(msg) }
            replyHandler(["state": RemoteCodec.encode(self.currentState) ?? Data()])
        }
    }
}
