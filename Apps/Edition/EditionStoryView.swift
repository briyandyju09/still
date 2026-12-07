import SwiftUI

struct EditionStoryView: View {
    @EnvironmentObject private var store: EditionStore
    @Environment(\.dismiss) private var dismiss
    let storyID: String

    @State private var simple = false
    @State private var safari: IdentifiedURL?

    var body: some View {
        Group {
            if let story = store.story(id: storyID) {
                content(story)
                    .onAppear { store.markRead(story) }
            } else {
                EmptyState(title: "Story unavailable", message: "This edition was replaced.", systemImage: "newspaper")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pageBackground()
        .sheet(item: $safari) { item in
            SafariView(url: item.url, reader: true)
                .ignoresSafeArea()
        }
    }

    private func content(_ story: Story) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                topBar(story)

                if let url = story.imageURL.flatMap({ URL(string: $0) }) {
                    EditionHeroImage(url: url, height: 210)
                }

                Text(story.headline)
                    .font(Typo.display(30))
                    .foregroundColor(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)

                meta(story)

                modeSwitch(story)

                if simple {
                    simplified(story)
                } else {
                    brief(story)
                }

                if !story.whyItMatters.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("WHY IT MATTERS")
                            .font(Typo.bold(11))
                            .tracking(1.4)
                            .foregroundColor(Ink.secondary)
                        Text(story.whyItMatters)
                            .font(Typo.semibold(17))
                            .foregroundColor(Ink.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tile()
                }

                sources(story)
            }
            .padding(.horizontal, Metric.gutter)
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
    }

    // MARK: Pieces

    private func topBar(_ story: Story) -> some View {
        HStack {
            Text(story.topic.label)
                .font(Typo.bold(12))
                .tracking(1.4)
                .foregroundColor(Ink.secondary)
            Spacer()
            CircleIconButton(systemImage: "xmark", size: 34, filled: false) { dismiss() }
        }
    }

    private func meta(_ story: Story) -> some View {
        let names = story.sourceNames
        var parts: [String] = [names.count == 1 ? "1 source" : "\(names.count) sources"]
        if let date = story.latestDate { parts.append(Day.relative(date)) }
        return Text(parts.joined(separator: " · "))
            .font(Typo.medium(13))
            .foregroundColor(Ink.secondary)
    }

    private func modeSwitch(_ story: Story) -> some View {
        HStack(spacing: 8) {
            Button {
                Haptics.tap()
                withAnimation(.easeOut(duration: 0.2)) { simple = false }
            } label: {
                Chip(text: "Brief", selected: !simple)
            }
            Button {
                Haptics.tap()
                withAnimation(.easeOut(duration: 0.2)) { simple = true }
                Task { await store.simplify(story.id) }
            } label: {
                Chip(text: "Simplify", selected: simple)
            }
            Spacer()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func brief(_ story: Story) -> some View {
        if !story.bullets.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(story.bullets.enumerated()), id: \.offset) { _, bullet in
                    HStack(alignment: .top, spacing: 12) {
                        Circle()
                            .fill(Ink.primary)
                            .frame(width: 7, height: 7)
                            .padding(.top, 7)
                        Text(bullet)
                            .font(Typo.medium(16))
                            .foregroundColor(Ink.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        if !story.summary.isEmpty {
            Text(story.summary)
                .font(Typo.serif(19))
                .lineSpacing(4)
                .foregroundColor(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func simplified(_ story: Story) -> some View {
        if let text = story.simplified {
            Text(text)
                .font(Typo.serif(20))
                .lineSpacing(5)
                .foregroundColor(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
        } else if store.simplifying.contains(story.id) {
            HStack(spacing: 12) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: Ink.primary))
                Text("Rewriting in plain words…")
                    .font(Typo.medium(15))
                    .foregroundColor(Ink.secondary)
            }
            .padding(.vertical, 8)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.error ?? "Simplified version unavailable.")
                    .font(Typo.regular(15))
                    .foregroundColor(Ink.secondary)
                PillButton(title: "Try again", systemImage: "arrow.clockwise", style: .secondary) {
                    store.error = nil
                    Task { await store.simplify(story.id) }
                }
            }
        }
    }

    private func sources(_ story: Story) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Sources")
            VStack(spacing: 0) {
                ForEach(Array(story.sources.enumerated()), id: \.offset) { i, item in
                    Button {
                        if let url = URL(string: item.link) {
                            Haptics.tap()
                            safari = IdentifiedURL(url: url)
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.source)
                                    .font(Typo.bold(13))
                                    .foregroundColor(Ink.primary)
                                Text(item.title)
                                    .font(Typo.regular(15))
                                    .foregroundColor(Ink.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 6) {
                                if let date = item.date {
                                    Text(Day.relative(date))
                                        .font(Typo.medium(12))
                                        .foregroundColor(Ink.secondary)
                                }
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(Ink.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if i < story.sources.count - 1 {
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
}
