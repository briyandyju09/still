import Foundation

/// What the model returns for an entry. Every field is optional and tolerant of
/// small format slips (tags as a comma string, etc.).
struct MurmurReflection: Decodable {
    var transcript: String?
    var title: String?
    var reflection: String?
    var question: String?
    var tags: [String]
    var mood: MurmurMood?

    enum CodingKeys: String, CodingKey { case transcript, title, reflection, question, tags, mood }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        transcript = c.v(.transcript, String?.none)
        title = c.v(.title, String?.none)
        reflection = c.v(.reflection, String?.none)
        question = c.v(.question, String?.none)
        if let list = try? c.decode([String].self, forKey: .tags) {
            tags = list
        } else if let s = try? c.decode(String.self, forKey: .tags) {
            tags = s.split(separator: ",").map(String.init)
        } else {
            tags = []
        }
        tags = tags
            .map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespacesAndNewlines)) }
            .filter { !$0.isEmpty }
        tags = Array(tags.prefix(3))
        mood = MurmurMood.from(c.v(.mood, String?.none))
    }
}

struct MurmurLookbackReply: Decodable {
    var themes: [String]
    var summary: String
    var encouragement: String

    enum CodingKeys: String, CodingKey { case themes, summary, encouragement }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themes = c.v(.themes, [String]())
        summary = c.v(.summary, "")
        encouragement = c.v(.encouragement, "")
    }
}

enum MurmurAI {
    static let persona = """
    You are Murmur, a gentle journaling companion for a high-school student who is on a digital \
    detox: they want deep focus for school, freedom from doomscrolling, and room for their Christian \
    faith and reflection. You read or listen to a short voice note or journal entry and respond \
    with warmth and clarity. You notice feelings and patterns; you never lecture, diagnose, moralise, \
    or quote scripture unless the entry itself is about faith. Write in second person ("you"), plain \
    English, no emojis, no therapy jargon.
    """

    private static let schema = """
    Return ONLY a JSON object with these keys:
    "transcript": the words spoken, verbatim but cleaned of filler (um, uh, like, you know), with punctuation and paragraph breaks ("\\n\\n") where the speaker shifts topic;
    "title": a short title of at most 6 words, no quotes, no trailing period;
    "reflection": 2 to 3 sentences reflecting back what you notice (feelings, tensions, patterns, small wins);
    "question": one open follow-up question to sit with, under 20 words;
    "tags": up to 3 lowercase single-word or hyphenated topic tags;
    "mood": one of "low", "flat", "okay", "good", "bright".
    """

    /// One call: audio in, transcript + reflection out.
    static func fromAudio(_ client: AIClient, url: URL, prompt: String?) async throws -> MurmurReflection {
        let data = try Data(contentsOf: url)
        var instructions = "Listen to this voice note and transcribe it. " + schema
        if let prompt, !prompt.isEmpty {
            instructions += "\nThe journaling prompt they saw was: \"\(prompt)\" (they may or may not answer it)."
        }
        instructions += "\nIf the audio is silent or unintelligible, set transcript to an empty string and keep the other fields brief."
        let messages: [AIMessage] = [
            .system(persona),
            AIMessage(role: "user", parts: [.text(instructions), .audio(base64: data.base64EncodedString(), format: "m4a")])
        ]
        return try await client.completeJSON(MurmurReflection.self, model: AIClient.audioModel,
                                             messages: messages, maxTokens: 4000, temperature: 0.4)
    }

    /// Text in (an on-device transcript or a written entry), reflection out.
    static func fromText(_ client: AIClient, text: String, prompt: String?) async throws -> MurmurReflection {
        var instructions = """
        Here is a journal entry. Do not rewrite it; set "transcript" to an empty string. \
        Fill in the other keys.
        """ + "\n" + schema
        if let prompt, !prompt.isEmpty {
            instructions += "\nThe journaling prompt they saw was: \"\(prompt)\"."
        }
        instructions += "\n\nEntry:\n\"\"\"\n\(text.prefix(24_000))\n\"\"\""
        return try await client.completeJSON(MurmurReflection.self, model: AIClient.smartModel,
                                             messages: [.system(persona), .user(instructions)],
                                             maxTokens: 800, temperature: 0.5)
    }

    static func lookback(_ client: AIClient, entries: [JournalEntry]) async throws -> MurmurLookbackReply {
        let lines = entries
            .sorted { $0.created < $1.created }
            .map { e -> String in
                let day = Day.format(e.created, "EEEdMMM")
                let body = e.reflection.isEmpty ? String(e.transcript.prefix(600)) : e.reflection
                let mood = e.mood.map { " (mood: \($0.rawValue))" } ?? ""
                return "- \(day): \(e.displayTitle)\(mood). \(body)"
            }
            .joined(separator: "\n")
        let ask = """
        These are this person's journal entries from the past seven days:
        \(lines.prefix(20_000))

        Look back on their week. Return ONLY a JSON object:
        "themes": 2 to 4 short theme phrases (2-4 words each);
        "summary": 3 to 4 sentences on what stood out: recurring feelings, progress, tensions, what they kept returning to;
        "encouragement": one sentence of honest encouragement for the week ahead (no clichés).
        """
        return try await client.completeJSON(MurmurLookbackReply.self, model: AIClient.smartModel,
                                             messages: [.system(persona), .user(ask)],
                                             maxTokens: 700, temperature: 0.5)
    }
}
