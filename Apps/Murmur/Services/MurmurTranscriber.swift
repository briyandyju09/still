import Foundation
import AVFoundation
import Speech

enum MurmurTranscriberError: LocalizedError {
    case notAuthorized
    case unavailable
    case export

    var errorDescription: String? {
        switch self {
        case .notAuthorized: return "Speech recognition is off for Murmur. Turn it on in Settings › Privacy › Speech Recognition."
        case .unavailable: return "Apple speech recognition isn't available right now (it needs a connection on this iPhone)."
        case .export: return "Couldn't prepare the audio for transcription."
        }
    }
}

/// On-device fallback using Apple's speech recogniser. On an iPhone 7 this runs through
/// Apple's servers (no on-device model for A10), which caps each request at about a minute,
/// so longer notes are cut into ~50 s pieces and transcribed one after another.
enum MurmurTranscriber {
    private static let chunk: Double = 50

    static func authorize() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        default:
            return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                SFSpeechRecognizer.requestAuthorization { status in
                    cont.resume(returning: status == .authorized)
                }
            }
        }
    }

    static func transcribe(_ url: URL) async throws -> String {
        guard await authorize() else { throw MurmurTranscriberError.notAuthorized }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer(),
              recognizer.isAvailable else { throw MurmurTranscriberError.unavailable }

        let asset = AVURLAsset(url: url)
        let total = CMTimeGetSeconds(asset.duration)
        guard total.isFinite, total > chunk + 5 else {
            return try await recognize(recognizer, url: url)
        }

        var pieces: [String] = []
        var start: Double = 0
        let tmp = FileManager.default.temporaryDirectory
        while start < total {
            let length = min(chunk, total - start)
            if length < 0.5 { break }
            let out = tmp.appendingPathComponent("murmur-chunk-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: out) }
            try await export(asset: asset, start: start, length: length, to: out)
            let text = try await recognize(recognizer, url: out)
            if !text.isEmpty { pieces.append(text) }
            start += chunk
        }
        return pieces.joined(separator: " ")
    }

    private final class Once {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    private static func recognize(_ recognizer: SFSpeechRecognizer, url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            let request = SFSpeechURLRecognitionRequest(url: url)
            request.shouldReportPartialResults = false
            if #available(iOS 16.0, *) { request.addsPunctuation = true }
            let once = Once()
            _ = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    if once.claim() { cont.resume(returning: result.bestTranscription.formattedString) }
                } else if let error {
                    guard once.claim() else { return }
                    // "No speech detected" is not a failure, just silence.
                    let ns = error as NSError
                    if ns.domain == "kAFAssistantErrorDomain" && (ns.code == 1110 || ns.code == 203) {
                        cont.resume(returning: "")
                    } else {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    private static func export(asset: AVAsset, start: Double, length: Double, to url: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw MurmurTranscriberError.export
        }
        session.outputURL = url
        session.outputFileType = .m4a
        session.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                        duration: CMTime(seconds: length, preferredTimescale: 600))
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously {
                if session.status == .completed {
                    cont.resume()
                } else {
                    cont.resume(throwing: session.error ?? MurmurTranscriberError.export)
                }
            }
        }
    }
}
