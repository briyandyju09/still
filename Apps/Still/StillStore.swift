import SwiftUI
import WidgetKit
import UserNotifications

@MainActor
final class StillStore: ObservableObject {
    @Published private(set) var state: StillState
    @Published var toast: Toast? = nil

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let value: String
        var undo: (() -> Void)? = nil
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    init() {
        var s = StillStorage.load()
        s.prune()
        state = s
    }

    private func mutate(_ change: (inout StillState) -> Void) {
        var s = state
        change(&s)
        state = s
        StillStorage.save(s)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Habits

    func isChecked(_ habit: Habit) -> Bool { state.checkedAt(habit) != nil }

    func toggle(_ habit: Habit, announce: Bool = false) {
        let now = !isChecked(habit)
        mutate { $0.setChecked(habit.id, now) }
        now ? Haptics.success() : Haptics.tap()
        if announce {
            show(Toast(title: habit.question, value: now ? "YES" : "NO", undo: { [weak self] in
                self?.mutate { $0.setChecked(habit.id, !now) }
            }))
        }
    }

    func toggleHabit(id: UUID) {
        guard let h = state.habits.first(where: { $0.id == id }) else { return }
        toggle(h, announce: true)
    }

    func addHabit(_ question: String) {
        var q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if !q.hasSuffix("?") { q += "?" }
        if !q.lowercased().hasPrefix("did i") { q = "Did I " + q.prefix(1).lowercased() + q.dropFirst() }
        mutate { $0.habits.append(Habit(question: q)) }
    }

    func updateHabit(_ habit: Habit) {
        mutate { s in
            if let i = s.habits.firstIndex(where: { $0.id == habit.id }) { s.habits[i] = habit }
        }
    }

    func deleteHabits(at offsets: IndexSet) { mutate { $0.habits.remove(atOffsets: offsets) } }
    func moveHabits(from: IndexSet, to: Int) { mutate { $0.habits.move(fromOffsets: from, toOffset: to) } }

    // MARK: Tasks

    func addTask(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate { $0.tasks.append(TodayTask(title: t)) }
        Haptics.tap()
    }

    func toggleTask(id: UUID) {
        mutate { s in
            guard let i = s.tasks.firstIndex(where: { $0.id == id }) else { return }
            s.tasks[i].doneAt = s.tasks[i].doneAt == nil ? Date() : nil
        }
        Haptics.tap()
    }

    func deleteTask(id: UUID) { mutate { $0.tasks.removeAll { $0.id == id } } }

    func renameTask(id: UUID, to title: String) {
        mutate { s in
            if let i = s.tasks.firstIndex(where: { $0.id == id }) { s.tasks[i].title = title }
        }
    }

    // MARK: Countdowns

    func addCountdown(_ title: String, _ date: Date) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate { $0.countdowns.append(Countdown(title: t, date: date)) }
    }

    func updateCountdown(_ c: Countdown) {
        mutate { s in if let i = s.countdowns.firstIndex(where: { $0.id == c.id }) { s.countdowns[i] = c } }
    }

    func deleteCountdowns(at offsets: IndexSet) { mutate { $0.countdowns.remove(atOffsets: offsets) } }
    func moveCountdowns(from: IndexSet, to: Int) { mutate { $0.countdowns.move(fromOffsets: from, toOffset: to) } }

    // MARK: Preferences

    func setShowVerse(_ on: Bool) { mutate { $0.showVerseOnToday = on } }
    func setShowQuote(_ on: Bool) { mutate { $0.showQuoteOnToday = on } }

    // MARK: Focus

    private let focusNotificationID = "still.focus.end"

    func startFocus(minutes: Int, label: String) {
        let now = Date()
        let t = FocusTimer(startedAt: now, endsAt: now.addingTimeInterval(TimeInterval(minutes * 60)),
                           label: label.trimmingCharacters(in: .whitespacesAndNewlines))
        mutate { $0.timer = t }
        scheduleEndNotification(t)
        Haptics.thud()
    }

    func pauseFocus() {
        guard var t = state.timer, t.pausedRemaining == nil else { return }
        t.pausedRemaining = max(0, t.endsAt.timeIntervalSinceNow)
        mutate { $0.timer = t }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [focusNotificationID])
    }

    func resumeFocus() {
        guard var t = state.timer, let left = t.pausedRemaining else { return }
        let elapsed = t.endsAt.timeIntervalSince(t.startedAt) - left
        t.endsAt = Date().addingTimeInterval(left)
        t.startedAt = t.endsAt.addingTimeInterval(-(elapsed + left))
        t.pausedRemaining = nil
        mutate { $0.timer = t }
        scheduleEndNotification(t)
    }

    /// Ends the timer early, logging the time actually spent (if at least 5 minutes).
    func stopFocus() {
        guard let t = state.timer else { return }
        let total = t.endsAt.timeIntervalSince(t.startedAt)
        let left = t.pausedRemaining ?? max(0, t.endsAt.timeIntervalSinceNow)
        let spent = Int(((total - left) / 60).rounded(.down))
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [focusNotificationID])
        finish(t, minutes: spent)
    }

    /// Call when the app becomes active or every tick: completes a timer that ran out.
    func checkFocus(now: Date = Date()) {
        guard let t = state.timer, t.pausedRemaining == nil, now >= t.endsAt else { return }
        finish(t, minutes: t.planned)
        Haptics.success()
    }

    private func finish(_ t: FocusTimer, minutes: Int) {
        mutate { s in
            s.timer = nil
            if minutes >= 5 {
                s.sessions.append(FocusSession(start: t.startedAt, minutes: minutes, label: t.label))
            }
            if minutes >= 25 {
                for h in s.habits where h.autoFromFocus { s.setChecked(h.id, true) }
            }
        }
        if minutes >= 5 {
            show(Toast(title: t.label.isEmpty ? "Focus session" : t.label, value: "\(minutes) min"))
        }
    }

    private func scheduleEndNotification(_ t: FocusTimer) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Focus done"
            content.body = t.label.isEmpty ? "\(t.planned) minutes. Stand up, breathe, drink water."
                                           : "\(t.planned) minutes on \(t.label). Nice."
            content.sound = .default
            let interval = max(1, t.endsAt.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: "still.focus.end", content: content, trigger: trigger))
        }
    }

    // MARK: Toast

    func show(_ t: Toast) {
        toast = t
        let id = t.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.toast?.id == id { withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil } }
        }
    }

    func reload() {
        state = StillStorage.load()
        checkFocus()
    }
}
