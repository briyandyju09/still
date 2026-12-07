import Foundation
import Security

// MARK: - Secrets

/// Keychain wrapper with a shared access group so the Hack Club AI key (and others) can be
/// entered once for all Still apps. TrollStore / AppSync installs keep our fake-signed
/// entitlements, but if the keychain refuses (missing entitlement, -34018) we fall back to
/// UserDefaults so the apps still work.
enum SecretStore {
    static let hackClubKey = "hackclub.ai.key"
    static let sharedGroup = "STILL00000.xyz.briyan.shared"

    static func get(_ name: String) -> String? {
        if let v = keychainGet(name, group: sharedGroup) { return v }
        if let v = keychainGet(name, group: nil) { return v }
        let v = UserDefaults.standard.string(forKey: "secret." + name)
        return (v?.isEmpty ?? true) ? nil : v
    }

    static func set(_ value: String?, for name: String) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        keychainDelete(name, group: sharedGroup)
        keychainDelete(name, group: nil)
        UserDefaults.standard.removeObject(forKey: "secret." + name)
        guard let value = trimmed, !value.isEmpty else { return }
        if keychainSet(value, name: name, group: sharedGroup) { return }
        if keychainSet(value, name: name, group: nil) { return }
        UserDefaults.standard.set(value, forKey: "secret." + name)
    }

    private static func baseQuery(_ name: String, group: String?) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "xyz.briyan.still",
            kSecAttrAccount as String: name
        ]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    private static func keychainGet(_ name: String, group: String?) -> String? {
        var q = baseQuery(name, group: group)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    @discardableResult
    private static func keychainSet(_ value: String, name: String, group: String?) -> Bool {
        var q = baseQuery(name, group: group)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    private static func keychainDelete(_ name: String, group: String?) {
        SecItemDelete(baseQuery(name, group: group) as CFDictionary)
    }
}

// MARK: - Files

enum StillPaths {
    static let appGroup = "group.xyz.briyan.still"
    /// Fallback used when the app-group container is unavailable (some sideload methods
    /// strip the group entitlement). Readable thanks to the sandbox exception entitlement.
    static let fallbackShared = URL(fileURLWithPath: "/var/mobile/Library/Still", isDirectory: true)

    /// Directory shared between the Still app and its widget extension.
    static var shared: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return url
        }
        let fm = FileManager.default
        if (try? fm.createDirectory(at: fallbackShared, withIntermediateDirectories: true)) != nil,
           fm.isWritableFile(atPath: fallbackShared.path) {
            return fallbackShared
        }
        return appSupport
    }

    /// Private per-app storage.
    static var appSupport: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}

/// Small Codable file store: atomic writes, keeps a .bak, never throws at callers.
struct JSONFile<T: Codable> {
    let url: URL

    init(_ name: String, in dir: URL = StillPaths.appSupport) {
        self.url = dir.appendingPathComponent(name)
    }

    func load() -> T? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: url), let v = try? dec.decode(T.self, from: data) { return v }
        let bak = url.appendingPathExtension("bak")
        if let data = try? Data(contentsOf: bak), let v = try? dec.decode(T.self, from: data) { return v }
        return nil
    }

    func save(_ value: T) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(value) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let bak = url.appendingPathExtension("bak")
            try? fm.removeItem(at: bak)
            try? fm.copyItem(at: url, to: bak)
        }
        try? data.write(to: url, options: .atomic)
    }
}

/// Tolerant decoding helper: missing or malformed keys fall back to a default instead of
/// throwing, so adding fields never wipes saved data.
extension KeyedDecodingContainer {
    func v<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback()
    }
}

// MARK: - Dates

enum Day {
    static func key(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func format(_ date: Date, _ template: String) -> String {
        let f = DateFormatter()
        f.locale = Locale.current
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }

    /// "Just now", "12m", "3h", "Yesterday", "Mon", "12 Mar".
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let s = now.timeIntervalSince(date)
        if s < 60 { return "Just now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "\(Int(s / 3600))h" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if s < 6 * 86400 { return format(date, "EEE") }
        return format(date, "dMMM")
    }

    /// Stable per-day integer, used to rotate daily content (verse, quote, prompt).
    static func ordinal(_ date: Date = Date()) -> Int {
        let start = Calendar.current.startOfDay(for: date)
        return Int(start.timeIntervalSince1970 / 86400)
    }
}
