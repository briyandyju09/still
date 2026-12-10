import Foundation
import SwiftUI

enum SearchEngine: String, CaseIterable, Identifiable, Codable {
    case duckDuckGo, google, bing

    var id: String { rawValue }
    var title: String {
        switch self {
        case .duckDuckGo: return "DuckDuckGo"
        case .google: return "Google"
        case .bing: return "Bing"
        }
    }

    func url(for query: String) -> URL? {
        var comps: URLComponents
        switch self {
        case .duckDuckGo: comps = URLComponents(string: "https://duckduckgo.com/")!
        case .google: comps = URLComponents(string: "https://www.google.com/search")!
        case .bing: comps = URLComponents(string: "https://www.bing.com/search")!
        }
        comps.queryItems = [URLQueryItem(name: "q", value: query)]
        return comps.url
    }
}

struct Place: Codable, Identifiable, Hashable {
    var id: String { url }
    var title: String
    var url: String
}

/// Host helpers: "one thing" means one site, roughly the registrable domain.
enum Site {
    /// "m.youtube.com" → "youtube.com", "news.bbc.co.uk" → "bbc.co.uk".
    static func root(_ host: String) -> String {
        var labels = host.lowercased().split(separator: ".").map(String.init)
        if labels.first == "www" { labels.removeFirst() }
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        let tld = labels[labels.count - 1]
        let second = labels[labels.count - 2]
        let take = (tld.count == 2 && second.count <= 3) ? 3 : 2
        return labels.suffix(take).joined(separator: ".")
    }

    /// Short label for the address bar.
    static func display(_ url: URL?) -> String {
        guard let host = url?.host?.lowercased() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Cleans what someone typed into a bare domain ("https://www.YouTube.com/x" → "youtube.com").
    static func normalizeDomain(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
}

/// Settings, Places and the blocklist.
final class PaneStore: ObservableObject {
    static let defaultBlocked = ["youtube.com", "instagram.com", "tiktok.com", "twitter.com", "x.com",
                                 "reddit.com", "facebook.com", "netflix.com", "twitch.tv", "9gag.com"]

    @Published var engine: SearchEngine {
        didSet { UserDefaults.standard.set(engine.rawValue, forKey: "pane.engine") }
    }
    @Published var focus: Bool {
        didSet { UserDefaults.standard.set(focus, forKey: "pane.focus") }
    }
    @Published var restoreLast: Bool {
        didSet { UserDefaults.standard.set(restoreLast, forKey: "pane.restoreLast") }
    }
    @Published var zoom: Double {
        didSet { UserDefaults.standard.set(zoom, forKey: "pane.zoom") }
    }
    @Published private(set) var places: [Place]
    @Published private(set) var blocked: [String]

    private let placesFile = JSONFile<[Place]>("pane-places.json")
    private let blockedFile = JSONFile<[String]>("pane-blocked.json")

    init() {
        let d = UserDefaults.standard
        engine = SearchEngine(rawValue: d.string(forKey: "pane.engine") ?? "") ?? .duckDuckGo
        focus = d.object(forKey: "pane.focus") as? Bool ?? true
        restoreLast = d.object(forKey: "pane.restoreLast") as? Bool ?? true
        let z = d.double(forKey: "pane.zoom")
        zoom = z == 0 ? 1 : z
        places = placesFile.load() ?? []
        blocked = blockedFile.load() ?? PaneStore.defaultBlocked
    }

    // MARK: Last page

    var lastURL: URL? {
        get { UserDefaults.standard.url(forKey: "pane.lastURL") }
        set { UserDefaults.standard.set(newValue, forKey: "pane.lastURL") }
    }

    // MARK: Address bar

    /// URL for whatever was typed: a URL if it looks like one, otherwise a search.
    func destination(for input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
           ["http", "https"].contains(scheme), url.host != nil {
            return url
        }
        if !text.contains(" "), text.contains("."), !text.hasSuffix("."),
           let url = URL(string: "https://" + text), let host = url.host, host.contains(".") {
            return url
        }
        if text.lowercased().hasPrefix("localhost"), let url = URL(string: "http://" + text) { return url }
        return engine.url(for: text)
    }

    // MARK: Blocklist

    func isBlocked(_ host: String) -> Bool {
        let h = host.lowercased()
        return blocked.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// Returns false when the input isn't a usable domain or it's already listed.
    @discardableResult
    func block(_ raw: String) -> Bool {
        let d = Site.normalizeDomain(raw)
        guard d.contains("."), !d.contains(" "), !blocked.contains(d) else { return false }
        blocked.append(d)
        blocked.sort()
        blockedFile.save(blocked)
        return true
    }

    func unblock(_ domain: String) {
        blocked.removeAll { $0 == domain }
        blockedFile.save(blocked)
    }

    // MARK: Places

    func hasPlace(_ url: URL?) -> Bool {
        guard let url else { return false }
        return places.contains { $0.url == url.absoluteString }
    }

    func addPlace(title: String, url: URL) {
        guard !hasPlace(url) else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        places.append(Place(title: name.isEmpty ? Site.display(url) : name, url: url.absoluteString))
        placesFile.save(places)
    }

    func removePlace(_ place: Place) {
        places.removeAll { $0.id == place.id }
        placesFile.save(places)
    }
}
