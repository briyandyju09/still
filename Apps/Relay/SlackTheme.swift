import SwiftUI
import UIKit

/// Relay's own palette, modelled on Slack's iOS app. The other Still apps keep `Ink`.
enum S {
    static let bg          = Color(light: 0xFFFFFF, dark: 0x1A1D21)
    static let surface     = Color(light: 0xF8F8F8, dark: 0x222529)
    static let raised      = Color(light: 0xFFFFFF, dark: 0x2C2D30)
    static let text        = Color(light: 0x1D1C1D, dark: 0xD1D2D3)
    static let secondary   = Color(light: 0x616061, dark: 0xABABAD)
    static let tertiary    = Color(light: 0x868686, dark: 0x818385)
    static let hairline    = Color(light: 0xDDDDDD, dark: 0x35373B)
    static let fill        = Color(light: 0xF1F1F1, dark: 0x2C2D30)
    static let link        = Color(light: 0x1264A3, dark: 0x1D9BD1)
    static let mentionBg   = Color(light: 0xE8F5FA, dark: 0x1D2F3B)
    static let mentionMeBg = Color(light: 0xFCEFC7, dark: 0x4A3E16)
    static let mentionMe   = Color(light: 0x1D1C1D, dark: 0xF2C744)
    static let codeBg      = Color(light: 0xF8F8F8, dark: 0x222529)
    static let codeText    = Color(light: 0xE01E5A, dark: 0xE8912D)
    static let red         = Color(hex: 0xE01E5A)
    static let green       = Color(hex: 0x007A5A)
    static let online      = Color(hex: 0x2BAC76)
    static let aubergine   = Color(light: 0x4A154B, dark: 0x19171D)
    static let onAubergine = Color.white
    static let reactionMine = Color(light: 0xE8F5FA, dark: 0x1D2F3B)
    static let reactionMineBorder = Color(light: 0x1264A3, dark: 0x1D9BD1)

    static let uiBg        = UIColor(light: 0xFFFFFF, dark: 0x1A1D21)
    static let uiText      = UIColor(light: 0x1D1C1D, dark: 0xD1D2D3)
    static let uiSecondary = UIColor(light: 0x616061, dark: 0xABABAD)
    static let uiHairline  = UIColor(light: 0xDDDDDD, dark: 0x35373B)
    static let uiAubergine = UIColor(light: 0x4A154B, dark: 0x19171D)

    /// Avatar placeholder colours (Slack picks one per user from a small set).
    static let avatarColors: [Color] = [
        Color(hex: 0x4A154B), Color(hex: 0x1264A3), Color(hex: 0x2BAC76),
        Color(hex: 0xE01E5A), Color(hex: 0xECB22E), Color(hex: 0x36C5F0), Color(hex: 0x8B572A)
    ]

    static func avatarColor(for key: String) -> Color {
        var h: UInt64 = 5381
        for b in key.utf8 { h = (h &* 33) &+ UInt64(b) }
        return avatarColors[Int(h % UInt64(avatarColors.count))]
    }
}

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }
}

enum SlackAppearance {
    /// Relay's navigation and tab bars. Replaces the monochrome `Appearance.configure()`.
    static func configure() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = S.uiBg
        nav.shadowColor = S.uiHairline
        nav.titleTextAttributes = [.foregroundColor: S.uiText, .font: UIFont.systemFont(ofSize: 17, weight: .bold)]
        nav.largeTitleTextAttributes = [.foregroundColor: S.uiText, .font: UIFont.systemFont(ofSize: 30, weight: .black)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = S.uiText

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = S.uiBg
        tab.shadowColor = S.uiHairline
        let item = UITabBarItemAppearance()
        item.normal.iconColor = S.uiSecondary
        item.normal.titleTextAttributes = [.foregroundColor: S.uiSecondary, .font: UIFont.systemFont(ofSize: 10, weight: .semibold)]
        item.selected.iconColor = S.uiText
        item.selected.titleTextAttributes = [.foregroundColor: S.uiText, .font: UIFont.systemFont(ofSize: 10, weight: .bold)]
        item.normal.badgeBackgroundColor = UIColor(hex: 0xE01E5A)
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        UITableView.appearance().backgroundColor = .clear
        UITextView.appearance().backgroundColor = .clear
    }
}

/// Slack-style rounded-square avatar shape.
struct AvatarShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: rect.width * 0.22, style: .continuous)
    }
}

/// Grey section header ("Channels", "Direct messages") with a collapse chevron.
struct SidebarHeader: View {
    let title: String
    let collapsed: Bool
    var trailing: (() -> AnyView)? = nil
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .rotationEffect(.degrees(collapsed ? -90 : 0))
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .foregroundColor(S.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let trailing { trailing() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}

/// Red count badge.
struct CountBadge: View {
    let count: Int
    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(S.red))
    }
}
