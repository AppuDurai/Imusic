import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject var player: PlaybackController
    var onOpen: () -> Void = {}

    var body: some View {
        Group {
            if let track = player.currentTrack {
                HStack(spacing: 10) {
                    ArtworkView(path: track.artworkPath, cornerRadius: 5)
                        .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.displayTitle).font(Theme.font(.ui, size: 13, weight: .semibold)).foregroundColor(Theme.text).lineLimit(1)
                        Text(track.artist).font(Theme.font(.ui, size: 11)).foregroundColor(Theme.inactive).lineLimit(1)
                    }
                    Spacer()
                    Button(action: { player.togglePlayPause() }) {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .foregroundColor(Theme.orange)
                    }
                    Button(action: { player.next() }) {
                        Image(systemName: "forward.fill").foregroundColor(Theme.orange)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.black)
                .overlay(Rectangle().fill(Theme.hairline).frame(height: 1), alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { onOpen() }
            }
        }
    }
}

struct PlayerView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlaybackController
    @EnvironmentObject var monitor: AudioRouteMonitor

    var onShowDSP: () -> Void = {}

    @State private var isSeeking = false
    @State private var seek: Float = 0
    @State private var showQueue = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(player.isPlaying ? Theme.orange : Theme.inactive)
                    .frame(width: 7, height: 7)
                Text("NOW PLAYING")
                    .font(Theme.font(.label, size: 11, weight: .bold))
                    .foregroundColor(Theme.inactive)
                Spacer()
                Button(action: { showQueue = true }) {
                    Image(systemName: "list.bullet").foregroundColor(Theme.orange)
                }
            }
            .padding(.horizontal)

            if let error = player.lastError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.orange)
                    Text("Audio error: \(error)")
                        .font(.caption2).foregroundColor(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(action: { player.lastError = nil }) {
                        Image(systemName: "xmark").foregroundColor(Theme.inactive)
                    }
                }
                .padding(8)
                .background(Theme.orange.opacity(0.08))
                .cornerRadius(8)
                .padding(.horizontal)
            }

            if let track = player.currentTrack {
                ArtworkView(path: track.artworkPath, cornerRadius: 14)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .padding(.horizontal, 36)

                VStack(spacing: 4) {
                    Text(track.displayTitle)
                        .font(.title3.weight(.semibold))
                        .foregroundColor(Theme.text)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundColor(Theme.inactive)
                        .lineLimit(1)
                    if !track.hiResLabel.isEmpty {
                        Text(track.hiResLabel)
                            .font(Theme.font(.mono, size: 11, weight: .bold))
                            .foregroundColor(Theme.orange)
                    }
                }

                VStack(spacing: 4) {
                    OrangeSlider(value: Binding(
                        get: { isSeeking ? seek : (player.duration > 0 ? Float(player.currentTime / player.duration) : 0) },
                        set: { seek = $0 }
                    ), onEditingChanged: { editing in
                        isSeeking = editing
                        if !editing { player.seek(to: Double(seek) * player.duration) }
                    })
                    HStack {
                        Text(PlayerView.time(player.currentTime)).foregroundColor(Theme.inactive).font(.caption)
                        Spacer()
                        Text(PlayerView.time(player.duration)).foregroundColor(Theme.inactive).font(.caption)
                    }
                }
                .padding(.horizontal)

                HStack(alignment: .center, spacing: 24) {
                    Button(action: toggleShuffle) {
                        Image(systemName: library.settings.shuffle ? "shuffle.circle.fill" : "shuffle")
                            .foregroundColor(library.settings.shuffle ? Theme.orange : Theme.inactive)
                    }
                    Button(action: { player.previous() }) {
                        Image(systemName: "backward.fill").font(.title2).foregroundColor(Theme.orange)
                    }
                    Button(action: { player.togglePlayPause() }) {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(Theme.font(.ui, size: 54))
                            .foregroundColor(Theme.orange)
                    }
                    Button(action: { player.next() }) {
                        Image(systemName: "forward.fill").font(.title2).foregroundColor(Theme.orange)
                    }
                    Button(action: cycleRepeat) {
                        Image(systemName: repeatIcon)
                            .foregroundColor(library.settings.repeatMode == "off" ? Theme.inactive : Theme.orange)
                    }
                }

                HStack(spacing: 20) {
                    Button(action: onShowDSP) {
                        Label("DSP", systemImage: "slider.horizontal.3").foregroundColor(Theme.orange)
                    }
                    Button(action: { player.lyricsVisible = true }) {
                        Label("Lyrics", systemImage: "text.bubble").foregroundColor(Theme.orange)
                    }
                    Menu(content: {
                        ForEach([SleepTimer.off, .minutes(5), .minutes(10), .minutes(30), .minutes(60), .endOfTrack], id: \.label) { option in
                            Button(action: { player.setSleepTimer(option) }) {
                                HStack {
                                    Text(option.label)
                                    if option == player.sleepTimer { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }, label: {
                        Label(player.sleepTimer.label, systemImage: "moon").foregroundColor(Theme.orange)
                    })
                }
                .font(.caption)

                ScrollView { OutputInfoView().environmentObject(monitor) }
            }
        }
        .padding(.vertical)
        .background(Theme.background)
        .sheet(isPresented: $showQueue) { QueueView().environmentObject(player) }
        .sheet(isPresented: $player.lyricsVisible) { LyricsView().environmentObject(player) }
    }

    private func toggleShuffle() {
        Haptics.changed()
        library.updateSettings { $0.shuffle.toggle() }
    }

    private func cycleRepeat() {
        Haptics.changed()
        library.updateSettings { settings in
            settings.repeatMode = settings.repeatMode == "off" ? "all" : (settings.repeatMode == "all" ? "one" : "off")
        }
    }

    private var repeatIcon: String {
        switch library.settings.repeatMode {
        case "one": return "repeat.1.circle.fill"
        case "all": return "repeat.circle.fill"
        default: return "repeat"
        }
    }

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct QueueView: View {
    @EnvironmentObject var player: PlaybackController

    private struct QueueRow: Identifiable {
        let index: Int
        let track: Track
        var id: Int { index }
    }

    private var rows: [QueueRow] {
        player.queue.indices.map { QueueRow(index: $0, track: player.queue[$0]) }
    }

    var body: some View {
        NavigationView {
            List {
                ForEach(rows) { row in
                    Button(action: {
                        player.playAll(player.queue, startingAt: row.index)
                    }) {
                        HStack {
                            Image(systemName: row.index == player.currentIndex ? "play.circle.fill" : "circle")
                                .foregroundColor(Theme.orange)
                            Text(row.track.displayTitle).foregroundColor(Theme.text).lineLimit(1)
                            Spacer()
                            Text(PlayerView.time(row.track.duration)).foregroundColor(Theme.inactive).font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Queue")
            .navigationBarItems(trailing: Button("Clear") { player.clearQueue() }.foregroundColor(Theme.orange))
        }
        .navigationViewStyle(.stack)
    }
}
