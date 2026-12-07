import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var store: StillStore
    @Binding var showCountdowns: Bool

    var body: some View {
        NavigationView {
            List {
                Section {
                    NavigationLink(destination: HabitsEditor()) {
                        row("Did I… habits", detail: "\(store.state.habits.count)", symbol: "checkmark.square")
                    }
                    NavigationLink(destination: CountdownsEditor(), isActive: $showCountdowns) {
                        row("Countdowns", detail: "\(store.state.countdowns.count)", symbol: "hourglass")
                    }
                } header: { Text("Your things") }

                Section {
                    Toggle(isOn: Binding(get: { store.state.showVerseOnToday }, set: { store.setShowVerse($0) })) {
                        row("Verse of the day", symbol: "book.closed")
                    }
                    Toggle(isOn: Binding(get: { store.state.showQuoteOnToday }, set: { store.setShowQuote($0) })) {
                        row("Quote of the day", symbol: "quote.opening")
                    }
                } header: { Text("Today screen") }

                Section {
                    NavigationLink(destination: GuideView(kind: .widgets)) { row("Add the widgets", symbol: "square.grid.2x2") }
                    NavigationLink(destination: GuideView(kind: .homeScreen)) { row("Set up the home screen", symbol: "iphone") }
                    NavigationLink(destination: GuideView(kind: .detox)) { row("Detox rules", symbol: "leaf") }
                } header: { Text("Guides") }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Still").font(Typo.bold(17))
                        Text("Verses: NIV, quoted under Biblica's 500-verse allowance. Made for an iPhone 7 on iOS 15.")
                            .font(Typo.regular(13)).foregroundColor(Ink.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Setup")
            .background(Ink.bg.ignoresSafeArea())
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ title: String, detail: String? = nil, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .frame(width: 24)
                .foregroundColor(Ink.primary)
            Text(title).font(Typo.semibold(16)).foregroundColor(Ink.primary)
            Spacer()
            if let detail { Text(detail).font(Typo.medium(15)).foregroundColor(Ink.secondary) }
        }
    }
}

// MARK: - Habits

struct HabitsEditor: View {
    @EnvironmentObject private var store: StillStore
    @State private var newQuestion = ""

    var body: some View {
        List {
            Section {
                ForEach(Array(store.state.habits.enumerated()), id: \.element.id) { index, habit in
                    HabitRow(habit: habit, slot: index + 1)
                }
                .onDelete { store.deleteHabits(at: $0) }
                .onMove { store.moveHabits(from: $0, to: $1) }
            } header: {
                Text("Order = widget slot")
            } footer: {
                Text("Each “Did I…?” widget shows one slot. Long-press the widget › Edit Widget › pick Habit 1–8. Answers reset every midnight.")
            }

            Section {
                HStack {
                    TextField("Did I read for 20 minutes?", text: $newQuestion)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .font(Typo.bold(15))
                        .disabled(newQuestion.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: { Text("New habit") }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Did I…")
        .toolbar { EditButton() }
    }

    private func add() {
        store.addHabit(newQuestion)
        newQuestion = ""
    }
}

struct HabitRow: View {
    @EnvironmentObject private var store: StillStore
    let habit: Habit
    let slot: Int
    @State private var text = ""
    @State private var auto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("\(slot)")
                    .font(Typo.bold(13))
                    .foregroundColor(Ink.inverse)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Ink.primary))
                TextField("Question", text: $text, onCommit: save)
                    .font(Typo.semibold(16))
            }
            Toggle("Ticks itself after 25+ min of focus", isOn: $auto)
                .font(Typo.regular(13))
                .foregroundColor(Ink.secondary)
                .onChange(of: auto) { _ in save() }
        }
        .padding(.vertical, 4)
        .onAppear { text = habit.question; auto = habit.autoFromFocus }
    }

    private func save() {
        var h = habit
        h.question = text.trimmingCharacters(in: .whitespaces).isEmpty ? habit.question : text
        h.autoFromFocus = auto
        if h != habit { store.updateHabit(h) }
    }
}

// MARK: - Countdowns

struct CountdownsEditor: View {
    @EnvironmentObject private var store: StillStore
    @State private var title = ""
    @State private var date = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()

    var body: some View {
        List {
            Section {
                if store.state.countdowns.isEmpty {
                    Text("Exams, college deadlines, the end of the detox…")
                        .foregroundColor(Ink.secondary)
                }
                ForEach(Array(store.state.countdowns.enumerated()), id: \.element.id) { i, cd in
                    HStack {
                        Text("\(i + 1)")
                            .font(Typo.bold(13))
                            .foregroundColor(Ink.inverse)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Ink.primary))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cd.title).font(Typo.semibold(16))
                            Text(Day.format(cd.date, "EEEdMMMyyyy")).font(Typo.regular(13)).foregroundColor(Ink.secondary)
                        }
                        Spacer()
                        Text("\(max(cd.daysLeft(), 0))d").font(Typo.condensed(24))
                    }
                }
                .onDelete { store.deleteCountdowns(at: $0) }
                .onMove { store.moveCountdowns(from: $0, to: $1) }
            } header: { Text("Order = widget slot") }

            Section {
                TextField("Title (e.g. Physics board exam)", text: $title)
                DatePicker("Date", selection: $date, displayedComponents: .date)
                Button("Add countdown") {
                    store.addCountdown(title, date)
                    title = ""
                }
                .font(Typo.bold(16))
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("New") }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Countdowns")
        .toolbar { EditButton() }
    }
}

// MARK: - Guides

struct GuideView: View {
    enum Kind { case widgets, homeScreen, detox }
    let kind: Kind

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 14) {
                        Text("\(i + 1)")
                            .font(Typo.bold(14))
                            .foregroundColor(Ink.inverse)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Ink.primary))
                        Text(step)
                            .font(Typo.regular(16))
                            .foregroundColor(Ink.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tile()
                }
            }
            .padding(Metric.gutter)
        }
        .pageBackground()
        .navigationTitle(title)
    }

    private var title: String {
        switch kind {
        case .widgets: return "Widgets"
        case .homeScreen: return "Home screen"
        case .detox: return "Detox rules"
        }
    }

    private var steps: [String] {
        switch kind {
        case .widgets:
            return [
                "Long-press an empty spot on the home screen until the icons jiggle, then tap + in the top-left.",
                "Scroll to Still. You'll find: Did I…?, Did I… (all), Today, Verse of the day, Quote, Date, Day progress, Clock, Countdown and Focus.",
                "For several Did I…? tiles like the reference, add the small one multiple times. Long-press each › Edit Widget › pick Habit 1, 2, 3…",
                "Tap a Did I…? widget to flip it. Still opens, marks it and shows Undo. Swipe home.",
                "iOS 15 can't put widgets on the lock screen and can't toggle inside the widget. Those need iOS 16/17, which this iPhone can't run."
            ]
        case .homeScreen:
            return [
                "Wallpaper: Light Mountain (grey dunes) on both home and lock screen, perspective zoom off.",
                "Page 1: Clock + Date + Today list + four apps you truly need. Nothing with a red badge.",
                "Page 2: Did I… tiles and Verse. That's where you check in at night.",
                "Move everything else to the App Library (long-press › Remove App › Remove from Home Screen).",
                "Icons: with SnowBoard, apply the Still Mono theme. Without it, use Shortcuts › Open App › Add to Home Screen with the PNGs from the icon pack.",
                "Settings › Notifications: turn off everything except Phone, Messages, Relay (DMs) and Still."
            ]
        case .detox:
            return [
                "Default to no. A new app has to earn its place on this phone.",
                "Slack lives in Relay: DMs and a few channels only. Check it at set times, not on every buzz.",
                "News once a day in Edition. When it says “That's today.”, you're done.",
                "Think out loud in Murmur instead of reaching for a feed.",
                "Deep work first. Start a Focus block before opening anything with messages in it.",
                "Night: tick your Did I… tiles, read the verse, phone off the bed."
            ]
        }
    }
}
