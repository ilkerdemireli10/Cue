import SwiftUI
import UIKit

@main
struct CueMobileApp: App {
    @State private var model: AppModel
    @State private var hub: PhoneRemoteHub

    init() {
        let m = AppModel()
        // On iPhone, open on the script list rather than inside the first script.
        if UIDevice.current.userInterfaceIdiom == .phone { m.selection = nil }
        _model = State(initialValue: m)
        _hub = State(initialValue: PhoneRemoteHub(model: m))
    }

    var body: some Scene {
        WindowGroup {
            LibraryScreen()
                .environment(model)
                .environment(hub)
                .tint(.orange)
        }
    }
}
