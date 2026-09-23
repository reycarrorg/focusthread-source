import AppKit
import Combine
import FocusCore
import UniformTypeIdentifiers
import WidgetKit

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    static let appGroupIdentifier = "group.com.bigsby.FocusThread"
    static let stateChangedNotification = Notification.Name("com.bigsby.FocusThread.stateChanged")
    static let openEditorNotification = Notification.Name("com.bigsby.FocusThread.openEditor")
    static let openSettingsNotification = Notification.Name("com.bigsby.FocusThread.openSettings")

    @Published private(set) var state: FocusCore.FocusState
    @Published var lastError: String?
    @Published private(set) var storageWarning: String?
    @Published var transientMessage: String?
    @Published var helpPresented = false
    @Published var requestedEditorSection = "focus"

    private(set) var stateURL: URL
    private let store: LocalFocusStore
    private var undoState: FocusCore.FocusState?
    private var saveTask: Task<Void, Never>?

    private init() {
        let resolution = Self.resolveStateURL()
        stateURL = resolution.url
        store = LocalFocusStore(fileURL: resolution.url)
        state = FocusCore.FocusState()
        lastError = nil
        storageWarning = resolution.warning

        Task {
            await loadFromDisk()
        }
    }

    var canUndo: Bool { undoState != nil }

    var storageDescription: String {
        stateURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    var storedByteCount: Int64 {
        Int64((try? Data(contentsOf: stateURL, options: .mappedIfSafe).count) ?? 0)
    }

    func dispatch(_ action: FocusAction, at date: Date = Date(), registerUndo: Bool = true) {
        let previous = state
        var next = state
        let reduction = FocusReducer.reduce(&next, action: action, at: date)
        guard reduction.didChange else { return }

        if registerUndo { undoState = previous }
        state = next
        persist(actions: [action], at: date)

        for event in reduction.events {
            if case .timerCompleted = event {
                if next.preferences.timerSoundEnabled { NSSound.beep() }
                transientMessage = "Focus timer complete"
            }
        }
    }

    func apply(command: FocusCommand, at date: Date = Date()) {
        if command == .showHelp {
            helpPresented = true
            return
        }
        let previous = state
        var next = state
        var changed = false
        let actions = command.actions(at: date)
        for action in actions {
            changed = FocusReducer.reduce(&next, action: action, at: date).didChange || changed
        }
        guard changed else { return }
        undoState = previous
        state = next
        persist(actions: actions, at: date)
    }

    @discardableResult
    func applyLocalInput(_ input: String, plainTextDetail: String? = nil) -> Bool {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dispatch(.clearFocus)
            lastError = nil
            return true
        }
        do {
            let command = try LocalCommandParser.parse(input)
            if case .setFocus(let text, nil) = command,
               let detail = plainTextDetail?.trimmingCharacters(in: .whitespacesAndNewlines),
               !detail.isEmpty {
                apply(command: .setFocus(text: text, detail: detail))
            } else {
                apply(command: command)
            }
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func undo() {
        guard let previous = undoState else { return }
        let current = state
        undoState = nil
        let previousTask = saveTask
        saveTask = Task {
            _ = await previousTask?.result
            do {
                let result = try await store.replaceIfRevisionMatches(
                    previous,
                    expectedRevision: current.revision,
                    at: Date()
                )
                await MainActor.run {
                    self.state = result.state
                    if result.didReplace {
                        self.undoState = current
                        self.transientMessage = "Last change undone"
                        self.notifyOtherProcesses()
                    } else {
                        self.lastError = "Undo was not applied because a widget, Shortcut, or Share action changed the focus first."
                    }
                }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    func reloadFromDisk() {
        Task { await loadFromDisk(showErrors: false) }
    }

    func tick(at date: Date = Date()) {
        dispatch(.reconcileClock, at: date, registerUndo: false)
    }

    func setPreferences(_ update: (inout FocusPreferences) -> Void) {
        var preferences = state.preferences
        update(&preferences)
        dispatch(.setPreferences(preferences))
    }

    func clearHistory() {
        let date = Date()
        var next = state
        let reduction = FocusReducer.reduce(&next, action: .clearHistory, at: date)
        undoState = nil
        if reduction.didChange { state = next }
        // Always send the confirmed privacy action to the coordinated store:
        // the disk or its recovery copy may be newer than this UI snapshot.
        persistPurgingRecovery(action: .clearHistory, at: date)
    }

    func setPulseRotation(enabled: Bool, interval: TimeInterval? = nil) {
        dispatch(.setPulseRotation(enabled: enabled, interval: interval))
    }

    func resetAllData() {
        undoState = nil
        var next = FocusCore.FocusState()
        next.revision = state.revision &+ 1
        next.updatedAt = Date()
        state = next
        persistPurgingRecovery(next)
    }

    func addTime(_ seconds: TimeInterval) {
        dispatch(.addTimerTime(seconds))
    }

    func importPulse() {
        let panel = NSOpenPanel()
        panel.title = "Import local Pulse values"
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .json, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let report = try PulseImporter.importData(Data(contentsOf: url))
            dispatch(.replacePulses(report.items))
            transientMessage = report.warnings.isEmpty
                ? "Imported \(report.items.count) Pulse values"
                : "Imported \(report.items.count); skipped \(report.warnings.count) invalid rows"
        } catch {
            lastError = error.localizedDescription
        }
    }

    func exportState() {
        let panel = NSSavePanel()
        panel.title = "Export FocusThread data"
        panel.nameFieldStringValue = "FocusThread-export.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let snapshot = state
        Task {
            do {
                let temporaryStore = LocalFocusStore(fileURL: destination)
                try await temporaryStore.save(snapshot)
                await MainActor.run { self.transientMessage = "Export complete" }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    func importState() {
        let panel = NSOpenPanel()
        panel.title = "Import FocusThread data"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            var imported = try LocalFocusStore.decode(Data(contentsOf: url))
            imported.revision = state.revision &+ 1
            imported.updatedAt = Date()
            undoState = state
            state = imported
            persist(imported)
            transientMessage = "Import complete"
        } catch {
            lastError = error.localizedDescription
        }
    }

    func handle(url: URL) {
        guard url.scheme?.lowercased() == "focusthread",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased() else { return }

        var values: [String: String] = [:]
        for item in components.queryItems ?? [] {
            let key = item.name.lowercased()
            guard values[key] == nil, let value = item.value else { continue }
            values[key] = String(value.prefix(2_000))
        }

        switch (host, components.path.lowercased()) {
        case ("open", ""), ("open", "/"):
            let section = values["section"]?.lowercased() ?? "focus"
            requestedEditorSection = ["focus", "timer", "pulse"].contains(section) ? section : "focus"
            NotificationCenter.default.post(name: Self.openEditorNotification, object: nil)
        case ("set", ""), ("set", "/"):
            guard let text = values["text"] else { return }
            dispatch(.setFocus(text: text, detail: values["detail"]))
        case ("clear", ""), ("clear", "/"):
            dispatch(.clearFocus)
        case ("complete", ""), ("complete", "/"):
            dispatch(.completeFocus)
        case ("timer", "/start"):
            guard let raw = values["minutes"], let minutes = Double(raw), (1.0 / 60.0...1_440).contains(minutes) else { return }
            dispatch(.startCountdown(duration: minutes * 60))
        case ("timer", "/toggle"):
            dispatch(.toggleTimer)
        case ("display", ""), ("display", "/"):
            guard let raw = values["mode"], let mode = FocusDisplayMode(rawValue: raw) else { return }
            dispatch(.setDisplayMode(mode))
        case ("pulse", "/update"):
            guard let title = values["title"], let value = values["value"], !title.isEmpty, !value.isEmpty else { return }
            let symbol = values["symbol"] ?? (title.count <= 8 ? title.uppercased() : nil)
            let trend = PulseTrend(rawValue: values["trend"] ?? "") ?? inferredTrend(from: values["change"])
            let existingID = state.pulse.items.first(where: {
                $0.symbol?.caseInsensitiveCompare(symbol ?? "") == .orderedSame ||
                $0.title.caseInsensitiveCompare(title) == .orderedSame
            })?.id ?? UUID()
            let item = PulseItem(
                id: existingID,
                kind: symbol == nil ? .metric : .stock,
                title: title,
                symbol: symbol,
                value: value,
                unit: values["unit"],
                change: values["change"],
                trend: trend,
                sourceLabel: values["source"] ?? "Local automation",
                updatedAt: Date()
            )
            dispatch(.upsertPulse(item))
        default:
            return
        }
    }

    private func loadFromDisk(showErrors: Bool = true) async {
        do {
            if let loaded = try await store.load(), loaded.revision >= state.revision {
                if loaded != state { undoState = nil }
                state = loaded
                WidgetCenter.shared.reloadAllTimelines()
            }
        } catch {
            if showErrors { lastError = error.localizedDescription }
        }
    }

    private func persist(_ snapshot: FocusCore.FocusState) {
        let previousTask = saveTask
        saveTask = Task {
            _ = await previousTask?.result
            do {
                try await store.save(snapshot)
                await MainActor.run { self.notifyOtherProcesses() }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    /// Replays ordinary reducer actions against the newest coordinated disk
    /// state. This keeps an App Intent or widget tap from being lost if it lands
    /// while the menu-bar app is also changing state.
    private func persist(actions: [FocusAction], at date: Date) {
        guard !actions.isEmpty else { return }
        let previousTask = saveTask
        saveTask = Task {
            _ = await previousTask?.result
            do {
                var persistedState: FocusCore.FocusState?
                for action in actions {
                    persistedState = try await store.update(action: action, at: date).state
                }
                if let persistedState {
                    await MainActor.run {
                        if persistedState.revision >= self.state.revision,
                           persistedState != self.state {
                            self.undoState = nil
                            self.state = persistedState
                        }
                        self.notifyOtherProcesses()
                    }
                }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    private func persistPurgingRecovery(_ snapshot: FocusCore.FocusState) {
        let previousTask = saveTask
        saveTask = Task {
            _ = await previousTask?.result
            do {
                try await store.replacePurgingRecovery(snapshot)
                await MainActor.run { self.notifyOtherProcesses() }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    private func persistPurgingRecovery(action: FocusAction, at date: Date) {
        let previousTask = saveTask
        saveTask = Task {
            _ = await previousTask?.result
            do {
                let persisted = try await store.updatePurgingRecovery(action: action, at: date).state
                await MainActor.run {
                    if persisted.revision >= self.state.revision,
                       persisted != self.state {
                        self.undoState = nil
                        self.state = persisted
                    }
                    self.notifyOtherProcesses()
                }
            } catch {
                await MainActor.run { self.lastError = error.localizedDescription }
            }
        }
    }

    private func notifyOtherProcesses() {
        WidgetCenter.shared.reloadAllTimelines()
        DistributedNotificationCenter.default().postNotificationName(
            Self.stateChangedNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private static func resolveStateURL() -> (url: URL, warning: String?) {
        if let group = try? LocalFocusStore.appGroupFileURL(containerIdentifier: appGroupIdentifier) {
            let directory = group.deletingLastPathComponent()
            let probe = directory.appendingPathComponent(".FocusThread-write-probe-" + UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try Data().write(to: probe, options: .atomic)
                try FileManager.default.removeItem(at: probe)
                return (group, nil)
            } catch {
                try? FileManager.default.removeItem(at: probe)
            }
        }
        let fallback = (try? LocalFocusStore.defaultFileURL(applicationIdentifier: "com.bigsby.FocusThread"))
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("FocusThread-State.json")
        return (
            fallback,
            "The shared App Group container is unavailable. FocusThread can run locally, but widgets and extensions will stay disabled until the app is signed with its App Group entitlement."
        )
    }

    private func inferredTrend(from change: String?) -> PulseTrend {
        if change?.hasPrefix("+") == true { return .up }
        if change?.hasPrefix("-") == true || change?.hasPrefix("−") == true { return .down }
        return .unknown
    }
}
