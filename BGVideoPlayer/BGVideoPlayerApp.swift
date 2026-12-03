import SwiftUI

@main
struct BGVideoPlayerApp: App {
    @StateObject private var playerManager = PlayerManager()
    @StateObject private var library = PhotosLibrary()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(playerManager)
                .environmentObject(library)
        }
    }
}
