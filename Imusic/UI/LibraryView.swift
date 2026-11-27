import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlaybackController

    @State private var tab = 0
    @State private var search = ""
    @State private var showPicker = false
    @State private var alertMessage: String?
    @State private var showNewPlaylist = false
    @State private var playlistName = ""

    private let tabs = ["Songs", "Albums", "Artists", "Genres", "Folders", "Playlists"]

    private var filtered: [Track] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return library.tracks }
        return library.tracks.filter {
            $0.displayTitle.lowercased().contains(query)
                || $0.artist.lowercased().contains(query)
                || $0.album.lowercased().contains(query)
                || $0.genre.lowercased().contains(query)
                || $0.relativePath.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Browse", selection: $tab) {
                    ForEach(0..<tabs.count, id: \.self) { Text(tabs[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                if tab == 5 {
                    playlistList
                } else {
                    trackList
                }
            }
            .background(Theme.background)
            .navigationTitle("Imusic")
            .navigationBarItems(trailing: HStack(spacing: 16) {
                Button(action: { showNewPlaylist = true }) {
                    Image(systemName: "plus").foregroundColor(Theme.orange)
                }
                Button(action: { showPicker = true }) {
                    Image(systemName: "square.and.arrow.down").foregroundColor(Theme.orange)
                }
            })
            .searchable(text: $search, prompt: "Search library")
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showPicker) {
            DocumentPicker { urls in
                Task {
                    let summary = await library.importFiles(urls, mode: library.settings.importMode == "link" ? .link : .copy)
                    alertMessage = "Added: \(summary.added)  Skipped: \(summary.skipped)  Failed: \(summary.failed.count)"
                }
            }
        }
        .alert("Import finished", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .alert("New playlist", isPresented: $showNewPlaylist) {
            TextField("Playlist name", text: $playlistName)
            Button("Create") {
                if !playlistName.isEmpty { library.createPlaylist(name: playlistName) }
                playlistName = ""
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Lists

    private var trackList: some View {
        List {
            if tab == 0 {
                ForEach(filtered) { track in TrackRow(track: track) }
            } else {
                ForEach(groups()) { group in
                    let title = group.title
                    let tracks = group.tracks
                    Section(header: Text(title).foregroundColor(Theme.orange)) {
                        Button(action: { player.playAll(tracks) }) {
                            HStack(spacing: 12) {
                                ArtworkView(path: tracks.first?.artworkPath, cornerRadius: 6)
                                    .frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(title).foregroundColor(Theme.text).lineLimit(1)
                                    Text("\(tracks.count) track\(tracks.count == 1 ? "" : "s")")
                                        .font(.caption).foregroundColor(Theme.inactive)
                                }
                                Spacer()
                                Image(systemName: "play.circle").foregroundColor(Theme.orange)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private var playlistList: some View {
        List {
            ForEach(library.playlists) { playlist in
                HStack {
                    Button(action: {
                        let tracks = library.tracks.filter { playlist.ids.contains($0.id ?? -1) }
                        player.playAll(tracks)
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "music.note.list")
                                .foregroundColor(Theme.orange)
                                .frame(width: 32)
                            VStack(alignment: .leading) {
                                Text(playlist.name).foregroundColor(Theme.text)
                                Text("\(playlist.ids.count) tracks").font(.caption).foregroundColor(Theme.inactive)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button(action: { library.removePlaylist(playlist) }) {
                        Image(systemName: "trash").foregroundColor(Theme.inactive)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
    }

    private struct TrackGroup: Identifiable {
        let id: String
        let title: String
        let tracks: [Track]
    }

    private func groups() -> [TrackGroup] {
        let key: (Track) -> String
        switch tab {
        case 1: key = { $0.album.isEmpty ? "Unknown Album" : $0.album }
        case 2: key = { $0.albumArtist.isEmpty ? "Unknown Artist" : $0.albumArtist }
        case 3: key = { $0.genre.isEmpty ? "Uncategorised" : $0.genre }
        case 4: key = { (($0.relativePath as NSString).deletingLastPathComponent as NSString).lastPathComponent }
        default: key = { $0.displayTitle }
        }
        var result: [String: [Track]] = [:]
        for track in filtered { result[key(track), default: []].append(track) }
        return result.keys.sorted().map { TrackGroup(id: $0, title: $0, tracks: result[$0]!) }
    }
}

struct TrackRow: View {
    let track: Track
    @EnvironmentObject var player: PlaybackController

    var body: some View {
        HStack(spacing: 12) {
            Button(action: { player.play(track: track, from: player.queue.isEmpty ? [track] : player.queue) }) {
                ArtworkView(path: track.artworkPath, cornerRadius: 6)
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(track.displayTitle)
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(track.artist).font(.caption).foregroundColor(Theme.inactive).lineLimit(1)
                    if !track.hiResLabel.isEmpty {
                        Text(track.hiResLabel)
                            .font(Theme.font(.mono, size: 9, weight: .bold))
                            .foregroundColor(Theme.orange)
                            .padding(.horizontal, 4)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.inactive, lineWidth: 0.5))
                    }
                }
            }
            Spacer()
            Text(Self.time(track.duration))
                .font(.caption)
                .foregroundColor(Theme.inactive)
        }
        .contentShape(Rectangle())
        .onTapGesture { player.play(track: track, from: player.queue.isEmpty ? [track] : player.queue) }
    }

    private static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "—" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
