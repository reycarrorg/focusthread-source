import AppKit
import FocusCore
import SwiftUI

struct TimerEditorView: View {
    @ObservedObject var model: AppModel
    @State private var customMinutes = 25.0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(spacing: 18) {
                Spacer(minLength: 4)
                timerDial(at: timeline.date)

                if !model.state.focusText.isEmpty {
                    Text(model.state.preferences.privacyCurtain ? "Focus session" : model.state.focusText)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        .privacySensitive()
                }

                HStack(spacing: 10) {
                    Button {
                        model.dispatch(.toggleTimer)
                    } label: {
                        Label(toggleLabel, systemImage: toggleIcon)
                            .frame(minWidth: 82)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        model.addTime(5 * 60)
                    } label: {
                        Label("5 min", systemImage: "plus")
                    }
                    .disabled(model.state.timer.kind != .countdown)

                    Button("Reset") { model.dispatch(.resetTimer) }
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Session recipes")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        recipeButton("Quick Win", minutes: 10)
                        recipeButton("Focus", minutes: 25)
                        recipeButton("Deep Work", minutes: 45)
                        Button("Count Up") { model.dispatch(.startStopwatch) }
                    }

                    HStack {
                        Stepper("Custom \(Int(customMinutes)) min", value: $customMinutes, in: 1...1_440, step: 5)
                        Spacer()
                        Button("Start") {
                            model.dispatch(.startCountdown(duration: customMinutes * 60))
                        }
                    }
                }
                .padding(14)
                .background(.background.opacity(0.42), in: RoundedRectangle(cornerRadius: 12))
                Spacer(minLength: 4)
            }
            .padding(18)
        }
    }

    @ViewBuilder
    private func timerDial(at date: Date) -> some View {
        let timer = model.state.timer
        let phase = timer.effectivePhase(at: date)
        let seconds = timer.kind == .countdown ? timer.remaining(at: date) ?? 0 : timer.elapsed(at: date)
        let progress = timer.kind == .countdown
            ? min(max(timer.elapsed(at: date) / max(timer.duration ?? 1, 1), 0), 1)
            : 0

        ZStack {
            Circle()
                .stroke(.secondary.opacity(0.15), lineWidth: 12)
            Circle()
                .trim(from: 0, to: timer.kind == .countdown ? progress : 1)
                .stroke(
                    phase == .completed ? Color.green : Color.accentColor,
                    style: StrokeStyle(lineWidth: 12, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
            VStack(spacing: 3) {
                Text(FocusTimerMath.clockString(for: seconds))
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text(phaseLabel(phase))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 164, height: 164)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(phaseLabel(phase)), \(FocusTimerMath.clockString(for: seconds))")
    }

    private var toggleLabel: String {
        switch model.state.timer.phase {
        case .running: "Pause"
        case .paused: "Resume"
        case .idle, .completed: "Start"
        }
    }

    private var toggleIcon: String {
        model.state.timer.phase == .running ? "pause.fill" : "play.fill"
    }

    private func phaseLabel(_ phase: FocusTimerPhase) -> String {
        switch phase {
        case .idle: "Ready"
        case .running: "Focusing"
        case .paused: "Paused"
        case .completed: "Complete"
        }
    }

    private func recipeButton(_ title: String, minutes: Int) -> some View {
        Button(title) {
            model.dispatch(.startCountdown(duration: Double(minutes * 60)))
        }
        .buttonStyle(.bordered)
    }
}
