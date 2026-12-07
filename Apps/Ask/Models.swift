import Foundation

enum Provider: String, Codable, CaseIterable, Identifiable {
    case hackClub
    case openAI

    var id: String { rawValue }
    var title: String { self == .hackClub ? "Hack Club AI" : "OpenAI" }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant }

    var id: UUID
    var role: Role
    var text: String
    var date: Date
    var error: String?
    var model: String?

    init(role: Role, text: String, model: String? = nil) {
        self.id = UUID()
        self.role = role
        self.text = text
        self.date = Date()
        self.error = nil
        self.model = model
    }

    enum CodingKeys: String, CodingKey { case id, role, text, date, error, model }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        role = c.v(.role, Role.assistant)
        text = c.v(.text, "")
        date = c.v(.date, Date())
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
    }
}

struct Chat: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var messages: [ChatMessage]
    /// nil = use the global default system prompt.
    var systemPrompt: String?
    var titled: Bool
    var created: Date
    var updated: Date

    init() {
        id = UUID()
        title = "New chat"
        messages = []
        systemPrompt = nil
        titled = false
        created = Date()
        updated = Date()
    }

    enum CodingKeys: String, CodingKey { case id, title, messages, systemPrompt, titled, created, updated }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        title = c.v(.title, "Chat")
        messages = c.v(.messages, [ChatMessage]())
        systemPrompt = try? c.decodeIfPresent(String.self, forKey: .systemPrompt)
        titled = c.v(.titled, true)
        created = c.v(.created, Date())
        updated = c.v(.updated, Date())
    }

    /// One-line preview of the latest message.
    var preview: String {
        guard let last = messages.last(where: { !$0.text.isEmpty }) else { return "" }
        let line = last.text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "```", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespaces)
        return String(line.prefix(140))
    }
}

struct AskSettings: Codable, Equatable {
    static let defaultPrompt = "You are a helpful assistant. Be concise and direct. Use Markdown only when it helps (lists, code)."

    var provider: Provider
    var hackClubModel: String
    var openAIModel: String
    var systemPrompt: String
    var useTemperature: Bool
    var temperature: Double

    init() {
        provider = .hackClub
        hackClubModel = "~openai/gpt-mini-latest"
        openAIModel = "gpt-5-mini"
        systemPrompt = AskSettings.defaultPrompt
        useTemperature = false
        temperature = 0.7
    }

    var model: String { provider == .hackClub ? hackClubModel : openAIModel }

    mutating func setModel(_ id: String) {
        if provider == .hackClub { hackClubModel = id } else { openAIModel = id }
    }

    enum CodingKeys: String, CodingKey { case provider, hackClubModel, openAIModel, systemPrompt, useTemperature, temperature }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AskSettings()
        provider = c.v(.provider, d.provider)
        hackClubModel = c.v(.hackClubModel, d.hackClubModel)
        openAIModel = c.v(.openAIModel, d.openAIModel)
        systemPrompt = c.v(.systemPrompt, d.systemPrompt)
        useTemperature = c.v(.useTemperature, d.useTemperature)
        temperature = c.v(.temperature, d.temperature)
    }
}

/// Which models to offer in the pickers.
enum ModelCatalog {
    static let hackClubFavourites = [
        "~openai/gpt-mini-latest",
        "openai/gpt-chat-latest",
        "~anthropic/claude-sonnet-latest",
        "~google/gemini-flash-latest"
    ]
    static let openAIDefaults = ["gpt-5-mini", "gpt-5", "gpt-4.1-mini", "gpt-4o-mini"]

    static func defaults(for provider: Provider) -> [String] {
        provider == .hackClub ? hackClubFavourites : openAIDefaults
    }

    static func filter(_ ids: [String], for provider: Provider) -> [String] {
        let picked: [String]
        switch provider {
        case .hackClub:
            let banned = [":batch", "image", "audio", "embedding", "codex", "safeguard", "search"]
            picked = ids.filter { id in
                (id.hasPrefix("openai/") || id.hasPrefix("~openai/")) && !banned.contains(where: { id.contains($0) })
            }
        case .openAI:
            let banned = ["audio", "realtime", "tts", "transcribe", "image", "search", "instruct", "embedding", "codex", "moderation", "davinci", "babbage"]
            picked = ids.filter { id in
                let chatLike = id.hasPrefix("gpt-") || (id.hasPrefix("o") && id.dropFirst().first?.isNumber == true)
                return chatLike && !banned.contains(where: { id.contains($0) })
            }
        }
        let sorted = picked.sorted { a, b in
            let aa = a.hasPrefix("~"), bb = b.hasPrefix("~")
            if aa != bb { return aa }
            return a.compare(b, options: .numeric) == .orderedDescending
        }
        var out: [String] = []
        for id in defaults(for: provider).filter({ provider == .hackClub || picked.contains($0) }) + sorted where !out.contains(id) {
            out.append(id)
        }
        return out
    }
}
