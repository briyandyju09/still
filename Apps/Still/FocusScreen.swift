import SwiftUI

struct FocusScreen: View {
    @EnvironmentObject private var store: StillStore
    @State private var minutes = 50
    @State private var label = ""

    private let presets = [25, 50, 90]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    ScreenHeader(title: "Focus", subtitle: subtitle)
                        .padding(.horizontal, -Metric.gutter)
                    TimelineView(.periodic(from: Date(), by: 1)) { ctx in
                        dial(now: ctx.date)
                    }
                    controls
                    week
                    sessions
                    Color.clear.frame(height: 8)
                }
                .padding(.horizontal, Metric.gutter)
            }
            .pageBackground()
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
    }

    private var subtitle: String {
        let m = store.state.focusMinutes()
        return m == 0 ? "Nothing logged today" : "\(m) min today"
    }

    // MARK: Dial

    private func dial(now: Date) -> some View {
        let timer = store.state.timer
        let total = timer.map { $0.endsAt.timeIntervalSince($0.startedAt) } ?? TimeInterval(minutes * 60)
        let left: TimeInterval = {
            guard let t = timer else { return TimeInterval(minutes * 60) }
            return t.pausedRemaining ?? max(0, t.endsAt.timeIntervalSince(now))
        }()
        let progress = timer == nil ? 0 : 1 - left / max(total, 1)
        if timer != nil, timer?.pausedRemaining == nil, left <= 0 {
            DispatchQueue.main.async { store.checkFocus() }
        }
        return ZStack {
            Circle().stroke(Ink.hairline, lineWidth: 10)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(Ink.primary, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.9), value: progress)
            VStack(spacing: 4) {
                Text(clock(left))
                    .font(Typo.condensed(76))
                    .foregroundColor(timer?.pausedRemaining != nil ? Ink.secondary : Ink.primary)
                    .monospacedDigit()
                Text(timer == nil ? "ready" : (timer?.pausedRemaining != nil ? "paused" : (timer?.label.isEmpty == false ? timer!.label : "focusing")))
                    .font(Typo.semibold(14))
                    .foregroundColor(Ink.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 30)
        }
        .frame(width: 250, height: 250)
        .padding(.top, 4)
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%02d:%02d", s / 60, s % 60)
    }

    // MARK: Controls

    @ViewBuilder
    private var controls: some View {
        if let t = store.state.timer {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    if t.pausedRemaining == nil {
                        PillButton(title: "Pause", systemImage: "pause.fill", style: .secondary) { store.pauseFocus() }
                    } else {
                        PillButton(title: "Resume", systemImage: "play.fill") { store.resumeFocus() }
                    }
                    PillButton(title: "End", systemImage: "stop.fill", style: .secondary) { store.stopFocus() }
                }
                Text("Phone face down. You'll get a ping when it's done.")
                    .font(Typo.regular(13))
                    .foregroundColor(Ink.secondary)
            }
        } else {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    ForEach(presets, id: \.self) { p in
                        Button { minutes = p; Haptics.tap() } label: {
                            Chip(text: "\(p) min", selected: minutes == p)
                        }
                        .pressable()
                    }
                    Spacer(minLength: 0)
                    Stepper("", value: $minutes, in: 5...180, step: 5)
                        .labelsHidden()
                }
                FieldBox {
                    TextField("What are you working on?", text: $label)
                        .submitLabel(.go)
                        .onSubmit { store.startFocus(minutes: minutes, label: label) }
                }
                PillButton(title: "Start \(minutes) min", systemImage: "play.fill") {
                    store.startFocus(minutes: minutes, label: label)
                }
                if let auto = store.state.habits.first(where: { $0.autoFromFocus }) {
                    Text("25+ minutes ticks \u{201C}\(auto.question)\u{201D}")
                        .font(Typo.regular(13))
                        .foregroundColor(Ink.secondary)
                }
            }
        }
    }

    // MARK: Week bars

    private var week: some View {
        let cal = Calendar.current
        let days: [Date] = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }
        let values = days.map { store.state.focusMinutes(on: $0) }
        let maxV = max(values.max() ?? 0, 60)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("This week").font(Typo.bold(17)).foregroundColor(Ink.primary)
                Spacer()
                Text("\(values.reduce(0, +)) min").font(Typo.semibold(15)).foregroundColor(Ink.secondary)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days.indices, id: \.self) { i in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(values[i] > 0 ? Ink.primary : Ink.hairline)
                            .frame(height: max(6, CGFloat(values[i]) / CGFloat(maxV) * 90))
                        Text(Day.format(days[i], "EEEEE"))
                            .font(Typo.semibold(12))
                            .foregroundColor(cal.isDateInToday(days[i]) ? Ink.primary : Ink.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 116, alignment: .bottom)
        }
        .tile()
    }

    // MARK: Sessions

    @ViewBuilder
    private var sessions: some View {
        let today = store.state.sessions.filter { Calendar.current.isDateInToday($0.start) }.reversed()
        if !today.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Today's sessions")
                VStack(spacing: 0) {
                    ForEach(Array(today)) { s in
                        HStack {
                            Text(s.label.isEmpty ? "Focus" : s.label).font(Typo.semibold(16)).foregroundColor(Ink.primary)
                            Spacer()
                            Text("\(s.minutes) min").font(Typo.bold(16)).foregroundColor(Ink.primary)
                            Text(Day.format(s.start, "jmm")).font(Typo.medium(13)).foregroundColor(Ink.secondary)
                                .frame(width: 64, alignment: .trailing)
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 16)
                .background(RoundedRectangle(cornerRadius: Metric.radius, style: .continuous).fill(Ink.card))
            }
        }
    }
}
