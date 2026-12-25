import Foundation
import MultipeerConnectivity
import Observation
import os

private let peerLog = Logger(subsystem: "com.demireli.cue", category: "remote")

/// Local-network link between Cue on a Mac (host, being controlled) and Cue on an iPhone (controller).
/// Messages are small JSON blobs: RemoteMessage from controller to host, RemoteState back.
@MainActor
@Observable
final class PeerLink: NSObject {
    enum Role { case host, controller }
    static let serviceType = "cue-remote"

    let role: Role
    private(set) var connectedName: String?
    private(set) var nearbyHosts: [MCPeerID] = []
    private(set) var isRunning = false
    private(set) var lastState: RemoteState?

    @ObservationIgnored var onCommand: ((RemoteMessage) -> Void)?
    @ObservationIgnored var onState: ((RemoteState) -> Void)?
    /// Host only: decide whether a controller may connect. Gets the peer's name and its pairing
    /// token (a random id the phone keeps), answers asynchronously. Default: refuse.
    @ObservationIgnored var approve: ((_ peerName: String, _ token: String, _ decide: @escaping (Bool) -> Void) -> Void)?
    /// Controller only: random id that lets a Mac remember "this phone is allowed".
    @ObservationIgnored var pairingToken: String = ""

    /// Messages are tiny JSON; anything bigger is dropped.
    private static let maxMessageBytes = 4096

    @ObservationIgnored private let me: MCPeerID
    @ObservationIgnored private var session: MCSession
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?

    init(role: Role, displayName: String) {
        self.role = role
        me = MCPeerID(displayName: String(displayName.prefix(60)))
        session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    var isConnected: Bool { connectedName != nil }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        switch role {
        case .host:
            let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["app": "cue"], serviceType: Self.serviceType)
            a.delegate = self
            a.startAdvertisingPeer()
            advertiser = a
        case .controller:
            let b = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
            b.delegate = self
            b.startBrowsingForPeers()
            browser = b
        }
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        session.disconnect()
        connectedName = nil
        nearbyHosts = []
        isRunning = false
    }

    /// Controller: ask a nearby Mac to accept us.
    func connect(to peer: MCPeerID) {
        browser?.invitePeer(peer, to: session, withContext: Data(pairingToken.utf8), timeout: 60)
    }

    func disconnect() {
        session.disconnect()
        connectedName = nil
        lastState = nil
    }

    func send(_ message: RemoteMessage) {
        guard role == .controller else { return }
        send(data: RemoteCodec.encode(message))
    }

    func send(_ state: RemoteState) {
        guard role == .host, !session.connectedPeers.isEmpty else { return }
        send(data: RemoteCodec.encode(state))
    }

    private func send(data: Data?) {
        guard let data, !session.connectedPeers.isEmpty else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    fileprivate func received(_ data: Data) {
        guard data.count <= Self.maxMessageBytes else { return }
        switch role {
        case .host:
            if let m = RemoteCodec.decode(RemoteMessage.self, data) { onCommand?(m) }
        case .controller:
            if let s = RemoteCodec.decode(RemoteState.self, data) {
                lastState = s
                onState?(s)
            }
        }
    }

    @ObservationIgnored private var approvalPending = false
    @ObservationIgnored private var deniedUntil: [String: Date] = [:]

    /// Host: one controller at a time, only with the owner's approval, one prompt at a time,
    /// and a device that was just refused is ignored for a while so it can't flood the Mac with prompts.
    fileprivate func invited(name: String, token: String, reply: @escaping (Bool, MCSession?) -> Void) {
        let key = token.isEmpty ? name : token
        guard role == .host, session.connectedPeers.isEmpty, !approvalPending, let approve,
              (deniedUntil[key] ?? .distantPast) < Date() else {
            reply(false, nil)
            return
        }
        approvalPending = true
        approve(name, token) { [weak self] allowed in
            guard let self else { reply(false, nil); return }
            self.approvalPending = false
            if !allowed { self.deniedUntil[key] = Date().addingTimeInterval(30) }
            // Someone else may have connected while the prompt was up.
            let ok = allowed && self.session.connectedPeers.isEmpty
            reply(ok, ok ? self.session : nil)
        }
    }

    fileprivate func peersChanged() {
        connectedName = session.connectedPeers.first?.displayName
        if connectedName == nil { lastState = nil }
    }

    fileprivate func found(_ peer: MCPeerID) {
        if !nearbyHosts.contains(peer) { nearbyHosts.append(peer) }
    }

    fileprivate func lost(_ peer: MCPeerID) {
        nearbyHosts.removeAll { $0 == peer }
    }
}

extension PeerLink: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        peerLog.info("peer \(peerID.displayName, privacy: .public) state \(state.rawValue)")
        Task { @MainActor in self.peersChanged() }
    }
    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in self.received(data) }
    }
    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension PeerLink: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let name = peerID.displayName
        let token = context.flatMap { String(data: $0.prefix(64), encoding: .utf8) } ?? ""
        // MultipeerConnectivity calls this on its own queue, not the main thread.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.invited(name: name, token: token, reply: invitationHandler) }
        }
    }
}

extension PeerLink: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in self.found(peerID) }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in self.lost(peerID) }
    }
}
