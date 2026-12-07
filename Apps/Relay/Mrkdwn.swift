import SwiftUI

/// A rendered chunk of a Slack message: styled inline text or a fenced code block.
enum MrkdwnBlock: Hashable {
    case text(AttributedString)
    case code(String)
}

/// Slack mrkdwn → SwiftUI. Handles entities (<@U…>, <#C…|name>, <url|text>, <!here>),
/// *bold*, _italic_, ~strike~, `code`, ```blocks```, HTML escapes and :emoji: shortcodes.
enum Mrkdwn {
    typealias Names = (String) -> String

    static func blocks(_ raw: String, size: CGFloat = 16, names: Names) -> [MrkdwnBlock] {
        var out: [MrkdwnBlock] = []
        let parts = raw.components(separatedBy: "```")
        for (i, part) in parts.enumerated() {
            if i % 2 == 1 && i < parts.count - 1 {
                var code = decodeEntities(part)
                if code.hasPrefix("\n") { code.removeFirst() }
                if code.hasSuffix("\n") { code.removeLast() }
                if !code.isEmpty { out.append(.code(code)) }
            } else {
                let trimmed = part.trimmingCharacters(in: .newlines)
                if trimmed.isEmpty { continue }
                out.append(.text(inline(trimmed, size: size, names: names)))
            }
        }
        return out
    }

    /// Single-line plain text for previews and notifications.
    static func plain(_ raw: String, names: Names) -> String {
        let text = blocks(raw, size: 15, names: names).map { block -> String in
            switch block {
            case .text(let a): return String(a.characters)
            case .code(let c): return c
            }
        }.joined(separator: " ")
        return text.replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: Inline

    private static let entityRegex = try! NSRegularExpression(pattern: #"<([^<>\n]+)>"#)
    private static let styleRegex = try! NSRegularExpression(pattern:
        #"`([^`\n]+)`|(?<![A-Za-z0-9*])\*(?!\s)([^*\n]+?)\*(?![A-Za-z0-9*])|(?<![A-Za-z0-9_])_(?!\s)([^_\n]+?)_(?![A-Za-z0-9_])|(?<![A-Za-z0-9~])~(?!\s)([^~\n]+?)~(?![A-Za-z0-9~])"#)
    private static let emojiRegex = try! NSRegularExpression(pattern: #":([a-z0-9_+\-']+):"#)

    static func inline(_ s: String, size: CGFloat, names: Names) -> AttributedString {
        var result = AttributedString()
        let ns = s as NSString
        var cursor = 0
        for m in entityRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                result += styled(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)), size: size)
            }
            result += entity(ns.substring(with: m.range(at: 1)), size: size, names: names)
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { result += styled(ns.substring(from: cursor), size: size) }
        return result
    }

    private static func entity(_ body: String, size: CGFloat, names: Names) -> AttributedString {
        let pieces = body.split(separator: "|", maxSplits: 1).map(String.init)
        let target = pieces.first ?? body
        let label = pieces.count > 1 ? decodeEntities(pieces[1]) : nil
        var a: AttributedString
        if target.hasPrefix("@") {
            let id = String(target.dropFirst())
            a = AttributedString("@" + (label ?? names(id)))
            a.font = .system(size: size, weight: .semibold)
        } else if target.hasPrefix("#") {
            a = AttributedString("#" + (label ?? "channel"))
            a.font = .system(size: size, weight: .semibold)
        } else if target.hasPrefix("!") {
            if target.hasPrefix("!subteam^") {
                a = AttributedString(label ?? "@group")
            } else if target.hasPrefix("!date^") {
                a = AttributedString(label ?? "a date")
                return a
            } else {
                a = AttributedString("@" + String(target.dropFirst()))
            }
            a.font = .system(size: size, weight: .semibold)
        } else {
            let urlString = decodeEntities(target)
            a = AttributedString(label ?? prettyURL(urlString))
            if let url = URL(string: urlString) {
                a.link = url
            }
        }
        return a
    }

    private static func prettyURL(_ s: String) -> String {
        var t = s
        for p in ["https://", "http://", "mailto:"] where t.hasPrefix(p) { t.removeFirst(p.count) }
        if t.count > 48 { t = String(t.prefix(45)) + "…" }
        return t
    }

    private static func styled(_ raw: String, size: CGFloat) -> AttributedString {
        let s = emojify(decodeEntities(raw))
        let ns = s as NSString
        var out = AttributedString()
        var cursor = 0
        for m in styleRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                out += AttributedString(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            if m.range(at: 1).location != NSNotFound {
                var a = AttributedString(ns.substring(with: m.range(at: 1)))
                a.font = .system(size: size - 1, design: .monospaced)
                a.backgroundColor = Ink.fill
                out += a
            } else if m.range(at: 2).location != NSNotFound {
                var a = AttributedString(ns.substring(with: m.range(at: 2)))
                a.font = .system(size: size, weight: .bold)
                out += a
            } else if m.range(at: 3).location != NSNotFound {
                var a = AttributedString(ns.substring(with: m.range(at: 3)))
                a.font = .system(size: size).italic()
                out += a
            } else if m.range(at: 4).location != NSNotFound {
                var a = AttributedString(ns.substring(with: m.range(at: 4)))
                // Text.LineStyle is iOS 16+; this presentation intent renders as strikethrough on iOS 15.
                a.inlinePresentationIntent = .strikethrough
                out += a
            }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out += AttributedString(ns.substring(from: cursor)) }
        return out
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func emojify(_ s: String) -> String {
        guard s.contains(":") else { return s }
        let ns = s as NSString
        var out = ""
        var cursor = 0
        for m in emojiRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 1))
            let replacement: String?
            if name.hasPrefix("skin-tone-") { replacement = "" } else { replacement = Emoji.map[name] }
            guard let glyph = replacement else { continue }
            if m.range.location > cursor { out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)) }
            out += glyph
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out += ns.substring(from: cursor) }
        return out
    }
}

// MARK: - Emoji shortcodes

enum Emoji {
    static func glyph(_ name: String) -> String {
        let base = name.components(separatedBy: "::").first ?? name
        return map[base] ?? ":\(base):"
    }

    static let map: [String: String] = [
        "+1": "👍", "thumbsup": "👍", "-1": "👎", "thumbsdown": "👎", "ok_hand": "👌", "clap": "👏",
        "wave": "👋", "pray": "🙏", "raised_hands": "🙌", "muscle": "💪", "point_up": "☝️", "point_down": "👇",
        "point_left": "👈", "point_right": "👉", "v": "✌️", "crossed_fingers": "🤞", "handshake": "🤝",
        "eyes": "👀", "brain": "🧠", "100": "💯", "fire": "🔥", "sparkles": "✨", "star": "⭐️", "star2": "🌟",
        "zap": "⚡️", "boom": "💥", "tada": "🎉", "confetti_ball": "🎊", "balloon": "🎈", "gift": "🎁",
        "trophy": "🏆", "medal": "🏅", "rocket": "🚀", "bulb": "💡", "memo": "📝", "pencil": "📝", "pencil2": "✏️",
        "books": "📚", "book": "📖", "calendar": "📆", "date": "📅", "pushpin": "📌", "paperclip": "📎",
        "link": "🔗", "lock": "🔒", "key": "🔑", "hammer": "🔨", "wrench": "🔧", "gear": "⚙️", "computer": "💻",
        "iphone": "📱", "keyboard": "⌨️", "battery": "🔋", "electric_plug": "🔌", "bell": "🔔", "mag": "🔍",
        "warning": "⚠️", "x": "❌", "white_check_mark": "✅", "heavy_check_mark": "✔️", "ballot_box_with_check": "☑️",
        "heavy_plus_sign": "➕", "heavy_minus_sign": "➖", "question": "❓", "exclamation": "❗️", "bangbang": "‼️",
        "no_entry": "⛔️", "no_entry_sign": "🚫", "stop_sign": "🛑", "red_circle": "🔴", "large_blue_circle": "🔵",
        "white_circle": "⚪️", "black_circle": "⚫️", "arrow_right": "➡️", "arrow_left": "⬅️", "arrow_up": "⬆️",
        "arrow_down": "⬇️", "repeat": "🔁", "hourglass": "⌛️", "hourglass_flowing_sand": "⏳", "alarm_clock": "⏰",
        "stopwatch": "⏱", "heart": "❤️", "hearts": "♥️", "black_heart": "🖤", "white_heart": "🤍",
        "blue_heart": "💙", "green_heart": "💚", "yellow_heart": "💛", "purple_heart": "💜", "orange_heart": "🧡",
        "broken_heart": "💔", "sparkling_heart": "💖", "smile": "😄", "smiley": "😃", "grinning": "😀",
        "grin": "😁", "laughing": "😆", "joy": "😂", "rofl": "🤣", "sweat_smile": "😅", "slightly_smiling_face": "🙂",
        "upside_down_face": "🙃", "wink": "😉", "blush": "😊", "innocent": "😇", "heart_eyes": "😍",
        "star-struck": "🤩", "kissing_heart": "😘", "yum": "😋", "stuck_out_tongue": "😛",
        "stuck_out_tongue_winking_eye": "😜", "sunglasses": "😎", "nerd_face": "🤓", "thinking_face": "🤔",
        "thinking": "🤔", "face_with_raised_eyebrow": "🤨", "neutral_face": "😐", "expressionless": "😑",
        "no_mouth": "😶", "smirk": "😏", "unamused": "😒", "face_with_rolling_eyes": "🙄", "grimacing": "😬",
        "relieved": "😌", "pensive": "😔", "sleepy": "😪", "sleeping": "😴", "mask": "😷", "nauseated_face": "🤢",
        "exploding_head": "🤯", "cowboy_hat_face": "🤠", "partying_face": "🥳", "confused": "😕", "worried": "😟",
        "slightly_frowning_face": "🙁", "open_mouth": "😮", "hushed": "😯", "astonished": "😲", "flushed": "😳",
        "pleading_face": "🥺", "cry": "😢", "sob": "😭", "scream": "😱", "confounded": "😖", "disappointed": "😞",
        "sweat": "😓", "weary": "😩", "tired_face": "😫", "triumph": "😤", "rage": "😡", "angry": "😠",
        "skull": "💀", "ghost": "👻", "alien": "👽", "robot_face": "🤖", "poop": "💩", "hankey": "💩",
        "see_no_evil": "🙈", "hear_no_evil": "🙉", "speak_no_evil": "🙊", "salute": "🫡", "melting_face": "🫠",
        "saluting_face": "🫡", "shrug": "🤷", "facepalm": "🤦", "man-shrugging": "🤷‍♂️", "woman-shrugging": "🤷‍♀️",
        "dog": "🐶", "cat": "🐱", "fox_face": "🦊", "dinosaur": "🦕", "sauropod": "🦕", "t-rex": "🦖",
        "duck": "🦆", "owl": "🦉", "bee": "🐝", "bug": "🐛", "snake": "🐍", "turtle": "🐢", "octopus": "🐙",
        "seedling": "🌱", "evergreen_tree": "🌲", "deciduous_tree": "🌳", "cactus": "🌵", "sunflower": "🌻",
        "rose": "🌹", "sunny": "☀️", "cloud": "☁️", "rainbow": "🌈", "snowflake": "❄️", "umbrella": "☔️",
        "ocean": "🌊", "earth_africa": "🌍", "earth_americas": "🌎", "earth_asia": "🌏", "moon": "🌙",
        "coffee": "☕️", "tea": "🍵", "pizza": "🍕", "hamburger": "🍔", "taco": "🌮", "doughnut": "🍩",
        "cookie": "🍪", "cake": "🍰", "birthday": "🎂", "apple": "🍎", "avocado": "🥑", "popcorn": "🍿",
        "beers": "🍻", "beer": "🍺", "soccer": "⚽️", "basketball": "🏀", "video_game": "🎮", "game_die": "🎲",
        "musical_note": "🎵", "notes": "🎶", "headphones": "🎧", "art": "🎨", "camera": "📷",
        "movie_camera": "🎥", "car": "🚗", "airplane": "✈️", "house": "🏠", "orpheus": "🦕", "hackclub": "🦕",
        "money_with_wings": "💸", "moneybag": "💰", "chart_with_upwards_trend": "📈",
        "chart_with_downwards_trend": "📉", "bar_chart": "📊", "speech_balloon": "💬", "thought_balloon": "💭",
        "loudspeaker": "📢", "mega": "📣", "email": "📧", "envelope": "✉️", "inbox_tray": "📥", "outbox_tray": "📤",
        "package": "📦", "flag-in": "🇮🇳", "flag-ae": "🇦🇪", "flag-us": "🇺🇸", "flag-gb": "🇬🇧",
        "heavy_heart_exclamation_mark_ornament": "❣️", "upvote": "⬆️", "downvote": "⬇️", "yay": "🎉",
        "white_flag": "🏳️", "checkered_flag": "🏁", "goat": "🐐", "sob_cry": "😭", "pleading": "🥺",
        "yes": "✅", "no": "❌", "+1::skin-tone-2": "👍", "heavy_multiplication_x": "✖️", "infinity": "♾️"
    ]
}
