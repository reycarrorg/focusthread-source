import FocusCore
import SwiftUI

struct PulseEditorView: View {
    @ObservedObject var model: AppModel
    @State private var kind: PulseKind = .stock
    @State private var title = ""
    @State private var value = ""
    @State private var change = ""
    @State private var source = "Manual"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Local Pulse")
                            .font(.headline)
                        Text("Quotes and metrics are entered, imported, or sent by your automation. FocusThread has no network access.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "waveform.path.ecg.rectangle.fill")
                        .foregroundStyle(.purple)
                }
                .padding(12)
                .background(.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))

                VStack(spacing: 8) {
                    if model.state.pulse.items.isEmpty {
                        ContentUnavailableView(
                            "No Pulse values",
                            systemImage: "chart.line.uptrend.xyaxis",
                            description: Text("Add a stock-style ticker or any short local metric.")
                        )
                        .frame(height: 110)
                    } else {
                        ForEach(model.state.pulse.items) { item in
                            pulseRow(item)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Picker("Type", selection: $kind) {
                            Text("Stock").tag(PulseKind.stock)
                            Text("Metric").tag(PulseKind.metric)
                            Text("Deadline").tag(PulseKind.deadline)
                            Text("Note").tag(PulseKind.note)
                        }
                        .frame(width: 150)
                        TextField(kind == .stock ? "Symbol (AAPL)" : "Label", text: $title)
                    }
                    HStack {
                        TextField("Value", text: $value)
                        TextField("Change (optional)", text: $change)
                        TextField("Source", text: $source)
                    }
                    HStack {
                        Button {
                            addPulse()
                        } label: {
                            Label("Add local value", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || value.isEmpty)
                        Spacer()
                        Button("Import CSV / JSON", action: model.importPulse)
                    }
                }
                .padding(12)
                .background(.background.opacity(0.42), in: RoundedRectangle(cornerRadius: 12))

                HStack {
                    Toggle("Rotate automatically", isOn: rotationBinding)
                    Spacer()
                    Button("Show Pulse") { model.dispatch(.setDisplayMode(.pulse)) }
                    Button("Show Stock Ticker") { model.dispatch(.setDisplayMode(.ticker)) }
                }
                .font(.caption)
            }
            .padding(16)
        }
    }

    private func pulseRow(_ item: PulseItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon(for: item))
                .foregroundStyle(color(for: item.trend))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.symbol ?? item.title).font(.headline)
                    Text(item.value + (item.unit ?? ""))
                        .font(.headline.monospacedDigit())
                    if let change = item.change {
                        Text(trendPrefix(item.trend) + change)
                            .foregroundStyle(color(for: item.trend))
                    }
                }
                Text("\(item.sourceLabel ?? "Local") · \(item.updatedAt, style: .relative) ago")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                model.dispatch(.removePulse(item.id))
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(item.title)")
        }
        .padding(10)
        .background(.background.opacity(0.38), in: RoundedRectangle(cornerRadius: 10))
    }

    private var rotationBinding: Binding<Bool> {
        Binding(
            get: { model.state.pulse.automaticallyRotates },
            set: { model.setPulseRotation(enabled: $0) }
        )
    }

    private func addPulse() {
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbol = kind == .stock ? cleanedTitle.uppercased() : nil
        let trend: PulseTrend = change.hasPrefix("+") ? .up : (change.hasPrefix("-") || change.hasPrefix("−") ? .down : .unknown)
        let item = PulseItem(
            kind: kind,
            title: cleanedTitle,
            symbol: symbol,
            value: value,
            change: change.isEmpty ? nil : change,
            trend: trend,
            sourceLabel: source.isEmpty ? "Manual" : source
        )
        model.dispatch(.upsertPulse(item))
        title = ""
        value = ""
        change = ""
    }

    private func icon(for item: PulseItem) -> String {
        switch item.kind {
        case .stock: "chart.line.uptrend.xyaxis"
        case .metric: "gauge.with.dots.needle.50percent"
        case .deadline: "calendar.badge.clock"
        case .note: "text.quote"
        }
    }

    private func color(for trend: PulseTrend) -> Color {
        switch trend {
        case .up: .green
        case .down: .red
        case .flat: .secondary
        case .unknown: .accentColor
        }
    }

    private func trendPrefix(_ trend: PulseTrend) -> String {
        switch trend {
        case .up: "▲ "
        case .down: "▼ "
        case .flat: "● "
        case .unknown: ""
        }
    }
}
