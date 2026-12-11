import SwiftUI
import UIKit

/// One channel/DM (or a thread when `threadTs` is set).
///
/// The message list is drawn upside down (a flipped ScrollView with flipped rows), the usual
/// trick for chat on iOS 15: the newest message sits at the bottom without scroll juggling,
/// new messages appear without jumps, and older pages load as the top edge comes into view.
struct ConversationScreen: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ConversationModel

    let title: String
    let showsClose: Bool

    @State private var draft = ""
    @State private var safari: IdentifiedURL?
    @State private var viewer: ViewerImage?
    @State private var threadActive: Bool
    @State private var actionTarget: SlackMessage?
    @State private var pickerTarget: SlackMessage?
    @State private var openThreadTs: String?
    @State private var confirmDelete: SlackMessage?
    private let openThread: String?

    init(channelID: String, threadTs: String?, title: String, openThread: String? = nil, showsClose: Bool = false) {
        _model = StateObject(wrappedValue: ConversationModel(channelID: channelID, threadTs: threadTs))
        self.title = title
        self.showsClose = showsClose
        self.openThread = openThread
        _threadActive = State(initialValue: openThread != nil)
        _openThreadTs = State(initialValue: openThread)
    }

    private var isThread: Bool { model.threadTs != nil }
    private var conv: ConvState? { store.conversation(model.channelID) }

    var body: some View {
        VStack(spacing: 0) {
            messagesList
            if let error = model.error {
                ErrorStrip(message: error) { model.error = nil }
            }
            if let editing = model.editing {
                EditingBar { model.editing = nil; draft = "" }
                    .onAppear { draft = editing.text }
            }
            SlackComposer(text: $draft, placeholder: placeholder, isEditing: model.editing != nil) {
                model.send(draft)
                draft = ""
            }
        }
        .background(S.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { titleView }
            ToolbarItem(placement: .navigationBarLeading) {
                if showsClose {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if !isThread, let conv {
                    Menu {
                        Button { store.toggleStar(conv.id) } label: {
                            Label(store.isStarred(conv.id) ? "Unstar" : "Star", systemImage: store.isStarred(conv.id) ? "star.slash" : "star")
                        }
                        Button { store.toggleMute(conv.id) } label: {
                            Label(store.isMuted(conv.id) ? "Unmute" : "Mute", systemImage: store.isMuted(conv.id) ? "bell" : "bell.slash")
                        }
                        if conv.kind == .im, let u = conv.userID {
                            Button { store.profile = ProfileLink(userID: u) } label: {
                                Label("View profile", systemImage: "person.crop.circle")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold))
                    }
                }
            }
        }
        .background(threadLink)
        .modifier(RelayLinkInterceptor(safari: $safari))
        .sheet(item: $safari) { SafariView(url: $0.url, reader: false).ignoresSafeArea() }
        .fullScreenCover(item: $viewer) { ImageViewer(item: $0) }
        .sheet(item: $pickerTarget) { m in
            EmojiPicker { name in model.toggleReaction(name, on: m) }
                .environmentObject(dir)
                .environmentObject(store)
        }
        .overlay(actionOverlay)
        .alert("Delete message?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let m = confirmDelete { model.delete(m) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .task {
            await model.loadInitial()
            model.startPolling()
        }
        .onDisappear { model.stopPolling() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }

    private var placeholder: String {
        if isThread { return "Reply…" }
        if let conv { return "Message " + store.displayTitle(for: conv) }
        return "Message \(title)"
    }

    private var titleView: some View {
        VStack(spacing: 0) {
            Text(isThread ? "Thread" : title)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(S.text)
                .lineLimit(1)
            if isThread {
                Text(title).font(.system(size: 12)).foregroundColor(S.secondary).lineLimit(1)
            } else if let topic = conv?.topic, !topic.isEmpty {
                Text(store.plain(topic)).font(.system(size: 12)).foregroundColor(S.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: 240)
    }

    // Deep-linked thread (from a mention, notification or the action sheet).
    @ViewBuilder private var threadLink: some View {
        if let ts = openThreadTs {
            NavigationLink(destination: ConversationScreen(channelID: model.channelID, threadTs: ts, title: title),
                           isActive: $threadActive) { EmptyView() }
                .hidden()
        }
    }

    private var actions: MessageActions {
        MessageActions(
            toggleReaction: { name, m in model.toggleReaction(name, on: m) },
            longPress: { m in withAnimation(.easeOut(duration: 0.18)) { actionTarget = m } },
            addReaction: { m in pickerTarget = m },
            retry: { model.retry($0) },
            discard: { model.discard($0) },
            openImage: { viewer = $0 },
            openProfile: { store.profile = ProfileLink(userID: $0) }
        )
    }

    private var messagesList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 8)
                ForEach(model.rows.reversed()) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        if let day = row.day { DaySeparator(text: day) }
                        MessageRow(row: row, inThread: isThread, channelID: model.channelID, title: title, actions: actions)
                            .equatable()
                        if isThread && row.isParent {
                            ThreadDivider(count: max(0, model.rows.count - 1))
                        }
                    }
                    .flipped()
                }
                // Top of the conversation (drawn last because the list is flipped).
                Group {
                    if model.loading && model.rows.isEmpty {
                        ProgressView().padding(40)
                    } else if model.hasMore {
                        ProgressView()
                            .padding(20)
                            .onAppear { Task { await model.loadOlder() } }
                    } else if !isThread && !model.loading {
                        ConversationIntro(title: title, conv: conv)
                    }
                }
                .frame(maxWidth: .infinity)
                .flipped()
            }
        }
        .flipped()
    }

    // MARK: Long-press sheet

    @ViewBuilder private var actionOverlay: some View {
        if let m = actionTarget {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { closeActions() }
                MessageActionSheet(
                    message: m,
                    quick: Array(store.state.recentReactions.prefix(6)),
                    canModify: model.canModify(m),
                    inThread: isThread,
                    onReact: { name in model.toggleReaction(name, on: m); closeActions() },
                    onMoreReactions: { closeActions(); pickerTarget = m },
                    onReply: {
                        closeActions()
                        openThreadTs = m.ts
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { threadActive = true }
                    },
                    onCopy: {
                        UIPasteboard.general.string = store.plain(m.text)
                        Haptics.success(); closeActions()
                    },
                    onCopyLink: {
                        closeActions()
                        Task {
                            if let link = try? await store.api?.permalink(channel: model.channelID, ts: m.ts), !link.isEmpty {
                                UIPasteboard.general.string = link
                                Haptics.success()
                            }
                        }
                    },
                    onEdit: { closeActions(); model.editing = m },
                    onDelete: { closeActions(); confirmDelete = m }
                )
                .transition(.move(edge: .bottom))
            }
            .zIndex(10)
        }
    }

    private func closeActions() {
        withAnimation(.easeOut(duration: 0.18)) { actionTarget = nil }
    }
}

private struct Flipped: ViewModifier {
    func body(content: Content) -> some View {
        content.rotationEffect(.radians(.pi)).scaleEffect(x: -1, y: 1, anchor: .center)
    }
}

extension View {
    fileprivate func flipped() -> some View { modifier(Flipped()) }
}

/// Opens web links in an in-app Safari sheet and relay:// links in place (iOS 16+).
/// On iOS 15 the system handles links: web links go to the default browser and relay://
/// links come back through `onOpenURL`.
struct RelayLinkInterceptor: ViewModifier {
    @Binding var safari: IdentifiedURL?

    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.environment(\.openURL, OpenURLAction { url in
                if url.scheme == "relay" {
                    RelayStore.shared.handle(url: url)
                    return .handled
                }
                if url.scheme == "http" || url.scheme == "https" {
                    safari = IdentifiedURL(url: url)
                    return .handled
                }
                return .systemAction
            })
        } else {
            content
        }
    }
}

// MARK: - Pieces

struct ConversationIntro: View {
    @EnvironmentObject private var store: RelayStore
    let title: String
    let conv: ConvState?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let conv, conv.kind == .im {
                UserAvatar(userID: conv.userID, size: 64)
                Text(title).font(.system(size: 22, weight: .black)).foregroundColor(S.text)
                Text("This is the very beginning of your direct message history with \(title).")
                    .font(.system(size: 15)).foregroundColor(S.secondary)
            } else {
                Text(title).font(.system(size: 22, weight: .black)).foregroundColor(S.text)
                Text("This is the very beginning of \(title).")
                    .font(.system(size: 15)).foregroundColor(S.secondary)
                if let topic = conv?.topic, !topic.isEmpty {
                    Text(store.plain(topic)).font(.system(size: 14)).foregroundColor(S.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .padding(.top, 20)
    }
}

struct DaySeparator: View {
    let text: String

    var body: some View {
        ZStack {
            Rectangle().fill(S.hairline).frame(height: 1)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(S.text)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(S.bg))
                .overlay(Capsule().stroke(S.hairline, lineWidth: 1))
        }
        .padding(.top, 14)
        .padding(.bottom, 2)
    }
}

struct ThreadDivider: View {
    let count: Int
    var body: some View {
        HStack(spacing: 10) {
            Text(count == 1 ? "1 reply" : "\(count) replies")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(S.secondary)
                .fixedSize()
            Rectangle().fill(S.hairline).frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct ErrorStrip: View {
    let message: String
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(S.red)
            Text(message).font(.system(size: 13, weight: .medium)).foregroundColor(S.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark").foregroundColor(S.secondary) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(S.surface)
    }
}

struct EditingBar: View {
    let cancel: () -> Void
    var body: some View {
        HStack {
            Image(systemName: "pencil").foregroundColor(S.link)
            Text("Editing message").font(.system(size: 13, weight: .semibold)).foregroundColor(S.text)
            Spacer()
            Button("Cancel", action: cancel).font(.system(size: 13, weight: .semibold)).foregroundColor(S.link)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(S.surface)
    }
}

// MARK: - Long-press action sheet

struct MessageActionSheet: View {
    let message: SlackMessage
    let quick: [String]
    let canModify: Bool
    let inThread: Bool
    let onReact: (String) -> Void
    let onMoreReactions: () -> Void
    let onReply: () -> Void
    let onCopy: () -> Void
    let onCopyLink: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(S.hairline).frame(width: 36, height: 5).padding(.top, 8).padding(.bottom, 12)
            if message.state == .sent {
                HStack(spacing: 0) {
                    ForEach(quick, id: \.self) { name in
                        Button { onReact(name) } label: {
                            EmojiView(name: name, size: 26)
                                .frame(width: 46, height: 46)
                                .background(Circle().fill(S.fill))
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                    Button(action: onMoreReactions) {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 20))
                            .foregroundColor(S.secondary)
                            .frame(width: 46, height: 46)
                            .background(Circle().fill(S.fill))
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                Rectangle().fill(S.hairline).frame(height: 1)
            }
            VStack(spacing: 0) {
                if !inThread && message.state == .sent {
                    row("Reply in thread", "bubble.left.and.bubble.right", action: onReply)
                }
                row("Copy text", "doc.on.doc", action: onCopy)
                if message.state == .sent { row("Copy link to message", "link", action: onCopyLink) }
                if canModify {
                    row("Edit message", "pencil", action: onEdit)
                    row("Delete message", "trash", destructive: true, action: onDelete)
                }
            }
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(S.raised).ignoresSafeArea(edges: .bottom))
    }

    private func row(_ title: String, _ icon: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 18)).frame(width: 26)
                Text(title).font(.system(size: 17))
                Spacer()
            }
            .foregroundColor(destructive ? S.red : S.text)
            .padding(.horizontal, 20)
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Composer

struct SlackComposer: View {
    @EnvironmentObject private var dir: Directory
    @Binding var text: String
    let placeholder: String
    var isEditing = false
    let onSend: () -> Void

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// ":thu" at the end of the draft → emoji suggestions.
    private var emojiQuery: String? {
        guard let colon = text.lastIndex(of: ":") else { return nil }
        let after = text[text.index(after: colon)...]
        guard after.count >= 2, after.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "+" }) else { return nil }
        if colon > text.startIndex {
            let before = text[text.index(before: colon)]
            guard before == " " || before == "\n" else { return nil }
        }
        return String(after)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let q = emojiQuery {
                let hits = dir.searchEmoji(q, limit: 30)
                if !hits.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(hits, id: \.self) { name in
                                Button { complete(name) } label: {
                                    HStack(spacing: 4) {
                                        EmojiView(name: name, size: 18)
                                        Text(":\(name):").font(.system(size: 13)).foregroundColor(S.secondary).lineLimit(1)
                                    }
                                    .padding(.horizontal, 8)
                                    .frame(height: 32)
                                    .background(Capsule().fill(S.fill))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .background(S.bg)
                }
            }
            Rectangle().fill(S.hairline).frame(height: 1)
            HStack(alignment: .bottom, spacing: 8) {
                // The invisible Text sizes the box (1–6 lines); the editor sits on top of it.
                Text(text.isEmpty || text.hasSuffix("\n") ? text + " " : text)
                    .font(.system(size: 16))
                    .lineLimit(6)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(0)
                    .overlay(
                        TextEditor(text: $text)
                            .font(.system(size: 16))
                            .foregroundColor(S.text)
                    )
                    .overlay(
                        Text(placeholder)
                            .font(.system(size: 16))
                            .foregroundColor(S.tertiary)
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opacity(text.isEmpty ? 1 : 0)
                            .allowsHitTesting(false)
                    )

                Button {
                    guard !isEmpty else { return }
                    Haptics.tap()
                    onSend()
                } label: {
                    Image(systemName: isEditing ? "checkmark" : "paperplane.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(isEmpty ? S.tertiary : .white)
                        .frame(width: 36, height: 32)
                        .background(RoundedRectangle(cornerRadius: 6).fill(isEmpty ? Color.clear : S.green))
                }
                .disabled(isEmpty)
                .padding(.bottom, 4)
                .accessibilityLabel(Text(isEditing ? "Save" : "Send"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(S.bg)
    }

    private func complete(_ name: String) {
        guard let colon = text.lastIndex(of: ":") else { return }
        text = String(text[..<colon]) + ":\(name): "
        Haptics.tap()
    }
}
