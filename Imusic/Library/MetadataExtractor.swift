import AVFoundation
import Foundation

struct ExtractedMetadata {
    var track: Track
    var artwork: Data?
}

enum MetadataExtractor {
    static func extract(url: URL, storageMode: String, bookmark: Data?, relativePath: String) async -> ExtractedMetadata {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        let name = url.deletingPathExtension().lastPathComponent
        var track = Track(
            id: nil,
            url: url.absoluteString,
            bookmark: bookmark,
            storageMode: storageMode,
            title: name,
            artist: "Unknown Artist",
            albumArtist: "Unknown Artist",
            album: "Unknown Album",
            genre: "",
            year: "",
            trackNumber: 0,
            discNumber: 0,
            duration: 0,
            format: formatName(for: url),
            bitrate: 0,
            sampleRate: 0,
            bitDepth: 16,
            channels: 2,
            replayGain: nil,
            albumReplayGain: nil,
            artworkPath: nil,
            lyricsPath: nil,
            relativePath: relativePath,
            dateAdded: Date(),
            playCount: 0,
            lastPosition: 0
        )

        var artwork: Data?
        if url.pathExtension.lowercased() == "flac", let flac = FLACMetadata.parse(url: url) {
            track.sampleRate = Double(flac.sampleRate)
            track.bitDepth = flac.bitsPerSample
            track.channels = flac.channels
            if let duration = flac.duration { track.duration = duration }
            track.replayGain = flac.trackGain ?? flac.albumGain
            track.albumReplayGain = flac.albumGain
            artwork = flac.artworkData
        }

        let asset = AVAsset(url: url)
        let keys = ["commonMetadata", "duration", "tracks"]
        await withCheckedContinuation { continuation in
            asset.loadValuesAsynchronously(forKeys: keys) { continuation.resume() }
        }

        for item in asset.commonMetadata {
            guard let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { continue }
            switch item.identifier {
            case AVMetadataIdentifier.commonIdentifierTitle: track.title = value
            case AVMetadataIdentifier.commonIdentifierArtist: track.artist = value
            case AVMetadataIdentifier.iTunesMetadataAlbumArtist: track.albumArtist = value
            case AVMetadataIdentifier.commonIdentifierAlbumName: track.album = value
            case AVMetadataIdentifier.iTunesMetadataUserGenre: track.genre = value
            case AVMetadataIdentifier.commonIdentifierCreationDate: track.year = value
            default: break
            }
            if track.trackNumber == 0, let number = item.value as? NSNumber,
               item.identifier == AVMetadataIdentifier.iTunesMetadataTrackNumber {
                track.trackNumber = number.intValue
            }
            if artwork == nil, item.identifier == AVMetadataIdentifier.commonIdentifierArtwork,
               let data = item.dataValue as? Data {
                artwork = data
            }
        }

        let duration = CMTimeGetSeconds(asset.duration)
        if duration.isFinite, duration > 0 {
            track.duration = duration
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.doubleValue ?? 0
            if size > 0 { track.bitrate = size * 8 / duration / 1000 }
        }

        if track.sampleRate == 0, let audioTrack = asset.tracks(withMediaType: .audio).first,
           let formatDescription = audioTrack.formatDescriptions.first {
            let desc = formatDescription as! CMAudioFormatDescription
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc) {
                track.sampleRate = asbd.pointee.mSampleRate
                track.channels = Int(asbd.pointee.mChannelsPerFrame)
                if asbd.pointee.mBitsPerChannel > 0 { track.bitDepth = Int(asbd.pointee.mBitsPerChannel) }
            }
        }
        return ExtractedMetadata(track: track, artwork: artwork)
    }

    private static func formatName(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "flac": return "FLAC"
        case "m4a", "aac": return "AAC"
        case "alac": return "ALAC"
        case "mp3": return "MP3"
        case "wav": return "WAV"
        case "aif", "aiff": return "AIFF"
        default: return url.pathExtension.uppercased()
        }
    }
}
