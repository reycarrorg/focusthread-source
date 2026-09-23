import FocusCore
import SwiftUI

struct EditorView: View {
    @ObservedObject var model: AppModel
    let dismiss: () -> Void

    @State private var selectedSection: EditorSection = .focus
    @State private var focusDraft = ""
    @State private var detailDraft = ""
    @State private var queueDraft = ""
    @SwiftUI.FocusState private var focusFieldFocused: Bool

    enum EditorSection: String, CaseIterable, Identifiable {
        case focus = "Focus"
        case timer = "Timer"
        case pulse = "Pulse"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            Group {
                switch selectedSection {
                case .focus:
                    focusEditor
                case .timer:
                    TimerEditorView(model: model)
                case .pulse:
                    PulseEditorView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footer
        }
        .frame(width: 440, height: 510)
        .background(.ultraThinMaterial)
        .onAppear {
            focusDraft = model.state.focusText
            detailDraft = model.state.detailText ?? ""
            selectRequestedSection()
            focusFieldFocused = true
        }
        .onChange(of: model.requestedEditorSection) { _, _ in selectRequestedSection() }
        .onChange(of: model.state.focusText) { _, value in
            if !focusFieldFocused { focusDraft = value }
        }
        .alert("FocusThread", isPresented: errorPresented) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
        .alert("Local command help", isPresented: $model.helpPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(LocalCommandParser.helpText)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Label("FocusThread", systemImage: "scope")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Picker("Section", selection: $selectedSection) {
                ForEach(EditorSection.allCases) { section in
                    Text(section.rawValue).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 225)
        }
        .padding(14)
    }

    private var focusEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Your one focus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("What deserves your attention?", text: $focusDraft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.title2.weight(.medium))
                        .lineLimit(1...3)
                        .focused($focusFieldFocused)
                        .onSubmit(commitAndDismiss)
                        .accessibilityLabel("Current focus")

                    TextField("Supporting note (optional)", text: $detailDraft)
                        .textFieldStyle(.plain)
                        .foregroundStyle(.secondary)
                        .onSubmit(commitAndDismiss)
                }
                .padding(16)
                .background(.background.opacity(0.52), in: RoundedRectangle(cornerRadius: 14))

                if focusDraft.contains("*") || focusDraft.contains("[") || focusDraft.contains("~") {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Preview")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(markdownPreview)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 4)
                }

                HStack(spacing: 8) {
                    ForEach([5, 15, 25, 45, 60], id: \.self) { minutes in
                        Button("\(minutes)m") {
                            commit()
                            model.dispatch(.startCountdown(duration: Double(minutes * 60)))
                            selectedSection = .timer
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                    Button {
                        commit()
                    } label: {
                        Label("Save", systemImage: "checkmark")
                    }
                    .buttonStyle(.borderedProminent)
                }

                DisclosureGroup("Up Next  ·  \(model.state.upNext.count)") {
                    VStack(spacing: 8) {
                        ForEach(model.state.upNext.prefix(5)) { item in
                            HStack {
                                Button {
                                    model.dispatch(.promoteQueuedFocus(item.id))
                                    focusDraft = item.text
                                    detailDraft = item.detail ?? ""
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.text).lineLimit(1)
                                        if let detail = item.detail {
                                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                Button(role: .destructive) {
                                    model.dispatch(.removeQueuedFocus(item.id))
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(item.text) from Up Next")
                            }
                        }
                        HStack {
                            TextField("Park a next focus", text: $queueDraft)
                                .onSubmit(addToQueue)
                            Button(action: addToQueue) {
                                Image(systemName: "plus")
                            }
                            .disabled(queueDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityLabel("Add to Up Next")
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(12)
                .background(.background.opacity(0.36), in: RoundedRectangle(cornerRadius: 12))

                if let message = model.transientMessage {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .padding(16)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Label("Offline", systemImage: "lock.shield.fill")
                .foregroundStyle(.green)
            Text("Saved only on this Mac")
                .foregroundStyle(.secondary)
            Spacer()
            if model.canUndo {
                Button("Undo", action: model.undo)
                    .buttonStyle(.plain)
            }
            Button {
                NotificationCenter.default.post(name: AppModel.openSettingsNotification, object: nil)
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Settings")
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var markdownPreview: AttributedString {
        (try? AttributedString(
            markdown: focusDraft,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(focusDraft)
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )
    }

    private func commit() {
        let text = focusDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.applyLocalInput(text, plainTextDetail: detailDraft) {
            focusDraft = model.state.focusText
            detailDraft = model.state.detailText ?? ""
        }
    }

    private func commitAndDismiss() {
        commit()
        if model.lastError == nil { dismiss() }
    }

    private func addToQueue() {
        let text = queueDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.dispatch(.enqueueFocus(text: text))
        queueDraft = ""
    }

    private func selectRequestedSection() {
        if let section = EditorSection(rawValue: model.requestedEditorSection.capitalized) {
            selectedSection = section
        }
    }
}
