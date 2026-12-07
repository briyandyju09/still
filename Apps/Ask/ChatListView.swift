import SwiftUI

struct ChatListView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var query = ""
    @State private var openID: UUID?
    @State private var showSettings = false

    private var filtered: [Chat] {
        let all = store.sortedChats.filter { !$0.messages.isEmpty }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.filter { chat in
            chat.title.localizedCaseInsensitiveContains(q)
                || chat.messages.contains { $0.text.localizedCaseInsensitiveContains(q) }
        }
    }

    private var isOpen: Binding<Bool> {
        Binding(get: { openID != nil }, set: { if !$0 { openID = nil } })
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScreenHeader(
                    title: "Ask",
                    subtitle: store.settings.provider.title,
                    trailing: AnyView(HStack(spacing: 10) {
                        CircleIconButton(systemImage: "gearshape", size: 40, filled: false) { showSettings = true }
                        CircleIconButton(systemImage: "square.and.pencil", size: 40) { openID = store.newChat() }
                    })
                )

                if !store.chats.filter({ !$0.messages.isEmpty }).isEmpty {
                    searchField
                        .padding(.horizontal, Metric.gutter)
                        .padding(.top, 14)
                        .padding(.bottom, 6)
                }

                if filtered.isEmpty {
                    emptyView
                    Spacer()
                } else {
                    List {
                        ForEach(filtered) { chat in
                            Button {
                                openID = chat.id
                            } label: {
                                ChatRow(chat: chat, streaming: store.isStreaming(chat.id))
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Ink.bg)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: Metric.gutter, bottom: 5, trailing: Metric.gutter))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.delete(chat.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .pageBackground()
            .navigationBarHidden(true)
            .background(
                NavigationLink(destination: destination, isActive: isOpen) { EmptyView() }
                    .hidden()
            )
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
    }

    @ViewBuilder
    private var destination: some View {
        if let id = openID {
            ChatView(chatID: id)
        }
    }

    private var searchField: some View {
        FieldBox {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(Ink.secondary)
                TextField("Search chats", text: $query)
                    .disableAutocorrection(true)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(Ink.tertiary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyView: some View {
        if query.isEmpty {
            VStack(spacing: 18) {
                EmptyState(title: "Ask anything.",
                           message: "Chats stay on this phone. Answers come from \(store.settings.provider.title).",
                           systemImage: "sparkle")
                PillButton(title: "New chat", systemImage: "plus") { openID = store.newChat() }
                    .frame(maxWidth: 220)
            }
            .padding(.top, 80)
        } else {
            EmptyState(title: "Nothing found", message: "No chat mentions “\(query)”.")
                .padding(.top, 60)
        }
    }
}

struct ChatRow: View {
    let chat: Chat
    let streaming: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(chat.title)
                    .font(Typo.bold(16))
                    .foregroundColor(Ink.primary)
                    .lineLimit(1)
                Text(chat.preview)
                    .font(Typo.regular(14))
                    .foregroundColor(Ink.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if streaming {
                TypingIndicator().scaleEffect(0.7)
            } else {
                Text(Day.relative(chat.updated))
                    .font(Typo.medium(12))
                    .foregroundColor(Ink.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile(padding: 14, radius: 18)
        .contentShape(Rectangle())
    }
}
