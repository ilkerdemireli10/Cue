import AppKit
import Observation

/// Makes this Mac controllable from Cue on an iPhone (and through it, an Apple Watch).
@MainActor
@Observable
final class RemoteHost {
    let link: PeerLink
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSent: RemoteState?

    /// Off by default: the Mac is only discoverable when the owner turns remote control on.
    var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "remoteEnabled")
            enabled ? start() : stop()
        }
    }

    init(model: AppModel) {
        self.model = model
        enabled = UserDefaults.standard.bool(forKey: "remoteEnabled")
        link = PeerLink(role: .host, displayName: Host.current().localizedName ?? "Mac")
        link.onCommand = { [weak self] m in
            self?.model?.perform(m)
            self?.push(force: true)
        }
        link.approve = { [weak self] name, token, decide in self?.ask(name: name, token: token, decide: decide) }
        if enabled { start() }
    }

    var controllerName: String? { link.connectedName }

    // MARK: Approval

    private var approvedTokens: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "remoteApproved") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "remoteApproved") }
    }

    /// Previously allowed phones reconnect silently; a new one needs an explicit Allow.
    private func ask(name: String, token: String, decide: @escaping (Bool) -> Void) {
        if token.count >= 16, approvedTokens.contains(token) { decide(true); return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Let “\(name)” control Cue?")
        alert.informativeText = String(localized: "It can play, pause and change your prompter, and start a recording when the camera is on.")
        alert.addButton(withTitle: String(localized: "Allow"))
        alert.addButton(withTitle: String(localized: "Don’t Allow"))
        let allowed = alert.runModal() == .alertFirstButtonReturn
        if allowed && token.count >= 16 { approvedTokens.insert(token) }
        decide(allowed)
    }

    /// Forget every phone allowed so far (they'll be asked again).
    func forgetApprovedDevices() {
        approvedTokens = []
        link.disconnect()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        link.stop()
    }

    func start() {
        guard enabled else { return }
        link.start()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.push(force: false) }
        }
    }

    private func push(force: Bool) {
        guard link.isConnected, let model else { return }
        let state = model.remoteState(deviceName: Host.current().localizedName ?? "Mac")
        guard force || state != lastSent else { return }
        lastSent = state
        link.send(state)
    }
}
