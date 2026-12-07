import Foundation
import SwiftUI

/// Owns the journal: persistence, processing (transcribe + reflect), streak, look-back.
@MainActor
final class JournalStore: ObservableObject {
    @Published private(set) var entries: [JournalEntry] = []
    @Published private(set) var lookback: MurmurLookback?
    @Published private(set) var lookbackLoading = false
    @Published var lookbackError: String?

    private let file: JSONFile<[JournalEntry]>
    private let lookbackFile: JSONFile<MurmurLookback>
    private var inFlight: Set<UUID> = []
    private var saveTask: Task<Void, Never>?

    static let onDeviceOnlyKey = "murmur.onDeviceOnly"
    static let reflectionsOffKey = "murmur.reflectionsOff"

    static var root: URL {
        let url = StillPaths.documents.appendingPathComponent("Murmur", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var audioDir: URL {
        let url = root.appendingPathComponent("audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    init() {
        file = JSONFile<[JournalEntry]>("entries.json", in: JournalStore.root)
        lookbackFile = JSONFile<MurmurLookback>("lookback.json", in: JournalStore.root)
        entries = (file.load() ?? []).sorted { $0.created > $1.created }
        if let lb = lookbackFile.load(), lb.weekID == MurmurLookback.currentWeekID() { lookback = lb }
        // Anything left "processing" from a previous run (app killed mid-way) gets picked up again.
        let stuck = entries.filter { $0.status == .processing }.map(\.id)
        if !stuck.isEmpty {
            Task { for id in stuck { await self.process(id) } }
        }
    }

    // MARK: Access

    func entry(_ id: UUID) -> JournalEntry? { entries.first { $0.id == id } }

    func audioURL(for e: JournalEntry) -> URL? {
        guard let name = e.audioFile else { return nil }
        return JournalStore.audioDir.appendingPathComponent(name)
    }

    var hasKey: Bool { AIClient.hackClub() != nil }

    private var reflectionsOn: Bool { !UserDefaults.standard.bool(forKey: Self.reflectionsOffKey) }
    private var onDeviceOnly: Bool { UserDefaults.standard.bool(forKey: Self.onDeviceOnlyKey) }

    /// Consecutive days with at least one entry, ending today (or yesterday if nothing yet today).
    var streak: Int {
        let cal = Calendar.current
        let days = Set(entries.map { Day.key($0.created) })
        guard !days.isEmpty else { return 0 }
        var cursor = Date()
        if !days.contains(Day.key(cursor)) {
            guard let y = cal.date(byAdding: .day, value: -1, to: cursor), days.contains(Day.key(y)) else { return 0 }
            cursor = y
        }
        var count = 0
        while days.contains(Day.key(cursor)) {
            count += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }

    var wroteToday: Bool { entries.contains { Calendar.current.isDateInToday($0.created) } }

    // MARK: Mutations

    func mutate(_ id: UUID, _ change: (inout JournalEntry) -> Void) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[i])
        scheduleSave()
    }

    func addVoice(id: UUID, url: URL, duration: TimeInterval, prompt: String?) {
        let e = JournalEntry(id: id, kind: .voice, status: .processing,
                             audioFile: url.lastPathComponent, duration: duration, prompt: prompt,
                             note: duration > 600 ? "Long note: this can take a minute or two." : nil)
        entries.insert(e, at: 0)
        saveNow()
        Task { await process(id) }
    }

    @discardableResult
    func addWritten(text: String, prompt: String?) -> UUID {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = JournalEntry(kind: .written, status: .processing,
                             title: MurmurFormat.localTitle(from: trimmed),
                             transcript: trimmed, prompt: prompt)
        entries.insert(e, at: 0)
        saveNow()
        Task { await process(e.id) }
        return e.id
    }

    func delete(_ id: UUID) {
        guard let e = entry(id) else { return }
        if let url = audioURL(for: e) { try? FileManager.default.removeItem(at: url) }
        entries.removeAll { $0.id == id }
        saveNow()
    }

    // MARK: Processing

    /// Voice: Hack Club AI (audio in, everything out) → else Apple speech + text reflection.
    /// Written: text reflection only.
    func process(_ id: UUID) async {
        guard !inFlight.contains(id), let start = entry(id) else { return }
        inFlight.insert(id)
        defer { inFlight.remove(id) }
        mutate(id) { $0.status = .processing }

        let client = reflectionsOn ? AIClient.hackClub() : nil
        var aiError: String?

        // 1. One-shot audio call.
        if start.kind == .voice, let client, !onDeviceOnly, let url = audioURL(for: start) {
            do {
                let r = try await MurmurAI.fromAudio(client, url: url, prompt: start.prompt)
                let transcript = (r.transcript ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !transcript.isEmpty || !(r.reflection ?? "").isEmpty {
                    mutate(id) { e in
                        e.transcript = transcript
                        self.apply(r, to: &e)
                        e.status = .ready
                        e.note = transcript.isEmpty ? "No speech was detected." : nil
                    }
                    saveNow()
                    return
                }
            } catch {
                aiError = error.localizedDescription
            }
        }

        // 2. Transcribe on this iPhone if we still have no text.
        if start.kind == .voice, (entry(id)?.transcript ?? "").isEmpty {
            guard let url = audioURL(for: start) else {
                mutate(id) { $0.status = .failed; $0.note = "Audio file is missing." }
                saveNow()
                return
            }
            do {
                let text = try await MurmurTranscriber.transcribe(url)
                mutate(id) { e in
                    e.transcript = text
                    if e.title.isEmpty { e.title = MurmurFormat.localTitle(from: text) }
                    e.note = text.isEmpty ? "No speech was detected." : "Transcribed on this iPhone."
                }
            } catch {
                let local = error.localizedDescription
                mutate(id) { e in
                    e.status = .failed
                    e.note = [aiError.map { "AI: \($0)" }, "On-device: \(local)"].compactMap { $0 }.joined(separator: "\n")
                }
                saveNow()
                return
            }
        }

        // 3. Text reflection.
        guard let current = entry(id) else { return }
        let text = current.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            mutate(id) { $0.status = .ready }
            saveNow()
            return
        }
        guard let client else {
            mutate(id) { e in
                e.status = .needsReflection
                if e.note == nil || e.kind == .written {
                    e.note = self.reflectionsOn ? "Add a Hack Club AI key in Settings to get reflections." : nil
                }
            }
            saveNow()
            return
        }
        do {
            let r = try await MurmurAI.fromText(client, text: text, prompt: current.prompt)
            mutate(id) { e in
                self.apply(r, to: &e)
                e.status = .ready
            }
        } catch {
            mutate(id) { e in
                e.status = .needsReflection
                e.note = "Reflection failed: \(error.localizedDescription)"
            }
        }
        saveNow()
    }

    /// "Reflect" / "Reflect again" from the detail screen.
    func reflect(_ id: UUID) async {
        guard let e = entry(id) else { return }
        if e.kind == .voice && e.transcript.isEmpty {
            await process(id)
            return
        }
        guard let client = AIClient.hackClub() else {
            mutate(id) { $0.note = "Add a Hack Club AI key in Settings to get reflections." }
            return
        }
        guard !inFlight.contains(id) else { return }
        inFlight.insert(id)
        defer { inFlight.remove(id) }
        let previous = e.status
        mutate(id) { $0.status = .processing }
        do {
            let r = try await MurmurAI.fromText(client, text: e.transcript, prompt: e.prompt)
            mutate(id) { x in
                x.reflection = r.reflection ?? x.reflection
                x.question = r.question ?? x.question
                if !r.tags.isEmpty { x.tags = r.tags }
                if x.title.isEmpty || x.title == MurmurFormat.localTitle(from: x.transcript), let t = r.title, !t.isEmpty { x.title = t }
                if x.mood == nil { x.mood = r.mood }
                x.status = .ready
                x.note = nil
            }
        } catch {
            mutate(id) { x in
                x.status = previous == .processing ? .needsReflection : previous
                x.note = "Reflection failed: \(error.localizedDescription)"
            }
        }
        saveNow()
    }

    private func apply(_ r: MurmurReflection, to e: inout JournalEntry) {
        if let t = r.title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            e.title = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”."))
        } else if e.title.isEmpty {
            e.title = MurmurFormat.localTitle(from: e.transcript)
        }
        if let s = r.reflection, !s.isEmpty { e.reflection = s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let q = r.question, !q.isEmpty { e.question = q.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !r.tags.isEmpty { e.tags = r.tags }
        if e.mood == nil { e.mood = r.mood }
    }

    // MARK: Look-back

    var weekEntries: [JournalEntry] {
        let since = Date().addingTimeInterval(-7 * 86400)
        return entries.filter { $0.created >= since && !($0.transcript.isEmpty && $0.reflection.isEmpty) }
    }

    func loadLookback(force: Bool = false) async {
        let week = MurmurLookback.currentWeekID()
        if !force, let lb = lookback, lb.weekID == week, lb.entryCount == weekEntries.count { return }
        let items = weekEntries
        guard !items.isEmpty else {
            lookbackError = "Nothing from the last seven days yet. Record a note first."
            return
        }
        guard let client = AIClient.hackClub() else {
            lookbackError = "Add a Hack Club AI key in Settings to see your week."
            return
        }
        lookbackLoading = true
        lookbackError = nil
        defer { lookbackLoading = false }
        do {
            let r = try await MurmurAI.lookback(client, entries: items)
            let lb = MurmurLookback(weekID: week, themes: r.themes, summary: r.summary,
                                    encouragement: r.encouragement, entryCount: items.count)
            lookback = lb
            lookbackFile.save(lb)
        } catch {
            lookbackError = error.localizedDescription
        }
    }

    // MARK: Saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        file.save(entries)
    }
}
