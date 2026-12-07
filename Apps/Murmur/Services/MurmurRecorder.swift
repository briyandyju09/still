import Foundation
import AVFoundation
import Combine
import UIKit

/// Records AAC m4a (mono, 16 kHz, ~32 kbps) into Documents/Murmur/audio.
/// Keeps recording while locked (UIBackgroundModes: audio). Interruptions pause the take.
@MainActor
final class MurmurRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    enum State: Equatable {
        case idle
        case needsPermission
        case denied
        case recording
        case paused
        case finished
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    /// Recent normalised levels (0...1), newest last.
    @Published private(set) var levels: [CGFloat] = Array(repeating: 0, count: MurmurRecorder.levelCount)
    @Published private(set) var interrupted = false

    static let levelCount = 44

    private(set) var fileURL: URL?
    private var recorder: AVAudioRecorder?
    private var ticker: AnyCancellable?
    private var observers: Set<AnyCancellable> = []
    private var accumulated: TimeInterval = 0
    private var segmentStart: Date?

    var isActive: Bool { state == .recording || state == .paused }

    override init() {
        super.init()
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.handleInterruption(note) }
            .store(in: &observers)
    }

    // MARK: Permission

    func start(id: UUID) async {
        guard state == .idle || state == .needsPermission else { return }
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .denied:
            state = .denied
            return
        case .undetermined:
            state = .needsPermission
            let granted = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                session.requestRecordPermission { ok in cont.resume(returning: ok) }
            }
            guard granted else { state = .denied; return }
        default:
            break
        }
        begin(id: id)
    }

    private func begin(id: UUID) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            state = .failed("Couldn't start the microphone: \(error.localizedDescription)")
            return
        }

        let dir = JournalStore.audioDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(id.uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        do {
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.delegate = self
            r.isMeteringEnabled = true
            guard r.prepareToRecord(), r.record() else {
                state = .failed("The recorder didn't start. Try again.")
                return
            }
            recorder = r
            fileURL = url
            accumulated = 0
            segmentStart = Date()
            elapsed = 0
            state = .recording
            UIApplication.shared.isIdleTimerDisabled = true
            startTicker()
            Haptics.thud()
        } catch {
            state = .failed("Couldn't create the recording: \(error.localizedDescription)")
        }
    }

    // MARK: Controls

    func pause() {
        guard state == .recording, let r = recorder else { return }
        r.pause()
        if let s = segmentStart { accumulated += Date().timeIntervalSince(s) }
        segmentStart = nil
        elapsed = accumulated
        state = .paused
        Haptics.tap()
    }

    func resume() {
        guard state == .paused, let r = recorder else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if r.record() {
            segmentStart = Date()
            interrupted = false
            state = .recording
            Haptics.tap()
        } else {
            state = .failed("Couldn't resume recording. Your note so far is saved if you stop now.")
        }
    }

    func toggle() { state == .recording ? pause() : resume() }

    /// Stops and returns the file + duration, or nil if nothing usable was recorded.
    func stop() -> (url: URL, duration: TimeInterval)? {
        guard let r = recorder, let url = fileURL else { return nil }
        if let s = segmentStart { accumulated += Date().timeIntervalSince(s) }
        segmentStart = nil
        let measured = r.currentTime
        r.stop()
        finishSession()
        state = .finished
        let duration = max(accumulated, measured)
        elapsed = duration
        recorder = nil
        Haptics.success()
        guard duration >= 0.5, FileManager.default.fileExists(atPath: url.path) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return (url, duration)
    }

    /// Throws the take away.
    func discard() {
        recorder?.stop()
        recorder?.deleteRecording()
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
        recorder = nil
        fileURL = nil
        finishSession()
        state = .idle
        elapsed = 0
        levels = Array(repeating: 0, count: Self.levelCount)
    }

    private func finishSession() {
        ticker?.cancel()
        ticker = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Metering

    private func startTicker() {
        ticker = Timer.publish(every: 0.08, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard let r = recorder else { return }
        if state == .recording {
            if let s = segmentStart { elapsed = accumulated + Date().timeIntervalSince(s) }
            r.updateMeters()
            let db = r.averagePower(forChannel: 0)            // -160 ... 0
            let clamped = max(-50, min(0, db))
            let level = CGFloat(pow(10, clamped / 20))         // 0.003 ... 1
            let shaped = min(1, max(0.04, sqrt(level) * 1.25))
            levels.append(shaped)
        } else {
            levels.append(0.04)
        }
        if levels.count > Self.levelCount { levels.removeFirst(levels.count - Self.levelCount) }
    }

    // MARK: Interruptions

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            if state == .recording {
                if let s = segmentStart { accumulated += Date().timeIntervalSince(s) }
                segmentStart = nil
                elapsed = accumulated
                state = .paused
                interrupted = true
            }
        case .ended:
            // Stay paused; the user decides when to continue.
            break
        @unknown default:
            break
        }
    }

    // MARK: AVAudioRecorderDelegate

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let message = error?.localizedDescription ?? "Encoding error"
        Task { @MainActor in
            self.state = .failed("Recording stopped: \(message)")
            self.finishSession()
        }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        guard !flag else { return }
        Task { @MainActor in
            if self.state == .recording || self.state == .paused {
                self.state = .failed("Recording ended unexpectedly. What was captured is kept if you stop.")
            }
        }
    }
}
