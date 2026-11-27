import AVFoundation
import Combine
import Foundation
import GRDB
import UIKit

enum ImportMode: String {
    case copy
    case link
}

final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var tracks: [Track] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var presets: [EQPreset] = []
    @Published private(set) var dspPresets: [DSPPreset] = []
    @Published private(set) var dsp: DSPState = .default
    @Published private(set) var settings: AppSettings = .default
    @Published var isImporting = false
    @Published var lastSummary: ImportSummary?

    private let dbQueue: DatabaseQueue
    private let scanner = ReplayGainScanner()
    private let audioExtensions = ["flac", "m4a", "aac", "alac", "mp3", "wav", "aiff", "aif"]

    init() {
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let folder = support.appendingPathComponent("Imusic", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            dbQueue = try DatabaseQueue(path: folder.appendingPathComponent("library.sqlite").path)
            try migrate()
            try seed()
            refresh()
        } catch {
            fatalError("Database setup failed: \(error)")
        }
        createAppFolders()
    }

    // MARK: - Schema

    private func migrate() throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "tracks", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("url", .text).notNull()
                t.column("bookmark", .blob)
                t.column("storageMode", .text).notNull().defaults(to: "copy")
                t.column("title", .text).notNull().defaults(to: "")
                t.column("artist", .text).notNull().defaults(to: "")
                t.column("albumArtist", .text).notNull().defaults(to: "")
                t.column("album", .text).notNull().defaults(to: "")
                t.column("genre", .text).notNull().defaults(to: "")
                t.column("year", .text).notNull().defaults(to: "")
                t.column("trackNumber", .integer).notNull().defaults(to: 0)
                t.column("discNumber", .integer).notNull().defaults(to: 0)
                t.column("duration", .double).notNull().defaults(to: 0)
                t.column("format", .text).notNull().defaults(to: "")
                t.column("bitrate", .double).notNull().defaults(to: 0)
                t.column("sampleRate", .double).notNull().defaults(to: 0)
                t.column("bitDepth", .integer).notNull().defaults(to: 16)
                t.column("channels", .integer).notNull().defaults(to: 2)
                t.column("replayGain", .double)
                t.column("artworkPath", .text)
                t.column("lyricsPath", .text)
                t.column("relativePath", .text).notNull().defaults(to: "")
                t.column("dateAdded", .datetime).notNull()
                t.column("playCount", .integer).notNull().defaults(to: 0)
                t.column("lastPosition", .double).notNull().defaults(to: 0)
            }
            try db.create(table: "playlists", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("trackIDs", .blob).notNull()
                t.column("dateCreated", .datetime).notNull()
            }
            try db.create(table: "eq_presets", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("gains", .blob).notNull()
                t.column("preamp", .double).notNull().defaults(to: 0)
                t.column("isBuiltIn", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "settings", ifNotExists: true) { t in
                t.column("id", .integer).primaryKey().notNull()
                t.column("importMode", .text).notNull().defaults(to: "copy")
                t.column("replayGainEnabled", .boolean).notNull().defaults(to: true)
                t.column("replayGainTarget", .double).notNull().defaults(to: -18)
                t.column("eqEnabled", .boolean).notNull().defaults(to: true)
                t.column("activePreset", .text).notNull().defaults(to: "Flat")
                t.column("shuffle", .boolean).notNull().defaults(to: false)
                t.column("repeatMode", .text).notNull().defaults(to: "off")
                t.column("lastFolderBookmark", .blob)
            }
        }
        migrator.registerMigration("v2_dsp") { db in
            try db.alter(table: "tracks", ifNotExists: false) { t in
                t.add(column: "albumReplayGain", .double)
            }
            try db.create(table: "dsp_state", ifNotExists: true) { t in
                t.column("id", .integer).primaryKey().notNull()
                t.column("state", .blob).notNull()
            }
            try db.create(table: "dsp_presets", ifNotExists: true) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull().unique()
                t.column("state", .blob).notNull()
                t.column("isBuiltIn", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "playback_state", ifNotExists: true) { t in
                t.column("id", .integer).primaryKey().notNull()
                t.column("queueIDs", .blob).notNull()
                t.column("currentIndex", .integer).notNull().defaults(to: 0)
                t.column("position", .double).notNull().defaults(to: 0)
            }
        }
        try migrator.migrate(dbQueue)
    }

    private func seed() throws {
        try dbQueue.write { db in
            if try AppSettings.fetchOne(db, key: 1) == nil {
                var settings = AppSettings.default
                try settings.insert(db)
            }
            if try EQPreset.fetchCount(db) == 0 {
                for var preset in EQProcessor.builtInPresets() { try preset.insert(db) }
            }
            if try DSPStateRow.fetchOne(db, key: 1) == nil {
                var row = DSPStateRow(id: 1, state: Data())
                row.dsp = .default
                try row.insert(db)
            }
            if try DSPPreset.fetchCount(db) == 0 {
                for var preset in DSPState.builtInPresets() { try preset.insert(db) }
            }
            if try PlaybackStateRow.fetchOne(db, key: 1) == nil {
                var row = PlaybackStateRow(id: 1, queueIDs: Data(), currentIndex: 0, position: 0)
                row.ids = []
                try row.insert(db)
            }
        }
    }

    func refresh() {
        do {
            try dbQueue.read { db in
                self.tracks = try Track.order(Column("dateAdded").desc).fetchAll(db)
                self.playlists = try Playlist.order(Column("dateCreated").desc).fetchAll(db)
                self.presets = try EQPreset.order(Column("id")).fetchAll(db)
                self.dspPresets = try DSPPreset.order(Column("id")).fetchAll(db)
                self.dsp = (try DSPStateRow.fetchOne(db, key: 1))?.dsp ?? .default
                self.settings = try AppSettings.fetchOne(db, key: 1) ?? .default
            }
        } catch {
            NSLog("Library refresh failed: \(error)")
        }
    }

    // MARK: - Folders

    private func createAppFolders() {
        let root = musicRoot()
        for name in ["Artwork", "Lyrics"] {
            try? FileManager.default.createDirectory(at: root.appendingPathComponent(name, isDirectory: true),
                                                     withIntermediateDirectories: true)
        }
    }

    func musicRoot() -> URL {
        let docs = try! FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return docs.appendingPathComponent("Imusic", isDirectory: true)
    }

    // MARK: - Import

    func rememberFolder(from url: URL) {
        let folder = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
        guard let data = try? folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        try? dbQueue.write { db in
            guard var settings = try AppSettings.fetchOne(db, key: 1) else { return }
            settings.lastFolderBookmark = data
            try settings.update(db)
        }
        refresh()
    }

    func importFiles(_ urls: [URL], mode: ImportMode) async -> ImportSummary {
        await MainActor.run { isImporting = true }
        defer { Task { @MainActor in self.isImporting = false } }

        var summary = ImportSummary()
        for url in urls {
            rememberFolder(from: url)
            let files = audioFiles(in: url)
            if files.isEmpty {
                summary.failed.append(url.lastPathComponent)
                continue
            }
            for file in files {
                do {
                    let added = try await importFile(file, mode: mode)
                    summary += added
                } catch {
                    summary.failed.append(file.lastPathComponent)
                }
            }
        }
        refresh()
        await MainActor.run { self.lastSummary = summary }
        return summary
    }

    func scanImusicFolder() async -> ImportSummary {
        let files = audioFiles(in: musicRoot())
        var summary = ImportSummary()
        for file in files {
            do { summary += try await importFile(file, mode: .copy) }
            catch { summary.failed.append(file.lastPathComponent) }
        }
        refresh()
        await MainActor.run { self.lastSummary = summary }
        return summary
    }

    private func audioFiles(in directory: URL) -> [URL] {
        let access = directory.startAccessingSecurityScopedResource()
        defer { if access { directory.stopAccessingSecurityScopedResource() } }
        if !directory.hasDirectoryPath {
            return audioExtensions.contains(directory.pathExtension.lowercased()) ? [directory] : []
        }
        guard let paths = try? FileManager.default.subpathsOfDirectory(atPath: directory.path) else { return [] }
        return paths.compactMap { path in
            guard audioExtensions.contains((path as NSString).pathExtension.lowercased()) else { return nil }
            return directory.appendingPathComponent(path)
        }
    }

    private func importFile(_ url: URL, mode: ImportMode) async throws -> ImportSummary {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        let key = mode == .link ? url.absoluteString : url.lastPathComponent
        let exists = try dbQueue.read { db in
            try Track.filter(Column("url") == key).fetchCount(db) > 0
        }
        if exists { return ImportSummary(skipped: 1) }

        var bookmark: Data?
        var storedURL = url
        var relative = url.lastPathComponent

        if mode == .link {
            bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            storedURL = url
            relative = url.path
        } else if !url.path.hasPrefix(musicRoot().path) {
            let targetDir = musicRoot().appendingPathComponent("Imported", isDirectory: true)
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            var target = targetDir.appendingPathComponent(url.lastPathComponent)
            var counter = 1
            while FileManager.default.fileExists(atPath: target.path) {
                let stem = url.deletingPathExtension().lastPathComponent
                target = targetDir.appendingPathComponent("\(stem) (\(counter)).\(url.pathExtension)")
                counter += 1
            }
            try FileManager.default.copyItem(at: url, to: target)
            storedURL = target
            relative = "Imported/" + target.lastPathComponent
        }

        var extracted = await MetadataExtractor.extract(url: storedURL,
                                                        storageMode: mode.rawValue,
                                                        bookmark: bookmark,
                                                        relativePath: relative)
        extracted.track.url = storedURL.absoluteString
        if let artwork = extracted.artwork,
           let image = UIImage(data: artwork),
           let jpeg = image.jpegData(compressionQuality: 0.85) {
            let name = UUID().uuidString + ".jpg"
            let path = musicRoot().appendingPathComponent("Artwork").appendingPathComponent(name)
            try? jpeg.write(to: path)
            extracted.track.artworkPath = path.path
        }

        let lyricsURL = url.deletingPathExtension().appendingPathExtension("lrc")
        if FileManager.default.fileExists(atPath: lyricsURL.path) {
            if mode == .copy {
                let target = musicRoot().appendingPathComponent("Lyrics").appendingPathComponent(UUID().uuidString + ".lrc")
                try? FileManager.default.copyItem(at: lyricsURL, to: target)
                extracted.track.lyricsPath = target.path
            } else {
                extracted.track.lyricsPath = lyricsURL.path
            }
        }

        try dbQueue.write { db in
            try extracted.track.insert(db)
            extracted.track.id = db.lastInsertedRowID
            try extracted.track.update(db)
        }
        return ImportSummary(added: 1)
    }

    // MARK: - ReplayGain

    func replayGain(for track: Track) -> Double? {
        settings.replayGainEnabled ? track.replayGain : nil
    }

    func scanReplayGainIfNeeded(track: Track) async {
        guard settings.replayGainEnabled, track.replayGain == nil, let url = track.resolvedURL() else { return }
        guard let gain = await scanner.scan(url: url, targetLUFS: settings.replayGainTarget) else { return }
        var updated = track
        updated.replayGain = gain
        try? dbQueue.write { db in try updated.update(db) }
        refresh()
    }

    func scanAllReplayGain() {
        Task { [weak self] in
            guard let self = self else { return }
            let snapshot = try? self.dbQueue.read { try Track.fetchAll($0) }
            for track in snapshot ?? [] where track.replayGain == nil {
                await self.scanReplayGainIfNeeded(track: track)
            }
        }
    }

    // MARK: - Track updates

    func incrementPlayCount(_ track: Track) {
        var updated = track
        updated.playCount += 1
        try? dbQueue.write { db in try updated.update(db) }
        refresh()
    }

    func savePosition(_ track: Track, seconds: Double) {
        var updated = track
        updated.lastPosition = seconds
        try? dbQueue.write { db in try updated.update(db) }
    }

    func removeTrack(_ track: Track) {
        guard let id = track.id else { return }
        try? dbQueue.write { db in
            try Track.deleteOne(db, key: id)
            if let artwork = track.artworkPath { try? FileManager.default.removeItem(atPath: artwork) }
            if let lyrics = track.lyricsPath, lyrics.hasPrefix(musicRoot().path) {
                try? FileManager.default.removeItem(atPath: lyrics)
            }
        }
        refresh()
    }

    func relink(_ track: Track, with url: URL) {
        var updated = track
        updated.url = url.absoluteString
        updated.storageMode = ImportMode.link.rawValue
        updated.bookmark = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        try? dbQueue.write { db in try updated.update(db) }
        refresh()
    }

    // MARK: - Playlists

    func createPlaylist(name: String) {
        var playlist = Playlist(id: nil, name: name, trackIDs: Data(), dateCreated: Date())
        try? dbQueue.write { db in
            try playlist.insert(db)
            playlist.id = db.lastInsertedRowID
            try playlist.update(db)
        }
        refresh()
    }

    func add(track: Track, to playlist: Playlist) {
        var updated = playlist
        var ids = updated.ids
        if let id = track.id, !ids.contains(id) { ids.append(id) }
        updated.ids = ids
        try? dbQueue.write { db in try updated.update(db) }
        refresh()
    }

    func removePlaylist(_ playlist: Playlist) {
        guard let id = playlist.id else { return }
        try? dbQueue.write { db in try Playlist.deleteOne(db, key: id) }
        refresh()
    }

    // MARK: - EQ presets

    func savePreset(name: String, gains: [Float], preamp: Float) {
        var preset = EQPreset(id: nil, name: name, gains: Data(), preamp: preamp, isBuiltIn: false)
        preset.values = gains
        try? dbQueue.write { db in
            if let existing = try EQPreset.filter(Column("name") == name).fetchOne(db), !existing.isBuiltIn {
                preset.id = existing.id
                try preset.update(db)
            } else {
                try preset.insert(db)
            }
        }
        refresh()
    }

    func deletePreset(_ preset: EQPreset) {
        guard let id = preset.id, !preset.isBuiltIn else { return }
        try? dbQueue.write { db in try EQPreset.deleteOne(db, key: id) }
        refresh()
    }

    // MARK: - DSP state and presets

    func updateDSP(_ block: (inout DSPState) -> Void) {
        do {
            try dbQueue.write { db in
                guard var row = try DSPStateRow.fetchOne(db, key: 1) else { return }
                var state = row.dsp
                block(&state)
                row.dsp = state
                try row.update(db)
            }
            refresh()
        } catch {
            NSLog("DSP update failed: \(error)")
        }
    }

    func saveDSPPreset(name: String, state: DSPState) {
        var preset = DSPPreset(id: nil, name: name, state: Data(), isBuiltIn: false)
        preset.dsp = state
        do {
            try dbQueue.write { db in
                if let existing = try DSPPreset.filter(Column("name") == name).fetchOne(db), !existing.isBuiltIn {
                    preset.id = existing.id
                    try preset.update(db)
                } else {
                    try preset.insert(db)
                }
            }
            refresh()
        } catch {
            NSLog("Preset save failed: \(error)")
        }
    }

    func deleteDSPPreset(_ preset: DSPPreset) {
        guard let id = preset.id, !preset.isBuiltIn else { return }
        try? dbQueue.write { db in try DSPPreset.deleteOne(db, key: id) }
        refresh()
    }

    func effectiveReplayGain(for track: Track) -> Double? {
        switch dsp.replayGainMode {
        case "track": return track.replayGain
        case "album": return track.albumReplayGain ?? track.replayGain
        default: return nil
        }
    }

    func scanAlbumReplayGain(for track: Track) async {
        guard !track.album.isEmpty else { return }
        let albumTracks = tracks.filter { $0.album == track.album && $0.replayGain != nil }
        if !albumTracks.isEmpty {
            let mean = albumTracks.compactMap { $0.replayGain }.reduce(0, +) / Double(albumTracks.count)
            var updated = track
            updated.albumReplayGain = mean
            try? dbQueue.write { db in try updated.update(db) }
            refresh()
            return
        }
        guard let url = track.resolvedURL(),
              let gain = await scanner.scan(url: url, targetLUFS: dsp.replayGainTarget) else { return }
        var updated = track
        updated.albumReplayGain = gain
        try? dbQueue.write { db in try updated.update(db) }
        refresh()
    }

    // MARK: - Playback state

    func savePlaybackState(ids: [Int64], index: Int, position: Double) {
        do {
            try dbQueue.write { db in
                guard var row = try PlaybackStateRow.fetchOne(db, key: 1) else { return }
                row.ids = ids
                row.currentIndex = index
                row.position = position
                try row.update(db)
            }
        } catch {
            NSLog("Playback state save failed: \(error)")
        }
    }

    func loadPlaybackState() -> (ids: [Int64], index: Int, position: Double) {
        let fetched = try? dbQueue.read { db in try PlaybackStateRow.fetchOne(db, key: 1) }
        guard let row = fetched?.flatMap({ $0 }) else { return ([], 0, 0) }
        return (row.ids, row.currentIndex, row.position)
    }

    // MARK: - Folder re-link

    func relinkFolder(with folder: URL, mode: ImportMode) {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? folder.bookmarkData(options: [.withSecurityScope],
                                                      includingResourceValuesForKeys: nil,
                                                      relativeTo: nil) else { return }
        do {
            try dbQueue.write { db in
                var all = try Track.fetchAll(db)
                for index in all.indices where all[index].storageMode == mode.rawValue {
                    all[index].bookmark = bookmark
                    try all[index].update(db)
                }
                var settings = try AppSettings.fetchOne(db, key: 1) ?? .default
                settings.lastFolderBookmark = bookmark
                settings.importMode = mode.rawValue
                try settings.update(db)
            }
            refresh()
        } catch {
            NSLog("Folder re-link failed: \(error)")
        }
    }

    // MARK: - Backup

    struct Backup: Codable {
        var settings: AppSettings
        var dsp: DSPState
        var dspPresets: [DSPPreset]
    }

    func exportBackup() -> Data? {
        guard let backup = try? dbQueue.read({ db -> Backup in
            Backup(settings: try AppSettings.fetchOne(db, key: 1) ?? .default,
                   dsp: (try DSPStateRow.fetchOne(db, key: 1))?.dsp ?? .default,
                   dspPresets: try DSPPreset.fetchAll(db))
        }) else { return nil }
        return try? JSONEncoder().encode(backup)
    }

    func importBackup(_ data: Data) {
        guard let backup = try? JSONDecoder().decode(Backup.self, from: data) else { return }
        do {
            try dbQueue.write { db in
                var settings = backup.settings
                settings.id = 1
                try settings.update(db)
                var row = try DSPStateRow.fetchOne(db, key: 1) ?? DSPStateRow(id: 1, state: Data())
                row.dsp = backup.dsp
                if row.id == nil { try row.insert(db) } else { try row.update(db) }
                for var preset in backup.dspPresets where !preset.isBuiltIn {
                    if let existing = try DSPPreset.filter(Column("name") == preset.name).fetchOne(db) {
                        preset.id = existing.id
                        try preset.update(db)
                    } else {
                        preset.id = nil
                        try preset.insert(db)
                    }
                }
            }
            refresh()
        } catch {
            NSLog("Backup import failed: \(error)")
        }
    }

    // MARK: - Settings

    func updateSettings(_ block: (inout AppSettings) -> Void) {
        do {
            try dbQueue.write { db in
                guard var settings = try AppSettings.fetchOne(db, key: 1) else { return }
                block(&settings)
                try settings.update(db)
            }
            refresh()
        } catch {
            NSLog("Settings update failed: \(error)")
        }
    }
}

extension ImportSummary {
    static func + (lhs: ImportSummary, rhs: ImportSummary) -> ImportSummary {
        ImportSummary(added: lhs.added + rhs.added,
                      skipped: lhs.skipped + rhs.skipped,
                      failed: lhs.failed + rhs.failed)
    }
}
