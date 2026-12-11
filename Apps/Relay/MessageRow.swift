import SwiftUI
import UIKit

/// Callbacks a message row needs. A plain struct, so rows don't observe the whole conversation.
struct MessageActions {
    let toggleReaction: (String, SlackMessage) -> Void
    let longPress: (SlackMessage) -> Void
    let addReaction: (SlackMessage) -> Void
    let retry: (SlackMessage) -> Void
    let discard: (SlackMessage) -> Void
    let openImage: (ViewerImage) -> Void
    let openProfile: (String) -> Void
}

struct MessageRow: View, Equatable {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    let row: MessageRowData
    let inThread: Bool
    let channelID: String
    let title: String
    let actions: MessageActions

    nonisolated static func == (a: MessageRow, b: MessageRow) -> Bool {
        a.row == b.row && a.inThread == b.inThread && a.title == b.title
    }

    private var message: SlackMessage { row.message }
    private static let gutter: CGFloat = 16
    private static let avatarSize: CGFloat = 38

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if row.showHeader {
                avatar
                    .onTapGesture { if let u = message.user { actions.openProfile(u) } }
            } else {
                Color.clear.frame(width: MessageRow.avatarSize, height: 1)
            }
            VStack(alignment: .leading, spacing: 4) {
                if row.showHeader { header }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, MessageRow.gutter)
        .padding(.top, row.showHeader ? 10 : 2)
        .padding(.bottom, 2)
        .opacity(message.state == .sending ? 0.5 : 1)
        .background(message.state == .failed ? S.red.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.35) {
            Haptics.thud()
            actions.longPress(message)
        }
    }

    // MARK: Pieces

    @ViewBuilder private var avatar: some View {
        if let user = message.user {
            UserAvatar(userID: user, size: MessageRow.avatarSize)
        } else {
            AvatarImage(url: message.botIcon.flatMap(URL.init(string:)), fallback: message.botName ?? "Bot",
                        size: MessageRow.avatarSize)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(author)
                .font(.system(size: 16, weight: .heavy))
                .foregroundColor(S.text)
                .lineLimit(1)
            if let emoji = dir.user(message.user)?.statusEmoji {
                EmojiView(name: emoji.trimmingCharacters(in: CharacterSet(charactersIn: ":")), size: 14)
            }
            if message.user == nil || dir.user(message.user)?.isBot == true {
                Text("APP")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(S.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).fill(S.fill))
            }
            Text(DayLabel.time(message.date))
                .font(.system(size: 12))
                .foregroundColor(S.secondary)
                .layoutPriority(1)
        }
    }

    @ViewBuilder private var content: some View {
        if message.isDeletedPlaceholder {
            Text("This message was deleted.")
                .font(.system(size: 15).italic())
                .foregroundColor(S.secondary)
        } else if !row.blocks.isEmpty {
            MessageBody(blocks: row.blocks, context: store.mrkdwn, edited: message.edited)
        }
        if message.subtype == "thread_broadcast" && !inThread {
            Text("replied to a thread")
                .font(.system(size: 12))
                .foregroundColor(S.secondary)
        }

        ForEach(Array(message.attachments.enumerated()), id: \.offset) { _, a in
            AttachmentView(attachment: a, context: store.mrkdwn, openImage: actions.openImage)
        }

        ForEach(message.files) { file in
            if file.isImage, let thumb = file.thumb.flatMap(URL.init(string:)) {
                let full = file.large.flatMap(URL.init(string:)) ?? thumb
                FileImage(url: thumb, width: file.width, height: file.height)
                    .onTapGesture { actions.openImage(ViewerImage(url: full, title: file.displayName)) }
            } else {
                FileCard(file: file)
            }
        }

        if !message.reactions.isEmpty {
            ReactionBar(reactions: message.reactions, me: store.me,
                        toggle: { actions.toggleReaction($0, message) },
                        add: { actions.addReaction(message) })
        }

        if !inThread && message.replyCount > 0 {
            NavigationLink(destination: ConversationScreen(channelID: channelID, threadTs: message.ts, title: title)) {
                ThreadSummary(message: message)
            }
            .buttonStyle(.plain)
        }

        if message.state == .failed {
            HStack(spacing: 14) {
                Label("Not sent", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(S.red)
                Button("Retry") { actions.retry(message) }
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(S.link)
                Button("Delete") { actions.discard(message) }
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(S.secondary)
            }
        }
    }

    private var author: String {
        if let user = message.user { return dir.name(user) }
        return message.botName ?? "App"
    }
}

// MARK: - Reactions

struct ReactionBar: View {
    let reactions: [SlackReaction]
    let me: String
    let toggle: (String) -> Void
    let add: () -> Void

    var body: some View {
        FlowRows(spacing: 6, items: reactions.map(\.name) + ["__add__"]) { name in
            if name == "__add__" {
                Button(action: add) {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 15))
                        .overlay(Image(systemName: "plus").font(.system(size: 8, weight: .heavy)).offset(x: 9, y: -7))
                        .foregroundColor(S.secondary)
                        .frame(width: 40, height: 28)
                        .background(Capsule().fill(S.fill))
                }
                .buttonStyle(.plain)
            } else if let r = reactions.first(where: { $0.name == name }) {
                ReactionChip(reaction: r, mine: r.users.contains(me)) { toggle(r.name) }
            }
        }
        .padding(.top, 2)
    }
}

struct ReactionChip: View {
    let reaction: SlackReaction
    let mine: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                EmojiView(name: reaction.name, size: 16)
                Text("\(reaction.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(mine ? S.link : S.text)
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Capsule().fill(mine ? S.reactionMine : S.fill))
            .overlay(Capsule().stroke(mine ? S.reactionMineBorder : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Wraps chips onto as many lines as needed (no `Layout` on iOS 15).
struct FlowRows<Content: View>: View {
    let spacing: CGFloat
    let items: [String]
    @ViewBuilder let content: (String) -> Content
    @State private var height: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            self.layout(in: geo.size.width)
        }
        .frame(height: height)
    }

    private final class Cursor { var x: CGFloat = 0; var y: CGFloat = 0; var line: CGFloat = 0 }

    private func layout(in width: CGFloat) -> some View {
        let c = Cursor()
        let last = items.last
        return ZStack(alignment: .topLeading) {
            ForEach(items, id: \.self) { item in
                content(item)
                    .alignmentGuide(.leading) { d in
                        if c.x + d.width > width && c.x > 0 {
                            c.x = 0
                            c.y += c.line + spacing
                            c.line = 0
                        }
                        let result = -c.x
                        c.line = max(c.line, d.height)
                        if item == last { c.x = 0 } else { c.x += d.width + spacing }
                        return result
                    }
                    .alignmentGuide(.top) { _ in
                        let result = -c.y
                        if item == last {
                            let total = c.y + c.line
                            DispatchQueue.main.async { if abs(self.height - total) > 0.5 { self.height = total } }
                            c.y = 0
                            c.line = 0
                        }
                        return result
                    }
            }
        }
    }
}

// MARK: - Threads

struct ThreadSummary: View {
    let message: SlackMessage

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: -4) {
                ForEach(Array(message.replyUsers.prefix(4)), id: \.self) { u in
                    UserAvatar(userID: u, size: 22)
                        .overlay(AvatarShape().stroke(S.bg, lineWidth: 1.5))
                }
            }
            Text(message.replyCount == 1 ? "1 reply" : "\(message.replyCount) replies")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(S.link)
            if let latest = message.latestReply {
                Text("Last reply \(Day.relative(TS.date(latest)).lowercased())")
                    .font(.system(size: 13))
                    .foregroundColor(S.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(S.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Attachments and files

struct AttachmentView: View {
    let attachment: SlackAttachment
    let context: MrkdwnContext
    let openImage: (ViewerImage) -> Void

    var body: some View {
        let a = attachment
        VStack(alignment: .leading, spacing: 4) {
            if let pre = a.pretext {
                MessageBody(blocks: Mrkdwn.parse(pre), context: context, size: 15)
            }
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color(a.color))
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 4) {
                    if a.serviceName != nil || a.authorName != nil {
                        HStack(spacing: 6) {
                            if let icon = (a.serviceIcon ?? a.authorIcon).flatMap(URL.init(string:)) {
                                RemoteImage(url: icon, points: 16) { Color.clear }
                                    .frame(width: 16, height: 16)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            Text(a.serviceName ?? a.authorName ?? "")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(S.text)
                                .lineLimit(1)
                        }
                    }
                    if let title = a.title {
                        if let link = a.titleLink.flatMap(URL.init(string:)) {
                            Link(destination: link) {
                                Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(S.link)
                                    .multilineTextAlignment(.leading)
                            }
                        } else {
                            Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(S.text)
                        }
                    }
                    if let text = a.text {
                        MessageBody(blocks: Mrkdwn.parse(text), context: context, size: 15)
                    }
                    if let img = (a.imageURL ?? a.thumbURL).flatMap(URL.init(string:)) {
                        FileImage(url: img, width: a.imageW == 0 ? 400 : a.imageW, height: a.imageH == 0 ? 260 : a.imageH,
                                  maxWidth: a.imageURL == nil ? 90 : 260)
                            .onTapGesture { openImage(ViewerImage(url: img, title: a.title ?? "Image")) }
                    }
                    if let footer = a.footer {
                        Text(Mrkdwn.decodeEntities(footer))
                            .font(.system(size: 12))
                            .foregroundColor(S.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func color(_ hex: String?) -> Color {
        guard var h = hex else { return S.hairline }
        if h.hasPrefix("#") { h.removeFirst() }
        switch h {
        case "good": return Color(hex: 0x2EB886)
        case "warning": return Color(hex: 0xDAA038)
        case "danger": return Color(hex: 0xA30200)
        default: break
        }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return S.hairline }
        return Color(hex: v)
    }
}

struct FileImage: View {
    let url: URL
    let width: Int
    let height: Int
    var maxWidth: CGFloat = 260

    var body: some View {
        let aspect = CGFloat(max(width, 1)) / CGFloat(max(height, 1))
        let w = aspect >= 1 ? maxWidth : max(140, maxWidth * 0.7)
        let h = min(w / max(aspect, 0.2), 340)
        RemoteImage(url: url, points: max(w, h)) {
            ZStack {
                S.fill
                ProgressView()
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(S.hairline, lineWidth: 1))
    }
}

struct FileCard: View {
    let file: SlackFile
    @State private var open: IdentifiedURL?

    var body: some View {
        Button {
            if let p = file.permalink, let url = URL(string: p) { open = IdentifiedURL(url: url) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 6).fill(iconColor))
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.displayName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(S.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(S.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: 300)
            .background(RoundedRectangle(cornerRadius: 8).fill(S.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(S.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .sheet(item: $open) { SafariView(url: $0.url, reader: false).ignoresSafeArea() }
    }

    private var subtitle: String {
        let type = file.filetype.isEmpty ? (file.mimetype.isEmpty ? "File" : file.mimetype) : file.filetype.uppercased()
        guard file.size > 0 else { return type }
        return type + " · " + ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)
    }

    private var icon: String {
        let m = file.mimetype
        if m.hasPrefix("video/") { return "play.fill" }
        if m.hasPrefix("audio/") { return "waveform" }
        if m.contains("pdf") { return "doc.richtext" }
        if m.hasPrefix("text/") || m.contains("json") { return "doc.plaintext" }
        if m.contains("zip") { return "doc.zipper" }
        return "doc.fill"
    }

    private var iconColor: Color {
        let m = file.mimetype
        if m.hasPrefix("video/") { return Color(hex: 0x1264A3) }
        if m.hasPrefix("audio/") { return Color(hex: 0x2BAC76) }
        if m.contains("pdf") { return Color(hex: 0xE01E5A) }
        return Color(hex: 0x616061)
    }
}

// MARK: - Image viewer

struct ViewerImage: Identifiable {
    let url: URL
    let title: String
    var id: String { url.absoluteString }
}

struct ImageViewer: View {
    @Environment(\.dismiss) private var dismiss
    let item: ViewerImage
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var saved = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(MagnificationGesture()
                        .onChanged { scale = max(1, lastScale * $0) }
                        .onEnded { _ in lastScale = scale; if scale <= 1 { withAnimation { offset = .zero } } })
                    .simultaneousGesture(DragGesture()
                        .onChanged { v in if scale > 1 { offset = v.translation } }
                        .onEnded { v in
                            if scale <= 1 && v.translation.height > 120 { dismiss() }
                        })
                    .onTapGesture(count: 2) {
                        withAnimation(.spring()) {
                            scale = scale > 1 ? 1 : 2.5
                            lastScale = scale
                            offset = .zero
                        }
                    }
            } else {
                ProgressView().tint(.white)
            }
            VStack {
                HStack {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.18)))
                    }
                    Spacer()
                    Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                    Spacer()
                    Button {
                        guard let image else { return }
                        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                        saved = true
                        Haptics.success()
                    } label: {
                        Image(systemName: saved ? "checkmark" : "square.and.arrow.down")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.18)))
                    }
                    .disabled(image == nil)
                }
                .padding(16)
                Spacer()
            }
        }
        .task {
            // Full resolution for zooming: up to 2048 points on the long side.
            image = await ImagePipeline.shared.image(item.url, points: 2048 / max(ImagePipeline.shared.scale, 1))
        }
    }
}
