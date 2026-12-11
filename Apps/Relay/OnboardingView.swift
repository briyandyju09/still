import SwiftUI
import UIKit

enum SlackSetup {
    /// Same as docs/slack-app-manifest.yml, so it can be copied straight from the phone.
    static let manifest = """
    display_information:
      name: Relay
      description: Personal Slack client for my iPhone.
      background_color: "#0a0a0a"
    oauth_config:
      scopes:
        user:
          - channels:history
          - channels:read
          - channels:write
          - groups:history
          - groups:read
          - groups:write
          - im:history
          - im:read
          - im:write
          - mpim:history
          - mpim:read
          - mpim:write
          - users:read
          - chat:write
          - search:read
          - files:read
          - reactions:read
          - reactions:write
          - emoji:read
    settings:
      org_deploy_enabled: false
      socket_mode_enabled: false
      token_rotation_enabled: false
    """
}

struct OnboardingView: View {
    @EnvironmentObject private var store: RelayStore
    @State private var token = ""
    @State private var connecting = false
    @State private var error: String?
    @State private var copied = false
    @State private var verified: Account?

    private let steps: [(String, String)] = [
        ("Create the app", "On a computer, open api.slack.com/apps → Create New App → From a manifest → pick Hack Club."),
        ("Paste the manifest", "Copy it below, paste it in, then Create."),
        ("Install it", "Install to Workspace → Allow. Some workspaces ask an admin to approve first."),
        ("Copy your token", "OAuth & Permissions → User OAuth Token (xoxp-…). Paste it here.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Relay")
                        .font(Typo.display(44))
                        .foregroundColor(Ink.primary)
                    Text("Slack for your iPhone 7. Every channel and DM, with profile pictures, custom emoji, threads and reactions.")
                        .font(Typo.regular(17))
                        .foregroundColor(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 40)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 14) {
                            Text("\(i + 1)")
                                .font(Typo.bold(15))
                                .foregroundColor(Ink.inverse)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Ink.primary))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.0)
                                    .font(Typo.bold(16))
                                    .foregroundColor(Ink.primary)
                                Text(step.1)
                                    .font(Typo.regular(14))
                                    .foregroundColor(Ink.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                        if i < steps.count - 1 { Rectangle().fill(Ink.hairline).frame(height: 1).padding(.leading, 42) }
                    }
                }
                .tile()

                PillButton(title: copied ? "Manifest copied" : "Copy app manifest", systemImage: "doc.on.doc", style: .secondary) {
                    UIPasteboard.general.string = SlackSetup.manifest
                    copied = true
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("User OAuth Token")
                    FieldBox {
                        HStack {
                            SecureField("xoxp-…", text: $token)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                            if token.isEmpty {
                                Button("Paste") { token = UIPasteboard.general.string ?? "" }
                                    .font(Typo.semibold(14))
                                    .foregroundColor(Ink.primary)
                            }
                        }
                    }
                    if let error {
                        ErrorBanner(message: error)
                    }
                    if let verified {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(Ink.primary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Connected as @\(verified.userName)")
                                    .font(Typo.bold(16))
                                    .foregroundColor(Ink.primary)
                                Text(verified.team)
                                    .font(Typo.regular(14))
                                    .foregroundColor(Ink.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .tile()
                        PillButton(title: "Continue", systemImage: "arrow.right", style: .primary) {
                            store.commit(token: token, account: verified)
                        }
                    } else {
                        PillButton(title: connecting ? "Checking…" : "Connect", systemImage: "arrow.right", style: .primary) {
                            Task { await connect() }
                        }
                        .disabled(connecting || token.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("The token is stored only on this iPhone. Relay will ask to send notifications for DMs and mentions.")
                        .font(Typo.regular(12))
                        .foregroundColor(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Metric.gutter)
            .padding(.bottom, 40)
        }
        .pageBackground()
        .onChange(of: token) { _ in verified = nil }
    }

    private func connect() async {
        connecting = true
        defer { connecting = false }
        do {
            verified = try await store.verify(token: token)
            error = nil
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
            Haptics.warning()
        }
    }
}
