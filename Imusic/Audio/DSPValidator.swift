import Foundation

struct DSPWarning: Identifiable, Equatable {
    let id: String
    let message: String

    init(_ id: String, _ message: String) {
        self.id = id
        self.message = message
    }
}

/// Only reports states that genuinely degrade sound or risk distortion.
enum DSPValidator {
    static func warnings(for dsp: DSPState, replayGainGain: Float) -> [DSPWarning] {
        guard !dsp.direct else { return [] }
        var result: [DSPWarning] = []

        let positiveEQ = dsp.eqEnabled ? (dsp.eqGains.max() ?? 0) : 0
        let toneBoost = max(0, dsp.bass) + max(0, dsp.treble)
        let wetContribution = dsp.reverbMix * 3 + dsp.echoMix * 2
        let totalBoost = dsp.preamp + positiveEQ + toneBoost + max(0, replayGainGain) + wetContribution

        if totalBoost > 6 && !dsp.limiterEnabled {
            result.append(DSPWarning(
                "clipping",
                String(format: "Total boost %+.1f dB without limiter — clipping risk. Lower preamp or enable the limiter.", totalBoost)
            ))
        }
        if dsp.limiterEnabled && dsp.limiterThreshold > -(totalBoost) + 3 {
            result.append(DSPWarning(
                "pumping",
                "Limiter threshold is too high for this boost — audible pumping or distortion."
            ))
        }
        if dsp.bass > 5 && dsp.filterCutoff > 0 && dsp.filterCutoff < 220 && dsp.filterMode == "lp" {
            result.append(DSPWarning("muddy", "High bass with a low low-pass cutoff will sound muddy."))
        }
        if dsp.echoFeedback > 0.7 || (dsp.echoMix > 0.5 && dsp.reverbMix > 0.5) {
            result.append(DSPWarning("smear", "Heavy echo plus reverb smears detail. Raise damp or lower the mixes."))
        }
        if dsp.damp < 0.15 && dsp.reverbDecay > 0.7 && dsp.reverbMix > 0.3 {
            result.append(DSPWarning("harsh", "Long reverb with almost no damp gives a harsh, brittle tail."))
        }
        if dsp.reverbMix > 0.9 {
            result.append(DSPWarning("washy", "Reverb mix near 100% buries the dry signal and loses clarity."))
        }
        return result
    }
}
