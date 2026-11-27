import SwiftUI

@main
struct ImusicApp: App {
    @StateObject private var library = LibraryStore.shared
    @StateObject private var player = PlaybackController.shared
    @StateObject private var monitor = AudioRouteMonitor.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(monitor)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if url.host == "toggle" { player.togglePlayPause() }
                }
        }
    }
}
