import FocusCore
import SwiftUI

struct HistoryView: View {
    @ObservedObject var model: AppModel
    @State private var clearConfirmation = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Focus History")
                        .font(.title2.weight(.semibold))
                    Text("Local, optional, and bounded to \(model.state.preferences.historyLimit) entries")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Export…", action: model.exportState)
                Button("Clear…", role: .destructive) { clearConfirmation = true }
                    .disabled(model.state.history.isEmpty)
            }
            .padding(18)
            Divider()

            if model.state.history.isEmpty {
                ContentUnavailableView(
                    "No focus history",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed, replaced, and cleared focuses appear here when history is enabled.")
                )
            } else {
                List(model.state.history) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: outcomeIcon(entry.outcome))
                            .foregroundStyle(outcomeColor(entry.outcome))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.text).lineLimit(2)
                            HStack {
                                Text(entry.completedAt, style: .date)
                                Text(entry.completedAt, style: .time)
                                Text("·")
                                Text(outcomeLabel(entry.outcome))
                                Text("·")
                                Text(duration(entry))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore") {
                            model.dispatch(.setFocus(text: entry.text))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .confirmationDialog("Clear focus history?", isPresented: $clearConfirmation) {
            Button("Clear History", role: .destructive, action: model.clearHistory)
        }
        .alert("FocusThread", isPresented: errorPresented) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    private func duration(_ entry: FocusHistoryEntry) -> String {
        Duration.seconds(entry.completedAt.timeIntervalSince(entry.startedAt))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )
    }

    private func outcomeLabel(_ outcome: FocusHistoryOutcome) -> String {
        switch outcome {
        case .completed: "Completed"
        case .replaced: "Replaced"
        case .cleared: "Cleared"
        }
    }

    private func outcomeIcon(_ outcome: FocusHistoryOutcome) -> String {
        switch outcome {
        case .completed: "checkmark.circle.fill"
        case .replaced: "arrow.triangle.2.circlepath.circle.fill"
        case .cleared: "xmark.circle.fill"
        }
    }

    private func outcomeColor(_ outcome: FocusHistoryOutcome) -> Color {
        switch outcome {
        case .completed: .green
        case .replaced: .blue
        case .cleared: .secondary
        }
    }
}
