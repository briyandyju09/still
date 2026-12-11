import SwiftUI
import UIKit

// MARK: - Parsed form (pure, cached by raw text)

struct MStyle: OptionSet, Hashable {
    let rawValue: UInt8
    static let bold = MStyle(rawValue: 1)
    static let italic = MStyle(rawValue: 2)
    static let strike = MStyle(rawValue: 4)
    static let code = MStyle(rawValue: 8)
}

enum MRun: Hashable {
    case text(String, MStyle)
    case link(String, URL, MStyle)
    case user(id: String, label: String?)
    case channel(id: String, label: String?)
    case special(String)          // @here, @channel, @group label
    case emoji(String)            // shortcode, may include ::skin-tone-N
}

enum MBlock: Hashable {
    case para([MRun])
    case quote([MRun])
    case code(String)
}

/// Slack mrkdwn → runs. Handles entities (<@U…>, <#C…|name>, <url|text>, <!here>, <!date…>),
/// *bold*, _italic_, ~strike~, `code`, ```blocks```, > quotes, HTML escapes and :emoji:.
enum Mrkdwn {
    private final class Box { let blocks: [MBlock]; init(_ b: [MBlock]) { blocks = b } }
    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 3000
        return c
    }()

    static func parse(_ raw: String) -> [MBlock] {
        if raw.isEmpty { return [] }
        if let hit = cache.object(forKey: raw as NSString) { return hit.blocks }
        let blocks = parseUncached(raw)
        cache.setObject(Box(blocks), forKey: raw as NSString)
        return blocks
    }

    private static func parseUncached(_ raw: String) -> [MBlock] {
        var out: [MBlock] = []
        let parts = raw.components(separatedBy: "```")
        for (i, part) in parts.enumerated() {
            if i % 2 == 1 && i < parts.count - 1 {
                var code = decodeEntities(part)
                if code.hasPrefix("\n") { code.removeFirst() }
                if code.hasSuffix("\n") { code.removeLast() }
                if !code.isEmpty { out.append(.code(code)) }
                continue
            }
            // Group consecutive "> " lines into quote blocks.
            var para: [String] = []
            var quote: [String] = []
            func flushPara() {
                let t = para.joined(separator: "\n").trimmingCharacters(in: .newlines)
                if !t.isEmpty { out.append(.para(inline(t))) }
                para = []
            }
            func flushQuote() {
                let t = quote.joined(separator: "\n")
                if !t.isEmpty { out.append(.quote(inline(t))) }
                quote = []
            }
            for line in part.components(separatedBy: "\n") {
                if line.hasPrefix("&gt; ") || line == "&gt;" {
                    flushPara()
                    quote.append(String(line.dropFirst(line == "&gt;" ? 4 : 5)))
                } else {
                    flushQuote()
                    para.append(line)
                }
            }
            flushQuote()
            flushPara()
        }
        return out
    }

    private static let entityRegex = try! NSRegularExpression(pattern: #"<([^<>\n]+)>"#)
    private static let styleRegex = try! NSRegularExpression(pattern:
        #"`([^`\n]+)`|(?<![A-Za-z0-9*])\*(?!\s)([^*\n]+?)\*(?![A-Za-z0-9*])|(?<![A-Za-z0-9_])_(?!\s)([^_\n]+?)_(?![A-Za-z0-9_])|(?<![A-Za-z0-9~])~(?!\s)([^~\n]+?)~(?![A-Za-z0-9~])"#)
    private static let emojiRegex = try! NSRegularExpression(pattern: #":([a-z0-9_+'\-]+(?:::skin-tone-[2-6])?):"#)

    static func inline(_ s: String) -> [MRun] {
        var runs: [MRun] = []
        let ns = s as NSString
        var cursor = 0
        for m in entityRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                runs += styled(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), base: [])
            }
            runs.append(entity(ns.substring(with: m.range(at: 1))))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { runs += styled(ns.substring(from: cursor), base: []) }
        return runs
    }

    private static func entity(_ body: String) -> MRun {
        let pieces = body.split(separator: "|", maxSplits: 1).map(String.init)
        let target = pieces.first ?? body
        let label = pieces.count > 1 ? decodeEntities(pieces[1]) : nil
        if target.hasPrefix("@") {
            return .user(id: String(target.dropFirst()), label: label)
        } else if target.hasPrefix("#") {
            return .channel(id: String(target.dropFirst()), label: label)
        } else if target.hasPrefix("!") {
            if target.hasPrefix("!subteam^") { return .special(label ?? "@group") }
            if target.hasPrefix("!date^") { return .text(label ?? "a date", []) }
            let word = String(target.dropFirst()).split(separator: "^").first.map(String.init) ?? "here"
            return .special("@" + (label.map { $0.hasPrefix("@") ? String($0.dropFirst()) : $0 } ?? word))
        }
        let urlString = decodeEntities(target)
        guard let url = URL(string: urlString) else { return .text(label ?? urlString, []) }
        return .link(label ?? prettyURL(urlString), url, [])
    }

    private static func prettyURL(_ s: String) -> String {
        var t = s
        for p in ["https://", "http://", "mailto:"] where t.hasPrefix(p) { t.removeFirst(p.count) }
        if t.count > 56 { t = String(t.prefix(53)) + "…" }
        return t
    }

    private static func styled(_ raw: String, base: MStyle) -> [MRun] {
        let s = decodeEntities(raw)
        let ns = s as NSString
        var out: [MRun] = []
        var cursor = 0
        for m in styleRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                out += emojis(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), base)
            }
            if m.range(at: 1).location != NSNotFound {
                out.append(.text(ns.substring(with: m.range(at: 1)), base.union(.code)))
            } else if m.range(at: 2).location != NSNotFound {
                out += emojis(ns.substring(with: m.range(at: 2)), base.union(.bold))
            } else if m.range(at: 3).location != NSNotFound {
                out += emojis(ns.substring(with: m.range(at: 3)), base.union(.italic))
            } else if m.range(at: 4).location != NSNotFound {
                out += emojis(ns.substring(with: m.range(at: 4)), base.union(.strike))
            }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out += emojis(ns.substring(from: cursor), base) }
        return out
    }

    private static func emojis(_ s: String, _ style: MStyle) -> [MRun] {
        guard s.contains(":") else { return [.text(s, style)] }
        let ns = s as NSString
        var out: [MRun] = []
        var cursor = 0
        for m in emojiRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                out.append(.text(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), style))
            }
            out.append(.emoji(ns.substring(with: m.range(at: 1))))
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out.append(.text(ns.substring(from: cursor), style)) }
        return out
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// True when the message is 1–23 emoji and nothing else (Slack shows these large).
    static func isJumbo(_ blocks: [MBlock]) -> Bool {
        guard blocks.count == 1, case .para(let runs) = blocks[0] else { return false }
        var count = 0
        for r in runs {
            switch r {
            case .emoji: count += 1
            case .text(let t, _): if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            default: return false
            }
        }
        return count > 0 && count <= 23
    }
}

// MARK: - Rendering (depends on names and emoji, cheap)

@MainActor
struct MrkdwnContext {
    let dir: Directory
    let me: String
    let channelName: (String) -> String?

    func userLabel(_ id: String, _ label: String?) -> String {
        "@" + (label ?? dir.name(id))
    }

    /// Single-line plain text for previews and notifications.
    func plain(_ raw: String) -> String {
        var out = ""
        for block in Mrkdwn.parse(raw) {
            if !out.isEmpty { out += " " }
            switch block {
            case .code(let c): out += c
            case .para(let runs), .quote(let runs): out += plain(runs)
            }
        }
        return out.replacingOccurrences(of: "\n", with: " ")
    }

    func plain(_ runs: [MRun]) -> String {
        var out = ""
        for r in runs {
            switch r {
            case .text(let t, _): out += t
            case .link(let label, _, _): out += label
            case .user(let id, let label): out += userLabel(id, label)
            case .channel(let id, let label): out += "#" + (label ?? channelName(id) ?? "channel")
            case .special(let s): out += s
            case .emoji(let name):
                if case .glyph(let g)? = dir.resolve(name) { out += g } else { out += ":\(name):" }
            }
        }
        return out
    }

    /// Runs → one SwiftUI Text, with custom emoji inlined as images.
    func text(_ runs: [MRun], size: CGFloat, color: Color = S.text, emojiSize: CGFloat? = nil) -> Text {
        var result = Text("")
        var pending = AttributedString()
        let eSize = emojiSize ?? size * 1.25

        func flush() {
            if !pending.characters.isEmpty { result = result + Text(pending) }
            pending = AttributedString()
        }
        func add(_ s: String, _ style: MStyle, link: URL? = nil, fg: Color? = nil, bg: Color? = nil, weight: Font.Weight? = nil) {
            var a = AttributedString(s)
            var w: Font.Weight = weight ?? (style.contains(.bold) ? .bold : .regular)
            if style.contains(.bold) { w = .bold }
            var font: Font = style.contains(.code)
                ? .system(size: size - 2, weight: w, design: .monospaced)
                : .system(size: size, weight: w)
            if style.contains(.italic) { font = font.italic() }
            a.font = font
            a.foregroundColor = fg ?? (style.contains(.code) ? S.codeText : color)
            if style.contains(.code) { a.backgroundColor = S.codeBg }
            if let bg { a.backgroundColor = bg }
            // Text.LineStyle is iOS 16+; the presentation intent renders as strikethrough on iOS 15.
            if style.contains(.strike) { a.inlinePresentationIntent = .strikethrough }
            if let link { a.link = link }
            pending += a
        }

        for r in runs {
            switch r {
            case .text(let t, let style):
                add(t, style)
            case .link(let label, let url, let style):
                add(label, style, link: url, fg: S.link)
            case .user(let id, let label):
                let isMe = id == me
                add(userLabel(id, label), [], link: URL(string: "relay://u/\(id)"),
                    fg: isMe ? S.mentionMe : S.link, bg: isMe ? S.mentionMeBg : S.mentionBg, weight: .semibold)
            case .channel(let id, let label):
                add("#" + (label ?? channelName(id) ?? "channel"), [], link: URL(string: "relay://c/\(id)"),
                    fg: S.link, bg: S.mentionBg, weight: .semibold)
            case .special(let s):
                add(s, [], fg: S.mentionMe, bg: S.mentionMeBg, weight: .semibold)
            case .emoji(let name):
                switch dir.resolve(name) {
                case .glyph(let g)?:
                    var a = AttributedString(g)
                    a.font = .system(size: eSize)
                    pending += a
                case .image(let url)?:
                    if let img = dir.emojiImage(url, points: eSize) {
                        flush()
                        result = result + Text(Image(uiImage: img)).baselineOffset(-eSize * 0.18)
                    } else {
                        // Keeps the line height steady while the image loads.
                        var a = AttributedString("\u{25A1}")
                        a.font = .system(size: eSize * 0.8)
                        a.foregroundColor = S.hairline
                        pending += a
                    }
                case nil:
                    add(":\(name):", [])
                }
            }
        }
        flush()
        return result
    }
}

/// A full message body: paragraphs, quotes and code blocks.
struct MessageBody: View {
    @EnvironmentObject private var dir: Directory
    let blocks: [MBlock]
    let context: MrkdwnContext
    var size: CGFloat = 16
    var edited = false

    var body: some View {
        let jumbo = Mrkdwn.isJumbo(blocks)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                let isLast = i == blocks.count - 1
                switch block {
                case .para(let runs):
                    withEdited(jumbo ? context.text(runs, size: size, emojiSize: 32)
                                     : context.text(runs, size: size), isLast)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accentColor(S.link)
                case .quote(let runs):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(S.hairline).frame(width: 4)
                        withEdited(context.text(runs, size: size), isLast)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .accentColor(S.link)
                    }
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(.system(size: size - 2.5, design: .monospaced))
                            .foregroundColor(S.text)
                            .padding(10)
                    }
                    .background(RoundedRectangle(cornerRadius: 6).fill(S.codeBg))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(S.hairline, lineWidth: 1))
                }
            }
        }
    }

    private func withEdited(_ t: Text, _ isLast: Bool) -> Text {
        guard edited && isLast else { return t }
        return t + Text(" (edited)").font(.system(size: 12)).foregroundColor(S.tertiary)
    }
}
