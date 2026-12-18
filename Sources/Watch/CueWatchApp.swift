import SwiftUI

@main
struct CueWatchApp: App {
    @State private var link = WatchLink()
    var body: some Scene {
        WindowGroup {
            WatchRemoteView().environment(link)
        }
    }
}
