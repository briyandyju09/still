import Foundation
import SwiftUI
import UIKit

/// Messages for one channel/DM, or one thread when `threadTs` is set.
@MainActor
final class ConversationModel: ObservableObject {
    let channelID: String
    let threadTs: String?

    @Published private(set) var messages: [SlackMessage] = []
    @Published private(set) var loading = false
    @Published private(set) var loadingOlder = false
    @Published private(set) var hasMore = false
    @Published var error: String?

    private var cursor: String?
    private var pollTask: Task<Void, Never>?
    private let store: RelayStore

    init(channelID: String, threadTs: String? = nil) {
        self.channelID = channelID
        self.threadTs = threadTs
        self.store = RelayStore.shared
    }

    private var api: SlackAPI? { store.api }

    // MARK: Loading

    func loadInitial() async {
        guard let api, messages.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            if let threadTs {
                let page = try await api.replies(channelID, ts: threadTs, limit: 200)
                messages = page.messages.filter { !$0.isNoise }
                cursor = nil
                hasMore = false
            } else {
                let page = try await api.history(channelID, limit: 40)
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
            let page = try await api.history(channelID, limit: 40, cursor: cursor)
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
                let newest = messages.last(where: { $0.state == .sent })?.ts ?? threadTs
                fresh = try await api.replies(channelID, ts: threadTs, limit: 100, oldest: newest).messages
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
        guard let last = messages.last(where: { $0.state == .sent }) else { return }
        if threadTs == nil {
            store.markRead(channel: channelID, ts: last.ts, latest: last)
        }
    }

    // MARK: Polling

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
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
        Haptics.tap()
        Task {
            do { try await api.react(add: adding, channel: channelID, ts: message.ts, name: name) }
            catch { await refresh() }
        }
    }
}
