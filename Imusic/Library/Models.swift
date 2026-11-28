import Foundation
import GRDB

// MARK: - Track

struct Track: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "tracks"

    var id: Int64?
    var url: String
    var bookmark: Data?
    var storageMode: String          // "copy" or "link"
    var title: String
    var artist: String
    var albumArtist: String
    var album: String
    var genre: String
    var year: String
    var trackNumber: Int
    var discNumber: Int
    var duration: Double
    var format: String               // FLAC / AAC / ALAC / MP3 / WAV
    var bitrate: Double              // source kbps
    var sampleRate: Double
    var bitDepth: Int
    var channels: Int
    var replayGain: Double?
    var albumReplayGain: Double?
    var artworkPath: String?
    var lyricsPath: String?
    var relativePath: String
    var dateAdded: Date
    var playCount: Int
    var lastPosition: Double

    var displayTitle: String { title.isEmpty ? (url as NSString).lastPathComponent : title }
    var isHiRes: Bool { bitDepth > 16 || sampleRate > 48000 }

    var hiResLabel: String {
        guard isHiRes else { return "" }
        let rate = sampleRate >= 1000 ? String(format: "%.1f kHz", sampleRate / 1000) : String(format: "%.0f Hz", sampleRate)
        return "\(bitDepth)-bit / \(rate)"
    }

    var sourceBitrateLabel: String {
        bitrate > 0 ? String(format: "%.0f kbps", bitrate) : "—"
    }

    func resolvedURL() -> URL? {
        if storageMode == "link", let bookmark, let resolved = Self.resolve(bookmark) {
            return resolved
        }
        return URL(string: url)
    }

    private static func resolve(_ data: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: data,
                        options: [],
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }
}

// MARK: - Playlist

struct Playlist: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "playlists"

    var id: Int64?
    var name: String
    var trackIDs: Data                // JSON encoded [Int64]
    var dateCreated: Date

    var ids: [Int64] {
        get { (try? JSONDecoder().decode([Int64].self, from: trackIDs)) ?? [] }
        set { trackIDs = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

// MARK: - EQ preset

struct EQPreset: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "eq_presets"

    var id: Int64?
    var name: String
    var gains: Data                   // JSON encoded [Float]
    var preamp: Float
    var isBuiltIn: Bool

    var values: [Float] {
        get { (try? JSONDecoder().decode([Float].self, from: gains)) ?? Array(repeating: 0, count: 10) }
        set { gains = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

// MARK: - DSP preset / state

struct DSPPreset: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "dsp_presets"

    var id: Int64?
    var name: String
    var state: Data
    var isBuiltIn: Bool

    var dsp: DSPState {
        get { (try? JSONDecoder().decode(DSPState.self, from: state)) ?? .default }
        set { state = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

struct DSPStateRow: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "dsp_state"

    var id: Int64?
    var state: Data

    var dsp: DSPState {
        get { (try? JSONDecoder().decode(DSPState.self, from: state)) ?? .default }
        set { state = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

struct PlaybackStateRow: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "playback_state"

    var id: Int64?
    var queueIDs: Data
    var currentIndex: Int
    var position: Double

    var ids: [Int64] {
        get { (try? JSONDecoder().decode([Int64].self, from: queueIDs)) ?? [] }
        set { queueIDs = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

// MARK: - Settings (single row)

struct AppSettings: Codable, FetchableRecord, PersistableRecord, Identifiable, Equatable {
    static let databaseTableName = "settings"

    var id: Int64?
    var importMode: String            // "copy" / "link"
    var replayGainEnabled: Bool
    var replayGainTarget: Double
    var eqEnabled: Bool
    var activePreset: String
    var shuffle: Bool
    var repeatMode: String            // off / all / one
    var lastFolderBookmark: Data?

    static var `default`: AppSettings {
        AppSettings(id: 1,
                    importMode: "copy",
                    replayGainEnabled: true,
                    replayGainTarget: -18,
                    eqEnabled: true,
                    activePreset: "Flat",
                    shuffle: false,
                    repeatMode: "off",
                    lastFolderBookmark: nil)
    }
}

// MARK: - Import result

struct ImportSummary {
    var added: Int = 0
    var skipped: Int = 0
    var failed: [String] = []
}

extension ImportSummary {
    static func += (lhs: inout ImportSummary, rhs: ImportSummary) {
        lhs.added += rhs.added
        lhs.skipped += rhs.skipped
        lhs.failed.append(contentsOf: rhs.failed)
    }
}
