import Foundation

struct Verse: Codable, Hashable {
    let ref: String
    let text: String
}

struct Quote: Codable, Hashable {
    let text: String
    let author: String
}

/// Verse and quote of the day. Same pick everywhere on a given day (app + widgets),
/// with a length cap so small widgets get short ones.
enum Daily {
    static let verses: [Verse] = load("verses")
    static let quotes: [Quote] = load("quotes")

    static func verse(for date: Date = Date(), maxLength: Int = .max) -> Verse {
        pick(verses, date: date, salt: 17, maxLength: maxLength, length: { $0.text.count })
            ?? Verse(ref: "Psalm 46:10", text: "Be still, and know that I am God.")
    }

    static func quote(for date: Date = Date(), maxLength: Int = .max) -> Quote {
        pick(quotes, date: date, salt: 101, maxLength: maxLength, length: { $0.text.count })
            ?? Quote(text: "Less, but better.", author: "Dieter Rams")
    }

    private static func pick<T>(_ items: [T], date: Date, salt: Int, maxLength: Int, length: (T) -> Int) -> T? {
        let fitting = items.filter { length($0) <= maxLength }
        let pool = fitting.isEmpty ? items : fitting
        guard !pool.isEmpty else { return nil }
        // Knuth multiplicative hash of the day number, so consecutive days jump around the list.
        let h = UInt64(truncatingIfNeeded: Day.ordinal(date) &+ salt) &* 2654435761
        return pool[Int(h % UInt64(pool.count))]
    }

    private static func load<T: Decodable>(_ name: String) -> [T] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([T].self, from: data) else { return [] }
        return items
    }
}
