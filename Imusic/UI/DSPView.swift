import SwiftUI

struct DSPView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlaybackController
    @EnvironmentObject var monitor: AudioRouteMonitor

    @State private var page = 0
    @State private var showSave = false
    @State private var presetName = ""
    @State private var activeWarning: DSPWarning?
    @State private var lastWarningID = ""

    private var dsp: DSPState { library.dsp }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                presetBar
                bypassRow
                pageBar
                TabView(selection: $page) {
                    EQPage(boolBinding: boolBinding, floatBinding: floatBinding, gainBinding: gainBinding).tag(0)
                    TonePage(binding: floatBinding, stringBinding: stringBinding).tag(1)
                    TimePage(binding: floatBinding).tag(2)
                    SpacePage(binding: stringBinding, floatBinding: floatBinding).tag(3)
                    DynamicsPage(binding: stringBinding, floatBinding: floatBinding,
                                 doubleBinding: doubleBinding, boolBinding: boolBinding,
                                 totalBoost: totalBoost).tag(4)
                    DirectPage(binding: boolBinding, monitor: monitor, totalBoost: totalBoost,
                               load: dsp.loadLabel).tag(5)
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                .opacity(dsp.direct ? 0.45 : 1)
                .disabled(dsp.direct)
                if let warning = activeWarning { warningBanner(warning) }
            }
            .navigationTitle("DSP")
            .navigationBarItems(trailing: Menu(content: {
                Section("Save") {
                    Button(action: { presetName = ""; showSave = true }) {
                        Label("Save current as preset", systemImage: "square.and.arrow.down")
                    }
                }
                Section("Custom presets") {
                    ForEach(library.dspPresets.filter { !$0.isBuiltIn }) { preset in
                        Button(action: { apply(preset) }) { Label(preset.name, systemImage: "slider.horizontal.3") }
                    }
                    if !library.dspPresets.contains(where: { !$0.isBuiltIn }) {
                        Text("None yet")
                    }
                }
            }, label: {
                Image(systemName: "ellipsis.circle").foregroundColor(Theme.orange)
            }))
        }
        .navigationViewStyle(.stack)
        .onAppear(perform: checkWarnings)
        .onChange(of: dsp) { _ in checkWarnings() }
        .alert("Save DSP preset", isPresented: $showSave) {
            TextField("Preset name", text: $presetName)
            Button("Save") {
                let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { library.saveDSPPreset(name: name, state: dsp) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Bindings

    private func binding<P>(_ keyPath: WritableKeyPath<DSPState, P>) -> Binding<P> {
        Binding(
            get: { library.dsp[keyPath: keyPath] },
            set: { value in
                library.updateDSP { $0[keyPath: keyPath] = value }
                player.applyAudioSettings()
            }
        )
    }

    private var boolBinding: (WritableKeyPath<DSPState, Bool>) -> Binding<Bool> { { binding($0) } }
    private var floatBinding: (WritableKeyPath<DSPState, Float>) -> Binding<Float> { { binding($0) } }
    private var stringBinding: (WritableKeyPath<DSPState, String>) -> Binding<String> { { binding($0) } }
    private var doubleBinding: (WritableKeyPath<DSPState, Double>) -> Binding<Double> { { binding($0) } }

    private func gainBinding(_ index: Int) -> Binding<Float> {
        Binding(
            get: { library.dsp.eqGains.indices.contains(index) ? library.dsp.eqGains[index] : 0 },
            set: { value in
                library.updateDSP { state in
                    if state.eqGains.indices.contains(index) { state.eqGains[index] = value }
                }
                player.applyAudioSettings()
            }
        )
    }

    private var totalBoost: Float {
        let eq = dsp.eqEnabled ? (dsp.eqGains.max() ?? 0) : 0
        let wet = dsp.reverbMix * 3 + dsp.echoMix * 2
        return dsp.preamp + max(0, eq) + max(0, dsp.bass) + max(0, dsp.treble) + max(0, player.currentReplayGain) + wet
    }

    // MARK: - Chrome

    private var presetBar: some View {
        Menu(content: {
            Section("Built-in") {
                ForEach(library.dspPresets.filter { $0.isBuiltIn }) { preset in
                    Button(action: { apply(preset) }) {
                        HStack {
                            Text(preset.name)
                            if preset.dsp == dsp { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
            Section("Custom") {
                ForEach(library.dspPresets.filter { !$0.isBuiltIn }) { preset in
                    Button(action: { apply(preset) }) { Text(preset.name) }
                }
            }
        }, label: {
            HStack {
                Image(systemName: "square.stack.3d.up").foregroundColor(Theme.orange)
                Text(presetTitle).foregroundColor(Theme.text)
                Spacer()
                Image(systemName: "chevron.down").foregroundColor(Theme.inactive)
            }
            .font(Theme.font(.ui, .footnote, weight: .semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.black)
            .overlay(Rectangle().fill(Theme.hairline).frame(height: 1), alignment: .bottom)
        })
    }

    private var presetTitle: String {
        library.dspPresets.first { $0.dsp == dsp }?.name ?? "Custom"
    }

    private var bypassRow: some View {
        OrangeToggle(isOn: binding(\.direct), label: "DSP Bypass")
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.black)
            .overlay(Rectangle().fill(Theme.hairline).frame(height: 1), alignment: .bottom)
    }

    private var pageBar: some View {
        let items = ["EQ", "Tone", "Time", "Space", "Dynamics", "Direct"]
        return HStack(spacing: 0) {
            ForEach(0..<items.count, id: \.self) { index in
                Button(action: { page = index; Haptics.changed() }) {
                    VStack(spacing: 5) {
                        Text(items[index])
                            .font(Theme.font(.ui, size: 11, weight: page == index ? .bold : .regular))
                            .foregroundColor(page == index ? Theme.orange : Theme.inactive)
                        Rectangle()
                            .fill(page == index ? Theme.orange : Color.clear)
                            .frame(height: 2)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
        .background(Color.black)
        .overlay(Rectangle().fill(Theme.hairline).frame(height: 1), alignment: .bottom)
    }

    private func warningBanner(_ warning: DSPWarning) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.orange)
            Text(warning.message)
                .font(.caption)
                .foregroundColor(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: { activeWarning = nil }) {
                Image(systemName: "xmark").foregroundColor(Theme.inactive)
            }
        }
        .padding(10)
        .background(Theme.orange.opacity(0.09))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.orange.opacity(0.4)))
        .cornerRadius(8)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func checkWarnings() {
        let list = DSPValidator.warnings(for: dsp, replayGainGain: player.currentReplayGain)
        guard let first = list.first else {
            lastWarningID = ""
            activeWarning = nil
            return
        }
        if first.id != lastWarningID {
            lastWarningID = first.id
            activeWarning = first
            Haptics.warning()
        }
    }

    private func apply(_ preset: DSPPreset) {
        Haptics.changed()
        library.updateDSP { $0 = preset.dsp }
        player.applyAudioSettings()
    }
}

// MARK: - Pages

private struct EQPage: View {
    let boolBinding: (WritableKeyPath<DSPState, Bool>) -> Binding<Bool>
    let floatBinding: (WritableKeyPath<DSPState, Float>) -> Binding<Float>
    let gainBinding: (Int) -> Binding<Float>

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4), count: 5) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 6) {
                        Text("PREAMP").font(Theme.font(.label, size: 10, weight: .bold)).foregroundColor(Theme.inactive)
                        Knob(value: floatBinding(\.preamp), range: -24...24, label: "Preamp", step: 0.5,
                             toggleable: true, onValue: 3, formatter: dbFormat)
                    }
                    OrangeToggle(isOn: boolBinding(\.eqEnabled), label: "10-band EQ enabled")
                    Spacer()
                }
                .padding(.horizontal)

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(0..<10, id: \.self) { index in
                        Knob(value: gainBinding(index), range: -12...12,
                             label: EQProcessor.frequencies[index] >= 1000
                                 ? String(format: "%.0fkHz", EQProcessor.frequencies[index] / 1000)
                                 : String(format: "%.0fHz", EQProcessor.frequencies[index]),
                             step: 0.5, toggleable: true, formatter: dbFormat)
                    }
                }
                .padding(.horizontal, 8)
                Text("Drag a dial to set a custom value. Double-tap to bypass or restore; long-press to reset to 0 dB.")
                    .font(.caption2).foregroundColor(Theme.inactive)
            }
            .padding(.vertical)
        }
    }

    private func dbFormat(_ value: Float) -> String { String(format: "%+.1f dB", value) }
}

private struct TonePage: View {
    let binding: (WritableKeyPath<DSPState, Float>) -> Binding<Float>
    let stringBinding: (WritableKeyPath<DSPState, String>) -> Binding<String>

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                SectionTitle(text: "Shelves")
                HStack(spacing: 18) {
                    Knob(value: binding(\.bass), range: -12...12, label: "Bass", step: 0.5,
                         toggleable: true, formatter: { String(format: "%+.1f dB", $0) })
                    Knob(value: binding(\.treble), range: -12...12, label: "Treble", step: 0.5,
                         toggleable: true, formatter: { String(format: "%+.1f dB", $0) })
                }

                SectionTitle(text: "Filter")
                HStack(spacing: 18) {
                    Knob(value: binding(\.filterCutoff), range: 0...20000, label: "Cutoff", step: 100,
                         neutral: 0, toggleable: true, onValue: 1000,
                         formatter: { $0 <= 0 ? "Off" : String(format: "%.1f kHz", $0 / 1000) })
                    Knob(value: binding(\.filterQ), range: 0...6, label: "Q", step: 0.1,
                         neutral: 0.7, toggleable: false,
                         formatter: { $0 <= 0 ? "Auto" : String(format: "%.1f", $0) })
                }
                Text("Cutoff at 0 = filter off. Double-tap a dial to bypass or restore; long-press to reset (Q returns to 0.7).")
                    .font(.caption2).foregroundColor(Theme.inactive)

                // Filter mode uses its own string binding through a small bridge.
                FilterModeRow(binding: stringBinding)
            }
            .padding()
        }
    }
}

private struct FilterModeRow: View {
    let binding: (WritableKeyPath<DSPState, String>) -> Binding<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Filter type")
            HStack(spacing: 8) {
                ForEach([("lp", "Low-pass"), ("hp", "High-pass")], id: \.0) { key, label in
                    Button(action: { binding(\.filterMode).wrappedValue = key; Haptics.changed() }) {
                        Text(label)
                            .font(.caption)
                            .foregroundColor(binding(\.filterMode).wrappedValue == key ? .black : Theme.inactive)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(binding(\.filterMode).wrappedValue == key ? Theme.orange : Theme.hairline)
                            .cornerRadius(8)
                    }
                }
            }
        }
    }
}

private struct TimePage: View {
    let binding: (WritableKeyPath<DSPState, Float>) -> Binding<Float>

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                SectionTitle(text: "Pre-delay")
                Knob(value: binding(\.preDelay), range: 0...250, label: "Pre-delay", step: 5,
                     toggleable: true, formatter: { String(format: "%.0f ms", $0) })

                SectionTitle(text: "Echo")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 18) {
                    Knob(value: binding(\.echoDelay), range: 0...1000, label: "Delay", step: 10,
                         toggleable: true, formatter: { String(format: "%.0f ms", $0) })
                    Knob(value: binding(\.echoFeedback), range: 0...0.9, label: "Feedback", step: 0.05,
                         toggleable: true, formatter: { String(format: "%.0f%%", $0 * 100) })
                    Knob(value: binding(\.echoMix), range: 0...1, label: "Echo mix", step: 0.05,
                         toggleable: true, formatter: percent)
                    Knob(value: binding(\.fade), range: 0...1, label: "Wet fade", step: 0.05,
                         toggleable: true, formatter: percent)
                }
                Text("Delay 0 and feedback 0 = echo bypassed. Wet fade softens the tail.")
                    .font(.caption2).foregroundColor(Theme.inactive)
            }
            .padding()
        }
    }

    private func percent(_ value: Float) -> String { String(format: "%.0f%%", value * 100) }
}

private struct SpacePage: View {
    let binding: (WritableKeyPath<DSPState, String>) -> Binding<String>
    let floatBinding: (WritableKeyPath<DSPState, Float>) -> Binding<Float>

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                SectionTitle(text: "Room")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 8) {
                    ForEach(ReverbPresetName.all, id: \.0) { key, label in
                        Button(action: { binding(\.reverbPreset).wrappedValue = key; Haptics.changed() }) {
                            Text(label)
                                .font(.caption)
                                .foregroundColor(binding(\.reverbPreset).wrappedValue == key ? .black : Theme.inactive)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(binding(\.reverbPreset).wrappedValue == key ? Theme.orange : Theme.hairline)
                                .cornerRadius(8)
                        }
                    }
                }

                SectionTitle(text: "Character")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    Knob(value: floatBinding(\.reverbMix), range: 0...1, label: "Mix", step: 0.05,
                         toggleable: true, formatter: { String(format: "%.0f%%", $0 * 100) })
                    Knob(value: floatBinding(\.reverbDecay), range: 0...1, label: "Decay", step: 0.05,
                         toggleable: true, formatter: { String(format: "%.0f%%", $0 * 100) })
                    Knob(value: floatBinding(\.damp), range: 0...1, label: "Damp", step: 0.05,
                         toggleable: true, formatter: { String(format: "%.0f%%", $0 * 100) })
                }
                Text("Off (Direct) bypasses reverb entirely. Damp at 0 keeps the tail bright.")
                    .font(.caption2).foregroundColor(Theme.inactive)
            }
            .padding()
        }
    }
}

private struct DynamicsPage: View {
    let binding: (WritableKeyPath<DSPState, String>) -> Binding<String>
    let floatBinding: (WritableKeyPath<DSPState, Float>) -> Binding<Float>
    let doubleBinding: (WritableKeyPath<DSPState, Double>) -> Binding<Double>
    let boolBinding: (WritableKeyPath<DSPState, Bool>) -> Binding<Bool>
    let totalBoost: Float

    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlaybackController

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                SectionTitle(text: "ReplayGain")
                HStack(spacing: 8) {
                    ForEach([("off", "Off"), ("track", "Track"), ("album", "Album")], id: \.0) { key, label in
                        Button(action: { binding(\.replayGainMode).wrappedValue = key; Haptics.changed() }) {
                            Text(label)
                                .font(.caption)
                                .foregroundColor(binding(\.replayGainMode).wrappedValue == key ? .black : Theme.inactive)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(binding(\.replayGainMode).wrappedValue == key ? Theme.orange : Theme.hairline)
                                .cornerRadius(8)
                        }
                    }
                }
                Knob(value: Binding(
                    get: { Float(doubleBinding(\.replayGainTarget).wrappedValue) },
                    set: { doubleBinding(\.replayGainTarget).wrappedValue = Double($0) }
                ), range: -30...(-12), label: "Target LUFS", step: 0.5,
                   neutral: -18, toggleable: false,
                   formatter: { String(format: "%.1f LUFS", $0) })

                if let track = player.currentTrack, binding(\.replayGainMode).wrappedValue != "off" {
                    let gain = library.effectiveReplayGain(for: track)
                    Text("Track gain: \(gain.map { String(format: "%+.1f dB", $0) } ?? "not scanned — plays on first play")")
                        .font(.caption2).foregroundColor(Theme.inactive)
                }

                SectionTitle(text: "Limiter")
                OrangeToggle(isOn: boolBinding(\.limiterEnabled), label: "Enable brick-wall limiter")
                Knob(value: floatBinding(\.limiterThreshold), range: -24...0, label: "Threshold", step: 0.5,
                     neutral: -3, toggleable: false,
                     formatter: { String(format: "%.1f dB", $0) })

                VStack(spacing: 4) {
                    Text("ESTIMATED TOTAL BOOST").font(Theme.font(.label, size: 10, weight: .bold)).foregroundColor(Theme.inactive)
                    Text(String(format: "%+.1f dB", totalBoost))
                        .font(Theme.font(.mono, size: 22, weight: .bold))
                        .foregroundColor(Theme.orange)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))
            }
            .padding()
        }
    }
}

private struct DirectPage: View {
    let binding: (WritableKeyPath<DSPState, Bool>) -> Binding<Bool>
    let monitor: AudioRouteMonitor
    let totalBoost: Float
    let load: String

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: binding(\.direct).wrappedValue ? "bolt.fill" : "bolt")
                    .font(Theme.font(.ui, size: 42))
                    .foregroundColor(binding(\.direct).wrappedValue ? Theme.orange : Theme.inactive)
                Text("Direct bypass")
                    .font(.headline)
                    .foregroundColor(Theme.text)
                Text("Player → mixer. Every DSP node, ReplayGain and limiter are bypassed. Gapless and click-free ramps remain active.")
                    .font(.caption)
                    .foregroundColor(Theme.inactive)
                    .multilineTextAlignment(.center)
                OrangeToggle(isOn: binding(\.direct), label: "Direct mode")

                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(text: "This device")
                    infoRow("Output", monitor.info.outputRateLabel)
                    infoRow("Output latency", monitor.info.latencyLabel)
                    infoRow("I/O buffer", monitor.info.bufferLabel)
                    infoRow("Resampling", monitor.info.trackSampleRate > 0 ? monitor.info.resampleNote : "—")
                    infoRow("DSP load", load)
                    infoRow("Total boost", String(format: "%+.1f dB", totalBoost))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline))

                Text("iOS does not allow exclusive DAC access or reporting the Bluetooth codec. The PCM bitrate shown in Settings is an estimate.")
                    .font(.caption2).foregroundColor(Theme.inactive)
            }
            .padding()
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.caption).foregroundColor(Theme.inactive)
            Spacer()
            Text(value).font(.caption.weight(.semibold)).foregroundColor(Theme.text)
        }
    }

}
