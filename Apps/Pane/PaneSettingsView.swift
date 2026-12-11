import SwiftUI
import UIKit

struct PaneSettingsView: View {
    @EnvironmentObject private var store: PaneStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var web: WebController

    @State private var newDomain = ""
    @State private var addStatus: String?
    @State private var removing: BlockedDomain?
    @State private var confirmClear = false
    @State private var cleared = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    searchSection
                    focusSection
                    blockSection
                    placesSection
                    browserSection
                    Text("Pane · nothing leaves this iPhone except the pages you open.")
                        .font(Typo.regular(12))
                        .foregroundColor(Ink.tertiary)
                        .frame(maxWidth: .infinity)
                }
                .padding(Metric.gutter)
            }
            .pageBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(Typo.bold(16))
                        .foregroundColor(Ink.primary)
                }
            }
            .sheet(item: $removing) { item in
                UnblockSheet(domain: item.domain) {
                    store.unblock(item.domain)
                }
            }
            .confirmationDialog("Clear history and website data?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    web.clearData { cleared = true }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: Sections

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Search with")
            Picker("Search engine", selection: $store.engine) {
                ForEach(SearchEngine.allCases) { e in Text(e.title).tag(e) }
            }
            .pickerStyle(.segmented)
        }
    }

    private var focusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("One thing at a time")
            VStack(alignment: .leading, spacing: 14) {
                toggle("Ask before leaving a site", isOn: $store.focus,
                       note: "A link to a different site asks first. Typed addresses and Places open straight away.")
                Rectangle().fill(Ink.hairline).frame(height: 1)
                toggle("Reopen the last page", isOn: $store.restoreLast,
                       note: "Otherwise Pane starts empty each time.")
            }
            .tile()
        }
    }

    private var blockSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Blocked sites")
            VStack(spacing: 0) {
                ForEach(Array(store.blocked.enumerated()), id: \.element) { i, domain in
                    HStack {
                        Text(domain)
                            .font(Typo.semibold(16))
                            .foregroundColor(Ink.primary)
                        Spacer()
                        Button("Remove") { removing = BlockedDomain(domain: domain) }
                            .font(Typo.semibold(14))
                            .foregroundColor(Ink.secondary)
                    }
                    .padding(.vertical, 11)
                    if i < store.blocked.count - 1 {
                        Rectangle().fill(Ink.hairline).frame(height: 1)
                    }
                }
                if store.blocked.isEmpty {
                    Text("Nothing blocked.")
                        .font(Typo.regular(15))
                        .foregroundColor(Ink.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 11)
                }
            }
            .padding(.horizontal, Metric.pad)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Metric.radius, style: .continuous).fill(Ink.card))

            HStack(spacing: 10) {
                FieldBox {
                    TextField("Add a site, e.g. news.ycombinator.com", text: $newDomain)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.done)
                        .onSubmit(addDomain)
                }
                CircleIconButton(systemImage: "plus", size: 48, filled: !newDomain.isEmpty, action: addDomain)
                    .disabled(newDomain.isEmpty)
            }
            Text(addStatus ?? "Blocks the site and all its subdomains, including embeds on other pages.")
                .font(Typo.regular(13))
                .foregroundColor(Ink.secondary)
        }
    }

    private var placesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Places")
            if store.places.isEmpty {
                Text("None yet. Open a page and pick Add to Places from the ••• menu.")
                    .font(Typo.regular(15))
                    .foregroundColor(Ink.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tile()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.places.enumerated()), id: \.element.id) { i, place in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(place.title)
                                    .font(Typo.semibold(16))
                                    .foregroundColor(Ink.primary)
                                    .lineLimit(1)
                                Text(Site.display(URL(string: place.url)))
                                    .font(Typo.regular(13))
                                    .foregroundColor(Ink.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Remove") { store.removePlace(place) }
                                .font(Typo.semibold(14))
                                .foregroundColor(Ink.secondary)
                        }
                        .padding(.vertical, 10)
                        if i < store.places.count - 1 {
                            Rectangle().fill(Ink.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, Metric.pad)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: Metric.radius, style: .continuous).fill(Ink.card))
            }
        }
    }

    private var browserSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Browser")
            VStack(alignment: .leading, spacing: 8) {
                Text("Default browser")
                    .font(Typo.semibold(16))
                    .foregroundColor(Ink.primary)
                Text("iPhone Settings › Pane › Default Browser App › Pane. Links from other apps then open here, one at a time.")
                    .font(Typo.regular(13))
                    .foregroundColor(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(Typo.semibold(14))
                .foregroundColor(Ink.primary)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tile()
            PillButton(title: cleared ? "Cleared" : "Clear history & data", systemImage: "trash", style: .secondary) {
                confirmClear = true
            }
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>, note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: isOn) {
                Text(title)
                    .font(Typo.semibold(16))
                    .foregroundColor(Ink.primary)
            }
            .toggleStyle(SwitchToggleStyle(tint: Ink.primary))
            Text(note)
                .font(Typo.regular(13))
                .foregroundColor(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func addDomain() {
        let d = Site.normalizeDomain(newDomain)
        if store.block(newDomain) {
            addStatus = "Blocked \(d)."
            newDomain = ""
            Haptics.success()
        } else {
            addStatus = store.blocked.contains(d) ? "\(d) is already blocked." : "That doesn't look like a site."
            Haptics.warning()
        }
    }
}

struct BlockedDomain: Identifiable {
    let domain: String
    var id: String { domain }
}

/// Removing a block takes typing the domain out. Friction on purpose.
struct UnblockSheet: View {
    @Environment(\.dismiss) private var dismiss
    let domain: String
    let onConfirm: () -> Void

    @State private var typed = ""

    private var matches: Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == domain
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Unblock \(domain)?")
                    .font(Typo.display(30))
                    .foregroundColor(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("You blocked it for a reason. If you still want it back, type \(domain) below.")
                    .font(Typo.regular(16))
                    .foregroundColor(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FieldBox {
                    TextField(domain, text: $typed)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                PillButton(title: "Unblock", systemImage: "lock.open", style: .primary) {
                    guard matches else { return }
                    onConfirm()
                    dismiss()
                }
                .disabled(!matches)
                .opacity(matches ? 1 : 0.35)
                Spacer()
            }
            .padding(Metric.gutter)
            .pageBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Keep blocked") { dismiss() }
                        .font(Typo.semibold(16))
                        .foregroundColor(Ink.primary)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
