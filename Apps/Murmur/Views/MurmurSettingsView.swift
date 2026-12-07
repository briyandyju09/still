import SwiftUI

struct MurmurSettingsView: View {
    @EnvironmentObject var store: JournalStore
    @Environment(\.dismiss) private var dismiss

    @AppStorage(JournalStore.onDeviceOnlyKey) private var onDeviceOnly = false
    @AppStorage(JournalStore.reflectionsOffKey) private var reflectionsOff = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    AIKeySection()
                        .tile()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel("Privacy")
                        Toggle(isOn: $onDeviceOnly) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Transcribe with Apple speech").font(Typo.semibold(16)).foregroundColor(Ink.primary)
                                Text("Audio never goes to Hack Club AI. Only the text is sent for a reflection. Less accurate on long notes.")
                                    .font(Typo.regular(13)).foregroundColor(Ink.secondary)
                            }
                        }
                        Rectangle().fill(Ink.hairline).frame(height: 1)
                        Toggle(isOn: Binding(get: { !reflectionsOff }, set: { reflectionsOff = !$0 })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AI reflections").font(Typo.semibold(16)).foregroundColor(Ink.primary)
                                Text("Off = nothing leaves this iPhone except Apple speech transcription. You can still tap Reflect on any entry.")
                                    .font(Typo.regular(13)).foregroundColor(Ink.secondary)
                            }
                        }
                    }
                    .toggleStyle(SwitchToggleStyle(tint: Ink.primary))
                    .tile()

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Your journal")
                        row("Entries", "\(store.entries.count)")
                        row("Streak", store.streak == 1 ? "1 day" : "\(store.streak) days")
                        row("Spoken", "\(spokenMinutes) min")
                        Text("Stored in Files › On My iPhone › Murmur. Audio is in the audio folder; entries.json holds the text.")
                            .font(Typo.regular(13))
                            .foregroundColor(Ink.secondary)
                            .padding(.top, 4)
                    }
                    .tile()

                    let pending = store.entries.filter { $0.status == .needsReflection || $0.status == .failed }
                    if !pending.isEmpty {
                        PillButton(title: "Process \(pending.count) waiting \(pending.count == 1 ? "entry" : "entries")",
                                   systemImage: "sparkles") {
                            Task { for e in pending { await store.process(e.id) } }
                        }
                    }
                }
                .padding(Metric.gutter)
            }
            .pageBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(Typo.bold(17))
                        .foregroundColor(Ink.primary)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var spokenMinutes: Int {
        let total = store.entries.reduce(0.0) { $0 + $1.duration }
        return Int((total / 60).rounded())
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(Typo.regular(16)).foregroundColor(Ink.primary)
            Spacer()
            Text(value).font(Typo.semibold(16)).foregroundColor(Ink.secondary)
        }
    }
}
