import AVFoundation
import AudioToolbox
import Foundation

/// Thin wrapper around Apple's Dynamics Processor Audio Unit (no dedicated AVAudioUnit subclass exists).
final class LimiterNode: AVAudioUnitEffect {
    convenience init() {
        let description = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        self.init(audioComponentDescription: description)
    }

    private func setParameter(_ address: AUParameterAddress, _ value: Float) {
        auAudioUnit.parameterTree?.parameter(withAddress: address)?.value = value
    }

    private func parameterValue(_ address: AUParameterAddress) -> Float {
        auAudioUnit.parameterTree?.parameter(withAddress: address)?.value ?? 0
    }

    var bypass: Bool {
        get { auAudioUnit.shouldBypassEffect }
        set { auAudioUnit.shouldBypassEffect = newValue }
    }

    var threshold: Float {
        get { parameterValue(0) }
        set { setParameter(0, newValue) }
    }

    var headRoom: Float {
        get { parameterValue(1) }
        set { setParameter(1, newValue) }
    }

    var attackTime: Float {
        get { parameterValue(4) }
        set { setParameter(4, newValue) }
    }

    var releaseTime: Float {
        get { parameterValue(5) }
        set { setParameter(5, newValue) }
    }

    var compressionRatio: Float {
        get { parameterValue(2) }
        set { setParameter(2, newValue) }
    }
}

/// Streaming decoder: turns AVAssetReader output into fixed-size PCM chunks.
final class PCMDecoder {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let format: AVAudioFormat
    private var pending: AVAudioPCMBuffer?
    private(set) var isFinished = false

    init(url: URL, format: AVAudioFormat, start: TimeInterval = 0) throws {
        let asset = AVAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first else {
            throw NSError(domain: "Imusic", code: 1, userInfo: [NSLocalizedDescriptionKey: "No audio track"])
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputFormat: format)
        output.alwaysCopiesSampleData = true
        if start > 0 {
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime.positiveInfinity)
        }
        reader.add(output)
        guard reader.startReading() else {
            throw reader.error ?? NSError(domain: "Imusic", code: 2, userInfo: nil)
        }
        self.reader = reader
        self.output = output
        self.format = format
    }

    func nextBuffer(seconds: Double = 0.4) -> AVAudioPCMBuffer? {
        let target = AVAudioFrameCount(seconds * format.sampleRate)
        guard let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: target) else { return nil }

        func append(_ source: AVAudioPCMBuffer) {
            let available = Int(source.frameLength)
            let needed = Int(target) - Int(result.frameLength)
            let count = min(available, needed)
            if count > 0, let src = source.floatChannelData, let dst = result.floatChannelData {
                for ch in 0..<Int(format.channelCount) {
                    memcpy(dst[ch], src[ch], count * MemoryLayout<Float>.size)
                }
                result.frameLength += AVAudioFrameCount(count)
            }
            if count < available {
                let restLength = available - count
                if let rest = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(restLength)),
                   let src = source.floatChannelData, let dst = rest.floatChannelData {
                    for ch in 0..<Int(format.channelCount) {
                        memcpy(dst[ch], src[ch] + count, restLength * MemoryLayout<Float>.size)
                    }
                    rest.frameLength = AVAudioFrameCount(restLength)
                    pending = rest
                }
            } else {
                pending = nil
            }
        }

        if let buffered = pending { append(buffered) }
        while result.frameLength < target {
            guard let sampleBuffer = output.copyNextSampleBuffer() else {
                isFinished = true
                break
            }
            guard let pcm = PCMBufferConverter.buffer(from: sampleBuffer, format: format) else { continue }
            append(pcm)
        }
        return result.frameLength > 0 ? result : nil
    }
}

/// Graph:
/// player → preamp → tone → 10-band EQ → filter → dry ───────────────→ pitch → limiter → mixer
///                                        └→ pre-delay → echo → reverb → damp → wet ─┘
final class AudioEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let decodeQueue = DispatchQueue(label: "imusic.decode", qos: .userInitiated)

    private var preampEQ: AVAudioUnitEQ?
    private var toneEQ: AVAudioUnitEQ?
    private var parametricEQ: AVAudioUnitEQ?
    private var filterEQ: AVAudioUnitEQ?
    private var preDelayNode: AVAudioUnitDelay?
    private var echoNode: AVAudioUnitDelay?
    private var reverbNode: AVAudioUnitReverb?
    private var dampEQ: AVAudioUnitEQ?
    private var dryGain: AVAudioUnitEQ?
    private var wetGain: AVAudioUnitEQ?
    private var limiterNode: LimiterNode?
    private var pitchNode: AVAudioUnitTimePitch?
    private var attachedDSPNodes: [AVAudioNode] = []

    private var decoder: PCMDecoder?
    private var preloaded: (url: URL, decoder: PCMDecoder)?
    private var generation = 0
    private var startOffset: TimeInterval = 0
    private var finishPending = false
    private var currentURL: URL?
    private var currentDSP = DSPState.default
    private var replayGainDb: Float = 0
    private var isDirect = false

    var onFinish: (() -> Void)?
    var onError: ((Error) -> Void)?

    var isPlaying: Bool { player.isPlaying }

    init() {
        engine.attach(player)
        configureSession()
        rebuildGraph(direct: false)
    }

    // MARK: - Session and graph

    private func configureSession(preferredRate: Double = 0) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        if preferredRate > 0 { try? session.setPreferredSampleRate(preferredRate) }
        try? session.setActive(true, options: [])
    }

    func actualOutputSampleRate() -> Double { AVAudioSession.sharedInstance().sampleRate }

    private func rebuildGraph(direct: Bool) {
        if engine.isRunning { engine.stop() }
        engine.disconnectNodeOutput(player)
        engine.disconnectNodeInput(engine.mainMixerNode)
        for node in attachedDSPNodes { engine.detach(node) }
        attachedDSPNodes.removeAll()
        preampEQ = nil; toneEQ = nil; parametricEQ = nil; filterEQ = nil
        preDelayNode = nil; echoNode = nil; reverbNode = nil; dampEQ = nil
        dryGain = nil; wetGain = nil; limiterNode = nil; pitchNode = nil

        if direct {
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            isDirect = true
            return
        }

        let preamp = AVAudioUnitEQ(numberOfBands: 1)
        let tone = AVAudioUnitEQ(numberOfBands: 2)
        let parametric = AVAudioUnitEQ(numberOfBands: 10)
        let filter = AVAudioUnitEQ(numberOfBands: 2)
        let preDelay = AVAudioUnitDelay()
        let echo = AVAudioUnitDelay()
        let reverb = AVAudioUnitReverb()
        let damp = AVAudioUnitEQ(numberOfBands: 1)
        let dry = AVAudioUnitEQ(numberOfBands: 1)
        let wet = AVAudioUnitEQ(numberOfBands: 1)
        let limiter = LimiterNode()
        let pitch = AVAudioUnitTimePitch()

        let nodes: [AVAudioNode] = [preamp, tone, parametric, filter, preDelay, echo, reverb, damp, dry, wet, limiter, pitch]
        for node in nodes {
            engine.attach(node)
            attachedDSPNodes.append(node)
        }
        engine.connect(player, to: preamp, format: nil)
        engine.connect(preamp, to: tone, format: nil)
        engine.connect(tone, to: parametric, format: nil)
        engine.connect(parametric, to: filter, format: nil)
        engine.connect(filter, to: dry, format: nil)
        engine.connect(dry, to: pitch, format: nil)
        engine.connect(filter, to: preDelay, format: nil)
        engine.connect(preDelay, to: echo, format: nil)
        engine.connect(echo, to: reverb, format: nil)
        engine.connect(reverb, to: damp, format: nil)
        engine.connect(damp, to: wet, format: nil)
        engine.connect(wet, to: pitch, format: nil)
        engine.connect(pitch, to: limiter, format: nil)
        engine.connect(limiter, to: engine.mainMixerNode, format: nil)

        preampEQ = preamp; toneEQ = tone; parametricEQ = parametric; filterEQ = filter
        preDelayNode = preDelay; echoNode = echo; reverbNode = reverb; dampEQ = damp
        dryGain = dry; wetGain = wet; limiterNode = limiter; pitchNode = pitch
        isDirect = false
        applyDSP()
    }

    // MARK: - DSP parameters

    func setDSP(_ dsp: DSPState, replayGain: Float) {
        if dsp.direct != isDirect { rebuildGraph(direct: dsp.direct) }
        currentDSP = dsp
        replayGainDb = replayGain
        if isDirect {
            player.volume = 1
        } else {
            applyDSP()
        }
    }

    private func applyDSP() {
        let dsp = currentDSP
        preampEQ?.globalGain = dsp.preamp + replayGainDb

        toneEQ?.bands[0].filterType = .lowShelf
        toneEQ?.bands[0].frequency = 180
        toneEQ?.bands[0].gain = dsp.bass
        toneEQ?.bands[0].bypass = abs(dsp.bass) < 0.05
        toneEQ?.bands[1].filterType = .highShelf
        toneEQ?.bands[1].frequency = 4000
        toneEQ?.bands[1].gain = dsp.treble
        toneEQ?.bands[1].bypass = abs(dsp.treble) < 0.05

        parametricEQ?.bypass = !dsp.eqEnabled
        for (index, gain) in dsp.eqGains.prefix(10).enumerated() {
            let band = parametricEQ?.bands[index]
            band?.filterType = .parametric
            band?.frequency = Float(EQProcessor.frequencies[index])
            band?.bandwidth = 1.0
            band?.gain = gain
            band?.bypass = !dsp.eqEnabled
        }

        if dsp.filterCutoff > 0 {
            filterEQ?.bands[0].filterType = dsp.filterMode == "hp" ? .highPass : .lowPass
            filterEQ?.bands[0].frequency = dsp.filterCutoff
            filterEQ?.bands[0].bandwidth = 1 / max(0.3, dsp.filterQ)
            filterEQ?.bands[0].bypass = false
        } else {
            filterEQ?.bands[0].bypass = true
        }
        filterEQ?.bands[1].bypass = true

        preDelayNode?.delayTime = dsp.preDelay / 1000
        preDelayNode?.wetDryMix = 100
        preDelayNode?.bypass = dsp.preDelay <= 0

        echoNode?.delayTime = dsp.echoDelay / 1000
        echoNode?.feedback = dsp.echoFeedback * 100
        echoNode?.lowPassCutoff = 8000
        echoNode?.wetDryMix = 100
        echoNode?.bypass = dsp.echoDelay <= 0 && dsp.echoFeedback <= 0

        if dsp.reverbPreset != "off", let reverbNode {
            switch dsp.reverbPreset {
            case "auditorium": reverbNode.loadFactoryPreset(.mediumHall)
            case "liveSmall": reverbNode.loadFactoryPreset(.smallRoom)
            case "bigRoom": reverbNode.loadFactoryPreset(.largeRoom)
            case "hall": reverbNode.loadFactoryPreset(.largeHall)
            case "plate": reverbNode.loadFactoryPreset(.plate)
            case "echo": reverbNode.loadFactoryPreset(.mediumRoom)
            default: reverbNode.loadFactoryPreset(.smallRoom)
            }
            reverbNode.wetDryMix = 100
        }
        reverbNode?.bypass = dsp.reverbPreset == "off" || dsp.reverbMix <= 0

        let cutoff = max(800, 20000 - dsp.damp * 19200)
        dampEQ?.bands[0].filterType = .lowPass
        dampEQ?.bands[0].frequency = cutoff
        dampEQ?.bands[0].bypass = dsp.damp <= 0

        let wet = min(1, max(dsp.echoMix, dsp.reverbMix))
        wetGain?.globalGain = wet * (1 - 0.4 * dsp.fade)
        dryGain?.globalGain = 1 - 0.25 * wet

        limiterNode?.bypass = !dsp.limiterEnabled
        limiterNode?.threshold = dsp.limiterThreshold
        limiterNode?.headRoom = 0
        limiterNode?.attackTime = 0.003
        limiterNode?.releaseTime = 0.15
        limiterNode?.compressionRatio = 20

        pitchNode?.rate = dsp.speed
    }

    // MARK: - Transport

    func play(url: URL, start: TimeInterval = 0, preferredSampleRate: Double = 0) {
        stop()
        generation += 1
        currentURL = url
        startOffset = max(0, start)
        finishPending = false
        configureSession(preferredRate: preferredSampleRate)
        do {
            let format = engine.mainMixerNode.outputFormat(forBus: 0)
            let decoder: PCMDecoder
            if let preloaded, preloaded.url == url {
                decoder = preloaded.decoder
                self.preloaded = nil
            } else {
                decoder = try PCMDecoder(url: url, format: format, start: startOffset)
            }
            self.decoder = decoder
            if !engine.isRunning { try engine.start() }
            player.play()
            fadeIn(gen: generation)
            fill(gen: generation, count: 3)
        } catch {
            onError?(error)
        }
    }

    func preload(url: URL) {
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        guard let decoder = try? PCMDecoder(url: url, format: format, start: 0) else { return }
        preloaded = (url, decoder)
    }

    func pause() {
        let gen = generation
        fadeOut(gen: gen) { [weak self] in
            guard let self, gen == self.generation else { return }
            self.player.pause()
        }
    }

    func resume() {
        if !engine.isRunning { try? engine.start() }
        player.play()
        fadeIn(gen: generation)
    }

    func stop() {
        generation += 1
        player.stop()
        decoder = nil
        finishPending = false
        startOffset = 0
    }

    func seek(to time: TimeInterval, preferredSampleRate: Double = 0) {
        guard let url = currentURL else { return }
        play(url: url, start: time, preferredSampleRate: preferredSampleRate)
    }

    func currentTime() -> TimeInterval {
        guard let time = player.currentTime, time.sampleTime > 0 else { return startOffset }
        return startOffset + Double(time.sampleTime) / time.sampleRate
    }

    private func fadeIn(gen: Int) {
        player.volume = 0
        for step in 1...3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01 * Double(step)) { [weak self] in
                guard let self, gen == self.generation else { return }
                self.player.volume = Float(step) / 3
            }
        }
    }

    private func fadeOut(gen: Int, completion: @escaping () -> Void) {
        for step in stride(from: 3, through: 0, by: -1) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01 * Double(3 - step)) { [weak self] in
                guard let self, gen == self.generation else { return }
                self.player.volume = Float(step) / 3
                if step == 0 { completion() }
            }
        }
    }

    private func fill(gen: Int, count: Int) {
        decodeQueue.async { [weak self] in
            guard let self else { return }
            for _ in 0..<count {
                guard gen == self.generation else { return }
                guard let buffer = self.decoder?.nextBuffer() else {
                    if self.decoder?.isFinished == true { self.finishPending = true }
                    return
                }
                self.player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: { [weak self] in
                    guard let self, gen == self.generation else { return }
                    if self.finishPending {
                        self.finishPending = false
                        DispatchQueue.main.async { self.onFinish?() }
                    } else {
                        self.fill(gen: gen, count: 1)
                    }
                })
            }
        }
    }
}
