import Foundation

// Shared by the Still app and its widget extension (both compile this folder).

struct Habit: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var question: String
    /// Ticked automatically when a focus session of at least 25 minutes finishes.
    var autoFromFocus: Bool = false

    init(question: String, autoFromFocus: Bool = false) {
        self.question = question
        self.autoFromFocus = autoFromFocus
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        question = c.v(.question, "Did I…?")
        autoFromFocus = c.v(.autoFromFocus, false)
    }
}

struct TodayTask: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var created: Date = Date()
    var doneAt: Date? = nil

    var done: Bool { doneAt != nil }

    init(title: String) { self.title = title }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        title = c.v(.title, "")
        created = c.v(.created, Date())
        doneAt = c.v(.doneAt, nil)
    }
}

struct Countdown: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var date: Date

    init(title: String, date: Date) { self.title = title; self.date = date }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        title = c.v(.title, "")
        date = c.v(.date, Date())
    }

    func daysLeft(from now: Date = Date()) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
    }
}

struct FocusSession: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var start: Date
    var minutes: Int
    var label: String

    init(start: Date, minutes: Int, label: String) {
        self.start = start; self.minutes = minutes; self.label = label
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.v(.id, UUID())
        start = c.v(.start, Date())
        minutes = c.v(.minutes, 0)
        label = c.v(.label, "")
    }
}

struct FocusTimer: Codable, Hashable {
    var startedAt: Date
    var endsAt: Date
    var label: String
    /// Set while paused: seconds that were left.
    var pausedRemaining: TimeInterval? = nil

    var planned: Int { Int((endsAt.timeIntervalSince(startedAt) / 60).rounded()) }

    init(startedAt: Date, endsAt: Date, label: String) {
        self.startedAt = startedAt; self.endsAt = endsAt; self.label = label
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startedAt = c.v(.startedAt, Date())
        endsAt = c.v(.endsAt, Date())
        label = c.v(.label, "")
        pausedRemaining = c.v(.pausedRemaining, nil)
    }
}

struct StillState: Codable {
    var habits: [Habit] = [
        Habit(question: "Did I study?"),
        Habit(question: "Did I do deep work?", autoFromFocus: true)
    ]
    /// habit id -> day key ("2026-12-07") -> time it was ticked.
    var checks: [String: [String: Date]] = [:]
    var tasks: [TodayTask] = []
    var countdowns: [Countdown] = []
    var sessions: [FocusSession] = []
    var timer: FocusTimer? = nil
    var showVerseOnToday: Bool = true
    var showQuoteOnToday: Bool = true

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = StillState()
        habits = c.v(.habits, d.habits)
        checks = c.v(.checks, [:])
        tasks = c.v(.tasks, [])
        countdowns = c.v(.countdowns, [])
        sessions = c.v(.sessions, [])
        timer = c.v(.timer, nil)
        showVerseOnToday = c.v(.showVerseOnToday, true)
        showQuoteOnToday = c.v(.showQuoteOnToday, true)
    }

    // MARK: Queries

    func checkedAt(_ habit: Habit, on day: String = Day.key()) -> Date? {
        checks[habit.id.uuidString]?[day]
    }

    func habit(slot: Int) -> Habit? {
        let i = slot - 1
        return habits.indices.contains(i) ? habits[i] : nil
    }

    func countdown(slot: Int) -> Countdown? {
        let upcoming = countdowns
        let i = slot - 1
        return upcoming.indices.contains(i) ? upcoming[i] : nil
    }

    /// Today's list: unfinished tasks (they carry over) plus anything finished today.
    var todayTasks: [TodayTask] {
        let cal = Calendar.current
        return tasks.filter { t in
            guard let done = t.doneAt else { return true }
            return cal.isDateInToday(done)
        }
        .sorted { a, b in
            if a.done != b.done { return !a.done }
            return a.created < b.created
        }
    }

    func focusMinutes(on date: Date = Date()) -> Int {
        let cal = Calendar.current
        return sessions.filter { cal.isDate($0.start, inSameDayAs: date) }.reduce(0) { $0 + $1.minutes }
    }

    /// Consecutive days (ending today or yesterday) on which a habit was ticked.
    func streak(_ habit: Habit) -> Int {
        guard let days = checks[habit.id.uuidString] else { return 0 }
        let cal = Calendar.current
        var date = Date()
        if days[Day.key(date)] == nil { date = cal.date(byAdding: .day, value: -1, to: date) ?? date }
        var n = 0
        while days[Day.key(date)] != nil {
            n += 1
            date = cal.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return n
    }

    // MARK: Mutations

    mutating func setChecked(_ habitID: UUID, _ on: Bool, day: String = Day.key()) {
        var map = checks[habitID.uuidString] ?? [:]
        map[day] = on ? Date() : nil
        checks[habitID.uuidString] = map
    }

    /// Drop finished tasks older than a week and checks older than a year.
    mutating func prune() {
        let cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        tasks.removeAll { ($0.doneAt ?? .distantFuture) < weekAgo }
        let yearAgo = Day.key(cal.date(byAdding: .year, value: -1, to: Date()) ?? Date())
        for (k, v) in checks { checks[k] = v.filter { $0.key >= yearAgo } }
        let ids = Set(habits.map { $0.id.uuidString })
        checks = checks.filter { ids.contains($0.key) }
        let ninety = cal.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        sessions.removeAll { $0.start < ninety }
    }
}

/// Reads/writes the state file in the shared container (app group, with fallbacks).
enum StillStorage {
    static var file: JSONFile<StillState> { JSONFile("still.json", in: StillPaths.shared) }

    static func load() -> StillState { file.load() ?? StillState() }
    static func save(_ s: StillState) { file.save(s) }
}

/// Deep links used by widgets and the hub.
enum StillLink {
    static func did(_ id: UUID) -> URL { URL(string: "still://did/\(id.uuidString)")! }
    static func task(_ id: UUID) -> URL { URL(string: "still://task/\(id.uuidString)")! }
    static let today = URL(string: "still://today")!
    static let focus = URL(string: "still://focus")!
    static let addTask = URL(string: "still://add")!
    static let countdowns = URL(string: "still://countdowns")!
}
