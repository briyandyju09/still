import WidgetKit
import SwiftUI

// All widget faces. Sizes are tuned for the iPhone 7 (small 148pt, medium 321×148, large 321×345).

private let stampFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "dd/MM, HH:mm"
    return f
}()

// MARK: - Did I

struct DidISmallView: View {
    let entry: StillEntry

    var body: some View {
        let habit = entry.state.habit(slot: entry.slot)
        let at = habit.flatMap { entry.state.checkedAt($0, on: Day.key(entry.date)) }
        VStack(alignment: .leading, spacing: 0) {
            Text(habit?.question ?? "Add a habit in Still")
                .font(Typo.bold(15))
                .foregroundColor(Ink.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Text(at == nil ? "NO" : "YES")
                .font(Typo.black(46))
                .foregroundColor(habit == nil ? Ink.tertiary : Ink.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 2)
            if let at {
                HStack(spacing: 4) {
                    Image(systemName: "clock").font(.system(size: 11, weight: .medium))
                    Text(stampFormat.string(from: at))
                }
                .font(Typo.medium(12))
                .foregroundColor(Ink.secondary)
            } else {
                Text(habit == nil ? " " : "Tap to mark")
                    .font(Typo.medium(12))
                    .foregroundColor(Ink.tertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(habit.map { StillLink.did($0.id) } ?? StillLink.today)
    }
}

struct DidIGridView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StillEntry

    var body: some View {
        let limit = family == .systemLarge ? 8 : 4
        let habits = Array(entry.state.habits.prefix(limit))
        let rows = stride(from: 0, to: habits.count, by: 2).map { Array(habits[$0..<min($0 + 2, habits.count)]) }
        VStack(alignment: .leading, spacing: family == .systemLarge ? 14 : 10) {
            if habits.isEmpty {
                Text("Add habits in Still").font(Typo.bold(17)).foregroundColor(Ink.secondary)
                Spacer()
            }
            ForEach(rows.indices, id: \.self) { r in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(rows[r]) { habit in
                        Link(destination: StillLink.did(habit.id)) {
                            cell(habit)
                        }
                    }
                    if rows[r].count == 1 { Spacer().frame(maxWidth: .infinity) }
                }
                if r < rows.count - 1 { Rectangle().fill(Ink.hairline).frame(height: 1) }
            }
            if family == .systemLarge { Spacer(minLength: 0) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(StillLink.today)
    }

    private func cell(_ habit: Habit) -> some View {
        let done = entry.state.checkedAt(habit, on: Day.key(entry.date)) != nil
        return VStack(alignment: .leading, spacing: 2) {
            Text(habit.question)
                .font(Typo.bold(12))
                .foregroundColor(Ink.secondary)
                .lineLimit(1)
            Text(done ? "YES" : "NO")
                .font(Typo.black(family == .systemLarge ? 30 : 24))
                .foregroundColor(Ink.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Verse & quote

struct VerseView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StillEntry

    var body: some View {
        let cap: Int = family == .systemSmall ? 105 : (family == .systemMedium ? 210 : 400)
        let verse = Daily.verse(for: entry.date, maxLength: cap)
        let size: CGFloat = family == .systemSmall ? 14 : (family == .systemMedium ? 16 : 22)
        VStack(alignment: .leading, spacing: 8) {
            if family == .systemLarge {
                Text("VERSE OF THE DAY")
                    .font(Typo.semibold(11)).tracking(1.2)
                    .foregroundColor(Ink.secondary)
                Spacer(minLength: 0)
            }
            Text(verse.text)
                .font(Typo.serif(size))
                .foregroundColor(Ink.primary)
                .lineSpacing(family == .systemLarge ? 4 : 1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Text("\(verse.ref) · NIV")
                .font(Typo.bold(family == .systemSmall ? 11 : 12))
                .foregroundColor(Ink.secondary)
                .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(StillLink.today)
    }
}

struct QuoteView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StillEntry

    var body: some View {
        let small = family == .systemSmall
        let quote = Daily.quote(for: entry.date, maxLength: small ? 80 : 170)
        VStack(alignment: .leading, spacing: 8) {
            Text("\u{201C}")
                .font(Typo.serif(small ? 30 : 36, .bold))
                .foregroundColor(Ink.tertiary)
                .frame(height: small ? 16 : 20, alignment: .top)
            Text(quote.text)
                .font(Typo.serif(small ? 15 : 18))
                .foregroundColor(Ink.primary)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Text(quote.author)
                .font(Typo.bold(12))
                .foregroundColor(Ink.secondary)
                .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(StillLink.today)
    }
}

// MARK: - Date & progress

struct DateView: View {
    let entry: StillEntry

    var body: some View {
        VStack(spacing: 0) {
            (Text(Day.format(entry.date, "EEE")).foregroundColor(Ink.primary)
             + Text(" " + Day.format(entry.date, "MMM")).foregroundColor(Ink.secondary))
                .font(Typo.semibold(22))
            Text(Day.format(entry.date, "d"))
                .font(.system(size: 82, weight: .bold))
                .foregroundColor(Ink.primary)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(StillLink.today)
    }
}

struct DotGrid: View {
    let columns: Int
    let rows: Int
    let filled: Int
    var dot: CGFloat = 11

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<columns, id: \.self) { c in
                        let i = r * columns + c
                        Circle()
                            .fill(i < filled ? Ink.primary : Ink.hairline)
                            .frame(width: dot, height: dot)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

struct ProgressDotsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StillEntry

    var body: some View {
        let cal = Calendar.current
        let start = cal.startOfDay(for: entry.date)
        let dayFrac = entry.date.timeIntervalSince(start) / 86400
        let hours = cal.component(.hour, from: entry.date)
        HStack(spacing: 18) {
            block(title: "Day", pct: dayFrac) {
                DotGrid(columns: 6, rows: 4, filled: hours, dot: family == .systemSmall ? 11 : 9)
            }
            if family == .systemMedium {
                let year = cal.dateInterval(of: .year, for: entry.date)
                let yFrac = year.map { entry.date.timeIntervalSince($0.start) / $0.duration } ?? 0
                let week = (cal.ordinality(of: .weekOfYear, in: .year, for: entry.date) ?? 1) - 1
                block(title: "Year", pct: yFrac) {
                    DotGrid(columns: 13, rows: 4, filled: week, dot: 7)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(StillLink.today)
    }

    private func block<G: View>(title: String, pct: Double, @ViewBuilder grid: () -> G) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int((pct * 100).rounded(.down)))%")
            }
            .font(Typo.bold(22))
            .foregroundColor(Ink.primary)
            grid()
        }
    }
}

// MARK: - Today list

struct TodayListView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StillEntry

    var body: some View {
        let limit = family == .systemLarge ? 8 : 4
        let tasks = Array(entry.state.todayTasks.prefix(limit))
        let size: CGFloat = family == .systemLarge ? 21 : 18
        VStack(alignment: .leading, spacing: family == .systemLarge ? 12 : 7) {
            if tasks.isEmpty {
                Text("Nothing planned.")
                    .font(Typo.bold(size))
                    .foregroundColor(Ink.primary)
                Text("Tap to add today's few things.")
                    .font(Typo.medium(14))
                    .foregroundColor(Ink.secondary)
            }
            ForEach(tasks) { task in
                Link(destination: StillLink.task(task.id)) {
                    Text(task.title)
                        .font(Typo.bold(size))
                        .strikethrough(task.done, color: Ink.secondary)
                        .foregroundColor(task.done ? Ink.secondary : Ink.primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(tasks.isEmpty ? StillLink.addTask : StillLink.today)
    }
}

// MARK: - Clock

struct TickRing: View {
    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(0..<60, id: \.self) { i in
                    Rectangle()
                        .fill(i % 5 == 0 ? Ink.primary : Ink.secondary)
                        .frame(width: i % 5 == 0 ? 2 : 1, height: i % 5 == 0 ? 7 : 5)
                        .offset(y: -size / 2 + 4)
                        .rotationEffect(.degrees(Double(i) * 6))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct ClockView: View {
    let entry: StillEntry

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f
    }()

    var body: some View {
        ZStack {
            TickRing().padding(10)
            Text(Self.fmt.string(from: entry.date))
                .font(Typo.condensed(58))
                .foregroundColor(Ink.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(StillLink.focus)
    }
}

// MARK: - Countdown

struct CountdownView: View {
    let entry: StillEntry

    var body: some View {
        let cd = entry.state.countdown(slot: entry.slot)
        let days = cd?.daysLeft(from: entry.date) ?? 0
        VStack(alignment: .leading, spacing: 0) {
            Text(cd?.title ?? "Add a countdown in Still")
                .font(Typo.bold(15))
                .foregroundColor(Ink.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
            if let cd {
                if days > 0 {
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text("\(days)")
                            .font(Typo.condensed(64))
                            .foregroundColor(Ink.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(days == 1 ? "day" : "days")
                            .font(Typo.bold(16))
                            .foregroundColor(Ink.primary)
                    }
                } else {
                    Text(days == 0 ? "TODAY" : "DONE")
                        .font(Typo.black(40))
                        .foregroundColor(Ink.primary)
                }
                Spacer(minLength: 0)
                Text(Day.format(cd.date, "EEEdMMM"))
                    .font(Typo.medium(12))
                    .foregroundColor(Ink.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(StillLink.countdowns)
    }
}

// MARK: - Focus

struct FocusView: View {
    let entry: StillEntry

    var body: some View {
        let timer = entry.state.timer
        VStack(alignment: .leading, spacing: 0) {
            Text(timer == nil ? "Focused today" : (timer?.label.isEmpty == false ? timer!.label : "Focusing"))
                .font(Typo.bold(15))
                .foregroundColor(Ink.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let timer {
                if let left = timer.pausedRemaining {
                    Text(String(format: "%d:%02d", Int(left) / 60, Int(left) % 60))
                        .font(Typo.condensed(52))
                        .foregroundColor(Ink.secondary)
                    Text("Paused").font(Typo.medium(12)).foregroundColor(Ink.secondary)
                } else if timer.endsAt > entry.date {
                    Text(timer.endsAt, style: .timer)
                        .font(Typo.condensed(52))
                        .foregroundColor(Ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("ends \(Day.format(timer.endsAt, "jmm"))")
                        .font(Typo.medium(12)).foregroundColor(Ink.secondary)
                } else {
                    Text("DONE").font(Typo.black(40)).foregroundColor(Ink.primary)
                    Text("Open Still to log it").font(Typo.medium(12)).foregroundColor(Ink.secondary)
                }
            } else {
                let mins = entry.state.focusMinutes(on: entry.date)
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(mins)")
                        .font(Typo.condensed(60))
                        .foregroundColor(Ink.primary)
                    Text("min").font(Typo.bold(16)).foregroundColor(Ink.primary)
                }
                Text("Tap to start").font(Typo.medium(12)).foregroundColor(Ink.tertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(StillLink.focus)
    }
}
