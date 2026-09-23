import AppKit
import FocusCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var selectedTab = SettingsTab.general

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case appearance = "Appearance"
        case automation = "Automation"
        case privacy = "Privacy"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .general: "slider.horizontal.3"
            case .appearance: "paintbrush"
            case .automation: "bolt"
            case .privacy: "hand.raised.fill"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings section", selection: $selectedTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.symbol).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(16)

            Divider()

            Group {
                switch selectedTab {
                case .general: GeneralSettingsView(model: model)
                case .appearance: AppearanceSettingsView(model: model)
                case .automation: AutomationSettingsView()
                case .privacy: PrivacyInspectorView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .alert("FocusThread", isPresented: errorPresented) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var launchAtLogin = LaunchAtLoginService.isEnabled

    var body: some View {
        Form {
            Section("Menu bar") {
                TextField("Prefix", text: preferenceBinding(\.prefix))
                TextField("Suffix", text: preferenceBinding(\.suffix))
                TextField("Empty placeholder", text: preferenceBinding(\.emptyPlaceholder))
                LabeledContent("Maximum width") {
                    HStack {
                        Slider(value: preferenceBinding(\.maximumStatusWidth), in: 80...600, step: 10)
                            .frame(width: 230)
                        Text("\(Int(model.state.preferences.maximumStatusWidth)) pt")
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                }
                Toggle("Use a compact timer title", isOn: preferenceBinding(\.compactTimer))
                Toggle("Hide editor after switching apps", isOn: preferenceBinding(\.hideEditorWhenInactive))
            }

            Section("History and queue") {
                Toggle("Record completed focuses", isOn: preferenceBinding(\.recordsHistory))
                LabeledContent("History limit") {
                    Stepper(
                        "\(model.state.preferences.historyLimit)",
                        value: preferenceBinding(\.historyLimit),
                        in: 0...1_000,
                        step: 10
                    )
                    .monospacedDigit()
                }
                LabeledContent("Up Next limit") {
                    Stepper(
                        "\(model.state.preferences.queueLimit)",
                        value: preferenceBinding(\.queueLimit),
                        in: 0...200
                    )
                    .monospacedDigit()
                }
            }

            Section("Behavior") {
                Toggle("Play a system sound when the timer completes", isOn: preferenceBinding(\.timerSoundEnabled))
                Toggle("Launch FocusThread at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            try LaunchAtLoginService.setEnabled(enabled)
                        } catch {
                            launchAtLogin = LaunchAtLoginService.isEnabled
                            model.lastError = error.localizedDescription
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .padding(.horizontal, 8)
    }

    private func preferenceBinding<Value>(_ keyPath: WritableKeyPath<FocusPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { model.state.preferences[keyPath: keyPath] },
            set: { value in model.setPreferences { $0[keyPath: keyPath] = value } }
        )
    }
}

private struct AppearanceSettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Status text") {
                ColorPicker("On a light menu bar", selection: colorBinding(\.lightTextHex), supportsOpacity: false)
                ColorPicker("On a dark menu bar", selection: colorBinding(\.darkTextHex), supportsOpacity: false)
                Picker("Font width", selection: preferenceBinding(\.fontWidth)) {
                    ForEach(FocusFontWidth.allCases, id: \.self) { width in
                        Text(width.rawValue.capitalized).tag(width)
                    }
                }
                LabeledContent("Vertical correction") {
                    HStack {
                        Slider(value: preferenceBinding(\.verticalOffset), in: -4...4, step: 0.5)
                            .frame(width: 230)
                        Text(String(format: "%+.1f pt", model.state.preferences.verticalOffset))
                            .monospacedDigit()
                            .frame(width: 62, alignment: .trailing)
                    }
                }
            }

            Section("Decorations") {
                Text("Markdown supports **bold**, *italic*, ~~strikethrough~~, and [links](https://example.com). Prefix and suffix are configured in General.")
                    .foregroundStyle(.secondary)
                Toggle("Show timer icon", isOn: Binding(
                    get: { model.state.preferences.showsTimerIcon },
                    set: { value in model.setPreferences { $0.showsTimerIcon = value } }
                ))
                Toggle("Show a completed focus", isOn: Binding(
                    get: { model.state.preferences.showsCompletedFocus },
                    set: { value in model.setPreferences { $0.showsCompletedFocus = value } }
                ))
            }

            Section("Accessibility") {
                Label("System contrast, Reduce Motion, VoiceOver labels, and non-color trend symbols are honored automatically.", systemImage: "accessibility")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(.horizontal, 8)
    }

    private func colorBinding(_ keyPath: WritableKeyPath<FocusPreferences, String>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hex: model.state.preferences[keyPath: keyPath]) ?? .labelColor) },
            set: { value in model.setPreferences { $0[keyPath: keyPath] = NSColor(value).hexString } }
        )
    }

    private func preferenceBinding<Value>(_ keyPath: WritableKeyPath<FocusPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { model.state.preferences[keyPath: keyPath] },
            set: { value in model.setPreferences { $0[keyPath: keyPath] = value } }
        )
    }
}

private struct AutomationSettingsView: View {
    @ObservedObject var model = AppModel.shared

    var body: some View {
        Form {
            Section("Global shortcut") {
                Picker("Open FocusThread", selection: editorShortcutBinding) {
                    ForEach(FocusGlobalShortcut.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                Picker("Set focus from clipboard", selection: clipboardShortcutBinding) {
                    ForEach(FocusGlobalShortcut.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                Text("Uses the macOS hot-key system and does not request Accessibility or keyboard-monitoring permission.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Inputs") {
                automationRow("Drag & drop", detail: "Drop text onto the menu-bar item.")
                automationRow("Service / Share", detail: "Send selected text explicitly from another app.")
                automationRow("Shortcuts", detail: "Set/Get Focus, timer controls, Pulse updates, and privacy mode.")
                automationRow("URL / CLI", detail: "Use the allowlisted focusthread: scheme or Tools/focusthread.")
            }

            Section("Quick editor commands") {
                Text(LocalCommandParser.helpText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        .padding(.horizontal, 8)
    }

    private func automationRow(_ title: String, detail: String) -> some View {
        LabeledContent(title) {
            Text(detail).foregroundStyle(.secondary)
        }
    }

    private var editorShortcutBinding: Binding<FocusGlobalShortcut> {
        Binding(
            get: { model.state.preferences.globalShortcut },
            set: { value in model.setPreferences { $0.globalShortcut = value } }
        )
    }

    private var clipboardShortcutBinding: Binding<FocusGlobalShortcut> {
        Binding(
            get: { model.state.preferences.clipboardShortcut },
            set: { value in model.setPreferences { $0.clipboardShortcut = value } }
        )
    }
}

private struct PrivacyInspectorView: View {
    @ObservedObject var model: AppModel
    @State private var resetConfirmation = false
    @State private var clearHistoryConfirmation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 13) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Offline capability enforced")
                            .font(.title3.weight(.semibold))
                        Text("This build has no outbound-network entitlement.")
                            .foregroundStyle(.secondary)
                    }
                }

                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                    privacyRow("Network access", value: "Not entitled", symbol: "wifi.slash")
                    privacyRow("Analytics", value: "None", symbol: "chart.bar.xaxis")
                    privacyRow("Crash uploads", value: "None", symbol: "exclamationmark.triangle")
                    privacyRow("Cloud sync", value: "Not included", symbol: "icloud.slash")
                    privacyRow("Clipboard monitoring", value: "Never", symbol: "doc.on.clipboard")
                    privacyRow("Permissions", value: "User-selected files only", symbol: "folder.badge.plus")
                    privacyRow("Stored locally", value: ByteCountFormatter.string(fromByteCount: model.storedByteCount, countStyle: .file), symbol: "internaldrive")
                }
                .padding(14)
                .background(.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 5) {
                    Text("State location").font(.caption.weight(.semibold))
                    Text(model.storageDescription)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }

                if let storageWarning = model.storageWarning {
                    Label(storageWarning, systemImage: "shippingbox.and.arrow.backward")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                }

                HStack {
                    Button("Export…", action: model.exportState)
                    Button("Import…", action: model.importState)
                    Spacer()
                    Button("Clear History…", role: .destructive) { clearHistoryConfirmation = true }
                    Button("Delete All Local Data…", role: .destructive) { resetConfirmation = true }
                }

                Text("Presentation Privacy hides focus text in glanceable surfaces but is a convenience, not a screen-recording detector.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(22)
        }
        .confirmationDialog("Clear all completion history?", isPresented: $clearHistoryConfirmation) {
            Button("Clear History", role: .destructive, action: model.clearHistory)
        } message: {
            Text("The current focus, timer, Up Next, and Pulse values will remain.")
        }
        .confirmationDialog("Delete all FocusThread data?", isPresented: $resetConfirmation) {
            Button("Delete All Local Data", role: .destructive, action: model.resetAllData)
        } message: {
            Text("This replaces the current focus, history, timer, Up Next, Pulse values, and preferences. Export first if you may need them later.")
        }
    }

    @ViewBuilder
    private func privacyRow(_ label: String, value: String, symbol: String) -> some View {
        GridRow {
            Label(label, systemImage: symbol)
            Text(value).foregroundStyle(.secondary)
        }
    }
}
