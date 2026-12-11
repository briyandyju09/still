import SwiftUI

/// Reaction picker: search, recent, Slack's categories, then the workspace's custom emoji.
struct EmojiPicker: View {
    @EnvironmentObject private var dir: Directory
    @EnvironmentObject private var store: RelayStore
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void

    @State private var query = ""
    @State private var showCustomCount = 400

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 8)

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        section("Results", dir.searchEmoji(query))
                    } else {
                        section("Recently used", store.state.recentReactions)
                        ForEach(dir.pickerGroups) { group in
                            section(group.title, group.names)
                        }
                        if !dir.customNames.isEmpty {
                            section("Custom", Array(dir.customNames.prefix(showCustomCount)))
                            if showCustomCount < dir.customNames.count {
                                Button("Show more custom emoji (\(dir.customNames.count - showCustomCount) more)") {
                                    showCustomCount += 800
                                }
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(S.link)
                                .frame(maxWidth: .infinity)
                                .padding(20)
                            }
                        }
                    }
                }
            }
            .background(S.bg.ignoresSafeArea())
            .safeAreaInset(edge: .top) { searchField }
            .navigationTitle("Reactions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.foregroundColor(S.text)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(S.secondary)
            TextField("Search emoji", text: $query)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .font(.system(size: 16))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(S.tertiary) }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10).fill(S.fill))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(S.bg)
    }

    private func section(_ title: String, _ names: [String]) -> some View {
        Section(header:
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(S.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(S.bg)
        ) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(names, id: \.self) { name in
                    Button {
                        onPick(name)
                        dismiss()
                    } label: {
                        EmojiView(name: name, size: 28)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(name))
                }
            }
            .padding(.horizontal, 8)
        }
    }
}
