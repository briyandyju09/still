import SwiftUI
import UIKit

struct MessageRow: View {
    @EnvironmentObject private var store: RelayStore
    let message: SlackMessage
    let showHeader: Bool
    let inThread: Bool
    let channelID: String
    let title: String
    @ObservedObject var model: ConversationModel
    @Binding var viewer: ViewerImage?

    private static let quickReactions = ["+1", "heart", "joy", "eyes", "white_check_mark", "pray"]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if showHeader {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(author)
                        .font(Typo.bold(15))
                        .foregroundColor(Ink.primary)
                        .lineLimit(1)
                    Text(Day.format(message.date, "jmm"))
                        .font(Typo.medium(12))
                        .foregroundColor(Ink.secondary)
                    if message.edited {
                        Text("edited").font(Typo.medium(11)).foregroundColor(Ink.tertiary)
                    }
                }
                .padding(.top, 10)
            }

            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let a):
                    Text(a)
                        .font(Typo.regular(16))
                        .foregroundColor(Ink.primary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(Typo.mono(13.5))
                            .foregroundColor(Ink.primary)
                            .padding(12)
                    }
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.fill))
                }
            }

            ForEach(message.files) { file in
                if file.isImage, let thumb = file.thumb, let url = URL(string: thumb) {
                    AuthImage(url: url, aspect: CGFloat(max(file.thumbW, 1)) / CGFloat(max(file.thumbH, 1)))
                        .onTapGesture { viewer = ViewerImage(url: url, title: file.title.isEmpty ? file.name : file.title) }
                } else {
                    FileRow(file: file)
                }
            }

            if !message.reactions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(message.reactions, id: \.name) { r in
                            ReactionChip(reaction: r, mine: r.users.contains(store.me)) {
                                model.toggleReaction(r.name, on: message)
                            }
                        }
                    }
                }
            }

            if !inThread && message.replyCount > 0 {
                NavigationLink(destination: ConversationScreen(channelID: channelID, threadTs: message.ts, title: title)) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrowshape.turn.up.left.2")
                            .font(.system(size: 12, weight: .bold))
                        Text(message.replyCount == 1 ? "1 reply" : "\(message.replyCount) replies")
                            .font(Typo.semibold(13))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(Ink.primary)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(Ink.card))
                }
                .buttonStyle(.plain)
            }

            if message.state == .failed {
                HStack(spacing: 14) {
                    Text("Not sent").font(Typo.semibold(13)).foregroundColor(Ink.primary)
                    Button("Retry") { model.retry(message) }
                        .font(Typo.semibold(13)).foregroundColor(Ink.primary)
                    Button("Delete") { model.discard(message) }
                        .font(Typo.semibold(13)).foregroundColor(Ink.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .opacity(message.state == .sending ? 0.45 : 1)
        .contentShape(Rectangle())
        .contextMenu {
            if message.state == .sent {
                ForEach(MessageRow.quickReactions, id: \.self) { name in
                    Button("\(Emoji.glyph(name))  React") { model.toggleReaction(name, on: message) }
                }
            }
            Button {
                UIPasteboard.general.string = store.plain(message.text)
            } label: {
                Label("Copy text", systemImage: "doc.on.doc")
            }
        }
    }

    private var author: String {
        if let user = message.user { return user == store.me ? "You" : store.name(for: user) }
        return message.botName ?? "Bot"
    }

    private var blocks: [MrkdwnBlock] {
        let text = message.text
        if text.isEmpty { return [] }
        return Mrkdwn.blocks(text, size: 16, names: { store.name(for: $0) })
    }
}

struct ReactionChip: View {
    let reaction: SlackReaction
    let mine: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(Emoji.glyph(reaction.name)).font(.system(size: 14))
                Text("\(reaction.count)")
                    .font(Typo.semibold(12))
                    .foregroundColor(mine ? Ink.inverse : Ink.primary)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Capsule().fill(mine ? Ink.primary : Ink.card))
            .overlay(Capsule().stroke(Ink.hairline, lineWidth: mine ? 0 : 1))
        }
        .buttonStyle(.plain)
    }
}

struct FileRow: View {
    let file: SlackFile
    @State private var open: IdentifiedURL?

    var body: some View {
        Button {
            if let p = file.permalink, let url = URL(string: p) { open = IdentifiedURL(url: url) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Ink.primary)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Ink.fill))
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.title.isEmpty ? file.name : file.title)
                        .font(Typo.semibold(14))
                        .foregroundColor(Ink.primary)
                        .lineLimit(1)
                    Text(file.mimetype.isEmpty ? "File" : file.mimetype)
                        .font(Typo.regular(12))
                        .foregroundColor(Ink.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: 300)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
        }
        .buttonStyle(.plain)
        .sheet(item: $open) { SafariView(url: $0.url, reader: false).ignoresSafeArea() }
    }

    private var icon: String {
        let m = file.mimetype
        if m.hasPrefix("video/") { return "play.rectangle" }
        if m.hasPrefix("audio/") { return "waveform" }
        if m.contains("pdf") { return "doc.richtext" }
        if m.hasPrefix("text/") || m.contains("json") { return "doc.plaintext" }
        return "doc"
    }
}

// MARK: - Private images (need the token)

@MainActor
final class SlackImageLoader: ObservableObject {
    static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 60
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    @Published var image: UIImage?
    @Published var failed = false

    func load(_ url: URL, api: SlackAPI?) async {
        if let hit = SlackImageLoader.cache.object(forKey: url as NSURL) { image = hit; return }
        guard let api, image == nil else { return }
        do {
            let data = try await api.download(url)
            guard let img = UIImage(data: data) else { failed = true; return }
            SlackImageLoader.cache.setObject(img, forKey: url as NSURL, cost: data.count)
            image = img
        } catch {
            failed = true
        }
    }
}

struct AuthImage: View {
    @EnvironmentObject private var store: RelayStore
    @StateObject private var loader = SlackImageLoader()
    let url: URL
    let aspect: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.fill)
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if loader.failed {
                Image(systemName: "photo").foregroundColor(Ink.tertiary)
            } else {
                ProgressView()
            }
        }
        .frame(width: width, height: width / max(aspect, 0.3))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: url) { await loader.load(url, api: store.api) }
    }

    private var width: CGFloat { aspect >= 1 ? 240 : 170 }
}

struct ViewerImage: Identifiable {
    let url: URL
    let title: String
    var id: String { url.absoluteString }
}

struct ImageViewer: View {
    @EnvironmentObject private var store: RelayStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var loader = SlackImageLoader()
    let item: ViewerImage

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.18)))
            }
            .padding(16)
        }
        .task { await loader.load(item.url, api: store.api) }
    }
}
