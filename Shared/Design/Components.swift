import SwiftUI
import UIKit
import SafariServices

// MARK: - Tile

struct TileModifier: ViewModifier {
    var padding: CGFloat = Metric.pad
    var radius: CGFloat = Metric.radius
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Ink.card)
            )
    }
}

extension View {
    /// White rounded tile, the basic surface of every screen.
    func tile(padding: CGFloat = Metric.pad, radius: CGFloat = Metric.radius) -> some View {
        modifier(TileModifier(padding: padding, radius: radius))
    }

    /// Full-bleed page background.
    func pageBackground() -> some View {
        background(Ink.bg.ignoresSafeArea())
    }

    /// Pressable scale feedback without changing semantics.
    func pressable() -> some View { buttonStyle(PressableStyle()) }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

// MARK: - Headers & labels

struct ScreenHeader: View {
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let subtitle {
                    Text(subtitle.uppercased())
                        .font(Typo.semibold(12))
                        .tracking(1.2)
                        .foregroundColor(Ink.secondary)
                }
                Text(title)
                    .font(Typo.display(34))
                    .foregroundColor(Ink.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.horizontal, Metric.gutter)
        .padding(.top, 8)
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(Typo.semibold(13))
            .foregroundColor(Ink.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Buttons

struct PillButton: View {
    enum Style { case primary, secondary }
    let title: String
    var systemImage: String? = nil
    var style: Style = .primary
    var action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 15, weight: .bold)) }
                Text(title).font(Typo.bold(16))
            }
            .padding(.horizontal, 20)
            .frame(height: 48)
            .frame(maxWidth: .infinity)
            .foregroundColor(style == .primary ? Ink.inverse : Ink.primary)
            .background(
                Capsule().fill(style == .primary ? Ink.primary : Ink.fill)
            )
        }
        .pressable()
    }
}

struct CircleIconButton: View {
    let systemImage: String
    var size: CGFloat = 40
    var filled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundColor(filled ? Ink.inverse : Ink.primary)
                .frame(width: size, height: size)
                .background(Circle().fill(filled ? Ink.primary : Ink.fill))
        }
        .pressable()
        .accessibilityLabel(Text(systemImage))
    }
}

struct Chip: View {
    let text: String
    var selected: Bool = false
    var body: some View {
        Text(text)
            .font(Typo.semibold(13))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .foregroundColor(selected ? Ink.inverse : Ink.primary)
            .background(Capsule().fill(selected ? Ink.primary : Ink.fill))
    }
}

// MARK: - States

struct EmptyState: View {
    let title: String
    var message: String? = nil
    var systemImage: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(Ink.tertiary)
            }
            Text(title)
                .font(Typo.bold(18))
                .foregroundColor(Ink.primary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(Typo.regular(15))
                    .foregroundColor(Ink.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

struct ErrorBanner: View {
    let message: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundColor(Ink.primary)
            Text(message)
                .font(Typo.medium(14))
                .foregroundColor(Ink.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tile(padding: 14, radius: Metric.smallRadius)
    }
}

// MARK: - Inputs

struct FieldBox<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .font(Typo.regular(16))
            .foregroundColor(Ink.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.fill))
    }
}

/// Hack Club AI key entry, shared by every app. The key lives in the shared keychain group
/// so entering it once in any app is enough (when the install method preserves entitlements).
struct AIKeySection: View {
    @State private var key: String = SecretStore.get(SecretStore.hackClubKey) ?? ""
    @State private var status: String? = nil
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Hack Club AI key")
            FieldBox {
                SecureField("sk-hc-v1-…", text: $key)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
            }
            HStack(spacing: 10) {
                PillButton(title: "Save", style: .primary) {
                    SecretStore.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: SecretStore.hackClubKey)
                    status = key.isEmpty ? "Key removed." : "Saved."
                }
                PillButton(title: testing ? "Testing…" : "Test", style: .secondary) {
                    Task { await test() }
                }
            }
            if let status {
                Text(status).font(Typo.medium(13)).foregroundColor(Ink.secondary)
            }
            Text("Get one at ai.hackclub.com. Shared with your other Still apps.")
                .font(Typo.regular(13))
                .foregroundColor(Ink.secondary)
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        SecretStore.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: SecretStore.hackClubKey)
        guard let client = AIClient.hackClub() else { status = "Add a key first."; return }
        do {
            let reply = try await client.complete(model: AIClient.fastModel,
                                                  messages: [.user("Reply with the single word: ok")],
                                                  maxTokens: 5)
            status = "Works. Model said: \(reply.trimmingCharacters(in: .whitespacesAndNewlines))"
        } catch {
            status = error.localizedDescription
        }
    }
}

// MARK: - Safari

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    var reader: Bool = true

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = reader
        config.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.preferredControlTintColor = Ink.uiPrimary
        vc.preferredBarTintColor = Ink.uiBg
        vc.dismissButtonStyle = .close
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

/// Identifiable URL wrapper for `.sheet(item:)`.
struct IdentifiedURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: - Haptics

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thud() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
