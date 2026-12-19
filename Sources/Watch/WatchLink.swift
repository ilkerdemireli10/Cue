import Foundation
import Observation
import WatchConnectivity

/// Talks to Cue on the paired iPhone, which runs the prompter (or relays to a Mac).
@MainActor
@Observable
final class WatchLink: NSObject {
    private(set) var state: RemoteState?
    private(set) var reachable = false
    private(set) var lastError: String?

    @ObservationIgnored private var session: WCSession?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
        session = s
    }

    func send(_ command: RemoteCommand, value: Double? = nil) {
        guard let session, let data = RemoteCodec.encode(RemoteMessage(command: command, value: value)) else { return }
        guard session.isReachable else {
            lastError = String(localized: "Open Cue on your iPhone")
            return
        }
        lastError = nil
        session.sendMessage(["cmd": data], replyHandler: { reply in
            let st = RemoteCodec.decode(RemoteState.self, reply["state"] as? Data)
            Task { @MainActor in if let st { self.state = st } }
        }, errorHandler: { error in
            Task { @MainActor in self.lastError = String(localized: "iPhone didn't answer") }
        })
    }

    /// Ask the phone for a fresh state (e.g. when the app comes to the front).
    func refresh() {
        guard let session, session.isReachable else { return }
        session.sendMessage(["hello": true], replyHandler: nil, errorHandler: nil)
    }

    fileprivate func apply(_ st: RemoteState) { state = st }
    fileprivate func updateReachability() {
        reachable = session?.isReachable ?? false
        if reachable { lastError = nil; refresh() }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let ctx = RemoteCodec.decode(RemoteState.self, session.receivedApplicationContext["state"] as? Data)
        Task { @MainActor in
            if let ctx { self.apply(ctx) }
            self.updateReachability()
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.updateReachability() }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let st = RemoteCodec.decode(RemoteState.self, message["state"] as? Data)
        Task { @MainActor in if let st { self.apply(st) } }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let st = RemoteCodec.decode(RemoteState.self, applicationContext["state"] as? Data)
        Task { @MainActor in if let st { self.apply(st) } }
    }
}
