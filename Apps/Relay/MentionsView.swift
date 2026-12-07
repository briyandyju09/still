import SwiftUI

struct MentionsView: View {
    @EnvironmentObject private var store: RelayStore

    var body: some View {
        NavigationView {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mentions")
                            .font(Typo.display(34))
                            .foregroundColor(Ink.primary)
                        Text("Where someone asked for you.")
                            .font(Typo.medium(14))
                            .foregroundColor(Ink.secondary)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
                }

                Section {
                    if store.mentions.isEmpty {
                        Text("No mentions. Nice and quiet.")
                            .font(Typo.regular(15))
                            .foregroundColor(Ink.secondary)
                            .listRowBackground(Ink.card)
                    }
                    ForEach(store.mentions) { m in
                        ZStack {
                            NavigationLink(destination: destination(m)) { EmptyView() }.opacity(0)
                            MentionRow(match: m, isNew: TS.greater(m.ts, than: seenBefore))
                        }
                        .listRowBackground(Ink.card)
                        .listRowSeparatorTint(Ink.hairline)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .pageBackground()
            .refreshable { await store.refreshMentions() }
            .navigationBarHidden(true)
            .task {
                if store.mentions.isEmpty { await store.refreshMentions() }
            }
            .onAppear { seenBefore = store.state.mentionsSeenTs }
            .onDisappear { store.markMentionsSeen() }
        }
        .navigationViewStyle(.stack)
    }

    @State private var seenBefore: String?

    private func destination(_ m: SearchMatch) -> some View {
        let title = m.isDirect ? store.name(for: m.user) : "#" + m.channelName
        return ConversationScreen(channelID: m.channelID, threadTs: nil, title: title, openThread: m.threadTs)
    }
}

struct MentionRow: View {
    @EnvironmentObject private var store: RelayStore
    let match: SearchMatch
    let isNew: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(match.isDirect ? "Direct message" : "#" + match.channelName)
                    .font(Typo.semibold(13))
                    .foregroundColor(Ink.secondary)
                    .lineLimit(1)
                if match.threadTs != nil {
                    Text("· thread").font(Typo.medium(12)).foregroundColor(Ink.tertiary)
                }
                Spacer(minLength: 6)
                Text(Day.relative(match.date))
                    .font(Typo.medium(12))
                    .foregroundColor(Ink.secondary)
                if isNew { Circle().fill(Ink.primary).frame(width: 8, height: 8) }
            }
            Text(match.user.map { store.name(for: $0) } ?? match.username)
                .font(Typo.bold(15))
                .foregroundColor(Ink.primary)
            Text(store.plain(match.text))
                .font(Typo.regular(15))
                .foregroundColor(Ink.primary)
                .lineLimit(3)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
