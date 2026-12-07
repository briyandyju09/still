import SwiftUI
import UIKit

/// Minimal bar waveform: rounded bars, newest on the right.
struct MurmurWaveform: View {
    let levels: [CGFloat]
    var active: Bool = true

    var body: some View {
        GeometryReader { geo in
            let count = max(levels.count, 1)
            let spacing: CGFloat = 4
            let barWidth = max(2, (geo.size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Capsule()
                        .fill(active ? Ink.primary : Ink.tertiary)
                        .frame(width: barWidth, height: max(barWidth, geo.size.height * level))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.linear(duration: 0.08), value: levels)
        }
    }
}

/// Five dots; filled up to the mood level. Tappable when `onPick` is set.
struct MoodDots: View {
    let mood: MurmurMood?
    var size: CGFloat = 10
    var onPick: ((MurmurMood?) -> Void)? = nil

    var body: some View {
        HStack(spacing: size * 0.7) {
            ForEach(MurmurMood.allCases) { m in
                let filled = (mood?.level ?? 0) >= m.level
                Circle()
                    .fill(filled ? Ink.primary : Ink.tertiary.opacity(0.6))
                    .frame(width: size, height: size)
                    .contentShape(Rectangle().inset(by: -6))
                    .onTapGesture {
                        guard let onPick else { return }
                        Haptics.tap()
                        onPick(mood == m ? nil : m)
                    }
                    .accessibilityLabel(Text(m.label))
            }
        }
    }
}

/// Small grey "#tag" line used in timeline rows.
struct MurmurTagLine: View {
    let tags: [String]
    var body: some View {
        Text(tags.map { "#\($0)" }.joined(separator: "  "))
            .font(Typo.medium(12))
            .foregroundColor(Ink.secondary)
            .lineLimit(1)
    }
}

/// Spinner + label used while an entry is being transcribed or reflected.
struct MurmurWorking: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: Ink.secondary))
                .scaleEffect(0.8)
            Text(text)
                .font(Typo.medium(13))
                .foregroundColor(Ink.secondary)
        }
    }
}

/// UIActivityViewController for sharing Markdown text.
struct MurmurShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Big round black record button.
struct RecordButton: View {
    var size: CGFloat = 84
    var action: () -> Void

    var body: some View {
        Button(action: { Haptics.thud(); action() }) {
            ZStack {
                Circle()
                    .fill(Ink.primary)
                    .frame(width: size, height: size)
                    .shadow(color: Color.black.opacity(0.18), radius: 14, x: 0, y: 8)
                Image(systemName: "mic.fill")
                    .font(.system(size: size * 0.34, weight: .bold))
                    .foregroundColor(Ink.inverse)
            }
        }
        .pressable()
        .accessibilityLabel(Text("Record a voice note"))
    }
}
