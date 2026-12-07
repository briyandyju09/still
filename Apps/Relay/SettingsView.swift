import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var store: RelayStore
    @State private var picking = false
    @State private var confirmSignOut = false
    @State private var copied = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Settings")
                        .font(Typo.display(34))
                        .foregroundColor(Ink.primary)
                        .padding(.top, 8)

                    if let account = store.state.account {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel("Account")
                            HStack(spacing: 12) {
                                Avatar(text: store.users[account.userID]?.name ?? account.userName, kind: .im, size: 46)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.name(for: account.userID) == "…" ? account.userName : store.name(for: account.userID))
                                        .font(Typo.bold(17))
                                        .foregroundColor(Ink.primary)
                                    Text("@\(account.userName) · \(account.team)")
                                        .font(Typo.regular(14))
                                        .foregroundColor(Ink.secondary)
                                }
                                Spacer()
                            }
                            .tile()
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Notifications")
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(isOn: Binding(get: { store.notificationsOn }, set: { on in
                                store.notificationsOn = on
                                if on { store.requestNotificationPermission() }
                            })) {
                                Text("DMs and mentions")
                                    .font(Typo.semibold(16))
                                    .foregroundColor(Ink.primary)
                            }
                            .toggleStyle(SwitchToggleStyle(tint: Ink.primary))
                            Text("Checked in the background every so often (iOS decides when). Channels never notify. Open them on purpose.")
                                .font(Typo.regular(13))
                                .foregroundColor(Ink.secondary)
                        }
                        .tile()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Your channels")
                        Button(action: { picking = true }) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.pinned.isEmpty ? "Choose channels" : "\(store.pinned.count) of \(RelayStore.maxPinned) chosen")
                                        .font(Typo.semibold(16))
                                        .foregroundColor(Ink.primary)
                                    Text(store.pinned.map { "#" + $0.name }.joined(separator: "  "))
                                        .font(Typo.regular(13))
                                        .foregroundColor(Ink.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(Ink.tertiary)
                            }
                            .tile()
                        }
                        .pressable()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Setup")
                        PillButton(title: copied ? "Copied" : "Copy Slack app manifest", systemImage: "doc.on.doc", style: .secondary) {
                            UIPasteboard.general.string = SlackSetup.manifest
                            copied = true
                        }
                    }

                    PillButton(title: "Sign out", systemImage: "rectangle.portrait.and.arrow.right", style: .primary) {
                        confirmSignOut = true
                    }
                    .padding(.top, 8)

                    Text("Your token stays on this iPhone. Relay talks only to slack.com.")
                        .font(Typo.regular(12))
                        .foregroundColor(Ink.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Metric.gutter)
                .padding(.bottom, 30)
            }
            .pageBackground()
            .navigationBarHidden(true)
            .sheet(isPresented: $picking) { ChannelPickerView().environmentObject(store) }
            .confirmationDialog("Sign out of Slack on this phone?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { store.signOut() }
                Button("Cancel", role: .cancel) {}
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct ChannelPickerView: View {
    @EnvironmentObject private var store: RelayStore
    @Environment(\.dismiss) private var dismiss
    @State private var all: [ConvState] = []
    @State private var chosen: [ConvState] = []
    @State private var query = ""
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        NavigationView {
            List {
                Section {
                    FieldBox {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundColor(Ink.secondary)
                            TextField("Search your channels", text: $query)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    Text("\(chosen.count) of \(RelayStore.maxPinned). Keep it short; the rest of Slack can wait.")
                        .font(Typo.regular(13))
                        .foregroundColor(Ink.secondary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                }

                if let error {
                    Section { ErrorBanner(message: error).listRowBackground(Color.clear) }
                }

                if !chosen.isEmpty && query.isEmpty {
                    Section(header: Text("Chosen").font(Typo.semibold(13)).foregroundColor(Ink.secondary).textCase(nil)) {
                        ForEach(chosen) { c in row(c) }
                    }
                }

                Section(header: Text(loading ? "Loading channels…" : "Channels you're in")
                    .font(Typo.semibold(13)).foregroundColor(Ink.secondary).textCase(nil)) {
                    ForEach(filtered) { c in row(c) }
                }
            }
            .listStyle(.insetGrouped)
            .pageBackground()
            .navigationTitle("Your channels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundColor(Ink.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.setPinned(chosen)
                        dismiss()
                    }
                    .font(Typo.bold(17))
                    .foregroundColor(Ink.primary)
                }
            }
            .task { await load() }
        }
        .navigationViewStyle(.stack)
    }

    private var filtered: [ConvState] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let ids = Set(chosen.map(\.id))
        let base = q.isEmpty ? all.filter { !ids.contains($0.id) } : all
        guard !q.isEmpty else { return Array(base.prefix(300)) }
        return base.filter { $0.name.lowercased().contains(q) }
    }

    private func row(_ c: ConvState) -> some View {
        let on = chosen.contains { $0.id == c.id }
        return Button {
            if on { chosen.removeAll { $0.id == c.id } }
            else if chosen.count < RelayStore.maxPinned { chosen.append(c) }
            else { Haptics.warning() }
            Haptics.tap()
        } label: {
            HStack {
                Text((c.kind == .group ? "🔒 " : "#") + c.name)
                    .font(Typo.semibold(16))
                    .foregroundColor(Ink.primary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(on ? Ink.primary : Ink.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Ink.card)
    }

    private func load() async {
        chosen = store.pinned
        guard all.isEmpty else { return }
        loading = true
        defer { loading = false }
        do { all = try await store.loadJoinedChannels() }
        catch { self.error = error.localizedDescription }
    }
}
