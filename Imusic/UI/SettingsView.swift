import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlaybackController
    @EnvironmentObject var monitor: AudioRouteMonitor

    @State private var pickerMode: PickerMode?
    @State private var alertMessage: String?
    @State private var speed: Float = 1.0
    @State private var shareItem: ShareItem?

    struct ShareItem: Identifiable { let id = UUID(); let url: URL }

    var body: some View {
        NavigationView {
            List {
                Section(header: SectionTitle(text: "Library import")) {
                    Picker("Mode", selection: Binding(
                        get: { library.settings.importMode },
                        set: { value in library.updateSettings { $0.importMode = value } }
                    )) {
                        Text("Copy").tag("copy")
                        Text("Link in place").tag("link")
                    }
                    .pickerStyle(.segmented)

                    Text(library.settings.importMode == "copy"
                         ? "Files are copied into Imusic. Safe, but uses extra storage."
                         : "Files stay in the VLC folder. No duplicate storage; re-link if files move.")
                        .font(.caption).foregroundColor(Theme.inactive)

                    Button(action: { pickerMode = .audio }) {
                        Label("Import from Files (VLC folder)", systemImage: "folder.badge.plus")
                    }
                    Button(action: { pickerMode = .folder }) {
                        Label("Re-link VLC folder (one tap)", systemImage: "link.circle")
                    }
                    Button(action: {
                        Task {
                            let summary = await library.scanImusicFolder()
                            alertMessage = "Imusic folder scan — added: \(summary.added), skipped: \(summary.skipped)"
                        }
                    }) {
                        Label("Scan Imusic folder", systemImage: "arrow.triangle.2.circlepath")
                    }
                    if let bookmark = library.settings.lastFolderBookmark, !bookmark.isEmpty {
                        Text("Last folder remembered").font(.caption).foregroundColor(Theme.orange)
                    }
                }

                Section(header: SectionTitle(text: "Playback")) {
                    HStack {
                        Text("Speed").foregroundColor(Theme.text)
                        Spacer()
                        Text(String(format: "%.2fx", speed)).foregroundColor(Theme.orange).font(.caption)
                    }
                    OrangeSlider(value: Binding(get: { speed }, set: { speed = $0 }), range: 0.5...2.0)
                        .onChange(of: speed) { player.setSpeed($0) }
                    Text("All EQ, filter, echo, reverb, ReplayGain and limiter controls live in the DSP tab.")
                        .font(.caption2).foregroundColor(Theme.inactive)
                }

                Section(header: SectionTitle(text: "ReplayGain")) {
                    Button(action: { library.scanAllReplayGain() }) {
                        Label("Scan missing ReplayGain tags", systemImage: "waveform")
                    }
                    Text("Mode, target LUFS and limiter are in DSP → Dynamics.")
                        .font(.caption2).foregroundColor(Theme.inactive)
                }

                Section(header: SectionTitle(text: "Backup")) {
                    Button(action: {
                        guard let data = library.exportBackup() else { return }
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent("imusic-backup-\(Int(Date().timeIntervalSince1970)).json")
                        try? data.write(to: url)
                        shareItem = ShareItem(url: url)
                    }) {
                        Label("Export settings + presets (JSON)", systemImage: "square.and.arrow.up")
                    }
                    Button(action: { pickerMode = .json }) {
                        Label("Import settings + presets (JSON)", systemImage: "square.and.arrow.down")
                    }
                }

                Section(header: SectionTitle(text: "Output")) {
                    OutputInfoView()
                        .environmentObject(monitor)
                        .listRowBackground(Color.black)
                }

                Section(header: SectionTitle(text: "Library")) {
                    statRow("Tracks", "\(library.tracks.count)")
                    statRow("DSP presets", "\(library.dspPresets.count)")
                }

                Section(header: SectionTitle(text: "About")) {
                    Text("Imusic 1.0 — offline player for m4a, ALAC, FLAC, MP3, WAV and AIFF. Pitch black, KTM orange. No crossfade, no network, no visualizer.")
                        .font(.caption).foregroundColor(Theme.inactive)
                    Text("Installed with TrollStore. Do not update iOS past 16.6.1 or the app may stop working.")
                        .font(.caption).foregroundColor(Theme.inactive)
                }
            }
            .listStyle(.insetGrouped)
            .background(Theme.background)
            .navigationTitle("Settings")
        }
        .navigationViewStyle(.stack)
        .sheet(item: $pickerMode) { mode in
            DocumentPicker(mode: mode) { urls in
                handlePick(mode: mode, urls: urls)
                pickerMode = nil
            }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .alert("Imusic", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(alertMessage ?? "") }
        .onAppear { speed = player.speed }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(Theme.text)
            Spacer()
            Text(value).foregroundColor(Theme.orange)
        }
    }

    private func handlePick(mode: PickerMode, urls: [URL]) {
        switch mode {
        case .audio:
            Task {
                let summary = await library.importFiles(urls, mode: library.settings.importMode == "link" ? .link : .copy)
                alertMessage = "Added: \(summary.added)  Skipped: \(summary.skipped)  Failed: \(summary.failed.count)"
            }
        case .folder:
            guard let folder = urls.first else { return }
            library.relinkFolder(with: folder, mode: library.settings.importMode == "link" ? .link : .copy)
            alertMessage = "Folder re-linked"
        case .json:
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                library.importBackup(data)
                player.applyAudioSettings()
                alertMessage = "Backup imported"
            } else {
                alertMessage = "Could not read backup"
            }
        }
    }
}

extension PickerMode: Identifiable {
    var id: Int {
        switch self {
        case .audio: return 0
        case .folder: return 1
        case .json: return 2
        }
    }
}
