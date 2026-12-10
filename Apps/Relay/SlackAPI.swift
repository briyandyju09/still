import Foundation

/// A Slack Web API error with a human sentence attached.
struct SlackFailure: LocalizedError {
    let code: String
    var needed: String? = nil

    var errorDescription: String? {
        switch code {
        case "invalid_auth", "not_authed": return "Slack rejected the token. Paste the User OAuth Token (starts with xoxp-)."
        case "token_revoked", "token_expired": return "This token was revoked. Reinstall the Slack app and paste the new token."
        case "account_inactive": return "This Slack account is deactivated."
        case "missing_scope": return "The Slack app is missing a permission\(needed.map { " (\($0))" } ?? ""). Update the scopes, reinstall, and paste the new token."
        case "channel_not_found": return "That conversation isn't available to you."
        case "not_in_channel": return "You're not a member of that channel."
        case "is_archived": return "That channel is archived."
        case "msg_too_long": return "That message is too long."
        case "no_text": return "Can't send an empty message."
        case "ratelimited": return "Slack is rate limiting. Try again in a minute."
        case "already_reacted": return "You already reacted with that."
        case "network": return "No connection to Slack."
        case "decode": return "Slack sent something unexpected."
        default: return "Slack error: \(code)"
        }
    }
}

/// Limits how many Slack requests are in flight at once, and pauses everything after a 429.
actor RequestGate {
    private var running = 0
    private let limit: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func acquire() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty { running = max(0, running - 1) }
        else { waiters.removeFirst().resume() }
    }
}

/// Shared "Slack told us to wait" clock, so one 429 slows every caller instead of each retrying.
actor Backoff {
    private var until = Date.distantPast
    func wait() async {
        let delay = until.timeIntervalSinceNow
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
    }
    func pause(_ seconds: Double) {
        until = max(until, Date().addingTimeInterval(seconds))
    }
}

/// Thin Slack Web API client. Every call is a form-encoded POST with a Bearer user token.
final class SlackAPI {
    static let base = URL(string: "https://slack.com/api/")!

    enum Lane { case interactive, background }

    let token: String
    private let session: URLSession
    /// Taps and screens the user is looking at.
    private let gate = RequestGate(limit: 4)
    /// Unread checks for the sidebar: never more than 2 at once, so they can't starve the UI.
    private let bgGate = RequestGate(limit: 2)
    private let backoff = Backoff()
    private static let decoder = JSONDecoder()

    init(token: String) {
        self.token = token
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.waitsForConnectivity = false
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    private struct Envelope: Decodable {
        let ok: Bool
        let error: String?
        let needed: String?
    }

    /// Raw call returning the JSON body after `ok` was checked. Retries rate limits up to twice.
    func raw(_ method: String, _ params: [String: String] = [:], lane: Lane = .interactive) async throws -> Data {
        let g = lane == .interactive ? gate : bgGate
        await g.acquire()
        do {
            let data = try await perform(method, params)
            await g.release()
            return data
        } catch {
            await g.release()
            throw error
        }
    }

    func call<T: Decodable & Sendable>(_ method: String, _ params: [String: String] = [:], lane: Lane = .interactive,
                            as type: T.Type = T.self) async throws -> T {
        let data = try await raw(method, params, lane: lane)
        // Decode off the main actor: channel lists and emoji lists can be large.
        let decoded: T? = await Task.detached(priority: .userInitiated) {
            try? SlackAPI.decoder.decode(T.self, from: data)
        }.value
        guard let decoded else { throw SlackFailure(code: "decode") }
        return decoded
    }

    private func perform(_ method: String, _ params: [String: String]) async throws -> Data {
        var attempt = 0
        while true {
            attempt += 1
            await backoff.wait()
            try Task.checkCancellation()
            var req = URLRequest(url: SlackAPI.base.appendingPathComponent(method))
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = SlackAPI.formEncode(params).data(using: .utf8)

            let result: (Data, URLResponse)
            do { result = try await session.data(for: req) }
            catch {
                if (error as? URLError)?.code == .cancelled || error is CancellationError { throw error }
                throw SlackFailure(code: "network")
            }
            let (data, resp) = result
            let http = resp as? HTTPURLResponse
            if http?.statusCode == 429 {
                let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 5
                await backoff.pause(wait + 0.5)
                if attempt <= 2 && wait <= 30 { continue }
                throw SlackFailure(code: "ratelimited")
            }
            guard let env = try? SlackAPI.decoder.decode(Envelope.self, from: data) else {
                throw SlackFailure(code: "decode")
            }
            if !env.ok {
                if env.error == "ratelimited" && attempt <= 2 {
                    await backoff.pause(3)
                    continue
                }
                throw SlackFailure(code: env.error ?? "unknown", needed: env.needed)
            }
            return data
        }
    }

    static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    // MARK: - Typed endpoints

    func authTest() async throws -> AuthTest { try await call("auth.test") }

    /// Conversations the user is a member of, paginated up to `maxPages`.
    func userConversations(types: String, maxPages: Int) async throws -> [SlackChannel] {
        var out: [SlackChannel] = []
        var cursor: String? = nil
        var page = 0
        repeat {
            var p = ["types": types, "exclude_archived": "true", "limit": "999"]
            if let cursor { p["cursor"] = cursor }
            let r: ChannelList = try await call("users.conversations", p)
            out.append(contentsOf: r.channels)
            cursor = r.nextCursor
            page += 1
        } while cursor != nil && page < maxPages
        return out
    }

    func info(_ channel: String, lane: Lane = .interactive) async throws -> SlackChannel {
        let r: ChannelInfo = try await call("conversations.info", ["channel": channel], lane: lane)
        return r.channel
    }

    func history(_ channel: String, limit: Int, cursor: String? = nil, oldest: String? = nil,
                 lane: Lane = .interactive) async throws -> MessagePage {
        var p = ["channel": channel, "limit": String(limit)]
        if let cursor { p["cursor"] = cursor }
        if let oldest { p["oldest"] = oldest; p["inclusive"] = "false" }
        return try await call("conversations.history", p, lane: lane)
    }

    func replies(_ channel: String, ts: String, limit: Int, cursor: String? = nil, oldest: String? = nil) async throws -> MessagePage {
        var p = ["channel": channel, "ts": ts, "limit": String(limit)]
        if let cursor { p["cursor"] = cursor }
        if let oldest { p["oldest"] = oldest; p["inclusive"] = "true" }
        return try await call("conversations.replies", p)
    }

    func user(_ id: String) async throws -> SlackUserObject {
        let r: UserInfo = try await call("users.info", ["user": id], lane: .background)
        return r.user
    }

    /// Custom emoji: name → image URL or "alias:other".
    func emojiList() async throws -> [String: String] {
        let r: EmojiList = try await call("emoji.list", [:], lane: .background)
        return r.emoji
    }

    func update(channel: String, ts: String, text: String) async throws {
        _ = try await raw("chat.update", ["channel": channel, "ts": ts, "text": text, "link_names": "true"])
    }

    func delete(channel: String, ts: String) async throws {
        _ = try await raw("chat.delete", ["channel": channel, "ts": ts])
    }

    func permalink(channel: String, ts: String) async throws -> String {
        struct P: Decodable { let permalink: String? }
        let r: P = try await call("chat.getPermalink", ["channel": channel, "message_ts": ts])
        return r.permalink ?? ""
    }

    func post(channel: String, text: String, threadTs: String?) async throws -> PostResult {
        var p = ["channel": channel, "text": text, "link_names": "true"]
        if let threadTs { p["thread_ts"] = threadTs }
        return try await call("chat.postMessage", p)
    }

    func mark(channel: String, ts: String) async throws {
        _ = try await raw("conversations.mark", ["channel": channel, "ts": ts])
    }

    func react(add: Bool, channel: String, ts: String, name: String) async throws {
        _ = try await raw(add ? "reactions.add" : "reactions.remove", ["channel": channel, "timestamp": ts, "name": name])
    }

    func searchMessages(_ query: String, count: Int) async throws -> [SearchMatch] {
        let r: SearchResult = try await call("search.messages", ["query": query, "sort": "timestamp", "sort_dir": "desc", "count": String(count)])
        return r.matches
    }
}
