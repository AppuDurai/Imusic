import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI

final class PlaybackController: ObservableObject {
    static let shared = PlaybackController()

    @Published var queue: [Track] = []
    @Published var currentIndex = 0
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var lyricsVisible = false
    @Published var sleepTimer: SleepTimer = .off
    @Published var speed: Float = 1.0
    @Published var lastError: String?

    private let engine = AudioEngine()
    private let library = LibraryStore.shared
    private let routeMonitor = AudioRouteMonitor.shared
    private var positionTimer: Timer?
    private var sleepWork: DispatchWorkItem?
    private var lastSavedSecond = -1
    private var didPreloadNext = false

    var currentTrack: Track? {
        queue.indices.contains(currentIndex) ? queue[currentIndex] : nil
    }

    var duration: TimeInterval { currentTrack?.duration ?? 0 }

    init() {
        engine.onFinish = { [weak self] in self?.trackDidFinish() }
        engine.onError = { [weak self] error in
            self?.lastError = error.localizedDescription
            NSLog("Audio engine error: \(error)")
        }
        setupCommands()
        setupInterruptionHandling()
        speed = library.dsp.speed
        applyAudioSettings()
        startPositionTimer()
        DispatchQueue.main.async { self.restorePlaybackState() }
    }

    // MARK: - Transport

    func play(track: Track, from tracks: [Track]? = nil) {
        if let tracks { queue = tracks }
        if let index = queue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = index
        } else {
            queue.insert(track, at: 0)
            currentIndex = 0
        }
        startCurrent()
    }

    func playAll(_ tracks: [Track], startingAt index: Int = 0) {
        guard !tracks.isEmpty else { return }
        queue = tracks
        currentIndex = min(max(0, index), tracks.count - 1)
        startCurrent()
    }

    func togglePlayPause() {
        guard currentTrack != nil else { return }
        if isPlaying {
            engine.pause()
            isPlaying = false
        } else {
            engine.resume()
            isPlaying = true
        }
        updateNowPlaying()
    }

    func next() {
        guard !queue.isEmpty else { return }
        if library.settings.shuffle {
            currentIndex = Int.random(in: 0..<queue.count)
        } else if currentIndex + 1 < queue.count {
            currentIndex += 1
        } else if library.settings.repeatMode == "all" {
            currentIndex = 0
        } else {
            engine.stop()
            isPlaying = false
            return
        }
        startCurrent()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        currentIndex = currentIndex > 0 ? currentIndex - 1 : queue.count - 1
        startCurrent()
    }

    func seek(to time: TimeInterval) {
        guard let track = currentTrack, let url = track.resolvedURL() else { return }
        engine.play(url: url,
                    start: max(0, min(time, track.duration)),
                    preferredSampleRate: preferredRate(for: track))
        currentTime = time
        didPreloadNext = false
        isPlaying = true
        updateNowPlaying()
    }

    private func preferredRate(for track: Track) -> Double {
        track.sampleRate >= 8000 ? track.sampleRate : 0
    }

    private func startCurrent() {
        guard let track = currentTrack, let url = track.resolvedURL() else { return }
        let start = library.settings.repeatMode == "one" ? 0 : (track.lastPosition < track.duration - 5 ? track.lastPosition : 0)
        engine.play(url: url, start: start, preferredSampleRate: preferredRate(for: track))
        currentTime = start
        lastSavedSecond = -1
        didPreloadNext = false
        isPlaying = true
        lastError = nil
        library.incrementPlayCount(track)
        routeMonitor.update(track: track)
        applyAudioSettings()
        persistState()
        updateNowPlaying()
        if library.effectiveReplayGain(for: track) == nil && library.dsp.replayGainMode != "off" {
            Task { await library.scanReplayGainIfNeeded(track: track) }
        }
    }

    private func trackDidFinish() {
        switch sleepTimer {
        case .endOfTrack:
            engine.stop()
            isPlaying = false
            setSleepTimer(.off)
            return
        default: break
        }
        if library.settings.repeatMode == "one" {
            seek(to: 0)
        } else {
            next()
        }
    }

    func addToQueue(_ tracks: [Track]) {
        queue.append(contentsOf: tracks)
        if queue.count == tracks.count { currentIndex = 0 }
        persistState()
    }

    func clearQueue() {
        engine.stop()
        queue.removeAll()
        currentIndex = 0
        isPlaying = false
        currentTime = 0
        persistState()
    }

    // MARK: - Audio settings

    var currentReplayGain: Float {
        guard let track = currentTrack, let gain = library.effectiveReplayGain(for: track) else { return 0 }
        return Float(gain)
    }

    func applyAudioSettings() {
        var dsp = library.dsp
        dsp.speed = speed
        engine.setDSP(dsp, replayGain: library.dsp.replayGainMode == "off" ? 0 : currentReplayGain)
    }

    func setSpeed(_ value: Float) {
        speed = value
        library.updateDSP { $0.speed = value }
        applyAudioSettings()
    }

    // MARK: - Persisted state

    func persistState() {
        let ids = queue.compactMap { $0.id }
        library.savePlaybackState(ids: ids, index: currentIndex, position: currentTime)
    }

    private func restorePlaybackState() {
        let state = library.loadPlaybackState()
        guard !state.ids.isEmpty else { return }
        let byID = Dictionary(uniqueKeysWithValues: library.tracks.compactMap { track -> (Int64, Track)? in
            guard let id = track.id else { return nil }
            return (id, track)
        })
        let restored = state.ids.compactMap { byID[$0] }
        guard !restored.isEmpty else { return }
        queue = restored
        currentIndex = min(max(0, state.index), restored.count - 1)
        currentTime = state.position
        updateNowPlaying()
    }

    // MARK: - Sleep timer

    func setSleepTimer(_ timer: SleepTimer) {
        sleepWork?.cancel()
        sleepWork = nil
        sleepTimer = timer
        switch timer {
        case .minutes(let minutes):
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.engine.pause()
                self.isPlaying = false
                self.sleepTimer = .off
                self.updateNowPlaying()
            }
            sleepWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(minutes) * 60, execute: work)
        default: break
        }
    }

    // MARK: - Timers and system events

    private func startPositionTimer() {
        positionTimer?.invalidate()
        positionTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.currentTime = self.engine.currentTime()
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] = self.currentTime

            let second = Int(self.currentTime)
            if second != self.lastSavedSecond, second % 10 == 0, let track = self.currentTrack {
                self.lastSavedSecond = second
                self.library.savePosition(track, seconds: self.currentTime)
            }

            // Gapless: prepare the next decoder two seconds ahead when rates match.
            if !self.didPreloadNext, self.duration > 0, self.currentTime > self.duration - 2,
               let nextTrack = self.nextTrackForPreload(),
               nextTrack.sampleRate == self.currentTrack?.sampleRate {
                self.engine.preload(url: nextTrack.resolvedURL() ?? URL(fileURLWithPath: ""))
                self.didPreloadNext = true
            }
        }
    }

    private func nextTrackForPreload() -> Track? {
        guard !queue.isEmpty else { return nil }
        if library.settings.shuffle { return queue.randomElement() }
        if currentIndex + 1 < queue.count { return queue[currentIndex + 1] }
        if library.settings.repeatMode == "all" { return queue.first }
        return nil
    }

    private func setupInterruptionHandling() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleInterruption),
                                               name: AVAudioSession.interruptionNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(routeChanged),
                                               name: AVAudioSession.routeChangeNotification,
                                               object: nil)
    }

    @objc private func routeChanged(_ notification: Notification) {
        routeMonitor.refresh()
        if AVAudioSession.sharedInstance().currentRoute.outputs.isEmpty, isPlaying {
            engine.pause()
            isPlaying = false
            updateNowPlaying()
        }
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            engine.pause()
        case .ended:
            let option = (info[AVAudioSessionInterruptionOptionKey] as? UInt).flatMap {
                AVAudioSession.InterruptionOptions(rawValue: $0)
            }
            if option?.contains(.shouldResume) == true && isPlaying {
                engine.resume()
            }
        @unknown default: break
        }
    }

    // MARK: - Lock screen / remote commands

    private func setupCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            if !self.isPlaying { self.togglePlayPause() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            if self.isPlaying { self.togglePlayPause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self,
                  let position = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(to: position.positionTime)
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.displayTitle,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(speed) : 0
        ]
        if let path = track.artworkPath, let image = UIImage(contentsOfFile: path) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
