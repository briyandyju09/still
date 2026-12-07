import SwiftUI

struct EditionHomeView: View {
    @EnvironmentObject private var store: EditionStore
    @State private var openStory: Story?
    @State private var showSettings = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                EditionMasthead(issue: store.issue, readCount: store.readCount) {
                    showSettings = true
                }
                .padding(.bottom, 6)

                if store.isBuilding {
                    EditionBuildingTile(status: store.status)
                }

                if let error = store.error {
                    ErrorBanner(message: error)
                        .onTapGesture { store.error = nil }
                }

                if let issue = store.issue, !issue.stories.isEmpty {
                    ForEach(Array(issue.stories.enumerated()), id: \.element.id) { index, story in
                        Button {
                            Haptics.tap()
                            openStory = story
                        } label: {
                            EditionStoryCard(story: story, index: index + 1, isLead: index == 0,
                                             isRead: store.isRead(story))
                        }
                        .pressable()
                    }

                    if let note = issue.note {
                        Text(note)
                            .font(Typo.regular(13))
                            .foregroundColor(Ink.secondary)
                            .padding(.horizontal, 4)
                    }

                    EditionEndCard(issue: issue)
                        .padding(.top, 6)
                } else if !store.isBuilding {
                    VStack(spacing: 4) {
                        EmptyState(title: "No edition yet",
                                   message: "Today's stories will appear here once the sources are read.",
                                   systemImage: "newspaper")
                        PillButton(title: "Try again", systemImage: "arrow.clockwise") {
                            store.rebuild()
                        }
                    }
                    .tile()
                }
            }
            .padding(.horizontal, Metric.gutter)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .pageBackground()
        .sheet(item: $openStory) { story in
            EditionStoryView(storyID: story.id)
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            EditionSettingsView()
                .environmentObject(store)
        }
    }
}

// MARK: - Masthead

struct EditionMasthead: View {
    let issue: EditionIssue?
    let readCount: Int
    var onSettings: () -> Void

    private var editionDay: Date { EditionEngine.editionDate(issue?.createdAt ?? Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("EDITION")
                        .font(Typo.condensed(64))
                        .foregroundColor(Ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(Day.format(editionDay, "EEEEdMMMM"))
                        .font(Typo.semibold(16))
                        .foregroundColor(Ink.primary)
                }
                Spacer()
                CircleIconButton(systemImage: "gearshape", size: 38, filled: false, action: onSettings)
                    .padding(.top, 10)
            }

            if let issue {
                HStack(spacing: 6) {
                    Text("No. \(issue.number)")
                    Text("·")
                    Text("\(issue.stories.count) stories")
                    Text("·")
                    Text("~\(issue.readMinutes) min read")
                }
                .font(Typo.medium(13))
                .foregroundColor(Ink.secondary)

                if !issue.stories.isEmpty {
                    EditionProgress(total: issue.stories.count, read: readCount)
                }
            }

            Rectangle()
                .fill(Ink.primary)
                .frame(height: 2)
                .padding(.top, 2)
        }
    }
}

/// One segment per story, filled as stories are read — a finite list, made visible.
struct EditionProgress: View {
    let total: Int
    let read: Int

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<max(total, 1), id: \.self) { i in
                    Capsule()
                        .fill(i < read ? Ink.primary : Ink.tertiary)
                        .frame(height: 4)
                }
            }
            Text("\(min(read, total)) of \(total)")
                .font(Typo.semibold(12))
                .foregroundColor(Ink.secondary)
                .fixedSize()
        }
        .animation(.easeOut(duration: 0.25), value: read)
    }
}

// MARK: - Cards

struct EditionStoryCard: View {
    let story: Story
    let index: Int
    let isLead: Bool
    let isRead: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isLead, let url = story.imageURL.flatMap({ URL(string: $0) }) {
                EditionHeroImage(url: url, height: 190)
            }

            HStack(spacing: 8) {
                Text(String(format: "%02d", index))
                    .font(Typo.condensed(16))
                    .foregroundColor(Ink.primary)
                Text(story.topic.label)
                    .font(Typo.bold(11))
                    .tracking(1.4)
                    .foregroundColor(Ink.secondary)
                Spacer()
                if isRead {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(Ink.secondary)
                }
            }

            Text(story.headline)
                .font(Typo.display(isLead ? 28 : 22))
                .foregroundColor(isRead ? Ink.secondary : Ink.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if !story.summary.isEmpty {
                Text(story.summary)
                    .font(Typo.regular(15))
                    .foregroundColor(Ink.secondary)
                    .lineLimit(isLead ? 3 : 2)
                    .multilineTextAlignment(.leading)
            }

            EditionSourcesRow(story: story)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile(padding: 18)
    }
}

struct EditionSourcesRow: View {
    let story: Story

    var body: some View {
        let names = story.sourceNames
        HStack(spacing: 8) {
            Text(names.count == 1 ? "1 source" : "\(names.count) sources")
                .font(Typo.bold(12))
                .foregroundColor(Ink.primary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(Ink.fill))
            Text(names.prefix(3).joined(separator: " · "))
                .font(Typo.medium(12))
                .foregroundColor(Ink.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let date = story.latestDate {
                Text(Day.relative(date))
                    .font(Typo.medium(12))
                    .foregroundColor(Ink.secondary)
                    .fixedSize()
            }
        }
    }
}

struct EditionHeroImage: View {
    let url: URL
    let height: CGFloat

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFill()
                    .grayscale(1)
                    .contrast(1.08)
            } else {
                Rectangle()
                    .fill(Ink.fill)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(Ink.tertiary)
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - States

struct EditionBuildingTile: View {
    let status: String?

    var body: some View {
        HStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: Ink.primary))
            VStack(alignment: .leading, spacing: 2) {
                Text("Preparing today's edition")
                    .font(Typo.bold(16))
                    .foregroundColor(Ink.primary)
                Text(status ?? "One moment…")
                    .font(Typo.regular(14))
                    .foregroundColor(Ink.secondary)
            }
            Spacer()
        }
        .tile()
    }
}

struct EditionEndCard: View {
    let issue: EditionIssue

    private var nextLine: String {
        let next = EditionEngine.nextRollover()
        let when = Calendar.current.isDateInToday(next) ? "today" : "tomorrow"
        return "Next edition \(when) at \(Day.format(next, "jmm"))."
    }

    private var sourceCount: Int {
        Set(issue.stories.flatMap { $0.sources.map(\.source) }).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(Ink.inverse)
                .padding(.bottom, 4)
            Text("That's today.")
                .font(Typo.display(30))
                .foregroundColor(Ink.inverse)
            Text(nextLine)
                .font(Typo.medium(16))
                .foregroundColor(Ink.inverse.opacity(0.75))
            Text(issue.usedAI
                 ? "Edition No. \(issue.number) · \(sourceCount) outlets, summarised with Hack Club AI."
                 : "Edition No. \(issue.number) · offline digest from \(sourceCount) outlets.")
                .font(Typo.regular(13))
                .foregroundColor(Ink.inverse.opacity(0.55))
                .padding(.top, 6)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Metric.radius, style: .continuous)
                .fill(Ink.primary)
        )
    }
}
