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

private struct TextValue: Decodable { let value: String? }

struct SlackChannel: Decodable {
    let id: String
    let name: String
    let isIm: Bool
    let isMpim: Bool
    let isPrivate: Bool
    let isArchived: Bool
    let user: String?
    let created: Double
    let lastRead: String?
    let userDeleted: Bool
    let topic: String?
    let purpose: String?
    let numMembers: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, is_im, is_mpim, is_private, is_group, is_archived, user, created, last_read,
             is_user_deleted, topic, purpose, num_members
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        name = c.v(.name, "")
        isIm = c.v(.is_im, false)
        isMpim = c.v(.is_mpim, false)
        isPrivate = c.v(.is_private, false) || c.v(.is_group, false)
        isArchived = c.v(.is_archived, false)
        user = try? c.decodeIfPresent(String.self, forKey: .user)
        created = c.v(.created, 0.0)
        lastRead = try? c.decodeIfPresent(String.self, forKey: .last_read)
        userDeleted = c.v(.is_user_deleted, false)
        topic = (try? c.decodeIfPresent(TextValue.self, forKey: .topic))?.value
        purpose = (try? c.decodeIfPresent(TextValue.self, forKey: .purpose))?.value
        numMembers = try? c.decodeIfPresent(Int.self, forKey: .num_members)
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
    let filetype: String
    let size: Int
    /// Inline thumbnail (~480px), full-screen thumbnail (~1024px).
    let thumb: String?
    let large: String?
    let width: Int
    let height: Int
    let permalink: String?
    let isTombstone: Bool

    var isImage: Bool { mimetype.hasPrefix("image/") && thumb != nil }
    var displayName: String { title.isEmpty ? name : title }

    enum CodingKeys: String, CodingKey {
        case id, name, title, mimetype, filetype, size, mode, permalink
        case thumb_360, thumb_480, thumb_720, thumb_960, thumb_1024
        case thumb_360_w, thumb_360_h, original_w, original_h
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID().uuidString)
        name = c.v(.name, "file")
        title = c.v(.title, "")
        mimetype = c.v(.mimetype, "")
        filetype = c.v(.filetype, "")
        size = c.v(.size, 0)
        func s(_ k: CodingKeys) -> String? { try? c.decodeIfPresent(String.self, forKey: k) }
        thumb = s(.thumb_480) ?? s(.thumb_360) ?? s(.thumb_720)
        large = s(.thumb_1024) ?? s(.thumb_960) ?? s(.thumb_720) ?? thumb
        let w: Int = c.v(.original_w, c.v(.thumb_360_w, 360))
        let h: Int = c.v(.original_h, c.v(.thumb_360_h, 240))
        width = w; height = h
        permalink = s(.permalink)
        isTombstone = (s(.mode) ?? "") == "tombstone"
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

/// Legacy attachments: link unfurls and most bot posts.
struct SlackAttachment: Decodable, Hashable {
    let color: String?
    let pretext: String?
    let authorName: String?
    let authorIcon: String?
    let title: String?
    let titleLink: String?
    let text: String?
    let fallback: String?
    let imageURL: String?
    let imageW: Int
    let imageH: Int
    let thumbURL: String?
    let footer: String?
    let serviceName: String?
    let serviceIcon: String?

    enum CodingKeys: String, CodingKey {
        case color, pretext, author_name, author_icon, title, title_link, text, fallback,
             image_url, image_width, image_height, thumb_url, footer, service_name, service_icon
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys) -> String? {
            guard let v = try? c.decodeIfPresent(String.self, forKey: k), !v.isEmpty else { return nil }
            return v
        }
        color = s(.color); pretext = s(.pretext); authorName = s(.author_name); authorIcon = s(.author_icon)
        title = s(.title); titleLink = s(.title_link); text = s(.text); fallback = s(.fallback)
        imageURL = s(.image_url); thumbURL = s(.thumb_url); footer = s(.footer)
        serviceName = s(.service_name); serviceIcon = s(.service_icon)
        imageW = c.v(.image_width, 0); imageH = c.v(.image_height, 0)
    }

    var isEmpty: Bool {
        title == nil && text == nil && pretext == nil && imageURL == nil && thumbURL == nil && authorName == nil
    }
}

/// The trimmed profile Slack embeds in history messages. Lets us show names and avatars
/// without a users.info call per author.
struct InlineProfile: Decodable, Hashable {
    let name: String
    let realName: String
    let displayName: String
    let image: String?

    enum CodingKeys: String, CodingKey { case name, real_name, display_name, image_72 }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.v(.name, "")
        realName = c.v(.real_name, "")
        displayName = c.v(.display_name, "")
        image = try? c.decodeIfPresent(String.self, forKey: .image_72)
    }
    var bestName: String { !displayName.isEmpty ? displayName : !realName.isEmpty ? realName : name }
}

struct SlackMessage: Decodable, Hashable, Identifiable {
    enum SendState: Hashable { case sent, sending, failed }

    var ts: String
    var user: String?
    var botName: String?
    var botIcon: String?
    var profile: InlineProfile?
    var text: String
    var threadTs: String?
    var replyCount: Int
    var replyUsers: [String]
    var latestReply: String?
    var files: [SlackFile]
    var attachments: [SlackAttachment]
    var reactions: [SlackReaction]
    var subtype: String?
    var edited: Bool
    var state: SendState = .sent
    /// Stable identity, survives the pending → sent swap.
    var localID: String

    var id: String { localID }
    var date: Date { TS.date(ts) }
    var authorKey: String { user ?? botName ?? "?" }
    var isThreadParent: Bool { replyCount > 0 || (threadTs != nil && threadTs == ts) }

    private struct Icons: Decodable { let image_48: String?; let image_72: String?; let image_64: String? }
    private struct BotProfile: Decodable { let name: String?; let icons: Icons? }

    enum CodingKeys: String, CodingKey {
        case ts, user, username, bot_profile, icons, user_profile, text, thread_ts, reply_count, reply_users,
             latest_reply, files, attachments, reactions, subtype, edited
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = c.v(.ts, "0")
        user = try? c.decodeIfPresent(String.self, forKey: .user)
        let bot = try? c.decodeIfPresent(BotProfile.self, forKey: .bot_profile)
        let username = try? c.decodeIfPresent(String.self, forKey: .username)
        botName = username ?? bot?.name
        let icons = try? c.decodeIfPresent(Icons.self, forKey: .icons)
        botIcon = icons?.image_72 ?? icons?.image_64 ?? icons?.image_48 ?? bot?.icons?.image_72 ?? bot?.icons?.image_48
        profile = try? c.decodeIfPresent(InlineProfile.self, forKey: .user_profile)
        text = c.v(.text, "")
        threadTs = try? c.decodeIfPresent(String.self, forKey: .thread_ts)
        replyCount = c.v(.reply_count, 0)
        replyUsers = c.v(.reply_users, [])
        latestReply = try? c.decodeIfPresent(String.self, forKey: .latest_reply)
        files = c.v(.files, [SlackFile]()).filter { !$0.isTombstone }
        attachments = c.v(.attachments, [SlackAttachment]()).filter { !$0.isEmpty }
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
        botIcon = nil
        profile = nil
        text = pendingText
        self.threadTs = threadTs
        replyCount = 0
        replyUsers = []
        latestReply = nil
        files = []
        attachments = []
        reactions = []
        subtype = nil
        edited = false
        state = .sending
        localID = "pending-" + UUID().uuidString
    }

    /// Join / leave / topic noise that Relay hides.
    var isNoise: Bool {
        guard let subtype else { return false }
        return ["channel_join", "channel_leave", "group_join", "group_leave", "channel_purpose",
                "channel_topic", "channel_name", "pinned_item", "bot_add", "bot_remove", "channel_archive",
                "channel_unarchive", "group_archive", "group_unarchive", "reminder_add"].contains(subtype)
    }

    var isDeletedPlaceholder: Bool { subtype == "tombstone" }

    /// Short preview for lists and notifications.
    var previewText: String {
        if !text.isEmpty { return text }
        if let a = attachments.first { return a.fallback ?? a.title ?? a.text ?? "Attachment" }
        if let f = files.first { return "📎 " + f.displayName }
        return ""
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
    let title: String
    let image: String?
    let imageLarge: String?
    let statusEmoji: String?
    let statusText: String?
    let isBot: Bool
    let deleted: Bool
    let tz: String?

    private struct Profile: Decodable {
        let display_name: String?
        let real_name: String?
        let title: String?
        let image_72: String?
        let image_192: String?
        let status_emoji: String?
        let status_text: String?
        let status_expiration: Double?
    }
    enum CodingKeys: String, CodingKey { case id, name, real_name, profile, is_bot, deleted, tz }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        name = c.v(.name, "")
        let profile = try? c.decodeIfPresent(Profile.self, forKey: .profile)
        realName = profile?.real_name ?? c.v(.real_name, "")
        displayName = profile?.display_name ?? ""
        title = profile?.title ?? ""
        image = profile?.image_72
        imageLarge = profile?.image_192 ?? profile?.image_72
        let expires = profile?.status_expiration ?? 0
        let live = expires == 0 || expires > Date().timeIntervalSince1970
        statusEmoji = live ? profile?.status_emoji.flatMap { $0.isEmpty ? nil : $0 } : nil
        statusText = live ? profile?.status_text.flatMap { $0.isEmpty ? nil : $0 } : nil
        isBot = c.v(.is_bot, false)
        deleted = c.v(.deleted, false)
        tz = try? c.decodeIfPresent(String.self, forKey: .tz)
    }

    var bestName: String {
        if !displayName.isEmpty { return displayName }
        if !realName.isEmpty { return realName }
        return name.isEmpty ? id : name
    }
}

struct UserInfo: Decodable { let user: SlackUserObject }

struct EmojiList: Decodable {
    let emoji: [String: String]
    enum CodingKeys: String, CodingKey { case emoji }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        emoji = c.v(.emoji, [:])
    }
}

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
    var topic: String?
    var latestTs: String?
    var latestText: String?
    var latestUser: String?
    var seenTs: String?
    var notifiedTs: String?
    /// Messages from others after `seenTs`, counted up to 10 on the last check.
    var unreadCount: Int = 0
    /// Of those, how many mention you.
    var mentionCount: Int = 0
    /// When `latestTs` was last fetched (seconds since 1970).
    var checkedAt: Double = 0

    init(id: String, kind: ConvKind, name: String, userID: String?, created: Double) {
        self.id = id; self.kind = kind; self.name = name; self.userID = userID; self.created = created
    }

    init(_ ch: SlackChannel) {
        let kind: ConvKind = ch.isIm ? .im : ch.isMpim ? .mpim : ch.isPrivate ? .group : .channel
        self.init(id: ch.id, kind: kind, name: ch.name, userID: ch.user, created: ch.created)
        topic = ch.topic.flatMap { $0.isEmpty ? nil : $0 } ?? ch.purpose.flatMap { $0.isEmpty ? nil : $0 }
    }

    var isDirect: Bool { kind == .im || kind == .mpim }

    enum CodingKeys: String, CodingKey {
        case id, kind, name, userID, created, topic, latestTs, latestText, latestUser, seenTs, notifiedTs,
             unreadCount, mentionCount, checkedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        kind = c.v(.kind, ConvKind.channel)
        name = c.v(.name, "")
        userID = try? c.decodeIfPresent(String.self, forKey: .userID)
        created = c.v(.created, 0.0)
        topic = try? c.decodeIfPresent(String.self, forKey: .topic)
        latestTs = try? c.decodeIfPresent(String.self, forKey: .latestTs)
        latestText = try? c.decodeIfPresent(String.self, forKey: .latestText)
        latestUser = try? c.decodeIfPresent(String.self, forKey: .latestUser)
        seenTs = try? c.decodeIfPresent(String.self, forKey: .seenTs)
        notifiedTs = try? c.decodeIfPresent(String.self, forKey: .notifiedTs)
        unreadCount = c.v(.unreadCount, 0)
        mentionCount = c.v(.mentionCount, 0)
        checkedAt = c.v(.checkedAt, 0.0)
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
    /// Every channel you're a member of.
    var channels: [ConvState] = []
    var starred: [String] = []
    var muted: Set<String> = []
    var collapsed: Set<String> = []
    var channelsListedAt: Double = 0
    var didInitialScan = false
    var mentionsSeenTs: String?
    var mentionsNotifiedTs: String?
    var recentReactions: [String] = ["+1", "white_check_mark", "eyes", "joy", "heart", "pray"]

    init() {}

    enum CodingKeys: String, CodingKey {
        case account, dms, channels, pinned, starred, muted, collapsed, channelsListedAt, didInitialScan,
             mentionsSeenTs, mentionsNotifiedTs, recentReactions
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        account = try? c.decodeIfPresent(Account.self, forKey: .account)
        dms = c.v(.dms, [])
        channels = c.v(.channels, [])
        starred = c.v(.starred, [])
        muted = c.v(.muted, [])
        collapsed = c.v(.collapsed, [])
        channelsListedAt = c.v(.channelsListedAt, 0.0)
        didInitialScan = c.v(.didInitialScan, false)
        mentionsSeenTs = try? c.decodeIfPresent(String.self, forKey: .mentionsSeenTs)
        mentionsNotifiedTs = try? c.decodeIfPresent(String.self, forKey: .mentionsNotifiedTs)
        recentReactions = c.v(.recentReactions, ["+1", "white_check_mark", "eyes", "joy", "heart", "pray"])
        // v1 kept up to 12 "pinned" channels: they become starred channels.
        let pinned: [ConvState] = c.v(.pinned, [])
        if !pinned.isEmpty && starred.isEmpty {
            starred = pinned.map(\.id)
            let known = Set(channels.map(\.id))
            channels += pinned.filter { !known.contains($0.id) }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(account, forKey: .account)
        try c.encode(dms, forKey: .dms)
        try c.encode(channels, forKey: .channels)
        try c.encode(starred, forKey: .starred)
        try c.encode(muted, forKey: .muted)
        try c.encode(collapsed, forKey: .collapsed)
        try c.encode(channelsListedAt, forKey: .channelsListedAt)
        try c.encode(didInitialScan, forKey: .didInitialScan)
        try c.encodeIfPresent(mentionsSeenTs, forKey: .mentionsSeenTs)
        try c.encodeIfPresent(mentionsNotifiedTs, forKey: .mentionsNotifiedTs)
        try c.encode(recentReactions, forKey: .recentReactions)
    }
}

struct CachedUser: Codable, Hashable {
    var id: String
    var name: String
    var handle: String
    var isBot: Bool
    var realName: String = ""
    var title: String = ""
    var avatar: String?
    var avatarLarge: String?
    var statusEmoji: String?
    var statusText: String?
    var deleted: Bool = false
    /// When this came from users.info (0 = only seen inline in a message).
    var fetchedAt: Double = 0

    init(id: String, name: String, handle: String, isBot: Bool) {
        self.id = id; self.name = name; self.handle = handle; self.isBot = isBot
    }

    init(_ u: SlackUserObject) {
        self.init(id: u.id, name: u.bestName, handle: u.name, isBot: u.isBot)
        realName = u.realName
        title = u.title
        avatar = u.image
        avatarLarge = u.imageLarge
        statusEmoji = u.statusEmoji
        statusText = u.statusText
        deleted = u.deleted
        fetchedAt = Date().timeIntervalSince1970
    }

    enum CodingKeys: String, CodingKey {
        case id, name, handle, isBot, realName, title, avatar, avatarLarge, statusEmoji, statusText, deleted, fetchedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, "")
        name = c.v(.name, "")
        handle = c.v(.handle, "")
        isBot = c.v(.isBot, false)
        realName = c.v(.realName, "")
        title = c.v(.title, "")
        avatar = try? c.decodeIfPresent(String.self, forKey: .avatar)
        avatarLarge = try? c.decodeIfPresent(String.self, forKey: .avatarLarge)
        statusEmoji = try? c.decodeIfPresent(String.self, forKey: .statusEmoji)
        statusText = try? c.decodeIfPresent(String.self, forKey: .statusText)
        deleted = c.v(.deleted, false)
        fetchedAt = c.v(.fetchedAt, 0.0)
    }
}
