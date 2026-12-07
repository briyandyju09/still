import SwiftUI
import UIKit

/// One channel/DM (or a thread when `threadTs` is set): bottom-anchored messages + composer.
struct ConversationScreen: View {
    @EnvironmentObject private var store: RelayStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ConversationModel

    let title: String
    let showsClose: Bool

    @State private var draft = ""
    @State private var ready = false
    @State private var safari: IdentifiedURL?
    @State private var viewer: ViewerImage?
    @State private var threadActive: Bool
    private let openThread: String?

    init(channelID: String, threadTs: String?, title: String, openThread: String? = nil, showsClose: Bool = false) {
        _model = StateObject(wrappedValue: ConversationModel(channelID: channelID, threadTs: threadTs))
        self.title = title
        self.showsClose = showsClose
        self.openThread = openThread
        _threadActive = State(initialValue: openThread != nil)
    }

    private var isThread: Bool { model.threadTs != nil }

    var body: some View {
        VStack(spacing: 0) {
            messagesList
            if let error = model.error {
                ErrorBanner(message: error)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .onTapGesture { model.error = nil }
            }
            Composer(text: $draft, placeholder: isThread ? "Reply in thread" : "Message \(title)") {
                model.send(draft)
                draft = ""
            }
        }
        .pageBackground()
        .navigationTitle(isThread ? "Thread" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if showsClose {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
                    }
                }
            }
        }
        .background(threadLink)
        .modifier(RelayLinkInterceptor(safari: $safari))
        .sheet(item: $safari) { SafariView(url: $0.url, reader: false).ignoresSafeArea() }
        .sheet(item: $viewer) { ImageViewer(item: $0).environmentObject(store) }
        .task {
            await model.loadInitial()
            model.startPolling()
        }
        .onDisappear { model.stopPolling() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }

    // Deep-linked thread (from a mention or notification).
    @ViewBuilder private var threadLink: some View {
        if let openThread {
            NavigationLink(destination: ConversationScreen(channelID: model.channelID, threadTs: openThread, title: title),
                           isActive: $threadActive) { EmptyView() }
                .hidden()
        }
    }

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if model.hasMore {
                        Group {
                            if model.loadingOlder {
                                ProgressView()
                            } else {
                                Button("Load earlier messages") { loadOlder(proxy) }
                                    .font(Typo.semibold(13))
                                    .foregroundColor(Ink.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .onAppear { if ready { loadOlder(proxy) } }
                    } else if !model.loading && !isThread && !model.messages.isEmpty {
                        Text("Beginning of \(title)")
                            .font(Typo.medium(13))
                            .foregroundColor(Ink.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(20)
                    }

                    if model.loading && model.messages.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    } else if model.messages.isEmpty {
                        EmptyState(title: "Nothing here yet", message: "Say something.", systemImage: "bubble.left")
                    }

                    ForEach(rows) { row in
                        if let day = row.day {
                            DaySeparator(text: day)
                        }
                        MessageRow(message: row.message, showHeader: row.showHeader, inThread: isThread,
                                   channelID: model.channelID, title: title, model: model, viewer: $viewer)
                            .id(row.message.id)
                        if isThread && row.isParent {
                            ThreadDivider(count: max(0, model.messages.count - 1))
                        }
                    }
                    Color.clear.frame(height: 8).id("bottom")
                }
            }
            .onChange(of: model.messages.last?.id) { _ in
                guard !model.loadingOlder else { return }
                withAnimation(ready ? Animation.easeOut(duration: 0.2) : nil) { proxy.scrollTo("bottom", anchor: .bottom) }
                if !ready {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                        ready = true
                    }
                }
            }
        }
    }

    private func loadOlder(_ proxy: ScrollViewProxy) {
        guard !model.loadingOlder else { return }
        let anchor = model.messages.first?.id
        Task {
            await model.loadOlder()
            if let anchor { proxy.scrollTo(anchor, anchor: .top) }
        }
    }

    // MARK: Rows

    struct Row: Identifiable {
        let message: SlackMessage
        let showHeader: Bool
        let day: String?
        let isParent: Bool
        var id: String { message.id }
    }

    private var rows: [Row] {
        var out: [Row] = []
        var prev: SlackMessage?
        let cal = Calendar.current
        for (i, m) in model.messages.enumerated() {
            let date = m.date
            var day: String? = nil
            if prev == nil || !cal.isDate(prev!.date, inSameDayAs: date) {
                day = DaySeparator.label(for: date)
            }
            let sameAuthor = prev.map { ($0.user ?? $0.botName) == (m.user ?? m.botName) } ?? false
            let close = prev.map { date.timeIntervalSince($0.date) < 300 } ?? false
            let isParent = isThread && i == 0
            let afterParent = isThread && i == 1
            out.append(Row(message: m, showHeader: !(sameAuthor && close && day == nil) || afterParent,
                           day: day, isParent: isParent))
            prev = m
        }
        return out
    }
}

/// Opens web links in an in-app Safari sheet. Custom OpenURLAction handlers are iOS 16+,
/// so on iOS 15 links fall back to the system (Safari app).
struct RelayLinkInterceptor: ViewModifier {
    @Binding var safari: IdentifiedURL?

    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.environment(\.openURL, OpenURLAction { url in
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

struct DaySeparator: View {
    let text: String

    static func label(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return Day.format(date, "EEEEdMMMM")
    }

    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Ink.hairline).frame(height: 1)
            Text(text)
                .font(Typo.semibold(12))
                .foregroundColor(Ink.secondary)
                .fixedSize()
            Rectangle().fill(Ink.hairline).frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 4)
    }
}

struct ThreadDivider: View {
    let count: Int
    var body: some View {
        HStack(spacing: 10) {
            Text(count == 1 ? "1 reply" : "\(count) replies")
                .font(Typo.semibold(12))
                .foregroundColor(Ink.secondary)
                .fixedSize()
            Rectangle().fill(Ink.hairline).frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Composer

struct Composer: View {
    @Binding var text: String
    let placeholder: String
    let onSend: () -> Void

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            // The invisible Text sizes the box (1–5 lines); the editor sits on top of it.
            Text(text.isEmpty || text.hasSuffix("\n") ? text + " " : text)
                .font(Typo.regular(16))
                .lineLimit(5)
                .padding(.horizontal, 5)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(0)
                .overlay(
                    TextEditor(text: $text)
                        .font(Typo.regular(16))
                        .foregroundColor(Ink.primary)
                )
                .overlay(
                    Text(placeholder)
                        .font(Typo.regular(16))
                        .foregroundColor(Ink.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(text.isEmpty ? 1 : 0)
                        .allowsHitTesting(false)
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))

            CircleIconButton(systemImage: "arrow.up", size: 40, filled: !isEmpty) {
                guard !isEmpty else { return }
                onSend()
            }
            .disabled(isEmpty)
            .padding(.bottom, 1)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Ink.bg)
    }
}
