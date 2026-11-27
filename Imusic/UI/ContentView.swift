import SwiftUI

struct ContentView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlaybackController
    @EnvironmentObject var monitor: AudioRouteMonitor

    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Library", systemImage: "music.note.list") }
                .tag(0)
            PlayerView(onShowDSP: { tab = 2 })
                .tabItem { Label("Player", systemImage: "play.circle") }
                .tag(1)
            DSPView()
                .tabItem { Label("DSP", systemImage: "slider.horizontal.3") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(3)
        }
        .accentColor(Theme.orange)
        .safeAreaInset(edge: .bottom) {
            if tab != 1 { MiniPlayerView(onOpen: { tab = 1 }) }
        }
    }
}
