import Foundation
import SwiftUI
import UserNotifications

/// Opens a conversation (or a thread inside it) from a notification, a mention or a relay:// URL.
struct ConversationLink: Identifiable, Hashable {
    let channelID: String
    var threadTs: String? = nil
    var id: String { channelID + (threadTs ?? "") }
}

struct ProfileLink: Identifiable, Hashable {
    let userID: String
    var id: String { userID }
}

/// App-wide state: account, every conversation you're in, unread state, mentions.
///
/// Scaling to many channels: the channel *list* is one cheap paged call (cached for 10 min).
/// Unread state is fetched per conversation only when it matters: DMs, starred channels, and
/// channels that scroll into view, at most once every few minutes each, on a background lane
/// capped at two requests so the screen you're looking at always goes first.
@MainActor
final class RelayStore: ObservableObject {
    static let shared = RelayStore()
    static let tokenName = "slack.user.token"
    static let maxDMsShown = 60

    @Published private(set) var state: HomeState {
        didSet { rebuildDerived() }
    }
    @Published private(set) var mentions: [SearchMatch] = []
    @Published var loadingHome = false
    @Published var error: String?
    @Published var link: ConversationLink?
    @Published var profile: ProfileLink?
    @Published var notificationsOn: Bool {
        didSet { UserDefaults.standard.set(notificationsOn, forKey: "relay.notify") }
    }

    /// Derived lists, rebuilt once per state change instead of on every body evaluation.
    private(set) var starredConvs: [ConvState] = []
    private(set) var channelList: [ConvState] = []
    private(set) var recentDMs: [ConvState] = []
    private(set) var unreads: [ConvState] = []
    private var byID: [String: ConvState] = [:]

    private(set) var api: SlackAPI?
    let dir = Directory.shared
    private let stateFile = JSONFile<HomeState>("relay-home.json")
    private var lastHomeRefresh: Date = .distantPast
    private var saveScheduled = false
    private var checkQueue: [String] = []
    private var queuedIDs: Set<String> = []
    private var draining = false

    private init() {
        state = stateFile.load() ?? HomeState()
        notificationsOn = UserDefaults.standard.object(forKey: "relay.notify") as? Bool ?? true
        if let token = SecretStore.get(RelayStore.tokenName) { attach(SlackAPI(token: token)) }
        rebuildDerived()
    }

    private func attach(_ api: SlackAPI?) {
        self.api = api
        dir.api = api
        ImagePipeline.shared.token = api?.token
    }

    var isSignedIn: Bool { api != nil && state.account != nil }
    var me: String { state.account?.userID ?? "" }

    /// Rendering context (names, emoji, channel names) for message text.
    var mrkdwn: MrkdwnContext {
        MrkdwnContext(dir: dir, me: me, channelName: { [weak self] id in self?.byID[id].map { $0.name } })
    }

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
        attach(SlackAPI(token: token))
        var fresh = HomeState()
        fresh.account = account
        state = fresh
        saveNow()
        requestNotificationPermission()
        Task { await refreshHome(full: true) }
    }

    func signOut() {
        SecretStore.set(nil, for: RelayStore.tokenName)
        attach(nil)
        state = HomeState()
        mentions = []
        dir.reset()
        ImagePipeline.shared.clearMemory()
        saveNow()
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - Names

    func name(for userID: String?) -> String { dir.name(userID) }

    func title(for conv: ConvState) -> String {
        switch conv.kind {
        case .im:
            if conv.userID == me { return dir.name(me) + " (you)" }
            return dir.name(conv.userID)
        case .mpim:
            // "mpdm-alice--bob--carol-1" → "alice, bob, carol"
            var n = conv.name
            if n.hasPrefix("mpdm-") { n.removeFirst(5) }
            if let dash = n.range(of: "-", options: .backwards), n[dash.upperBound...].allSatisfy(\.isNumber) {
                n = String(n[..<dash.lowerBound])
            }
            let myHandle = dir.user(me)?.handle ?? state.account?.userName ?? ""
            let people = n.components(separatedBy: "--").filter { !$0.isEmpty && $0 != myHandle }
            return people.isEmpty ? "Group" : people.joined(separator: ", ")
        case .channel, .group:
            return conv.name
        }
    }

    /// "#general" for channels, the person's name for DMs.
    func displayTitle(for conv: ConvState) -> String {
        conv.isDirect ? title(for: conv) : "#" + conv.name
    }

    func conversation(_ id: String) -> ConvState? { byID[id] }

    func title(forChannel id: String) -> String {
        if let c = byID[id] { return displayTitle(for: c) }
        if let m = mentions.first(where: { $0.channelID == id }) {
            return m.isDirect ? name(for: m.user) : "#" + m.channelName
        }
        return "Conversation"
    }

    func plain(_ text: String) -> String { mrkdwn.plain(text) }

    // MARK: - Lists

    func isUnread(_ c: ConvState) -> Bool {
        guard let latest = c.latestTs, c.latestUser != me else { return false }
        return TS.greater(latest, than: c.seenTs)
    }

    func isStarred(_ id: String) -> Bool { state.starred.contains(id) }
    func isMuted(_ id: String) -> Bool { state.muted.contains(id) }
    func isCollapsed(_ section: String) -> Bool { state.collapsed.contains(section) }

    /// Count for a red badge: DMs show every unread message, channels only mentions.
    func badge(for c: ConvState) -> Int {
        guard isUnread(c) else { return 0 }
        if c.isDirect { return max(1, c.unreadCount) }
        return c.mentionCount
    }

    var unreadDMCount: Int { state.dms.filter { isUnread($0) }.count }

    var hasUnreadMentions: Bool {
        guard let newest = mentions.first?.ts else { return false }
        return TS.greater(newest, than: state.mentionsSeenTs)
    }

    var unreadMentionCount: Int {
        mentions.filter { TS.greater($0.ts, than: state.mentionsSeenTs) }.count
    }

    private func rebuildDerived() {
        var map: [String: ConvState] = [:]
        for c in state.channels { map[c.id] = c }
        for c in state.dms { map[c.id] = c }
        byID = map
        let starredSet = Set(state.starred)
        starredConvs = state.starred.compactMap { map[$0] }
        channelList = state.channels
            .filter { !starredSet.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        recentDMs = state.dms
            .filter { $0.latestTs != nil && !starredSet.contains($0.id) }
            .sorted { TS.greater($0.latestTs, than: $1.latestTs) }
            .prefix(RelayStore.maxDMsShown)
            .map { $0 }
        unreads = (state.dms + state.channels)
            .filter { isUnread($0) && !state.muted.contains($0.id) }
            .sorted { TS.greater($0.latestTs, than: $1.latestTs) }
    }

    // MARK: - Refresh

    /// Refreshes the conversation lists and the unread state of the ones most likely to have changed.
    /// `full` (first run, pull-to-refresh) checks more; a quick refresh stays well inside rate limits.
    func refreshHome(full: Bool) async {
        guard let api, state.account != nil else { return }
        if !full && Date().timeIntervalSince(lastHomeRefresh) < 20 { return }
        lastHomeRefresh = Date()
        loadingHome = true
        defer { loadingHome = false }
        do {
            let listChannels = full || Date().timeIntervalSince1970 - state.channelsListedAt > 600 || state.channels.isEmpty
            // Both lists in parallel.
            let chanFetch: Task<[SlackChannel], Error>? = listChannels
                ? Task { try await api.userConversations(types: "public_channel,private_channel", maxPages: 10) }
                : nil
            let listedDMs = try await api.userConversations(types: "im,mpim", maxPages: 2)
            let listedChans = try await chanFetch?.value

            var next = state
            next.dms = merge(listedDMs.filter { !$0.userDeleted }, into: state.dms)
            if let listedChans {
                next.channels = merge(listedChans.filter { !$0.isArchived }, into: state.channels)
                next.channelsListedAt = Date().timeIntervalSince1970
                let ids = Set(next.channels.map(\.id) + next.dms.map(\.id))
                next.starred = next.starred.filter { ids.contains($0) }
            }
            state = next

            let fullScan = full || !state.didInitialScan
            var dmCandidates: [String]
            if fullScan {
                dmCandidates = state.dms
                    .sorted { a, b in
                        if a.latestTs != nil || b.latestTs != nil { return TS.greater(a.latestTs, than: b.latestTs) }
                        return a.created > b.created
                    }
                    .prefix(80).map(\.id)
            } else {
                let unseen = state.dms.filter { $0.latestTs == nil }.sorted { $0.created > $1.created }.prefix(20).map(\.id)
                dmCandidates = Array(unseen) + recentDMs.prefix(20).map(\.id)
            }
            let starred = state.starred.prefix(60).map { $0 }
            await check(ids: Array(Set(dmCandidates + starred)), lane: .interactive, force: true)

            if !state.didInitialScan {
                // Treat everything that existed before install as read.
                var s = state
                for i in s.dms.indices { s.dms[i].seenTs = s.dms[i].latestTs; s.dms[i].unreadCount = 0 }
                for i in s.channels.indices where s.channels[i].latestTs != nil {
                    s.channels[i].seenTs = s.channels[i].latestTs; s.channels[i].unreadCount = 0
                }
                s.didInitialScan = true
                state = s
            } else {
                await syncReadMarkers()
            }
            error = nil
            scheduleSave()
        } catch {
            if !(error is CancellationError) { self.error = error.localizedDescription }
        }
        await refreshMentions()
    }

    private func merge(_ listed: [SlackChannel], into existing: [ConvState]) -> [ConvState] {
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [ConvState] = []
        var seen = Set<String>()
        for ch in listed where seen.insert(ch.id).inserted {
            var conv = byID.removeValue(forKey: ch.id) ?? ConvState(ch)
            conv.name = ch.name
            if let t = ch.topic, !t.isEmpty { conv.topic = t }
            out.append(conv)
        }
        return out
    }

    /// A row scrolled into view: check it if its unread state is more than 3 minutes old.
    func noteVisible(_ id: String) {
        guard let c = byID[id], api != nil else { return }
        guard Date().timeIntervalSince1970 - c.checkedAt > 180, queuedIDs.insert(id).inserted else { return }
        checkQueue.append(id)
        guard !draining else { return }
        draining = true
        Task {
            // Let a fast scroll settle so we check what stays on screen.
            try? await Task.sleep(nanoseconds: 350_000_000)
            while !checkQueue.isEmpty {
                let batch = Array(checkQueue.suffix(8))
                checkQueue.removeLast(batch.count)
                await check(ids: batch, lane: .background, force: false)
                queuedIDs.subtract(batch)
            }
            draining = false
            scheduleSave()
        }
    }

    private struct CheckResult {
        let id: String
        let latest: SlackMessage?
        let newer: [SlackMessage]
        let lastRead: String?
    }

    /// One history call per conversation gives the newest message and the unread/mention counts.
    private func check(ids: [String], lane: SlackAPI.Lane, force: Bool) async {
        guard let api, !ids.isEmpty else { return }
        let me = self.me
        let jobs: [(String, String?, Bool)] = ids.compactMap { id in
            guard let c = byID[id] else { return nil }
            if !force && Date().timeIntervalSince1970 - c.checkedAt < 60 { return nil }
            return (id, c.seenTs, state.didInitialScan && c.seenTs == nil)
        }
        let results: [CheckResult] = await withTaskGroup(of: CheckResult?.self) { group in
            for (id, seen, needsLastRead) in jobs {
                group.addTask {
                    var seenTs = seen
                    var lastRead: String? = nil
                    if needsLastRead, let info = try? await api.info(id, lane: lane),
                       let lr = info.lastRead, lr != "0000000000.000000" {
                        lastRead = lr
                        seenTs = lr
                    }
                    if let seenTs {
                        guard let page = try? await api.history(id, limit: 10, oldest: seenTs, lane: lane) else { return nil }
                        let real = page.messages.filter { !$0.isNoise }
                        if real.isEmpty {
                            // Nothing new: still learn the latest message if we never had it.
                            let latest = (try? await api.history(id, limit: 3, lane: lane))?.messages.first(where: { !$0.isNoise })
                            return CheckResult(id: id, latest: latest, newer: [], lastRead: lastRead)
                        }
                        return CheckResult(id: id, latest: real.first, newer: real, lastRead: lastRead)
                    }
                    guard let page = try? await api.history(id, limit: 3, lane: lane) else { return nil }
                    let latest = page.messages.first(where: { !$0.isNoise }) ?? page.messages.first
                    return CheckResult(id: id, latest: latest, newer: [], lastRead: lastRead)
                }
            }
            var out: [CheckResult] = []
            for await r in group { if let r { out.append(r) } }
            return out
        }
        guard !results.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        var s = state
        func apply(_ c: inout ConvState, _ r: CheckResult) {
            c.checkedAt = now
            if let lr = r.lastRead { c.seenTs = TS.max(c.seenTs, lr) }
            if let msg = r.latest, TS.greater(msg.ts, than: c.latestTs) || c.latestTs == nil {
                c.latestTs = msg.ts
                c.latestUser = msg.user ?? (msg.botName.map { "bot:" + $0 })
                c.latestText = msg.previewText
            }
            let fromOthers = r.newer.filter { $0.user != me && TS.greater($0.ts, than: c.seenTs) }
            c.unreadCount = fromOthers.count
            c.mentionCount = fromOthers.filter { $0.text.contains("<@\(me)>") }.count
        }
        let index = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for i in s.dms.indices { if let r = index[s.dms[i].id] { apply(&s.dms[i], r) } }
        for i in s.channels.indices { if let r = index[s.channels[i].id] { apply(&s.channels[i], r) } }
        state = s
        dir.absorb(results.compactMap(\.latest))
    }

    /// For conversations that look unread here, ask Slack whether they were read elsewhere.
    private func syncReadMarkers() async {
        guard let api else { return }
        let unread = (state.dms + starredConvs).filter(isUnread).prefix(15).map(\.id)
        let marks: [(String, String?)] = await withTaskGroup(of: (String, String?).self) { group in
            for id in unread {
                group.addTask { (id, (try? await api.info(id, lane: .background))?.lastRead) }
            }
            var out: [(String, String?)] = []
            for await r in group { out.append(r) }
            return out
        }
        guard !marks.isEmpty else { return }
        var s = state
        for (id, lastRead) in marks {
            guard let lastRead, lastRead != "0000000000.000000" else { continue }
            Self.update(&s, id) { c in
                c.seenTs = TS.max(c.seenTs, lastRead)
                if !TS.greater(c.latestTs, than: c.seenTs) { c.unreadCount = 0; c.mentionCount = 0 }
            }
        }
        state = s
    }

    private static func update(_ s: inout HomeState, _ id: String, _ change: (inout ConvState) -> Void) {
        if let i = s.dms.firstIndex(where: { $0.id == id }) { change(&s.dms[i]) }
        if let i = s.channels.firstIndex(where: { $0.id == id }) { change(&s.channels[i]) }
    }

    private func update(_ id: String, _ change: (inout ConvState) -> Void) {
        var s = state
        Self.update(&s, id, change)
        state = s
    }

    func refreshMentions() async {
        guard let api, let account = state.account else { return }
        do {
            var found = try await api.searchMessages("<@\(account.userID)>", count: 40)
            if found.isEmpty && !account.userName.isEmpty {
                found = try await api.searchMessages("@\(account.userName)", count: 40)
            }
            mentions = found.filter { $0.user != account.userID }
        } catch {
            if mentions.isEmpty, !(error is CancellationError) { self.error = error.localizedDescription }
        }
    }

    func markMentionsSeen() {
        guard let newest = mentions.first?.ts, TS.greater(newest, than: state.mentionsSeenTs) else { return }
        state.mentionsSeenTs = newest
        scheduleSave()
    }

    /// Called while a conversation is on screen: records the newest message as read here and on Slack.
    func markRead(channel: String, ts: String, latest: SlackMessage?) {
        guard let c = byID[channel] else { return }
        let newer = TS.greater(ts, than: c.seenTs)
        let latestChanged = latest.map { TS.greater($0.ts, than: c.latestTs) } ?? false
        guard newer || latestChanged || c.unreadCount > 0 else { return }
        update(channel) { c in
            if let latest, TS.greater(latest.ts, than: c.latestTs) {
                c.latestTs = latest.ts
                c.latestUser = latest.user
                c.latestText = latest.previewText
            }
            if TS.greater(ts, than: c.seenTs) { c.seenTs = ts }
            c.unreadCount = 0
            c.mentionCount = 0
            c.checkedAt = Date().timeIntervalSince1970
        }
        scheduleSave()
        if newer, let api { Task { try? await api.mark(channel: channel, ts: ts) } }
    }

    // MARK: - Organising

    func toggleStar(_ id: String) {
        if let i = state.starred.firstIndex(of: id) { state.starred.remove(at: i) }
        else { state.starred.append(id) }
        Haptics.tap()
        scheduleSave()
        if isStarred(id) { Task { await check(ids: [id], lane: .interactive, force: true) } }
    }

    func toggleMute(_ id: String) {
        if state.muted.contains(id) { state.muted.remove(id) } else { state.muted.insert(id) }
        Haptics.tap()
        scheduleSave()
    }

    func toggleCollapsed(_ section: String) {
        if state.collapsed.contains(section) { state.collapsed.remove(section) } else { state.collapsed.insert(section) }
        scheduleSave()
    }

    func markAllRead() {
        var s = state
        for i in s.dms.indices { s.dms[i].seenTs = TS.max(s.dms[i].seenTs, s.dms[i].latestTs); s.dms[i].unreadCount = 0; s.dms[i].mentionCount = 0 }
        for i in s.channels.indices { s.channels[i].seenTs = TS.max(s.channels[i].seenTs, s.channels[i].latestTs); s.channels[i].unreadCount = 0; s.channels[i].mentionCount = 0 }
        state = s
        Haptics.success()
        scheduleSave()
    }

    /// Most recently used reactions first, for the quick-reaction row.
    func recordReaction(_ name: String) {
        var list = state.recentReactions.filter { $0 != name }
        list.insert(name, at: 0)
        state.recentReactions = Array(list.prefix(12))
        scheduleSave()
    }

    // MARK: - Links

    func handle(url: URL) {
        // relay://c/<channel>[/t/<thread_ts>]   relay://u/<user>
        guard url.scheme == "relay" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        switch url.host {
        case "c":
            guard let channel = parts.first else { return }
            var thread: String? = nil
            if parts.count >= 3, parts[1] == "t" { thread = parts[2] }
            link = ConversationLink(channelID: channel, threadTs: thread)
        case "u":
            guard let user = parts.first else { return }
            profile = ProfileLink(userID: user)
        default:
            break
        }
    }

    /// Opens (or creates) the DM with a person.
    func openDM(with userID: String) async {
        if let existing = state.dms.first(where: { $0.kind == .im && $0.userID == userID }) {
            link = ConversationLink(channelID: existing.id)
            return
        }
        guard let api else { return }
        struct Opened: Decodable { struct C: Decodable { let id: String }; let channel: C }
        do {
            let r: Opened = try await api.call("conversations.open", ["users": userID])
            var conv = ConvState(id: r.channel.id, kind: .im, name: userID, userID: userID, created: Date().timeIntervalSince1970)
            conv.checkedAt = 0
            if !state.dms.contains(where: { $0.id == conv.id }) { state.dms.append(conv) }
            link = ConversationLink(channelID: r.channel.id)
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Background

    /// Background refresh: quick DM scan + mentions, then a local notification for anything new
    /// from someone else. Channels never notify (the point is to check them on purpose).
    func backgroundCheck() async {
        guard isSignedIn, notificationsOn else { return }
        lastHomeRefresh = .distantPast
        await refreshHome(full: false)
        var notes: [(String, String, String, String?)] = []   // title, body, channel, thread
        var s = state
        for i in s.dms.indices {
            let c = s.dms[i]
            guard isUnread(c), !s.muted.contains(c.id), let latest = c.latestTs,
                  TS.greater(latest, than: c.notifiedTs) else { continue }
            s.dms[i].notifiedTs = latest
            notes.append((title(for: c), plain(c.latestText ?? ""), c.id, nil))
        }
        if let newest = mentions.first?.ts {
            for m in mentions where TS.greater(m.ts, than: TS.max(s.mentionsNotifiedTs, s.mentionsSeenTs)) && !m.isDirect {
                notes.append(("\(name(for: m.user)) in #\(m.channelName)", plain(m.text), m.channelID, m.threadTs))
            }
            s.mentionsNotifiedTs = TS.max(s.mentionsNotifiedTs, newest)
        }
        state = s
        saveNow()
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

    /// Debounced and written off the main thread: the state holds every channel you're in.
    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            self.saveNow()
        }
    }

    private func saveNow() {
        let snapshot = state
        let file = stateFile
        DispatchQueue.global(qos: .utility).async { file.save(snapshot) }
    }
}
