import Foundation

enum MurmurMood: String, Codable, CaseIterable, Identifiable {
    case low, flat, okay, good, bright

    var id: String { rawValue }
    var level: Int { (MurmurMood.allCases.firstIndex(of: self) ?? 0) + 1 }
    var label: String { rawValue.capitalized }

    static func from(_ raw: String?) -> MurmurMood? {
        guard let raw else { return nil }
        return MurmurMood(rawValue: raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

struct JournalEntry: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case voice, written }
    enum Status: String, Codable {
        /// Transcript + reflection done.
        case ready
        /// Being transcribed / reflected right now.
        case processing
        /// Has text but no reflection yet (no key, AI off, or AI failed). Can "Reflect".
        case needsReflection
        /// Could not transcribe at all. Audio is kept; can retry.
        case failed
    }

    var id: UUID
    var created: Date
    var kind: Kind
    var status: Status
    var title: String
    var transcript: String
    var reflection: String
    var question: String
    var tags: [String]
    var mood: MurmurMood?
    /// File name inside the Murmur audio folder.
    var audioFile: String?
    var duration: TimeInterval
    /// The daily prompt shown when this was captured.
    var prompt: String?
    /// Small status note, e.g. "Transcribed on this iPhone" or the last error.
    var note: String?

    init(id: UUID = UUID(), created: Date = Date(), kind: Kind, status: Status = .processing,
         title: String = "", transcript: String = "", reflection: String = "", question: String = "",
         tags: [String] = [], mood: MurmurMood? = nil, audioFile: String? = nil,
         duration: TimeInterval = 0, prompt: String? = nil, note: String? = nil) {
        self.id = id
        self.created = created
        self.kind = kind
        self.status = status
        self.title = title
        self.transcript = transcript
        self.reflection = reflection
        self.question = question
        self.tags = tags
        self.mood = mood
        self.audioFile = audioFile
        self.duration = duration
        self.prompt = prompt
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id, created, kind, status, title, transcript, reflection, question, tags, mood, audioFile, duration, prompt, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        created = c.v(.created, Date())
        kind = c.v(.kind, Kind.written)
        status = c.v(.status, Status.ready)
        title = c.v(.title, "")
        transcript = c.v(.transcript, "")
        reflection = c.v(.reflection, "")
        question = c.v(.question, "")
        tags = c.v(.tags, [String]())
        mood = MurmurMood.from(c.v(.mood, String?.none))
        audioFile = c.v(.audioFile, String?.none)
        duration = c.v(.duration, 0.0)
        prompt = c.v(.prompt, String?.none)
        note = c.v(.note, String?.none)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(created, forKey: .created)
        try c.encode(kind, forKey: .kind)
        try c.encode(status, forKey: .status)
        try c.encode(title, forKey: .title)
        try c.encode(transcript, forKey: .transcript)
        try c.encode(reflection, forKey: .reflection)
        try c.encode(question, forKey: .question)
        try c.encode(tags, forKey: .tags)
        try c.encodeIfPresent(mood?.rawValue, forKey: .mood)
        try c.encodeIfPresent(audioFile, forKey: .audioFile)
        try c.encode(duration, forKey: .duration)
        try c.encodeIfPresent(prompt, forKey: .prompt)
        try c.encodeIfPresent(note, forKey: .note)
    }

    /// What the timeline shows under the title.
    var preview: String {
        let r = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
        if !r.isEmpty { return r }
        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        switch status {
        case .processing: return kind == .voice ? "Listening back…" : "Reflecting…"
        case .failed: return "Untitled voice note"
        default: return "Untitled"
        }
    }

    /// Plain Markdown, for sharing / exporting.
    var markdown: String {
        var out = "# \(displayTitle)\n\n"
        var meta = Day.format(created, "EEEEdMMMMyyyy jmm")
        if let mood { meta += " · \(mood.label)" }
        if kind == .voice, duration > 0 { meta += " · \(MurmurFormat.duration(duration))" }
        out += "_\(meta)_\n\n"
        if let prompt, !prompt.isEmpty { out += "Prompt: \(prompt)\n\n" }
        if !reflection.isEmpty { out += "> \(reflection)\n\n" }
        if !question.isEmpty { out += "**\(question)**\n\n" }
        if !transcript.isEmpty { out += "\(transcript)\n\n" }
        if !tags.isEmpty { out += tags.map { "#\($0)" }.joined(separator: " ") + "\n" }
        return out
    }
}

/// Weekly look-back, cached per ISO week.
struct MurmurLookback: Codable, Equatable {
    var weekID: String
    var created: Date
    var themes: [String]
    var summary: String
    var encouragement: String
    var entryCount: Int

    enum CodingKeys: String, CodingKey { case weekID, created, themes, summary, encouragement, entryCount }

    init(weekID: String, created: Date = Date(), themes: [String], summary: String, encouragement: String, entryCount: Int) {
        self.weekID = weekID
        self.created = created
        self.themes = themes
        self.summary = summary
        self.encouragement = encouragement
        self.entryCount = entryCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weekID = c.v(.weekID, "")
        created = c.v(.created, Date())
        themes = c.v(.themes, [String]())
        summary = c.v(.summary, "")
        encouragement = c.v(.encouragement, "")
        entryCount = c.v(.entryCount, 0)
    }

    static func currentWeekID(_ date: Date = Date()) -> String {
        let cal = Calendar(identifier: .iso8601)
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }
}

enum MurmurFormat {
    /// 0:42, 12:05, 1:02:11
    static func duration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded()))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "Today", "Yesterday", "Monday 2 December".
    static func dayHeader(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: Date())).day, days < 7 {
            return Day.format(date, "EEEE")
        }
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: Date())
        return Day.format(date, sameYear ? "EEEEdMMMM" : "dMMMMyyyy")
    }

    /// A local fallback title: the first few words of the text.
    static func localTitle(from text: String) -> String {
        let words = text
            .replacingOccurrences(of: "\n", with: " ")
            .split(separator: " ")
            .prefix(5)
            .map(String.init)
        guard !words.isEmpty else { return "" }
        var t = words.joined(separator: " ")
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?—- "))
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}
