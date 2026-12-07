import Foundation
import SwiftUI

@MainActor
final class EditionStore: ObservableObject {
    @Published private(set) var issue: EditionIssue?
    @Published private(set) var isBuilding = false
    @Published private(set) var status: String?
    @Published var error: String?
    @Published private(set) var settings: EditionSettings
    @Published private(set) var simplifying: Set<String> = []

    init() {
        issue = EditionEngine.issueFile.load()
        settings = EditionEngine.settingsFile.load() ?? EditionSettings()
    }

    // MARK: Lifecycle

    /// Called on launch and whenever the app becomes active.
    func refreshIfNeeded() {
        // The background task may have written a newer issue.
        if let onDisk = EditionEngine.issueFile.load(), onDisk.createdAt > (issue?.createdAt ?? .distantPast) {
            issue = onDisk
        }
        guard EditionEngine.needsNewIssue(issue), !isBuilding else { return }
        Task { await build() }
    }

    func build() async {
        guard !isBuilding else { return }
        isBuilding = true
        error = nil
        defer {
            isBuilding = false
            status = nil
        }

        let feeds = settings.activeFeeds
        guard !feeds.isEmpty else {
            error = "Every topic is switched off. Turn one on in Settings."
            return
        }
        status = "Reading \(feeds.count) sources…"
        let fetched = await EditionFetcher.fetchAll(feeds)
        guard !fetched.items.isEmpty else {
            error = issue == nil
                ? "Couldn't reach any news sources. Check your connection and try again."
                : "Couldn't reach the news sources, so this is your last edition."
            return
        }
        status = AIClient.hackClub() == nil
            ? "Sorting \(fetched.items.count) headlines…"
            : "Editing \(fetched.items.count) headlines…"
        let newIssue = await EditionEngine.makeIssue(items: fetched.items, settings: settings)
        guard !newIssue.stories.isEmpty else {
            error = newIssue.note ?? "No stories today."
            return
        }
        withAnimation(.easeOut(duration: 0.3)) { issue = newIssue }
        EditionEngine.issueFile.save(newIssue)
        Haptics.success()
    }

    // MARK: Reading

    var readCount: Int {
        guard let issue else { return 0 }
        let ids = Set(issue.stories.map(\.id))
        return Set(issue.readIDs).intersection(ids).count
    }

    func isRead(_ story: Story) -> Bool { issue?.readIDs.contains(story.id) ?? false }

    func markRead(_ story: Story) {
        guard var current = issue, !current.readIDs.contains(story.id) else { return }
        current.readIDs.append(story.id)
        issue = current
        EditionEngine.issueFile.save(current)
    }

    func story(id: String) -> Story? { issue?.stories.first { $0.id == id } }

    // MARK: Simplify

    func simplify(_ storyID: String) async {
        guard let story = self.story(id: storyID), story.simplified == nil, !simplifying.contains(storyID) else { return }
        guard let client = AIClient.hackClub() else {
            error = AIError.noKey.errorDescription
            return
        }
        simplifying.insert(storyID)
        defer { simplifying.remove(storyID) }

        let facts = ([story.summary] + story.bullets + [story.whyItMatters])
            .filter { !$0.isEmpty }.joined(separator: "\n")
        let titles = story.sources.prefix(5).map { "- \($0.source): \($0.title)" }.joined(separator: "\n")
        let prompt = """
        Explain this news story to a curious 15-year-old in about 90 words. Plain words, short sentences, \
        define any jargon in passing, no hype, no emoji, no headings. Only use the facts given.

        Headline: \(story.headline)
        Facts:
        \(facts)
        Coverage:
        \(titles)
        """
        do {
            let text = try await client.complete(model: AIClient.fastModel, messages: [.user(prompt)],
                                                 maxTokens: 400, temperature: 0.4)
            update(storyID) { $0.simplified = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func update(_ storyID: String, _ change: (inout Story) -> Void) {
        guard var current = issue, let i = current.stories.firstIndex(where: { $0.id == storyID }) else { return }
        change(&current.stories[i])
        issue = current
        EditionEngine.issueFile.save(current)
    }

    // MARK: Settings

    func setTopic(_ topic: EditionTopic, enabled: Bool) {
        var s = settings
        s.disabledTopics.removeAll { $0 == topic.rawValue }
        if !enabled { s.disabledTopics.append(topic.rawValue) }
        settings = s
        EditionEngine.settingsFile.save(s)
    }

    func setFeed(_ feed: EditionFeed, enabled: Bool) {
        var s = settings
        s.disabledFeeds.removeAll { $0 == feed.id }
        if !enabled { s.disabledFeeds.append(feed.id) }
        settings = s
        EditionEngine.settingsFile.save(s)
    }

    func rebuild() {
        Task { await build() }
    }
}
