import Foundation

// MARK: - Parser

/// Streaming RSS 2.0 / Atom parser. Only the fields Edition needs; tolerant of junk.
final class EditionRSSParser: NSObject, XMLParserDelegate {
    struct Raw {
        var title = ""
        var link = ""
        var date = ""
        var summary = ""
        var content = ""
        var image: String?
    }

    private(set) var items: [Raw] = []
    private var current: Raw?
    private var text = ""
    private let limit: Int

    private init(limit: Int) { self.limit = limit }

    /// Parses `data`, stopping after `limit` items (big feeds like Tom's Hardware).
    static func parse(_ data: Data, limit: Int = 60) -> [Raw] {
        let delegate = EditionRSSParser(limit: limit)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let name = elementName.lowercased()
        if name == "item" || name == "entry" {
            current = Raw()
            text = ""
            return
        }
        text = ""
        guard current != nil else { return }
        switch name {
        case "link":
            if let href = attributes["href"] {
                let rel = attributes["rel"] ?? "alternate"
                if rel == "alternate", current?.link.isEmpty == true { current?.link = href }
            }
        case "media:content", "media:thumbnail":
            guard current?.image == nil, let url = attributes["url"] else { break }
            let medium = attributes["medium"] ?? ""
            let type = attributes["type"] ?? ""
            if name == "media:thumbnail" || medium == "image" || type.hasPrefix("image") || (medium.isEmpty && type.isEmpty) {
                current?.image = url
            }
        case "enclosure":
            if current?.image == nil, let url = attributes["url"], (attributes["type"] ?? "").hasPrefix("image") {
                current?.image = url
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) { text += s }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased()
        if name == "item" || name == "entry" {
            if let c = current, !c.title.isEmpty { items.append(c) }
            current = nil
            text = ""
            if items.count >= limit { parser.abortParsing() }
            return
        }
        guard current != nil else { text = ""; return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "title":
            if current?.title.isEmpty == true { current?.title = t }
        case "link":
            if current?.link.isEmpty == true, !t.isEmpty { current?.link = t }
        case "pubdate", "published", "updated", "dc:date":
            if current?.date.isEmpty == true { current?.date = t }
        case "description", "summary":
            if current?.summary.isEmpty == true { current?.summary = t }
        case "content:encoded", "content":
            if current?.content.isEmpty == true { current?.content = t }
        default:
            break
        }
        text = ""
    }
}

// MARK: - Text cleanup

enum EditionText {
    /// HTML fragment → plain, single-spaced text with feed boilerplate removed.
    static func clean(_ html: String, maxLength: Int = 420) -> String {
        var s = html
        if s.isEmpty { return "" }
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</p>", with: " ", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "<figcaption[\\s\\S]*?</figcaption>", with: " ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = decodeEntities(decodeEntities(s))
        s = s.replacingOccurrences(of: "The post .* appeared first on .*", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(Continue reading|Read more|Read the full story).*$", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "\\[(…|\\.\\.\\.|&hellip;)\\]", with: "…", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > maxLength {
            let cut = s.prefix(maxLength)
            if let lastSpace = cut.lastIndex(of: " ") {
                s = String(cut[..<lastSpace]) + "…"
            } else {
                s = String(cut) + "…"
            }
        }
        return s
    }

    static func firstImage(in html: String) -> String? {
        guard let r = html.range(of: "<img[^>]+src=[\"']([^\"']+)[\"']", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let tag = String(html[r])
        guard let srcRange = tag.range(of: "src=[\"']", options: .regularExpression) else { return nil }
        var url = String(tag[srcRange.upperBound...])
        if let end = url.firstIndex(where: { $0 == "\"" || $0 == "'" }) { url = String(url[..<end]) }
        url = decodeEntities(url)
        return url.hasPrefix("http") ? url : nil
    }

    /// First 1–2 sentences, used for the offline digest.
    static func sentences(_ s: String, max count: Int = 2) -> String {
        var out = ""
        var n = 0
        var idx = s.startIndex
        while idx < s.endIndex, n < count {
            let ch = s[idx]
            out.append(ch)
            if ch == "." || ch == "!" || ch == "?" {
                let next = s.index(after: idx)
                if next == s.endIndex || s[next] == " " { n += 1 }
            }
            idx = s.index(after: idx)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].prefix(10).firstIndex(of: ";") {
                let name = String(s[s.index(after: i)..<semi])
                if let rep = entity(name) {
                    out += rep
                    i = s.index(after: semi)
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "hellip": "…", "mdash": "—", "ndash": "–", "rsquo": "’", "lsquo": "‘",
        "rdquo": "”", "ldquo": "“", "bull": "•", "middot": "·", "copy": "©",
        "reg": "®", "trade": "™", "eacute": "é", "egrave": "è", "aacute": "á",
        "uuml": "ü", "ouml": "ö", "auml": "ä", "deg": "°", "times": "×", "euro": "€",
        "pound": "£", "laquo": "«", "raquo": "»", "shy": "", "zwj": "", "zwnj": ""
    ]

    private static func entity(_ name: String) -> String? {
        if name.hasPrefix("#x") || name.hasPrefix("#X") {
            guard let v = UInt32(name.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) else { return nil }
            return String(Character(u))
        }
        if name.hasPrefix("#") {
            guard let v = UInt32(name.dropFirst()), let u = Unicode.Scalar(v) else { return nil }
            return String(Character(u))
        }
        return named[name.lowercased()]
    }
}

// MARK: - Dates

enum EditionDates {
    private static let rfc822: [DateFormatter] = {
        ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz",
         "EEE, d MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z",
         "EEE, dd MMM yyyy HH:mm:ss", "yyyy-MM-dd HH:mm:ss Z", "yyyy-MM-dd'T'HH:mm:ssZ"].map { fmt in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = fmt
            return f
        }
    }()

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let d = iso.date(from: s) ?? isoFractional.date(from: s) { return d }
        for f in rfc822 { if let d = f.date(from: s) { return d } }
        return nil
    }
}
