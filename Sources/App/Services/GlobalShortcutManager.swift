import Carbon.HIToolbox
import Foundation
import FocusCore

extension Notification.Name {
    static let focusThreadGlobalShortcut = Notification.Name("FocusThreadGlobalShortcut")
    static let focusThreadClipboardShortcut = Notification.Name("FocusThreadClipboardShortcut")
    static let focusThreadShortcutRegistrationFailed = Notification.Name("FocusThreadShortcutRegistrationFailed")
}

extension FocusGlobalShortcut {
    var title: String {
        switch self {
        case .disabled: "Disabled"
        case .controlOptionSpace: "⌃⌥ Space"
        case .controlCommandSpace: "⌃⌘ Space"
        case .commandShiftO: "⇧⌘ O"
        }
    }

    var registration: (keyCode: UInt32, modifiers: UInt32)? {
        switch self {
        case .disabled: nil
        case .controlOptionSpace: (UInt32(kVK_Space), UInt32(controlKey | optionKey))
        case .controlCommandSpace: (UInt32(kVK_Space), UInt32(controlKey | cmdKey))
        case .commandShiftO: (UInt32(kVK_ANSI_O), UInt32(cmdKey | shiftKey))
        }
    }
}

@MainActor
final class GlobalShortcutManager {
    static let shared = GlobalShortcutManager()
    private var editorHotKey: EventHotKeyRef?
    private var clipboardHotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var registeredEditorChoice: FocusGlobalShortcut?
    private var registeredClipboardChoice: FocusGlobalShortcut?

    func start(editorChoice: FocusGlobalShortcut, clipboardChoice: FocusGlobalShortcut) {
        if eventHandler == nil {
            var specification = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ in
                    guard let event else { return OSStatus(eventNotHandledErr) }
                    var identifier = EventHotKeyID()
                    let readStatus = GetEventParameter(
                        event,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &identifier
                    )
                    guard readStatus == noErr else { return readStatus }
                    let notification: Notification.Name = identifier.id == 2
                        ? .focusThreadClipboardShortcut
                        : .focusThreadGlobalShortcut
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: notification, object: nil)
                    }
                    return noErr
                },
                1,
                &specification,
                nil,
                &eventHandler
            )
        }
        update(editorChoice: editorChoice, clipboardChoice: clipboardChoice)
    }

    func update(editorChoice: FocusGlobalShortcut, clipboardChoice: FocusGlobalShortcut) {
        if editorChoice != registeredEditorChoice {
            registeredEditorChoice = editorChoice
            if let editorHotKey { UnregisterEventHotKey(editorHotKey) }
            editorHotKey = register(choice: editorChoice, identifier: 1, label: "Open FocusThread")
        }

        if clipboardChoice != registeredClipboardChoice {
            registeredClipboardChoice = clipboardChoice
            if let clipboardHotKey { UnregisterEventHotKey(clipboardHotKey) }
            clipboardHotKey = register(choice: clipboardChoice, identifier: 2, label: "Set focus from clipboard")
        }
    }

    private func register(
        choice: FocusGlobalShortcut,
        identifier: UInt32,
        label: String
    ) -> EventHotKeyRef? {
        guard let registration = choice.registration else { return nil }
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x46544852), id: identifier)
        let status = RegisterEventHotKey(
            registration.keyCode,
            registration.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &reference
        )
        if status != noErr {
            NotificationCenter.default.post(
                name: .focusThreadShortcutRegistrationFailed,
                object: nil,
                userInfo: ["message": "Could not register \(label) (macOS error \(status)). Choose another shortcut."]
            )
            return nil
        }
        return reference
    }
}
