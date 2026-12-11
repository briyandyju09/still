import SwiftUI

// MARK: - DMs tab

struct DMsView: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory

    private var dms: [ConvState] {
        store.state.dms
            .filter { $0.latestTs != nil }
            .sorted { TS.greater($0.latestTs, than: $1.latestTs) }
    }

    var body: some View {
        NavigationView {
            List {
                if dms.isEmpty {
                    Text(store.loadingHome ? "Looking for conversations…" : "No direct messages yet.")
                        .font(.system(size: 15))
                        .foregroundColor(S.secondary)
                        .padding(16)
                        .plainRow()
                }
                ForEach(dms) { conv in
                    ZStack {
                        NavigationLink(destination: ConversationScreen(channelID: conv.id, threadTs: nil,
                                                                       title: store.title(for: conv))) { EmptyView() }
                            .opacity(0)
                        DMRow(conv: conv)
                    }
                    .plainRow()
                    .swipeActions(edge: .trailing) {
                        if store.isUnread(conv) {
                            Button { store.markRead(channel: conv.id, ts: conv.latestTs ?? "", latest: nil) } label: {
                                Label("Read", systemImage: "checkmark")
                            }
                            .tint(S.green)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .background(S.bg.ignoresSafeArea())
            .refreshable { await store.refreshHome(full: true) }
            .navigationTitle("Direct messages")
            .navigationBarTitleDisplayMode(.large)
        }
        .navigationViewStyle(.stack)
    }
}

struct DMRow: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    let conv: ConvState

    var body: some View {
        let unread = store.isUnread(conv)
        HStack(alignment: .top, spacing: 12) {
            ConversationIcon(conv: conv, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.title(for: conv))
                        .font(.system(size: 16, weight: unread ? .heavy : .semibold))
                        .foregroundColor(S.text)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let ts = conv.latestTs {
                        Text(Day.relative(TS.date(ts)))
                            .font(.system(size: 13, weight: unread ? .semibold : .regular))
                            .foregroundColor(unread ? S.text : S.secondary)
                    }
                }
                HStack(alignment: .top, spacing: 6) {
                    Text(preview)
                        .font(.system(size: 15))
                        .foregroundColor(unread ? S.text : S.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if unread { CountBadge(count: max(1, conv.unreadCount)) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onAppear { store.noteVisible(conv.id) }
    }

    private var preview: String {
        guard let text = conv.latestText else { return " " }
        let body = store.plain(text)
        if conv.latestUser == store.me { return "You: " + body }
        if conv.kind == .mpim, let u = conv.latestUser, !u.hasPrefix("bot:") { return dir.name(u) + ": " + body }
        return body
    }
}

// MARK: - Activity tab (mentions)

struct ActivityView: View {
    @EnvironmentObject private var store: RelayStore
    @State private var seenBefore: String?

    var body: some View {
        NavigationView {
            List {
                if store.mentions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bell").font(.system(size: 30)).foregroundColor(S.tertiary)
                        Text("No mentions yet").font(.system(size: 17, weight: .bold)).foregroundColor(S.text)
                        Text("When someone @mentions you, it shows up here.")
                            .font(.system(size: 15)).foregroundColor(S.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(40)
                    .plainRow()
                }
                ForEach(store.mentions) { m in
                    ZStack {
                        NavigationLink(destination: destination(m)) { EmptyView() }.opacity(0)
                        ActivityRow(match: m, isNew: TS.greater(m.ts, than: seenBefore), verb: "mentioned you")
                    }
                    .plainRow()
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .background(S.bg.ignoresSafeArea())
            .refreshable { await store.refreshMentions() }
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.large)
            .task { if store.mentions.isEmpty { await store.refreshMentions() } }
            .onAppear { seenBefore = store.state.mentionsSeenTs }
            .onDisappear { store.markMentionsSeen() }
        }
        .navigationViewStyle(.stack)
    }

    private func destination(_ m: SearchMatch) -> some View {
        let title = m.isDirect ? store.name(for: m.user) : "#" + m.channelName
        return ConversationScreen(channelID: m.channelID, threadTs: nil, title: title, openThread: m.threadTs)
    }
}

struct ActivityRow: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    let match: SearchMatch
    let isNew: Bool
    let verb: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            UserAvatar(userID: match.user, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    headline.lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Day.relative(match.date))
                        .font(.system(size: 12))
                        .foregroundColor(S.secondary)
                    if isNew { Circle().fill(S.link).frame(width: 8, height: 8) }
                }
                if match.threadTs != nil {
                    Text("in a thread").font(.system(size: 12)).foregroundColor(S.tertiary)
                }
                MessageBody(blocks: Mrkdwn.parse(match.text), context: store.mrkdwn, size: 15)
                    .lineLimit(4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(isNew ? S.mentionBg.opacity(0.5) : Color.clear)
        .contentShape(Rectangle())
    }

    private var headline: Text {
        let who: Text = Text(author).font(.system(size: 15, weight: .bold)).foregroundColor(S.text)
        let verbText: String = verb.map { " \($0) in " } ?? " in "
        let mid: Text = Text(verbText).font(.system(size: 15)).foregroundColor(S.secondary)
        let place: String = match.isDirect ? "a DM" : "#" + match.channelName
        let whereText: Text = Text(place).font(.system(size: 15, weight: .semibold)).foregroundColor(S.text)
        return who + mid + whereText
    }

    private var author: String {
        if let u = match.user { return dir.name(u) }
        return match.username.isEmpty ? "Someone" : match.username
    }
}

// MARK: - Profile

struct ProfileView: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    @Environment(\.dismiss) private var dismiss
    let userID: String

    var body: some View {
        let u = dir.user(userID)
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AvatarImage(url: (u?.avatarLarge ?? u?.avatar).flatMap(URL.init(string:)), fallback: u?.name ?? "", size: 140)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(u?.name ?? "…").font(.system(size: 26, weight: .black)).foregroundColor(S.text)
                        if let real = u?.realName, !real.isEmpty, real != u?.name {
                            Text(real).font(.system(size: 16)).foregroundColor(S.secondary)
                        }
                        if let title = u?.title, !title.isEmpty {
                            Text(title).font(.system(size: 16)).foregroundColor(S.text)
                        }
                        if let handle = u?.handle, !handle.isEmpty {
                            Text("@" + handle).font(.system(size: 14)).foregroundColor(S.secondary)
                        }
                    }
                    if u?.statusEmoji != nil || u?.statusText != nil {
                        HStack(spacing: 8) {
                            if let e = u?.statusEmoji {
                                EmojiView(name: e.trimmingCharacters(in: CharacterSet(charactersIn: ":")), size: 18)
                            }
                            Text(u?.statusText ?? "").font(.system(size: 15)).foregroundColor(S.text)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).stroke(S.hairline))
                    }
                    if userID != store.me {
                        Button {
                            dismiss()
                            Task { await store.openDM(with: userID) }
                        } label: {
                            Label("Message", systemImage: "bubble.left.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(RoundedRectangle(cornerRadius: 8).fill(S.green))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(S.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.foregroundColor(S.text)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
