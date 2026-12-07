import SwiftUI

struct MainTabs: View {
    @EnvironmentObject private var store: RelayStore
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Inbox", systemImage: "tray") }
                .tag(0)
            MentionsView()
                .tabItem { Label("Mentions", systemImage: store.hasUnreadMentions ? "at.badge.plus" : "at") }
                .tag(1)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(2)
        }
        .sheet(item: $store.link) { link in
            NavigationView {
                ConversationScreen(channelID: link.channelID, threadTs: nil, title: store.title(forChannel: link.channelID),
                                   openThread: link.threadTs, showsClose: true)
            }
            .navigationViewStyle(.stack)
            .environmentObject(store)
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: RelayStore
    @State private var pickingChannels = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.state.account?.team.uppercased() ?? "SLACK")
                            .font(Typo.semibold(12))
                            .tracking(1.2)
                            .foregroundColor(Ink.secondary)
                        Text("Relay")
                            .font(Typo.display(34))
                            .foregroundColor(Ink.primary)
                        Text(summary)
                            .font(Typo.medium(14))
                            .foregroundColor(Ink.secondary)
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
                }

                if let error = store.error {
                    Section {
                        ErrorBanner(message: error)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                }

                Section(header: header("Direct messages")) {
                    if store.recentDMs.isEmpty {
                        Text(store.loadingHome ? "Looking for conversations…" : "No direct messages yet.")
                            .font(Typo.regular(15))
                            .foregroundColor(Ink.secondary)
                            .listRowBackground(Ink.card)
                    }
                    ForEach(store.recentDMs) { conv in
                        row(conv)
                    }
                }

                Section(header: HStack {
                    header("Your channels")
                    Spacer()
                    Button(store.pinned.isEmpty ? "Choose" : "Edit") { pickingChannels = true }
                        .font(Typo.semibold(13))
                        .foregroundColor(Ink.primary)
                        .textCase(nil)
                }) {
                    if store.pinned.isEmpty {
                        Text("Pick up to \(RelayStore.maxPinned) channels worth checking. Everything else stays out of sight.")
                            .font(Typo.regular(15))
                            .foregroundColor(Ink.secondary)
                            .listRowBackground(Ink.card)
                    }
                    ForEach(store.pinned) { conv in
                        row(conv)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .pageBackground()
            .refreshable { await store.refreshHome(full: true) }
            .navigationBarHidden(true)
            .sheet(isPresented: $pickingChannels) {
                ChannelPickerView().environmentObject(store)
            }
            .task { await store.refreshHome(full: false) }
        }
        .navigationViewStyle(.stack)
    }

    private var summary: String {
        let unread = (store.recentDMs + store.pinned).filter(store.isUnread).count
        if store.loadingHome && store.recentDMs.isEmpty { return "Checking in…" }
        return unread == 0 ? "All caught up." : "\(unread) conversation\(unread == 1 ? "" : "s") waiting."
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(Typo.semibold(13))
            .foregroundColor(Ink.secondary)
            .textCase(nil)
    }

    private func row(_ conv: ConvState) -> some View {
        ZStack {
            NavigationLink(destination: ConversationScreen(channelID: conv.id, threadTs: nil, title: store.title(for: conv))) {
                EmptyView()
            }
            .opacity(0)
            ConversationRow(conv: conv)
        }
        .listRowBackground(Ink.card)
        .listRowSeparatorTint(Ink.hairline)
    }
}

struct ConversationRow: View {
    @EnvironmentObject private var store: RelayStore
    let conv: ConvState

    var body: some View {
        let unread = store.isUnread(conv)
        HStack(spacing: 12) {
            Avatar(text: store.title(for: conv), kind: conv.kind)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.title(for: conv))
                        .font(unread ? Typo.bold(16) : Typo.semibold(16))
                        .foregroundColor(Ink.primary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let ts = conv.latestTs {
                        Text(Day.relative(TS.date(ts)))
                            .font(Typo.medium(12))
                            .foregroundColor(unread ? Ink.primary : Ink.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Text(preview)
                        .font(Typo.regular(14))
                        .foregroundColor(unread ? Ink.primary : Ink.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if unread {
                        Circle().fill(Ink.primary).frame(width: 9, height: 9)
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private var preview: String {
        guard let text = conv.latestText else { return " " }
        let body = store.plain(text)
        if conv.latestUser == store.me { return "You: " + body }
        if conv.kind != .im, let u = conv.latestUser, !u.hasPrefix("bot:") { return store.name(for: u) + ": " + body }
        return body
    }
}

/// Monochrome initials disc; channels get a #.
struct Avatar: View {
    let text: String
    var kind: ConvKind = .im
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            Circle().fill(kind == .im ? Ink.primary : Ink.fill)
            Text(initials)
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundColor(kind == .im ? Ink.inverse : Ink.primary)
        }
        .frame(width: size, height: size)
    }

    private var initials: String {
        switch kind {
        case .channel: return "#"
        case .group: return "🔒"
        case .mpim: return String(text.split(separator: ",").count)
        case .im:
            let words = text.split(separator: " ").prefix(2)
            let s = words.compactMap { $0.first.map(String.init) }.joined()
            return s.isEmpty ? "?" : s.uppercased()
        }
    }
}
