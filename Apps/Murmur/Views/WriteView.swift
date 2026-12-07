import SwiftUI

/// Typed journal entry. Saved entries get the same reflection as voice notes.
struct WriteView: View {
    let prompt: String

    @EnvironmentObject var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var canSave: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text(prompt)
                    .font(Typo.serif(19, .medium))
                    .foregroundColor(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Start anywhere…")
                            .font(Typo.regular(18))
                            .foregroundColor(Ink.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                    }
                    TextEditor(text: $text)
                        .font(Typo.regular(18))
                        .foregroundColor(Ink.primary)
                        .focused($focused)
                }
                .padding(12)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: Metric.radius, style: .continuous).fill(Ink.card))

                Text("\(text.split { $0 == " " || $0 == "\n" }.count) words")
                    .font(Typo.medium(12))
                    .foregroundColor(Ink.secondary)
            }
            .padding(Metric.gutter)
            .pageBackground()
            .navigationTitle("Write")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(Ink.secondary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        store.addWritten(text: text, prompt: prompt)
                        Haptics.success()
                        dismiss()
                    }
                    .font(Typo.bold(17))
                    .foregroundColor(canSave ? Ink.primary : Ink.tertiary)
                    .disabled(!canSave)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focused = true }
            }
        }
        .navigationViewStyle(.stack)
    }
}
