import SwiftUI

enum HomeSheet: String, Identifiable {
    case write, settings, lookback
    var id: String { rawValue }
}

struct MurmurHomeView: View {
    @EnvironmentObject var store: JournalStore

    @State private var recording = false
    @State private var sheet: HomeSheet?
    @State private var searching = false
    @State private var query = ""

    private var prompt: String { MurmurPrompts.today() }

    private var filtered: [JournalEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.entries }
        return store.entries.filter { e in
            e.title.lowercased().contains(q)
                || e.transcript.lowercased().contains(q)
                || e.reflection.lowercased().contains(q)
                || e.tags.contains { $0.contains(q) }
        }
    }

    private struct DayGroup: Identifiable {
        let id: String
        let date: Date
        let items: [JournalEntry]
    }

    private var groups: [DayGroup] {
        let grouped = Dictionary(grouping: filtered) { Day.key($0.created) }
        return grouped
            .map { key, value in
                DayGroup(id: key, date: value.first?.created ?? Date(), items: value.sorted { $0.created > $1.created })
            }
            .sorted { $0.id > $1.id }
    }

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        header
                        if searching { searchField }
                        if !searching || query.isEmpty {
                            promptTile
                            if !store.entries.isEmpty { weekTile }
                        }
                        timeline
                        Color.clear.frame(height: 130)
                    }
                    .padding(.horizontal, Metric.gutter)
                }
                bottomBar
            }
            .pageBackground()
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .fullScreenCover(isPresented: $recording) {
            RecordView(prompt: prompt)
                .environmentObject(store)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .write: WriteView(prompt: prompt).environmentObject(store)
            case .settings: MurmurSettingsView().environmentObject(store)
            case .lookback: LookbackView().environmentObject(store)
            }
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Day.format(Date(), "EEEEdMMMM").uppercased())
                    .font(Typo.semibold(12))
                    .tracking(1.2)
                    .foregroundColor(Ink.secondary)
                Text("Murmur")
                    .font(Typo.display(34))
                    .foregroundColor(Ink.primary)
            }
            Spacer()
            CircleIconButton(systemImage: searching ? "xmark" : "magnifyingglass", size: 38, filled: false) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    searching.toggle()
                    if !searching { query = "" }
                }
            }
            CircleIconButton(systemImage: "gearshape", size: 38, filled: false) { sheet = .settings }
        }
        .padding(.top, 12)
    }

    private var searchField: some View {
        FieldBox {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Ink.secondary)
                TextField("Search your notes", text: $query)
                    .disableAutocorrection(true)
                    .textInputAutocapitalization(.never)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var promptTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Today's prompt")
                    .font(Typo.semibold(13))
                    .foregroundColor(Ink.secondary)
                Spacer()
                streakLabel
            }
            Text(prompt)
                .font(Typo.serif(22, .medium))
                .foregroundColor(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
            Button { sheet = .write } label: {
                HStack(spacing: 6) {
                    Image(systemName: "pencil")
                    Text("Write instead")
                }
                .font(Typo.semibold(14))
                .foregroundColor(Ink.primary)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Capsule().fill(Ink.fill))
            }
            .pressable()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile()
    }

    private var streakLabel: some View {
        let n = store.streak
        return HStack(spacing: 4) {
            Image(systemName: store.wroteToday ? "flame.fill" : "flame")
            Text(n == 1 ? "1 day" : "\(n) days")
        }
        .font(Typo.bold(13))
        .foregroundColor(n > 0 ? Ink.primary : Ink.tertiary)
    }

    private var weekTile: some View {
        Button { sheet = .lookback } label: {
            HStack(spacing: 14) {
                Image(systemName: "calendar")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Ink.primary)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your week")
                        .font(Typo.bold(17))
                        .foregroundColor(Ink.primary)
                    Text(store.lookback?.themes.prefix(3).joined(separator: " · ") ?? "Look back on the last seven days")
                        .font(Typo.regular(14))
                        .foregroundColor(Ink.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Ink.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tile()
        }
        .pressable()
    }

    @ViewBuilder
    private var timeline: some View {
        if store.entries.isEmpty {
            EmptyState(title: "Nothing here yet",
                       message: "Tap the microphone and talk for a minute. Murmur turns it into a journal entry with a short reflection.",
                       systemImage: "waveform")
                .padding(.top, 20)
        } else if filtered.isEmpty {
            EmptyState(title: "No matches", message: "Nothing mentions \"\(query)\".", systemImage: "magnifyingglass")
        } else {
            ForEach(groups) { group in
                Text(MurmurFormat.dayHeader(group.date))
                    .font(Typo.bold(15))
                    .foregroundColor(Ink.primary)
                    .padding(.top, 10)
                ForEach(group.items) { entry in
                    NavigationLink(destination: EntryDetailView(id: entry.id).environmentObject(store)) {
                        EntryRow(entry: entry)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            Spacer()
            RecordButton { recording = true }
            Spacer()
        }
        .padding(.bottom, 24)
        .padding(.top, 30)
        .background(
            LinearGradient(colors: [Ink.bg.opacity(0), Ink.bg, Ink.bg], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }
}

struct EntryRow: View {
    let entry: JournalEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: entry.kind == .voice ? "waveform" : "text.alignleft")
                Text(Day.format(entry.created, "jmm"))
                if entry.kind == .voice, entry.duration > 0 {
                    Text("·")
                    Text(MurmurFormat.duration(entry.duration))
                }
                Spacer()
                if entry.mood != nil { MoodDots(mood: entry.mood, size: 6) }
            }
            .font(Typo.medium(12))
            .foregroundColor(Ink.secondary)

            Text(entry.displayTitle)
                .font(Typo.bold(18))
                .foregroundColor(Ink.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)

            if entry.status == .processing {
                MurmurWorking(text: entry.kind == .voice ? "Transcribing and reflecting…" : "Reflecting…")
            } else if entry.status == .failed {
                Text("Couldn't transcribe. Tap to retry.")
                    .font(Typo.medium(14))
                    .foregroundColor(Ink.secondary)
            } else if !entry.preview.isEmpty {
                Text(entry.preview)
                    .font(Typo.regular(15))
                    .foregroundColor(Ink.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }

            if !entry.tags.isEmpty { MurmurTagLine(tags: entry.tags) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile()
    }
}
