import Foundation

/// Every DSP control in one serialisable value. 0 means off / neutral for effect dials.
struct DSPState: Codable, Equatable {
    var preamp: Float = 0                 // -24 ... +24 dB (0 = neutral)
    var bass: Float = 0                   // -12 ... +12 dB
    var treble: Float = 0                 // -12 ... +12 dB
    var eqEnabled: Bool = true
    var eqGains: [Float] = Array(repeating: 0, count: 10)

    var filterMode: String = "lp"         // lp / hp (cutoff 0 = off)
    var filterCutoff: Float = 0           // 0 ... 20000 Hz
    var filterQ: Float = 0.7              // 0.3 ... 6

    var preDelay: Float = 0               // 0 ... 250 ms
    var echoDelay: Float = 0              // 0 ... 1000 ms
    var echoFeedback: Float = 0           // 0 ... 0.9
    var echoMix: Float = 0                // 0 ... 1
    var fade: Float = 0                   // 0 ... 1 (wet fade)

    var reverbPreset: String = "off"      // off / auditorium / liveSmall / bigRoom / hall / plate / echo
    var reverbMix: Float = 0              // 0 ... 1
    var reverbDecay: Float = 0            // 0 ... 1
    var damp: Float = 0                   // 0 ... 1 (0 = bright, 1 = dark)

    var replayGainMode: String = "off"    // off / track / album
    var replayGainTarget: Double = -18
    var limiterEnabled: Bool = false
    var limiterThreshold: Float = -3      // dB

    var direct: Bool = false
    var speed: Float = 1.0

    static let `default` = DSPState()

    var isDirect: Bool { direct }

    var activeEffectCount: Int {
        var count = 0
        if abs(preamp) > 0.1 { count += 1 }
        if abs(bass) > 0.1 || abs(treble) > 0.1 { count += 1 }
        if eqEnabled && eqGains.contains(where: { abs($0) > 0.1 }) { count += 1 }
        if filterCutoff > 0 { count += 1 }
        if preDelay > 0 { count += 1 }
        if echoDelay > 0 || echoFeedback > 0 || echoMix > 0 { count += 1 }
        if reverbPreset != "off" || reverbMix > 0 { count += 1 }
        if damp > 0 { count += 1 }
        if limiterEnabled { count += 1 }
        return count
    }

    var loadLabel: String {
        switch activeEffectCount {
        case 0...2: return "Low"
        case 3...5: return "Medium"
        default: return "High — consider Direct"
        }
    }
}

extension DSPState {
    static func builtInPresets() -> [DSPPreset] {
        var result: [DSPPreset] = []

        func add(_ name: String, _ build: (inout DSPState) -> Void) {
            var state = DSPState.default
            build(&state)
            var preset = DSPPreset(id: nil, name: name, state: Data(), isBuiltIn: true)
            preset.dsp = state
            result.append(preset)
        }

        add("Direct") { $0.direct = true }
        add("Flat") { _ in }
        add("Auditorium") { $0.reverbPreset = "auditorium"; $0.reverbMix = 0.28; $0.reverbDecay = 0.45; $0.damp = 0.35 }
        add("Live Small Room") { $0.reverbPreset = "liveSmall"; $0.reverbMix = 0.20; $0.reverbDecay = 0.20; $0.damp = 0.30 }
        add("Big Room") { $0.reverbPreset = "bigRoom"; $0.reverbMix = 0.34; $0.reverbDecay = 0.65; $0.damp = 0.45 }
        add("Loud") { $0.preamp = 3; $0.bass = 2; $0.treble = 2; $0.limiterEnabled = true; $0.limiterThreshold = -6 }
        add("Bass Boost") { $0.bass = 7; $0.preamp = -2 }
        add("Treble Boost") { $0.treble = 7; $0.preamp = -2 }
        add("Echo") { $0.echoDelay = 320; $0.echoFeedback = 0.35; $0.echoMix = 0.30; $0.preDelay = 40; $0.reverbPreset = "echo"; $0.reverbMix = 0.18 }

        return result
    }
}

enum ReverbPresetName {
    static let all: [(String, String)] = [
        ("off", "Direct"),
        ("auditorium", "Auditorium"),
        ("liveSmall", "Live Small Room"),
        ("bigRoom", "Big Room"),
        ("hall", "Hall"),
        ("plate", "Plate"),
        ("echo", "Echo")
    ]

    static func label(_ key: String) -> String {
        all.first { $0.0 == key }?.1 ?? key
    }
}
