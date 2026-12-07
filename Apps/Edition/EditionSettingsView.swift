import SwiftUI

struct EditionSettingsView: View {
    @EnvironmentObject private var store: EditionStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRebuild = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    Text("Settings")
                        .font(Typo.display(30))
                        .foregroundColor(Ink.primary)
                    Spacer()
                    CircleIconButton(systemImage: "xmark", size: 34, filled: false) { dismiss() }
                }

                AIKeySection()
                    .tile()

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Topics")
                    EditionToggleGroup(rows: EditionTopic.allCases.map { topic in
                        EditionToggleRowModel(
                            id: topic.rawValue,
                            title: topic.title,
                            subtitle: "\(EditionFeed.all.filter { $0.topic == topic }.count) sources",
                            isOn: Binding(
                                get: { store.settings.isEnabled(topic) },
                                set: { store.setTopic(topic, enabled: $0) }
                            )
                        )
                    })
                }

                ForEach(store.settings.enabledTopics) { topic in
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(topic.title)
                        EditionToggleGroup(rows: EditionFeed.all.filter { $0.topic == topic }.map { feed in
                            EditionToggleRowModel(
                                id: feed.id,
                                title: feed.name,
                                subtitle: feed.url.host?.replacingOccurrences(of: "www.", with: ""),
                                isOn: Binding(
                                    get: { store.settings.isEnabled(feed) },
                                    set: { store.setFeed(feed, enabled: $0) }
                                )
                            )
                        })
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Today's edition")
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Editions are made once a day, at 5:00. Rebuilding fetches every source again and replaces today's stories.")
                            .font(Typo.regular(14))
                            .foregroundColor(Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        PillButton(title: store.isBuilding ? "Building…" : "Rebuild today's edition",
                                   systemImage: "arrow.clockwise", style: .secondary) {
                            if !store.isBuilding { confirmRebuild = true }
                        }
                    }
                    .tile()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("About Edition")
                        .font(Typo.bold(15))
                        .foregroundColor(Ink.primary)
                    Text("Reads public RSS feeds from the outlets above, groups articles about the same event, and summarises them with Hack Club AI. No feed to refresh, no infinite scroll — about ten stories, then you're done. Without an AI key it builds an offline digest from the headlines.")
                        .font(Typo.regular(13))
                        .foregroundColor(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
            }
            .padding(Metric.gutter)
            .padding(.bottom, 30)
        }
        .pageBackground()
        .confirmationDialog("Rebuild today's edition?", isPresented: $confirmRebuild, titleVisibility: .visible) {
            Button("Rebuild") {
                store.rebuild()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Fetches every source again and replaces today's stories.")
        }
    }
}

struct EditionToggleRowModel: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let isOn: Binding<Bool>
}

struct EditionToggleGroup: View {
    let rows: [EditionToggleRowModel]

    /// Black track in light mode; mid-grey in dark so the white thumb stays visible.
    private let tint = Color(light: 0x0A0A0A, dark: 0x6E6E6E)

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .font(Typo.semibold(16))
                            .foregroundColor(Ink.primary)
                        if let subtitle = row.subtitle {
                            Text(subtitle)
                                .font(Typo.regular(13))
                                .foregroundColor(Ink.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: row.isOn)
                        .labelsHidden()
                        .toggleStyle(SwitchToggleStyle(tint: tint))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if i < rows.count - 1 {
                    Rectangle()
                        .fill(Ink.hairline)
                        .frame(height: 1)
                        .padding(.leading, 16)
                }
            }
        }
        .tile(padding: 0)
    }
}
