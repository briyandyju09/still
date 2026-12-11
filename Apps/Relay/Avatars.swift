import SwiftUI

/// Rounded-square picture with a coloured-initials fallback, like Slack.
struct AvatarImage: View {
    let url: URL?
    let fallback: String
    var size: CGFloat = 36

    var body: some View {
        RemoteImage(url: url, points: size) {
            ZStack {
                S.avatarColor(for: fallback)
                Text(initials)
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(AvatarShape())
    }

    private var initials: String {
        let words = fallback.split(separator: " ").prefix(2)
        let s = words.compactMap { $0.first.map(String.init) }.joined()
        return s.isEmpty || s == "…" ? "" : s.uppercased()
    }
}

/// A person's avatar by user id (looked up and cached by `Directory`).
struct UserAvatar: View {
    @EnvironmentObject private var dir: Directory
    let userID: String?
    var size: CGFloat = 36

    var body: some View {
        AvatarImage(url: dir.avatar(userID), fallback: dir.name(userID), size: size)
    }
}

/// Sidebar icon for a conversation: avatar for DMs, # or lock for channels.
struct ConversationIcon: View {
    @EnvironmentObject private var dir: Directory
    let conv: ConvState
    var size: CGFloat = 22
    var color: Color = S.secondary

    var body: some View {
        switch conv.kind {
        case .im:
            UserAvatar(userID: conv.userID, size: size)
        case .mpim:
            ZStack {
                AvatarShape().fill(S.fill)
                Text(String(max(2, conv.name.components(separatedBy: "--").count)))
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundColor(S.secondary)
            }
            .frame(width: size, height: size)
        case .channel:
            Image(systemName: "number")
                .font(.system(size: size * 0.72, weight: .semibold))
                .foregroundColor(color)
                .frame(width: size, height: size)
        case .group:
            Image(systemName: "lock")
                .font(.system(size: size * 0.66, weight: .semibold))
                .foregroundColor(color)
                .frame(width: size, height: size)
        }
    }
}

/// Small emoji view for a shortcode: glyph or custom image.
struct EmojiView: View {
    @EnvironmentObject private var dir: Directory
    let name: String
    var size: CGFloat = 16

    var body: some View {
        switch dir.resolve(name) {
        case .glyph(let g)?:
            Text(g).font(.system(size: size))
        case .image(let url)?:
            RemoteImage(url: url, points: size, contentMode: .fit) { Color.clear }
                .frame(width: size, height: size)
        case nil:
            Text(":\(name):").font(.system(size: size * 0.7)).foregroundColor(S.secondary).lineLimit(1)
        }
    }
}
