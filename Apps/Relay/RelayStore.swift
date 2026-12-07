import Foundation
import SwiftUI
import UserNotifications

/// Opens a conversation (or a thread inside it) from a notification, a mention or a relay:// URL.
struct ConversationLink: Identifiable, Hashable {
    let channelID: String
    var threadTs: String? = nil
    var id: String { channelID + (threadTs ?? "") }
}

/// App-wide state: account, the short list of conversations the home screen shows,
/// mentions, and a lazily filled user-name cache. Deliberately never lists every channel
/// or every user in the workspace.
@MainActor
final class RelayStore: ObservableObject {
    static let shared = RelayStore()
    static let tokenName = "slack.user.token"
    static let maxPinned = 12
    static let maxDMsShown = 30

    @Published private(set) var state: HomeState
    @Published private(set) var users: [String: CachedUser]
    @Published private(set) var mentions: [SearchMatch] = []
    @Published var loadingHome = false
    @Published var error: String?
    @Published var link: ConversationLink?
    @Published var notificationsOn: Bool {
        didSet { UserDefaults.standard.set(notificationsOn, forKey: "relay.notify") }
    }

    private(set) var api: SlackAPI?
    private let stateFile = JSONFile<HomeState>("relay-home.json")
    private let usersFile = JSONFile<[String: CachedUser]>("relay-users.json")
    private var pendingUsers: Set<String> = []
    private var lastHomeRefresh: Date = .distantPast
    private var usersSaveScheduled = false

    private init() {
        state = stateFile.load() ?? HomeState()
        users = usersFile.load() ?? [:]
        notificationsOn = UserDefaults.standard.object(forKey: "relay.notify") as? Bool ?? true
        if let token = SecretStore.get(RelayStore.tokenName) { api = SlackAPI(token: token) }
    }

    var isSignedIn: Bool { api != nil && state.account != nil }
    var me: String { state.account?.userID ?? "" }

    // MARK: - Account

    /// Step 1: check the token with auth.test without saving anything.
    func verify(token raw: String) async throws -> Account {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix("xox") else { throw SlackFailure(code: "invalid_auth") }
        let auth = try await SlackAPI(token: token).authTest()
        return Account(userID: auth.userID, userName: auth.user, team: auth.team, teamURL: auth.url)
    }

    /// Step 2: keep the token and start.
    func commit(token raw: String, account: Account) {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        SecretStore.set(token, for: RelayStore.tokenName)
        api = SlackAPI(token: token)
        var fresh = HomeState()
        fresh.account = account
        state = fresh
        save()
        requestNotificationPermission()
        Task { await refreshHome(full: true) }
    }

    func signOut() {
        SecretStore.set(nil, for: RelayStore.tokenName)
        api = nil
        state = HomeState()
        users = [:]
        mentions = []
        save()
        usersFile.save([:])
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - Names

    /// Best display name for a user id; fetches it in the background the first time.
    func name(for userID: String?) -> String {
        guard let userID, !userID.isEmpty else { return "someone" }
        if let u = users[userID] { return u.name }
        fetchUser(userID)
        return "…"
    }

    private func fetchUser(_ id: String) {
        guard let api, !pendingUsers.contains(id) else { return }
        pendingUsers.insert(id)
        Task {
            defer { pendingUsers.remove(id) }
            guard let u = try? await api.user(id) else { return }
            users[id] = CachedUser(id: id, name: u.bestName, handle: u.name, isBot: u.isBot)
            scheduleUsersSave()
        }
    }

    private func scheduleUsersSave() {
        guard !usersSaveScheduled else { return }
        usersSaveScheduled = true
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            usersSaveScheduled = false
            usersFile.save(users)
        }
    }

    func title(for conv: ConvState) -> String {
        switch conv.kind {
        case .im:
            if conv.userID == me { return "You" }
            return name(for: conv.userID)
        case .mpim:
            // "mpdm-alice--bob--carol-1" → "alice, bob, carol"
            var n = conv.name
            if n.hasPrefix("mpdm-") { n.removeFirst(5) }
            if let dash = n.range(of: "-", options: .backwards), n[dash.upperBound...].allSatisfy(\.isNumber) {
                n = String(n[..<dash.lowerBound])
            }
            let myHandle = users[me]?.handle ?? state.account?.userName ?? ""
            let people = n.components(separatedBy: "--").filter { !$0.isEmpty && $0 != myHandle }
            return people.isEmpty ? "Group" : people.joined(separator: ", ")
        case .channel, .group:
            return "#" + conv.name
        }
    }

    func conversation(_ id: String) -> ConvState? {
        state.dms.first { $0.id == id } ?? state.pinned.first { $0.id == id }
    }

    func title(forChannel id: String) -> String {
        if let c = conversation(id) { return title(for: c) }
        if let m = mentions.first(where: { $0.channelID == id }) {
            return m.isDirect ? name(for: m.user) : "#" + m.channelName
        }
        return "Conversation"
    }

    func plain(_ text: String) -> String {
        Mrkdwn.plain(text, names: { [weak self] in self?.name(for: $0) ?? "someone" })
    }

    // MARK: - Home

    var recentDMs: [ConvState] {
        state.dms
            .filter { $0.latestTs != nil }
            .sorted { TS.greater($0.latestTs, than: $1.latestTs) }
            .prefix(RelayStore.maxDMsShown)
            .map { $0 }
    }

    var pinned: [ConvState] { state.pinned }

    func isUnread(_ c: ConvState) -> Bool {
        guard let latest = c.latestTs, c.latestUser != me else { return false }
        return TS.greater(latest, than: c.seenTs)
    }

    var hasUnreadMentions: Bool {
        guard let newest = mentions.first?.ts else { return false }
        return TS.greater(newest, than: state.mentionsSeenTs)
    }

    /// Refreshes the DM list and the latest message of the conversations most likely to have
    /// changed. A `full` scan (first run, pull-to-refresh) checks up to 80 DMs; a quick one only
    /// the new and most recent ones, to stay well inside Slack's rate limits.
    func refreshHome(full: Bool) async {
        guard let api, state.account != nil else { return }
        if !full && Date().timeIntervalSince(lastHomeRefresh) < 20 { return }
        lastHomeRefresh = Date()
        loadingHome = true
        defer { loadingHome = false }
        do {
            let listed = try await api.userConversations(types: "im,mpim", maxPages: 3)
            var byID = Dictionary(state.dms.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var merged: [ConvState] = []
            var seenIDs = Set<String>()
            for ch in listed where !ch.userDeleted && seenIDs.insert(ch.id).inserted {
                var conv = byID.removeValue(forKey: ch.id) ?? ConvState(ch)
                conv.name = ch.name
                merged.append(conv)
            }
            state.dms = merged

            let fullScan = full || !state.didInitialScan
            var candidates: [String]
            if fullScan {
                candidates = merged
                    .sorted { a, b in
                        if a.latestTs != nil || b.latestTs != nil { return TS.greater(a.latestTs, than: b.latestTs) }
                        return a.created > b.created
                    }
                    .prefix(80).map(\.id)
            } else {
                let unseen = merged.filter { $0.latestTs == nil }.sorted { $0.created > $1.created }.prefix(20).map(\.id)
                let recent = recentDMs.prefix(15).map(\.id)
                candidates = Array(unseen) + recent
            }
            candidates += state.pinned.map(\.id)
            await refreshLatest(ids: Array(Set(candidates)))

            if !state.didInitialScan {
                // Treat everything that existed before install as read.
                for i in state.dms.indices { state.dms[i].seenTs = state.dms[i].latestTs }
                for i in state.pinned.indices { state.pinned[i].seenTs = state.pinned[i].latestTs }
                state.didInitialScan = true
            } else {
                await syncReadMarkers()
            }
            error = nil
            save()
        } catch {
            if !(error is CancellationError) { self.error = error.localizedDescription }
        }
        await refreshMentions()
    }

    private func refreshLatest(ids: [String]) async {
        guard let api else { return }
        let results: [(String, SlackMessage?)] = await withTaskGroup(of: (String, SlackMessage?).self) { group in
            for id in ids {
                group.addTask {
                    let page = try? await api.history(id, limit: 3)
                    return (id, page?.messages.first(where: { !$0.isNoise }) ?? page?.messages.first)
                }
            }
            var out: [(String, SlackMessage?)] = []
            for await r in group { out.append(r) }
            return out
        }
        for (id, msg) in results {
            guard let msg else { continue }
            update(id) { c in
                c.latestTs = msg.ts
                c.latestUser = msg.user ?? (msg.botName.map { "bot:" + $0 })
                c.latestText = msg.text.isEmpty ? (msg.files.isEmpty ? "" : "📎 " + (msg.files.first?.name ?? "file")) : msg.text
            }
        }
    }

    /// For conversations that look unread here, ask Slack whether they were read elsewhere.
    private func syncReadMarkers() async {
        guard let api else { return }
        let unread = (state.dms + state.pinned).filter(isUnread).prefix(15).map(\.id)
        let marks: [(String, String?)] = await withTaskGroup(of: (String, String?).self) { group in
            for id in unread {
                group.addTask { (id, (try? await api.info(id))?.lastRead) }
            }
            var out: [(String, String?)] = []
            for await r in group { out.append(r) }
            return out
        }
        for (id, lastRead) in marks {
            guard let lastRead, lastRead != "0000000000.000000" else { continue }
            update(id) { c in c.seenTs = TS.max(c.seenTs, lastRead) }
        }
    }

    private func update(_ id: String, _ change: (inout ConvState) -> Void) {
        if let i = state.dms.firstIndex(where: { $0.id == id }) { change(&state.dms[i]) }
        if let i = state.pinned.firstIndex(where: { $0.id == id }) { change(&state.pinned[i]) }
    }

    func refreshMentions() async {
        guard let api, let account = state.account else { return }
        do {
            var found = try await api.searchMessages("<@\(account.userID)>", count: 25)
            if found.isEmpty && !account.userName.isEmpty {
                found = try await api.searchMessages("@\(account.userName)", count: 25)
            }
            mentions = found.filter { $0.user != account.userID }
        } catch {
            if mentions.isEmpty, !(error is CancellationError) { self.error = error.localizedDescription }
        }
    }

    func markMentionsSeen() {
        guard let newest = mentions.first?.ts, TS.greater(newest, than: state.mentionsSeenTs) else { return }
        state.mentionsSeenTs = newest
        save()
    }

    /// Called while a conversation is on screen: records the newest message as read here and on Slack.
    func markRead(channel: String, ts: String, latest: SlackMessage?) {
        var changed = false
        update(channel) { c in
            if let latest, TS.greater(latest.ts, than: c.latestTs) {
                c.latestTs = latest.ts
                c.latestUser = latest.user
                c.latestText = latest.text
            }
            if TS.greater(ts, than: c.seenTs) { c.seenTs = ts; changed = true }
        }
        guard changed else { return }
        save()
        if let api { Task { try? await api.mark(channel: channel, ts: ts) } }
    }

    // MARK: - Pinned channels

    func loadJoinedChannels() async throws -> [ConvState] {
        guard let api else { return [] }
        let chans = try await api.userConversations(types: "public_channel,private_channel", maxPages: 6)
        return chans.map { ConvState($0) }.sorted { $0.name < $1.name }
    }

    func setPinned(_ list: [ConvState]) {
        let old = Dictionary(state.pinned.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        state.pinned = list.prefix(RelayStore.maxPinned).map { old[$0.id] ?? $0 }
        save()
        Task { await refreshLatest(ids: state.pinned.filter { $0.latestTs == nil }.map(\.id)); seedSeen(); save() }
    }

    private func seedSeen() {
        for i in state.pinned.indices where state.pinned[i].seenTs == nil {
            state.pinned[i].seenTs = state.pinned[i].latestTs
        }
    }

    // MARK: - Links

    func handle(url: URL) {
        // relay://c/<channel>[/t/<thread_ts>]
        guard url.scheme == "relay", url.host == "c" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let channel = parts.first else { return }
        var thread: String? = nil
        if parts.count >= 3, parts[1] == "t" { thread = parts[2] }
        link = ConversationLink(channelID: channel, threadTs: thread)
    }

    // MARK: - Background

    /// Background refresh: quick DM scan + mentions, then a local notification for anything new
    /// from someone else. Channels never notify (the point is to check them on purpose).
    func backgroundCheck() async {
        guard isSignedIn, notificationsOn else { return }
        lastHomeRefresh = .distantPast
        await refreshHome(full: false)
        var notes: [(String, String, String, String?)] = []   // title, body, channel, thread
        for i in state.dms.indices {
            let c = state.dms[i]
            guard isUnread(c), let latest = c.latestTs,
                  TS.greater(latest, than: c.notifiedTs) else { continue }
            state.dms[i].notifiedTs = latest
            notes.append((title(for: c), plain(c.latestText ?? ""), c.id, nil))
        }
        if let newest = mentions.first?.ts {
            for m in mentions where TS.greater(m.ts, than: TS.max(state.mentionsNotifiedTs, state.mentionsSeenTs)) && !m.isDirect {
                notes.append(("\(name(for: m.user)) in #\(m.channelName)", plain(m.text), m.channelID, m.threadTs))
            }
            state.mentionsNotifiedTs = TS.max(state.mentionsNotifiedTs, newest)
        }
        save()
        for (title, body, channel, thread) in notes.prefix(6) {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body.isEmpty ? "New message" : String(body.prefix(240))
            content.sound = .default
            content.threadIdentifier = channel
            var info: [String: String] = ["channel": channel]
            if let thread { info["thread"] = thread }
            content.userInfo = info
            let req = UNNotificationRequest(identifier: "relay-\(channel)-\(UUID().uuidString)", content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(req)
        }
    }

    // MARK: - Persistence

    private func save() { stateFile.save(state) }
}
