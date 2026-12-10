import SwiftUI

struct MainTabs: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Home", systemImage: tab == 0 ? "house.fill" : "house") }
                .tag(0)
            DMsView()
                .tabItem { Label("DMs", systemImage: tab == 1 ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right") }
                .badge(store.unreadDMCount)
                .tag(1)
            ActivityView()
                .tabItem { Label("Activity", systemImage: tab == 2 ? "bell.fill" : "bell") }
                .badge(store.unreadMentionCount)
                .tag(2)
            YouView()
                .tabItem { Label("You", systemImage: tab == 3 ? "person.crop.circle.fill" : "person.crop.circle") }
                .tag(3)
        }
        .sheet(item: $store.link) { link in
            NavigationView {
                ConversationScreen(channelID: link.channelID, threadTs: nil, title: store.title(forChannel: link.channelID),
                                   openThread: link.threadTs, showsClose: true)
            }
            .navigationViewStyle(.stack)
            .environmentObject(store)
            .environmentObject(dir)
            // While this sheet is up it presents profiles itself (one sheet per presenter on iOS 15).
            .sheet(item: $store.profile) { p in
                ProfileView(userID: p.userID).environmentObject(store).environmentObject(dir)
            }
        }
        .background(
            Color.clear.sheet(item: store.link == nil ? $store.profile : .constant(nil)) { p in
                ProfileView(userID: p.userID).environmentObject(store).environmentObject(dir)
            }
        )
    }
}

// MARK: - Home (sidebar)

struct HomeView: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    @State private var jumping = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                List {
                    if let error = store.error {
                        ErrorStrip(message: error) { store.error = nil }
                            .plainRow()
                    }

                    if !store.unreads.isEmpty {
                        sectionHeader("Unreads", key: "unreads") {
                            Button("Mark all read") { store.markAllRead() }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(S.link)
                                .buttonStyle(.plain)
                        }
                        if !store.isCollapsed("unreads") {
                            ForEach(store.unreads.prefix(30)) { conv in SidebarRow(conv: conv, section: "u") }
                        }
                    }

                    if !store.starredConvs.isEmpty {
                        sectionHeader("Starred", key: "starred")
                        if !store.isCollapsed("starred") {
                            ForEach(store.starredConvs) { conv in SidebarRow(conv: conv, section: "s") }
                        }
                    }

                    sectionHeader("Channels", key: "channels") {
                        Text("\(store.channelList.count + store.starredConvs.filter { !$0.isDirect }.count)")
                            .font(.system(size: 13))
                            .foregroundColor(S.tertiary)
                    }
                    if !store.isCollapsed("channels") {
                        if store.channelList.isEmpty {
                            Text(store.loadingHome ? "Loading channels…" : "No channels yet.")
                                .font(.system(size: 15))
                                .foregroundColor(S.secondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .plainRow()
                        }
                        ForEach(store.channelList) { conv in SidebarRow(conv: conv, section: "c") }
                    }

                    sectionHeader("Direct messages", key: "dms")
                    if !store.isCollapsed("dms") {
                        ForEach(store.recentDMs.prefix(20)) { conv in SidebarRow(conv: conv, section: "d") }
                    }

                    Color.clear.frame(height: 24).plainRow()
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 1)
                .refreshable { await store.refreshHome(full: true) }
            }
            .background(S.bg.ignoresSafeArea())
            .navigationBarHidden(true)
            .background(
                NavigationLink(destination: JumpToView(), isActive: $jumping) { EmptyView() }.hidden()
            )
            .task { await store.refreshHome(full: false) }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(String(store.state.account?.team.prefix(1) ?? "S").uppercased())
                    .font(.system(size: 18, weight: .black))
                    .foregroundColor(S.aubergine)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white))
                Text(store.state.account?.team ?? "Slack")
                    .font(.system(size: 20, weight: .black))
                    .foregroundColor(S.onAubergine)
                    .lineLimit(1)
                Spacer()
                if store.loadingHome { ProgressView().tint(.white) }
                UserAvatar(userID: store.me, size: 30)
            }
            Button { jumping = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text("Jump to or search…")
                    Spacer()
                }
                .font(.system(size: 15))
                .foregroundColor(Color.white.opacity(0.8))
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.16)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(S.aubergine.ignoresSafeArea(edges: .top))
    }

    private func sectionHeader(_ title: String, key: String) -> some View {
        sectionHeader(title, key: key) { EmptyView() }
    }

    private func sectionHeader<T: View>(_ title: String, key: String, @ViewBuilder trailing: () -> T) -> some View {
        let t = trailing()
        return SidebarHeader(title: title, collapsed: store.isCollapsed(key), trailing: { AnyView(t) }) {
            withAnimation(.easeOut(duration: 0.2)) { store.toggleCollapsed(key) }
        }
        .plainRow()
    }
}

extension View {
    /// Full-width list row without insets, separators or a background of its own.
    func plainRow() -> some View {
        self
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(S.bg)
    }
}

/// One sidebar line: icon, name, unread weight, badge. Checks its unread state when it scrolls in.
struct SidebarRow: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    let conv: ConvState
    let section: String

    var body: some View {
        let unread = store.isUnread(conv)
        let muted = store.isMuted(conv.id)
        let badge = muted ? 0 : store.badge(for: conv)
        ZStack {
            NavigationLink(destination: ConversationScreen(channelID: conv.id, threadTs: nil,
                                                           title: store.displayTitle(for: conv))) { EmptyView() }
                .opacity(0)
            HStack(spacing: 10) {
                ConversationIcon(conv: conv, size: conv.isDirect ? 24 : 20,
                                 color: unread && !muted ? S.text : S.secondary)
                    .frame(width: 24)
                Text(store.title(for: conv))
                    .font(.system(size: 17, weight: unread && !muted ? .bold : .regular))
                    .foregroundColor(muted ? S.tertiary : unread ? S.text : S.secondary)
                    .lineLimit(1)
                if muted {
                    Image(systemName: "bell.slash").font(.system(size: 11)).foregroundColor(S.tertiary)
                }
                Spacer(minLength: 6)
                if badge > 0 { CountBadge(count: badge) }
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .plainRow()
        .onAppear { store.noteVisible(conv.id) }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if unread {
                Button { store.markRead(channel: conv.id, ts: conv.latestTs ?? "", latest: nil) } label: {
                    Label("Read", systemImage: "checkmark")
                }
                .tint(S.green)
            }
            Button { store.toggleMute(conv.id) } label: {
                Label(muted ? "Unmute" : "Mute", systemImage: muted ? "bell" : "bell.slash")
            }
            .tint(Color(hex: 0x616061))
        }
        .swipeActions(edge: .leading) {
            Button { store.toggleStar(conv.id) } label: {
                Label(store.isStarred(conv.id) ? "Unstar" : "Star", systemImage: store.isStarred(conv.id) ? "star.slash" : "star.fill")
            }
            .tint(Color(hex: 0xECB22E))
        }
    }
}

// MARK: - Jump to / search

struct JumpToView: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    @State private var query = ""
    @State private var results: [SearchMatch] = []
    @State private var searching = false
    @State private var searched = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(S.secondary)
                TextField("Jump to or search…", text: $query)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                if !query.isEmpty {
                    Button { query = ""; results = []; searched = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(S.tertiary)
                    }
                }
            }
            .font(.system(size: 16))
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 10).fill(S.fill))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            List {
                let q = query.trimmingCharacters(in: .whitespaces)
                if !q.isEmpty {
                    Button { Task { await search() } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "text.magnifyingglass").foregroundColor(S.secondary).frame(width: 24)
                            Text("Search messages for “\(q)”").foregroundColor(S.text)
                            Spacer()
                            if searching { ProgressView() }
                        }
                        .font(.system(size: 16))
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                    }
                    .buttonStyle(.plain)
                    .plainRow()
                }
                if let error {
                    ErrorStrip(message: error) { self.error = nil }.plainRow()
                }
                if !matches.isEmpty {
                    SidebarHeader(title: q.isEmpty ? "Recent" : "Conversations", collapsed: false) {}
                        .plainRow()
                    ForEach(matches) { conv in SidebarRow(conv: conv, section: "j") }
                }
                if !results.isEmpty {
                    SidebarHeader(title: "Messages", collapsed: false) {}
                        .plainRow()
                    ForEach(results) { m in
                        ZStack {
                            NavigationLink(destination: destination(m)) { EmptyView() }.opacity(0)
                            ActivityRow(match: m, isNew: false, verb: nil)
                        }
                        .plainRow()
                    }
                } else if !searched.isEmpty && !searching {
                    Text("No messages matched “\(searched)”.")
                        .font(.system(size: 15)).foregroundColor(S.secondary)
                        .padding(16).plainRow()
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
        }
        .background(S.bg.ignoresSafeArea())
        .navigationTitle("Jump to")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true } }
        .onChange(of: query) { _ in if query.trimmingCharacters(in: .whitespaces) != searched { results = [] } }
    }

    private var matches: [ConvState] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#@"))
        let all = store.state.dms.filter { $0.latestTs != nil } + store.state.channels
        if q.isEmpty {
            return Array(all.sorted { TS.greater($0.latestTs, than: $1.latestTs) }.prefix(15))
        }
        var prefix: [ConvState] = []
        var contains: [ConvState] = []
        for c in all {
            let t = store.title(for: c).lowercased()
            if t.hasPrefix(q) { prefix.append(c) } else if t.contains(q) { contains.append(c) }
        }
        let byRecent: (ConvState, ConvState) -> Bool = { TS.greater($0.latestTs, than: $1.latestTs) }
        return Array((prefix.sorted(by: byRecent) + contains.sorted(by: byRecent)).prefix(40))
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let api = store.api, !searching else { return }
        searching = true
        defer { searching = false }
        do {
            results = try await api.searchMessages(q, count: 40)
            searched = q
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func destination(_ m: SearchMatch) -> some View {
        let title = m.isDirect ? store.name(for: m.user) : "#" + m.channelName
        return ConversationScreen(channelID: m.channelID, threadTs: nil, title: title, openThread: m.threadTs)
    }
}
