import WidgetKit
import SwiftUI
import Intents

// MARK: - Entry

struct StillEntry: TimelineEntry {
    let date: Date
    let state: StillState
    var slot: Int = 1
}

private func nextMidnight(after date: Date = Date()) -> Date {
    Calendar.current.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0, second: 5),
                              matchingPolicy: .nextTime) ?? date.addingTimeInterval(3600)
}

// MARK: - Providers

/// Plain state snapshot, refreshed at midnight and every 30 minutes (the app also
/// reloads timelines whenever it changes anything).
struct StateProvider: TimelineProvider {
    func placeholder(in context: Context) -> StillEntry { StillEntry(date: Date(), state: StillState()) }
    func getSnapshot(in context: Context, completion: @escaping (StillEntry) -> Void) {
        completion(StillEntry(date: Date(), state: StillStorage.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StillEntry>) -> Void) {
        let now = Date()
        let state = StillStorage.load()
        var entries = [StillEntry(date: now, state: state)]
        let midnight = nextMidnight(after: now)
        entries.append(StillEntry(date: midnight, state: state))
        let refresh = min(midnight, now.addingTimeInterval(30 * 60))
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

/// Entries every `step` seconds for `span` seconds; used by the clock and day progress.
struct TickingProvider: TimelineProvider {
    let step: TimeInterval
    let span: TimeInterval

    func placeholder(in context: Context) -> StillEntry { StillEntry(date: Date(), state: StillState()) }
    func getSnapshot(in context: Context, completion: @escaping (StillEntry) -> Void) {
        completion(StillEntry(date: Date(), state: StillState()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StillEntry>) -> Void) {
        let cal = Calendar.current
        let now = Date()
        // Align to the start of the current step (whole minute) so the clock flips on time.
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let start = cal.date(from: comps) ?? now
        let state = StillState()
        var entries: [StillEntry] = []
        var t = start
        while t < now.addingTimeInterval(span) {
            entries.append(StillEntry(date: t, state: state))
            t = t.addingTimeInterval(step)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct DidIProvider: IntentTimelineProvider {
    typealias Intent = DidIIntent
    func placeholder(in context: Context) -> StillEntry { StillEntry(date: Date(), state: StillState()) }
    func getSnapshot(for configuration: DidIIntent, in context: Context, completion: @escaping (StillEntry) -> Void) {
        completion(StillEntry(date: Date(), state: StillStorage.load(), slot: max(1, configuration.slot.rawValue)))
    }
    func getTimeline(for configuration: DidIIntent, in context: Context, completion: @escaping (Timeline<StillEntry>) -> Void) {
        let now = Date()
        let state = StillStorage.load()
        let slot = max(1, configuration.slot.rawValue)
        let midnight = nextMidnight(after: now)
        completion(Timeline(entries: [StillEntry(date: now, state: state, slot: slot),
                                      StillEntry(date: midnight, state: state, slot: slot)],
                            policy: .after(min(midnight, now.addingTimeInterval(30 * 60)))))
    }
}

struct CountdownProvider: IntentTimelineProvider {
    typealias Intent = CountdownIntent
    func placeholder(in context: Context) -> StillEntry { StillEntry(date: Date(), state: StillState()) }
    func getSnapshot(for configuration: CountdownIntent, in context: Context, completion: @escaping (StillEntry) -> Void) {
        completion(StillEntry(date: Date(), state: StillStorage.load(), slot: max(1, configuration.slot.rawValue)))
    }
    func getTimeline(for configuration: CountdownIntent, in context: Context, completion: @escaping (Timeline<StillEntry>) -> Void) {
        let now = Date()
        let state = StillStorage.load()
        let slot = max(1, configuration.slot.rawValue)
        let midnight = nextMidnight(after: now)
        completion(Timeline(entries: [StillEntry(date: now, state: state, slot: slot),
                                      StillEntry(date: midnight, state: state, slot: slot)],
                            policy: .after(midnight)))
    }
}

// MARK: - Widgets

struct DidIWidget: Widget {
    var body: some WidgetConfiguration {
        IntentConfiguration(kind: "still.didi", intent: DidIIntent.self, provider: DidIProvider()) { entry in
            DidISmallView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Did I…?")
        .description("One habit, YES or NO. Long-press › Edit Widget to pick which habit.")
        .supportedFamilies([.systemSmall])
    }
}

struct DidIGridWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.didi.grid", provider: StateProvider()) { entry in
            DidIGridView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Did I… (all)")
        .description("All your habits at a glance. Tap one to mark it.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct VerseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.verse", provider: StateProvider()) { entry in
            VerseView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Verse of the day")
        .description("A Bible verse (NIV), new every morning.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct QuoteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.quote", provider: StateProvider()) { entry in
            QuoteView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Quote")
        .description("One line to think about, new every day.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct DateWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.date", provider: StateProvider()) { entry in
            DateView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Date")
        .description("Today's date, big.")
        .supportedFamilies([.systemSmall])
    }
}

struct ProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.progress", provider: TickingProvider(step: 15 * 60, span: 6 * 3600)) { entry in
            ProgressDotsView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Day progress")
        .description("How much of the day (and year) is already gone.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayListWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.today", provider: StateProvider()) { entry in
            TodayListView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Today")
        .description("Your short list for today. Tap a line to tick it.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct ClockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.clock", provider: TickingProvider(step: 60, span: 3 * 3600)) { entry in
            ClockView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Clock")
        .description("Big condensed clock.")
        .supportedFamilies([.systemSmall])
    }
}

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        IntentConfiguration(kind: "still.countdown", intent: CountdownIntent.self, provider: CountdownProvider()) { entry in
            CountdownView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Countdown")
        .description("Days left until an exam or deadline. Add them in Still.")
        .supportedFamilies([.systemSmall])
    }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "still.focus", provider: StateProvider()) { entry in
            FocusView(entry: entry).widgetTile()
        }
        .configurationDisplayName("Focus")
        .description("Running focus timer, or today's focused minutes.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct StillWidgetBundle: WidgetBundle {
    init() { StillFonts.register() }

    var body: some Widget {
        DidIWidget()
        DidIGridWidget()
        TodayListWidget()
        VerseWidget()
        QuoteWidget()
        DateWidget()
        ProgressWidget()
        ClockWidget()
        CountdownWidget()
        FocusWidget()
    }
}

// MARK: - Helpers

extension View {
    /// White widget surface (containerBackground on iOS 17+, plain background on iOS 15).
    @ViewBuilder
    func widgetTile() -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(Ink.card, for: .widget)
        } else {
            self.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.card)
        }
    }
}
