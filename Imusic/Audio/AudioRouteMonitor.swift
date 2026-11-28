import AVFoundation
import Combine
import Foundation

struct OutputInfo {
    var deviceName = "Unknown"
    var portType = "—"
    var outputSampleRate: Double = 0
    var pcmBitrate: Double = 0
    var sourceBitrate: Double = 0
    var format = "—"
    var trackSampleRate: Double = 0
    var bitDepth: Int = 0
    var channels: Int = 0
    var hiResLabel = ""
    var outputLatency: Double = 0
    var ioBufferDuration: Double = 0

    var latencyLabel: String {
        outputLatency > 0 ? String(format: "%.1f ms", outputLatency * 1000) : "—"
    }

    var bufferLabel: String {
        ioBufferDuration > 0 ? String(format: "%.1f ms", ioBufferDuration * 1000) : "—"
    }

    var resampleNote: String {
        guard trackSampleRate > 0, outputSampleRate > 0 else { return "" }
        return abs(trackSampleRate - outputSampleRate) > 100
            ? String(format: "iOS resamples %.1f kHz → %.1f kHz", trackSampleRate / 1000, outputSampleRate / 1000)
            : "No resampling needed"
    }

    var outputRateLabel: String {
        outputSampleRate > 0 ? String(format: "%.1f kHz", outputSampleRate / 1000) : "—"
    }

    var pcmLabel: String {
        pcmBitrate > 0 ? String(format: "%.0f kbps (est.)", pcmBitrate) : "—"
    }

    var sourceLabel: String {
        sourceBitrate > 0 ? String(format: "%.0f kbps", sourceBitrate) : "—"
    }
}

final class AudioRouteMonitor: ObservableObject {
    static let shared = AudioRouteMonitor()

    @Published var info = OutputInfo()

    private var currentTrack: Track?

    init() {
        refresh()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(routeChanged),
                                               name: AVAudioSession.routeChangeNotification,
                                               object: nil)
    }

    func update(track: Track?) {
        currentTrack = track
        refresh()
    }

    @objc private func routeChanged(_ notification: Notification) {
        refresh()
    }

    func refresh() {
        let session = AVAudioSession.sharedInstance()
        let output = session.currentRoute.outputs.first
        var info = OutputInfo()
        info.deviceName = output?.portName ?? "Device Speaker"
        info.portType = Self.friendlyPort(output?.portType)
        info.outputSampleRate = session.sampleRate
        let channels = max(2, session.outputNumberOfChannels)
        info.pcmBitrate = info.outputSampleRate * 16 * Double(channels) / 1000

        if let track = currentTrack {
            info.sourceBitrate = track.bitrate
            info.format = track.format
            info.trackSampleRate = track.sampleRate
            info.bitDepth = track.bitDepth
            info.channels = track.channels
            info.hiResLabel = track.hiResLabel
        }
        self.info = info
    }

    private static func friendlyPort(_ port: AVAudioSession.Port?) -> String {
        guard let port else { return "—" }
        switch port {
        case .headphones: return "Wired headphones"
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: return "Bluetooth"
        case .airPlay: return "AirPlay"
        case .builtInSpeaker: return "Built-in speaker"
        case .usbAudio: return "USB audio"
        case .carAudio: return "CarPlay"
        default: return port.rawValue
        }
    }
}
