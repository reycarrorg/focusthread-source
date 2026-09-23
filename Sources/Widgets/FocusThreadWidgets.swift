import AppIntents
import FocusCore
import SwiftUI
@preconcurrency import WidgetKit

struct FocusThreadEntry: TimelineEntry {
    let date: Date
    let state: FocusCore.FocusState
    let isSharedStorageAvailable: Bool
}

struct FocusThreadProvider: TimelineProvider {
    func placeholder(in context: Context) -> FocusThreadEntry {
        FocusThreadEntry(
            date: Date(),
            state: FocusCore.FocusState(
                focusText: "Finish the project brief",
                timer: FocusTimer(kind: .countdown, phase: .paused, duration: 25 * 60, accumulatedElapsed: 8 * 60)
            ),
            isSharedStorageAvailable: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (FocusThreadEntry) -> Void) {
        let snapshot = SharedStateAccess.loadSnapshotWithAvailability()
        completion(
            FocusThreadEntry(
                date: Date(),
                state: snapshot.state,
                isSharedStorageAvailable: snapshot.isSharedStorageAvailable
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FocusThreadEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStateAccess.loadSnapshotWithAvailability()
        guard snapshot.isSharedStorageAvailable else {
            let entry = FocusThreadEntry(
                date: now,
                state: snapshot.state,
                isSharedStorageAvailable: false
            )
            completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(3_600))))
            return
        }

        var state = snapshot.state
        _ = state.pulse.reconcileRotation(at: now)
        var entries = [FocusThreadEntry(date: now, state: state, isSharedStorageAvailable: true)]
        if state.timer.kind == .countdown,
           state.timer.phase == .running,
           let remaining = state.timer.remaining(at: now),
           remaining > 0 {
            entries.append(
                FocusThreadEntry(
                    date: now.addingTimeInterval(remaining),
                    state: state,
                    isSharedStorageAvailable: true
                )
            )
        }
        if state.pulse.automaticallyRotates, state.pulse.items.count > 1 {
            let step = max(300, state.pulse.rotationInterval)
            var futureState = state
            for offset in 1...12 {
                let date = now.addingTimeInterval(Double(offset) * step)
                _ = futureState.pulse.reconcileRotation(at: date)
                entries.append(
                    FocusThreadEntry(
                        date: date,
                        state: futureState,
                        isSharedStorageAvailable: true
                    )
                )
            }
        }
        entries.sort { $0.date < $1.date }
        let nextRefresh = (entries.last?.date ?? now).addingTimeInterval(3_600)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }
}

struct FocusWidgetView: View {
    let entry: FocusThreadEntry
    @Environment(\.widgetFamily) private var family

    @ViewBuilder
    var body: some View {
        if entry.isSharedStorageAvailable {
            availableContent
        } else {
            ProvisionedAppGroupRequiredView()
        }
    }

    private var availableContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("FOCUS", systemImage: "scope")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                phaseBadge
            }

            Text(displayFocus)
                .font(family == .systemSmall ? .headline : .title3.weight(.semibold))
                .lineLimit(family == .systemSmall ? 3 : 2)
                .minimumScaleFactor(0.75)
                .privacySensitive()

            if family != .systemSmall, let detail = displayDetail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .privacySensitive()
            }

            Spacer(minLength: 0)

            if entry.state.timer.phase != .idle {
                timerLine
            }

            HStack(spacing: 12) {
                Button(intent: CompleteFocusIntent()) {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(.plain)
                Button(intent: ToggleFocusTimerIntent()) {
                    Label(toggleTitle, systemImage: entry.state.timer.phase == .running ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.plain)
                if family != .systemSmall {
                    Button(intent: AddFiveMinutesIntent()) {
                        Label("5 min", systemImage: "plus")
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.caption.weight(.semibold))
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color.indigo.opacity(0.23), Color.purple.opacity(0.12), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .widgetURL(URL(string: "focusthread://open?section=focus"))
    }

    private var displayFocus: String {
        if entry.state.preferences.privacyCurtain { return "Focus session" }
        return entry.state.focusText.isEmpty ? entry.state.preferences.emptyPlaceholder : entry.state.focusText
    }

    private var displayDetail: String? {
        entry.state.preferences.privacyCurtain ? nil : entry.state.detailText
    }

    private var toggleTitle: String {
        entry.state.timer.effectivePhase(at: entry.date) == .running ? "Pause" : "Start"
    }

    @ViewBuilder
    private var phaseBadge: some View {
        let phase = entry.state.timer.effectivePhase(at: entry.date)
        if phase != .idle {
            Text(phase == .completed ? "DONE" : phase.rawValue.uppercased())
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.thinMaterial, in: Capsule())
        }
    }

    @ViewBuilder
    private var timerLine: some View {
        let timer = entry.state.timer
        if timer.kind == .countdown,
           timer.phase == .running,
           let runningSince = timer.runningSince,
           let duration = timer.duration {
            let end = runningSince.addingTimeInterval(max(0, duration - timer.accumulatedElapsed))
            VStack(alignment: .leading, spacing: 4) {
                Text(timerInterval: entry.date...end, countsDown: true)
                    .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                ProgressView(timerInterval: runningSince...end, countsDown: false)
                    .tint(.accentColor)
            }
        } else {
            let seconds = timer.kind == .countdown ? timer.remaining(at: entry.date) ?? 0 : timer.elapsed(at: entry.date)
            Text(FocusTimerMath.clockString(for: seconds))
                .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
        }
    }
}

struct PulseWidgetView: View {
    let entry: FocusThreadEntry
    @Environment(\.widgetFamily) private var family

    @ViewBuilder
    var body: some View {
        if entry.isSharedStorageAvailable {
            availableContent
        } else {
            ProvisionedAppGroupRequiredView()
        }
    }

    private var availableContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("LOCAL PULSE", systemImage: "waveform.path.ecg")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "wifi.slash")
                    .foregroundStyle(.secondary)
                    .help("FocusThread has no network access")
            }

            if entry.state.preferences.privacyCurtain {
                ContentUnavailableView(
                    "Pulse hidden",
                    systemImage: "eye.slash",
                    description: Text("Presentation Privacy is on.")
                )
            } else if visibleItems.isEmpty {
                ContentUnavailableView("No Pulse", systemImage: "chart.line.uptrend.xyaxis")
            } else {
                ForEach(visibleItems) { item in
                    HStack(spacing: 8) {
                        Image(systemName: trendSymbol(item.trend))
                            .foregroundStyle(trendColor(item.trend))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(item.symbol ?? item.title).font(.headline)
                                Spacer()
                                Text(item.value + (item.unit ?? ""))
                                    .font(.headline.monospacedDigit())
                            }
                            HStack {
                                if let change = item.change {
                                    Text(change).foregroundStyle(trendColor(item.trend))
                                }
                                Spacer()
                                Text(item.updatedAt, style: .relative)
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .privacySensitive()
                    if item.id != visibleItems.last?.id { Divider() }
                }
            }
            Spacer(minLength: 0)
            Text("Values are locally supplied · no market-data connection")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color.orange.opacity(0.16), Color.indigo.opacity(0.12), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .widgetURL(URL(string: "focusthread://open?section=pulse"))
    }

    private var visibleItems: [PulseItem] {
        let limit = family == .systemSmall ? 1 : 3
        if let current = entry.state.pulse.current {
            return [current] + Array(entry.state.pulse.items.filter { $0.id != current.id }.prefix(limit - 1))
        }
        return Array(entry.state.pulse.items.prefix(limit))
    }

    private func trendSymbol(_ trend: PulseTrend) -> String {
        switch trend {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .flat: "equal"
        case .unknown: "circle.fill"
        }
    }

    private func trendColor(_ trend: PulseTrend) -> Color {
        switch trend {
        case .up: .green
        case .down: .red
        case .flat: .secondary
        case .unknown: .accentColor
        }
    }
}

private struct ProvisionedAppGroupRequiredView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("FOCUSTHREAD", systemImage: "lock.shield")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Text("Widget unavailable")
                .font(.headline)
            Text("Requires a provisioned App Group build")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color.indigo.opacity(0.18), Color.secondary.opacity(0.08), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("FocusThread widget unavailable. Requires a provisioned App Group build.")
    }
}

struct FocusThreadFocusWidget: Widget {
    let kind = "FocusThread.Focus"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FocusThreadProvider()) { entry in
            FocusWidgetView(entry: entry)
        }
        .configurationDisplayName("FocusThread Focus")
        .description("Keep your one focus and its visual timer in view.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FocusThreadPulseWidget: Widget {
    let kind = "FocusThread.Pulse"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FocusThreadProvider()) { entry in
            PulseWidgetView(entry: entry)
        }
        .configurationDisplayName("FocusThread Pulse")
        .description("Show locally supplied stocks, deadlines, or other compact metrics.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct FocusThreadWidgetBundle: WidgetBundle {
    var body: some Widget {
        FocusThreadFocusWidget()
        FocusThreadPulseWidget()
    }
}
