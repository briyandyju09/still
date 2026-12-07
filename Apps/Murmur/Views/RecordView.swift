import SwiftUI
import UIKit

/// Full-screen capture: record → stop → the new entry opens right here while it processes.
struct RecordView: View {
    let prompt: String

    @EnvironmentObject var store: JournalStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = MurmurRecorder()

    @State private var entryID = UUID()
    @State private var savedID: UUID?
    @State private var confirmDiscard = false

    var body: some View {
        Group {
            if let savedID {
                NavigationView {
                    EntryDetailView(id: savedID, onDelete: { dismiss() })
                        .environmentObject(store)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Done") { dismiss() }
                                    .font(Typo.bold(17))
                                    .foregroundColor(Ink.primary)
                            }
                        }
                }
                .navigationViewStyle(.stack)
            } else {
                capture
            }
        }
        .task { await recorder.start(id: entryID) }
        .onDisappear {
            if recorder.isActive { recorder.discard() }
        }
    }

    // MARK: Capture

    private var capture: some View {
        VStack(spacing: 0) {
            HStack {
                Button(recorder.isActive && recorder.elapsed > 3 ? "Discard" : "Cancel") {
                    if recorder.isActive && recorder.elapsed > 3 {
                        confirmDiscard = true
                    } else {
                        recorder.discard()
                        dismiss()
                    }
                }
                .font(Typo.semibold(16))
                .foregroundColor(Ink.secondary)
                Spacer()
                statusLabel
            }
            .padding(.horizontal, Metric.gutter)
            .padding(.top, 14)

            Spacer(minLength: 20)

            Text(prompt)
                .font(Typo.serif(21, .medium))
                .foregroundColor(Ink.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 20)

            content

            Spacer(minLength: 20)

            controls
                .padding(.bottom, 36)
        }
        .pageBackground()
        .confirmationDialog("Discard this recording?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                recorder.discard()
                dismiss()
            }
            Button("Keep recording", role: .cancel) {}
        }
    }

    private var statusLabel: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(recorder.state == .recording ? Ink.primary : Ink.tertiary)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(Typo.semibold(13))
                .foregroundColor(Ink.secondary)
        }
    }

    private var statusText: String {
        switch recorder.state {
        case .recording: return "Recording"
        case .paused: return recorder.interrupted ? "Paused (interrupted)" : "Paused"
        case .needsPermission: return "Waiting for mic"
        case .denied: return "No mic access"
        case .failed: return "Problem"
        default: return ""
        }
    }

    @ViewBuilder
    private var content: some View {
        switch recorder.state {
        case .denied:
            VStack(spacing: 16) {
                EmptyState(title: "Microphone is off",
                           message: "Allow Murmur to use the microphone in Settings to record voice notes.",
                           systemImage: "mic.slash")
                PillButton(title: "Open Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .padding(.horizontal, 40)
            }
        case .failed(let message):
            VStack(spacing: 16) {
                ErrorBanner(message: message)
                    .padding(.horizontal, Metric.gutter)
                if recorder.fileURL != nil {
                    PillButton(title: "Save what I have", systemImage: "tray.and.arrow.down") { finish() }
                        .padding(.horizontal, 40)
                }
            }
        default:
            VStack(spacing: 22) {
                Text(MurmurFormat.duration(recorder.elapsed))
                    .font(Typo.condensed(76))
                    .monospacedDigit()
                    .foregroundColor(Ink.primary)
                MurmurWaveform(levels: recorder.levels, active: recorder.state == .recording)
                    .frame(height: 64)
                    .padding(.horizontal, 28)
                if recorder.elapsed > 600 {
                    Text("Long note. Transcribing will take a little longer.")
                        .font(Typo.medium(13))
                        .foregroundColor(Ink.secondary)
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 44) {
            CircleIconButton(systemImage: recorder.state == .paused ? "play.fill" : "pause.fill",
                             size: 58, filled: false) {
                recorder.toggle()
            }
            .opacity(recorder.isActive ? 1 : 0.3)
            .disabled(!recorder.isActive)

            Button(action: finish) {
                ZStack {
                    Circle()
                        .fill(Ink.primary)
                        .frame(width: 84, height: 84)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Ink.inverse)
                        .frame(width: 26, height: 26)
                }
            }
            .pressable()
            .opacity(recorder.isActive ? 1 : 0.3)
            .disabled(!recorder.isActive)
            .accessibilityLabel(Text("Stop and save"))

            // Balances the layout.
            Color.clear.frame(width: 58, height: 58)
        }
    }

    private func finish() {
        guard let result = recorder.stop() else {
            recorder.discard()
            dismiss()
            return
        }
        store.addVoice(id: entryID, url: result.url, duration: result.duration, prompt: prompt)
        withAnimation(.easeInOut(duration: 0.25)) { savedID = entryID }
    }
}
