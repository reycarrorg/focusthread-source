import AppKit
import Combine
import FocusCore
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate, StatusOverlayDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let overlay: StatusOverlayView
    private let popover = NSPopover()
    private let floatingTimer: FloatingTimerController
    private var settingsWindow: NSWindowController?
    private var historyWindow: NSWindowController?
    private var subscriptions = Set<AnyCancellable>()
    private var tickTimer: Timer?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        overlay = StatusOverlayView(frame: .zero)
        floatingTimer = FloatingTimerController(model: model)
        super.init()

        overlay.delegate = self
        if let button = statusItem.button {
            button.title = ""
            button.image = nil
            overlay.frame = button.bounds
            overlay.autoresizingMask = [.width, .height]
            button.addSubview(overlay)
        }

        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = self
        popover.contentSize = NSSize(width: 440, height: 510)
        popover.contentViewController = NSHostingController(
            rootView: EditorView(model: model) { [weak self] in self?.closeEditor() }
        )

        model.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in self?.render(state: state, at: Date()) }
            .store(in: &subscriptions)

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.model.tick()
                self.render(state: self.model.state, at: Date())
            }
        }
        if let tickTimer { RunLoop.main.add(tickTimer, forMode: .common) }

        GlobalShortcutManager.shared.start(
            editorChoice: model.state.preferences.globalShortcut,
            clipboardChoice: model.state.preferences.clipboardShortcut
        )
        NotificationCenter.default.publisher(for: .focusThreadGlobalShortcut)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.toggleEditor() }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: .focusThreadClipboardShortcut)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.setFocusFromClipboard() }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: .focusThreadShortcutRegistrationFailed)
            .receive(on: RunLoop.main)
            .sink { [weak model] notification in
                model?.lastError = notification.userInfo?["message"] as? String
            }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: AppModel.openEditorNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.showEditor() }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: AppModel.openSettingsNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.showSettings() }
            .store(in: &subscriptions)

        render(state: model.state, at: Date())
    }

    isolated deinit {
        tickTimer?.invalidate()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func closeEditor() {
        popover.performClose(nil)
    }

    func statusOverlay(_ view: StatusOverlayView, receivedLeftClick event: NSEvent) {
        if event.clickCount >= 2, openFirstMarkdownLink() { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.shift) {
            model.dispatch(.clearFocus)
        } else if flags.contains(.command) {
            model.dispatch(.completeFocus)
        } else if flags.contains(.option) {
            cycleDisplayMode()
        } else {
            toggleEditor()
        }
    }

    func statusOverlay(_ view: StatusOverlayView, receivedRightClick event: NSEvent) {
        NSMenu.popUpContextMenu(makeContextMenu(), with: event, for: statusItem.button ?? view)
    }

    func statusOverlay(_ view: StatusOverlayView, receivedDroppedText text: String) {
        model.dispatch(.setFocus(text: String(text.prefix(2_000))))
        model.transientMessage = "Focus updated from dropped text"
    }

    func statusOverlayRequestedActivation(_ view: StatusOverlayView) {
        toggleEditor()
    }

    private func toggleEditor() {
        if popover.isShown {
            closeEditor()
        } else {
            showEditor()
        }
    }

    private func showEditor() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func render(state: FocusCore.FocusState, at date: Date) {
        let status = FocusStatusFormatter.status(for: state, at: date)
        let decorated = status.isPlaceholder ? "◎  \(status.text)" : status.text
        let attributed = MarkdownMenuRenderer.render(
            decorated,
            placeholder: status.isPlaceholder,
            font: StatusAppearanceSettings.font(for: state.preferences.fontWidth),
            color: StatusAppearanceSettings.color(
                for: statusItem.button?.effectiveAppearance,
                preferences: state.preferences
            )
        )
        let measuredWidth = ceil(attributed.size().width + 14)
        statusItem.length = min(max(measuredWidth, 24), state.preferences.maximumStatusWidth)

        let progress: Double?
        if state.timer.kind == .countdown,
           state.timer.effectivePhase(at: date) == .running,
           let duration = state.timer.duration,
           duration > 0 {
            progress = min(max(state.timer.elapsed(at: date) / duration, 0), 1)
        } else {
            progress = nil
        }

        overlay.attributedTitle = attributed
        overlay.progress = progress
        overlay.verticalOffset = CGFloat(state.preferences.verticalOffset)
        overlay.toolTip = fullTooltip(for: state, at: date)
        overlay.setAccessibilityLabel(status.accessibilityLabel)
        overlay.needsDisplay = true
        GlobalShortcutManager.shared.update(
            editorChoice: state.preferences.globalShortcut,
            clipboardChoice: state.preferences.clipboardShortcut
        )
    }

    private func fullTooltip(for state: FocusCore.FocusState, at date: Date) -> String {
        if state.preferences.privacyCurtain { return "Focus text hidden for privacy" }
        let status = FocusStatusFormatter.status(for: state, at: date)
        let detail = state.detailText.map { "\n\($0)" } ?? ""
        return status.mode == .focus && !state.focusText.isEmpty ? state.focusText + detail : status.accessibilityLabel
    }

    private func cycleDisplayMode() {
        let modes = FocusDisplayMode.allCases
        let current = modes.firstIndex(of: model.state.displayMode) ?? 0
        model.dispatch(.setDisplayMode(modes[(current + 1) % modes.count]))
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu(title: "FocusThread")
        menu.addItem(item("Edit Focus…", action: #selector(editFocus), key: ""))
        menu.addItem(item("Set Focus from Clipboard", action: #selector(useClipboard), key: ""))
        if firstMarkdownURL() != nil {
            menu.addItem(item("Open Link", action: #selector(openMarkdownLink), key: ""))
        }
        menu.addItem(item("Complete", action: #selector(completeFocus), key: ""))
        menu.addItem(item("Undo", action: #selector(undo), key: "z", enabled: model.canUndo))
        menu.addItem(.separator())

        let timerLabel = model.state.timer.phase == .running ? "Pause Timer" : "Start / Resume Timer"
        menu.addItem(item(timerLabel, action: #selector(toggleTimer), key: ""))
        menu.addItem(item("Add 5 Minutes", action: #selector(addFiveMinutes), key: ""))
        menu.addItem(item("Floating Timer", action: #selector(toggleFloatingTimer), key: ""))

        let displayItem = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        let displayMenu = NSMenu(title: "Display")
        for mode in FocusDisplayMode.allCases {
            let entry = NSMenuItem(title: displayName(mode), action: #selector(selectDisplayMode(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = mode.rawValue
            entry.state = model.state.displayMode == mode ? .on : .off
            displayMenu.addItem(entry)
        }
        menu.setSubmenu(displayMenu, for: displayItem)
        menu.addItem(displayItem)
        menu.addItem(.separator())

        let privacy = item("Presentation Privacy", action: #selector(togglePrivacy), key: "")
        privacy.state = model.state.preferences.privacyCurtain ? .on : .off
        menu.addItem(privacy)
        menu.addItem(item("History…", action: #selector(showHistory), key: ""))
        menu.addItem(item("Settings…", action: #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit FocusThread", action: #selector(quit), key: "q"))
        return menu
    }

    private func item(_ title: String, action: Selector, key: String, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled
        return item
    }

    private func displayName(_ mode: FocusDisplayMode) -> String {
        switch mode {
        case .focus: "Focus"
        case .countdown: "Countdown"
        case .stopwatch: "Stopwatch"
        case .pulse: "Pulse"
        case .ticker: "Stock Ticker"
        }
    }

    @objc private func editFocus() { toggleEditor() }
    @objc private func useClipboard() { setFocusFromClipboard() }
    @objc private func openMarkdownLink() { _ = openFirstMarkdownLink() }
    @objc private func completeFocus() { model.dispatch(.completeFocus) }
    @objc private func undo() { model.undo() }
    @objc private func toggleTimer() { model.dispatch(.toggleTimer) }
    @objc private func addFiveMinutes() { model.addTime(5 * 60) }
    @objc private func toggleFloatingTimer() { floatingTimer.toggle() }
    @objc private func togglePrivacy() { model.setPreferences { $0.privacyCurtain.toggle() } }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = FocusDisplayMode(rawValue: raw) else { return }
        model.dispatch(.setDisplayMode(mode))
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "FocusThread Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.setContentSize(NSSize(width: 620, height: 520))
            window.center()
            settingsWindow = NSWindowController(window: window)
        }
        settingsWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showHistory() {
        if historyWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(model: model)))
            window.title = "FocusThread History"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 620, height: 520))
            window.center()
            historyWindow = NSWindowController(window: window)
        }
        historyWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func openFirstMarkdownLink() -> Bool {
        guard let url = firstMarkdownURL() else { return false }
        return NSWorkspace.shared.open(url)
    }

    private func setFocusFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            model.lastError = "The clipboard does not contain text."
            showEditor()
            return
        }
        model.dispatch(.setFocus(text: String(text.prefix(2_000))))
        model.transientMessage = "Focus updated from clipboard"
    }

    private func firstMarkdownURL() -> URL? {
        let text = model.state.focusText
        guard let expression = try? NSRegularExpression(pattern: #"\[[^\]]+\]\((https?://[^\s)]+)\)"#),
              let match = expression.firstMatch(
                in: text,
                range: NSRange(location: 0, length: (text as NSString).length)
              ),
              match.numberOfRanges >= 2 else { return nil }
        return URL(string: (text as NSString).substring(with: match.range(at: 1)))
    }
}

private enum MarkdownMenuRenderer {
    static func render(
        _ markdown: String,
        placeholder: Bool,
        font baseFont: NSFont,
        color requestedColor: NSColor
    ) -> NSAttributedString {
        let color = placeholder ? NSColor.secondaryLabelColor : requestedColor
        let result = NSMutableAttributedString(
            string: markdown,
            attributes: [.font: baseFont, .foregroundColor: color]
        )

        replace(pattern: #"\[([^\]]+)\]\((https?://[^\s)]+)\)"#, in: result) { match, text in
            guard match.numberOfRanges >= 3 else { return (text, [:]) }
            let label = (text as NSString).substring(with: match.range(at: 1))
            let rawURL = (text as NSString).substring(with: match.range(at: 2))
            var attributes: [NSAttributedString.Key: Any] = [
                .font: baseFont,
                .foregroundColor: NSColor.controlAccentColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
            if let url = URL(string: rawURL) { attributes[.link] = url }
            return (label, attributes)
        }
        replace(pattern: #"\*\*([^*]+)\*\*"#, in: result) { match, text in
            let value = (text as NSString).substring(with: match.range(at: 1))
            return (value, [.font: NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)])
        }
        replace(pattern: #"~~([^~]+)~~"#, in: result) { match, text in
            let value = (text as NSString).substring(with: match.range(at: 1))
            return (value, [.strikethroughStyle: NSUnderlineStyle.single.rawValue])
        }
        replace(pattern: #"(?<!\*)\*([^*]+)\*(?!\*)"#, in: result) { match, text in
            let value = (text as NSString).substring(with: match.range(at: 1))
            return (value, [.font: NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)])
        }
        return result
    }

    private static func replace(
        pattern: String,
        in value: NSMutableAttributedString,
        transform: (NSTextCheckingResult, String) -> (String, [NSAttributedString.Key: Any])
    ) {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return }
        for _ in 0..<100 {
            let text = value.string
            let full = NSRange(location: 0, length: (text as NSString).length)
            guard let match = expression.firstMatch(in: text, range: full) else { break }
            let transformed = transform(match, text)
            value.replaceCharacters(in: match.range, with: transformed.0)
            value.addAttributes(
                transformed.1,
                range: NSRange(location: match.range.location, length: (transformed.0 as NSString).length)
            )
        }
    }
}

@MainActor
protocol StatusOverlayDelegate: AnyObject {
    func statusOverlay(_ view: StatusOverlayView, receivedLeftClick event: NSEvent)
    func statusOverlay(_ view: StatusOverlayView, receivedRightClick event: NSEvent)
    func statusOverlay(_ view: StatusOverlayView, receivedDroppedText text: String)
    func statusOverlayRequestedActivation(_ view: StatusOverlayView)
}

@MainActor
final class StatusOverlayView: NSView {
    weak var delegate: StatusOverlayDelegate?
    var attributedTitle = NSAttributedString(string: "")
    var progress: Double?
    var verticalOffset: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.string, .URL])
        setAccessibilityRole(.button)
        setAccessibilityTitle("FocusThread")
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let progress {
            let fill = bounds.width * min(max(progress, 0), 1)
            let progressRect = NSRect(x: bounds.minX, y: bounds.minY + 2, width: fill, height: bounds.height - 4)
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: progressRect, xRadius: 4, yRadius: 4).fill()
        }

        let textSize = attributedTitle.size()
        let origin = NSPoint(
            x: max(4, (bounds.width - textSize.width) / 2),
            y: floor((bounds.height - textSize.height) / 2 + verticalOffset)
        )
        attributedTitle.draw(at: origin)
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.statusOverlay(self, receivedLeftClick: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.statusOverlay(self, receivedRightClick: event)
    }

    override func accessibilityPerformPress() -> Bool {
        delegate?.statusOverlayRequestedActivation(self)
        return true
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 49 {
            delegate?.statusOverlayRequestedActivation(self)
        } else {
            super.keyDown(with: event)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.string(forType: .string) == nil ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let text = sender.draggingPasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return false }
        delegate?.statusOverlay(self, receivedDroppedText: text)
        return true
    }
}
