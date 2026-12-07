import SwiftUI

struct EntryDetailView: View {
    let id: UUID
    var onDelete: (() -> Void)? = nil

    @EnvironmentObject var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var player = MurmurPlayer()

    @State private var showTranscript = false
    @State private var editingTranscript = false
    @State private var confirmDelete = false
    @State private var sharing = false

    private var entry: JournalEntry? { store.entry(id) }

    var body: some View {
        Group {
            if let entry {
                content(entry)
            } else {
                EmptyState(title: "Entry deleted", systemImage: "trash")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .pageBackground()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(false)
        .onAppear {
            if let e = entry {
                player.load(store.audioURL(for: e))
                if e.kind == .written || e.reflection.isEmpty { showTranscript = true }
            }
        }
        .onDisappear {
            player.stop()
            store.saveNow()
        }
    }

    // MARK: Layout

    private func content(_ e: JournalEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                meta(e)
                titleField(e)

                if e.status == .processing {
                    MurmurWorking(text: e.kind == .voice ? "Listening back and reflecting…" : "Reflecting…")
                        .padding(.vertical, 4)
                }
                if let note = e.note, !note.isEmpty, e.status != .processing {
                    Text(note)
                        .font(Typo.medium(13))
                        .foregroundColor(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !e.reflection.isEmpty { reflectionTile(e) }

                if e.kind == .voice, e.audioFile != nil { playerTile }

                if !e.tags.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(e.tags, id: \.self) { Chip(text: "#\($0)") }
                    }
                }

                transcriptSection(e)

                actions(e)

                if let prompt = e.prompt, !prompt.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Prompt that day")
                        Text(prompt)
                            .font(Typo.serif(15))
                            .foregroundColor(Ink.secondary)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.horizontal, Metric.gutter)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .pageBackground()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                    .foregroundColor(Ink.primary)
            }
        }
        .sheet(isPresented: $sharing) {
            MurmurShareSheet(items: [e.markdown])
        }
        .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                player.stop()
                store.delete(id)
                if let onDelete { onDelete() } else { dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(e.kind == .voice ? "The recording and transcript will be removed." : "This can't be undone.")
        }
    }

    private func meta(_ e: JournalEntry) -> some View {
        HStack(spacing: 10) {
            Text(Day.format(e.created, "EEEEdMMMM jmm"))
                .font(Typo.semibold(13))
                .foregroundColor(Ink.secondary)
            Spacer()
            MoodDots(mood: e.mood, size: 11) { picked in
                store.mutate(id) { $0.mood = picked }
            }
        }
    }

    private func titleField(_ e: JournalEntry) -> some View {
        TextField(e.displayTitle, text: Binding(
            get: { store.entry(id)?.title ?? "" },
            set: { new in store.mutate(id) { $0.title = new } }
        ))
        .font(Typo.display(28))
        .foregroundColor(Ink.primary)
        .disableAutocorrection(false)
    }

    private func reflectionTile(_ e: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reflection")
                .font(Typo.semibold(13))
                .foregroundColor(Ink.secondary)
            Text(e.reflection)
                .font(Typo.serif(19))
                .foregroundColor(Ink.primary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !e.question.isEmpty {
                Rectangle().fill(Ink.hairline).frame(height: 1)
                Text(e.question)
                    .font(Typo.bold(17))
                    .foregroundColor(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tile(padding: 20)
    }

    private var playerTile: some View {
        VStack(spacing: 10) {
            if let err = player.loadError {
                Text(err)
                    .font(Typo.medium(14))
                    .foregroundColor(Ink.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 14) {
                    CircleIconButton(systemImage: player.isPlaying ? "pause.fill" : "play.fill", size: 44) {
                        player.toggle()
                    }
                    VStack(spacing: 4) {
                        Slider(value: $player.current, in: 0...max(player.duration, 0.1),
                               onEditingChanged: { editing in
                                   if editing { player.beginScrub() } else { player.endScrub() }
                               })
                        .accentColor(Ink.primary)
                        HStack {
                            Text(MurmurFormat.duration(player.current))
                            Spacer()
                            Text(MurmurFormat.duration(player.duration))
                        }
                        .font(Typo.medium(12))
                        .monospacedDigit()
                        .foregroundColor(Ink.secondary)
                    }
                }
            }
        }
        .tile(padding: 14, radius: Metric.smallRadius)
    }

    private func transcriptSection(_ e: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showTranscript.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(e.kind == .voice ? "Transcript" : "Entry")
                            .font(Typo.bold(17))
                        Image(systemName: showTranscript ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundColor(Ink.primary)
                }
                Spacer()
                if showTranscript && !e.transcript.isEmpty {
                    Button(editingTranscript ? "Done" : "Edit") {
                        editingTranscript.toggle()
                        if !editingTranscript { store.saveNow() }
                    }
                    .font(Typo.semibold(15))
                    .foregroundColor(Ink.primary)
                }
            }
            if showTranscript {
                if e.transcript.isEmpty {
                    Text(e.status == .processing ? "Working on it…" : "No transcript.")
                        .font(Typo.regular(15))
                        .foregroundColor(Ink.secondary)
                } else if editingTranscript {
                    TextEditor(text: Binding(
                        get: { store.entry(id)?.transcript ?? "" },
                        set: { new in store.mutate(id) { $0.transcript = new } }
                    ))
                    .font(Typo.regular(16))
                    .foregroundColor(Ink.primary)
                    .frame(minHeight: 220)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: Metric.smallRadius, style: .continuous).fill(Ink.card))
                } else {
                    Text(e.transcript)
                        .font(Typo.regular(16))
                        .foregroundColor(Ink.primary)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tile()
                }
            }
        }
    }

    private func actions(_ e: JournalEntry) -> some View {
        VStack(spacing: 10) {
            switch e.status {
            case .failed:
                PillButton(title: "Try again", systemImage: "arrow.clockwise") {
                    Task { await store.process(id) }
                }
            case .needsReflection:
                PillButton(title: "Reflect", systemImage: "sparkles") {
                    Task { await store.reflect(id) }
                }
            case .ready:
                if !e.transcript.isEmpty {
                    PillButton(title: "Reflect again", systemImage: "arrow.triangle.2.circlepath", style: .secondary) {
                        Task { await store.reflect(id) }
                    }
                }
            case .processing:
                EmptyView()
            }
            PillButton(title: "Delete", systemImage: "trash", style: .secondary) { confirmDelete = true }
        }
        .padding(.top, 8)
    }
}
