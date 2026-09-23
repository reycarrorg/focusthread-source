import FocusCore
import SwiftUI

struct FloatingTimerView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            HStack(spacing: 14) {
                Button {
                    model.dispatch(.toggleTimer)
                } label: {
                    ZStack {
                        Circle().stroke(.secondary.opacity(0.2), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: progress(at: timeline.date))
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: model.state.timer.phase == .running ? "pause.fill" : "play.fill")
                            .font(.caption)
                    }
                    .frame(width: 48, height: 48)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.state.timer.phase == .running ? "Pause timer" : "Start timer")

                VStack(alignment: .leading, spacing: 3) {
                    Text(clock(at: timeline.date))
                        .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(displayFocus)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .privacySensitive()
                }
                Spacer()
                Button { model.addTime(5 * 60) } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
                    .help("Add 5 minutes")
            }
            .padding(18)
            .background(.ultraThinMaterial)
        }
    }

    private var displayFocus: String {
        if model.state.preferences.privacyCurtain { return "Focus session" }
        return model.state.focusText.isEmpty ? "Ready to focus" : model.state.focusText
    }

    private func clock(at date: Date) -> String {
        let timer = model.state.timer
        let seconds = timer.kind == .countdown ? timer.remaining(at: date) ?? 0 : timer.elapsed(at: date)
        return FocusTimerMath.clockString(for: seconds)
    }

    private func progress(at date: Date) -> Double {
        let timer = model.state.timer
        guard timer.kind == .countdown, let duration = timer.duration, duration > 0 else { return 1 }
        return min(max(timer.elapsed(at: date) / duration, 0), 1)
    }
}
