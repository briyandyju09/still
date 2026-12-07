import Foundation
import BackgroundTasks

// MARK: - Fetching

enum EditionFetcher {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 15_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Mobile/15E148 Safari/604.1"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 20
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept": "application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.8, */*;q=0.5"
        ]
        return URLSession(configuration: cfg)
    }()

    /// Fetches every feed in parallel. Failures are counted, never thrown.
    static func fetchAll(_ feeds: [EditionFeed]) async -> (items: [FeedItem], failed: Int) {
        await withTaskGroup(of: [FeedItem]?.self) { group in
            for feed in feeds {
                group.addTask { await fetch(feed) }
            }
            var all: [FeedItem] = []
            var failed = 0
            for await result in group {
                if let result { all.append(contentsOf: result) } else { failed += 1 }
            }
            return (dedupe(all), failed)
        }
    }

    static func fetch(_ feed: EditionFeed, perFeed: Int = 15, window: TimeInterval = 30 * 3600) async -> [FeedItem]? {
        var req = URLRequest(url: feed.url)
        req.timeoutInterval = 15
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: req)
        } catch {
            return nil
        }
        guard let http = result.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }

        let raws = EditionRSSParser.parse(result.0, limit: 60)
        var items: [FeedItem] = raws.compactMap { raw in
            let title = EditionText.clean(raw.title, maxLength: 200)
            let link = raw.link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, link.hasPrefix("http") else { return nil }
            let body = raw.summary.isEmpty ? raw.content : raw.summary
            let summary = feed.hasUsefulSummaries ? EditionText.clean(body) : ""
            let image = raw.image ?? EditionText.firstImage(in: raw.content) ?? EditionText.firstImage(in: raw.summary)
            return FeedItem(title: title, link: link, summary: summary, source: feed.name, topic: feed.topic,
                            date: EditionDates.parse(raw.date), imageURL: image)
        }
        items.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        let cutoff = Date().addingTimeInterval(-window)
        let recent = items.filter { ($0.date ?? Date()) >= cutoff }
        return Array((recent.isEmpty ? Array(items.prefix(5)) : recent).prefix(perFeed))
    }

    private static func dedupe(_ items: [FeedItem]) -> [FeedItem] {
        var seenLinks = Set<String>()
        var seenTitles = Set<String>()
        var out: [FeedItem] = []
        for item in items {
            let link = item.link.lowercased()
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
                .replacingOccurrences(of: "www.", with: "")
            let title = item.title.lowercased().filter { $0.isLetter || $0.isNumber }
            guard !seenLinks.contains(link), !seenTitles.contains(title) else { continue }
            seenLinks.insert(link)
            seenTitles.insert(title)
            out.append(item)
        }
        return out
    }
}

// MARK: - Composing

enum EditionComposer {
    /// Builds the day's stories. Tries Hack Club AI first, falls back to an offline digest.
    /// Returns the stories, whether AI was used, and an explanatory note when it wasn't.
    static func compose(items: [FeedItem], settings: EditionSettings) async -> (stories: [Story], usedAI: Bool, note: String?) {
        let quotas = settings.quotas
        let pool = items.filter { quotas[$0.topic] != nil }
        guard !pool.isEmpty else { return ([], false, "No stories from your enabled topics today.") }

        guard let client = AIClient.hackClub() else {
            return (heuristic(pool, quotas: quotas), false, "Offline digest: add a Hack Club AI key in Settings for summarised stories.")
        }
        do {
            let stories = try await withAI(client, pool: pool, quotas: quotas)
            if stories.count >= 3 { return (stories, true, nil) }
            return (heuristic(pool, quotas: quotas), false, "Offline digest: the AI returned too few stories.")
        } catch {
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return (heuristic(pool, quotas: quotas), false, "Offline digest: \(reason)")
        }
    }

    // MARK: AI

    private struct DTOStory: Decodable {
        var topic: String
        var headline: String
        var summary: String
        var bullets: [String]
        var whyItMatters: String
        var itemIds: [Int]

        enum CodingKeys: String, CodingKey { case topic, headline, summary, bullets, whyItMatters, itemIds }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            topic = c.v(.topic, "")
            headline = c.v(.headline, "")
            summary = c.v(.summary, "")
            bullets = c.v(.bullets, [String]())
            whyItMatters = c.v(.whyItMatters, "")
            if let ints = try? c.decode([Int].self, forKey: .itemIds) {
                itemIds = ints
            } else if let strings = try? c.decode([String].self, forKey: .itemIds) {
                itemIds = strings.compactMap { Int($0.filter(\.isNumber)) }
            } else {
                itemIds = []
            }
        }
    }

    private struct DTOEdition: Decodable {
        var stories: [DTOStory]
        enum CodingKeys: String, CodingKey { case stories }
        init(from decoder: Decoder) throws {
            if let c = try? decoder.container(keyedBy: CodingKeys.self),
               let s = try? c.decode([DTOStory].self, forKey: .stories) {
                stories = s
                return
            }
            stories = try decoder.singleValueContainer().decode([DTOStory].self)
        }
    }

    private static func withAI(_ client: AIClient, pool: [FeedItem], quotas: [EditionTopic: Int]) async throws -> [Story] {
        // Keep the prompt compact: at most ~12 newest per source, ~280 total.
        var perSource: [String: Int] = [:]
        var list: [FeedItem] = []
        for item in pool.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
            let n = perSource[item.source, default: 0]
            guard n < 12 else { continue }
            perSource[item.source] = n + 1
            list.append(item)
            if list.count >= 280 { break }
        }

        let lines = list.enumerated().map { i, item -> String in
            let blurb = item.summary.isEmpty ? "" : " — " + String(item.summary.prefix(110))
            return "\(i) [\(item.topic.rawValue)] \(item.source): \(item.title)\(blurb)"
        }.joined(separator: "\n")

        let quotaText = EditionTopic.allCases.compactMap { t -> String? in
            guard let q = quotas[t] else { return nil }
            return "\(q) × \(t.rawValue) (\(t.title))"
        }.joined(separator: ", ")
        let total = quotas.values.reduce(0, +)

        let system = """
        You are the editor of Edition, a calm once-a-day news digest for a high-school student in Dubai \
        who builds electronics and software. They follow tech & AI, hardware/maker news (electronics, \
        microcontrollers, single-board computers, 3D printing), and world news with emphasis on the UAE and India.
        Rules:
        - Pick the \(total) most important, genuinely newsworthy stories: \(quotaText).
        - Cluster items that report the same event; prefer stories covered by several sources.
        - Neutral, factual tone. No clickbait, no hype, no celebrity gossip, no sport results, no deals/coupons, no listicles.
        - headline: ≤ 12 words, plain and specific. summary: exactly 2 sentences. bullets: 3 short concrete facts.
        - whyItMatters: 1 sentence on the real-world consequence.
        - itemIds: the numbers of every listed item that covers the story (at least one).
        - Order stories by importance across all topics.
        Respond with JSON only: {"stories":[{"topic":"tech|hardware|world","headline":"","summary":"","bullets":["","",""],"whyItMatters":"","itemIds":[0]}]}
        """
        let user = "Today's items (number [topic] source: title — blurb):\n" + lines

        let dto = try await client.completeJSON(DTOEdition.self, model: AIClient.smartModel,
                                                messages: [.system(system), .user(user)],
                                                maxTokens: 6000, temperature: 0.2)

        var used = Set<Int>()
        var stories: [Story] = []
        for s in dto.stories {
            let ids = s.itemIds.filter { $0 >= 0 && $0 < list.count && !used.contains($0) }
            guard !ids.isEmpty, !s.headline.isEmpty else { continue }
            ids.forEach { used.insert($0) }
            let sources = ids.map { list[$0] }
            let topic = s.topic.isEmpty ? sources[0].topic : EditionTopic.parse(s.topic)
            stories.append(Story(topic: topic,
                                 headline: s.headline.trimmingCharacters(in: .whitespacesAndNewlines),
                                 summary: s.summary.isEmpty ? sources[0].summary : s.summary,
                                 bullets: Array(s.bullets.filter { !$0.isEmpty }.prefix(4)),
                                 whyItMatters: s.whyItMatters,
                                 sources: Array(sources.prefix(8)),
                                 imageURL: sources.compactMap(\.imageURL).first))
        }
        return Array(stories.prefix(max(total, 10) + 2))
    }

    // MARK: Offline digest

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "that", "this", "from", "into", "over", "after", "about", "what", "will",
        "says", "said", "new", "its", "his", "her", "their", "are", "was", "were", "has", "have", "how", "why",
        "who", "can", "you", "your", "out", "now", "more", "than", "amid", "off", "but", "not", "all", "one",
        "two", "first", "last", "year", "week", "day", "today", "live", "update", "updates", "news", "report"
    ]

    private static func tokens(_ title: String) -> Set<String> {
        let words = title.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !stopwords.contains($0) }
        return Set(words)
    }

    static func heuristic(_ pool: [FeedItem], quotas: [EditionTopic: Int]) -> [Story] {
        struct Cluster { var tokens: Set<String>; var items: [FeedItem] }
        var picked: [(Story, Double)] = []
        let now = Date()

        for (topic, quota) in quotas {
            var clusters: [Cluster] = []
            let items = pool.filter { $0.topic == topic }
                .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            for item in items {
                let t = tokens(item.title)
                var best = -1
                var bestScore = 0.0
                for (i, c) in clusters.enumerated() {
                    let inter = Double(t.intersection(c.tokens).count)
                    let union = Double(t.union(c.tokens).count)
                    let j = union > 0 ? inter / union : 0
                    if j > bestScore { bestScore = j; best = i }
                }
                if best >= 0, bestScore >= 0.28 {
                    clusters[best].items.append(item)
                    clusters[best].tokens.formUnion(t)
                } else {
                    clusters.append(Cluster(tokens: t, items: [item]))
                }
            }
            let scored = clusters.map { c -> (Cluster, Double) in
                let sources = Set(c.items.map(\.source)).count
                let newest = c.items.compactMap(\.date).max() ?? now.addingTimeInterval(-30 * 3600)
                let hours = max(0, now.timeIntervalSince(newest) / 3600)
                return (c, Double(sources) * 3 - hours / 8)
            }.sorted { $0.1 > $1.1 }

            for (c, score) in scored.prefix(quota) {
                let lead = c.items.first(where: { !$0.summary.isEmpty }) ?? c.items[0]
                var seen = Set<String>([lead.source])
                let others = c.items.filter { seen.insert($0.source).inserted }.map(\.title)
                let story = Story(topic: topic,
                                  headline: lead.title,
                                  summary: EditionText.sentences(lead.summary, max: 2),
                                  bullets: Array(others.prefix(3)),
                                  whyItMatters: "",
                                  sources: Array(c.items.prefix(8)),
                                  imageURL: c.items.compactMap(\.imageURL).first)
                picked.append((story, score))
            }
        }
        return picked.sorted { $0.1 > $1.1 }.map { $0.0 }
    }
}

// MARK: - Issue lifecycle (shared by the app and the background task)

enum EditionEngine {
    static let issueFile = JSONFile<EditionIssue>("edition-issue.json")
    static let settingsFile = JSONFile<EditionSettings>("edition-settings.json")

    /// Editions roll over at 05:00 local time.
    static let rolloverHour = 5

    static func editionDate(_ now: Date = Date()) -> Date {
        now.addingTimeInterval(-Double(rolloverHour) * 3600)
    }

    static func editionDayKey(_ now: Date = Date()) -> String {
        Day.key(editionDate(now))
    }

    static func issueNumber(_ now: Date = Date()) -> Int {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? Date(timeIntervalSince1970: 1_767_225_600)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: editionDate(now))).day ?? 0
        return max(1, days + 1)
    }

    static func needsNewIssue(_ issue: EditionIssue?, now: Date = Date()) -> Bool {
        guard let issue else { return true }
        return issue.dayKey != editionDayKey(now) || issue.stories.isEmpty
    }

    /// Next 05:00, used for the end card and background scheduling.
    static func nextRollover(after now: Date = Date()) -> Date {
        let cal = Calendar.current
        let today = cal.date(bySettingHour: rolloverHour, minute: 0, second: 0, of: now) ?? now
        return today > now ? today : (cal.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86400))
    }

    static func makeIssue(items: [FeedItem], settings: EditionSettings, now: Date = Date()) async -> EditionIssue {
        let composed = await EditionComposer.compose(items: items, settings: settings)
        return EditionIssue(number: issueNumber(now), dayKey: editionDayKey(now), createdAt: now,
                            stories: composed.stories, usedAI: composed.usedAI, note: composed.note)
    }

    /// Background path: build and save today's edition if it doesn't exist yet.
    static func prepareIfNeeded() async -> Bool {
        guard needsNewIssue(issueFile.load()) else { return true }
        let settings = settingsFile.load() ?? EditionSettings()
        let fetched = await EditionFetcher.fetchAll(settings.activeFeeds)
        guard !fetched.items.isEmpty, !Task.isCancelled else { return false }
        let issue = await makeIssue(items: fetched.items, settings: settings)
        guard !Task.isCancelled, !issue.stories.isEmpty else { return false }
        issueFile.save(issue)
        return true
    }
}

// MARK: - Background refresh

enum EditionBackground {
    static let identifier = "xyz.briyan.edition.prepare"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            schedule()
            let work = Task {
                let ok = await EditionEngine.prepareIfNeeded()
                task.setTaskCompleted(success: ok)
            }
            task.expirationHandler = {
                work.cancel()
            }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = EditionEngine.nextRollover()
        try? BGTaskScheduler.shared.submit(request)
    }
}
