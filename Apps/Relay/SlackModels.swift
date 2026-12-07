import Foundation

// MARK: - Slack timestamps

/// Slack ts strings ("1700000000.123456") compare as (seconds, micros) pairs.
enum TS {
    static func parts(_ ts: String) -> (Int, Int) {
        let bits = ts.split(separator: ".", maxSplits: 1)
        let s = Int(bits.first ?? "") ?? 0
        let m = bits.count > 1 ? (Int(bits[1]) ?? 0) : 0
        return (s, m)
    }
    static func greater(_ a: String?, than b: String?) -> Bool {
        guard let a else { return false }
        guard let b else { return true }
        return parts(a) > parts(b)
    }
    static func max(_ a: String?, _ b: String?) -> String? {
        greater(a, than: b) ? a : b
    }
    static func date(_ ts: String) -> Date {
        Date(timeIntervalSince1970: Double(ts) ?? 0)
    }
}

// MARK: - API payloads

struct AuthTest: Decodable {
    let url: String
    let team: String
    let user: String
    let teamID: String
    let userID: String

    enum CodingKeys: String, CodingKey { case url, team, user, team_id, user_id }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.v(.url, "")
        team = c.v(.team, "Slack")
        user = c.v(.user, "")
        teamID = c.v(.team_id, "")
        userID = c.v(.user_id, "")
    }
}

struct SlackChannel: Decodable {
    let id: String
    let name: String
    let isIm: Bool
    let isMpim: Bool
    let isPrivate: Bool
    let user: String?
    let created: Double
    let lastRead: String?
    let userDeleted: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, is_im, is_mpim, is_private, is_group, user, created, last_read, is_user_deleted
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        name = c.v(.name, "")
        isIm = c.v(.is_im, false)
        isMpim = c.v(.is_mpim, false)
        isPrivate = c.v(.is_private, false) || c.v(.is_group, false)
        user = try? c.decodeIfPresent(String.self, forKey: .user)
        created = c.v(.created, 0.0)
        lastRead = try? c.decodeIfPresent(String.self, forKey: .last_read)
        userDeleted = c.v(.is_user_deleted, false)
    }
}

struct ResponseMetadata: Decodable {
    let next_cursor: String?
}

struct ChannelList: Decodable {
    let channels: [SlackChannel]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey { case channels, response_metadata }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channels = c.v(.channels, [])
        let meta = try? c.decodeIfPresent(ResponseMetadata.self, forKey: .response_metadata)
        let cur = meta?.next_cursor ?? ""
        nextCursor = cur.isEmpty ? nil : cur
    }
}

struct ChannelInfo: Decodable { let channel: SlackChannel }

struct SlackFile: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let title: String
    let mimetype: String
    let thumb: String?
    let thumbW: Int
    let thumbH: Int
    let permalink: String?

    var isImage: Bool { mimetype.hasPrefix("image/") && thumb != nil }

    enum CodingKeys: String, CodingKey { case id, name, title, mimetype, thumb_360, thumb_360_w, thumb_360_h, permalink }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID().uuidString)
        name = c.v(.name, "file")
        title = c.v(.title, "")
        mimetype = c.v(.mimetype, "")
        thumb = try? c.decodeIfPresent(String.self, forKey: .thumb_360)
        thumbW = c.v(.thumb_360_w, 360)
        thumbH = c.v(.thumb_360_h, 240)
        permalink = try? c.decodeIfPresent(String.self, forKey: .permalink)
    }
}

struct SlackReaction: Decodable, Hashable {
    var name: String
    var count: Int
    var users: [String]

    enum CodingKeys: String, CodingKey { case name, count, users }
    init(name: String, count: Int, users: [String]) {
        self.name = name; self.count = count; self.users = users
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.v(.name, "")
        count = c.v(.count, 0)
        users = c.v(.users, [])
    }
}

struct SlackMessage: Decodable, Hashable, Identifiable {
    enum SendState: Hashable { case sent, sending, failed }

    var ts: String
    var user: String?
    var botName: String?
    var text: String
    var threadTs: String?
    var replyCount: Int
    var files: [SlackFile]
    var reactions: [SlackReaction]
    var subtype: String?
    var edited: Bool
    var state: SendState = .sent
    /// Stable identity, survives the pending → sent swap.
    var localID: String

    var id: String { localID }
    var date: Date { TS.date(ts) }

    private struct BotProfile: Decodable { let name: String? }

    enum CodingKeys: String, CodingKey {
        case ts, user, username, bot_profile, text, thread_ts, reply_count, files, reactions, subtype, edited
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.v(.ts, "0")
        user = try? c.decodeIfPresent(String.self, forKey: .user)
        let profile = try? c.decodeIfPresent(BotProfile.self, forKey: .bot_profile)
        let username = try? c.decodeIfPresent(String.self, forKey: .username)
        botName = profile?.name ?? username
        text = c.v(.text, "")
        threadTs = try? c.decodeIfPresent(String.self, forKey: .thread_ts)
        replyCount = c.v(.reply_count, 0)
        files = c.v(.files, [])
        reactions = c.v(.reactions, [])
        subtype = try? c.decodeIfPresent(String.self, forKey: .subtype)
        edited = c.contains(.edited)
        localID = ts
    }

    /// Optimistic local message.
    init(pendingText: String, user: String, threadTs: String?) {
        let now = Date().timeIntervalSince1970
        ts = String(format: "%.6f", now)
        self.user = user
        botName = nil
        text = pendingText
        self.threadTs = threadTs
        replyCount = 0
        files = []
        reactions = []
        subtype = nil
        edited = false
        state = .sending
        localID = "pending-" + UUID().uuidString
    }

    /// Join / leave / topic noise that a minimal client hides.
    var isNoise: Bool {
        guard let subtype else { return false }
        return ["channel_join", "channel_leave", "group_join", "group_leave", "channel_purpose",
                "channel_topic", "channel_name", "pinned_item", "bot_add", "bot_remove"].contains(subtype)
    }
}

struct MessagePage: Decodable {
    let messages: [SlackMessage]
    let hasMore: Bool
    let nextCursor: String?

    enum CodingKeys: String, CodingKey { case messages, has_more, response_metadata }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = c.v(.messages, [])
        hasMore = c.v(.has_more, false)
        let meta = try? c.decodeIfPresent(ResponseMetadata.self, forKey: .response_metadata)
        let cur = meta?.next_cursor ?? ""
        nextCursor = cur.isEmpty ? nil : cur
    }
}

struct SlackUserObject: Decodable {
    let id: String
    let name: String
    let realName: String
    let displayName: String
    let isBot: Bool
    let deleted: Bool

    private struct Profile: Decodable {
        let display_name: String?
        let real_name: String?
    }
    enum CodingKeys: String, CodingKey { case id, name, real_name, profile, is_bot, deleted }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        name = c.v(.name, "")
        let profile = try? c.decodeIfPresent(Profile.self, forKey: .profile)
        realName = profile?.real_name ?? c.v(.real_name, "")
        displayName = profile?.display_name ?? ""
        isBot = c.v(.is_bot, false)
        deleted = c.v(.deleted, false)
    }

    var bestName: String {
        if !displayName.isEmpty { return displayName }
        if !realName.isEmpty { return realName }
        return name.isEmpty ? id : name
    }
}

struct UserInfo: Decodable { let user: SlackUserObject }

struct PostResult: Decodable {
    let ts: String
    let message: SlackMessage?

    enum CodingKeys: String, CodingKey { case ts, message }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.v(.ts, "")
        message = try? c.decodeIfPresent(SlackMessage.self, forKey: .message)
    }
}

struct SearchMatch: Decodable, Identifiable, Hashable {
    let ts: String
    let text: String
    let user: String?
    let username: String
    let channelID: String
    let channelName: String
    let isDirect: Bool
    let permalink: String

    var id: String { channelID + ts }
    var date: Date { TS.date(ts) }

    /// Thread parent ts, parsed from the permalink (`?thread_ts=`).
    var threadTs: String? {
        guard let comps = URLComponents(string: permalink),
              let t = comps.queryItems?.first(where: { $0.name == "thread_ts" })?.value,
              t != ts else { return nil }
        return t
    }

    private struct Channel: Decodable {
        let id: String?
        let name: String?
        let is_im: Bool?
        let is_mpim: Bool?
    }
    enum CodingKeys: String, CodingKey { case ts, text, user, username, channel, permalink }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.v(.ts, "0")
        text = c.v(.text, "")
        user = try? c.decodeIfPresent(String.self, forKey: .user)
        username = c.v(.username, "")
        let ch = try? c.decodeIfPresent(Channel.self, forKey: .channel)
        channelID = ch?.id ?? ""
        channelName = ch?.name ?? ""
        isDirect = (ch?.is_im ?? false) || (ch?.is_mpim ?? false)
        permalink = c.v(.permalink, "")
    }
}

struct SearchResult: Decodable {
    let matches: [SearchMatch]
    private struct Messages: Decodable { let matches: [SearchMatch]? }
    enum CodingKeys: String, CodingKey { case messages }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let messages: Messages? = try? c.decodeIfPresent(Messages.self, forKey: .messages)
        matches = messages?.matches ?? []
    }
}

// MARK: - Persisted state

enum ConvKind: String, Codable { case im, mpim, channel, group }

struct ConvState: Codable, Identifiable, Hashable {
    var id: String
    var kind: ConvKind
    var name: String
    var userID: String?
    var created: Double
    var latestTs: String?
    var latestText: String?
    var latestUser: String?
    var seenTs: String?
    var notifiedTs: String?

    init(id: String, kind: ConvKind, name: String, userID: String?, created: Double) {
        self.id = id; self.kind = kind; self.name = name; self.userID = userID; self.created = created
    }

    init(_ ch: SlackChannel) {
        let kind: ConvKind = ch.isIm ? .im : ch.isMpim ? .mpim : ch.isPrivate ? .group : .channel
        self.init(id: ch.id, kind: kind, name: ch.name, userID: ch.user, created: ch.created)
    }

    var isDirect: Bool { kind == .im || kind == .mpim }

    enum CodingKeys: String, CodingKey {
        case id, kind, name, userID, created, latestTs, latestText, latestUser, seenTs, notifiedTs
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        kind = c.v(.kind, ConvKind.channel)
        name = c.v(.name, "")
        userID = try? c.decodeIfPresent(String.self, forKey: .userID)
        created = c.v(.created, 0.0)
        latestTs = try? c.decodeIfPresent(String.self, forKey: .latestTs)
        latestText = try? c.decodeIfPresent(String.self, forKey: .latestText)
        latestUser = try? c.decodeIfPresent(String.self, forKey: .latestUser)
        seenTs = try? c.decodeIfPresent(String.self, forKey: .seenTs)
        notifiedTs = try? c.decodeIfPresent(String.self, forKey: .notifiedTs)
    }
}

struct Account: Codable, Hashable {
    var userID: String
    var userName: String
    var team: String
    var teamURL: String
}

struct HomeState: Codable {
    var account: Account?
    var dms: [ConvState] = []
    var pinned: [ConvState] = []
    var didInitialScan = false
    var mentionsSeenTs: String?
    var mentionsNotifiedTs: String?

    init() {}

    enum CodingKeys: String, CodingKey { case account, dms, pinned, didInitialScan, mentionsSeenTs, mentionsNotifiedTs }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        account = try? c.decodeIfPresent(Account.self, forKey: .account)
        dms = c.v(.dms, [])
        pinned = c.v(.pinned, [])
        didInitialScan = c.v(.didInitialScan, false)
        mentionsSeenTs = try? c.decodeIfPresent(String.self, forKey: .mentionsSeenTs)
        mentionsNotifiedTs = try? c.decodeIfPresent(String.self, forKey: .mentionsNotifiedTs)
    }
}

struct CachedUser: Codable, Hashable {
    var id: String
    var name: String
    var handle: String
    var isBot: Bool
}
