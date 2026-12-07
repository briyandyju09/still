import SwiftUI

/// "Your week": AI look-back over the last seven days, cached per week.
struct LookbackView: View {
    @EnvironmentObject var store: JournalStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    stats

                    if store.lookbackLoading {
                        MurmurWorking(text: "Reading your week…")
                            .padding(.vertical, 20)
                    } else if let lb = store.lookback {
                        if !lb.themes.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionLabel("Themes")
                                ForEach(lb.themes, id: \.self) { theme in
                                    Text(theme)
                                        .font(Typo.display(24))
                                        .foregroundColor(Ink.primary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .tile(padding: 20)
                        }
                        if !lb.summary.isEmpty {
                            Text(lb.summary)
                                .font(Typo.serif(19))
                                .foregroundColor(Ink.primary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .tile(padding: 20)
                        }
                        if !lb.encouragement.isEmpty {
                            Text(lb.encouragement)
                                .font(Typo.bold(18))
                                .foregroundColor(Ink.inverse)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(20)
                                .background(RoundedRectangle(cornerRadius: Metric.radius, style: .continuous).fill(Ink.primary))
                        }
                        Text("Updated \(Day.relative(lb.created).lowercased()) · \(lb.entryCount) entries")
                            .font(Typo.medium(12))
                            .foregroundColor(Ink.secondary)
                        PillButton(title: "Refresh", systemImage: "arrow.clockwise", style: .secondary) {
                            Task { await store.loadLookback(force: true) }
                        }
                    }

                    if let err = store.lookbackError, !store.lookbackLoading {
                        ErrorBanner(message: err)
                    }
                }
                .padding(Metric.gutter)
            }
            .pageBackground()
            .navigationTitle("Your week")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(Typo.bold(17))
                        .foregroundColor(Ink.primary)
                }
            }
            .task { await store.loadLookback() }
        }
        .navigationViewStyle(.stack)
    }

    private var stats: some View {
        let entries = store.weekEntries
        let minutes = Int((entries.reduce(0) { $0 + $1.duration } / 60).rounded())
        let days = Set(entries.map { Day.key($0.created) }).count
        return HStack(spacing: 12) {
            statTile(value: "\(entries.count)", label: entries.count == 1 ? "entry" : "entries")
            statTile(value: "\(days)/7", label: "days")
            statTile(value: "\(minutes)", label: "min spoken")
        }
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Typo.condensed(34))
                .foregroundColor(Ink.primary)
            Text(label)
                .font(Typo.medium(12))
                .foregroundColor(Ink.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile(padding: 14, radius: Metric.smallRadius)
    }
}
