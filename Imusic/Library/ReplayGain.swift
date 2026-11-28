import AVFoundation
import Foundation

enum ReplayGain {
    /// Parses values like "-6.54 dB" from FLAC Vorbis comments.
    static func parseTag(_ raw: String) -> Double? {
        let cleaned = raw.replacingOccurrences(of: "dB", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned)
    }

    static func clamp(_ gain: Double) -> Double {
        min(15, max(-15, gain))
    }
}

/// ITU-R BS.1770 style integrated loudness estimate (K-weighting + two-stage gating).
/// Used only when the file has no stored ReplayGain tags.
final class ReplayGainScanner {
    private struct Biquad {
        var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
        var z1: Float = 0, z2: Float = 0

        mutating func process(_ x: Float) -> Float {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private struct KWeighting {
        var pre: [Biquad]
        var rlb: [Biquad]

        init(channels: Int, sampleRate: Double) {
            let preCoeff = Self.highShelf(fs: sampleRate, f0: 1681.974450955533, q: 0.7071752369554196, gainDb: 4.0)
            let rlbCoeff = Self.highShelf(fs: sampleRate, f0: 38.13547087602444, q: 0.5003270373238773, gainDb: -0.6917408382081022)
            pre = Array(repeating: preCoeff, count: channels)
            rlb = Array(repeating: rlbCoeff, count: channels)
        }

        mutating func process(_ sample: Float, channel: Int) -> Float {
            let a = pre[channel].process(sample)
            return rlb[channel].process(a)
        }

        private static func highShelf(fs: Double, f0: Double, q: Double, gainDb: Double) -> Biquad {
            let a = pow(10, gainDb / 40)
            let w0 = 2 * Double.pi * f0 / fs
            let cosw = cos(w0)
            let alpha = sin(w0) / (2 * q)
            let sqrtA = sqrt(a)
            let norm = (a + 1) - (a - 1) * cosw + 2 * sqrtA * alpha
            var f = Biquad()
            f.b0 = Float(a * ((a + 1) + (a - 1) * cosw + 2 * sqrtA * alpha) / norm)
            f.b1 = Float(-2 * a * ((a - 1) + (a + 1) * cosw) / norm)
            f.b2 = Float(a * ((a + 1) + (a - 1) * cosw - 2 * sqrtA * alpha) / norm)
            f.a1 = Float(2 * ((a - 1) - (a + 1) * cosw) / norm)
            f.a2 = Float(((a + 1) - (a - 1) * cosw - 2 * sqrtA * alpha) / norm)
            return f
        }
    }

    func scan(url: URL, targetLUFS: Double = -18) async -> Double? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: self.scanSync(url: url, targetLUFS: targetLUFS))
            }
        }
    }

    private func scanSync(url: URL, targetLUFS: Double) -> Double? {
        let asset = AVAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false),
              let reader = try? AVAssetReader(asset: asset) else { return nil }

        let output = AVAssetReaderTrackOutput(track: track, outputSettings: format.settings)
        output.alwaysCopiesSampleData = true
        reader.add(output)
        guard reader.startReading() else { return nil }

        var weighting = KWeighting(channels: 2, sampleRate: 48_000)
        let blockFrames = Int(0.4 * 48_000)
        var blockEnergy = 0.0
        var blockCount = 0
        var energies: [Double] = []

        while let sampleBuffer = output.copyNextSampleBuffer(),
              let pcm = PCMBufferConverter.buffer(from: sampleBuffer, format: format),
              let channels = pcm.floatChannelData {
            let frames = Int(pcm.frameLength)
            for i in 0..<frames {
                var sum: Float = 0
                for ch in 0..<2 {
                    let weighted = weighting.process(channels[ch][i], channel: ch)
                    sum += weighted * weighted
                }
                blockEnergy += Double(sum)
                blockCount += 1
                if blockCount >= blockFrames {
                    energies.append(blockEnergy / Double(blockCount * 2))
                    blockEnergy = 0
                    blockCount = 0
                }
            }
        }
        if blockCount > blockFrames / 2 {
            energies.append(blockEnergy / Double(blockCount * 2))
        }
        guard !energies.isEmpty else { return nil }

        let absoluteFloor = -70.0
        let preliminary = energies.map { -0.691 + 10 * log10(max($0, 1e-12)) }
        let aboveFloor = preliminary.filter { $0 > absoluteFloor }
        guard !aboveFloor.isEmpty else { return nil }
        let ungatedMean = meanLoudness(aboveFloor)
        let relativeThreshold = ungatedMean - 10
        let gated = zip(preliminary, energies).filter { $0.0 > relativeThreshold && $0.0 > absoluteFloor }.map { $0.1 }
        guard !gated.isEmpty else { return nil }
        let loudness = 10 * log10(gated.reduce(0, +) / Double(gated.count))
        return ReplayGain.clamp(targetLUFS - loudness)
    }

    private func meanLoudness(_ values: [Double]) -> Double {
        let power = values.reduce(0) { $0 + pow(10, $1 / 10) } / Double(values.count)
        return 10 * log10(max(power, 1e-12))
    }
}
