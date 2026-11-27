import Foundation

/// Minimal FLAC metadata reader: STREAMINFO, Vorbis comments and front-cover picture.
/// Reads only the first few MB so large libraries stay cheap to scan.
struct FLACInfo {
    var sampleRate: Int = 0
    var channels: Int = 0
    var bitsPerSample: Int = 0
    var totalSamples: Int64 = 0
    var trackGain: Double?
    var albumGain: Double?
    var artworkData: Data?
    var duration: Double? {
        guard sampleRate > 0, totalSamples > 0 else { return nil }
        return Double(totalSamples) / Double(sampleRate)
    }
}

enum FLACMetadata {
    static func parse(url: URL) -> FLACInfo? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let magic = try? handle.read(upToCount: 4), magic == Data("fLaC".utf8) else { return nil }

        var info = FLACInfo()
        let byteLimit = 8 * 1024 * 1024
        var consumed = 4

        while consumed < byteLimit {
            guard let header = try? handle.read(upToCount: 1), header.count == 1 else { break }
            let isLast = (header[0] & 0x80) != 0
            let type = header[0] & 0x7F
            guard let lengthBytes = try? handle.read(upToCount: 3), lengthBytes.count == 3 else { break }
            let length = (Int(lengthBytes[0]) << 16) | (Int(lengthBytes[1]) << 8) | Int(lengthBytes[2])
            consumed += 4
            guard length > 0, length < byteLimit,
                  let data = try? handle.read(upToCount: length), data.count == length else { break }
            consumed += length

            switch type {
            case 0: parseStreamInfo(data, into: &info)
            case 4: parseVorbisComment(data, into: &info)
            case 6: parsePicture(data, into: &info)
            default: break
            }
            if isLast { break }
        }
        return info
    }

    // MARK: STREAMINFO (34 bytes)

    private static func parseStreamInfo(_ data: Data, into info: inout FLACInfo) {
        guard data.count >= 18 else { return }
        let b = [UInt8](data.prefix(18))
        let rate = (Int(b[10]) << 12) | (Int(b[11]) << 4) | ((Int(b[12]) & 0xF0) >> 4)
        let channels = ((Int(b[12]) & 0x0E) >> 1) + 1
        let depth = (((Int(b[12]) & 0x01) << 4) | ((Int(b[13]) & 0xF0) >> 4)) + 1
        var total: Int64 = Int64(Int(b[13]) & 0x0F)
        for i in 14..<18 { total = (total << 8) | Int64(b[i]) }
        info.sampleRate = rate
        info.channels = channels
        info.bitsPerSample = depth
        info.totalSamples = total
    }

    // MARK: Vorbis comment

    private static func parseVorbisComment(_ data: Data, into info: inout FLACInfo) {
        var cursor = 0
        guard let vendorLength = readLE32(data, &cursor) else { return }
        cursor += Int(vendorLength)
        guard cursor <= data.count, let count = readLE32(data, &cursor) else { return }
        for _ in 0..<min(count, 512) {
            guard let entryLength = readLE32(data, &cursor) else { break }
            let length = Int(entryLength)
            guard length > 0, cursor + length <= data.count else { break }
            let entry = String(decoding: data[cursor..<(cursor + length)], as: UTF8.self)
            cursor += length
            let parts = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).uppercased()
            let value = String(parts[1])
            switch key {
            case "REPLAYGAIN_TRACK_GAIN": info.trackGain = parseGain(value)
            case "REPLAYGAIN_ALBUM_GAIN": info.albumGain = parseGain(value)
            default: break
            }
        }
    }

    private static func readLE32(_ data: Data, _ cursor: inout Int) -> UInt32? {
        guard cursor + 4 <= data.count else { return nil }
        let b = [UInt8](data[cursor..<(cursor + 4)])
        cursor += 4
        return UInt32(b[0]) | (UInt32(b[1]) << 8) | (UInt32(b[2]) << 16) | (UInt32(b[3]) << 24)
    }

    private static func parseGain(_ raw: String) -> Double? {
        let cleaned = raw.replacingOccurrences(of: "dB", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned)
    }

    // MARK: PICTURE block

    private static func parsePicture(_ data: Data, into info: inout FLACInfo) {
        var cursor = 0
        guard let pictureType = readLE32(data, &cursor) else { return }
        guard let mimeLength = readLE32(data, &cursor) else { return }
        cursor += Int(mimeLength)
        guard let descLength = readLE32(data, &cursor) else { return }
        cursor += Int(descLength)
        cursor += 16 // width, height, depth, indexed colors
        guard let imageLength = readLE32(data, &cursor) else { return }
        let length = Int(imageLength)
        guard length > 0, cursor + length <= data.count else { return }
        let image = data[cursor..<(cursor + length)]
        if pictureType == 3 || info.artworkData == nil {
            info.artworkData = Data(image)
        }
    }
}
