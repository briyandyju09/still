import SwiftUI
import UIKit

// MARK: - Colour
// Monochrome palette taken from the reference home screens:
// light grey page, white tiles, near-black ink, mid-grey secondary text.

enum Ink {
    static let bg        = Color(light: 0xF2F2F2, dark: 0x0B0B0B)
    static let card      = Color(light: 0xFFFFFF, dark: 0x1A1A1A)
    static let primary   = Color(light: 0x0A0A0A, dark: 0xF4F4F4)
    static let secondary = Color(light: 0x8A8A8A, dark: 0x8E8E8E)
    static let tertiary  = Color(light: 0xC4C4C4, dark: 0x4A4A4A)
    static let hairline  = Color(light: 0xE6E6E6, dark: 0x2A2A2A)
    static let fill      = Color(light: 0xEBEBEB, dark: 0x262626)
    /// Text/glyphs drawn on top of `primary` (e.g. white on a black pill).
    static let inverse   = Color(light: 0xFFFFFF, dark: 0x0A0A0A)

    static let uiBg      = UIColor(light: 0xF2F2F2, dark: 0x0B0B0B)
    static let uiCard    = UIColor(light: 0xFFFFFF, dark: 0x1A1A1A)
    static let uiPrimary = UIColor(light: 0x0A0A0A, dark: 0xF4F4F4)
    static let uiSecondary = UIColor(light: 0x8A8A8A, dark: 0x8E8E8E)
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
    convenience init(light: UInt32, dark: UInt32) {
        self.init { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        }
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor(light: light, dark: dark))
    }
}

// MARK: - Type
// System SF Pro for UI (heavy/black for display), New York (serif design) for
// quotes, verses and reflections, Anton for big condensed numerals.

enum Typo {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy) }
    static func black(_ size: CGFloat) -> Font { .system(size: size, weight: .black) }
    static func bold(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
    static func semibold(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
    static func medium(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static func regular(_ size: CGFloat) -> Font { .system(size: size, weight: .regular) }
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    /// Condensed poster numerals (Anton, OFL). Falls back to SF heavy if the font failed to register.
    static func condensed(_ size: CGFloat) -> Font {
        UIFont(name: "Anton-Regular", size: size) != nil ? .custom("Anton-Regular", size: size) : .system(size: size, weight: .black)
    }

    static let body = Font.system(size: 16)
    static let label = Font.system(size: 15, weight: .semibold)
    static let caption = Font.system(size: 12, weight: .medium)
}

// MARK: - Metrics

enum Metric {
    static let radius: CGFloat = 22
    static let smallRadius: CGFloat = 14
    static let pad: CGFloat = 16
    static let gutter: CGFloat = 20
}

// MARK: - UIKit chrome

enum Appearance {
    /// Call once at launch so navigation and tab bars match the monochrome look.
    static func configure() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = Ink.uiBg
        nav.shadowColor = .clear
        nav.titleTextAttributes = [
            .foregroundColor: Ink.uiPrimary,
            .font: UIFont.systemFont(ofSize: 17, weight: .bold)
        ]
        nav.largeTitleTextAttributes = [
            .foregroundColor: Ink.uiPrimary,
            .font: UIFont.systemFont(ofSize: 34, weight: .heavy)
        ]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = Ink.uiPrimary

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = Ink.uiBg
        tab.shadowColor = .clear
        let item = UITabBarItemAppearance()
        item.normal.iconColor = Ink.uiSecondary
        item.normal.titleTextAttributes = [.foregroundColor: Ink.uiSecondary]
        item.selected.iconColor = Ink.uiPrimary
        item.selected.titleTextAttributes = [.foregroundColor: Ink.uiPrimary]
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        if #available(iOS 15.0, *) { UITabBar.appearance().scrollEdgeAppearance = tab }

        UITableView.appearance().backgroundColor = .clear
        UITextView.appearance().backgroundColor = .clear
    }
}
