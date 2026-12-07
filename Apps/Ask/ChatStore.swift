import SwiftUI

@MainActor
final class ChatStore: ObservableObject {
    static let openAIKeyName = "openai.key"

    @Published private(set) var chats: [Chat] = []
    @Published var settings: AskSettings {
        didSet { settingsFile.save(settings) }
    }
    /// Chat ids with a reply currently streaming.
    @Published private(set) var streaming: Set<UUID> = []

    private let chatsFile = JSONFile<[Chat]>("ask-chats.json")
    private let settingsFile = JSONFile<AskSettings>("ask-settings.json")
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var buffer: [UUID: String] = [:]
    private var lastFlush = Date.distantPast

    init() {
        settings = JSONFile<AskSettings>("ask-settings.json").load() ?? AskSettings()
        chats = (JSONFile<[Chat]>("ask-chats.json").load() ?? []).filter { !$0.messages.isEmpty }
    }

    // MARK: - Lookup

    var sortedChats: [Chat] { chats.sorted { $0.updated > $1.updated } }

    func chat(_ id: UUID) -> Chat? { chats.first { $0.id == id } }

    private func index(_ id: UUID) -> Int? { chats.firstIndex { $0.id == id } }

    func isStreaming(_ id: UUID) -> Bool { streaming.contains(id) }

    // MARK: - Chats

    func newChat() -> UUID {
        // Reuse an existing empty chat instead of piling them up.
        if let empty = chats.first(where: { $0.messages.isEmpty }) { return empty.id }
        let c = Chat()
        chats.append(c)
        return c.id
    }

    func pruneIfEmpty(_ id: UUID) {
        guard let i = index(id), chats[i].messages.isEmpty, !streaming.contains(id) else { return }
        chats.remove(at: i)
    }

    func delete(_ id: UUID) {
        tasks[id]?.cancel()
        tasks[id] = nil
        streaming.remove(id)
        chats.removeAll { $0.id == id }
        save()
    }

    func setSystemPrompt(_ prompt: String?, for id: UUID) {
        guard let i = index(id) else { return }
        let p = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        chats[i].systemPrompt = (p == nil || p == settings.systemPrompt) ? nil : p
        save()
    }

    func effectivePrompt(for id: UUID) -> String {
        chat(id)?.systemPrompt ?? settings.systemPrompt
    }

    func transcript(_ id: UUID) -> String {
        guard let c = chat(id) else { return "" }
        var out = "# \(c.title)\n\n"
        for m in c.messages where !m.text.isEmpty {
            out += (m.role == .user ? "**You:** " : "**Assistant:** ") + m.text + "\n\n"
        }
        return out
    }

    func save() {
        chatsFile.save(chats.filter { !$0.messages.isEmpty })
    }

    // MARK: - Provider

    func client() -> AIClient? {
        switch settings.provider {
        case .hackClub:
            return AIClient.hackClub()
        case .openAI:
            guard let key = SecretStore.get(Self.openAIKeyName), !key.isEmpty else { return nil }
            return AIClient(baseURL: AIClient.openAIBase, apiKey: key)
        }
    }

    /// Client for listing models; Hack Club's /models needs no key.
    func modelListClient() -> AIClient? {
        if let c = client() { return c }
        if settings.provider == .hackClub { return AIClient(baseURL: AIClient.hackClubBase, apiKey: "") }
        return nil
    }

    // MARK: - Sending

    func send(_ text: String, in id: UUID) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = index(id), !streaming.contains(id) else { return }
        chats[i].messages.append(ChatMessage(role: .user, text: t))
        if !chats[i].titled && chats[i].messages.filter({ $0.role == .user }).count == 1 {
            chats[i].title = Self.fallbackTitle(t)
        }
        chats[i].updated = Date()
        reply(in: id)
    }

    func regenerate(in id: UUID) {
        guard let i = index(id), !streaming.contains(id) else { return }
        if chats[i].messages.last?.role == .assistant { chats[i].messages.removeLast() }
        guard chats[i].messages.last?.role == .user else { save(); return }
        reply(in: id)
    }

    /// Removes the last user message (and anything after it) and returns its text for editing.
    func takeLastUserMessage(in id: UUID) -> String? {
        guard let i = index(id), !streaming.contains(id),
              let u = chats[i].messages.lastIndex(where: { $0.role == .user }) else { return nil }
        let text = chats[i].messages[u].text
        chats[i].messages.removeSubrange(u...)
        if chats[i].messages.isEmpty { chats[i].titled = false; chats[i].title = "New chat" }
        save()
        return text
    }

    func stop(_ id: UUID) {
        tasks[id]?.cancel()
    }

    private func reply(in id: UUID) {
        guard let i = index(id) else { return }
        let model = settings.model
        var assistant = ChatMessage(role: .assistant, text: "", model: model)
        guard let client = client() else {
            assistant.error = settings.provider == .hackClub
                ? (AIError.noKey.errorDescription ?? "Add your key in Settings.")
                : "Add your OpenAI API key in Settings."
            chats[i].messages.append(assistant)
            save()
            return
        }
        let history = apiMessages(for: chats[i])
        let msgID = assistant.id
        chats[i].messages.append(assistant)
        streaming.insert(id)
        save()
        let temperature: Double? = settings.useTemperature ? settings.temperature : nil
        tasks[id] = Task { [weak self] in
            await self?.run(client: client, model: model, history: history,
                            temperature: temperature, chatID: id, msgID: msgID)
        }
    }

    private func apiMessages(for chat: Chat) -> [AIMessage] {
        var out: [AIMessage] = []
        let prompt = (chat.systemPrompt ?? settings.systemPrompt).trimmingCharacters(in: .whitespacesAndNewlines)
        if !prompt.isEmpty { out.append(.system(prompt)) }
        let usable = chat.messages.filter { !$0.text.isEmpty && $0.error == nil }
        for m in usable.suffix(40) {
            out.append(m.role == .user ? .user(m.text) : .assistant(m.text))
        }
        return out
    }

    private func run(client: AIClient, model: String, history: [AIMessage],
                     temperature: Double?, chatID: UUID, msgID: UUID) async {
        var temp = temperature
        var retried = false
        while true {
            do {
                for try await delta in client.stream(model: model, messages: history, temperature: temp) {
                    append(delta, chatID: chatID, msgID: msgID)
                }
                break
            } catch {
                if Task.isCancelled || error is CancellationError { break }
                if let ai = error as? AIError, case .http(400, _) = ai, temp != nil, !retried, !hasText(chatID, msgID) {
                    // Reasoning models reject custom temperature; retry once without it.
                    temp = nil
                    retried = true
                    continue
                }
                flush(chatID: chatID, msgID: msgID)
                if case let (i, m)? = locate(chatID, msgID) {
                    chats[i].messages[m].error = error.localizedDescription
                }
                break
            }
        }
        let cancelled = Task.isCancelled
        flush(chatID: chatID, msgID: msgID)
        streaming.remove(chatID)
        tasks[chatID] = nil
        if case let (i, m)? = locate(chatID, msgID) {
            chats[i].updated = Date()
            if chats[i].messages[m].text.isEmpty && chats[i].messages[m].error == nil {
                chats[i].messages[m].error = cancelled ? "Stopped." : "No reply."
            }
        }
        save()
        if !cancelled { await autoTitle(chatID) }
    }

    private func append(_ delta: String, chatID: UUID, msgID: UUID) {
        buffer[msgID, default: ""] += delta
        // Publishing every token makes long replies stutter on an iPhone 7; batch them.
        if Date().timeIntervalSince(lastFlush) > 0.07 {
            flush(chatID: chatID, msgID: msgID)
        }
    }

    private func flush(chatID: UUID, msgID: UUID) {
        guard let text = buffer.removeValue(forKey: msgID), !text.isEmpty,
              case let (i, m)? = locate(chatID, msgID) else { return }
        chats[i].messages[m].text += text
        lastFlush = Date()
    }

    private func locate(_ chatID: UUID, _ msgID: UUID) -> (Int, Int)? {
        guard let i = index(chatID), let m = chats[i].messages.firstIndex(where: { $0.id == msgID }) else { return nil }
        return (i, m)
    }

    private func hasText(_ chatID: UUID, _ msgID: UUID) -> Bool {
        if let b = buffer[msgID], !b.isEmpty { return true }
        guard case let (i, m)? = locate(chatID, msgID) else { return false }
        return !chats[i].messages[m].text.isEmpty
    }

    // MARK: - Titles

    static func fallbackTitle(_ text: String) -> String {
        let words = text.replacingOccurrences(of: "\n", with: " ")
            .split(separator: " ")
            .prefix(6)
            .joined(separator: " ")
        return words.count > 42 ? String(words.prefix(40)) + "…" : words
    }

    private func autoTitle(_ id: UUID) async {
        guard let i = index(id), !chats[i].titled,
              let first = chats[i].messages.first(where: { $0.role == .user })?.text,
              let answer = chats[i].messages.last(where: { $0.role == .assistant && !$0.text.isEmpty })?.text
        else { return }
        chats[i].titled = true
        save()
        guard let hc = AIClient.hackClub() else { return }
        let messages: [AIMessage] = [
            .system("Write a short title (2 to 5 words) for this conversation. Reply with the title only: no quotes, no trailing punctuation."),
            .user("User: \(first.prefix(600))\n\nAssistant: \(answer.prefix(400))")
        ]
        guard let raw = try? await hc.complete(model: AIClient.fastModel, messages: messages, maxTokens: 24, temperature: 0.3) else { return }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'.“”*#"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 60, !clean.contains("\n"), let j = index(id) else { return }
        chats[j].title = clean
        save()
    }
}
