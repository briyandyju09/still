import SwiftUI
import UIKit
import UserNotifications

/// "You" tab: profile, notifications, housekeeping, sign out.
struct YouView: View {
    @EnvironmentObject private var store: RelayStore
    @EnvironmentObject private var dir: Directory
    @State private var confirmSignOut = false
    @State private var copied = false
    @State private var cleared = false

    var body: some View {
        NavigationView {
            List {
                if let account = store.state.account {
                    Section {
                        Button { store.profile = ProfileLink(userID: account.userID) } label: {
                            HStack(spacing: 14) {
                                UserAvatar(userID: account.userID, size: 56)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(dir.user(account.userID)?.name ?? account.userName)
                                        .font(.system(size: 19, weight: .heavy))
                                        .foregroundColor(S.text)
                                    if let status = dir.user(account.userID)?.statusText {
                                        Text(status).font(.system(size: 14)).foregroundColor(S.secondary).lineLimit(1)
                                    } else {
                                        Text("@\(account.userName) · \(account.team)")
                                            .font(.system(size: 14)).foregroundColor(S.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section(footer: Text("DMs and mentions are checked in the background every so often (iOS decides when). Channels never notify.")) {
                    Toggle(isOn: Binding(get: { store.notificationsOn }, set: { on in
                        store.notificationsOn = on
                        if on { store.requestNotificationPermission() }
                    })) {
                        Label("Notifications", systemImage: "bell.badge")
                    }
                    .tint(S.green)
                }

                Section(header: Text("Conversations")) {
                    Button { store.markAllRead() } label: {
                        Label("Mark everything as read", systemImage: "checkmark.circle")
                    }
                    Button { Task { await store.refreshHome(full: true) } } label: {
                        Label("Refresh channels", systemImage: "arrow.clockwise")
                    }
                    HStack {
                        Label("Channels you're in", systemImage: "number")
                        Spacer()
                        Text("\(store.state.channels.count)").foregroundColor(S.secondary)
                    }
                    HStack {
                        Label("Starred", systemImage: "star")
                        Spacer()
                        Text("\(store.state.starred.count)").foregroundColor(S.secondary)
                    }
                }

                Section(header: Text("Storage")) {
                    Button { dir.refreshCustomEmojiIfStale(force: true) } label: {
                        HStack {
                            Label("Refresh custom emoji", systemImage: "face.smiling")
                            Spacer()
                            Text("\(dir.customNames.count)").foregroundColor(S.secondary)
                        }
                    }
                    Button {
                        ImagePipeline.shared.clearMemory()
                        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                            .appendingPathComponent("relay-images", isDirectory: true)
                        try? FileManager.default.removeItem(at: dir)
                        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        cleared = true
                    } label: {
                        Label(cleared ? "Image cache cleared" : "Clear image cache", systemImage: "photo.on.rectangle")
                    }
                }

                Section(header: Text("Setup")) {
                    Button {
                        UIPasteboard.general.string = SlackSetup.manifest
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy Slack app manifest", systemImage: "doc.on.doc")
                    }
                }

                Section(footer: Text("Your token stays on this iPhone. Relay talks only to Slack.")) {
                    Button(role: .destructive) { confirmSignOut = true } label: {
                        Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .foregroundColor(S.text)
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.large)
            .confirmationDialog("Sign out of Slack on this phone?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { store.signOut() }
                Button("Cancel", role: .cancel) {}
            }
        }
        .navigationViewStyle(.stack)
    }
}
