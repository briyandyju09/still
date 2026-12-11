import SwiftUI

struct TodayScreen: View {
    @EnvironmentObject private var store: StillStore
    @Binding var focusAdd: Bool
    @State private var newTask = ""
    @FocusState private var addFocused: Bool
    @State private var editing: TodayTask? = nil

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if store.state.showVerseOnToday { verseTile }
                    habitsGrid
                    todayList
                    if !store.state.countdowns.isEmpty { countdownRow }
                    if store.state.showQuoteOnToday { quoteBlock }
                    AppShelf()
                    Color.clear.frame(height: 12)
                }
                .padding(.horizontal, Metric.gutter)
                .padding(.top, 8)
            }
            .pageBackground()
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onChange(of: focusAdd) { want in
            if want { addFocused = true; focusAdd = false }
        }
        .sheet(item: $editing) { task in
            TaskEditSheet(task: task)
                .environmentObject(store)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Day.format(Date(), "EEEE"))
                    .font(Typo.semibold(15))
                    .foregroundColor(Ink.secondary)
                (Text(Day.format(Date(), "d")).foregroundColor(Ink.primary)
                 + Text(" " + Day.format(Date(), "MMMM")).foregroundColor(Ink.secondary))
                    .font(Typo.display(34))
            }
            Spacer()
            DayPercent()
        }
        .padding(.top, 8)
    }

    // MARK: Verse

    private var verseTile: some View {
        let v = Daily.verse()
        return VStack(alignment: .leading, spacing: 10) {
            Text(v.text)
                .font(Typo.serif(18))
                .foregroundColor(Ink.primary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(v.ref) · NIV")
                .font(Typo.bold(12))
                .foregroundColor(Ink.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile(padding: 18)
        .contextMenu {
            Button { UIPasteboard.general.string = "\(v.text) (\(v.ref), NIV)" } label: {
                Label("Copy verse", systemImage: "doc.on.doc")
            }
        }
    }

    // MARK: Did I

    private var habitsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Did I…")
            if store.state.habits.isEmpty {
                Text("Add habits in Setup.")
                    .font(Typo.medium(15)).foregroundColor(Ink.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tile()
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(store.state.habits) { habit in
                        HabitTile(habit: habit,
                                  checkedAt: store.state.checkedAt(habit),
                                  streak: store.state.streak(habit)) {
                            store.toggle(habit)
                        }
                    }
                }
            }
        }
    }

    // MARK: Today list

    private var todayList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Today")
                let left = store.state.todayTasks.filter { !$0.done }.count
                if left > 0 {
                    Text("\(left) left").font(Typo.semibold(13)).foregroundColor(Ink.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(store.state.todayTasks) { task in
                    Button { store.toggleTask(id: task.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(task.done ? Ink.secondary : Ink.primary)
                            Text(task.title)
                                .font(Typo.bold(20))
                                .strikethrough(task.done, color: Ink.secondary)
                                .foregroundColor(task.done ? Ink.secondary : Ink.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { editing = task } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { store.deleteTask(id: task.id) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Ink.tertiary)
                        .frame(width: 20)
                    TextField("Add one thing", text: $newTask)
                        .font(Typo.bold(20))
                        .foregroundColor(Ink.primary)
                        .focused($addFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            store.addTask(newTask)
                            newTask = ""
                        }
                }
                .padding(.vertical, 10)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: Metric.radius, style: .continuous).fill(Ink.card))
            if store.state.todayTasks.count > 5 {
                Text("Keep it short. Three things done beats ten things listed.")
                    .font(Typo.regular(13)).foregroundColor(Ink.secondary)
            }
        }
    }

    // MARK: Countdowns

    private var countdownRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Countdowns")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(store.state.countdowns) { cd in
                        let d = cd.daysLeft()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cd.title)
                                .font(Typo.bold(14)).foregroundColor(Ink.secondary).lineLimit(1)
                            HStack(alignment: .lastTextBaseline, spacing: 5) {
                                Text(d > 0 ? "\(d)" : (d == 0 ? "TODAY" : "DONE"))
                                    .font(d > 0 ? Typo.condensed(44) : Typo.black(26))
                                    .foregroundColor(Ink.primary)
                                if d > 0 { Text(d == 1 ? "day" : "days").font(Typo.bold(14)).foregroundColor(Ink.primary) }
                            }
                            Text(Day.format(cd.date, "EEEdMMM")).font(Typo.medium(12)).foregroundColor(Ink.secondary)
                        }
                        .frame(width: 138, alignment: .leading)
                        .tile()
                    }
                }
            }
        }
    }

    // MARK: Quote

    private var quoteBlock: some View {
        let q = Daily.quote()
        return VStack(alignment: .leading, spacing: 8) {
            Text("\u{201C}\(q.text)\u{201D}")
                .font(Typo.serif(17))
                .foregroundColor(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text(q.author)
                .font(Typo.bold(12))
                .foregroundColor(Ink.secondary)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }
}

// MARK: - Pieces

struct HabitTile: View {
    let habit: Habit
    let checkedAt: Date?
    let streak: Int
    let action: () -> Void

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM, HH:mm"
        return f
    }()

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(habit.question)
                    .font(Typo.bold(15))
                    .foregroundColor(Ink.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
                Text(checkedAt == nil ? "NO" : "YES")
                    .font(Typo.black(40))
                    .foregroundColor(Ink.primary)
                    .animation(nil, value: checkedAt)
                HStack(spacing: 4) {
                    if let at = checkedAt {
                        Image(systemName: "clock").font(.system(size: 11, weight: .medium))
                        Text(Self.stamp.string(from: at))
                    } else if streak > 0 {
                        Text("\(streak)-day streak")
                    } else {
                        Text("Tap to mark")
                    }
                }
                .font(Typo.medium(12))
                .foregroundColor(checkedAt == nil && streak == 0 ? Ink.tertiary : Ink.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tile()
        }
        .pressable()
    }
}

struct DayPercent: View {
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 60)) { ctx in
            let start = Calendar.current.startOfDay(for: ctx.date)
            let pct = Int(ctx.date.timeIntervalSince(start) / 864)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(pct)%").font(Typo.bold(22)).foregroundColor(Ink.primary)
                Text("of today gone").font(Typo.medium(11)).foregroundColor(Ink.secondary)
            }
        }
    }
}

/// Quiet launcher for the rest of the Still suite (no badges, no counts).
struct AppShelf: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let url: String
    }

    private let items = [
        Item(id: "edition", title: "Edition", symbol: "newspaper", url: "edition://"),
        Item(id: "murmur", title: "Murmur", symbol: "waveform", url: "murmur://"),
        Item(id: "relay", title: "Relay", symbol: "number", url: "relay://"),
        Item(id: "ask", title: "Ask", symbol: "sparkle", url: "ask://"),
        Item(id: "pane", title: "Pane", symbol: "globe", url: "pane://")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Elsewhere")
            HStack(spacing: 12) {
                ForEach(items) { item in
                    Button {
                        if let url = URL(string: item.url) { UIApplication.shared.open(url) }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(Ink.primary)
                                .frame(width: 56, height: 56)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
                            Text(item.title).font(Typo.medium(12)).foregroundColor(Ink.primary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .pressable()
                }
            }
        }
    }
}

struct TaskEditSheet: View {
    @EnvironmentObject private var store: StillStore
    @Environment(\.dismiss) private var dismiss
    let task: TodayTask
    @State private var title = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                FieldBox { TextField("Task", text: $title) }
                PillButton(title: "Save") {
                    store.renameTask(id: task.id, to: title)
                    dismiss()
                }
                Spacer()
            }
            .padding(Metric.gutter)
            .pageBackground()
            .navigationTitle("Rename")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear { title = task.title }
    }
}
