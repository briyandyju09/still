import Foundation
import SwiftUI
import UIKit

/// One rendered line of the conversation, computed once per change (not per redraw).
struct MessageRowData: Identifiable, Equatable {
    let message: SlackMessage
    let blocks: [MBlock]
    /// Avatar + name + time, or a compact continuation line.
    let showHeader: Bool
    /// "Today", "Yesterday", "Monday, 3 March" before this message.
    let day: String?
    /// First message of a thread view.
    let isParent: Bool
    var id: String { message.id }
}

/// Messages for one channel/DM, or one thread when `threadTs` is set.
@MainActor
final class ConversationModel: ObservableObject {
    let channelID: String
    let threadTs: String?

    @Published private(set) var messages: [SlackMessage] = [] {
        didSet { rebuildRows() }
    }
    /// Oldest first.
    @Published private(set) var rows: [MessageRowData] = []
    @Published private(set) var loading = false
    @Published private(set) var loadingOlder = false
    @Published private(set) var hasMore = false
    @Published var error: String?
    @Published var editing: SlackMessage?

    private var cursor: String?
    private var pollTask: Task<Void, Never>?
    private let store: RelayStore

    init(channelID: String, threadTs: String? = nil) {
        self.channelID = channelID
        self.threadTs = threadTs
        self.store = RelayStore.shared
    }

    private var api: SlackAPI? { store.api }

    // MARK: Rows

    private func rebuildRows() {
        var out: [MessageRowData] = []
        out.reserveCapacity(messages.count)
        var prev: SlackMessage?
        let cal = Calendar.current
        for (i, m) in messages.enumerated() {
            let date = m.date
            var day: String? = nil
            if let p = prev {
                if !cal.isDate(p.date, inSameDayAs: date) { day = DayLabel.text(for: date) }
            } else if threadTs == nil {
                day = DayLabel.text(for: date)
            }
            let sameAuthor = prev.map { $0.authorKey == m.authorKey } ?? false
            let close = prev.map { date.timeIntervalSince($0.date) < 300 } ?? false
            let isParent = threadTs != nil && i == 0
            let afterParent = threadTs != nil && i == 1
            let header = !(sameAuthor && close && day == nil) || afterParent || isParent
            out.append(MessageRowData(message: m, blocks: Mrkdwn.parse(m.text), showHeader: header,
                                      day: day, isParent: isParent))
            prev = m
        }
        rows = out
    }

    // MARK: Loading

    func loadInitial() async {
        guard let api, messages.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            if let threadTs {
                let page = try await api.replies(channelID, ts: threadTs, limit: 200)
                store.dir.absorb(page.messages)
                messages = page.messages.filter { !$0.isNoise }
                cursor = nil
                hasMore = false
            } else {
                let page = try await api.history(channelID, limit: 50)
                store.dir.absorb(page.messages)
                messages = page.messages.filter { !$0.isNoise }.reversed()
                cursor = page.nextCursor
                hasMore = page.hasMore && page.nextCursor != nil
            }
            error = nil
            markRead()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadOlder() async {
        guard let api, threadTs == nil, hasMore, let cursor, !loadingOlder else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        do {
            let page = try await api.history(channelID, limit: 60, cursor: cursor)
            store.dir.absorb(page.messages)
            let older = page.messages.filter { !$0.isNoise }.reversed()
            let known = Set(messages.map(\.ts))
            messages.insert(contentsOf: older.filter { !known.contains($0.ts) }, at: 0)
            self.cursor = page.nextCursor
            hasMore = page.hasMore && page.nextCursor != nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Re-reads the newest messages and merges them (new messages, edits, reactions, reply counts).
    func refresh() async {
        guard let api, !loading else { return }
        do {
            let fresh: [SlackMessage]
            if let threadTs {
                // Whole thread: picks up edits and reactions too. Threads are short.
                fresh = try await api.replies(channelID, ts: threadTs, limit: 200).messages
                let ids = Set(fresh.map(\.ts))
                // Drop messages deleted elsewhere.
                let kept = messages.filter { $0.state != .sent || ids.contains($0.ts) }
                if kept.count != messages.count { messages = kept }
            } else {
                let page = try await api.history(channelID, limit: 20)
                var batch = Array(page.messages.reversed())
                if let ourNewest = messages.last(where: { $0.state == .sent })?.ts,
                   let oldestFresh = batch.first?.ts, TS.greater(oldestFresh, than: ourNewest), page.hasMore {
                    // More than 20 new messages: fill the gap.
                    let gap = try await api.history(channelID, limit: 100, oldest: ourNewest)
                    batch = Array(gap.messages.reversed()) + batch
                }
                fresh = batch
            }
            store.dir.absorb(fresh)
            merge(fresh.filter { !$0.isNoise })
            error = nil
        } catch {
            if messages.isEmpty { self.error = error.localizedDescription }
        }
    }

    private func merge(_ fresh: [SlackMessage]) {
        guard !fresh.isEmpty else { return }
        var list = messages
        var index: [String: Int] = [:]
        for (i, m) in list.enumerated() where m.state == .sent { index[m.ts] = i }
        var appended = false
        for var m in fresh {
            if let i = index[m.ts] {
                m.localID = list[i].localID
                if list[i] != m { list[i] = m }
            } else if !list.contains(where: { $0.state != .sent && $0.ts == m.ts }) {
                list.append(m)
                index[m.ts] = list.count - 1
                appended = true
            }
        }
        if appended {
            // Keep pending sends at the bottom, everything else by time.
            let sent = list.filter { $0.state == .sent }.sorted { TS.parts($0.ts) < TS.parts($1.ts) }
            let pending = list.filter { $0.state != .sent }
            list = sent + pending
        }
        if list != messages { messages = list }
        if appended { markRead() }
    }

    func markRead() {
        guard threadTs == nil, let last = messages.last(where: { $0.state == .sent }) else { return }
        store.markRead(channel: channelID, ts: last.ts, latest: last)
    }

    // MARK: Polling

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if UIApplication.shared.applicationState == .active { await self.refresh() }
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: Sending

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let editing {
            self.editing = nil
            saveEdit(editing, text: text)
            return
        }
        let pending = SlackMessage(pendingText: text, user: store.me, threadTs: threadTs)
        messages.append(pending)
        Task { await deliver(pending) }
    }

    func retry(_ message: SlackMessage) {
        guard let i = messages.firstIndex(where: { $0.localID == message.localID }) else { return }
        messages[i].state = .sending
        let m = messages[i]
        Task { await deliver(m) }
    }

    func discard(_ message: SlackMessage) {
        messages.removeAll { $0.localID == message.localID }
    }

    private func deliver(_ pending: SlackMessage) async {
        guard let api else { return }
        do {
            let result = try await api.post(channel: channelID, text: pending.text, threadTs: threadTs)
            guard let i = messages.firstIndex(where: { $0.localID == pending.localID }) else { return }
            var sent = result.message ?? pending
            sent.ts = result.ts.isEmpty ? pending.ts : result.ts
            sent.state = .sent
            sent.localID = pending.localID
            if sent.user == nil { sent.user = store.me }
            // A poll may already have delivered the same message; drop the duplicate.
            if let dup = messages.firstIndex(where: { $0.state == .sent && $0.ts == sent.ts }), dup != i {
                messages.remove(at: i)
            } else {
                messages[i] = sent
            }
            Haptics.tap()
            markRead()
        } catch {
            if let i = messages.firstIndex(where: { $0.localID == pending.localID }) {
                messages[i].state = .failed
            }
            self.error = error.localizedDescription
            Haptics.warning()
        }
    }

    // MARK: Edit / delete

    func canModify(_ m: SlackMessage) -> Bool { m.state == .sent && m.user == store.me }

    private func saveEdit(_ m: SlackMessage, text: String) {
        guard let api, let i = messages.firstIndex(where: { $0.localID == m.localID }) else { return }
        let before = messages[i]
        messages[i].text = text
        messages[i].edited = true
        Task {
            do { try await api.update(channel: channelID, ts: m.ts, text: text) }
            catch {
                if let j = messages.firstIndex(where: { $0.localID == m.localID }) { messages[j] = before }
                self.error = error.localizedDescription
            }
        }
    }

    func delete(_ m: SlackMessage) {
        guard let api, canModify(m) else { return }
        let before = messages
        messages.removeAll { $0.localID == m.localID }
        Haptics.thud()
        Task {
            do { try await api.delete(channel: channelID, ts: m.ts) }
            catch {
                messages = before
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: Reactions

    func toggleReaction(_ name: String, on message: SlackMessage) {
        guard let api, message.state == .sent,
              let i = messages.firstIndex(where: { $0.localID == message.localID }) else { return }
        let me = store.me
        var m = messages[i]
        let adding: Bool
        if let r = m.reactions.firstIndex(where: { $0.name == name }) {
            adding = !m.reactions[r].users.contains(me)
            if adding {
                m.reactions[r].count += 1
                m.reactions[r].users.append(me)
            } else {
                m.reactions[r].count -= 1
                m.reactions[r].users.removeAll { $0 == me }
                if m.reactions[r].count <= 0 { m.reactions.remove(at: r) }
            }
        } else {
            adding = true
            m.reactions.append(SlackReaction(name: name, count: 1, users: [me]))
        }
        messages[i] = m
        if adding { store.recordReaction(name) }
        Haptics.tap()
        Task {
            do { try await api.react(add: adding, channel: channelID, ts: message.ts, name: name) }
            catch { await refresh() }
        }
    }
}

enum DayLabel {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale.current
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f
    }()
    private static let yearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale.current
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale.current
        f.setLocalizedDateFormatFromTemplate("jmm")
        return f
    }()

    static func text(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if cal.isDate(date, equalTo: Date(), toGranularity: .year) { return formatter.string(from: date) }
        return yearFormatter.string(from: date)
    }

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
}
