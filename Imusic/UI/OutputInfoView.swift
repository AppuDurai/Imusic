import SwiftUI

struct OutputInfoView: View {
    @EnvironmentObject var monitor: AudioRouteMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Audio output")
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundColor(Theme.orange)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(monitor.info.deviceName)
                        .foregroundColor(Theme.text)
                        .font(Theme.font(.ui, size: 14, weight: .semibold))
                    Text(monitor.info.portType)
                        .foregroundColor(Theme.inactive)
                        .font(.caption)
                }
                Spacer()
                if !monitor.info.hiResLabel.isEmpty {
                    Text(monitor.info.hiResLabel)
                        .font(Theme.font(.mono, size: 10, weight: .bold))
                        .foregroundColor(Theme.orange)
                }
            }

            Divider().background(Theme.hairline)

            row("Source", monitor.info.format)
            row("Source bitrate", monitor.info.sourceLabel)
            row("Device output", monitor.info.outputRateLabel)
            row("PCM to output", monitor.info.pcmLabel)
            row("Output latency", monitor.info.latencyLabel)
            row("I/O buffer", monitor.info.bufferLabel)
            if !monitor.info.resampleNote.isEmpty {
                Text(monitor.info.resampleNote)
                    .font(Theme.font(.ui, size: 10))
                    .foregroundColor(Theme.inactive)
            }
            if monitor.info.trackSampleRate > 0 {
                row("File sample rate", String(format: "%.1f kHz", monitor.info.trackSampleRate / 1000))
                row("Bit depth", "\(monitor.info.bitDepth)-bit / \(monitor.info.channels) ch")
            }
            Text("PCM rate is an estimate (16-bit). iOS does not expose the Bluetooth codec or a live DAC throughput meter.")
                .font(Theme.font(.ui, size: 10))
                .foregroundColor(Theme.inactive)
        }
        .padding(14)
        .background(Color.black)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
        .cornerRadius(10)
    }

    private var symbol: String {
        let port = monitor.info.portType.lowercased()
        if port.contains("bluetooth") { return "bluetooth" }
        if port.contains("headphone") { return "headphones" }
        if port.contains("airplay") { return "airplayaudio" }
        return "speaker.wave.2"
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(Theme.inactive).font(.caption)
            Spacer()
            Text(value).foregroundColor(Theme.text).font(Theme.font(.mono, size: 12, weight: .semibold))
        }
    }
}
