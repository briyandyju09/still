import Foundation

// MARK: - Topics & feeds

enum EditionTopic: String, Codable, CaseIterable, Identifiable, Hashable {
    case tech, hardware, world

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tech: return "Tech & AI"
        case .hardware: return "Hardware & makers"
        case .world: return "World · UAE · India"
        }
    }

    /// Small-caps style label shown above headlines.
    var label: String {
        switch self {
        case .tech: return "TECH & AI"
        case .hardware: return "HARDWARE"
        case .world: return "WORLD"
        }
    }

    /// Default share of a 10-story edition.
    var baseQuota: Int {
        switch self {
        case .tech: return 4
        case .hardware: return 3
        case .world: return 3
        }
    }

    static func parse(_ raw: String) -> EditionTopic {
        let s = raw.lowercased()
        if s.hasPrefix("hard") || s.contains("maker") || s.contains("electron") { return .hardware }
        if s.contains("tech") || s == "ai" || s.hasPrefix("ai ") || s.hasPrefix("ai&") { return .tech }
        return .world
    }
}

struct EditionFeed: Identifiable, Hashable {
    let name: String
    let url: URL
    let topic: EditionTopic
    var id: String { url.absoluteString }

    init(_ name: String, _ url: String, _ topic: EditionTopic) {
        self.name = name
        self.url = URL(string: url)!
        self.topic = topic
    }

    /// Hacker News descriptions are just "Article URL / Comments URL" boilerplate.
    var hasUsefulSummaries: Bool { !url.absoluteString.contains("hnrss.org") }

    static let all: [EditionFeed] = [
        // Tech & AI
        EditionFeed("The Verge", "https://www.theverge.com/rss/index.xml", .tech),
        EditionFeed("Ars Technica", "https://feeds.arstechnica.com/arstechnica/index", .tech),
        EditionFeed("TechCrunch AI", "https://techcrunch.com/category/artificial-intelligence/feed/", .tech),
        EditionFeed("Hacker News", "https://hnrss.org/frontpage?points=250", .tech),
        EditionFeed("MIT Tech Review", "https://www.technologyreview.com/feed/", .tech),
        EditionFeed("BBC Technology", "https://feeds.bbci.co.uk/news/technology/rss.xml", .tech),
        // Hardware & makers
        EditionFeed("Hackaday", "https://hackaday.com/blog/feed/", .hardware),
        EditionFeed("CNX Software", "https://www.cnx-software.com/feed/", .hardware),
        EditionFeed("Adafruit", "https://blog.adafruit.com/feed/", .hardware),
        EditionFeed("Raspberry Pi", "https://www.raspberrypi.com/news/feed/", .hardware),
        EditionFeed("Hackster", "https://www.hackster.io/news.atom", .hardware),
        EditionFeed("Tom's Hardware", "https://www.tomshardware.com/feeds/all", .hardware),
        // World, UAE, India
        EditionFeed("BBC World", "https://feeds.bbci.co.uk/news/world/rss.xml", .world),
        EditionFeed("Al Jazeera", "https://www.aljazeera.com/xml/rss/all.xml", .world),
        EditionFeed("The Guardian", "https://www.theguardian.com/world/rss", .world),
        EditionFeed("The National", "https://www.thenationalnews.com/arc/outboundfeeds/rss/?outputType=xml", .world),
        EditionFeed("Gulf News", "https://gulfnews.com/feed", .world),
        EditionFeed("Khaleej Times", "https://www.khaleejtimes.com/stories.rss", .world),
        EditionFeed("The Hindu", "https://www.thehindu.com/news/national/feeder/default.rss", .world),
        EditionFeed("Indian Express", "https://indianexpress.com/section/india/feed/", .world),
        EditionFeed("NDTV", "https://feeds.feedburner.com/ndtvnews-top-stories", .world),
        EditionFeed("BBC India", "https://feeds.bbci.co.uk/news/world/asia/india/rss.xml", .world),
        EditionFeed("BBC Middle East", "https://feeds.bbci.co.uk/news/world/middle_east/rss.xml", .world),
    ]
}

// MARK: - Items & stories

struct FeedItem: Codable, Hashable, Identifiable {
    var title: String
    var link: String
    var summary: String
    var source: String
    var topic: EditionTopic
    var date: Date?
    var imageURL: String?

    var id: String { link }

    enum CodingKeys: String, CodingKey { case title, link, summary, source, topic, date, imageURL }

    init(title: String, link: String, summary: String, source: String, topic: EditionTopic, date: Date?, imageURL: String?) {
        self.title = title
        self.link = link
        self.summary = summary
        self.source = source
        self.topic = topic
        self.date = date
        self.imageURL = imageURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.v(.title, "")
        link = c.v(.link, "")
        summary = c.v(.summary, "")
        source = c.v(.source, "")
        topic = c.v(.topic, EditionTopic.world)
        date = try? c.decodeIfPresent(Date.self, forKey: .date)
        imageURL = try? c.decodeIfPresent(String.self, forKey: .imageURL)
    }
}

struct Story: Codable, Identifiable, Hashable {
    var id: String
    var topic: EditionTopic
    var headline: String
    var summary: String
    var bullets: [String]
    var whyItMatters: String
    var sources: [FeedItem]
    var imageURL: String?
    var simplified: String?

    enum CodingKeys: String, CodingKey {
        case id, topic, headline, summary, bullets, whyItMatters, sources, imageURL, simplified
    }

    init(id: String = UUID().uuidString, topic: EditionTopic, headline: String, summary: String,
         bullets: [String], whyItMatters: String, sources: [FeedItem], imageURL: String?, simplified: String? = nil) {
        self.id = id
        self.topic = topic
        self.headline = headline
        self.summary = summary
        self.bullets = bullets
        self.whyItMatters = whyItMatters
        self.sources = sources
        self.imageURL = imageURL
        self.simplified = simplified
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID().uuidString)
        topic = c.v(.topic, EditionTopic.world)
        headline = c.v(.headline, "")
        summary = c.v(.summary, "")
        bullets = c.v(.bullets, [String]())
        whyItMatters = c.v(.whyItMatters, "")
        sources = c.v(.sources, [FeedItem]())
        imageURL = try? c.decodeIfPresent(String.self, forKey: .imageURL)
        simplified = try? c.decodeIfPresent(String.self, forKey: .simplified)
    }

    /// Distinct outlets covering the story, in order.
    var sourceNames: [String] {
        var seen = Set<String>()
        return sources.map(\.source).filter { seen.insert($0).inserted }
    }

    var latestDate: Date? { sources.compactMap(\.date).max() }

    var wordCount: Int {
        let text = ([headline, summary, whyItMatters] + bullets).joined(separator: " ")
        return text.split(whereSeparator: { $0.isWhitespace }).count
    }
}

struct EditionIssue: Codable {
    var number: Int
    var dayKey: String
    var createdAt: Date
    var stories: [Story]
    var usedAI: Bool
    var note: String?
    var readIDs: [String]

    enum CodingKeys: String, CodingKey { case number, dayKey, createdAt, stories, usedAI, note, readIDs }

    init(number: Int, dayKey: String, createdAt: Date, stories: [Story], usedAI: Bool, note: String?, readIDs: [String] = []) {
        self.number = number
        self.dayKey = dayKey
        self.createdAt = createdAt
        self.stories = stories
        self.usedAI = usedAI
        self.note = note
        self.readIDs = readIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        number = c.v(.number, 1)
        dayKey = c.v(.dayKey, "")
        createdAt = c.v(.createdAt, Date.distantPast)
        stories = c.v(.stories, [Story]())
        usedAI = c.v(.usedAI, false)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        readIDs = c.v(.readIDs, [String]())
    }

    var readMinutes: Int {
        max(1, Int((Double(stories.reduce(0) { $0 + $1.wordCount }) / 200).rounded()))
    }
}

struct EditionSettings: Codable, Equatable {
    var disabledTopics: [String]
    var disabledFeeds: [String]

    init(disabledTopics: [String] = [], disabledFeeds: [String] = []) {
        self.disabledTopics = disabledTopics
        self.disabledFeeds = disabledFeeds
    }

    enum CodingKeys: String, CodingKey { case disabledTopics, disabledFeeds }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        disabledTopics = c.v(.disabledTopics, [String]())
        disabledFeeds = c.v(.disabledFeeds, [String]())
    }

    func isEnabled(_ topic: EditionTopic) -> Bool { !disabledTopics.contains(topic.rawValue) }
    func isEnabled(_ feed: EditionFeed) -> Bool { isEnabled(feed.topic) && !disabledFeeds.contains(feed.id) }

    var enabledTopics: [EditionTopic] { EditionTopic.allCases.filter { isEnabled($0) } }
    var activeFeeds: [EditionFeed] { EditionFeed.all.filter { isEnabled($0) } }

    /// Stories per topic for a 10-story edition, redistributing disabled topics' share.
    var quotas: [EditionTopic: Int] {
        let topics = enabledTopics
        guard !topics.isEmpty else { return [:] }
        if topics.count == EditionTopic.allCases.count {
            return Dictionary(uniqueKeysWithValues: topics.map { ($0, $0.baseQuota) })
        }
        let total = 10
        var out: [EditionTopic: Int] = [:]
        for (i, t) in topics.enumerated() {
            out[t] = total / topics.count + (i < total % topics.count ? 1 : 0)
        }
        return out
    }
}
