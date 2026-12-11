import SwiftUI
import UIKit

struct EmojiGroup: Identifiable {
    let title: String
    let names: [String]
    var id: String { title }
}

/// What a `:shortcode:` turns into.
enum EmojiValue: Equatable {
    case glyph(String)
    case image(URL)
}

/// People and emoji, kept apart from `RelayStore` so that a name or emoji arriving
/// redraws only the views that show names and emoji, and only once per batch.
@MainActor
final class Directory: ObservableObject {
    static let shared = Directory()

    /// Bumped (coalesced) whenever users or emoji change. Views read through the methods below.
    @Published private(set) var version = 0

    var api: SlackAPI? {
        didSet { if api != nil { refreshCustomEmojiIfStale() } }
    }

    private(set) var users: [String: CachedUser]
    private var queued: Set<String> = []
    private var inflight: Set<String> = []
    private var flushScheduled = false
    private var bumpScheduled = false
    private var saveScheduled = false
    private var refreshedThisSession: Set<String> = []
    private let usersFile = JSONFile<[String: CachedUser]>("relay-users.json")

    private var standard: [String: String] = [:]
    private var custom: [String: String] = [:]
    private(set) var pickerGroups: [EmojiGroup] = []
    private(set) var customNames: [String] = []
    private var emojiLoading: Set<String> = []
    private let emojiFile = JSONFile<CustomEmojiCache>("relay-emoji.json")

    private struct CustomEmojiCache: Codable {
        var fetchedAt: Double
        var emoji: [String: String]
    }

    private struct BundledEmoji: Decodable {
        let map: [String: String]
        let picker: [[PickerEntry]]
        enum PickerEntry: Decodable {
            case title(String), names([String])
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .title(s) } else { self = .names(try c.decode([String].self)) }
            }
        }
    }

    private init() {
        users = usersFile.load() ?? [:]
        loadEmoji()
    }

    func reset() {
        users = [:]
        custom = [:]
        customFetchedAt = 0
        customNames = []
        usersFile.save([:])
        emojiFile.save(CustomEmojiCache(fetchedAt: 0, emoji: [:]))
        bump()
    }

    // MARK: - Users

    func user(_ id: String?) -> CachedUser? {
        guard let id, !id.isEmpty else { return nil }
        if let u = users[id] {
            if u.fetchedAt == 0 || Date().timeIntervalSince1970 - u.fetchedAt > 3 * 86400 { refreshUser(id) }
            return u
        }
        enqueue(id)
        return nil
    }

    /// Best display name; queues a lookup the first time.
    func name(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "someone" }
        return user(id)?.name ?? "…"
    }

    func avatar(_ id: String?) -> URL? {
        user(id)?.avatar.flatMap(URL.init(string:))
    }

    /// Seed names and avatars from the profiles Slack embeds in history, saving users.info calls.
    func absorb(_ messages: [SlackMessage]) {
        var changed = false
        for m in messages {
            guard let id = m.user, let p = m.profile else { continue }
            if let existing = users[id], existing.fetchedAt > 0 { continue }
            var u = users[id] ?? CachedUser(id: id, name: p.bestName, handle: p.name, isBot: false)
            let name = p.bestName.isEmpty ? u.name : p.bestName
            if u.name != name || u.avatar != p.image {
                u.name = name
                u.handle = p.name.isEmpty ? u.handle : p.name
                u.realName = p.realName
                u.avatar = p.image ?? u.avatar
                users[id] = u
                changed = true
            }
            queued.remove(id)
        }
        if changed { bump(); scheduleSave() }
    }

    private func refreshUser(_ id: String) {
        guard !refreshedThisSession.contains(id) else { return }
        refreshedThisSession.insert(id)
        enqueue(id)
    }

    private func enqueue(_ id: String) {
        guard api != nil, !inflight.contains(id), queued.insert(id).inserted else { return }
        guard !flushScheduled else { return }
        flushScheduled = true
        // Collect every name a screen asks for in one layout pass, then fetch together.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.flush() }
    }

    private func flush() {
        flushScheduled = false
        guard let api else { return }
        let ids = Array(queued.prefix(40))
        queued.subtract(ids)
        inflight.formUnion(ids)
        Task {
            let fetched: [CachedUser] = await withTaskGroup(of: CachedUser?.self) { group in
                for id in ids { group.addTask { (try? await api.user(id)).map { CachedUser($0) } } }
                var out: [CachedUser] = []
                for await u in group { if let u { out.append(u) } }
                return out
            }
            inflight.subtract(ids)
            for u in fetched { users[u.id] = u }
            if !fetched.isEmpty { bump(); scheduleSave() }
            if !queued.isEmpty { flush() }
        }
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            let snapshot = self.users
            let file = self.usersFile
            DispatchQueue.global(qos: .utility).async { file.save(snapshot) }
        }
    }

    private func bump() {
        guard !bumpScheduled else { return }
        bumpScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.bumpScheduled = false
            self?.version &+= 1
        }
    }

    // MARK: - Emoji

    private func loadEmoji() {
        let cacheFile = emojiFile
        Task.detached(priority: .userInitiated) {
            var map: [String: String] = [:]
            var groups: [EmojiGroup] = []
            if let url = Bundle.main.url(forResource: "slack-emoji", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let bundled = try? JSONDecoder().decode(BundledEmoji.self, from: data) {
                map = bundled.map
                for entry in bundled.picker {
                    var title = ""
                    var names: [String] = []
                    for part in entry {
                        switch part {
                        case .title(let t): title = t
                        case .names(let n): names = n
                        }
                    }
                    groups.append(EmojiGroup(title: title, names: names))
                }
            }
            let cached = cacheFile.load()
            let finalMap = map
            let finalGroups = groups
            await MainActor.run {
                self.standard = finalMap
                self.pickerGroups = finalGroups
                if let cached, self.custom.isEmpty {
                    self.customFetchedAt = cached.fetchedAt
                    self.custom = cached.emoji
                    self.customNames = cached.emoji.keys.sorted()
                }
                self.bump()
                self.refreshCustomEmojiIfStale()
            }
        }
    }

    private var customFetching = false
    private var customFetchedAt: Double = 0

    func refreshCustomEmojiIfStale(force: Bool = false) {
        guard let api, !customFetching else { return }
        let age = Date().timeIntervalSince1970 - customFetchedAt
        guard force || custom.isEmpty || age > 86400 else { return }
        customFetching = true
        let file = emojiFile
        Task {
            defer { customFetching = false }
            guard let list = try? await api.emojiList() else { return }
            custom = list
            customFetchedAt = Date().timeIntervalSince1970
            customNames = list.keys.sorted()
            bump()
            DispatchQueue.global(qos: .utility).async {
                file.save(CustomEmojiCache(fetchedAt: Date().timeIntervalSince1970, emoji: list))
            }
        }
    }

    /// `name` may carry a skin tone: "+1::skin-tone-3".
    func resolve(_ raw: String) -> EmojiValue? {
        var name = raw
        var tone: Int? = nil
        if let r = raw.range(of: "::skin-tone-") {
            tone = Int(raw[r.upperBound...])
            name = String(raw[..<r.lowerBound])
        }
        var depth = 0
        while depth < 4 {
            depth += 1
            if let c = custom[name] {
                if c.hasPrefix("alias:") { name = String(c.dropFirst(6)); continue }
                return URL(string: c).map(EmojiValue.image)
            }
            if let g = standard[name] { return .glyph(tone.map { Directory.skin(g, $0) } ?? g) }
            return nil
        }
        return nil
    }

    func isKnownEmoji(_ name: String) -> Bool { resolve(name) != nil }

    /// Bitmap for a custom emoji at `points`, from memory. Starts a load (and a redraw when it
    /// lands) if it isn't there yet.
    func emojiImage(_ url: URL, points: CGFloat) -> UIImage? {
        if let img = ImagePipeline.shared.cached(url, points: points) { return img }
        let key = url.absoluteString + "@\(Int(points))"
        if emojiLoading.insert(key).inserted {
            Task {
                _ = await ImagePipeline.shared.image(url, points: points)
                emojiLoading.remove(key)
                bump()
            }
        }
        return nil
    }

    /// Up to `limit` shortcodes matching `query`, prefix matches first.
    func searchEmoji(_ query: String, limit: Int = 240) -> [String] {
        let q = query.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        guard !q.isEmpty else { return [] }
        var prefix: [String] = []
        var contains: [String] = []
        func scan<Names: Sequence>(_ names: Names) where Names.Element == String {
            for n in names {
                if n.hasPrefix(q) { prefix.append(n) } else if n.contains(q) { contains.append(n) }
            }
        }
        scan(standard.keys.sorted())
        scan(customNames)
        return Array((prefix + contains).prefix(limit))
    }

    private static let tones: [Int: UInt32] = [2: 0x1F3FB, 3: 0x1F3FC, 4: 0x1F3FD, 5: 0x1F3FE, 6: 0x1F3FF]

    static func skin(_ glyph: String, _ tone: Int) -> String {
        guard let mod = tones[tone].flatMap({ Unicode.Scalar($0) }) else { return glyph }
        var scalars = Array(glyph.unicodeScalars.filter { $0.value != 0xFE0F })
        guard !scalars.isEmpty else { return glyph }
        scalars.insert(mod, at: 1)
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return String(out)
    }
}
