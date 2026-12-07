import Foundation
import AVFoundation
import Combine

/// Plays one voice note with a scrubbable position.
@MainActor
final class MurmurPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: TimeInterval = 0
    @Published var current: TimeInterval = 0
    @Published private(set) var loadError: String?

    private var player: AVAudioPlayer?
    private var ticker: AnyCancellable?
    private var loadedURL: URL?
    private var scrubbing = false

    func load(_ url: URL?) {
        guard let url, url != loadedURL else { return }
        stop()
        loadedURL = url
        guard FileManager.default.fileExists(atPath: url.path) else {
            loadError = "Audio file is missing."
            return
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.prepareToPlay()
            player = p
            duration = p.duration
            current = 0
            loadError = nil
        } catch {
            loadError = "Couldn't open the audio."
        }
    }

    func toggle() {
        guard let p = player else { return }
        if p.isPlaying {
            p.pause()
            isPlaying = false
            ticker?.cancel()
        } else {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio)
            try? session.setActive(true)
            if p.currentTime >= p.duration - 0.05 { p.currentTime = 0 }
            p.play()
            isPlaying = true
            ticker = Timer.publish(every: 0.1, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in
                    guard let self, let p = self.player, !self.scrubbing else { return }
                    self.current = p.currentTime
                }
        }
        Haptics.tap()
    }

    func beginScrub() { scrubbing = true }

    func endScrub() {
        scrubbing = false
        guard let p = player else { return }
        p.currentTime = min(max(0, current), p.duration)
    }

    func skip(_ seconds: TimeInterval) {
        guard let p = player else { return }
        p.currentTime = min(max(0, p.currentTime + seconds), p.duration)
        current = p.currentTime
    }

    func stop() {
        player?.stop()
        player = nil
        ticker?.cancel()
        ticker = nil
        isPlaying = false
        current = 0
        duration = 0
        loadedURL = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.ticker?.cancel()
            self.current = self.duration
        }
    }
}
