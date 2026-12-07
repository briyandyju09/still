import Foundation

/// One message in an OpenAI-compatible chat request. Content is either plain text or a list
/// of parts (text + input_audio), which is how audio is sent to Gemini through Hack Club AI.
struct AIMessage: Codable, Equatable {
    enum Part: Codable, Equatable {
        case text(String)
        case audio(base64: String, format: String)

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: K.self)
            switch self {
            case .text(let t):
                try c.encode("text", forKey: .type)
                try c.encode(t, forKey: .text)
            case .audio(let data, let format):
                try c.encode("input_audio", forKey: .type)
                try c.encode(["data": data, "format": format], forKey: .input_audio)
            }
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            self = .text((try? c.decode(String.self, forKey: .text)) ?? "")
        }
        enum K: String, CodingKey { case type, text, input_audio }
    }

    var role: String
    var parts: [Part]

    static func system(_ t: String) -> AIMessage { AIMessage(role: "system", parts: [.text(t)]) }
    static func user(_ t: String) -> AIMessage { AIMessage(role: "user", parts: [.text(t)]) }
    static func assistant(_ t: String) -> AIMessage { AIMessage(role: "assistant", parts: [.text(t)]) }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(role, forKey: .role)
        if parts.count == 1, case .text(let t) = parts[0] {
            try c.encode(t, forKey: .content)
        } else {
            try c.encode(parts, forKey: .content)
        }
    }
    init(role: String, parts: [Part]) { self.role = role; self.parts = parts }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        role = try c.decode(String.self, forKey: .role)
        if let s = try? c.decode(String.self, forKey: .content) { parts = [.text(s)] }
        else { parts = (try? c.decode([Part].self, forKey: .content)) ?? [] }
    }
    enum K: String, CodingKey { case role, content }
}

struct AIModelInfo: Decodable, Identifiable, Hashable {
    let id: String
    let name: String?
    var display: String { name ?? id }
}

enum AIError: LocalizedError {
    case noKey
    case http(Int, String)
    case empty
    case badJSON

    var errorDescription: String? {
        switch self {
        case .noKey: return "Add your Hack Club AI key in Settings."
        case .http(let code, let body):
            switch code {
            case 401: return "The API key was rejected (401)."
            case 402: return "Daily AI spending limit reached. Try again after 04:00 (UTC midnight)."
            case 429: return "Rate limited. Wait a minute and retry."
            default: return "AI request failed (\(code)). \(body.prefix(160))"
            }
        case .empty: return "The model returned nothing."
        case .badJSON: return "The model's answer couldn't be read."
        }
    }
}

/// Minimal OpenAI-compatible client (Hack Club AI, OpenAI, OpenRouter).
final class AIClient {
    static let hackClubBase = URL(string: "https://ai.hackclub.com/proxy/v1")!
    static let openAIBase = URL(string: "https://api.openai.com/v1")!

    /// Cheap and quick: summaries, tagging, tests.
    static let fastModel = "google/gemini-3.1-flash-lite"
    /// Better writing and reasoning, still fast.
    static let smartModel = "~google/gemini-flash-latest"
    /// Accepts input_audio parts.
    static let audioModel = "~google/gemini-flash-latest"

    let baseURL: URL
    let apiKey: String
    private let session: URLSession

    init(baseURL: URL, apiKey: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 120
        cfg.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: cfg)
    }

    static func hackClub() -> AIClient? {
        guard let key = SecretStore.get(SecretStore.hackClubKey), !key.isEmpty else { return nil }
        return AIClient(baseURL: hackClubBase, apiKey: key)
    }

    private func request(_ path: String, body: [String: Any]) throws -> URLRequest {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private func body(model: String, messages: [AIMessage], maxTokens: Int?, temperature: Double?, json: Bool, stream: Bool) throws -> [String: Any] {
        let msgs = try JSONSerialization.jsonObject(with: JSONEncoder().encode(messages))
        var b: [String: Any] = ["model": model, "messages": msgs, "stream": stream]
        if let maxTokens { b["max_tokens"] = maxTokens }
        if let temperature { b["temperature"] = temperature }
        if json { b["response_format"] = ["type": "json_object"] }
        return b
    }

    /// Non-streaming completion; returns the assistant text.
    func complete(model: String, messages: [AIMessage], maxTokens: Int? = nil,
                  temperature: Double? = nil, json: Bool = false) async throws -> String {
        let req = try request("chat/completions", body: body(model: model, messages: messages, maxTokens: maxTokens,
                                                             temperature: temperature, json: json, stream: false))
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw AIError.http(code, String(data: data, encoding: .utf8) ?? "") }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any] else { throw AIError.empty }
        let text = (msg["content"] as? String) ?? ""
        guard !text.isEmpty else { throw AIError.empty }
        return text
    }

    /// Completion that must return a JSON object; tolerant of code fences and preambles.
    func completeJSON<T: Decodable>(_ type: T.Type, model: String, messages: [AIMessage],
                                    maxTokens: Int? = nil, temperature: Double? = 0.3) async throws -> T {
        let raw: String
        do {
            raw = try await complete(model: model, messages: messages, maxTokens: maxTokens, temperature: temperature, json: true)
        } catch AIError.http(400, _) {
            // Some models reject response_format; retry without it.
            raw = try await complete(model: model, messages: messages, maxTokens: maxTokens, temperature: temperature, json: false)
        }
        guard let data = AIClient.extractJSON(raw).data(using: .utf8) else { throw AIError.badJSON }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw AIError.badJSON }
    }

    /// Streams text deltas (server-sent events).
    func stream(model: String, messages: [AIMessage], maxTokens: Int? = nil, temperature: Double? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let req = try request("chat/completions", body: body(model: model, messages: messages, maxTokens: maxTokens,
                                                                         temperature: temperature, json: false, stream: true))
                    let (bytes, resp) = try await session.bytes(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    if code != 200 {
                        var body = ""
                        for try await line in bytes.lines { body += line; if body.count > 400 { break } }
                        throw AIError.http(code, body)
                    }
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let d = payload.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                        if let err = obj["error"] as? [String: Any] {
                            throw AIError.http((err["code"] as? Int) ?? 500, (err["message"] as? String) ?? "")
                        }
                        if let choices = obj["choices"] as? [[String: Any]],
                           let delta = choices.first?["delta"] as? [String: Any],
                           let text = delta["content"] as? String, !text.isEmpty {
                            continuation.yield(text)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func models() async throws -> [AIModelInfo] {
        var req = URLRequest(url: baseURL.appendingPathComponent("models"))
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw AIError.http(code, String(data: data, encoding: .utf8) ?? "") }
        struct Wrap: Decodable { let data: [AIModelInfo] }
        return try JSONDecoder().decode(Wrap.self, from: data).data
    }

    /// Pulls the first top-level JSON object/array out of a model reply.
    static func extractJSON(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            s = s.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let open = s.firstIndex(where: { $0 == "{" || $0 == "[" })
        let close = s.lastIndex(where: { $0 == "}" || $0 == "]" })
        if let open, let close, open < close { return String(s[open...close]) }
        return s
    }
}
