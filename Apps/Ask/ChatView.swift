import SwiftUI
import UIKit

struct ChatView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    let chatID: UUID

    @State private var draft = ""
    @FocusState private var focused: Bool
    @State private var showPrompt = false

    private var chat: Chat? { store.chat(chatID) }
    private var messages: [ChatMessage] { chat?.messages ?? [] }
    private var isStreaming: Bool { store.isStreaming(chatID) }
    private var scrollKey: String { "\(messages.count)-\(messages.last?.text.count ?? 0)-\(messages.last?.error ?? "")" }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if messages.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(alignment: .leading, spacing: 20) {
                                ForEach(messages) { message in
                                    row(message)
                                        .id(message.id)
                                }
                            }
                            .padding(.horizontal, Metric.gutter)
                            .padding(.top, 16)
                        }
                        Color.clear.frame(height: 12).id("bottom")
                    }
                }
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in
                    if focused { focused = false }
                })
                .onChange(of: scrollKey) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onAppear {
                    DispatchQueue.main.async { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }

            Composer(text: $draft, focused: $focused, isStreaming: isStreaming,
                     onSend: send, onStop: { store.stop(chatID) })
        }
        .pageBackground()
        .navigationBarHidden(false)
        .navigationTitle(chat?.title ?? "Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { menu }
        }
        .sheet(isPresented: $showPrompt) {
            SystemPromptSheet(chatID: chatID).environmentObject(store)
        }
        .onDisappear { store.pruneIfEmpty(chatID) }
    }

    // MARK: - Pieces

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("Ask anything.")
                .font(Typo.display(32))
                .foregroundColor(Ink.primary)
            Text("\(store.settings.provider.title) · \(store.settings.model)")
                .font(Typo.medium(13))
                .foregroundColor(Ink.secondary)
                .lineLimit(1)
            VStack(spacing: 8) {
                ForEach(Self.suggestions, id: \.self) { s in
                    Button {
                        draft = s
                        focused = true
                    } label: {
                        Text(s)
                            .font(Typo.medium(15))
                            .foregroundColor(Ink.primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .tile(padding: 14, radius: Metric.smallRadius)
                    }
                    .pressable()
                }
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, Metric.gutter)
        .padding(.top, 90)
    }

    private static let suggestions = [
        "Explain this concept like I'm 16: ",
        "Help me plan a focused study day for ",
        "Give me honest feedback on this paragraph:\n\n"
    ]

    @ViewBuilder
    private func row(_ m: ChatMessage) -> some View {
        let isLast = m.id == messages.last?.id
        if m.role == .user {
            UserBubble(text: m.text,
                       canEdit: !isStreaming && m.id == messages.last(where: { $0.role == .user })?.id,
                       onEdit: editLast)
        } else {
            AssistantMessage(message: m,
                             streaming: isStreaming && isLast,
                             isLast: isLast,
                             onRegenerate: { store.regenerate(in: chatID) })
        }
    }

    private var menu: some View {
        Menu {
            Button {
                showPrompt = true
            } label: {
                Label("System prompt", systemImage: "text.alignleft")
            }
            Picker("Model", selection: Binding(get: { store.settings.model },
                                               set: { store.settings.setModel($0) })) {
                ForEach(ModelCatalog.defaults(for: store.settings.provider) + extraModel, id: \.self) { id in
                    Text(id).tag(id)
                }
            }
            Button {
                UIPasteboard.general.string = store.transcript(chatID)
                Haptics.success()
            } label: {
                Label("Copy chat", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                store.delete(chatID)
                dismiss()
            } label: {
                Label("Delete chat", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Ink.primary)
        }
    }

    /// Keeps the current model selectable in the quick menu even if it's not a favourite.
    private var extraModel: [String] {
        let current = store.settings.model
        return ModelCatalog.defaults(for: store.settings.provider).contains(current) ? [] : [current]
    }

    // MARK: - Actions

    private func send() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        draft = ""
        Haptics.tap()
        store.send(text, in: chatID)
    }

    private func editLast() {
        if let text = store.takeLastUserMessage(in: chatID) {
            draft = text
            focused = true
        }
    }
}

// MARK: - Messages

struct UserBubble: View {
    let text: String
    let canEdit: Bool
    let onEdit: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(Typo.regular(16))
                .foregroundColor(Ink.inverse)
                .lineSpacing(2)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.primary))
                .fixedSize(horizontal: false, vertical: true)
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = text
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    if canEdit {
                        Button {
                            onEdit()
                        } label: {
                            Label("Edit and resend", systemImage: "pencil")
                        }
                    }
                }
        }
    }
}

struct AssistantMessage: View {
    let message: ChatMessage
    let streaming: Bool
    let isLast: Bool
    let onRegenerate: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if message.text.isEmpty && streaming {
                TypingIndicator()
            } else if !message.text.isEmpty {
                MarkdownView(text: message.text)
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = message.text
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                        if isLast && !streaming {
                            Button {
                                onRegenerate()
                            } label: {
                                Label("Regenerate", systemImage: "arrow.clockwise")
                            }
                        }
                    }
            }
            if let error = message.error {
                HStack(spacing: 10) {
                    Text(error)
                        .font(Typo.medium(14))
                        .foregroundColor(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if isLast {
                        Button("Retry", action: onRegenerate)
                            .font(Typo.bold(14))
                            .foregroundColor(Ink.primary)
                    }
                }
                .tile(padding: 12, radius: Metric.smallRadius)
            }
            if isLast && !streaming && !message.text.isEmpty {
                HStack(spacing: 18) {
                    Button {
                        UIPasteboard.general.string = message.text
                        Haptics.tap()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    }
                    Button(action: onRegenerate) {
                        Image(systemName: "arrow.clockwise")
                    }
                    if let model = message.model {
                        Text(model)
                            .font(Typo.medium(11))
                            .foregroundColor(Ink.tertiary)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Ink.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TypingIndicator: View {
    @State private var on = false

    var body: some View {
        Circle()
            .fill(Ink.primary)
            .frame(width: 12, height: 12)
            .scaleEffect(on ? 1 : 0.6)
            .opacity(on ? 1 : 0.4)
            .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
            .padding(.vertical, 6)
    }
}

// MARK: - Composer

struct Composer: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let isStreaming: Bool
    let onSend: () -> Void
    let onStop: () -> Void

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            ZStack(alignment: .topLeading) {
                // Invisible copy of the text sizes the editor (grows up to 6 lines).
                Text(text.isEmpty ? " " : text + " ")
                    .font(Typo.regular(16))
                    .lineLimit(6)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .opacity(0)
                    .accessibilityHidden(true)
                if text.isEmpty {
                    Text("Message")
                        .font(Typo.regular(16))
                        .foregroundColor(Ink.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .font(Typo.regular(16))
                    .foregroundColor(Ink.primary)
                    .focused(focused)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Ink.card))

            if isStreaming {
                CircleIconButton(systemImage: "stop.fill", size: 40) { onStop() }
            } else {
                CircleIconButton(systemImage: "arrow.up", size: 40) { onSend() }
                    .disabled(!canSend)
                    .opacity(canSend ? 1 : 0.3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Ink.bg)
    }
}

// MARK: - System prompt

struct SystemPromptSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    let chatID: UUID
    @State private var text = ""

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Instructions the model follows in this chat only.")
                    .font(Typo.regular(14))
                    .foregroundColor(Ink.secondary)
                TextEditor(text: $text)
                    .font(Typo.regular(16))
                    .foregroundColor(Ink.primary)
                    .padding(10)
                    .frame(minHeight: 180)
                    .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.card))
                Button("Reset to default") {
                    text = store.settings.systemPrompt
                }
                .font(Typo.semibold(15))
                .foregroundColor(Ink.primary)
                Spacer()
            }
            .padding(Metric.gutter)
            .pageBackground()
            .navigationTitle("System prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.setSystemPrompt(text, for: chatID)
                        dismiss()
                    }
                    .font(Typo.bold(16))
                }
            }
        }
        .onAppear { text = store.effectivePrompt(for: chatID) }
    }
}
